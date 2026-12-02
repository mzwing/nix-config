---
name: Upstream Patch Watch
slug: patch-watcher
assignee: patch-watcher
project: life-ops
recurring: true
---

读取 webhook payload 中的 `items`（`name`、`location`、`upstream`、`fixed_when`），逐条告知 mzwing 哪个本地补丁已在上游修复、位于 `location` 的何处，以及应删除还是更新该补丁。不触碰任何仓库。
