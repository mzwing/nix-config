{
  inputs,
  pkgs,
  ...
}: {
  languages.nix = {
    enable = true;
    lsp.enable = true;
  };

  languages.python = {
    enable = true;
    directory = "./scripts/paperclip";

    venv.enable = true;

    uv = {
      enable = true;
      sync.enable = true;
    };

    lsp = {
      enable = true;
      package = pkgs.ty;
    };
  };

  packages =
    (with pkgs; [
      act
      actionlint
      alejandra
      just
      nixd
      nixos-rebuild-ng
      ruff
      shellcheck
      shfmt
      inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
    ])
    ++ (with inputs.nur-packages.packages.${pkgs.stdenv.hostPlatform.system}; [
      typenix
      cnb-cli
    ]);

  enterTest = ''
    act --version
    actionlint -version
    alejandra --version
    which agenix
    just --version
    nixd --version
    ruff --version
    shellcheck --version
    shfmt --version
    python --version
    uv --version
    ty --version
    typenix --version
  '';
}
