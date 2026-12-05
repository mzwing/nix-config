import type { PluginContext } from "@paperclipai/plugin-sdk";
import {
  listRoutines,
  setAgentRoutinesStatus,
  setAllRoutinesStatus,
  type RoutineWritableStatus,
} from "../db/local-pg.js";
import { approvalCompanyKey } from "../notifications/outbox.js";
import {
  agentCompanyKey,
  resetTopicSession,
  resolveActiveHumanUserId,
} from "../sessions/router.js";
import type { TelegramBotCommand, TelegramClient } from "../telegram/client.js";
import { normalizeThreadId } from "../telegram/format.js";
import {
  bindTopicToAgent,
  listCompanyAgents,
  loadTopicRegistry,
  matchAgentQuery,
  setupSupergroupTopics,
  unbindTopic,
  type AgentDirectoryEntry,
} from "../topics/registry.js";
import type { BridgeConfigFile, TelegramCallbackQuery, TelegramMessage } from "../types.js";

export const botCommands: TelegramBotCommand[] = [
  { command: "setup", description: "Create and bind Forum Topics for all Paperclip agents" },
  { command: "status", description: "Show agents, routines, and topic bindings" },
  { command: "resume", description: "Resume paused agents and routines (/resume all|<agent>)" },
  { command: "pause", description: "Pause agents and routines (/pause all|<agent>)" },
  { command: "new", description: "Start a fresh conversation in the current topic" },
  { command: "cancel", description: "Close the active session in the current topic" },
  { command: "topics", description: "List current topic-to-agent bindings" },
  { command: "bind", description: "Bind current topic to an agent (/bind <agent>)" },
  { command: "unbind", description: "Remove binding for the current topic" },
  { command: "help", description: "Show available commands" },
];

export function parseSlashCommand(text: string): { command: string; args: string } | null {
  const match = /^\/([a-z][a-z0-9_]*)(?:@[a-z0-9_]+)?(?:\s+([\s\S]*))?$/i.exec(text.trim());
  if (!match) return null;
  return {
    command: match[1]!.toLowerCase(),
    args: (match[2] ?? "").trim(),
  };
}

export async function handleSlashCommand(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  message: TelegramMessage,
  command: string,
  args: string,
): Promise<void> {
  const chatId = String(message.chat.id);
  const threadId = normalizeThreadId(message.message_thread_id);

  switch (command) {
    case "start":
    case "help":
      await handleHelp(client, chatId, threadId);
      return;
    case "setup":
      await handleSetup(ctx, client, config, message);
      return;
    case "topics":
      await handleTopics(ctx, client, config, chatId, threadId);
      return;
    case "bind":
      await handleBind(ctx, client, config, chatId, threadId, args);
      return;
    case "unbind":
      await handleUnbind(ctx, client, config, chatId, threadId);
      return;
    case "new":
    case "cancel":
      await handleReset(ctx, client, chatId, threadId, command === "cancel");
      return;
    case "status":
      await handleStatus(ctx, client, config, chatId, threadId);
      return;
    case "resume":
      await handleLifecycleToggle(ctx, client, chatId, threadId, args || "all", "active");
      return;
    case "pause":
      await handleLifecycleToggle(ctx, client, chatId, threadId, args || "all", "paused");
      return;
    default:
      await client.sendMessage(chatId, `Unknown command: /${command}. Try /help`, {
        messageThreadId: threadId,
        parseMode: "plain",
      });
  }
}

