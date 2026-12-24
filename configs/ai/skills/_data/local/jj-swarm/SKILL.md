---
name: jj-swarm
description: Coordinate parallel multi-agent implementation work through isolated Jujutsu workspaces (worktrees) and a functional dependency DAG during Antigravity /swarm or OMP /vibe (<vibe-mode>) sessions. Load before spawning workers in an active /swarm or <vibe-mode> session on a local repository.
---

# Jujutsu swarm coordination

## Initialize or confirm Jujutsu

- Before spawning implementation workers (`swarm{action:"add"}` in Antigravity `/swarm`, or `vibe_spawn` in OMP `<vibe-mode>`), check whether `<repo_root>` (`git rev-parse --show-toplevel` when inside Git, or walking up from `cwd` via `read` on `<repo_root>/.jj` in `<vibe-mode>`) already contains `.jj`.
- If `.jj` is missing, ask the user first whether to initialize Jujutsu at `<repo_root>` (`jj --no-pager -R <repo_root> git init --colocate` when `.git` exists, otherwise `jj --no-pager git init <repo_root>`) and wait for confirmation; if declined, run `/swarm` or `/vibe` normally without Jujutsu.

## Shared workspace DAG workflow

- Record starting revision `<base>` (`jj --no-pager -R <repo_root> log -r '@' --no-graph -T 'change_id.shortest(8)'`) and whether `<base>` is empty (`jj --no-pager -R <repo_root> log -r '@' --no-graph -T 'empty'`). Leave `<repo_root>`'s working copy, `::<base>`, and all user bookmarks untouched throughout the session.
- Decompose tasks by semantic feature and functional dependency DAG rather than by file disjointness or similarity. Place all Jujutsu workspaces outside `<repo_root>` at flat sibling paths `${TMPDIR:-/tmp}/<prefix>-<id>-<worker>` (`agy-swarm` for Antigravity `/swarm`, `omp-vibe` for OMP `/vibe`) so nested directories are never snapshotted into `<base>`.
- Allocate one isolated workspace per editing or building worker with `jj --no-pager -R <repo_root> workspace add --name <worker> -r <parent1> [-r <parent2> ...] -m "<feature>" <ws_path>`, passing `-r <base>` for independent features and repeatable `-r <upstream>@` for single- or multi-parent feature dependencies. Do not restrict which repository paths a worker may edit inside its own `<ws_path>`.
- When an upstream worker rewrites revisions or adds commits, rebase dependent workspaces onto the latest `<upstream>@` if needed and run `jj --no-pager -R <ws_path> workspace update-stale`.
- Inside isolated workspaces above `<base>`, local Jujutsu revision operations (`jj --no-pager -R <ws_path> commit -m ...`, `describe`, `new`, `rebase`) are permitted. Always pass `--no-pager` to `jj`. `git commit`, `git push`, `jj git push`, modifying `<repo_root>` or `::<base>`, and creating, moving, or deleting user bookmarks remain forbidden.

## Harness-specific rules

- **Antigravity `/swarm`**: spawn workers with `workspace:"inherit"` (instead of `"share"` or `"branch"`) and pass `<ws_path>` in each brief so all file reads/edits, builds, tests, and `jj --no-pager -R <ws_path>` commands run inside `<ws_path>`. Final integration workspace name is `swarm-final` at `${TMPDIR:-/tmp}/agy-swarm-<id>-final`.
- **OMP `/vibe` (`<vibe-mode>`)**: because `<vibe-mode>` restricts the coordinator's tools to `read`, `todo`, and `vibe_*` (no `bash`), delegate Jujutsu CLI plumbing (`git init`, recording `<base>`, `workspace add`, `rebase`, `workspace remove`) to `fast` workers and conflict resolution / final verification to `good` workers, while verifying touched files yourself with `read` on absolute `<ws_path>/...` paths. State `<ws_path>` and `<repo_root>` explicitly in every `vibe_spawn` and `vibe_send` brief and remind the worker that its process `cwd` is still `<repo_root>` so every tool call and shell command must target `<ws_path>`. Final integration workspace name is `vibe-final` at `${TMPDIR:-/tmp}/omp-vibe-<id>-final` (and `vibe_kill` finished worker sessions after verification).

## Final convergence and handoff

- Once all feature tasks are verified, converge all terminal feature heads into the single final workspace `<final_name>` (`swarm-final` or `vibe-final`) at `<final_path>` (`jj --no-pager -R <repo_root> workspace add --name <final_name> -r <head1> [-r <head2> ...] -m "<prefix>: final" <final_path>` or `jj --no-pager -R <repo_root> rebase -s <final_name>@ -o <head1> [-o <head2> ...]` followed by `jj --no-pager -R <final_path> workspace update-stale`), resolve cross-feature conflicts and run final verification inside `<final_path>`, snapshot it via `jj --no-pager -R <final_path> status`, and remove every other worker workspace with `jj --no-pager -R <repo_root> workspace remove <workers...>`.
- Never merge or squash `<final_name>` into `<base>` or any user branch. Report `<final_path>`, the preview command `jj diff --from <base> --to <final_name>@`, a proposed commit message, and the exact squash + cleanup command for the user to run in `<repo_root>`: `jj squash --from "<base>::<final_name>@ ~ <base>" --into <base> -m "<commit msg>" && jj workspace remove <final_name>` when `<base>` started empty, or `jj squash --from "<base>::<final_name>@ ~ <base>" -o <base> -m "<commit msg>" && jj workspace remove <final_name>` when `<base>` already held uncommitted user edits.
