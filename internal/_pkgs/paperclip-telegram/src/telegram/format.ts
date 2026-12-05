const maxChunkChars = 3900;

export function escapeHtml(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

export function markdownToTelegramHtml(markdown: string): string {
  const placeholders: string[] = [];
  const stash = (html: string): string => {
    const token = `\u0000tgslot${placeholders.length}\u0000`;
    placeholders.push(html);
    return token;
  };

  let text = markdown.replace(/```[^\n]*\n([\s\S]*?)```/g, (_match, body: string) => {
    return stash(`<pre><code>${escapeHtml(body.replace(/\n$/, ""))}</code></pre>`);
  });

  text = text.replace(/`([^`\n]+)`/g, (_match, code: string) => {
    return stash(`<code>${escapeHtml(code)}</code>`);
  });

  text = escapeHtml(text);

  text = text.replace(/\[([^\]\n]+)\]\((https?:\/\/[^\s)]+)\)/g, (_match, label: string, url: string) => {
    return `<a href="${url}">${label}</a>`;
  });
  text = text.replace(/^#{1,6}\s+(.+)$/gm, "<b>$1</b>");
  text = text.replace(/\*\*([^\n*]+?)\*\*/g, "<b>$1</b>");
  text = text.replace(/__([^\n_]+?)__/g, "<b>$1</b>");

  return text.replace(/\u0000tgslot(\d+)\u0000/g, (_match, index: string) => placeholders[Number(index)] ?? "");
}

export function splitMarkdownChunks(markdown: string, limit = maxChunkChars): string[] {
  const trimmed = markdown.trim();
  if (!trimmed) return [];
  if (trimmed.length <= limit) return [trimmed];

  const chunks: string[] = [];
  let remaining = trimmed;
  while (remaining.length > limit) {
    let splitAt = remaining.lastIndexOf("\n", limit);
    if (splitAt <= 0) splitAt = limit;
    let piece = remaining.slice(0, splitAt);
    remaining = remaining.slice(splitAt).replace(/^\n/, "");

    // Rebalance unclosed fenced code blocks across chunks so Telegram HTML remains valid
    const fenceCount = (piece.match(/```/g) ?? []).length;
    if (fenceCount % 2 === 1) {
      piece += "\n```";
      remaining = "```\n" + remaining;
    }
    chunks.push(piece);
  }
  if (remaining.length > 0) {
    chunks.push(remaining);
  }
  return chunks;
}

export function normalizeThreadId(threadId?: number): number | undefined {
  if (threadId === undefined || threadId <= 1) return undefined;
  return threadId;
}

export function truncateText(text: string, maxLength: number): string {
  const singleLine = text.replace(/\s+/g, " ").trim();
  if (singleLine.length <= maxLength) return singleLine;
  return `${singleLine.slice(0, maxLength - 3)}...`;
}
