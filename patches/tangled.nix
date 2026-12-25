{
  inputs,
  lib,
  ...
}: let
  lockFile = inputs.tangled + "/Cargo.lock";
  crateHashes = lib.importJSON (inputs.tangled + "/nix/crate-hashes.json");
  cargoLock = lib.importTOML lockFile;
  gitPackages = builtins.filter (pkg: pkg ? source && lib.hasPrefix "git+" pkg.source) cargoLock.package;
  outputHashes = builtins.listToAttrs (map (pkg: let
      url = builtins.head (lib.splitString "#" pkg.source);
    in {
      name = "${pkg.name}-${pkg.version}";
      value = crateHashes."${url}#${pkg.name}@${pkg.version}" or crateHashes."${url}#${pkg.version}";
    })
    gitPackages);
in {
  # nix/pkgs/cli.nix sets allowBuiltinFetchGit = true, forcing eval-time builtins.fetchGit clones of self-hosted knots even on binary-cache hits; drop once upstream wires outputHashes or cargoNix
  mzwing.patches.tangled = final: prev: {
    tangled-cli = prev.tangled-cli.overrideAttrs {
      cargoDeps = final.rustPlatform.importCargoLock {
        inherit lockFile outputHashes;
      };
    };
  };
}
