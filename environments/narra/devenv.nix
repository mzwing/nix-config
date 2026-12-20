{
  inputs,
  pkgs,
  ...
}: {
  packages = [
    inputs.nox.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.nur-packages.packages.${pkgs.stdenv.hostPlatform.system}.narra
    pkgs.stdenv.cc
  ];

  git-hooks.hooks = {
    nox-fmt = {
      enable = true;
      entry = "nox fmt --check";
      files = "\\.nra$";
      pass_filenames = false;
    };
    nox-lint = {
      enable = true;
      entry = "nox lint";
      files = "\\.nra$";
      pass_filenames = false;
    };
  };

  enterTest = ''
    narrac --version
    nox --help >/dev/null
    cc --version
  '';
}
