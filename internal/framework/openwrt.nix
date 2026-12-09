{
  config,
  inputs,
  lib,
  ...
}: let
  identities = import ../../data/identities.nix;
  secretPaths = lib.mapAttrs (_: entry: entry.file) (import ../../secrets/registry.nix);
  singBoxVersion = "1.15.0-alpha.16";
in {
  perSystem = {pkgs, ...}: let
    uciLib = pkgs.callPackage "${inputs.openwrt-nix}/nix" {};
    singBoxTarball = pkgs.fetchurl {
      url = "https://github.com/SagerNet/sing-box/releases/download/v${singBoxVersion}/sing-box-${singBoxVersion}-linux-arm64-musl.tar.gz";
      hash = "sha256-7bX/uqJPOBHsWIxC6N4mVDhK4qP11BHwP/0SUCdFUlg=";
    };

    mkDeployer = name: host: let
      uciJson =
        (uciLib.writeUci {
          imports =
            [
              {
                _module.args = {inherit identities;};
              }
            ]
            ++ host.modules;
        }).json;

      decryptSecrets =
        lib.concatImapStrings (
          idx: sec: let
            secretFile = secretPaths.${sec};
          in ''
            age -d -i "$age_identity" "${secretFile}" > "$work/secrets/${toString idx}.json"
          ''
        )
        host.secrets;

      hasSingBox = host.singBoxProfile != null;
      singBoxProfileName =
        if hasSingBox
        then host.singBoxProfile
        else "";

      singBoxHelpers = lib.optionalString hasSingBox ''
        report_sync_status() {
          local label="$1" expected_sha="$2" current_sha="$3"
          if [ "$current_sha" = "$expected_sha" ]; then
            printf '%s: up-to-date\n' "$label"
          else
            printf '%s: needs update (remote=%s local=%s)\n' "$label" "''${current_sha:-missing}" "$expected_sha"
          fi
        }

        stage_sing_box_file() {
          local local_file="$1" remote_path="$2" mode="$3" dir_mode="$4" expected_sha="$5" current_sha="$6"
          local remote_dir remote_tmp dir_cmd
          if [ "$current_sha" = "$expected_sha" ]; then
            return 0
          fi
          remote_dir="$(dirname "$remote_path")"
          remote_tmp="$remote_path.tmp"
          dir_cmd="mkdir -p '$remote_dir'"
          if [ -n "$dir_mode" ]; then
            dir_cmd="$dir_cmd && chmod '$dir_mode' '$remote_dir'"
          fi
          # shellcheck disable=SC2029
          ssh "''${ssh_opts[@]}" "$target" "$dir_cmd && (cat > '$remote_tmp' && [ \"\$(sha256sum '$remote_tmp' | cut -d' ' -f1)\" = '$expected_sha' ] && chmod '$mode' '$remote_tmp' && mv -f '$remote_tmp' '$remote_path') || { rm -f '$remote_tmp'; exit 1; }" < "$local_file"
          sing_box_changed=1
        }
      '';

      singBoxPrep = lib.optionalString hasSingBox ''
        if ! command -v sing-box-profile >/dev/null 2>&1; then
          echo "sing-box-profile not found in PATH; run 'just darwin' first" >&2
          exit 1
        fi
        sing-box-profile ${lib.escapeShellArg singBoxProfileName} "$work/sing-box-config.json"
        tar -xzf "${singBoxTarball}" --strip-components=1 -C "$work" "sing-box-${singBoxVersion}-linux-arm64-musl/sing-box"
        oauth_secret="$(age -d -i "$age_identity" "${secretPaths."tailscale/oauth-secret"}")"
        printf '%s?ephemeral=false&preauthorized=true\n' "$oauth_secret" > "$work/sing-box-tailscale.authkey"
        bin_sha="$(sha256sum "$work/sing-box" | cut -d' ' -f1)"
        cfg_sha="$(sha256sum "$work/sing-box-config.json" | cut -d' ' -f1)"
        authkey_sha="$(sha256sum "$work/sing-box-tailscale.authkey" | cut -d' ' -f1)"
        remote_hashes="$(ssh "''${ssh_opts[@]}" "$target" "sha256sum /usr/bin/sing-box /etc/sing-box/config.json /etc/sing-box/tailscale.authkey 2>/dev/null || true")"
        remote_bin_sha=""
        remote_cfg_sha=""
        remote_authkey_sha=""
        while read -r sum path; do
          case "$path" in
            /usr/bin/sing-box) remote_bin_sha="$sum" ;;
            /etc/sing-box/config.json) remote_cfg_sha="$sum" ;;
            /etc/sing-box/tailscale.authkey) remote_authkey_sha="$sum" ;;
          esac
        done <<< "$remote_hashes"
      '';

      singBoxDiff = lib.optionalString hasSingBox ''
        report_sync_status "sing-box binary (${singBoxVersion})" "$bin_sha" "$remote_bin_sha"
        report_sync_status "sing-box config" "$cfg_sha" "$remote_cfg_sha"
        report_sync_status "sing-box tailscale auth key" "$authkey_sha" "$remote_authkey_sha"
      '';

      singBoxStage = lib.optionalString hasSingBox ''
        sing_box_changed=0
        stage_sing_box_file "$work/sing-box" "/usr/bin/sing-box" 755 "" "$bin_sha" "$remote_bin_sha"
        stage_sing_box_file "$work/sing-box-config.json" "/etc/sing-box/config.json" 600 700 "$cfg_sha" "$remote_cfg_sha"
        stage_sing_box_file "$work/sing-box-tailscale.authkey" "/etc/sing-box/tailscale.authkey" 600 700 "$authkey_sha" "$remote_authkey_sha"
      '';

      singBoxPostDeploy = lib.optionalString hasSingBox ''
        ssh "''${ssh_opts[@]}" "$post_target" sh -s "''${sing_box_changed:-0}" <<'REMOTE_EOF'
        set -eu
        /etc/init.d/system reload
        /etc/init.d/sing-box enabled || /etc/init.d/sing-box enable
        if [ "$1" = "1" ] || ! /etc/init.d/sing-box running; then
          /etc/init.d/sing-box restart
        fi
        REMOTE_EOF
      '';

      migrationProbe = lib.escapeShellArg "test -f /tmp/.nuci-deploy-ok || { test ! -e /tmp/.uci-watchdog-pid && [ \"$(uci -q get system.@system[0].hostname)\" = ${lib.escapeShellArg host.hostname} ]; }";

      deployer = pkgs.writeShellApplication {
        name = "openwrt-${name}";
        runtimeInputs = [
          uciLib.nuci
          pkgs.age
          pkgs.coreutils
          pkgs.gnutar
          pkgs.gzip
          pkgs.jq
          pkgs.openssh
        ];
        text = ''
          umask 077
          if [ "$#" -lt 1 ]; then
            echo "usage: openwrt-${name} <compile|diff|deploy> [target] [nuci-flags...]" >&2
            exit 1
          fi

          action="$1"
          shift
          age_identity="''${AGE_IDENTITY:-$HOME/.ssh/agenix}"
          work="$(mktemp -d)"
          trap 'rm -rf "$work"' EXIT
          mkdir -p "$work/secrets" "$work/bin"
          cat > "$work/bin/ssh" <<'EOF'
          #!/bin/sh
          exec ${pkgs.openssh}/bin/ssh -o ConnectTimeout=5 "$@"
          EOF
          cat > "$work/bin/ssh-add" <<'EOF'
          #!/bin/sh
          # Keep nuci's lockout guard from appending unrelated agent keys like agenix when uci.sshKeys is already declared
          if [ "''${1:-}" = "-L" ] && ${pkgs.jq}/bin/jq -e '.sshKeys | length > 0' "${uciJson}" >/dev/null 2>&1; then
            exec ${pkgs.jq}/bin/jq -r '.sshKeys[]' "${uciJson}"
          fi
          exec ${pkgs.openssh}/bin/ssh-add "$@"
          EOF
          chmod +x "$work/bin/ssh" "$work/bin/ssh-add"
          export PATH="$work/bin:$PATH"

          decrypt_secrets() {
            if [ ! -r "$age_identity" ]; then
              echo "missing age identity: $age_identity" >&2
              exit 1
            fi
            ${decryptSecrets}
          }

          ${singBoxHelpers}

          case "$action" in
            compile)
              if [ "''${1:-}" = "--no-secrets" ]; then
                shift
                exec nuci compile "${uciJson}" --no-sops "$@"
              fi
              decrypt_secrets
              exec nuci compile "${uciJson}" --no-sops --secrets-dir "$work/secrets" "$@"
              ;;
            diff | deploy)
              default_target=${lib.escapeShellArg host.target}
              if [ "$#" -gt 0 ] && [ "''${1#-}" = "$1" ]; then
                target="$1"
                shift
              else
                target="$default_target"
              fi
              decrypt_secrets

              ssh_opts=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
              prev=""
              for arg in "$@"; do
                case "$prev" in
                  -p | --port)
                    ssh_opts+=(-p "$arg")
                    prev=""
                    continue
                    ;;
                  -i | --identity)
                    ssh_opts+=(-i "$arg")
                    prev=""
                    continue
                    ;;
                esac
                case "$arg" in
                  -p | --port | -i | --identity)
                    prev="$arg"
                    ;;
                  --port=*)
                    ssh_opts+=(-p "''${arg#*=}")
                    ;;
                  --identity=*)
                    ssh_opts+=(-i "''${arg#*=}")
                    ;;
                esac
              done

              ${singBoxPrep}

              if [ "$action" = "diff" ]; then
                nuci diff "${uciJson}" --target "$target" --no-sops --secrets-dir "$work/secrets" "$@"
                ${singBoxDiff}
                exit 0
              fi

              ${singBoxStage}
              nuci_deploy=(nuci deploy "${uciJson}" --target "$target" --no-sops --secrets-dir "$work/secrets" "$@")
              post_target="$target"
              if [ "$target" = "$default_target" ]; then
                "''${nuci_deploy[@]}"
              else
                # Poll the configured target during initial subnet migration because nuci keeps waiting on the old IP until rollback
                "''${nuci_deploy[@]}" &
                nuci_pid=$!
                migrated=0
                while kill -0 "$nuci_pid" 2>/dev/null; do
                  if ssh -o ConnectTimeout=5 -o BatchMode=yes "''${ssh_opts[@]}" "$default_target" ${migrationProbe} 2>/dev/null; then
                    migrated=1
                    kill "$nuci_pid" 2>/dev/null || true
                    wait "$nuci_pid" 2>/dev/null || true
                    break
                  fi
                  sleep 2
                done
                if [ "$migrated" -eq 1 ]; then
                  post_target="$default_target"
                  ssh "''${ssh_opts[@]}" "$post_target" 'if [ -f /tmp/.uci-watchdog-pid ]; then kill "$(cat /tmp/.uci-watchdog-pid)" 2>/dev/null || true; fi; rm -rf /etc/.uci-rollback-backup /etc/init.d/nuci_rollback /etc/rc.d/S15nuci_rollback /tmp/.uci-watchdog-pid /tmp/.nuci-deploy-ok /tmp/deploy.sh'
                else
                  wait "$nuci_pid"
                fi
              fi

              ${singBoxPostDeploy}
              ;;
            *)
              echo "unknown action '$action' (expected compile, diff, or deploy)" >&2
              exit 1
              ;;
          esac
        '';
      };
    in
      deployer.overrideAttrs (old: {
        passthru =
          (old.passthru or {})
          // {
            json = uciJson;
            inherit (uciLib) nuci;
            inherit host;
          };
      });
  in {
    legacyPackages.openwrt = lib.mapAttrs mkDeployer config.mzwing.hosts.openwrt;
  };
}
