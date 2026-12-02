{
  mzwing.configs."utility/ctf" = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        nur.repos.mzwing.packages.wsrx
        nur.repos.mzwing.packages.wsrx-desktop
      ];
    };
    darwin.homebrew.casks = ["websocket-reflector-x"];
  };
}
