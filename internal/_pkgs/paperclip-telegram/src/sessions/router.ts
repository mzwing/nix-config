import type { AgentSessionEvent, PluginContext } from "@paperclipai/plugin-sdk";
import type { TelegramClient } from "../telegram/client.js";
import type {
  BridgeConfigFile,
  PendingReplyTarget,
  StoredTopicSession,
  TopicBinding,
  TrackedTelegramMessage,
} from "../types.js";
import { getHeartbeatRunSummary } from "../db/local-pg.js";
import { normalizeThreadId } from "../telegram/format.js";
import { findBindingForThread } from "../topics/registry.js";

const sessionTurnTimeoutMs = 5 * 60_000;
const typingIntervalMs = 4500;

export const inFlightSessionRuns = new Set<string>();

const serialQueues = new Map<string, Promise<void>>();

export function enqueueSerial(key: string, work: () => Promise<void>): void {
  const previous = serialQueues.get(key) ?? Promise.resolve();
  const next = previous
    .catch(() => undefined)
    .then(work)
    .finally(() => {
      if (serialQueues.get(key) === next) {
        serialQueues.delete(key);
      }
    });
  serialQueues.set(key, next);
}

export function trackedMessageKey(chatId: string, messageId: number): string {
  return `tracked-msg:${chatId}:${messageId}`;
}

export function pendingReplyIssueKey(issueId: string): string {
  return `pending-reply-issue:${issueId}`;
}

export function agentCompanyKey(agentId: string): string {
  return `agent-company:${agentId}`;
}

function topicSessionKey(chatId: string, threadId: number): string {
  return `topic-session:${chatId}:${threadId}`;
}

export async function resolveActiveHumanUserId(
  ctx: PluginContext,
  companyId: string,
): Promise<string | null> {
  const members = await ctx.access.members.list({ companyId });
  const activeHuman = members.find(
    (member) => member.principalType === "user" && member.status === "active",
  );
  return activeHuman?.principalId ?? null;
}

export async function resetTopicSession(
  ctx: PluginContext,
  chatId: string,
  threadId: number,
): Promise<boolean> {
  const stateKey = topicSessionKey(chatId, threadId);
  const stored = (await ctx.state.get({
    scopeKind: "instance",
    stateKey,
  })) as StoredTopicSession | null;
  if (!stored?.sessionId) return false;

  await ctx.agents.sessions.close(stored.sessionId, stored.companyId).catch(() => undefined);
  await ctx.state.delete({ scopeKind: "instance", stateKey });
  return true;
}

export async function routeInboundMessage(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  chatId: string,
  messageId: number,
  threadId: number | undefined,
  replyToMessageId: number | undefined,
  text: string,
): Promise<void> {
  if (replyToMessageId) {
    const tracked = (await ctx.state.get({
      scopeKind: "instance",
      stateKey: trackedMessageKey(chatId, replyToMessageId),
    })) as TrackedTelegramMessage | null;

    if (tracked?.kind === "issue" && tracked.issueId) {
      enqueueSerial(`issue:${tracked.issueId}`, () =>
        routeIssueReply(ctx, client, chatId, messageId, threadId, tracked, text),
      );
      return;
    }
  }

  const normalizedThread = normalizeThreadId(threadId);
  if (!normalizedThread) return;

  const binding = await findBindingForThread(ctx, config, chatId, normalizedThread);
  if (!binding) return;

  enqueueSerial(`topic:${chatId}:${normalizedThread}`, () =>
    routeTopicTurn(ctx, client, binding, messageId, text),
  );
}

async function routeIssueReply(
  ctx: PluginContext,
  client: TelegramClient,
  chatId: string,
  messageId: number,
  threadId: number | undefined,
  tracked: TrackedTelegramMessage,
  text: string,
): Promise<void> {
  const issueId = tracked.issueId!;
  const agent = await ctx.agents.get(tracked.agentId, tracked.companyId);
  if (!agent || agent.status === "terminated") {
    await client.sendMessage(chatId, "Target agent is unavailable.", {
      messageThreadId: threadId,
      replyToMessageId: messageId,
      parseMode: "plain",
    });
    return;
  }

  if (agent.status === "paused" || agent.status === "pending_approval") {
    await sendPausedPrompt(ctx, client, chatId, threadId, messageId, agent.id, agent.companyId, agent.name);
    return;
  }

  const actorUserId = await resolveActiveHumanUserId(ctx, tracked.companyId);
  if (!actorUserId) {
    await client.sendMessage(
      chatId,
      "Cannot relay reply: no active human member found in this Paperclip company.",
      { messageThreadId: threadId, replyToMessageId: messageId, parseMode: "plain" },
    );
    return;
  }

  const issue = await ctx.issues.get(issueId, tracked.companyId);
  if (!issue) {
    await client.sendMessage(chatId, "Referenced Paperclip issue no longer exists.", {
      messageThreadId: threadId,
      replyToMessageId: messageId,
      parseMode: "plain",
    });
    return;
  }

  // Host createComment skips wakeup on terminal issues, so reopen before commenting
  if (issue.status === "done" || issue.status === "cancelled") {
    await ctx.issues.update(issue.id, { status: "todo" }, tracked.companyId, { actorUserId });
  }

  const target: PendingReplyTarget = {
    chatId,
    threadId: normalizeThreadId(threadId),
    replyToMessageId: messageId,
  };
  await ctx.state.set(
    { scopeKind: "instance", stateKey: pendingReplyIssueKey(issue.id) },
    target,
  );

  await ctx.issues.createComment(issue.id, text, tracked.companyId, { actorUserId });
  await client.sendChatAction(chatId, threadId).catch(() => undefined);
}

