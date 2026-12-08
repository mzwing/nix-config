{
  mzwing.configs."utility/ctf" = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs.nur.repos.mzwing.packages; [
        wsrx
        wsrx-desktop
      ];
    };
    darwin.homebrew.casks = ["websocket-reflector-x"];
  };
}
