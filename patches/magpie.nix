{
  # Upstream caps unpicked providers at 24/48 exposed models (manyModels, bestMany) and slices the editor to match without a setting; drop once upstream removes or gates the caps
  mzwing.patches.magpie = final: prev: let
    unlimitModels = pkg:
      pkg.overrideAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace internal/provider/models.go \
              --replace-fail 'const manyModels = 24' 'const manyModels = 1 << 30' \
              --replace-fail 'const bestMany = 48' 'const bestMany = 1 << 30'
            substituteInPlace internal/gui/assets/app.js \
              --replace-fail '.slice(0, draft.free || p.preset === "remote-magpie" ? 1e9 : draft.best ? 48 : 24)' '.slice(0, 1e9)'
          '';
      });
  in {
    magpie = unlimitModels prev.magpie;
    magpie-cli = unlimitModels prev.magpie-cli;
  };
}
