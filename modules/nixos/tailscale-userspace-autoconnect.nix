{
  config,
  lib,
  ...
}: let
  cfg = config.services.tailscale.userspaceAutoconnect;
in {
  options.services.tailscale.userspaceAutoconnect = {
    enable = lib.mkEnableOption "userspace in-memory Tailscale with deferred key path trigger";
    authKeyFile = lib.mkOption {type = lib.types.str;};
    proxyListenAddress = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    extraUpFlags = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
  };
  config = lib.mkIf cfg.enable {
    services.tailscale = {
      interfaceName = "userspace-networking";
      extraDaemonFlags =
        ["--state=mem:"]
        ++ lib.optionals (cfg.proxyListenAddress != null) [
          "--socks5-server=${cfg.proxyListenAddress}"
          "--outbound-http-proxy-listen=${cfg.proxyListenAddress}"
        ];
      authKeyFile = cfg.authKeyFile;
      authKeyParameters = {
        ephemeral = true;
        preauthorized = true;
      };
      extraUpFlags = cfg.extraUpFlags;
    };
    systemd.services.tailscaled-autoconnect = {
      serviceConfig.RemainAfterExit = true;
      unitConfig.ConditionPathExists = config.services.tailscale.authKeyFile;
    };
    systemd.paths.tailscaled-autoconnect = {
      wantedBy = ["multi-user.target"];
      pathConfig.PathExists = config.services.tailscale.authKeyFile;
    };
  };
}
