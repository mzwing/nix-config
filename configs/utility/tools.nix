{
  mzwing.configs."utility/tools" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        p7zip
        procps
        procs
        rclone
      ];
    };
    darwin = {pkgs, ...}: {
      environment.systemPackages = [pkgs.mas];
      homebrew = {
        brews = [
          "anylinuxfs"
          # required by anylinuxfs
          "json-c"
          "libunistring"
          "gettext"
          "util-linux"

          "mole"
        ];
        casks = [
          "karabiner-elements"
          "keepingyouawake"
          "keka"
          "kekaexternalhelper"
          "maccy"
          "stats"
          "easydict"
        ];
        masApps = {
          "xlinuxfs" = 6785355678;
          "xntfs" = 6782636021;
        };
      };
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.kdePackages.ark];
    };
  };
}
