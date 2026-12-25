{
  # punktfunk's nix-stable pins nixpkgs before NixOS/nixpkgs@78b8a45eb44d (system wlroots_0_20), falling back to vendored wlroots 0.20.2 whose -Werror=switch fails against newer libinput; drop once punktfunk's nixpkgs pin passes 78b8a45eb44d
  mzwing.configs."remote/punktfunk".nixos = {
    inputs,
    lib,
    pkgs,
    type,
    ...
  }: {
    config = lib.mkIf (type == "desktop" && pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
      services.punktfunk.host.gamescopePackage = (inputs.punktfunk.lib.packagesWith pkgs).punktfunk-gamescope.overrideAttrs (old: {
        buildInputs = (old.buildInputs or []) ++ [pkgs.wlroots_0_20];
      });
    };
  };
}
