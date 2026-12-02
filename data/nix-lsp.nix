{pkgs}: let
  inherit (pkgs) lib;
  alejandra = lib.getExe pkgs.alejandra;
  hostAttr =
    if pkgs.stdenv.hostPlatform.isDarwin
    then "darwinConfigurations.mzwing-MacBook-Pro"
    else "nixosConfigurations.mzwing-matrix";
in {
  inherit alejandra;
  nixd = lib.getExe pkgs.nixd;
  tix = lib.getExe pkgs.tix;
  nixdSettings = {
    nixpkgs.expr = "if builtins.pathExists ./flake.nix then let f = builtins.getFlake (toString ./.); in if f ? ${hostAttr} then f.${hostAttr}.pkgs else if f ? inputs.nixpkgs then import f.inputs.nixpkgs {} else import <nixpkgs> {} else import <nixpkgs> {}";
    formatting.command = [alejandra];
    options = {
      nixos.expr = "(builtins.getFlake (toString ./.)).nixosConfigurations.mzwing-matrix.options";
      darwin.expr = "(builtins.getFlake (toString ./.)).darwinConfigurations.mzwing-MacBook-Pro.options";
      home-manager.expr = "(builtins.getFlake (toString ./.)).${hostAttr}.options.home-manager.users.type.getSubOptions []";
      flake-parts.expr = "(builtins.getFlake (toString ./.)).lib.flakeOptions";
    };
    diagnostic.suppress = ["sema-extra-with"];
  };
  tixInitOptions = {
    inlayHints.enable = true;
    diagnostics = {
      enable = true;
      unknownType = "hint";
    };
  };
}
