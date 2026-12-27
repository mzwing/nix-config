{
  # Zig 0.16.0's generated zig2.c passes uintptr_t* to uint64_t* helpers on LP64 Darwin, which Clang 23 rejects under -Wincompatible-pointer-types, and stage3 declares 8 GB max_rss (>7 GiB on GitHub macOS runners); drop once nixpkgs fixes zig_0_16 on Darwin or libghostty-vt-0_1 drops zig_0_16
  mzwing.patches.zig = final: prev: {
    zig_0_16 =
      if
        (
          prev.stdenv.hostPlatform.isDarwin
          && prev.zig_0_16.version == "0.16.0"
          && !(prev.lib.hasInfix "Wno-incompatible-pointer-types" (prev.zig_0_16.postPatch or ""))
        )
      then
        prev.zig_0_16.overrideAttrs (old: {
          cmakeFlags =
            (old.cmakeFlags or [])
            ++ [
              (prev.lib.cmakeFeature "ZIG_EXTRA_BUILD_ARGS" "--maxrss;8000000000")
            ];
          postPatch =
            (old.postPatch or "")
            + ''
              substituteInPlace CMakeLists.txt \
                --replace-fail \
                  'set(ZIG2_COMPILE_FLAGS "-std=c99 -O0' \
                  'set(ZIG2_COMPILE_FLAGS "-std=c99 -O0 -Wno-incompatible-pointer-types'
            '';
        })
      else prev.zig_0_16;
  };
}
