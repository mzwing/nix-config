---
name: devenv
description: Configure, compose, and run devenv developer environments, project-scoped skills, and project-scoped MCP servers. Use when setting up or editing devenv.nix or devenv.yaml, adding project-specific agent skills or MCP servers, or running project commands in a devenv repository.
---

# devenv

## Project setup

- List `~/repos/mzwing/nix-config/environments` to locate language templates, then inspect `devenv.nix` and `devenv.yaml` inside the matching stack directory as reference patterns.
- Write self-contained, stock-`devenv` `devenv.nix` and `devenv.yaml` files inside the target repository with no references to `mzwing/nix-config`, so external collaborators only need standard `devenv`.
- Ensure the project's `.gitignore` ignores `.devenv*`, `devenv.local.nix`, and `devenv.local.yaml`.
- Reserve `devenv --from path:$HOME/repos/mzwing/nix-config/environments/<name> allow` for temporary or third-party checkouts where `devenv` files should stay out of the repository.

## Running commands

- Use `devenv` directly; do not create `.envrc` or invoke `direnv`.
- When `DEVENV_ROOT` is already set in the shell environment, run project tools directly.
- When `DEVENV_ROOT` is unset, run commands inside the environment with `devenv shell -- <command>`, run checks with `devenv test` or `devenv tasks run <task>`, and manage background services with `devenv up -d`, `devenv processes status`, and `devenv processes logs`.

## Project skills and MCP

- Keep global skills in `agent-skills` and declare project-specific skills and MCP servers in the project's `devenv.nix` using stock `devenv` options (`files.*`, `claude.code.*`, or `opencode.*`).
- To expose a project MCP server across Claude Code, OMP, and Antigravity via tool-neutral files, declare `files.".mcp.json".json.mcpServers`, `files.".agents/plugins/devenv/plugin.json".json.name = "devenv"`, and `files.".agents/plugins/devenv/mcp_config.json".json.mcpServers` (see `~/repos/mzwing/nix-config/devenv.nix` `files` for the pattern).
- To expose a project skill across agents, materialize `.agents/skills/<name>` and `.claude/skills/<name>` via `files` (or commit `.agents/skills/<name>/SKILL.md` directly when tracked by the repository).

## Option and package lookup

- Look up Nix packages and module options via `devenv` MCP tools (`search_packages`, `search_options`), `devenv search <query>`, or `devenv eval <attr>` instead of guessing option paths.
