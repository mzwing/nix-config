{
  # vadimcn.vscode-lldb binds llvmPackages_19.lldb locally without passing it to callPackage ./adapter.nix, pulling Darwin's broken llvmPackages_23.lldb (missing codesign); drop once nixpkgs passes inherit lldb to adapter.nix or fixes lldb_23 codesigning on Darwin
  mzwing.patches.vscode-lldb = final: prev: {
    vscode-extensions =
      if prev.stdenv.hostPlatform.isDarwin
      then
        prev.lib.updateManyAttrsByPath [
          {
            path = [
              "vadimcn"
              "vscode-lldb"
            ];
            update = ext:
              ext.override {
                callPackage = final.newScope {
                  inherit (ext) lldb;
                };
              };
          }
        ]
        prev.vscode-extensions
      else prev.vscode-extensions;
  };
}
