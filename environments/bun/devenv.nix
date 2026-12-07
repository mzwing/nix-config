{pkgs, ...}: {
  languages = {
    javascript = {
      enable = true;
      nodejs.enable = false;
      bun = {
        enable = true;
        install.enable = true;
      };
      lsp.enable = false;
    };
    typescript = {
      enable = true;
      lsp.enable = false;
    };
  };

  packages = with pkgs; [
    oxfmt
    oxlint
  ];

  enterTest = ''
    bun --version
    tsc --version
    oxlint --version
    oxfmt --version
  '';
}
