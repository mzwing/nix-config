{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.sing-box.warp;
  warpConfig = (pkgs.formats.json {}).generate "sing-box-warp.json" {
    usque = lib.getExe cfg.usquePackage;
    singBox = lib.getExe config.services.sing-box.package;
    regionRestrictionCheck = lib.getExe cfg.regionCheckPackage;
    systemctl = "${config.systemd.package}/bin/systemctl";
    profile = cfg.stateFile;
    fragment = cfg.outputFile;
    checks = cfg.requiredServices;
    attempts = cfg.maxAttempts;
  };
in {
  options.services.sing-box.warp = {
    enable = lib.mkEnableOption "WARP endpoint renderer and unlock checker";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/sing-box-warp {};
    };
    usquePackage = lib.mkPackageOption pkgs "usque" {};
    regionCheckPackage = lib.mkOption {type = lib.types.package;};
    stateFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/sing-box/warp-masque.json";
    };
    outputFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/sing-box/warp.json";
    };
    checkCalendar = lib.mkOption {
      type = lib.types.str;
      default = "hourly";
    };
    maxAttempts = lib.mkOption {
      type = lib.types.int;
      default = 10;
    };
    requiredServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = ["MediaUnlockTest_Netflix" "MediaUnlockTest_ChatGPT"];
    };
  };
  config = lib.mkIf cfg.enable {
    systemd.services.sing-box.serviceConfig.ExecStartPre = ["+${lib.getExe cfg.package} render ${warpConfig}"];
    systemd.services.sing-box-warp = {
      description = "Replace the WARP account once its exit stops unlocking what sing-box routes through it";
      after = ["sing-box.service"];
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe cfg.package} unlock ${warpConfig}";
      };
    };
    systemd.timers.sing-box-warp = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = cfg.checkCalendar;
        Persistent = true;
      };
    };
    environment.systemPackages = [cfg.regionCheckPackage];
  };
}
