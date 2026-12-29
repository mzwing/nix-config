let
  agentContext = import ../../data/agent-context.nix;
in {
  mzwing.configs."ai/claude-code" = {
    managesNixPackage = true;
    home = {
      lib,
      pkgs,
      ...
    }: {
      programs.claude-code = {
        enable = true;
        package = pkgs.claude-code;
        context = ''
          ${agentContext.rules}
          ${agentContext.delegation}
        '';
        plugins = {inherit (pkgs.nur.repos.mzwing) claude-hud;};
        pluginSettings.claude-hud = {
          language = "zh-Hans";
          lineLayout = "expanded";
          display = {
            showTools = true;
            showSkills = true;
            showMcp = true;
            showAgents = true;
            showTodos = true;
            showSessionName = true;
            showSessionTokens = true;
            showDuration = true;
            showCompactions = true;
            showEffortLevel = true;
            showOutputStyle = true;
            showAdvisor = true;
            showCost = true;
            showRoutedCost = true;
            showSpeed = true;
            showConfigCounts = true;
            showAuth = true;
            showClaudeCodeVersion = true;
            showMemoryUsage = true;
            showPromptCache = true;
          };
        };
        mutableSettings = true;
        settings = {
          env = {
            CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
            CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
            DISABLE_ERROR_REPORTING = "1";
            DISABLE_FEEDBACK_COMMAND = "1";
            DISABLE_GROWTHBOOK = "1";
            DISABLE_TELEMETRY = "1";
            DO_NOT_TRACK = "1";
          };
          includeCoAuthoredBy = false;
          model = "opus[1m]";
          effortLevel = "high";
          theme = "dark";
          outputStyle = "concise";
          tui = "fullscreen";
          permissions.defaultMode = "auto";
          statusLine = {
            type = "command";
            command = lib.getExe pkgs.claude-hud-wrapped;
          };
        };
      };
    };
  };
}
