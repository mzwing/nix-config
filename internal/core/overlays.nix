{config, ...}: let
  reusable = import ../../modules;
in {
  config.mzwing.lib.overlaysFor = inputs:
    [
      inputs.nur.overlays.default
      inputs.nix-vscode-extensions.overlays.default
      inputs.js-toolchain-overlay.overlays.default
      inputs.qiuchenly-cli.overlays.default
      inputs.incipit.overlays.default
      reusable.overlays.default
      (final: prev: let
        sys = final.stdenv.hostPlatform.system;
        llm = inputs.llm-agents.packages.${sys};
      in
        reusable.packagesFor final
        // {
          inherit (llm) omp claude-code deja-vu zcode paseo paperclip;
          pi-coding-agent = llm.pi;
          baton = inputs.baton.packages.${sys}.default;
          tix = inputs.tix.packages.${sys}.default;
          git-cow = final.nur.repos.mzwing.git-cow;
          claude-hud = final.nur.repos.mzwing.claude-hud;
          magpie-verify = final.callPackage ../_pkgs/magpie-verify {};
          paperclip-telegram = final.callPackage ../_pkgs/paperclip-telegram {};
          paperclip-tools = final.callPackage ../_pkgs/paperclip-tools {inherit inputs;};
        })
    ]
    ++ builtins.attrValues config.mzwing.patches;

  config.mzwing.internal."core/overlays".system = {inputs, ...}: {
    nixpkgs.overlays = config.mzwing.lib.overlaysFor inputs;
  };
}
