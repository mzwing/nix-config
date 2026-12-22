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
        secretStrings = lib.mkOption {
          type = lib.types.listOf (lib.types.submodule {
            options = {
              path = lib.mkOption {type = lib.types.nonEmptyListOf lib.types.str;};
              file = lib.mkOption {type = lib.types.str;};
            };
          });
          default = [];
        };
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
          ${
            if entry.secretStrings == []
            then ''${lib.getExe pkgs.jq} --argjson settings ${lib.escapeShellArg (builtins.toJSON entry.settings)} '. * $settings' "$1" > "$1.tmp"''
            else ''
              jq_args=(--argjson settings ${lib.escapeShellArg (builtins.toJSON entry.settings)})
              jq_filter='. * $settings'
              # Darwin agenix paths use $(getconf ...), so expand inside double quotes
              ${lib.concatImapStringsSep "\n" (index: secret: ''
                  secret_file="${secret.file}"
                  jq_args+=(--argjson path${toString index} ${lib.escapeShellArg (builtins.toJSON secret.path)})
                  if [[ -f $secret_file ]]; then
                    jq_args+=(--rawfile secret${toString index} "$secret_file")
                    jq_filter+=' | setpath($path${toString index}; $secret${toString index} | sub("\n+$"; ""))'
                  else
                    echo "merge-mutable-json: skipping missing secret file: $secret_file; clearing managed key" >&2
                    jq_filter+=' | delpaths([$path${toString index}])'
                  fi
                '')
                entry.secretStrings}
              ${lib.getExe pkgs.jq} "''${jq_args[@]}" "$jq_filter" "$1" > "$1.tmp"
            ''
          }
          chmod ${lib.escapeShellArg entry.mode} "$1.tmp"
          mv "$1.tmp" "$1"
        ''} "$target"
        fi
      '')
    config.home.mutableJson;
}
