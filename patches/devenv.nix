{
  # nixVersions.nixComponents_git moved to libgit2 2.0 while devenv 2.4.0 builds Nix 2.35; drop once NixOS/nixpkgs#607650 reaches unstable
  mzwing.patches.devenv = final: prev: {
    devenv = prev.devenv.override {
      nixVersions =
        final.nixVersions
        // {
          nixComponents_git = final.nixVersions.nixComponents_2_35;
        };
    };
  };
}
