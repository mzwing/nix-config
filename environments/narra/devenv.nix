{
  inputs,
  pkgs,
  ...
}: {
  packages = [
    inputs.nur-packages.packages.${pkgs.stdenv.hostPlatform.system}.narra
    pkgs.stdenv.cc
  ];

  git-hooks.hooks.narrac-fmt = {
    enable = true;
    entry = "narrac fmt --check";
    files = "\\.nra$";
    pass_filenames = false;
  };

  enterTest = ''
    narrac --version
    cc --version
  '';
}
