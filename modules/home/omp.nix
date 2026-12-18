{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.omp;
  jsonFormat = pkgs.formats.json {};
  yamlFormat = pkgs.formats.yaml {};
in {
  options.programs.omp = {
    plugins = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    bunPackage = lib.mkPackageOption pkgs "bun" {};
    pluginSettings = lib.mkOption {
      type = lib.types.attrsOf jsonFormat.type;
      default = {};
    };
    context = lib.mkOption {
      type = lib.types.lines;
      default = "";
    };
    rules = lib.mkOption {
      type = lib.types.attrsOf (lib.types.either lib.types.path lib.types.lines);
      default = {};
    };
    agentsDir = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
    };
    providers = lib.mkOption {
      type = lib.types.attrsOf yamlFormat.type;
      default = {};
    };
    enableMcpIntegration = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };

  config = lib.mkIf (cfg.enable or false) {
    home.activation.ompPlugins = lib.hm.dag.entryAfter ["linkGeneration"] ''
      (
        export PATH=${lib.makeBinPath [
        cfg.package
        cfg.bunPackage
        pkgs.jq
      ]}:$PATH
        for plugin in $(omp plugin list --json | jq -r --argjson declared ${lib.escapeShellArg (builtins.toJSON cfg.plugins)} '.npm[].name | select(IN($declared[]) | not)'); do
          run omp plugin uninstall "$plugin"
        done
        ${lib.optionalString (cfg.plugins != []) ''run omp plugin install ${lib.escapeShellArgs cfg.plugins} || warnEcho "omp plugin install failed; the next activation retries it."''}
      )
    '';
    home.file =
      (lib.mapAttrs' (name: value: lib.nameValuePair ".omp/agent/plugins/${name}/config.json" {source = jsonFormat.generate "omp-plugin-${name}-config.json" value;}) cfg.pluginSettings)
      // (lib.mapAttrs' (name: value:
          lib.nameValuePair ".omp/agent/rules/${name}.md" (
            if builtins.isPath value || lib.isDerivation value || (builtins.isString value && builtins.hasContext value && lib.hasPrefix builtins.storeDir value)
            then {source = value;}
            else {text = value;}
          ))
        cfg.rules)
      // lib.optionalAttrs (cfg.context != "") {".omp/agent/AGENTS.md".text = cfg.context;}
      // lib.optionalAttrs (cfg.agentsDir != null) {
        ".omp/agent/agents" = {
          source = cfg.agentsDir;
          recursive = true;
        };
      }
      // lib.optionalAttrs (cfg.providers != {}) {".omp/agent/models.yml".source = yamlFormat.generate "omp-models.yml" {inherit (cfg) providers;};}
      // lib.optionalAttrs (cfg.enableMcpIntegration && (config.programs.mcp.servers or {}) != {}) {".omp/agent/mcp.json".source = config.xdg.configFile."mcp/mcp.json".source;};
  };
}
