{...}: {
  languages.shell.enable = true;

  enterTest = ''
    bash-language-server --version
    shellcheck --version
    shfmt --version
  '';
}