export async function handleCallbackQuery(
  ctx: PluginContext,
  client: TelegramClient,
  query: TelegramCallbackQuery,
): Promise<void> {
  const data = query.data ?? "";
  const chatId = query.message ? String(query.message.chat.id) : null;
  const messageId = query.message?.message_id;

  if (data.startsWith("apr:y:") || data.startsWith("apr:n:")) {
    const action = data.startsWith("apr:y:") ? "approve" : "reject";
    const approvalId = data.slice("apr:y:".length);
    const companyId = (await ctx.state.get({
      scopeKind: "instance",
      stateKey: approvalCompanyKey(approvalId),
    })) as string | null;
    if (!companyId) {
      await client.answerCallbackQuery(query.id, "Approval context expired");
      return;
    }

    const actorUserId = await resolveActiveHumanUserId(ctx, companyId);
    if (!actorUserId) {
      await client.answerCallbackQuery(query.id, "No active human member found");
      return;
    }

    const result = await ctx.approvals.decide(
      approvalId,
      { action, actorUserId, decisionNote: `Decided via Telegram by ${query.from.username ?? query.from.id}` },
      companyId,
    );
    const label = action === "approve" ? "✅ Approved" : "❌ Rejected";
    await client.answerCallbackQuery(query.id, result.applied ? label : "Already decided");
    if (chatId && messageId) {
      const existing = query.message?.text ?? "";
      await client
        .editMessageText(chatId, messageId, `${existing}\n\n${label}`, "plain")
        .catch(() => undefined);
    }
    return;
  }

  if (data === "act:resume_all") {
    const summary = await toggleAllAgentsAndRoutines(ctx, "active");
    await client.answerCallbackQuery(
      query.id,
      `Resumed ${summary.agentsChanged} agents, ${summary.routinesChanged} routines`,
    );
    if (chatId && messageId) {
      const existing = query.message?.text ?? "";
      await client
        .editMessageText(
          chatId,
          messageId,
          `${existing}\n\n▶️ Resumed ${summary.agentsChanged} agents and ${summary.routinesChanged} routines.`,
          "plain",
        )
        .catch(() => undefined);
    }
    return;
  }

  if (data.startsWith("act:resume:")) {
    const agentId = data.slice("act:resume:".length);
    const entry = await findAgentEntryById(ctx, agentId);
    if (!entry) {
      await client.answerCallbackQuery(query.id, "Agent not found");
      return;
    }
    if (entry.agent.status === "paused") {
      await ctx.agents.resume(entry.agent.id, entry.company.id);
    }
    await setAgentRoutinesStatus(entry.agent.id, "active");
    await client.answerCallbackQuery(query.id, `Resumed ${entry.agent.name}`);
    if (chatId && messageId) {
      await client
        .editMessageText(
          chatId,
          messageId,
          `▶️ Resumed ${entry.agent.name}. Send your message again to continue.`,
          "plain",
        )
        .catch(() => undefined);
    }
    return;
  }

  await client.answerCallbackQuery(query.id, "Unknown action");
}

async function handleHelp(
  client: TelegramClient,
  chatId: string,
  threadId?: number,
): Promise<void> {
  const text = [
    "**Paperclip Telegram Bridge**",
    "",
    "`/setup` — Create and bind Forum Topics for all Paperclip agents",
    "`/status` — Show agent, routine, and topic status",
    "`/resume [all|<agent>]` — Resume paused agents and routines",
    "`/pause [all|<agent>]` — Pause agents and routines",
    "`/new` — Reset session memory in the current topic",
    "`/cancel` — Close the active session in the current topic",
    "`/topics` — List bound Forum Topics",
    "`/bind <agent>` — Bind this topic to an agent",
    "`/unbind` — Remove binding for this topic",
    "",
    "Send a message in a bound topic to talk directly with that agent. Reply to any background report to follow up on that task.",
  ].join("\n");
  await client.sendMarkdown(chatId, text, { messageThreadId: threadId });
}

async function handleSetup(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  message: TelegramMessage,
): Promise<void> {
  const chatId = String(message.chat.id);
  const threadId = normalizeThreadId(message.message_thread_id);

  if (message.chat.type !== "supergroup" || !message.chat.is_forum) {
    await client.sendMessage(
      chatId,
      "Please run /setup inside a Supergroup with Forum Topics enabled and grant the bot Manage Topics admin permission.",
      { messageThreadId: threadId, parseMode: "plain" },
    );
    return;
  }

  const result = await setupSupergroupTopics(ctx, client, config, chatId);
  const pausedAgents = result.directory.filter((entry) => entry.agent.status === "paused").length;
  const routines = await listRoutines();
  const pausedRoutines = routines.filter((routine) => routine.status === "paused").length;

  const lines = [
    `**Supergroup Setup Complete** (${result.createdCount} created, ${result.bindings.length} bound)`,
    "",
    ...result.bindings.map(
      (binding) => `• **${binding.agentName}** (${binding.companyName}) → topic \`${binding.threadId}\``,
    ),
  ];

  if (pausedAgents > 0 || pausedRoutines > 0) {
    lines.push("", `Paused right now: **${pausedAgents}** agents, **${pausedRoutines}** routines.`);
  }

  await client.sendMarkdown(chatId, lines.join("\n"), {
    messageThreadId: threadId,
    inlineKeyboard:
      pausedAgents > 0 || pausedRoutines > 0
        ? [[{ text: "▶️ Resume All Agents & Routines", callback_data: "act:resume_all" }]]
        : undefined,
  });
}

