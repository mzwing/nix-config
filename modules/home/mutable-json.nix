{
  config,
  lib,
  pkgs,
  ...
}: {
  options.home.mutableJson = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options = {
        target = lib.mkOption {type = lib.types.str;};
        settings = lib.mkOption {type = lib.types.attrs;};
        mode = lib.mkOption {
          type = lib.types.str;
          default = "0600";
        };
        createIfMissing = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };
      };
    });
    default = {};
  };

  config.home.activation =
    lib.mapAttrs (_: entry:
      lib.hm.dag.entryAfter ["writeBoundary"] ''
        target=${lib.escapeShellArg entry.target}
        if [[ -f $target ]]${lib.optionalString entry.createIfMissing " || [[ ! -e $target ]]"}; then
          ${lib.optionalString entry.createIfMissing ''run mkdir -p "$(dirname "$target")"''}
          run ${pkgs.writeShellScript "merge-mutable-json" ''
          set -e
          umask 077
          ${lib.optionalString entry.createIfMissing ''[[ -f $1 ]] || printf '{}\n' > "$1"''}
          ${lib.getExe pkgs.jq} --argjson settings ${lib.escapeShellArg (builtins.toJSON entry.settings)} '. * $settings' "$1" > "$1.tmp"
          chmod ${lib.escapeShellArg entry.mode} "$1.tmp"
          mv "$1.tmp" "$1"
        ''} "$target"
        fi
      '')
    config.home.mutableJson;
}
