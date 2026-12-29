{
  mzwing.configs."utility/cad" = {
    managesNixPackage = true;
    nixos = {
      lib,
      pkgs,
      username,
      ...
    }: {
      environment.systemPackages =
        [pkgs.freecad]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
          pkgs.winum
          pkgs.solidworks-wine
        ];

      users.users.${username}.linger = lib.mkForce true;
    };
    home = {
      lib,
      pkgs,
      ...
    }:
      lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        systemd.user.services.solidworks-flexnet = {
          Unit = {
            Description = "SOLIDWORKS FlexNet license server (local Wine prefix)";
            After = ["network.target"];
            ConditionPathExists = "%h/.local/share/solidworks/flexnet/lmgrd.exe";
            StartLimitIntervalSec = 60;
            StartLimitBurst = 3;
          };
          Service = {
            ExecStart = "${pkgs.solidworks-wine}/bin/solidworks flexnet serve";
            Restart = "on-failure";
            RestartSec = 5;
            TimeoutStopSec = 30;
            KillMode = "control-group";
            Environment = [
              "WINEARCH=win64"
              "WINEDEBUG=-all"
              "SW_FLEXNET_DIR=%h/.local/share/solidworks/flexnet"
              "SW_FLEXNET_PREFIX=%h/.local/share/solidworks/flexnet-prefix"
            ];
          };
          Install.WantedBy = ["default.target"];
        };
      };
    darwin.homebrew.casks = [
      "autocad"
      "freecad"
    ];
  };
}
