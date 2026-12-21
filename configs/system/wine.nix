{
  mzwing.configs."system/wine" = {
    managesNixPackage = true;
    darwin.homebrew.casks = ["crossover"];
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        pkgs.wineWow64Packages.stagingFull
        pkgs.winetricks
        (pkgs.bottles.override {removeWarningPopup = true;})
      ];
    };
  };
}
