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
    ...
  }: let
    cfg = config.mzwing.sing-box;
    fragmentDir = cfg.profileDir;
    secretPath = name: config.age.secrets.${ageName name}.path;
    stateDir = "/var/lib/sing-box-outbounds";
    checker = "subs-check";
    ctlCommand = mkCtlCommand {
      inherit pkgs secrets secretPath stateDir fragmentDir;
      inherit (cfg) subsCheckConfig;
      usage = "usage: sing-box-ctl check|subs-check|convert|google-speed-test|warp-speed-test|render <directory>";
    };
  in {
    config = lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && cfg.role == "client") {
      users.users.${checker} = {
        isSystemUser = true;
        group = checker;
      };
      users.groups.${checker} = {};

      # resolved's LLMNR listens on 5355, the port of the mixed-in-proxy inbound
      services.resolved.settings.Resolve.LLMNR = false;

      # Without a system interface the tailscale endpoint delivers tailnet connections through the TUN
      networking.firewall.interfaces.tun0 = lib.mkMerge (map (def: def.tailscale0 or {}) options.networking.firewall.interfaces.definitions);

      # The checker also reads the client fragments: convert groups them with the subscription nodes, and the WARP one holds the identity its speed test probes with
      age.secrets = ageSecrets secrets {owner = checker;} (subsCheckSecrets secrets ++ clientFragments secrets);

      systemd.services.sing-box-outbounds = {
        description = "Check the subscriptions, rerun the speed tests and rebuild the sing-box outbounds";
        wants = ["network-online.target"];
        after = ["network-online.target"];
        serviceConfig = {
          Type = "oneshot";
          User = checker;
          StateDirectory = "sing-box-outbounds";
          ExecStart = [
            "${lib.getExe ctlCommand} check"
            "${lib.getExe ctlCommand} convert"
            # A speed test that finds nothing keeps its last result
            "-${lib.getExe ctlCommand} google-speed-test"
            "-${lib.getExe ctlCommand} warp-speed-test"
          ];
          # A reload would keep what sing-box rendered at its last start.
          ExecStartPost = "+${config.systemd.package}/bin/systemctl restart sing-box.service";
        };
      };

      # Manual runs go through `sudo -u subs-check`, whose traffic goes direct
      environment.systemPackages = [ctlCommand];
      mzwing.ci.packages = ctlCommand.ciPackages;

      systemd.timers.sing-box-outbounds = {
        wantedBy = ["timers.target"];
        # On the campus network the results go stale in about 5 hours
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = "5h";
        };
      };

      systemd.services.sing-box.serviceConfig.ExecStartPre = ["+${lib.getExe ctlCommand} render /run/sing-box"];
    };
  };
}
