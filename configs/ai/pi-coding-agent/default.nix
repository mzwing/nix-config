let
  agentContext = import ../../../data/agent-context.nix;
in {
  mzwing.configs."ai/pi-coding-agent" = {
    managesNixPackage = true;
    darwin.homebrew.casks = ["magic-context-dashboard"];
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      inherit (config.mzwing.magpie) gateway;
      solModel = {
        model = "magpie/auto/gpt-6.2-sol";
        thinking_level = "high";
      };
      flashModel = {
        model = "magpie/auto/deepseek-v4.1-flash";
        thinking_level = "high";
      };
      piExtensionSettings = {
        pi-model-info = {
          "$schema" = "https://raw.githubusercontent.com/mzwing/pi-packages/main/packages/pi-model-info/schemas/config.schema.json";
          providers.magpie = {};
        };
        pi-permission-auto-review = {
          "$schema" = "https://raw.githubusercontent.com/mzwing/pi-packages/master/packages/pi-permission-auto-review/schemas/config.schema.json";
          preset = "claude-code";
          provider = "magpie";
          model = "auto/claude-sonnet-5-5";
          autoMode = {
            hard_deny = [
              "$defaults"
              "Git Push: sending commits, branches, bookmarks or tags to a remote, through `git push`, `jj git push` or anything else."
            ];
            soft_deny = [
              "$defaults"
              "Git Commit [must name: the commit]: committing through `git commit`, `jj commit` or anything else that creates commits. `git add` and read-only git commands are not commits."
            ];
            allow = [
              "$defaults"
              "Governor Staging Bookmarks: creating `gov/*` staging bookmarks (`jj --no-pager bookmark create gov/<slug> -r <base>`) and running read-only `jj` queries (`status`, `log`, `diff`, `file show`) in a pi-task-governor coordinator session, or running `jj --no-pager git init` after the user explicitly agrees to initialize Jujutsu. `git commit`, `jj commit`, `jj squash`, and modifying user bookmarks are not covered."
            ];
          };
        };
        pi-permission-system = {
          debugLog = false;
          permissionReviewLog = true;
          yoloMode = false;
          authorizerChain = ["auto-review"];
          promptNotifications = ["osc777"];
          permission = {
            "*" = "ask";
            external_directory = {
              "*" = "ask";
              "/tmp/*" = "allow";
              "/private/tmp/*" = "allow";
            };
            external_directory_read = "allow";
            read = "allow";
            grep = "allow";
            find = "allow";
            ls = "allow";
            "task_*" = "allow";
            session_list = "allow";
            session_read = "allow";
          };
        };
        pi-rtk-optimizer = {
          enabled = true;
          mode = "rewrite";
          guardWhenRtkMissing = true;
          showRewriteNotifications = true;
          outputCompaction = {
            enabled = true;
            stripAnsi = true;
            readCompaction.enabled = false;
            sourceCodeFilteringEnabled = false;
            preserveExactSkillReads = false;
            truncate = {
              enabled = true;
              maxChars = 12000;
            };
            sourceCodeFiltering = "none";
            smartTruncate = {
              enabled = false;
              maxLines = 220;
            };
            aggregateTestOutput = true;
            filterBuildOutput = true;
            compactGitOutput = true;
            aggregateLinterOutput = true;
            groupSearchOutput = true;
            trackSavings = true;
          };
        };
        pi-task-governor = {
          "$schema" = "https://raw.githubusercontent.com/mzwing/pi-packages/master/packages/pi-task-governor/schemas/config.schema.json";
          roles = {
            coordinator.instructions = lib.removeSuffix "\n" (builtins.readFile ./_data/governor-coordinator.md);
            executor = {
              model = "magpie/auto/gpt-6.1-terra";
              thinking = "xhigh";
              instructions = "Follow the standing system-rebuild and build rules in AGENTS.md: never ask the developer to rebuild the local or any remote system or run a local build that requires user approval unless the brief (or a coordinator answer) states that the user explicitly authorized it; use task_ask when running on the user's Mac for a macOS-only or Xcode project whose brief has not yet recorded whether to build locally or cross-compile remotely with a macOS SDK.";
            };
            developer = {
              model = "magpie/auto/gpt-6.1-terra";
              thinking = "xhigh";
              instructions = "Follow the standing system-rebuild and build rules in AGENTS.md: never rebuild the local or any remote system, and never run a local build outside standard Node.js projects (without Rust, native, or heavy-compile dependencies) unless the brief or executor instructions state that the user explicitly authorized it through the coordinator; otherwise offload compilation to instabox (waking mzwing-instabox, using its NixOS container as root on SSH port 2222, and cleaning up artifacts afterwards), cnb (preferring it for disk-heavy or heavy-CPU builds, sizing --cpus generously such as 32 or 64 for compilation rather than waiting on 8 CPUs, via direct CLI address rather than Tailscale), or mzwing-matrix (cleaning up temporary artifacts and disk space afterwards) as AGENTS.md specifies.";
            };
            reviewer = {
              model = "magpie/auto/gpt-6.2-sol";
              thinking = "xhigh";
              instructions = "NEVER try to write so many meaningless smoke tests!!!!!";
            };
          };
        };
      };
    in {
      programs = {
        magic-context = {
          enable = true;
          settings = {
            historian.pi = {
              model = solModel;
              fallback_models = [flashModel];
            };
            dreamer.pi = {
              model = flashModel;
              fallback_models = [solModel];
              tasks =
                lib.genAttrs [
                  "curate"
                  "retrospective"
                  "review-user-memories"
                ] (_: {
                  model = solModel;
                  fallback_models = [flashModel];
                });
            };
          };
        };
        git.includes = lib.mkIf (hasSoftware "git") [
          {
            condition = "gitdir:${config.home.homeDirectory}/.pi/agent/state/workspace-history/";
            contents.commit.gpgSign = false;
          }
        ];
        pi-coding-agent = {
          enable = true;
          package = pkgs.pi-coding-agent;
          extraPackages = with pkgs; [
            git
            nodejs
            pnpm-bin.latest
            rtk
          ];
          context = lib.mkMerge [
            ''
              DO NOT use absolute paths when editing (except /tmp or /dev/null), since it will break the permission-system's auto review ability and fall back to let user decide. Use relative paths or workspace-relative paths instead.

              ${agentContext.rules}

              When possible, ALWAYS use the builtin tools (like read, edit, etc.) instead of shell commands! And when possible, ALWAYS use fffind / ffgrep instead of find / grep, since fffind / ffgrep is much faster and more efficient, but NOTICE: fffind / ffgrep is git-aware, and cannot search files not tracked by git.

              NEVER overthinking!

              ${agentContext.delegation}
            ''
            (lib.mkIf (hasSoftware "jujutsu") (builtins.readFile ./_data/governor-context.md))
          ];
          extensionSettings = piExtensionSettings;
          models.providers = {
            magpie = {
              api = "openai-completions";
              apiKey =
                if gateway.keyFile == null
                then "magpie-pi"
                else "!cat ${gateway.keyFile}";
              inherit (gateway) baseUrl;
              authHeader = true;
              models = [];
            };
            openai-codex.modelOverrides."gpt-5.6-sol".contextWindow = 1050000;
          };
          settings = {
            defaultModel = "auto/claude-opus-5-5";
            defaultProvider = "magpie";
            defaultThinkingLevel = "high";
            defaultTools = ["+ls"];
            retry = {
              enabled = true;
              maxRetries = 3;
            };
            tuiMode = "fullscreen";
            npmCommand = [
              "pnpm"
              "--config.node-linker=hoisted"
            ];
            packages = [
              "npm:@cortexkit/pi-magic-context"
              "npm:@ff-labs/pi-fff"
              "npm:@gotgenes/pi-permission-system"
              "npm:@gotgenes/pi-subagents"
              "npm:@gotgenes/pi-subagents-worktrees"
              "npm:@mzwing/pi-codex-downgrade-detector"
              "npm:@mzwing/pi-model-info"
              "npm:@mzwing/pi-permission-auto-review"
              "npm:@mzwing/pi-session-hub"
              "npm:@mzwing/pi-task-governor"
              "npm:@narumitw/pi-btw"
              "npm:@narumitw/pi-plan-mode"
              "npm:@narumitw/pi-usage"
              "npm:@pi-lab/notify"
              "npm:@tylerho/pi-ask-user-question"
              "npm:@upstash/context7-pi"
              "npm:pi-codex-goal"
              "npm:pi-markdown-preview"
              "npm:pi-nano-context"
              "npm:pi-openai-api-models-sync"
              "npm:pi-rtk-optimizer"
              "npm:pi-simplify"
              "npm:pi-smart-fetch"
              "npm:pi-web-access"
              "npm:pi-workspace-history"
              "npm:pi-wtf"
            ];
          };
        };
      };
    };
  };
}
