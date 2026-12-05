import type { Agent, Company, PluginContext } from "@paperclipai/plugin-sdk";
import { listActiveCompanyIds } from "../db/local-pg.js";
import type { TelegramClient } from "../telegram/client.js";
import type { BridgeConfigFile, TopicBinding } from "../types.js";

const topicRegistryStateKey = "topic-bindings";

const preferredTopics: ReadonlyArray<{ key: string; title: string }> = [
  { key: "manager", title: "🧭 Manager" },
  { key: "schedule", title: "📅 Schedule" },
  { key: "finance", title: "💰 Finance" },
  { key: "news-curator", title: "📰 News" },
  { key: "ci-triage", title: "🔧 CI Triage" },
  { key: "patch-watcher", title: "🩹 Patches" },
  { key: "companion", title: "💬 Companion" },
];

export interface AgentDirectoryEntry {
  company: Company;
  agent: Agent;
}

export interface TopicRegistryState {
  chatId: string | null;
  bindings: TopicBinding[];
}

export async function listCompanyAgents(ctx: PluginContext): Promise<AgentDirectoryEntry[]> {
  const companyIds = await listActiveCompanyIds();
  const entries: AgentDirectoryEntry[] = [];
  for (const companyId of companyIds) {
    const company = await ctx.companies.get(companyId);
    if (!company || company.status === "archived") continue;
    const agents = await ctx.agents.list({ companyId: company.id, limit: 200 });
    for (const agent of agents) {
      if (agent.status === "terminated") continue;
      entries.push({ company, agent });
    }
  }
  entries.sort((left, right) => {
    const leftIdx = preferredTopics.findIndex((spec) => spec.key === left.agent.urlKey);
    const rightIdx = preferredTopics.findIndex((spec) => spec.key === right.agent.urlKey);
    if (leftIdx !== -1 && rightIdx !== -1) return leftIdx - rightIdx;
    if (leftIdx !== -1) return -1;
    if (rightIdx !== -1) return 1;
    return left.agent.name.localeCompare(right.agent.name);
  });
  return entries;
}

export function resolveTopicTitle(agent: Agent): string {
  const match = preferredTopics.find((spec) => spec.key === agent.urlKey);
  return match ? match.title : agent.name;
}

export async function loadTopicRegistry(
  ctx: PluginContext,
  config: BridgeConfigFile,
): Promise<TopicRegistryState> {
  const stored = (await ctx.state.get({
    scopeKind: "instance",
    stateKey: topicRegistryStateKey,
  })) as Partial<TopicRegistryState> | null;

  const chatId = config.chatId ?? (typeof stored?.chatId === "string" ? stored.chatId : null);
  let bindings: TopicBinding[] = Array.isArray(stored?.bindings) ? [...stored.bindings] : [];

  if (chatId && Object.keys(config.topics).length > 0) {
    const directory = await listCompanyAgents(ctx);
    for (const entry of directory) {
      const threadId = resolveConfiguredTopicId(config.topics, entry);
      if (!threadId) continue;
      bindings = replaceBinding(bindings, buildBinding(chatId, threadId, entry));
    }
  }

  return { chatId, bindings };
}

export async function saveTopicRegistry(
  ctx: PluginContext,
  registry: TopicRegistryState,
): Promise<void> {
  await ctx.state.set(
    { scopeKind: "instance", stateKey: topicRegistryStateKey },
    registry,
  );
}

export async function findBindingForThread(
  ctx: PluginContext,
  config: BridgeConfigFile,
  chatId: string,
  threadId: number,
): Promise<TopicBinding | null> {
  const registry = await loadTopicRegistry(ctx, config);
  return (
    registry.bindings.find(
      (binding) => binding.chatId === chatId && binding.threadId === threadId,
    ) ?? null
  );
}

export async function findBindingForAgent(
  ctx: PluginContext,
  config: BridgeConfigFile,
  companyId: string,
  agentId: string,
): Promise<TopicBinding | null> {
  const registry = await loadTopicRegistry(ctx, config);
  return (
    registry.bindings.find(
      (binding) => binding.companyId === companyId && binding.agentId === agentId,
    ) ?? null
  );
}

export async function findManagerBinding(
  ctx: PluginContext,
  config: BridgeConfigFile,
): Promise<TopicBinding | null> {
  const registry = await loadTopicRegistry(ctx, config);
  return (
    registry.bindings.find((binding) => binding.agentKey === "manager") ??
    registry.bindings[0] ??
    null
  );
}

