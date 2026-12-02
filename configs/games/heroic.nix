{
  mzwing.configs."games/heroic" = {
    managesNixPackage = true;
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.heroic];
    };
    darwin.homebrew.casks = ["heroic"];
  };
}
