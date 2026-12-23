{
  mzwing.configs."remote/sunshine" = {
    managesNixPackage = true;
    nixos = {
      lib,
      pkgs,
      type,
      ...
    }:
      lib.mkIf (type == "desktop") {
        services.sunshine = {
          enable = true;
          autoStart = false;
          capSysAdmin = true;
          openFirewall = true;
          package = pkgs.sunshine.override {cudaSupport = true;};
        };
      };
    home = {
      config,
      lib,
      pkgs,
      ...
    }: let
      logFile = "${config.home.homeDirectory}/Library/Logs/sunshine.log";
    in
      lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        home.packages = [pkgs.sunshine];
        launchd.agents.sunshine = {
          enable = true;
          restartTriggers = [pkgs.sunshine];
          config = {
            ProgramArguments = [(lib.getExe pkgs.sunshine)];
            RunAtLoad = true;
            KeepAlive = {
              Crashed = true;
              SuccessfulExit = false;
            };
            ThrottleInterval = 5;
            ProcessType = "Interactive";
            LimitLoadToSessionType = "Aqua";
            StandardOutPath = logFile;
            StandardErrorPath = logFile;
          };
        };
      };
  };
}