export async function bindTopicToAgent(
  ctx: PluginContext,
  config: BridgeConfigFile,
  chatId: string,
  threadId: number,
  entry: AgentDirectoryEntry,
): Promise<TopicBinding> {
  const registry = await loadTopicRegistry(ctx, config);
  const binding = buildBinding(chatId, threadId, entry);
  const nextBindings = replaceBinding(registry.bindings, binding);
  await saveTopicRegistry(ctx, {
    chatId: config.chatId ?? chatId,
    bindings: nextBindings,
  });
  return binding;
}

export async function unbindTopic(
  ctx: PluginContext,
  config: BridgeConfigFile,
  chatId: string,
  threadId: number,
): Promise<TopicBinding | null> {
  const registry = await loadTopicRegistry(ctx, config);
  const removed = registry.bindings.find(
    (binding) => binding.chatId === chatId && binding.threadId === threadId,
  );
  if (!removed) return null;
  const remaining = registry.bindings.filter(
    (binding) => !(binding.chatId === chatId && binding.threadId === threadId),
  );
  await saveTopicRegistry(ctx, {
    chatId: registry.chatId,
    bindings: remaining,
  });
  return removed;
}

export async function setupSupergroupTopics(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
): Promise<{
  bindings: TopicBinding[];
  createdCount: number;
  directory: AgentDirectoryEntry[];
}> {
  const directory = await listCompanyAgents(ctx);
  const registry = await loadTopicRegistry(ctx, config);
  let bindings = registry.chatId === chatId ? [...registry.bindings] : [];

  let createdCount = 0;
  for (const entry of directory) {
    const existing = bindings.find(
      (binding) =>
        binding.chatId === chatId &&
        binding.companyId === entry.company.id &&
        binding.agentId === entry.agent.id,
    );
    if (existing) continue;

    const title = resolveTopicTitle(entry.agent);
    const threadId = await client.createForumTopic(chatId, title);
    const binding = buildBinding(chatId, threadId, entry);
    bindings = replaceBinding(bindings, binding);
    createdCount += 1;

    await client
      .sendMarkdown(
        chatId,
        `Bound to **${entry.agent.name}** (${entry.company.name}). Messages sent here go straight to this agent.`,
        { messageThreadId: threadId, disableNotification: true },
      )
      .catch((error) => {
        ctx.logger.warn("Failed to post welcome note inside new topic", {
          chatId,
          threadId,
          error: String(error),
        });
      });
  }

  await saveTopicRegistry(ctx, {
    chatId: config.chatId ?? chatId,
    bindings,
  });

  return { bindings, createdCount, directory };
}

export function matchAgentQuery(
  directory: AgentDirectoryEntry[],
  query: string,
): AgentDirectoryEntry | null {
  const normalized = query.trim().toLowerCase();
  if (!normalized) return null;

  const slashMatch = directory.find((entry) => {
    const byName = `${entry.company.name}/${entry.agent.urlKey}`.toLowerCase();
    const byPrefix = `${entry.company.issuePrefix}/${entry.agent.urlKey}`.toLowerCase();
    return byName === normalized || byPrefix === normalized;
  });
  if (slashMatch) return slashMatch;

  return (
    directory.find(
      (entry) =>
        entry.agent.urlKey.toLowerCase() === normalized ||
        entry.agent.name.toLowerCase() === normalized,
    ) ?? null
  );
}

function resolveConfiguredTopicId(
  topics: Record<string, number>,
  entry: AgentDirectoryEntry,
): number | undefined {
  return (
    topics[`${entry.company.issuePrefix}/${entry.agent.urlKey}`] ??
    topics[`${entry.company.name}/${entry.agent.urlKey}`] ??
    topics[entry.agent.urlKey]
  );
}

function buildBinding(
  chatId: string,
  threadId: number,
  entry: AgentDirectoryEntry,
): TopicBinding {
  return {
    chatId,
    threadId,
    companyId: entry.company.id,
    companyName: entry.company.name,
    agentId: entry.agent.id,
    agentKey: entry.agent.urlKey,
    agentName: entry.agent.name,
  };
}

function replaceBinding(bindings: TopicBinding[], next: TopicBinding): TopicBinding[] {
  const remaining = bindings.filter(
    (item) =>
      !(item.chatId === next.chatId && item.threadId === next.threadId) &&
      !(item.companyId === next.companyId && item.agentId === next.agentId),
  );
  remaining.push(next);
  return remaining;
}
