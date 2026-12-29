{
  config,
  inputs,
  options,
  ...
}: let
  reusable = import ../../modules;
in {
  flake = {
    darwinConfigurations = config.mzwing.lib.mkHosts "darwin";
    nixosConfigurations = config.mzwing.lib.mkHosts "nixos";
    homeConfigurations = config.mzwing.lib.mkHosts "home";
    inherit (reusable) darwinModules nixosModules homeModules overlays;
    lib =
      reusable.lib
      // {
        flakeOptions = options;
        openwrtHosts = config.mzwing.hosts.openwrt;
      };
  };
  perSystem = {system, ...}: let
    pkgs = import inputs.nixpkgs {
      inherit system;
      config.allowUnfree = true;
      overlays = [
        inputs.nur.overlays.default
        (_: prev: {
          inherit (prev.nur.repos.mzwing) claude-hud git-cow;
        })
      ];
    };
    allPackages = reusable.packagesFor pkgs;
  in {
    packages = inputs.nixpkgs.lib.filterAttrs (_: pkg: inputs.nixpkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform pkg) allPackages;
  };
}
