{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.telegram-relay;
in {
  options.services.telegram-relay = {
    enable = lib.mkEnableOption "HTTP-to-Telegram relay";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/telegram-relay {};
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1:3200";
    };
    chatId = lib.mkOption {type = lib.types.str;};
    environmentFile = lib.mkOption {type = lib.types.path;};
  };
  config = lib.mkIf cfg.enable {
    systemd.services.telegram-relay = {
      description = "Forward HTTP requests to Telegram";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      environment = {
        LISTEN = cfg.listenAddress;
        CHAT_ID = cfg.chatId;
      };
      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        DynamicUser = true;
        EnvironmentFile = cfg.environmentFile;
        Restart = "on-failure";
      };
    };
  };
}
