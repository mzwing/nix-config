{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.claude-code;
  jsonFormat = pkgs.formats.json {};
  declaredIds = map (entry: entry.id) (builtins.attrValues cfg.marketplacePlugins);
in {
  options.programs.claude-code = {
    pluginSettings = lib.mkOption {
      type = lib.types.attrsOf jsonFormat.type;
      default = {};
    };
    marketplacePlugins = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({name, ...}: {
        options = {
          id = lib.mkOption {
            type = lib.types.str;
            default = name;
          };
          plugin = lib.mkOption {type = lib.types.str;};
          marketplace = lib.mkOption {type = lib.types.str;};
          enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
          };
        };
      }));
      default = {};
    };
  };
  config = lib.mkIf cfg.enable {
    home.file = lib.mapAttrs' (name: value: lib.nameValuePair "${cfg.configDir}/plugins/${name}/config.json" {source = jsonFormat.generate "claude-plugin-${name}-config.json" value;}) cfg.pluginSettings;
    programs.claude-code.mutableSettings = lib.mkIf (cfg.marketplacePlugins != {}) (lib.mkDefault true);
    home.activation.claudeCodeMarketplacePlugins = lib.mkIf (cfg.marketplacePlugins != {}) (lib.hm.dag.entryAfter ["writeBoundary"] ''
      (
        export PATH=${lib.makeBinPath [
        cfg.finalPackage
        pkgs.bun
        pkgs.jq
      ]}:$PATH
        installed=$(claude plugin list --json)
        for id in $(jq -r --argjson declared ${lib.escapeShellArg (builtins.toJSON declaredIds)} '.[] | .id | select(IN($declared[]) | not)' <<< "$installed"); do
          run claude plugin uninstall "$id"
        done
        ${lib.concatMapStringsSep "\n" (entry: ''
        if ! jq -e --arg id ${lib.escapeShellArg entry.id} 'any(.[]; .id == $id)' <<< "$installed" >/dev/null; then
          run claude plugin install ${lib.escapeShellArg entry.plugin} --marketplace ${lib.escapeShellArg entry.marketplace}
        fi
        run claude plugin ${
          if entry.enable
          then "enable"
          else "disable"
        } ${lib.escapeShellArg entry.id}
      '') (builtins.attrValues cfg.marketplacePlugins)}
      )
    '');
  };
}
