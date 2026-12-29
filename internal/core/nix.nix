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
  mkSubstituters = nixCfg: let
    reachable = lib.subtractLists nixCfg.unreachableSubstituters;
    nurUrl = cache:
      if nixCfg.useCacheCdn
      then cache.cdnUrl or cache.url
      else cache.url;
  in
    reachable (nixCfg.mirrorSubstituters ++ cacheData.defaultSubstituters)
    # Cache-advertised priority precedes list position, so match the NUR caches' 41
    ++ map (url: "${url}?priority=41") (reachable nixCfg.extraSubstituters)
    ++ reachable (map nurUrl nurCaches);
  allPublicKeys = lib.unique (cacheData.defaultPublicKeys ++ cacheData.extraPublicKeys ++ map (cache: cache.publicKey) nurCaches);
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
            substituters = lib.mkForce (mkSubstituters config.mzwing.nix);
            # nixos-anywhere reads trusted-public-keys but not the extra form
            trusted-public-keys = allPublicKeys;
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
    home = {
      config,
      lib,
      pkgs,
      ...
    }: {
      options.mzwing.nix = nixOptions;
      config = lib.mkIf (!config.submoduleSupport.enable) {
        nix = {
          package = lib.mkDefault pkgs.nix;
          settings = {
            experimental-features = [
              "nix-command"
              "flakes"
              "ca-derivations"
            ];
            substituters = lib.mkForce (mkSubstituters config.mzwing.nix);
            # Preserve cache.nixos.org keys from /etc/nix/nix.conf on standalone hosts
            extra-trusted-public-keys = allPublicKeys;
            builders-use-substitutes = true;
          };
          gc = {
            # Home Manager passes nix.gc.options as one launchd argv string on Darwin, so default GC on only for Linux
            automatic = lib.mkDefault pkgs.stdenv.hostPlatform.isLinux;
            dates = lib.mkDefault "weekly";
            options = lib.mkDefault "--delete-older-than 3d";
          };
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
