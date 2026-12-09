{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.mosdns;
  settingsFormat = pkgs.formats.yaml {};
in {
  options.services.mosdns = {
    enable = lib.mkEnableOption "MosDNS forwarder";
    package = lib.mkPackageOption pkgs "mosdns" {};
    user = lib.mkOption {
      type = lib.types.str;
      default = "mosdns";
    };
    settings = lib.mkOption {
      type = settingsFormat.type;
      default = {};
    };
    configFile = lib.mkOption {
      type = lib.types.path;
      default = settingsFormat.generate "mosdns.yaml" cfg.settings;
    };
  };

  config = lib.mkIf cfg.enable {
    # Static user so user-based traffic rules resolve the UID at startup
    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.user;
    };
    users.groups.${cfg.user} = {};

    systemd.services.mosdns = {
      description = "MosDNS modular DNS forwarder";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      before = ["nss-lookup.target"];
      serviceConfig = {
        User = cfg.user;
        Group = cfg.user;
        StateDirectory = "mosdns";
        ExecStart = "${lib.getExe cfg.package} start -c ${cfg.configFile} -d /var/lib/mosdns";
        AmbientCapabilities = ["CAP_NET_BIND_SERVICE"];
        CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE"];
        NoNewPrivileges = true;
        Restart = "on-failure";
        RestartSec = "2s";
        LimitNOFILE = 65536;
      };
    };
  };
}
