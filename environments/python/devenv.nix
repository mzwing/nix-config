{pkgs, ...}: {
  languages.python = {
    enable = true;

    venv.enable = true;

    uv = {
      enable = true;
      sync.enable = true;
    };

    lsp.package = pkgs.ty;
  };

  packages = [pkgs.ruff];

  enterTest = ''
    python --version
    uv --version
    ruff --version
    ty --version
  '';
}
