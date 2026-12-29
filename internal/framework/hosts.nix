{
  config,
  inputs,
  lib,
  ...
}: let
  reusable = import ../../modules;
  secretPaths = lib.mapAttrs (_: entry: entry.file) (import ../../secrets/registry.nix);
  platforms = {
    darwin = {
      build = inputs.darwin.lib.darwinSystem;
      homeManagerModule = inputs.home-manager.darwinModules.home-manager;
      baseModules = [reusable.darwinModules.default];
    };
    nixos = {
      build = inputs.nixpkgs.lib.nixosSystem;
      homeManagerModule = inputs.home-manager.nixosModules.home-manager;
      baseModules = [
        reusable.nixosModules.default
        inputs.agenix.nixosModules.default
        inputs.disko.nixosModules.disko
      ];
    };
  };
  baseHomeModules = [
    reusable.homeModules.default
    inputs.agenix.homeManagerModules.default
    inputs.agent-skills.homeManagerModules.default
    inputs.oh-my-pi.homeManagerModules.default
    inputs.nur.repos.mzwing.modules.homeManager.gryph
    inputs.nur.repos.mzwing.modules.homeManager.magic-context
    inputs.nur.repos.mzwing.modules.homeManager.zcode
  ];
  mkHost = platform: host: let
    inherit (platforms.${platform}) build homeManagerModule baseModules;
    resolved = config.mzwing.lib.resolveHost platform host;
    specialArgs = {
      inherit inputs;
      secrets = secretPaths;
      inherit (resolved) hasSoftware hasAnySoftware;
      inherit (host) hostname site system type username useremail;
    };
    homeModules = baseHomeModules ++ config.mzwing.lib.internalModulesFor "home" ++ resolved.homeModules;
  in
    build {
      inherit (host) system;
      inherit specialArgs;
      modules =
        baseModules
        ++ config.mzwing.lib.internalModulesFor platform
        ++ resolved.systemModules
        ++ host.modules
        ++ [
          homeManagerModule
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              extraSpecialArgs = specialArgs;
              users.${host.username}.imports = homeModules;
              backupFileExtension = "bak";
            };
          }
        ];
    };
  mkHomeHost = host: let
    resolved = config.mzwing.lib.resolveHost "home" host;
    pkgs = config.mzwing.lib.pkgsForHost "home" host.system;
    specialArgs = {
      inherit inputs;
      secrets = secretPaths;
      inherit (resolved) hasSoftware hasAnySoftware;
      inherit (host) hostname site system type username useremail;
    };
    defaultHomeDir =
      if pkgs.stdenv.hostPlatform.isDarwin
      then "/Users/${host.username}"
      else "/home/${host.username}";
  in
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = specialArgs;
      modules =
        baseHomeModules
        ++ config.mzwing.lib.internalModulesFor "home"
        ++ resolved.homeModules
        ++ host.modules
        ++ [
          {
            home = {
              inherit (host) username;
              homeDirectory =
                if host.homeDirectory != null
                then host.homeDirectory
                else defaultHomeDir;
            };
          }
        ];
    };
in {
  config.mzwing.lib.mkHosts = platform:
    lib.mapAttrs (_:
      if platform == "home"
      then mkHomeHost
      else mkHost platform)
    config.mzwing.hosts.${platform};
}
