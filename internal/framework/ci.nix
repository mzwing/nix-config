{
  config,
  lib,
  ...
}: let
  inherit (lib) attrValues concatMap filter mapAttrsToList;
  variants = {
    darwin = config.flake.darwinConfigurations;
    nixos = config.flake.nixosConfigurations;
    home = config.flake.homeConfigurations;
  };
  toplevelOf = {
    darwin = cfg: cfg.system;
    nixos = cfg: cfg.config.system.build.toplevel;
    home = cfg: cfg.activationPackage;
  };
  hostEntries = concatMap (
    platform:
      mapAttrsToList (name: cfg: {
        name = "${platform}.${name}";
        system = cfg.pkgs.stdenv.hostPlatform.system;
        drv = toplevelOf.${platform} cfg;
        ciPackages = cfg.config.mzwing.ci.packages;
      })
      variants.${platform}
  ) (lib.attrNames variants);
  openwrtEntries =
    concatMap (
      system:
        mapAttrsToList (name: drv: {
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
    ++ lib.optionals (pkg ? packages && builtins.isList pkg.packages) (filter lib.isDerivation pkg.packages)
    ++ lib.optionals (pkg ? paths && builtins.isList pkg.paths) (filter lib.isDerivation pkg.paths);
  hasSource = pkg: (pkg ? src && pkg.src != null) || (pkg ? srcs && pkg.srcs != []);
  isSourceProvenance = pkg: lib.all (p: p.isSource or true) (pkg.meta.sourceProvenance or []);
  # buildVscodeMarketplaceExtension omits binaryBytecode from meta.sourceProvenance
  isUnpatchedVsix = pkg:
    lib.any (input: (input.name or "") == "unpack-vsix-setup-hook") (pkg.nativeBuildInputs or [])
    && (pkg.buildInputs or []) == []
    && (pkg.propagatedBuildInputs or []) == []
    && (pkg.postPatch or "") == ""
    && (pkg.postInstall or "") == ""
    && (pkg.postFixup or "") == "";
  isRedistributable = pkg:
    lib.all (license: !(builtins.isAttrs license) || (license.redistributable or true))
    (lib.toList (pkg.meta.license or []));
  isCacheable = pkg:
    lib.isDerivation pkg
    && !(pkg.preferLocalBuild or false)
    && hasSource pkg
    && isSourceProvenance pkg
    && !isUnpatchedVsix pkg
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
    (filter (outputName: outputName != "debug") (pkg.outputs or ["out"]));
  outputsBySystem = lib.genAttrs hostSystems (system: let
    hostPackages = concatMap (entry: concatMap unwrap entry.ciPackages) (filter (entry: entry.system == system) hostEntries);
    openwrtPackages = map (deployer: deployer.nuci) (attrValues (config.allSystems.${system}.legacyPackages.openwrt or {}));
    cacheable = dedupeByDrv (filter isCacheable (hostPackages ++ openwrtPackages));
  in
    concatMap (outputsOf system) cacheable);
  outputEntries = lib.concatLists (attrValues outputsBySystem);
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
