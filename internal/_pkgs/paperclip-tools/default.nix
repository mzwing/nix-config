{
  inputs,
  lib,
  pkgs,
}: let
  workspace = inputs.uv2nix.lib.workspace.loadWorkspace {workspaceRoot = ./.;};
  pythonSet = (pkgs.callPackage inputs.pyproject-nix.build.packages {python = pkgs.python3;}).overrideScope (lib.composeManyExtensions [
    inputs.pyproject-build-systems.overlays.wheel
    (workspace.mkPyprojectOverlay {sourcePreference = "wheel";})
  ]);
in
  pythonSet.mkVirtualEnv "paperclip-tools-env" workspace.deps.default
