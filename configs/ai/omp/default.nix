let
  agentContext = import ../../../data/agent-context.nix;
in {
  mzwing.configs."ai/omp" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      inherit (config.mzwing.magpie) gateway;
      ompPkg = pkgs.symlinkJoin {
        name = "omp-wrapped-${pkgs.omp.version}";
        paths = [pkgs.omp];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = ''
          wrapProgram $out/bin/omp --suffix PATH : ${lib.makeBinPath [pkgs.python3]}
        '';
      };
      teams = {
        default = {
          default = "google-ai-ultra/gemini-4-carbon:medium";
          plan = "google-ai-ultra/gemini-4-carbon:medium";
          slow = "google-ai-ultra/gemini-helium:xhigh";
          task = "google-ai-ultra/gemini-helium:xhigh";
          smol = "google-ai-ultra/gemini-helium:xhigh";
          docs = "google-ai-ultra/gemini-helium:xhigh";
          sonic = "google-ai-ultra/gemini-helium:xhigh";
          reviewer = "magpie/auto/gpt-6.3-astra:xhigh";
          security = "magpie/auto/gpt-6.3-astra:xhigh";
          commit = "magpie/auto/deepseek-v4.1-flash:low";
          tiny = "magpie/auto/deepseek-v4.1-flash:low";
        };
        modeltrain = {
          default = "google-ai-ultra/gemini-4-neon:xhigh";
          plan = "google-ai-ultra/gemini-4-neon:xhigh";
          slow = "google-ai-ultra/gemini-helium:xhigh";
          task = "google-ai-ultra/gemini-helium:xhigh";
          smol = "google-ai-ultra/gemini-helium:xhigh";
          docs = "google-ai-ultra/gemini-helium:xhigh";
          sonic = "google-ai-ultra/gemini-helium:xhigh";
          reviewer = "magpie/auto/gpt-6.3-astra:xhigh";
          security = "magpie/auto/gpt-6.3-astra:xhigh";
          commit = "magpie/auto/deepseek-v4.1-flash:low";
          tiny = "magpie/auto/deepseek-v4.1-flash:low";
        };
        sensitive = {
          default = "magpie/auto/kimi-k3.1-pro:high";
          plan = "magpie/auto/kimi-k3.1-pro:high";
          docs = "magpie/auto/kimi-k3.1-pro:high";
          reviewer = "magpie/auto/kimi-k3.1-pro:high";
          slow = "magpie/auto/glm-5.4:max";
          security = "magpie/auto/glm-5.4:max";
          task = "magpie/auto/kimi-k3.2-flash:high";
          smol = "magpie/auto/kimi-k3.2-flash:high";
          sonic = "magpie/auto/deepseek-v4.1-flash:medium";
          commit = "magpie/auto/deepseek-v4.1-flash:low";
          tiny = "magpie/auto/deepseek-v4.1-flash:low";
        };
      };
    in {
      programs.magic-context = {
        enable = true;
        settings = {
          historian.omp = {
            model = {
              model = "magpie/auto/gpt-6.2-sol";
              thinking_level = "high";
            };
            fallback_models = [
              {
                model = "magpie/auto/deepseek-v4.1-flash";
                thinking_level = "high";
              }
            ];
          };
          dreamer.omp = {
            model = {
              model = "magpie/auto/deepseek-v4.1-flash";
              thinking_level = "high";
            };
            fallback_models = [
              {
                model = "magpie/auto/gpt-6.2-sol";
                thinking_level = "high";
              }
            ];
            tasks =
              lib.genAttrs [
                "curate"
                "retrospective"
                "review-user-memories"
              ] (_: {
                model = {
                  model = "magpie/auto/gpt-6.2-sol";
                  thinking_level = "high";
                };
                fallback_models = [
                  {
                    model = "magpie/auto/deepseek-v4.1-flash";
                    thinking_level = "high";
                  }
                ];
              });
          };
        };
      };
      programs.omp = {
        enable = true;
        package = ompPkg;
        plugins = ["@cortexkit/pi-magic-context"];
        context = ''
          ${agentContext.rules}

          When possible, ALWAYS use the builtin tools (like read, edit, etc.) instead of shell commands!

          NEVER overthinking!

          ${agentContext.delegation}
        '';
        rules = {
          conventions = ''
            ---
            alwaysApply: true
            agents: [task, sonic, expert, docs-writer]
            ---

            ${agentContext.rules}

            ${agentContext.delegation}
          '';
          director = ./_data/rules/director.md;
          worker = ./_data/rules/worker.md;
          vibe-jj-director = lib.mkIf (hasSoftware "jujutsu") ./_data/rules/vibe-jj-director.md;
          vibe-jj-worker = lib.mkIf (hasSoftware "jujutsu") ./_data/rules/vibe-jj-worker.md;
        };
        agentsDir = ./_data/agents;
        providers.magpie = {
          api = "openai-completions";
          apiKey =
            if gateway.keyFile == null
            then "magpie-omp"
            else "!cat ${gateway.keyFile}";
          inherit (gateway) baseUrl;
          authHeader = true;
          discovery = {
            type = "openai-models-list";
            timeoutMs = 60000;
          };
        };
        settings = {
          setupVersion = 2;
          compaction.enabled = false;
          memory.backend = "off";
          modelRoles = teams.default;
          modelPresets = lib.mapAttrs (_: modelRoles: {inherit modelRoles;}) teams;
          defaultThinkingLevel = "xhigh";
          symbolPreset = "nerd";
          edit.mode = "apply_patch";
          retry = {
            enabled = true;
            maxRetries = 3;
            fallbackOn = "usage-limit";
            fallbackChains = {
              default = [
                "magpie/auto/gpt-6.2-sol"
                "magpie/auto/kimi-k3.1-pro"
              ];
              smol = ["magpie/auto/deepseek-v4.1-flash"];
              sonic = [
                "magpie/auto/deepseek-v4.1-flash"
                "magpie/auto/kimi-k3.2-flash"
                "magpie/auto/hy4flash-free"
              ];
              "magpie/auto/gemini-4-hydrogen" = ["magpie/auto/claude-opus-5-5:xhigh"];
              "magpie/auto/kimi-k3.1-pro" = ["magpie/auto/deepseek-v4.1-flash"];
              "magpie/auto/deepseek-v4.1-flash" = [
                "magpie/auto/kimi-k3.2-flash"
                "magpie/auto/hy4flash-free"
              ];
              "magpie/auto/kimi-k3.2-flash" = ["magpie/auto/hy4flash-free"];
              "magpie/auto/hy4flash-free" = [];
            };
          };
          task = {
            agentModelOverrides = {
              reviewer = ["@reviewer"];
              security-reviewer = ["@security"];
              sonic = ["@sonic"];
            };
            agentSoftRequestBudget.sonic = 40;
            capEffortAtParent = false;
            perCallModel = "on";
            showResolvedModelBadge = true;
          };
          tools.approvalMode = "yolo";
          bash.patterns = [
            {
              match = "git commit*";
              approval = "deny";
            }
            {
              match = "git push*";
              approval = "deny";
            }
          ];
        };
      };
    };
  };
}
