{
  mzwing.configs."utility/ctf" = {
    nixos = {pkgs, ...}: let
      ctfPkgs = with pkgs.nur.repos.mzwing.packages; [
        wsrx
        wsrx-desktop
      ];
    in {
      environment.systemPackages = ctfPkgs;
      mzwing.ci.packages = ctfPkgs;
    };
    darwin.homebrew.casks = ["websocket-reflector-x"];
  };
}
