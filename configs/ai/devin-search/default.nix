let
  rule = builtins.readFile ./_data/rule.md;
in {
  mzwing.configs."ai/devin-search" = {
    triggers = [
      "ai/devin-search"
      "devin-search"
      "devin-search-mcp"
    ];
    managesNixPackage = true;

    nixos = {
      lib,
      secrets,
      type,
      username,
      ...
    }: {
      age.secrets.devin-token = lib.mkIf (type == "server") {
        file = secrets."devin/token";
        owner = username;
      };
    };

    home = {
      config,
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      type,
      ...
    }: let
      unwrapped = pkgs.nur.repos.mzwing.devin-search-mcp;
      tokenPath =
        if type == "server"
        then osConfig.age.secrets.devin-token.path
        else config.age.secrets.devin-token.path;
      devinSearchMcp = pkgs.symlinkJoin {
        inherit (unwrapped) meta;
        name = "devin-search-mcp-wrapped-${lib.getVersion unwrapped}";
        paths = [unwrapped];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = ''
          # agenix spells the darwin secrets directory as a command substitution, so defer it to runtime
          wrapProgram $out/bin/devin-search-mcp \
            --run ${lib.escapeShellArg ''export DEVIN_TOKEN_FILE="''${DEVIN_TOKEN_FILE:-${tokenPath}}"''}
        '';
      };
    in {
      age.secrets.devin-token = lib.mkIf (type != "server") (
        {file = secrets."devin/token";}
        # Containers run user agenix without guaranteeing XDG_RUNTIME_DIR in every shell
        // lib.optionalAttrs (type == "container") {path = "${osConfig.age.secretsDir}/devin-token";}
      );

      home.packages = [devinSearchMcp];

      programs = {
        mcp.servers.devin-search = lib.mkIf (hasSoftware "mcp") {
          command = lib.getExe devinSearchMcp;
          args = ["mcp"];
        };
        antigravity-cli = {
          context.AGENTS = lib.mkIf (hasSoftware "antigravity") (lib.mkAfter rule);
          mcpServers.devin-search = lib.mkIf (hasSoftware "antigravity" && hasSoftware "mcp") {
            forceAllToolsEager = true;
            tools = {
              devin_code_search.eager = true;
              devin_web_search.eager = true;
            };
          };
        };
        claude-code.context = lib.mkIf (hasSoftware "claude-code") (lib.mkAfter rule);
        omp.rules.devin-search = lib.mkIf (hasSoftware "omp") ''
          ---
          alwaysApply: true
          agents: [main, scout, task, sonic, expert]
          ---

          ${rule}
        '';
        pi-coding-agent.context = lib.mkIf (hasSoftware "pi-coding-agent") (lib.mkAfter rule);
        zcode.context = lib.mkIf (hasSoftware "zcode") (lib.mkAfter rule);
      };
    };
  };
}
