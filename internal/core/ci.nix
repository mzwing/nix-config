let
  ciPackagesOption = lib:
    lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [];
      description = "Candidate packages for CI prebuilding; filtered to redistributable source builds by internal/framework/ci.nix.";
    };
in {
  config.mzwing.internal."core/ci" = {
    home = {
      config,
      lib,
      ...
    }: let
      vscodeProfileExtensions = program:
        lib.optionals program.enable (
          lib.concatMap (profile: profile.extensions) (lib.attrValues program.profiles)
        );
    in {
      options.mzwing.ci.packages = ciPackagesOption lib;
      config.mzwing.ci.packages =
        config.home.packages
        ++ lib.optionals config.programs.neovim.enable config.programs.neovim.extraPackages
        ++ vscodeProfileExtensions config.programs.vscode
        ++ vscodeProfileExtensions config.programs.vscodium;
    };
    system = {
      config,
      lib,
      ...
    }: {
      options.mzwing.ci.packages = ciPackagesOption lib;
      config.mzwing.ci.packages =
        config.environment.systemPackages
        ++ config.fonts.packages
        ++ lib.concatMap (user: user.mzwing.ci.packages) (lib.attrValues config.home-manager.users);
    };
    nixos = {
      config,
      lib,
      ...
    }: {
      config.mzwing.ci.packages =
        config.boot.extraModulePackages
        ++ lib.concatMap (spec: spec.configuration.boot.extraModulePackages) (lib.attrValues config.specialisation);
    };
  };
}
