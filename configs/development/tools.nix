{
  mzwing.configs."development/tools" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        devbox
        nur.repos.mzwing.cnb-cli-rust
        nur.repos.mzwing.instabox
        tokei
      ];
    };
    darwin = {pkgs, ...}: {
      environment.systemPackages = [pkgs.tuist];
      homebrew = {
        brews = [
          "licensed"
          "xcode-build-server"
        ];
        casks = ["openinterminal"];
        masApps = {
          "Developer" = 640199958;
          "TestFlight" = 899247664;
          "Xcode" = 497799835;
        };
      };
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.licensed];
      programs.ccache.enable = true;
    };
  };
}
