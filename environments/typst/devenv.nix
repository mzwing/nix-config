{...}: {
  languages.typst.enable = true;

  enterTest = ''
    typst --version
    tinymist --version
    typstyle --version
  '';
}
