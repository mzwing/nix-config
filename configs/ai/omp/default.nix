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
          default = "magpie/auto/claude-opus-5-5:high";
          slow = "magpie/auto/claude-opus-5-5:xhigh";
          plan = "magpie/auto/claude-opus-5-5:xhigh";
          task = "magpie/auto/gpt-6.1-terra:high";
          smol = "magpie/auto/gpt-6.1-terra:high";
          docs = "magpie/auto/gemini-4-hydrogen:high";
          commit = "magpie/auto/deepseek-v4.1-flash:low";
          tiny = "magpie/auto/deepseek-v4.1-flash:low";
          security = "magpie/auto/glm-5.3:max";
          sonic = "magpie/auto/gpt-6.1-terra:medium";
        };
        sensitive = {
          default = "magpie/auto/kimi-k3.1-pro:xhigh";
          slow = "magpie/auto/kimi-k3.1-pro:xhigh";
          plan = "magpie/auto/kimi-k3.1-pro:xhigh";
          task = "magpie/auto/deepseek-v4.1-flash:high";
          smol = "magpie/auto/deepseek-v4.1-flash:high";
          docs = "magpie/auto/kimi-k3.1-pro:xhigh";
          commit = "magpie/auto/deepseek-v4.1-flash:xhigh";
          tiny = "magpie/auto/deepseek-v4.1-flash:xhigh";
          security = "magpie/auto/deepseek-v4.1-flash:xhigh";
          sonic = "magpie/auto/deepseek-v4.1-flash:medium";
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
                "magpie/auto/glm-5.3-flash"
                "magpie/auto/hy4flash-free"
              ];
              "magpie/auto/gemini-4-hydrogen" = ["magpie/auto/claude-opus-5-5:xhigh"];
              "magpie/auto/kimi-k3.1-pro" = ["magpie/auto/deepseek-v4.1-flash"];
              "magpie/auto/deepseek-v4.1-flash" = [
                "magpie/auto/glm-5.3-flash"
                "magpie/auto/hy4flash-free"
              ];
              "magpie/auto/glm-5.3-flash" = ["magpie/auto/hy4flash-free"];
              "magpie/auto/hy4flash-free" = [];
            };
          };
          task = {
            agentModelOverrides = {
              security-reviewer = ["@security"];
              sonic = ["@sonic"];
            };
            agentSoftRequestBudget.sonic = 40;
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
