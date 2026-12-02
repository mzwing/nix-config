---
name: RSS News Digest
slug: news-curator
assignee: news-curator
project: life-ops
recurring: true
---

读取 webhook payload 中的 `items`（`id`、`feed`、`title`、`link`、`extract`），输出精简摘要，每篇文章一行。若摘要不足以判断要点或 mzwing 追问详情，使用 `article get <id>` 读取完整 Markdown 正文后回答。
