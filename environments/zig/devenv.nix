{...}: {
  languages.zig.enable = true;

  enterTest = ''
    zig version
    zls --version
  '';
}