async function handleTopics(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
  threadId?: number,
): Promise<void> {
  const registry = await loadTopicRegistry(ctx, config);
  if (registry.bindings.length === 0) {
    await client.sendMessage(chatId, "No topics bound yet. Run /setup in your forum supergroup.", {
      messageThreadId: threadId,
      parseMode: "plain",
    });
    return;
  }

  const lines = [
    `**Bound Topics** (chat \`${registry.chatId ?? chatId}\`)`,
    "",
    ...registry.bindings.map(
      (binding) => `• \`${binding.threadId}\` → **${binding.agentName}** (${binding.companyName})`,
    ),
  ];
  await client.sendMarkdown(chatId, lines.join("\n"), { messageThreadId: threadId });
}

async function handleBind(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
  threadId: number | undefined,
  args: string,
): Promise<void> {
  if (!threadId) {
    await client.sendMessage(chatId, "Run /bind <agent> inside a non-General Forum Topic.", {
      parseMode: "plain",
    });
    return;
  }
  const directory = await listCompanyAgents(ctx);
  if (!args) {
    const names = directory.map((entry) => `\`${entry.agent.urlKey}\``).join(", ");
    await client.sendMarkdown(chatId, `Usage: \`/bind <agent>\`\nAvailable: ${names}`, {
      messageThreadId: threadId,
    });
    return;
  }
  const matched = matchAgentQuery(directory, args);
  if (!matched) {
    await client.sendMessage(chatId, `No agent matched "${args}".`, {
      messageThreadId: threadId,
      parseMode: "plain",
    });
    return;
  }
  const binding = await bindTopicToAgent(ctx, config, chatId, threadId, matched);
  await client.sendMarkdown(
    chatId,
    `Bound topic \`${threadId}\` to **${binding.agentName}** (${binding.companyName}).`,
    { messageThreadId: threadId },
  );
}

async function handleUnbind(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
  threadId?: number,
): Promise<void> {
  if (!threadId) {
    await client.sendMessage(chatId, "Run /unbind inside a bound Forum Topic.", { parseMode: "plain" });
    return;
  }
  const removed = await unbindTopic(ctx, config, chatId, threadId);
  const text = removed
    ? `Unbound topic \`${threadId}\` from **${removed.agentName}**.`
    : "This topic is not currently bound.";
  await client.sendMarkdown(chatId, text, { messageThreadId: threadId });
}

async function handleReset(
  ctx: PluginContext,
  client: TelegramClient,
  chatId: string,
  threadId: number | undefined,
  cancelled: boolean,
): Promise<void> {
  if (!threadId) {
    await client.sendMessage(chatId, "Run this command inside a bound Forum Topic.", {
      parseMode: "plain",
    });
    return;
  }
  const hadSession = await resetTopicSession(ctx, chatId, threadId);
  const msg = cancelled
    ? (hadSession ? "Active topic session closed." : "No active session in this topic.")
    : (hadSession ? "Session cleared. Your next message starts a fresh conversation." : "Ready for a fresh conversation.");
  await client.sendMessage(chatId, msg, { messageThreadId: threadId, parseMode: "plain" });
}

