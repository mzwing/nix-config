{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.cnbWorkspace;
  snapshot = cfg.snapshot;
  sync = cfg.syncthingWait;
  excludes = lib.concatMapStringsSep " " (path: "--exclude=${lib.escapeShellArg path}") snapshot.excludes;
  recipients = lib.concatMapStringsSep " " (key: "-r ${lib.escapeShellArg key}") snapshot.recipients;
  vscodeServer = pkgs.linkFarm "vscode-server" (lib.mapAttrsToList (name: extensions: {
      name =
        if name == "default"
        then "extensions/extensions.json"
        else lib.concatStringsSep "/" ["data" "User" "profiles" name "extensions.json"];
      path = pkgs.writeText "${name}-extensions.json" (builtins.toJSON (map (ext: removeAttrs (pkgs.vscode-utils.toExtensionJsonEntry ext) ["relativeLocation"]) extensions));
    })
    cfg.vscodeServer.profiles);
in {
  options.services.cnbWorkspace = {
    enable = lib.mkEnableOption "CNB NixOS container workspace compatibility and lifecycle helpers";
    user = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "Workspace login user.";
    };
    vscodeServer = {
      serverDir = lib.mkOption {
        type = lib.types.str;
        default = "/root/.vscode-server";
        description = "Directory where CNB mounts the VS Code Remote-SSH server.";
      };
      profiles = lib.mkOption {
        type = lib.types.attrsOf (lib.types.listOf lib.types.package);
        default = {};
        description = "Extension lists keyed by profile name (use default for the root profile).";
      };
    };
    agenixUnlock = {
      enable = lib.mkEnableOption "agenix-unlock command that writes an injected age key and starts user agenix";
      envVar = lib.mkOption {
        type = lib.types.str;
        default = "AGENIX_KEY";
        description = "Environment variable holding the private key.";
      };
      keyPath = lib.mkOption {
        type = lib.types.str;
        default = "/root/.ssh/agenix";
        description = "Destination path for the private key.";
      };
      startCommand = lib.mkOption {
        type = lib.types.str;
        default = "systemctl3 --user start agenix";
        description = "Command executed after installing the key.";
      };
    };
    snapshot = {
      enable = lib.mkEnableOption "workspace-snapshot command backed by the CNB OCI registry";
      packageName = lib.mkOption {
        type = lib.types.str;
        default = "workspace-snapshot";
        description = "OCI repository suffix and CLI command name.";
      };
      baseDir = lib.mkOption {
        type = lib.types.str;
        default = "/root";
        description = "Base directory containing the archived folder.";
      };
      folder = lib.mkOption {
        type = lib.types.str;
        default = "repos";
        description = "Folder under baseDir archived into the snapshot.";
      };
      excludes = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Anchored tar exclusion paths relative to baseDir.";
      };
      maxIgnoredFileSizeKiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 1024;
        description = "Size cap in KiB above which git-ignored files are omitted.";
      };
      identityPath = lib.mkOption {
        type = lib.types.str;
        default = "/root/.ssh/agenix";
        description = "Age identity used by restore.";
      };
      recipients = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Age or SSH public keys allowed to decrypt saved snapshots.";
      };
      registryDeleteTokenFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Bearer token file used to delete the old previous tag via the CNB API.";
      };
    };
    syncthingWait = {
      enable = lib.mkEnableOption "Syncthing pull/push barrier command for workspace pipelines";
      commandName = lib.mkOption {
        type = lib.types.str;
        default = "repos-sync-wait";
        description = "CLI binary name.";
      };
      folder = lib.mkOption {
        type = lib.types.str;
        default = "repos";
        description = "Syncthing folder ID to synchronize.";
      };
      peerDeviceId = lib.mkOption {
        type = lib.types.str;
        description = "Hub device ID whose connection and completion are awaited.";
      };
      guiAddress = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1:8384";
        description = "Syncthing REST GUI host:port.";
      };
      configXmlPath = lib.mkOption {
        type = lib.types.str;
        default = "/root/.local/state/syncthing/config.xml";
        description = "Path to Syncthing config.xml for API key lookup.";
      };
      pollInterval = lib.mkOption {
        type = lib.types.ints.positive;
        default = 30;
        description = "Seconds between status polls.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !snapshot.enable || snapshot.recipients != [];
        message = "services.cnbWorkspace.snapshot.recipients must not be empty when snapshot is enabled.";
      }
    ];
    services.openssh = {
      enable = lib.mkDefault true;
      # UsePAM=no needs libxcrypt for yescrypt password hashes
      package = pkgs.openssh.overrideAttrs (old: {
        buildInputs = old.buildInputs ++ [pkgs.libxcrypt];
      });
    };
    users.users.${cfg.user}.createHome = true;
    programs.nix-ld.enable = true;

    # CNB's 5.4 kernel cannot run systemd 262 tmpfiles, which needs statx mount IDs from 5.8
    system.activationScripts.ldso = ''
      mkdir -p /lib64
      ln -sfn ${config.environment.ldso} /lib64/ld-linux-x86-64.so.2
    '';
    # CNB expects Debian paths for bash and sshd
    system.activationScripts.debianPaths = lib.stringAfter ["binsh"] ''
      ln -sfn ${pkgs.bashInteractive}/bin/bash /bin/bash
      mkdir -p /usr/sbin
      ln -sfn ${config.services.openssh.package}/bin/sshd /usr/sbin/sshd
    '';

    environment.systemPackages =
      lib.optional (cfg.vscodeServer.profiles != {}) (pkgs.writeShellScriptBin "vscode-server-extensions" ''
        cp -rLT --no-preserve=mode ${vscodeServer} ${lib.escapeShellArg cfg.vscodeServer.serverDir}
      '')
      ++ lib.optional cfg.agenixUnlock.enable (pkgs.writeShellScriptBin "agenix-unlock" ''
        install -D -m 600 /dev/stdin ${lib.escapeShellArg cfg.agenixUnlock.keyPath} <<<"''$${cfg.agenixUnlock.envVar}"
        exec ${cfg.agenixUnlock.startCommand}
      '')
      ++ lib.optional snapshot.enable (pkgs.writeShellApplication {
        name = snapshot.packageName;
        runtimeInputs = with pkgs; [
          age
          crane
          curl
          fd
          git
          gnutar
          zstd
        ];
        text = ''
          pkg_name=${lib.escapeShellArg snapshot.packageName}
          ref="$CNB_DOCKER_REGISTRY/$CNB_REPO_SLUG_LOWERCASE/$pkg_name"
          # Only a workspace that restored the snapshot may replace it, or a failed restore would save an empty tree over it
          restored="/run/$pkg_name-restored"
          base=${lib.escapeShellArg snapshot.baseDir}
          folder=${lib.escapeShellArg snapshot.folder}
          crane auth login "$CNB_DOCKER_REGISTRY" -u "$CNB_TOKEN_USER_NAME" --password-stdin <<<"$CNB_TOKEN"

          case "''${1:-}" in
            restore)
              crane export "$ref:latest" - | tar -xOf - snapshot | age -d -i ${lib.escapeShellArg snapshot.identityPath} | zstd -d | tar -x -C "$base" --anchored --no-wildcards ${excludes}
              touch "$restored"
              ;;
            save)
              if [ ! -e "$restored" ]; then
                echo "${snapshot.packageName}: this workspace restored nothing, so the snapshot stays as it is" >&2
                exit 1
              fi
              dir=$(mktemp -d)
              # Keep large ignored files and devenv state out while preserving small ignored files
              fd -HI --prune --base-directory "$base" '^\.git$' "$folder" | while read -r gitdir; do
                repo=$(dirname "$gitdir")
                git -C "$base/$repo" ls-files -z --others --ignored --exclude-standard --directory | while IFS= read -r -d "" path; do
                  if [[ ''${path%/} =~ (^|/)\.(devenv|direnv)$ ]] || [ "$(du -sk "$base/$repo/$path" | cut -f1)" -gt ${toString snapshot.maxIgnoredFileSizeKiB} ]; then
                    echo "$repo/''${path%/}"
                  fi
                done
              done >"$dir/excludes"
              tar -C "$base" --anchored --no-wildcards ${excludes} -X "$dir/excludes" -cf - "$folder" | zstd -T0 | age ${recipients} >"$dir/snapshot"
              tar -C "$dir" -cf "$dir/layer.tar" snapshot
              old_latest=$(crane digest "$ref:latest")
              crane append -f "$dir/layer.tar" -t "$ref:latest"
              ${lib.optionalString (snapshot.registryDeleteTokenFile != null) ''
            # The registry refuses deletes by digest; deleting a snapshot's only tag through the API deletes it
            curl -fsS -X DELETE -H "Authorization: Bearer $(<${lib.escapeShellArg snapshot.registryDeleteTokenFile})" -H 'Accept: application/vnd.cnb.api+json' "$CNB_API_ENDPOINT/$CNB_REPO_SLUG/-/packages/docker/''${CNB_REPO_SLUG_LOWERCASE##*/}%2F$pkg_name/-/tag/previous"
          ''}
              # The one just replaced stays as a fallback
              crane tag "$ref@$old_latest" previous
              rm -r "$dir"
              ;;
            *)
              echo "usage: ${snapshot.packageName} restore|save" >&2
              exit 2
              ;;
          esac
        '';
      })
      ++ lib.optional sync.enable (pkgs.writeShellApplication {
        name = sync.commandName;
        runtimeInputs = with pkgs; [
          curl
          jq
          xmlstarlet
        ];
        text = ''
          case "''${1:-}" in
            pull|push) ;;
            *)
              echo "usage: ${sync.commandName} pull|push" >&2
              exit 2
              ;;
          esac

          hub_id=${lib.escapeShellArg sync.peerDeviceId}
          folder=${lib.escapeShellArg sync.folder}
          api_key=$(xmlstarlet sel -t -v /configuration/gui/apikey ${lib.escapeShellArg sync.configXmlPath})
          api=${lib.escapeShellArg "http://${sync.guiAddress}/rest"}

          if [ "$1" = push ]; then
            echo "${sync.commandName}: scanning $folder"
            curl -fsS -X POST -H "X-API-Key: $api_key" "$api/db/scan?folder=$folder"
          fi

          while :; do
            connections=$(curl -fsS -H "X-API-Key: $api_key" "$api/system/connections")
            status=$(curl -fsS -H "X-API-Key: $api_key" "$api/db/status?folder=$folder")
            connected=$(jq -r --arg hub_id "$hub_id" '.connections[$hub_id].connected' <<<"$connections")
            if [ "$1" = pull ]; then
              echo "${sync.commandName}: hub connected=$connected, $(jq -c '{state, needTotalItems, globalTotalItems}' <<<"$status")"
              if [ "$connected" = true ] && jq -e '.state == "idle" and .needTotalItems == 0 and .globalTotalItems > 0' <<<"$status" >/dev/null; then
                break
              fi
            else
              completion=$(curl -fsS -H "X-API-Key: $api_key" "$api/db/completion?folder=$folder&device=$hub_id")
              echo "${sync.commandName}: hub connected=$connected, $(jq -c '{state}' <<<"$status"), $(jq -c '{completion, needItems, remoteState}' <<<"$completion")"
              if [ "$connected" = true ] && jq -e '.state == "idle"' <<<"$status" >/dev/null && jq -e '.completion == 100 and .needItems == 0 and .remoteState == "valid"' <<<"$completion" >/dev/null; then
                break
              fi
            fi
            sleep ${toString sync.pollInterval}
          done
        '';
      });
  };
}
