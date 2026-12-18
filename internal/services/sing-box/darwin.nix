{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) profileFor ageName ageSecrets subsCheckSecrets clientFragments collectSecretRefs;
  mkCtlCommand = import ./_ctl.nix {inherit lib;};
in {
  config.mzwing.internal."services/sing-box/darwin" = {
    darwin = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      package = pkgs.nur.repos.mzwing.hiddify-sing-box-alpha;
    in {
      config = lib.mkIf (hasSoftware "sing-box" && config.mzwing.sing-box.profileDir != null) {
        environment.systemPackages = [package];
        mzwing.ci.packages = [package];
        launchd.daemons.sing-box = {
          script = ''
            if [ -s /var/lib/sing-box/tailscale/tailscaled.state ]; then
              rm -f /var/lib/sing-box/tailscale.authkey
            elif [ -r /var/lib/sing-box/tailscale.authkey ]; then
              IFS= read -r TS_AUTHKEY < /var/lib/sing-box/tailscale.authkey
              export TS_AUTHKEY
            fi
            exec ${lib.getExe package} run --disable-color -c /var/lib/sing-box/config.json -D /var/lib/sing-box
          '';
          serviceConfig = {
            RunAtLoad = false;
            # Only restart after crashes so manual stops and boot stay off
            KeepAlive = {
              Crashed = true;
            };
            StandardOutPath = "/var/log/sing-box.log";
            StandardErrorPath = "/var/log/sing-box.log";
          };
        };
      };
    };
    home = {
      config,
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      ...
    }: let
      cfg = osConfig.mzwing.sing-box;
      fragmentDir = cfg.profileDir;
      baseProfile = profileFor fragmentDir;
      withTailscaleTags = base:
        base
        // {
          endpoints =
            map (
              endpoint:
                if endpoint.tag == "mzwing-tailscale-endpoint"
                then
                  endpoint
                  # The OAuth secret only enrolls tagged nodes
                  // {advertise_tags = ["tag:server"];}
                else endpoint
            )
            base.endpoints;
        };
      profile = target:
        if target == "macos"
        then withTailscaleTags (baseProfile "macos")
        else if target == "openwrt"
        then let
          base = withTailscaleTags (baseProfile "linux");
          apiCors = {
            access_control_allow_origin = ["*"];
            access_control_allow_private_network = true;
          };
        in
          base
          // {
            experimental =
              base.experimental
              // {
                clash_api =
                  base.experimental.clash_api
                  // apiCors
                  // {external_controller = "[::]:9090";};
              };
            services =
              map (
                service:
                  if service.tag == "sing-box-api"
                  then
                    service
                    // apiCors
                    // {listen = "::";}
                  else service
              )
              base.services;
          }
        else baseProfile target;
      stateDir = "${config.xdg.stateHome}/sing-box";
      # agenix spells the darwin secrets directory as a command substitution, so these paths only resolve inside double quotes
      secretPath = name: config.age.secrets.${ageName name}.path;

      targets = [
        "macos"
        "android"
        "openwrt"
      ];
      profileSecrets = lib.unique (lib.concatMap (target: collectSecretRefs (profile target)) targets);
      staticProfile = target: pkgs.writeText "sing-box-${target}.json" (builtins.toJSON (profile target));

      rawfileArgs = lib.concatImapStringsSep " " (index: name: ''--rawfile s${toString index} "${secretPath name}"'') profileSecrets;
      secretTable = "{${lib.concatImapStringsSep ", " (index: name: "${builtins.toJSON name}: $s${toString index}") profileSecrets}}";

      daemonHelper = pkgs.writeShellScript "sing-box-darwin-daemon" ''
        set -euo pipefail
        case "''${1:-}" in
          up)
            install -d -m 0700 /var/lib/sing-box
            install -m 0600 "$2" /var/lib/sing-box/config.json
            if [ -s /var/lib/sing-box/tailscale/tailscaled.state ]; then
              rm -f /var/lib/sing-box/tailscale.authkey
            else
              install -m 0600 "$3" /var/lib/sing-box/tailscale.authkey
            fi
            /bin/launchctl kickstart -k system/org.nixos.sing-box
            ;;
          down)
            if /usr/bin/pgrep -x -u 0 sing-box >/dev/null 2>&1; then
              /bin/launchctl kill SIGTERM system/org.nixos.sing-box || ! /usr/bin/pgrep -x -u 0 sing-box >/dev/null 2>&1
            fi
            ;;
          *)
            exit 1
            ;;
        esac
      '';

      ctlCommand = mkCtlCommand {
        inherit pkgs secrets secretPath stateDir fragmentDir;
        inherit (cfg) subsCheckConfig;
        extraRuntimeInputs = [
          pkgs.caddy
          pkgs.nur.repos.mzwing.hiddify-sing-box-alpha
        ];
        preDirectAction = "stop_if_running";
        extraHelpers = ''
          is_running() {
            /usr/bin/pgrep -x -u 0 sing-box >/dev/null 2>&1
          }

          stop_if_running() {
            if ! is_running; then
              return 0
            fi
            echo 'stopping sing-box...' >&2
            /usr/bin/sudo ${daemonHelper} down
            local i=0
            while is_running; do
              if [ "$i" -ge 25 ]; then
                echo 'sing-box did not stop within 5s' >&2
                exit 1
              fi
              /bin/sleep 0.2
              i=$((i + 1))
            done
          }

          render_profile() {
            local target="$1" static serve rendered
            case "$target" in
              macos) static=${staticProfile "macos"} ;;
              android) static=${staticProfile "android"} ;;
              openwrt) static=${staticProfile "openwrt"} ;;
              *)
                echo "unknown target: $target" >&2
                exit 1
                ;;
            esac
            serve="${stateDir}/serve/$target"
            rendered="${stateDir}/rendered"

            run_convert
            rm -rf "$rendered"
            mkdir -p "$serve" "$rendered"
            run_render "$rendered"

            jq ${rawfileArgs} '${secretTable} as $secrets | walk(if type == "object" and has("_secret") then $secrets[._secret] | rtrimstr("\n") else . end)' "$static" > "${stateDir}/$target.json"
            sing-box merge "$serve/config.json" -c "${stateDir}/$target.json" -C "$rendered"

            if [ "$target" = "openwrt" ]; then
              # Default naive's 128 MiB HTTP/2 stream receive window to 8 MiB for low-RAM routers
              jq '(.outbounds[]? | select(.type? == "naive")).stream_receive_window //= 8388608' "$serve/config.json" > "$serve/config.json.tmp"
              mv "$serve/config.json.tmp" "$serve/config.json"
            fi

            # `override_android_vpn` is Android-only and `auto_redirect` is Linux-only, so `sing-box check` refuses them on macOS
            jq 'del(.route.override_android_vpn, .inbounds[].auto_redirect)' "$serve/config.json" | sing-box check -c stdin
          }
        '';
        extraCases = ''
          up | start)
            render_profile macos
            authkey_tmp="$(mktemp)"
            trap 'rm -f "$authkey_tmp"' EXIT
            printf '%s?ephemeral=false&preauthorized=true\n' "$(<"${secretPath "tailscale/oauth-secret"}")" > "$authkey_tmp"
            /usr/bin/sudo ${daemonHelper} up "${stateDir}/serve/macos/config.json" "$authkey_tmp"
            rm -f "$authkey_tmp"
            trap - EXIT
            ;;

          down | stop)
            if ! is_running; then
              echo 'sing-box is not running'
              exit 0
            fi
            stop_if_running
            ;;

          status)
            if pids="$(/usr/bin/pgrep -x -u 0 sing-box)"; then
              echo "running (pid ''${pids//$'\n'/, })"
            else
              echo 'stopped'
              exit 1
            fi
            ;;

          macos)
            out_file="''${2:-}"
            render_profile macos
            if [ -n "$out_file" ]; then
              cp "${stateDir}/serve/macos/config.json" "$out_file"
            else
              echo "${stateDir}/serve/macos/config.json"
            fi
            ;;

          android | openwrt)
            target="$1"
            out_file="''${2:-}"
            render_profile "$target"
            serve="${stateDir}/serve/$target"
            if [ -n "$out_file" ]; then
              cp "$serve/config.json" "$out_file"
              exit 0
            fi
            ip="$(/usr/sbin/ipconfig getifaddr en0 2>/dev/null || true)"
            if [ -n "$ip" ]; then
              printf 'http://%s:5858/config.json\n' "$ip"
            fi
            exec caddy file-server --browse --listen 0.0.0.0:5858 -r "$serve"
            ;;
        '';
        usage = "usage: sing-box-ctl up|down|status|check|subs-check|convert|google-speed-test|warp-speed-test|render <directory>|macos [output-file]|android [output-file]|openwrt [output-file]";
      };
    in
      lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && pkgs.stdenv.hostPlatform.isDarwin) {
        age.secrets = ageSecrets secrets {} (profileSecrets ++ subsCheckSecrets secrets ++ clientFragments secrets ++ ["tailscale/oauth-secret"]);

        home.packages = [ctlCommand];
        mzwing.ci.packages = ctlCommand.ciPackages;
      };
  };
}
