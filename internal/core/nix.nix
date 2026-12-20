{lib, ...}: let
  cacheData = import ../../data/caches.nix;
  nurCaches = map (entry: entry.cache) (lib.attrValues cacheData.nur);
  nixOptions = {
    mirrorSubstituters = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Nearby mirrors ahead of every other layer.";
    };
    extraSubstituters = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = cacheData.extraSubstituters;
      description = "Substituters after the public caches and before the NUR ones.";
    };
    unreachableSubstituters = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Substituters this host cannot reach, dropped from every layer.";
    };
    useCacheCdn = lib.mkEnableOption "fetching NUR caches through their CDN mirror where one exists";
  };
in {
  config.mzwing.internal."core/nix" = {
    system = {
      config,
      lib,
      system,
      ...
    }: {
      options.mzwing.nix = nixOptions;
      config = {
        nix = {
          settings = {
            experimental-features = [
              "nix-command"
              "flakes"
              "ca-derivations"
            ];
            substituters = let
              reachable = lib.subtractLists config.mzwing.nix.unreachableSubstituters;
              nurUrl = cache:
                if config.mzwing.nix.useCacheCdn
                then cache.cdnUrl or cache.url
                else cache.url;
            in
              lib.mkForce (
                reachable (config.mzwing.nix.mirrorSubstituters ++ cacheData.defaultSubstituters)
                # Cache-advertised priority precedes list position, so match the NUR caches' 41
                ++ map (url: "${url}?priority=41") (reachable config.mzwing.nix.extraSubstituters)
                ++ reachable (map nurUrl nurCaches)
              );
            # nixos-anywhere reads trusted-public-keys but not the extra form
            trusted-public-keys = lib.unique (cacheData.defaultPublicKeys ++ cacheData.extraPublicKeys ++ map (cache: cache.publicKey) nurCaches);
            builders-use-substitutes = true;
          };
          gc = {
            automatic = lib.mkDefault true;
            options = lib.mkDefault "--delete-older-than 3d";
          };
        };
        nixpkgs = {
          hostPlatform = lib.mkDefault system;
          config.allowUnfree = true;
        };
      };
    };
    darwin = {pkgs, ...}: {
      nix = {
        enable = true;
        package = pkgs.nix;
        settings.auto-optimise-store = false;
      };
    };
    nixos = {lib, ...}: {
      nix = {
        channel.enable = false;
        gc.dates = lib.mkDefault "weekly";
      };
      system.stateVersion = "27.05";
    };
  };
}
