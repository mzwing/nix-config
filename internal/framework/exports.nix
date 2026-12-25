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
    inherit (reusable) darwinModules nixosModules homeModules overlays;
    lib =
      reusable.lib
      // {
        flakeOptions = options;
        openwrtHosts = config.mzwing.hosts.openwrt;
      };
  };
  perSystem = {pkgs, ...}: let
    allPackages = reusable.packagesFor (pkgs.extend (inputs.nixpkgs.lib.composeExtensions inputs.nur.overlays.default (final: prev: {
      inherit (prev.nur.repos.mzwing) claude-hud git-cow;
    })));
  in {
    packages = inputs.nixpkgs.lib.filterAttrs (_: pkg: inputs.nixpkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform pkg) allPackages;
  };
}
