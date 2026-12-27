{
  # nixd 2.9.4 calls the removed 5-arg llvm::cl::ParseCommandLineOptions overload under Darwin's LLVM 23 stdenv; drop once NixOS/nixpkgs#606829 reaches nixpkgs-unstable
  mzwing.patches.nixd = final: prev: {
    nixd =
      if (prev.lib.functionArgs prev.nixd.override) ? llvmPackages
      then
        prev.nixd.override {
          llvmPackages = final.llvmPackages_21;
        }
      else prev.nixd;
  };
}
