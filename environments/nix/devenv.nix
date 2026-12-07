{
  inputs,
  pkgs,
  ...
}: {
  languages.nix.enable = true;

  packages = with pkgs; [
    alejandra
    just
    inputs.tix.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  enterTest = ''
    alejandra --version
    just --version
    nixd --version
    tix --version
  '';
}
