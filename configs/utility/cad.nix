{
  mzwing.configs."utility/cad" = {
    managesNixPackage = true;
    nixos = {
      lib,
      pkgs,
      ...
    }: {
      environment.systemPackages =
        [pkgs.freecad]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
          pkgs.winum
          pkgs.solidworks-wine
        ];
    };
    darwin.homebrew.casks = [
      "autocad"
      "freecad"
    ];
  };
}
