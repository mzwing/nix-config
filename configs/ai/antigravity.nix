let
  agentContext = import ../../data/agent-context.nix;
in {
  mzwing.configs."ai/antigravity" = {
    managesNixPackage = true;
    home = {
      config,
      inputs,
      lib,
      pkgs,
      system,
      type,
      ...
    }: let
      jsonFormat = pkgs.formats.json {};
      rtkPlugin = pkgs.runCommand "agy-rtk-plugin" {nativeBuildInputs = [pkgs.rtk];} ''
        HOME=$TMPDIR rtk init -g --agent antigravity
        cp -r $TMPDIR/.gemini/config/plugins/rtk $out
      '';
      # agy-codemode's bundled rules contradict agentContext.rules
      agyToolPlugins = pkgs.nur.repos.mzwing.agy-tool-plugins.overrideAttrs {
        postInstall = "rm -r $out/agy-codemode/rules";
      };
    in {
      home = {
        file = {
          ".gemini/config/plugins/rtk".source = rtkPlugin;
          ".gemini/config/plugins/agy-codemode".source = "${agyToolPlugins}/agy-codemode";
          ".gemini/config/plugins/agy-output-guard".source = "${agyToolPlugins}/agy-output-guard";
          ".gemini/config/plugins/agy-rehydrate".source = "${agyToolPlugins}/agy-rehydrate";
          ".gemini/antigravity-cli/plugins/agy-hud/config.json".source = jsonFormat.generate "agy-hud-config.json" {
            language = "zh-Hans";
            lineLayout = "expanded";
            display = {
              showTools = true;
              showSkills = true;
              showMcpActivity = true;
              showAgents = true;
              showTodos = true;
              showSessionName = true;
              showSessionTokens = true;
              showDuration = true;
              showEffortLevel = true;
              showOutputStyle = true;
              showCost = true;
              showSpeed = true;
              showConfigCounts = true;
              showAntigravityVersion = true;
              showMemoryUsage = true;
              showPromptCache = true;
              showAgentState = true;
              showExecutionMode = true;
              showSandbox = true;
              showArtifacts = true;
              showTaskCount = true;
              showPendingInput = true;
              showToolConfirmation = true;
              showPlanTier = true;
            };
          };
        };
        mutableJson.antigravityConfig = lib.mkIf (type == "desktop") {
          target = "${config.home.homeDirectory}/.gemini/config/config.json";
          settings.userSettings = {
            permissionGrantsV2Migrated = true;
            permissionPreset = "AGENT_PERMISSION_PRESET_TURBO";
            autoExecutionPolicy = "CASCADE_COMMANDS_AUTO_EXECUTION_EAGER";
            enableTerminalSandbox = false;
            nonWorkspaceFileAccessPolicy = "AGENT_SETTING_POLICY_ALLOW";
          };
          createIfMissing = true;
        };
        packages =
          [pkgs.rtk]
          ++ lib.optional (type == "desktop") inputs.llm-agents.packages.${system}.antigravity-hub;
      };
      programs.antigravity-cli = {
        enable = true;
        package = let
          agy = inputs.llm-agents.packages.${system}.antigravity-cli;
        in
          pkgs.symlinkJoin {
            name = "agy-wrapped-${agy.version}";
            paths = [agy];
            nativeBuildInputs = [pkgs.makeWrapper];
            # The self-updater would replace the pinned binary; rtk runs both the hook and the commands it rewrites
            postBuild = ''
              wrapProgram $out/bin/agy \
                --set AGY_CLI_DISABLE_AUTO_UPDATE true \
                --prefix PATH : ${lib.makeBinPath [pkgs.rtk]}
            '';
          };
        mutableSettings = true;
        context.AGENTS = ''
          ${agentContext.rules}
          When possible, ALWAYS use the builtin tools (like read_file, edit_file, etc.) instead of shell commands!

          ${agentContext.delegation}
        '';
        # agy checks permissions after rtk's hook has rewritten `git push` to `rtk git push`
        permissions.deny =
          lib.concatMap (cmd: [
            "command(${cmd})"
            "command(rtk ${cmd})"
            "command(rtk bypass ${cmd})"
          ]) [
            "git commit"
            "git push"
          ];
        settings = {
          agentMode = "accept-edits";
          altScreenMode = "always";
          toolPermission = "always-proceed";
          allowNonWorkspaceAccess = true;
          enableTerminalSandbox = false;
          statusLine = {
            type = "command";
            command = lib.getExe pkgs.nur.repos.mzwing.agy-hud;
            stack_with_default = false;
          };
        };
      };
    };
  };
}
