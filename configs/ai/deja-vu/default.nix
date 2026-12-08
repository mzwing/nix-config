{
  mzwing.configs."ai/deja-vu" = {
    managesNixPackage = true;
    home = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      dejaExe = lib.getExe pkgs.deja-vu;
      antigravityPlugin =
        pkgs.runCommand "agy-deja-plugin" {
          pluginJson = builtins.toJSON {
            name = "deja";
            description = "Session history recall rules and lifecycle hooks powered by deja-vu.";
          };
          hooksJson = builtins.toJSON {
            deja-recall = {
              PreInvocation = [
                {
                  type = "command";
                  command = "DEJA_NO_UPDATE_NOTICE=1 DEJA_RECALL=off ${dejaExe} hook-antigravity";
                  timeout = 10;
                }
              ];
              Stop = [
                {
                  type = "command";
                  command = "DEJA_NO_UPDATE_NOTICE=1 DEJA_RECALL=off ${dejaExe} hook-session-end --json";
                  timeout = 10;
                }
              ];
            };
          };
          passAsFile = [
            "pluginJson"
            "hooksJson"
          ];
        } ''
          install -Dm644 "$pluginJsonPath" "$out/plugin.json"
          install -Dm644 "$hooksJsonPath" "$out/hooks.json"
          install -Dm644 ${./_data/antigravity-rule.md} "$out/rules/AGENTS.md"
        '';
    in {
      home = {
        packages = [pkgs.deja-vu];
        sessionVariables = {
          DEJA_NO_UPDATE_NOTICE = "1";
          DEJA_RECALL = "off";
        };
        file.".gemini/config/plugins/deja" = lib.mkIf (hasSoftware "antigravity") {
          source = antigravityPlugin;
        };
      };
      programs = {
        mcp.servers.deja = lib.mkIf (hasSoftware "mcp") {
          command = dejaExe;
          args = ["mcp"];
          env.DEJA_NO_UPDATE_NOTICE = "1";
        };
        antigravity-cli.mcpServers.deja = lib.mkIf (hasSoftware "antigravity" && hasSoftware "mcp") {
          forceAllToolsEager = true;
          tools.deja.eager = true;
        };
        agent-skills.skills.enable = lib.mkIf (hasSoftware "skills") ["deja-search"];
        omp.rules.deja-vu = lib.mkIf (hasSoftware "omp") ./_data/omp-rule.md;
      };
    };
  };
}
