# Built by mzwing/nix-actions' build-targets, whose `file` input defaults to this path:
#   BUILD_SYSTEMS='["x86_64-linux"]' nix build --impure --file ci/outputs.nix
let
  flake = builtins.getFlake "git+file://${toString ../.}";
  inherit (flake.legacyPackages."x86_64-linux".ci) byOutputPath bySystem;

  targetsFile = builtins.getEnv "TARGETS_FILE";
  targets = builtins.fromJSON (builtins.readFile targetsFile);
  systems = builtins.fromJSON (builtins.getEnv "BUILD_SYSTEMS");
in
  if targetsFile != ""
  then map (target: byOutputPath.${target.outputPath}) targets
  else builtins.concatMap (system: bySystem.${system} or []) systems
