{
  mzwing.configs."network/tools" = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        bruno
        localsend
        wireshark
      ];
      programs.kdeconnect.enable = true;
    };
    darwin = {
      homebrew = {
        casks = [
          "bruno"
          "proxyman"
          "soduto"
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
