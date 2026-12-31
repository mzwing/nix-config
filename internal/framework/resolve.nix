{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (lib) any catAttrs concatMap filter optional;

  fragmentsOf = kind: entry:
    optional (kind != "home" && entry.system != null) entry.system
    ++ optional (entry.${kind} != null) entry.${kind};

  internalModulesFor = kind:
    concatMap (fragmentsOf kind) (lib.attrValues config.mzwing.internal);

  upstreamHomePrograms = {
    fastfetch = {programs.fastfetch.enable = true;};
    lazygit = {programs.lazygit.enable = true;};
    skim = {programs.skim.enable = true;};
    zoxide = {programs.zoxide.enable = true;};
    fzf = {programs.fzf.enable = true;};
    "man-db" = {pkgs, ...}: {
      programs.man = {
        enable = true;
        package = pkgs.man;
      };
    };
    bat = {programs.bat.enable = true;};
    btop = {programs.btop.enable = true;};
    jq = {programs.jq.enable = true;};
    ripgrep = {programs.ripgrep.enable = true;};
    nix-index = {programs.nix-index.enable = true;};
  };

  upstreamNixosPrograms = {
    ccache.system.programs.ccache.enable = true;
    thunderbird.system.programs.thunderbird.enable = true;
    obs-studio.system.programs.obs-studio = {
      enable = true;
      enableVirtualCamera = true;
    };
    "kdeconnect-kde" = {
      system.programs.kdeconnect.enable = true;
      home.services.kdeconnect = {
        enable = true;
        indicator = true;
      };
    };
  };

  pkgsInputs = {
    darwin = inputs.nixpkgs-darwin;
    nixos = inputs.nixpkgs;
  };
  pkgsFor =
    lib.mapAttrs (_: nixpkgsInput:
      lib.genAttrs config.systems (system:
        import nixpkgsInput {
          inherit system;
          config.allowUnfree = true;
          overlays = config.mzwing.lib.overlaysFor inputs;
        }))
    pkgsInputs;

  pkgsForHost = platform: system:
    pkgsFor.${
      if platform == "darwin" || (platform == "home" && system == "aarch64-darwin")
      then "darwin"
      else "nixos"
    }.${
      system
    };

  resolveHost = platform: host: let
    probePkgs = pkgsForHost platform host.system;
    systemPkgTokens = map lib.getName (host.packages.system probePkgs);
    homePkgTokens = map lib.getName (host.packages.home probePkgs);
    entryName = entry:
      if builtins.isString entry
      then entry
      else entry.name;
    rawSelected = lib.unique (
      host.configs
      ++ systemPkgTokens
      ++ homePkgTokens
      ++ map entryName host.packages.brews
      ++ map entryName host.packages.casks
      ++ lib.attrNames host.packages.mas
      ++ lib.attrNames host.packages.qiuchenly
      ++ host.packages.flatpaks
    );
    activeTokens = lib.unique (rawSelected ++ map (cfg: cfg.name) activeConfigs ++ concatMap (cfg: cfg.triggers) activeConfigs);
    hasSoftware = token: builtins.elem token activeTokens;
    hasAnySoftware = tokens: any hasSoftware tokens;
    checkedPlatforms =
      map (name:
        if config.mzwing.platforms ? ${name}
        then name
        else throw "Host '${host.hostname}': unknown platform '${name}'")
      host.platforms;
    selectedPlatforms = map (name: config.mzwing.platforms.${name}) checkedPlatforms;
    configs = lib.attrValues config.mzwing.configs;
    activeConfigs = filter (cfg: builtins.elem cfg.name host.configs || any (token: builtins.elem token rawSelected) cfg.triggers) configs;
    checkedConfigs =
      map (name:
        if config.mzwing.configs ? ${name} || any (cfg: builtins.elem name cfg.triggers) configs
        then name
        else throw "Host '${host.hostname}': unknown config '${name}'")
      host.configs;
    selectedNixAndHome = systemPkgTokens ++ homePkgTokens;
    matchedHomeKeys = filter (name: builtins.elem name selectedNixAndHome) (lib.attrNames upstreamHomePrograms);
    matchedNixosKeys = lib.optionals (platform == "nixos") (filter (name: builtins.elem name selectedNixAndHome) (lib.attrNames upstreamNixosPrograms));
    claimedTokens = concatMap (cfg: cfg.triggers) (filter (cfg: cfg.managesNixPackage) activeConfigs) ++ matchedHomeKeys ++ matchedNixosKeys;
    hasUnclaimedSystem = any (token: !(builtins.elem token claimedTokens)) systemPkgTokens;
    hasUnclaimedHome = any (token: !(builtins.elem token claimedTokens)) homePkgTokens;
    backendSystemModules =
      optional (platform == "darwin" && (host.packages.taps != [] || host.packages.brews != [] || host.packages.casks != [] || host.packages.mas != {})) {
        homebrew = {
          enable = true;
          onActivation = {
            autoUpdate = lib.mkDefault true;
            upgrade = lib.mkDefault true;
            cleanup = lib.mkDefault "zap";
          };
          taps =
            map (tap:
              if builtins.isString tap
              then {
                name = tap;
                trusted = true;
              }
              else tap)
            host.packages.taps;
          brews = host.packages.brews;
          casks = host.packages.casks;
          masApps = host.packages.mas;
        };
      }
      ++ optional (platform == "darwin" && (host.packages.qiuchenly != {} || host.packages.qiuchenlyInject != [])) ({config, ...}: {
        services.qiuchenly = {
          apps = host.packages.qiuchenly;
          inject = host.packages.qiuchenlyInject;
        };
        mzwing.ci.packages = [config.services.qiuchenly.package];
      })
      ++ optional (platform == "nixos" && host.packages.flatpaks != []) ({inputs, ...}: {
        imports = [inputs.flatpaks.nixosModules.default];
        services.flatpak = {
          enable = true;
          remotes.flathub = "https://dl.flathub.org/repo/flathub.flatpakrepo";
          packages = host.packages.flatpaks;
        };
      });
    hasDisallowedHomePackages =
      platform
      == "home"
      && any (value: value != [] && value != {}) [
        systemPkgTokens
        host.packages.taps
        host.packages.brews
        host.packages.casks
        host.packages.mas
        host.packages.qiuchenly
        host.packages.qiuchenlyInject
        host.packages.flatpaks
      ];
  in
    builtins.deepSeq checkedPlatforms (builtins.deepSeq checkedConfigs (
      if hasDisallowedHomePackages
      then throw "Host '${host.hostname}': standalone home hosts only support packages.home"
      else {
        inherit hasSoftware hasAnySoftware;
        systemModules =
          if platform == "home"
          then []
          else concatMap (fragmentsOf platform) selectedPlatforms ++ concatMap (fragmentsOf platform) activeConfigs ++ catAttrs "system" (lib.attrVals matchedNixosKeys upstreamNixosPrograms) ++ backendSystemModules ++ optional hasUnclaimedSystem ({pkgs, ...}: {environment.systemPackages = filter (pkg: !(builtins.elem (lib.getName pkg) claimedTokens)) (host.packages.system pkgs);});
        homeModules = concatMap (fragmentsOf "home") selectedPlatforms ++ concatMap (fragmentsOf "home") activeConfigs ++ map (name: upstreamHomePrograms.${name}) matchedHomeKeys ++ catAttrs "home" (lib.attrVals matchedNixosKeys upstreamNixosPrograms) ++ optional hasUnclaimedHome ({pkgs, ...}: {home.packages = filter (pkg: !(builtins.elem (lib.getName pkg) claimedTokens)) (host.packages.home pkgs);});
      }
    ));
in {
  config.mzwing.lib = {inherit resolveHost internalModulesFor pkgsForHost;};
}
