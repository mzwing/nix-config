{
  # generate-stubs-runtime.nix runs Linux-only patchelf unconditionally, breaking [stubs.generate] on Darwin; drop once upstream guards it
  # It also builds lib.hm from a lib without hm, so HM's deprecations.nix fails on lib.hm; drop once upstream uses stdlib-extended.nix
  mzwing.patches.tix = final: prev: {
    tix = prev.tix.overrideAttrs (old: {
      meta = (old.meta or {}) // {mainProgram = "tix";};
      postInstall =
        (old.postInstall or "")
        + ''
          substituteInPlace $out/share/tix/generate-stubs-runtime.nix \
            --replace-fail \
              '        hmLib = import (hmSrc + "/modules/lib") { lib = quietLib; };
                  extendedLib = quietLib.extend (_self: _super: { hm = hmLib; });' \
              '        extendedLib = import (hmSrc + "/modules/lib/stdlib-extended.nix") quietLib;' \
            --replace-fail \
              'nativeBuildInputs = [ pkgs.patchelf ];' \
              'nativeBuildInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.patchelf ];' \
            --replace-fail \
              '    patchelf \
                --set-interpreter "$(cat ''${pkgs.stdenv.cc}/nix-support/dynamic-linker)" \
                --set-rpath "''${lib.makeLibraryPath [ pkgs.stdenv.cc.libc pkgs.stdenv.cc.cc.lib ]}" \
                ./tix' \
              '    if command -v patchelf >/dev/null; then
                patchelf \
                  --set-interpreter "$(cat ''${pkgs.stdenv.cc}/nix-support/dynamic-linker)" \
                  --set-rpath "''${lib.makeLibraryPath [ pkgs.stdenv.cc.libc pkgs.stdenv.cc.cc.lib ]}" \
                  ./tix
              fi'
        '';
    });
  };
}
