export interface BridgeConfigFile {
  botTokenFile: string;
  allowedUserIds: string[];
  chatId: string | null;
  topics: Record<string, number>;
}

export interface TopicBinding {
  chatId: string;
  threadId: number;
  companyId: string;
  companyName: string;
  agentId: string;
  agentKey: string;
  agentName: string;
}

export interface StoredTopicSession {
  sessionId: string;
  agentId: string;
  companyId: string;
}

export interface TrackedTelegramMessage {
  kind: "issue" | "session";
  companyId: string;
  issueId?: string;
  agentId: string;
}

export interface PendingReplyTarget {
  chatId: string;
  threadId?: number;
  replyToMessageId: number;
}

export interface TelegramUser {
  id: number;
  is_bot?: boolean;
  username?: string;
  first_name?: string;
}

export interface TelegramChat {
  id: number;
  type: string;
  title?: string;
  is_forum?: boolean;
}

export interface TelegramMessage {
  message_id: number;
  from?: TelegramUser;
  chat: TelegramChat;
  text?: string;
  caption?: string;
  message_thread_id?: number;
  is_topic_message?: boolean;
  reply_to_message?: {
    message_id: number;
    from?: TelegramUser;
  };
}

export interface TelegramCallbackQuery {
  id: string;
  from: TelegramUser;
  message?: TelegramMessage;
  data?: string;
}

export interface TelegramUpdate {
  update_id: number;
  message?: TelegramMessage;
  callback_query?: TelegramCallbackQuery;
}

export interface InlineKeyboardButton {
  text: string;
  callback_data: string;
}
