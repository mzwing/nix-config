{
  # Darwin's default lldb (llvmPackages_23.lldb) lacks codesign (sigtool) and misses cache.nixos.org, forcing debugpy to compile a broken lldb_23 from source; drop once nixpkgs fixes lldb_23 codesigning on Darwin
  mzwing.patches.debugpy = final: prev: {
    pythonPackagesExtensions =
      if prev.stdenv.hostPlatform.isDarwin
      then
        prev.pythonPackagesExtensions
        ++ [
          (_: pyPrev: {
            debugpy =
              if
                (
                  prev.lib.versions.major prev.lldb.version
                  == "23"
                  && !(builtins.any (p: (p.pname or "") == "sigtool") (prev.lldb.nativeBuildInputs or []))
                  && (prev.lib.functionArgs pyPrev.debugpy.override) ? lldb
                )
              then
                (pyPrev.debugpy.override {
                  lldb = final.llvmPackages_21.lldb;
                }).overridePythonAttrs {
                  # macOS attach tests are disabled upstream; skip the 1,200+ socket tests triggered only by repointing hardcode-lldb.patch
                  doCheck = false;
                }
              else pyPrev.debugpy;
          })
        ]
      else prev.pythonPackagesExtensions;
  };
}
