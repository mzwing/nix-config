{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) ageName ageSecrets subsCheckSecrets clientFragments;
  mkCtlCommand = import ./_ctl.nix {inherit lib;};
in {
  config.mzwing.internal."services/sing-box/client".nixos = {
    config,
    hasSoftware,
    options,
    pkgs,
    secrets,
    type,
    username,
    ...
  }: let
    cfg = config.mzwing.sing-box;
    fragmentDir = cfg.profileDir;
    secretPath = name: config.age.secrets.${ageName name}.path;
    stateDir = "/var/lib/sing-box-outbounds";
    isDesktop = type == "desktop";
    checker = "subs-check";
    systemctl = "${config.systemd.package}/bin/systemctl";
    sudo = "/run/wrappers/bin/sudo";
    ctlCommand = mkCtlCommand (
      {
        inherit pkgs secrets secretPath stateDir fragmentDir;
        inherit (cfg) checkConfig;
      }
      // (
        if isDesktop
        then {
          preDirectAction = "stop_if_running";
          extraHelpers = ''
            is_running() {
              ${systemctl} is-active --quiet sing-box.service
            }

            run_systemctl() {
              if [ "$EUID" -eq 0 ]; then
                ${systemctl} "$@"
              else
                ${sudo} ${systemctl} "$@"
              fi
            }

            stop_if_running() {
              if ! is_running; then
                return 0
              fi
              echo 'stopping sing-box...' >&2
              run_systemctl stop sing-box.service
            }
          '';
          extraCases = ''
            up | start)
              run_convert
              work="$(mktemp -d)"
              trap 'rm -rf "$work"' EXIT
              run_render "$work"
              run_systemctl restart sing-box.service
              ;;

            down | stop)
              if ! is_running; then
                echo 'sing-box is not running'
                exit 0
              fi
              stop_if_running
              ;;

            status)
              if is_running; then
                pid="$(${systemctl} show --property=MainPID --value sing-box.service)"
                echo "running (pid $pid)"
              else
                echo 'stopped'
                exit 1
              fi
              ;;
          '';
          usage = "usage: sing-box-ctl up|down|status|check|subs-check|convert|google-speed-test|render <directory>";
        }
        else {
          usage = "usage: sing-box-ctl check|subs-check|convert|google-speed-test|render <directory>";
        }
      )
    );
    clientSecrets = subsCheckSecrets secrets ++ clientFragments secrets;
  in {
    config = lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && cfg.role == "client") (lib.mkMerge [
      {
        # resolved's LLMNR listens on 5355, the port of the mixed-in-proxy inbound
        services.resolved.settings.Resolve.LLMNR = false;

        # Without a system interface the tailscale endpoint delivers tailnet connections through the TUN
        networking.firewall.interfaces.tun0 = lib.mkMerge (map (def: def.tailscale0 or {}) options.networking.firewall.interfaces.definitions);

        environment.systemPackages = [ctlCommand];
        mzwing.ci.packages = ctlCommand.ciPackages;

        systemd.services.sing-box.serviceConfig.ExecStartPre = ["+${lib.getExe ctlCommand} render /run/sing-box"];
      }
      (lib.mkIf isDesktop {
        age.secrets = ageSecrets secrets {owner = username;} clientSecrets;
        systemd.tmpfiles.rules = ["d ${stateDir} 0700 ${username} ${config.users.users.${username}.group} -"];
      })
      (lib.mkIf (!isDesktop) {
        users.users.${checker} = {
          isSystemUser = true;
          group = checker;
        };
        users.groups.${checker} = {};

        # The checker also reads the client fragments so convert groups them with the subscription nodes
        age.secrets = ageSecrets secrets {owner = checker;} clientSecrets;

        systemd.services.sing-box-outbounds = {
          description = "Check the subscriptions, rerun the speed tests and rebuild the sing-box outbounds";
          wants = ["network-online.target"];
          after = ["network-online.target"];
          serviceConfig = {
            Type = "oneshot";
            # Type=oneshot defaults to infinity
            TimeoutStartSec = "10m";
            User = checker;
            StateDirectory = "sing-box-outbounds";
            ExecStart = [
              "${lib.getExe ctlCommand} check"
              "${lib.getExe ctlCommand} convert"
              # A speed test that finds nothing keeps its last result
              "-${lib.getExe ctlCommand} google-speed-test"
            ];
            # A reload would keep what sing-box rendered at its last start
            ExecStartPost = "+${systemctl} restart sing-box.service";
          };
        };

        systemd.timers.sing-box-outbounds = {
          wantedBy = ["timers.target"];
          # On the campus network the results go stale in about 5 hours
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "5h";
          };
        };
      })
    ]);
  };
}
