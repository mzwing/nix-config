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
        isDarwin = final.stdenv.hostPlatform.isDarwin;
        xyenonMagpie = final.nur.repos.xyenon.magpie;
        sharedMagpieAttrs = old: {
          # Pin base goModules so overlay and patch overrides share the same vendored FOD
          inherit (xyenonMagpie) goModules;
          tags = (old.tags or []) ++ ["grpcnotrace"];
        };
        tree-sitter-narra = inputs.tree-sitter-narra.packages.${sys}.default;
        grammarsScope = prev.tree-sitter.grammarsScope.overrideScope (_: _: {
          inherit tree-sitter-narra;
        });
      in
        reusable.packagesFor final
        // {
          inherit (llm) omp claude-code deja-vu zcode paseo;
          pi-coding-agent = llm.pi;
          magpie = xyenonMagpie.overrideAttrs (old:
            sharedMagpieAttrs old
            // {
              buildInputs = (old.buildInputs or []) ++ final.lib.optionals final.stdenv.hostPlatform.isLinux [final.glib-networking];
              postInstall =
                (old.postInstall or "")
                + final.lib.optionalString isDarwin ''
                  cp THIRD_PARTY_NOTICES "$out/Applications/magpie.app/Contents/Resources/"
                '';
              postFixup =
                (old.postFixup or "")
                + final.lib.optionalString isDarwin ''
                  ${final.lib.getExe final.rcodesign} sign --entitlements-xml-file ${old.src}/build/darwin/magpie.entitlements "$out/Applications/magpie.app"
                '';
            });
          magpie-cli = (xyenonMagpie.override {guiSupport = false;}).overrideAttrs (old:
            sharedMagpieAttrs old
            // {
              pname = "magpie-cli";
            });
          uniconverter = inputs.uniconverter.packages.${sys}.default;
          unihistory = inputs.unihistory.packages.${sys}.default;
          nur =
            prev.nur
            // {
              repos =
                prev.nur.repos
                // {
                  so1ve = import inputs.so1ve-nur {
                    pkgs = import inputs.so1ve-nur.inputs.nixpkgs {
                      system = sys;
                      config.allowUnfree = true;
                    };
                  };
                };
            };
          nox = inputs.nox.packages.${sys}.default;
          tix = inputs.tix.packages.${sys}.default;
          inherit tree-sitter-narra;
          tree-sitter = prev.tree-sitter.overrideAttrs (old: {
            passthru =
              old.passthru
              // {
                inherit grammarsScope;
                inherit (grammarsScope) allGrammars withPlugins;
              };
          });
          zed-narra = inputs.zed-narra.packages.${sys}.default;
          llama-cpp-mzwing = let
            pkg = inputs.llama-cpp.packages.${sys}.default;
          in
            if isDarwin
            then
              pkg.overrideAttrs {
                # package.nix forces GGML_NATIVE=OFF (M1 baseline), skipping ARMv8.6 BFDOT/i8mm and M4 SME
                env.NIX_CFLAGS_COMPILE = "-mcpu=apple-m4";
              }
            else pkg;
          git-cow = final.nur.repos.mzwing.git-cow;
          claude-hud = final.nur.repos.mzwing.claude-hud;
          magpie-verify = final.callPackage ../_pkgs/magpie-verify {};
          sing-box-check = inputs.sing-box-check.packages.${sys}.default;
          tangled-cli = inputs.tangled.packages.${sys}.cli;
        })
    ]
    ++ builtins.attrValues config.mzwing.patches;

  config.mzwing.internal."core/overlays".system = {inputs, ...}: {
    nixpkgs.overlays = config.mzwing.lib.overlaysFor inputs;
  };
}
