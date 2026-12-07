{...}: {
  languages.go = {
    enable = true;
    enableHardeningWorkaround = true;
    delve.enable = true;
  };

  enterTest = ''
    go version
    dlv version
    gopls version
  '';
}
