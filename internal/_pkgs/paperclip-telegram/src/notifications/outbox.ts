import { AsyncLocalStorage } from "node:async_hooks";
import type { PluginContext, PluginEvent } from "@paperclipai/plugin-sdk";
import { getHeartbeatRun } from "../db/local-pg.js";
import { pluginKey } from "../manifest.js";
import {
  inFlightSessionRuns,
  pendingReplyIssueKey,
  trackedMessageKey,
} from "../sessions/router.js";
import type { TelegramClient } from "../telegram/client.js";
import { truncateText } from "../telegram/format.js";
import { findBindingForAgent, findManagerBinding } from "../topics/registry.js";
import type {
  BridgeConfigFile,
  PendingReplyTarget,
  TrackedTelegramMessage,
} from "../types.js";

const errorDedupeWindowMs = 5 * 60_000;
const recentErrorTimestamps = new Map<string, number>();

// Detach event handlers from the host's single-company invocation scope so cross-company topic routing works
const runDetached = AsyncLocalStorage.snapshot();

export function approvalCompanyKey(approvalId: string): string {
  return `approval-company:${approvalId}`;
}

export function registerOutboxListeners(
  ctx: PluginContext,
  getClient: () => TelegramClient | null,
  getConfig: () => BridgeConfigFile | null,
): void {
  ctx.events.on("agent.run.finished", (event) =>
    runDetached(async () => {
      const client = getClient();
      const config = getConfig();
      if (!client || !config) return;
      await handleRunFinished(ctx, client, config, event);
    }),
  );

  ctx.events.on("approval.created", (event) =>
    runDetached(async () => {
      const client = getClient();
      const config = getConfig();
      if (!client || !config) return;
      await handleApprovalCreated(ctx, client, config, event);
    }),
  );

  ctx.events.on("agent.run.failed", (event) =>
    runDetached(async () => {
      const client = getClient();
      const config = getConfig();
      if (!client || !config) return;
      await handleRunFailed(ctx, client, config, event);
    }),
  );
}

async function handleRunFinished(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  event: PluginEvent,
): Promise<void> {
  const payload = asRecord(event.payload);
  const runId = asString(payload?.runId) ?? event.entityId;
  const agentId = asString(payload?.agentId) ?? event.actorId;
  if (!runId || !agentId) return;
  if (inFlightSessionRuns.has(runId)) return;

  const runRow = await getHeartbeatRun(runId);
  if (isTelegramSessionSnapshot(runRow?.contextSnapshot)) return;

  const issueId =
    asString(payload?.issueId) ??
    runRow?.issueId ??
    asString(runRow?.contextSnapshot?.issueId) ??
    asString(runRow?.contextSnapshot?.taskId);

  const destination = await resolveRunDestination(ctx, config, event.companyId, agentId, issueId);
  if (!destination) return;

  const startedAtMs = parseTimestampMs(asString(payload?.startedAt) ?? runRow?.startedAt);
  const issue = issueId ? await ctx.issues.get(issueId, event.companyId).catch(() => null) : null;
  const commentText = issueId
    ? await findLatestRunComment(ctx, issueId, event.companyId, runId, startedAtMs)
    : null;
  const summaryText =
    asString(runRow?.resultJson?.summary) ?? asString(runRow?.resultJson?.result);

  const body = commentText || summaryText;
  if (!body) return;

  const agent = await ctx.agents.get(agentId, event.companyId).catch(() => null);
  const agentLabel = agent?.name ?? "Agent";
  const header = issue
    ? `**[${issue.identifier ?? issue.id.slice(0, 8)}] ${issue.title}** (${agentLabel})`
    : `**${agentLabel}**`;

  const anchorKey = issueId
    ? `anchor-issue:${destination.chatId}:${destination.threadId ?? 0}:${issueId}`
    : null;
  let replyToMessageId = destination.replyToMessageId;
  if (!replyToMessageId && anchorKey) {
    const anchor = await ctx.state.get({ scopeKind: "instance", stateKey: anchorKey });
    if (typeof anchor === "number") replyToMessageId = anchor;
  }

  const sentIds = await client.sendMarkdown(destination.chatId, `${header}\n\n${body}`, {
    messageThreadId: destination.threadId,
    replyToMessageId,
  });

  if (issueId) {
    for (const sentId of sentIds) {
      await ctx.state.set(
        { scopeKind: "instance", stateKey: trackedMessageKey(destination.chatId, sentId) },
        {
          kind: "issue",
          companyId: event.companyId,
          issueId,
          agentId,
        } satisfies TrackedTelegramMessage,
      );
    }
    if (anchorKey && sentIds[0] !== undefined && !destination.replyToMessageId) {
      const existingAnchor = await ctx.state.get({ scopeKind: "instance", stateKey: anchorKey });
      if (existingAnchor === null) {
        await ctx.state.set({ scopeKind: "instance", stateKey: anchorKey }, sentIds[0]);
      }
    }
  }
}

