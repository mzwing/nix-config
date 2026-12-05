import { AsyncLocalStorage } from "node:async_hooks";
import type { PluginContext } from "@paperclipai/plugin-sdk";
import {
  botCommands,
  handleCallbackQuery,
  handleSlashCommand,
  parseSlashCommand,
} from "../commands/dispatcher.js";
import { isChatAllowed, isUserAllowed } from "../config/runtime-config.js";
import { routeInboundMessage } from "../sessions/router.js";
import type { TelegramClient } from "./client.js";
import { loadTopicRegistry } from "../topics/registry.js";
import type { BridgeConfigFile, TelegramUpdate } from "../types.js";

const updateOffsetStateKey = "telegram-update-offset";
const backoffMs = 5000;

// Capture an empty AsyncLocalStorage context at module load so polling does not inherit a host RPC invocation scope
const runDetached = AsyncLocalStorage.snapshot();

export class TelegramPoller {
  private running = false;
  private loopPromise: Promise<void> | null = null;
  private commandsRegistered = false;

  start(
    ctx: PluginContext,
    getClient: () => TelegramClient | null,
    getConfig: () => BridgeConfigFile | null,
    refreshRuntime: () => void,
  ): void {
    if (this.running) return;
    this.running = true;
    this.loopPromise = runDetached(() =>
      this.loop(ctx, getClient, getConfig, refreshRuntime),
    );
  }

  async stop(): Promise<void> {
    this.running = false;
    await this.loopPromise;
  }

  isRunning(): boolean {
    return this.running;
  }

  private async loop(
    ctx: PluginContext,
    getClient: () => TelegramClient | null,
    getConfig: () => BridgeConfigFile | null,
    refreshRuntime: () => void,
  ): Promise<void> {
    const storedOffset = await ctx.state.get({
      scopeKind: "instance",
      stateKey: updateOffsetStateKey,
    });
    let offset = typeof storedOffset === "number" ? storedOffset : 0;

    while (this.running) {
      refreshRuntime();
      const client = getClient();
      const config = getConfig();
      if (!client || !config) {
        await delay(backoffMs);
        continue;
      }

      if (!this.commandsRegistered) {
        this.commandsRegistered = true;
        client.setMyCommands(botCommands).catch((error) => {
          this.commandsRegistered = false;
          ctx.logger.warn("Failed to register Telegram bot commands", {
            error: String(error),
          });
        });
      }

      try {
        const updates = await client.getUpdates(offset, 20);
        for (const update of updates) {
          if (!this.running) break;
          if (update.update_id >= offset) {
            offset = update.update_id + 1;
            await ctx.state.set(
              { scopeKind: "instance", stateKey: updateOffsetStateKey },
              offset,
            );
          }
          await processUpdate(ctx, client, config, update).catch((error) => {
            ctx.logger.error("Failed to process Telegram update", {
              updateId: update.update_id,
              error: String(error),
            });
          });
        }
      } catch (error) {
        ctx.logger.warn("Telegram getUpdates error", { error: String(error) });
        await delay(backoffMs);
      }
    }
  }
}

async function processUpdate(
  ctx: PluginContext,
  client: TelegramClient,
  config: BridgeConfigFile,
  update: TelegramUpdate,
): Promise<void> {
  if (update.callback_query) {
    const query = update.callback_query;
    if (!isUserAllowed(query.from.id, config)) {
      await client.answerCallbackQuery(query.id, "Unauthorized").catch(() => undefined);
      return;
    }
    const chatId = query.message ? String(query.message.chat.id) : null;
    if (chatId) {
      const registry = await loadTopicRegistry(ctx, config);
      if (!isChatAllowed(chatId, registry.chatId, config, null)) return;
    }
    await handleCallbackQuery(ctx, client, query);
    return;
  }

  const message = update.message;
  if (!message || message.from?.is_bot) return;
  if (!isUserAllowed(message.from?.id, config)) return;

  const text = (message.text ?? message.caption ?? "").trim();
  if (!text) return;

  const parsedCommand = parseSlashCommand(text);
  const registry = await loadTopicRegistry(ctx, config);
  const chatId = String(message.chat.id);
  if (!isChatAllowed(chatId, registry.chatId, config, parsedCommand?.command ?? null)) {
    return;
  }

  if (parsedCommand) {
    await handleSlashCommand(ctx, client, config, message, parsedCommand.command, parsedCommand.args);
    return;
  }

  await routeInboundMessage(
    ctx,
    client,
    config,
    chatId,
    message.message_id,
    message.message_thread_id,
    message.reply_to_message?.message_id,
    text,
  );
}

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}
