{
  mzwing.configs."utility/cad" = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.freecad];
    };
    darwin.homebrew.casks = [
      "autocad"
      "freecad"
    ];
  };
}
