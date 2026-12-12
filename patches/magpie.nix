{
  # Upstream caps unpicked providers at 24 exposed models (const manyModels = 24) and slices the editor to 24 without a setting; drop once upstream removes or gates the cap
  mzwing.patches.magpie = final: prev: let
    unlimitModels = pkg:
      pkg.overrideAttrs (old: {
        inherit (pkg) goModules;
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
    magpie = unlimitModels prev.magpie;
    magpie-cli = unlimitModels prev.magpie-cli;
  };
}