async function routeTopicTurn(
  ctx: PluginContext,
  client: TelegramClient,
  binding: TopicBinding,
  messageId: number,
  text: string,
): Promise<void> {
  const agent = await ctx.agents.get(binding.agentId, binding.companyId);
  if (!agent || agent.status === "terminated") {
    await client.sendMessage(binding.chatId, `Agent ${binding.agentName} is unavailable.`, {
      messageThreadId: binding.threadId,
      replyToMessageId: messageId,
      parseMode: "plain",
    });
    return;
  }

  if (agent.status === "paused" || agent.status === "pending_approval") {
    await sendPausedPrompt(
      ctx,
      client,
      binding.chatId,
      binding.threadId,
      messageId,
      agent.id,
      agent.companyId,
      agent.name,
    );
    return;
  }

  const session = await ensureTopicSession(ctx, binding);
  await client.sendChatAction(binding.chatId, binding.threadId).catch(() => undefined);
  const typingTimer = setInterval(() => {
    void client.sendChatAction(binding.chatId, binding.threadId).catch(() => undefined);
  }, typingIntervalMs);

  try {
    const replyText = await runSessionTurn(ctx, session, text);
    const body = replyText || "(Agent completed with no text reply)";
    const sentIds = await client.sendMarkdown(binding.chatId, body, {
      messageThreadId: binding.threadId,
      replyToMessageId: messageId,
    });
    for (const sentId of sentIds) {
      await ctx.state.set(
        { scopeKind: "instance", stateKey: trackedMessageKey(binding.chatId, sentId) },
        {
          kind: "session",
          companyId: binding.companyId,
          agentId: binding.agentId,
        } satisfies TrackedTelegramMessage,
      );
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (message.includes("Session not found")) {
      await ctx.state.delete({
        scopeKind: "instance",
        stateKey: topicSessionKey(binding.chatId, binding.threadId),
      });
    }
    await client.sendMessage(
      binding.chatId,
      `❌ ${binding.agentName} failed: ${message}`,
      {
        messageThreadId: binding.threadId,
        replyToMessageId: messageId,
        parseMode: "plain",
      },
    );
  } finally {
    clearInterval(typingTimer);
  }
}

async function ensureTopicSession(
  ctx: PluginContext,
  binding: TopicBinding,
): Promise<StoredTopicSession> {
  const stateKey = topicSessionKey(binding.chatId, binding.threadId);
  const stored = (await ctx.state.get({
    scopeKind: "instance",
    stateKey,
  })) as StoredTopicSession | null;

  if (
    stored &&
    stored.sessionId &&
    stored.agentId === binding.agentId &&
    stored.companyId === binding.companyId
  ) {
    return stored;
  }

  const created = await ctx.agents.sessions.create(binding.agentId, binding.companyId, {
    reason: `Telegram topic ${binding.chatId}/${binding.threadId}`,
  });

  const next: StoredTopicSession = {
    sessionId: created.sessionId,
    agentId: binding.agentId,
    companyId: binding.companyId,
  };
  await ctx.state.set({ scopeKind: "instance", stateKey }, next);
  return next;
}

async function runSessionTurn(
  ctx: PluginContext,
  session: StoredTopicSession,
  prompt: string,
): Promise<string> {
  let resolveTurn!: (reply: string) => void;
  let rejectTurn!: (error: Error) => void;
  const completion = new Promise<string>((resolve, reject) => {
    resolveTurn = resolve;
    rejectTurn = reject;
  });

  const timeout = setTimeout(() => {
    rejectTurn(new Error("Timed out waiting for agent response"));
  }, sessionTurnTimeoutMs);

  const trackedRunIds = new Set<string>();

  try {
    const sendResult = await ctx.agents.sessions.sendMessage(session.sessionId, session.companyId, {
      prompt,
      reason: "telegram_topic",
      onEvent: (event: AgentSessionEvent) => {
        if (event.runId) {
          trackedRunIds.add(event.runId);
          inFlightSessionRuns.add(event.runId);
        }
        if (event.eventType === "done") {
          resolveTurn(event.message?.trim() ?? "");
        } else if (event.eventType === "error") {
          rejectTurn(new Error(event.message ?? "Agent run failed"));
        }
      },
    });
    trackedRunIds.add(sendResult.runId);
    inFlightSessionRuns.add(sendResult.runId);

    const directReply = await completion;
    if (directReply) return directReply;
    return await getHeartbeatRunSummary(sendResult.runId);
  } finally {
    clearTimeout(timeout);
    if (trackedRunIds.size > 0) {
      const finishedRunIds = [...trackedRunIds];
      // Keep runId suppressed briefly so an arriving agent.run.finished event does not duplicate output
      setTimeout(() => {
        for (const runId of finishedRunIds) {
          inFlightSessionRuns.delete(runId);
        }
      }, 60_000);
    }
  }
}

async function sendPausedPrompt(
  ctx: PluginContext,
  client: TelegramClient,
  chatId: string,
  threadId: number | undefined,
  replyToMessageId: number,
  agentId: string,
  companyId: string,
  agentName: string,
): Promise<void> {
  await ctx.state.set(
    { scopeKind: "instance", stateKey: agentCompanyKey(agentId) },
    companyId,
  );
  await client.sendMarkdown(
    chatId,
    `**${agentName}** is currently paused.`,
    {
      messageThreadId: threadId,
      replyToMessageId,
      inlineKeyboard: [
        [{ text: `▶️ Resume ${agentName}`, callback_data: `act:resume:${agentId}` }],
      ],
    },
  );
}
