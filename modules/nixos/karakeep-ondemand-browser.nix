{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.karakeep.onDemandBrowser;
  chromiumAddress = "127.0.0.1:${toString config.services.karakeep.browser.port}";
  proxyAddress = "127.0.0.1:${toString cfg.port}";
in {
  options.services.karakeep.onDemandBrowser = {
    enable = lib.mkEnableOption "socket-activated idle-stopping headless Chromium for Karakeep";
    port = lib.mkOption {
      type = lib.types.port;
      default = 9223;
    };
    idleTime = lib.mkOption {
      type = lib.types.str;
      default = "5min";
    };
    browserPackage = lib.mkPackageOption pkgs "ungoogled-chromium" {};
  };
  config = lib.mkIf cfg.enable {
    services.karakeep.browser.exe = lib.getExe cfg.browserPackage;
    services.karakeep.extraEnvironment.BROWSER_CONNECT_ONDEMAND = "true";
    systemd.sockets.karakeep-browser-proxy = {
      wantedBy = ["sockets.target"];
      listenStreams = [proxyAddress];
    };
    systemd.services = {
      karakeep-browser-proxy = {
        requires = ["karakeep-browser.service"];
        after = ["karakeep-browser.service"];
        serviceConfig = {
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd --exit-idle-time=${cfg.idleTime} ${chromiumAddress}";
          DynamicUser = true;
        };
      };
      karakeep-browser = {
        wantedBy = lib.mkForce [];
        unitConfig.StopWhenUnneeded = true;
        postStart = ''
          until ${lib.getExe pkgs.curl} -sf http://${chromiumAddress}/json/version > /dev/null; do
            sleep 0.2
          done
        '';
      };
      karakeep-web.environment.BROWSER_WEB_URL = lib.mkForce "http://${proxyAddress}";
      karakeep-workers.environment.BROWSER_WEB_URL = lib.mkForce "http://${proxyAddress}";
    };
  };
}
