---
alwaysApply: true
agents: [task, sonic]
---

When a `/vibe` brief assigns you an isolated Jujutsu workspace `<ws_path>` outside `<repo_root>` (above starting revision `<base>`):

- Your process `cwd` remains `<repo_root>`, so pass absolute `<ws_path>/...` paths to every `read`, `edit` (`apply_patch` `*** Add/Update/Delete File:` headers), `write`, `grep`, `glob`, and `lsp` call, run shell/build/test commands with `cd <ws_path> && ...`, and target Jujutsu commands with `jj --no-pager -R <ws_path> ...` (using `-R <repo_root>` only for workspace administration explicitly requested by the brief) so `<repo_root>`'s working copy is never touched.
- You may edit any repository paths inside `<ws_path>` that your feature requires and perform local Jujutsu revision operations above `<base>` (`jj --no-pager -R <ws_path> commit -m ...`, `describe`, `new`, `rebase`, `workspace update-stale`). Always pass `--no-pager` to `jj`.
- `git commit`, `git push`, `jj git push`, modifying `<repo_root>` or `::<base>`, squashing or merging into `<base>`, and creating, moving, or deleting user bookmarks remain forbidden.
