{
  mzwing.configs."network/tools" = {
    nixos = {
      pkgs,
      username,
      ...
    }: {
      environment.systemPackages = [pkgs.bruno];
      programs = {
        kdeconnect.enable = true;
        localsend.enable = true;
        wireshark = {
          enable = true;
          package = pkgs.wireshark;
        };
      };
      users.users.${username}.extraGroups = ["wireshark"];
    };
    darwin = {
      homebrew = {
        casks = [
          "bruno"
          "mzwnet/tap/soduto"
          "proxyman"
          "wireshark-app"
        ];
        masApps = {
          "LocalSend" = 1661733229;
        };
      };
      services.qiuchenly.inject = ["com.proxyman.NSProxy"];
    };
    home = {
      lib,
      pkgs,
      ...
    }:
      lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        services.kdeconnect = {
          enable = true;
          indicator = true;
        };
      };
  };
}
