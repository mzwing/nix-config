{pkgs, ...}: {
  languages.rust = {
    enable = true;
    channel = "nightly";
    components = [
      "rustc"
      "cargo"
      "clippy"
      "rustfmt"
      "rust-analyzer"
      "rust-src"
    ];
    cranelift.enable = pkgs.stdenv.hostPlatform.isLinux;
    mold.enable = pkgs.stdenv.hostPlatform.isLinux;
  };

  git-hooks.hooks = {
    rustfmt.enable = true;
    clippy.enable = true;
  };

  packages = [
    pkgs.cargo-nextest
    pkgs.cargo-pretty
    pkgs.crate2nix
    pkgs.sccache
  ];

  enterTest = ''
    rustc --version
    cargo --version
    cargo nextest --version
    sccache --version
    which cargo-pretty
    crate2nix --version
    rustfmt --version
    clippy-driver --version
    rust-analyzer --version
  '';
}
