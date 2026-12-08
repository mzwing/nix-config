{
  config,
  lib,
  ...
}: let
  variants = {
    darwin = config.flake.darwinConfigurations;
    nixos = config.flake.nixosConfigurations;
  };
  toplevelOf = {
    darwin = cfg: cfg.system;
    nixos = cfg: cfg.config.system.build.toplevel;
  };
  hostEntries = lib.concatMap (
    platform:
      lib.mapAttrsToList (name: cfg: {
        name = "${platform}.${name}";
        system = cfg.pkgs.stdenv.hostPlatform.system;
        drv = toplevelOf.${platform} cfg;
        ciPackages = cfg.config.mzwing.ci.packages;
      })
      variants.${platform}
  ) (lib.attrNames variants);
  openwrtEntries =
    lib.concatMap (
      system:
        lib.mapAttrsToList (name: drv: {
          name = "openwrt.${name}.${system}";
          inherit system drv;
        })
        (config.allSystems.${system}.legacyPackages.openwrt or {})
    )
    config.systems;
  evalEntries = hostEntries ++ openwrtEntries;
  hostSystems = lib.unique (map (entry: entry.system) hostEntries);
  unwrap = pkg:
    [pkg]
    ++ lib.optional (pkg ? unwrapped && lib.isDerivation pkg.unwrapped) pkg.unwrapped
    ++ lib.optionals (pkg ? packages && builtins.isList pkg.packages) (lib.filter lib.isDerivation pkg.packages)
    ++ lib.optionals (pkg ? paths && builtins.isList pkg.paths) (lib.filter lib.isDerivation pkg.paths);
  hasSource = pkg: (pkg ? src && pkg.src != null) || (pkg ? srcs && pkg.srcs != []);
  isSourceProvenance = pkg: lib.all (p: p.isSource or true) (pkg.meta.sourceProvenance or []);
  isRedistributable = pkg:
    lib.all (license: !(builtins.isAttrs license) || (license.redistributable or true))
    (lib.toList (pkg.meta.license or []));
  isCacheable = pkg:
    lib.isDerivation pkg
    && !(pkg.preferLocalBuild or false)
    && hasSource pkg
    && isSourceProvenance pkg
    && isRedistributable pkg;
  dedupeByDrv = packages:
    builtins.attrValues (builtins.listToAttrs (map (pkg: {
        name = builtins.unsafeDiscardStringContext pkg.drvPath;
        value = pkg;
      })
      packages));
  outputsOf = system: pkg:
    map (outputName: let
      output = pkg.${outputName};
    in {
      name =
        if outputName == "out"
        then "${pkg.name}.${system}"
        else "${pkg.name}.${outputName}.${system}";
      inherit system outputName output;
      drvPath = pkg.drvPath;
      outputPath = output.outPath;
    })
    (lib.filter (outputName: outputName != "debug") (pkg.outputs or ["out"]));
  outputsBySystem = lib.genAttrs hostSystems (system: let
    hostPackages = lib.concatMap (entry: lib.concatMap unwrap entry.ciPackages) (lib.filter (entry: entry.system == system) hostEntries);
    openwrtPackages = map (deployer: deployer.nuci) (lib.attrValues (config.allSystems.${system}.legacyPackages.openwrt or {}));
    cacheable = dedupeByDrv (lib.filter isCacheable (hostPackages ++ openwrtPackages));
  in
    lib.concatMap (outputsOf system) cacheable);
  outputEntries = lib.concatLists (lib.attrValues outputsBySystem);
  targets = map (entry: removeAttrs entry ["output"]) outputEntries;
in {
  perSystem = {pkgs, ...}: {
    # Under legacyPackages because nix flake check walks it without forcing its contents
    legacyPackages.ci = {
      inherit targets;

      byOutputPath = builtins.listToAttrs (map (entry: {
          name = builtins.unsafeDiscardStringContext entry.outputPath;
          value = entry.output;
        })
        outputEntries);
      bySystem = lib.genAttrs config.systems (system: map (entry: entry.output) (outputsBySystem.${system} or []));
      drvs = lib.unique (map (target: target.drvPath) targets);
    };

    # Forces every host to evaluate, which nix flake check skips for darwinConfigurations
    checks.eval-all = pkgs.writeText "nix-config-eval-all" (
      lib.concatMapStrings
      (entry: "${entry.name} ${builtins.unsafeDiscardStringContext entry.drv.drvPath}\n")
      evalEntries
    );
  };
}
