import { readFileSync } from "node:fs";
import type { BridgeConfigFile } from "../types.js";

export const defaultConfigPath = "/var/lib/paperclip/telegram-config.json";

export function readBridgeConfig(configPath = defaultConfigPath): BridgeConfigFile {
  const raw = JSON.parse(readFileSync(configPath, "utf8")) as Record<string, unknown>;
  const botTokenFile = typeof raw.botTokenFile === "string" ? raw.botTokenFile.trim() : "";
  const allowedUserIds = Array.isArray(raw.allowedUserIds)
    ? raw.allowedUserIds.map((entry) => String(entry).trim()).filter(Boolean)
    : [];
  const chatId = typeof raw.chatId === "string" && raw.chatId.trim() ? raw.chatId.trim() : null;
  const topics: Record<string, number> = {};
  if (raw.topics && typeof raw.topics === "object" && !Array.isArray(raw.topics)) {
    for (const [key, value] of Object.entries(raw.topics as Record<string, unknown>)) {
      const numeric = Number(value);
      if (Number.isInteger(numeric) && numeric > 0) {
        topics[key] = numeric;
      }
    }
  }
  return { botTokenFile, allowedUserIds, chatId, topics };
}

export function readBotToken(botTokenFile: string): string | null {
  if (!botTokenFile) return null;
  let raw: string;
  try {
    raw = readFileSync(botTokenFile, "utf8");
  } catch {
    return null;
  }
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const match = /^(?:TELEGRAM_)?BOT_TOKEN=(.+)$/.exec(trimmed);
    const value = (match ? match[1] : trimmed).trim().replace(/^(['"])(.*)\1$/, "$2").trim();
    if (value) return value;
  }
  return null;
}

export function isUserAllowed(userId: number | undefined, config: BridgeConfigFile): boolean {
  if (config.allowedUserIds.length === 0) return true;
  return userId !== undefined && config.allowedUserIds.includes(String(userId));
}

export function isChatAllowed(
  chatId: string,
  boundChatId: string | null,
  config: BridgeConfigFile,
  command: string | null,
): boolean {
  if (config.chatId) return chatId === config.chatId;
  if (command === "setup") return true;
  if (!boundChatId) return command === "help" || command === "start";
  return chatId === boundChatId;
}
