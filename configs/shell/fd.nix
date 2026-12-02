{
  mzwing.configs."shell/fd" = {
    managesNixPackage = true;
    home.programs.fd = {
      enable = true;
      ignores = [
        ".git/"
        "node_modules/"
      ];
    };
  };
}
