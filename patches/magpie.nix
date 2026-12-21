{
  # Upstream caps unpicked providers at 24 exposed models (const manyModels = 24) and slices the editor to 24 without a setting; drop once upstream removes or gates the cap
  mzwing.patches.magpie = final: prev: let
    # XYenon/nur-packages#502 builds internal/helperexe in preBuild, which buildGoModule forwards into fetchGoModules before go mod vendor runs; drop once upstream clears preBuild in overrideModAttrs
    goModules = prev.magpie.goModules.overrideAttrs {preBuild = "";};
    patchMagpie = pkg:
      pkg.overrideAttrs (old: {
        inherit goModules;
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace internal/provider/models.go \
              --replace-fail 'const manyModels = 24' 'const manyModels = 1 << 30'
            substituteInPlace internal/gui/assets/app.js \
              --replace-fail '.slice(0, draft.free ? 1e9 : 24)' '.slice(0, 1e9)'
          '';
      });
  in {
    magpie = patchMagpie prev.magpie;
    magpie-cli = patchMagpie prev.magpie-cli;
  };
}
