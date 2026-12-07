let
  ciPackagesOption = lib:
    lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [];
      description = "Source-built packages without an upstream binary cache to prebuild in CI.";
    };
in {
  config.mzwing.internal."core/ci" = {
    home = {lib, ...}: {
      options.mzwing.ci.packages = ciPackagesOption lib;
    };
    system = {
      config,
      lib,
      ...
    }: {
      options.mzwing.ci.packages = ciPackagesOption lib;
      config.mzwing.ci.packages = lib.concatMap (user: user.mzwing.ci.packages) (lib.attrValues config.home-manager.users);
    };
  };
}