async function handleApprovalCreated(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  event: PluginEvent,
): Promise<void> {
  const approvalId = event.entityId;
  if (!approvalId) return;

  const target = await findManagerBinding(ctx, config);
  if (!target) return;

  await ctx.state.set(
    { scopeKind: "instance", stateKey: approvalCompanyKey(approvalId) },
    event.companyId,
  );

  const approval = await ctx.approvals.get(approvalId, event.companyId).catch(() => null);
  const payload = asRecord(event.payload);
  const approvalType = (approval?.type ?? asString(payload?.type) ?? "approval").replace(/_/g, " ");

  let requesterName: string | null = null;
  if (approval?.requestedByAgentId) {
    const agent = await ctx.agents.get(approval.requestedByAgentId, event.companyId).catch(() => null);
    requesterName = agent?.name ?? null;
  }

  const lines = [
    `🔔 **Approval Required** (${approvalType})`,
    requesterName ? `Requested by: **${requesterName}**` : null,
    approval?.payload?.title ? `Summary: ${String(approval.payload.title)}` : null,
    `ID: \`${approvalId}\``,
  ].filter((line): line is string => Boolean(line));

  await client.sendMarkdown(target.chatId, lines.join("\n"), {
    messageThreadId: target.threadId,
    inlineKeyboard: [
      [
        { text: "✅ Approve", callback_data: `apr:y:${approvalId}` },
        { text: "❌ Reject", callback_data: `apr:n:${approvalId}` },
      ],
    ],
  });
}

async function handleRunFailed(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  event: PluginEvent,
): Promise<void> {
  const payload = asRecord(event.payload);
  const runId = asString(payload?.runId) ?? event.entityId;
  const agentId = asString(payload?.agentId) ?? event.actorId;
  if (!runId || !agentId) return;
  if (inFlightSessionRuns.has(runId)) return;

  const runRow = await getHeartbeatRun(runId);
  if (isTelegramSessionSnapshot(runRow?.contextSnapshot)) return;

  const errorText = asString(payload?.error) ?? "Unknown failure";
  const dedupeKey = `${event.companyId}:${agentId}:${errorText}`;
  const now = Date.now();
  const previousAt = recentErrorTimestamps.get(dedupeKey);
  if (previousAt !== undefined && now - previousAt < errorDedupeWindowMs) return;
  recentErrorTimestamps.set(dedupeKey, now);

  const destination =
    (await findBindingForAgent(ctx, config, event.companyId, agentId)) ??
    (await findManagerBinding(ctx, config));
  if (!destination) return;

  const agent = await ctx.agents.get(agentId, event.companyId).catch(() => null);
  const agentLabel = agent?.name ?? agentId;
  await client.sendMarkdown(
    destination.chatId,
    `❌ **${agentLabel} run failed**\n${truncateText(errorText, 600)}`,
    { messageThreadId: destination.threadId },
  );
}

async function resolveRunDestination(
  ctx: PluginContext,
  config: BridgeConfigFile,
  companyId: string,
  agentId: string,
  issueId: string | null,
): Promise<{ chatId: string; threadId?: number; replyToMessageId?: number } | null> {
  if (issueId) {
    const pending = (await ctx.state.get({
      scopeKind: "instance",
      stateKey: pendingReplyIssueKey(issueId),
    })) as PendingReplyTarget | null;
    if (pending) {
      await ctx.state.delete({ scopeKind: "instance", stateKey: pendingReplyIssueKey(issueId) });
      return {
        chatId: pending.chatId,
        threadId: pending.threadId,
        replyToMessageId: pending.replyToMessageId,
      };
    }
  }

  const binding =
    (await findBindingForAgent(ctx, config, companyId, agentId)) ??
    (await findManagerBinding(ctx, config));
  if (!binding) return null;
  return { chatId: binding.chatId, threadId: binding.threadId };
}

async function findLatestRunComment(
  ctx: PluginContext,
  issueId: string,
  companyId: string,
  runId: string,
  startedAtMs: number | null,
): Promise<string | null> {
  const comments = await ctx.issues.listComments(issueId, companyId).catch(() => []);
  const matching = comments.filter((comment) => {
    if (comment.authorType !== "agent") return false;
    if (comment.createdByRunId === runId) return true;
    if (startedAtMs === null) return false;
    const createdMs = new Date(comment.createdAt).getTime();
    return Number.isFinite(createdMs) && createdMs >= startedAtMs - 2000;
  });
  if (matching.length === 0) return null;
  matching.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
  return matching[0]!.body.trim() || null;
}

function isTelegramSessionSnapshot(snapshot: Record<string, unknown> | null | undefined): boolean {
  const agentMessage = asRecord(snapshot?.paperclipAgentMessage);
  return agentMessage?.pluginKey === pluginKey;
}

function parseTimestampMs(value: Date | string | null | undefined): number | null {
  if (!value) return null;
  if (value instanceof Date) {
    const parsed = value.getTime();
    return Number.isFinite(parsed) ? parsed : null;
  }
  const parsed = new Date(value).getTime();
  return Number.isFinite(parsed) ? parsed : null;
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function asString(value: unknown): string | null {
  return typeof value === "string" && value.trim() ? value.trim() : null;
}
