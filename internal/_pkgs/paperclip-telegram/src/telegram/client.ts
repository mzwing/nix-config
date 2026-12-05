import type { InlineKeyboardButton, TelegramUpdate } from "../types.js";
import { markdownToTelegramHtml, normalizeThreadId, splitMarkdownChunks } from "./format.js";

const telegramApiBase = "https://api.telegram.org";

export interface SendMessageOptions {
  messageThreadId?: number;
  replyToMessageId?: number;
  inlineKeyboard?: InlineKeyboardButton[][];
  parseMode?: "HTML" | "plain";
  disableNotification?: boolean;
}

export interface TelegramBotCommand {
  command: string;
  description: string;
}

export interface TelegramClient {
  getUpdates(offset: number, timeoutSeconds?: number): Promise<TelegramUpdate[]>;
  sendMessage(chatId: string, text: string, options?: SendMessageOptions): Promise<number | null>;
  sendMarkdown(chatId: string, markdown: string, options?: SendMessageOptions): Promise<number[]>;
  editMessageText(chatId: string, messageId: number, text: string, parseMode?: "HTML" | "plain"): Promise<void>;
  answerCallbackQuery(callbackQueryId: string, text?: string): Promise<void>;
  sendChatAction(chatId: string, messageThreadId?: number, action?: string): Promise<void>;
  setMyCommands(commands: TelegramBotCommand[]): Promise<void>;
  createForumTopic(chatId: string, name: string): Promise<number>;
}

interface TelegramApiResponse<T> {
  ok?: boolean;
  result?: T;
  description?: string;
  error_code?: number;
}

export class TelegramApiError extends Error {
  readonly code: number | undefined;

  constructor(message: string, code?: number) {
    super(message);
    this.name = "TelegramApiError";
    this.code = code;
  }
}

export function createTelegramClient(token: string): TelegramClient {
  async function callApi<T>(method: string, body: Record<string, unknown>, timeoutMs = 15_000): Promise<T> {
    const response = await fetch(`${telegramApiBase}/bot${token}/${method}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(timeoutMs),
    });
    const payload = (await response.json()) as TelegramApiResponse<T>;
    if (!response.ok || !payload.ok || payload.result === undefined) {
      throw new TelegramApiError(
        `Telegram ${method} failed: ${payload.description ?? `HTTP ${response.status}`}`,
        payload.error_code ?? response.status,
      );
    }
    return payload.result;
  }

  async function sendMessage(
    chatId: string,
    text: string,
    options: SendMessageOptions = {},
  ): Promise<number | null> {
    const threadId = normalizeThreadId(options.messageThreadId);
    const buildBody = (bodyText: string, useHtml: boolean): Record<string, unknown> => ({
      chat_id: chatId,
      text: bodyText,
      ...(threadId ? { message_thread_id: threadId } : {}),
      ...(options.replyToMessageId ? { reply_to_message_id: options.replyToMessageId } : {}),
      ...(useHtml ? { parse_mode: "HTML" } : {}),
      ...(options.disableNotification ? { disable_notification: true } : {}),
      ...(options.inlineKeyboard
        ? { reply_markup: { inline_keyboard: options.inlineKeyboard } }
        : {}),
      link_preview_options: { is_disabled: true },
    });

    const useHtml = options.parseMode !== "plain";
    try {
      const sent = await callApi<{ message_id: number }>("sendMessage", buildBody(text, useHtml));
      return sent.message_id;
    } catch (error) {
      if (useHtml && error instanceof TelegramApiError && error.code === 400) {
        const plain = text.replace(/<[^>]+>/g, "");
        const sent = await callApi<{ message_id: number }>("sendMessage", buildBody(plain, false));
        return sent.message_id;
      }
      throw error;
    }
  }

  async function sendMarkdown(
    chatId: string,
    markdown: string,
    options: SendMessageOptions = {},
  ): Promise<number[]> {
    const chunks = splitMarkdownChunks(markdown);
    const sentIds: number[] = [];
    for (let index = 0; index < chunks.length; index += 1) {
      const isFirst = index === 0;
      const isLast = index === chunks.length - 1;
      const html = markdownToTelegramHtml(chunks[index]!);
      const messageId = await sendMessage(chatId, html, {
        messageThreadId: options.messageThreadId,
        replyToMessageId: isFirst ? options.replyToMessageId : undefined,
        inlineKeyboard: isLast ? options.inlineKeyboard : undefined,
        disableNotification: options.disableNotification,
        parseMode: "HTML",
      });
      if (messageId !== null) sentIds.push(messageId);
    }
    return sentIds;
  }

  return {
    async getUpdates(offset, timeoutSeconds = 20) {
      return callApi<TelegramUpdate[]>(
        "getUpdates",
        {
          offset,
          timeout: timeoutSeconds,
          allowed_updates: ["message", "callback_query"],
        },
        (timeoutSeconds + 10) * 1000,
      );
    },

    sendMessage,
    sendMarkdown,

    async editMessageText(chatId, messageId, text, parseMode = "HTML") {
      await callApi("editMessageText", {
        chat_id: chatId,
        message_id: messageId,
        text,
        ...(parseMode === "HTML" ? { parse_mode: "HTML" } : {}),
        link_preview_options: { is_disabled: true },
      });
    },

    async answerCallbackQuery(callbackQueryId, text) {
      await callApi("answerCallbackQuery", {
        callback_query_id: callbackQueryId,
        ...(text ? { text } : {}),
      });
    },

    async sendChatAction(chatId, messageThreadId, action = "typing") {
      const threadId = normalizeThreadId(messageThreadId);
      await callApi("sendChatAction", {
        chat_id: chatId,
        action,
        ...(threadId ? { message_thread_id: threadId } : {}),
      });
    },

    async setMyCommands(commands) {
      await callApi("setMyCommands", { commands });
    },

    async createForumTopic(chatId, name) {
      const created = await callApi<{ message_thread_id: number }>("createForumTopic", {
        chat_id: chatId,
        name,
      });
      return created.message_thread_id;
    },
  };
}
