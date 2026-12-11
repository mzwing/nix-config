{
  # generate-stubs-runtime.nix runs Linux-only patchelf unconditionally, breaking [stubs.generate] on Darwin; drop once upstream guards it
  mzwing.patches.tix = final: prev: {
    tix = prev.tix.overrideAttrs (old: {
      meta = (old.meta or {}) // {mainProgram = "tix";};
      postInstall =
        (old.postInstall or "")
        + ''
          substituteInPlace $out/share/tix/generate-stubs-runtime.nix \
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
