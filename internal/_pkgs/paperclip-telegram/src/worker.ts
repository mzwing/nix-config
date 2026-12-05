import { definePlugin, runWorker, type PluginContext } from "@paperclipai/plugin-sdk";
import { readBotToken, readBridgeConfig } from "./config/runtime-config.js";
import { closeLocalPg } from "./db/local-pg.js";
import { registerOutboxListeners } from "./notifications/outbox.js";
import { createTelegramClient, type TelegramClient } from "./telegram/client.js";
import { TelegramPoller } from "./telegram/poller.js";
import type { BridgeConfigFile } from "./types.js";

let pluginContext: PluginContext | null = null;
let currentConfig: BridgeConfigFile | null = null;
let currentToken: string | null = null;
let currentClient: TelegramClient | null = null;
let missingTokenWarned = false;
let fallbackStartTimer: ReturnType<typeof setTimeout> | null = null;

const poller = new TelegramPoller();

function reloadRuntime(ctx: PluginContext): void {
  let config: BridgeConfigFile;
  try {
    config = readBridgeConfig();
  } catch (error) {
    ctx.logger.warn("Could not read Telegram bridge config", { error: String(error) });
    currentConfig = null;
    currentToken = null;
    currentClient = null;
    return;
  }

  currentConfig = config;
  const nextToken = readBotToken(config.botTokenFile);
  if (!nextToken) {
    if (!missingTokenWarned) {
      missingTokenWarned = true;
      ctx.logger.warn("Telegram bot token file is empty; bridge stays idle until configured", {
        botTokenFile: config.botTokenFile,
      });
    }
    currentToken = null;
    currentClient = null;
    return;
  }

  missingTokenWarned = false;
  if (nextToken !== currentToken) {
    currentToken = nextToken;
    currentClient = createTelegramClient(nextToken);
    ctx.logger.info("Telegram client initialized");
  }
}

function clearFallbackTimer(): void {
  if (!fallbackStartTimer) return;
  clearTimeout(fallbackStartTimer);
  fallbackStartTimer = null;
}

function startPoller(ctx: PluginContext): void {
  clearFallbackTimer();
  poller.start(
    ctx,
    () => currentClient,
    () => currentConfig,
    () => reloadRuntime(ctx),
  );
}

const plugin = definePlugin({
  multiCompanyConfig: true,

  async setup(ctx) {
    pluginContext = ctx;
    reloadRuntime(ctx);
    registerOutboxListeners(
      ctx,
      () => currentClient,
      () => currentConfig,
    );

    ctx.events.on("plugin.stopping", async () => {
      clearFallbackTimer();
      await poller.stop();
      await closeLocalPg();
    });

    // Fallback start if no company has saved plugin_config yet; normal start runs in onConfigChanged
    fallbackStartTimer = setTimeout(() => startPoller(ctx), 1500);
  },

  async onConfigChanged() {
    if (!pluginContext) return;
    reloadRuntime(pluginContext);
    startPoller(pluginContext);
  },

  async onHealth() {
    if (!currentConfig) {
      return { status: "degraded", message: "Missing telegram-config.json" };
    }
    if (!currentClient) {
      return { status: "degraded", message: "Bot token secret is empty" };
    }
    return {
      status: poller.isRunning() ? "ok" : "degraded",
      message: poller.isRunning() ? "Polling Telegram updates" : "Poller stopped",
    };
  },

  async onShutdown() {
    clearFallbackTimer();
    await poller.stop();
    await closeLocalPg();
  },
});

export default plugin;
runWorker(plugin, import.meta.url);