async function handleStatus(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
  threadId?: number,
): Promise<void> {
  const [directory, registry, routines] = await Promise.all([
    listCompanyAgents(ctx),
    loadTopicRegistry(ctx, config),
    listRoutines(),
  ]);

  const lines: string[] = ["**Paperclip Status**", ""];
  const byCompany = new Map<string, AgentDirectoryEntry[]>();
  for (const entry of directory) {
    const list = byCompany.get(entry.company.name) ?? [];
    list.push(entry);
    byCompany.set(entry.company.name, list);
  }

  let pausedCount = 0;
  for (const [companyName, entries] of byCompany) {
    lines.push(`**${companyName}**`);
    for (const entry of entries) {
      if (entry.agent.status === "paused") pausedCount += 1;
      const binding = registry.bindings.find(
        (item) => item.companyId === entry.company.id && item.agentId === entry.agent.id,
      );
      const topicTag = binding ? `topic \`${binding.threadId}\`` : "unbound";
      lines.push(`• ${entry.agent.name} (\`${entry.agent.urlKey}\`): **${entry.agent.status}** · ${topicTag}`);
    }
    lines.push("");
  }

  if (routines.length > 0) {
    lines.push("**Routines**");
    for (const routine of routines) {
      if (routine.status === "paused") pausedCount += 1;
      lines.push(`• ${routine.title}: **${routine.status}**`);
    }
  }

  await client.sendMarkdown(chatId, lines.join("\n"), {
    messageThreadId: threadId,
    inlineKeyboard:
      pausedCount > 0
        ? [[{ text: "▶️ Resume All Agents & Routines", callback_data: "act:resume_all" }]]
        : undefined,
  });
}

async function handleLifecycleToggle(
  ctx: PluginContext,
  client: TelegramClient,
  chatId: string,
  threadId: number | undefined,
  target: string,
  status: RoutineWritableStatus,
): Promise<void> {
  const verb = status === "active" ? "Resumed" : "Paused";
  if (target.toLowerCase() === "all") {
    const summary = await toggleAllAgentsAndRoutines(ctx, status);
    await client.sendMarkdown(
      chatId,
      `${verb} **${summary.agentsChanged}** agents and **${summary.routinesChanged}** routines.`,
      { messageThreadId: threadId },
    );
    return;
  }

  const directory = await listCompanyAgents(ctx);
  const matched = matchAgentQuery(directory, target);
  if (!matched) {
    await client.sendMessage(chatId, `No agent matched "${target}".`, {
      messageThreadId: threadId,
      parseMode: "plain",
    });
    return;
  }

  const agentUpdated = await applyAgentStatus(ctx, matched.agent, matched.company.id, status);
  const routinesChanged = await setAgentRoutinesStatus(matched.agent.id, status);
  await client.sendMarkdown(
    chatId,
    `${verb} **${matched.agent.name}**${agentUpdated ? "" : " (status unchanged)"} and **${routinesChanged}** routine(s).`,
    { messageThreadId: threadId },
  );
}

async function toggleAllAgentsAndRoutines(
  ctx: PluginContext,
  status: RoutineWritableStatus,
): Promise<{ agentsChanged: number; routinesChanged: number }> {
  const directory = await listCompanyAgents(ctx);
  let agentsChanged = 0;
  for (const entry of directory) {
    if (await applyAgentStatus(ctx, entry.agent, entry.company.id, status)) {
      agentsChanged += 1;
    }
  }
  const routinesChanged = await setAllRoutinesStatus(status);
  return { agentsChanged, routinesChanged };
}

async function applyAgentStatus(
  ctx: PluginContext,
  agent: AgentDirectoryEntry["agent"],
  companyId: string,
  status: RoutineWritableStatus,
): Promise<boolean> {
  if (status === "active" && agent.status === "paused") {
    await ctx.agents.resume(agent.id, companyId);
    return true;
  }
  if (status === "paused" && agent.status !== "paused" && agent.status !== "terminated") {
    await ctx.agents.pause(agent.id, companyId);
    return true;
  }
  return false;
}

async function findAgentEntryById(
  ctx: PluginContext,
  agentId: string,
): Promise<AgentDirectoryEntry | null> {
  const companyId = (await ctx.state.get({
    scopeKind: "instance",
    stateKey: agentCompanyKey(agentId),
  })) as string | null;
  if (companyId) {
    const [company, agent] = await Promise.all([
      ctx.companies.get(companyId),
      ctx.agents.get(agentId, companyId),
    ]);
    if (company && agent) return { company, agent };
  }
  const directory = await listCompanyAgents(ctx);
  return directory.find((entry) => entry.agent.id === agentId) ?? null;
}
