{pkgs, ...}: {
  languages.c = {
    enable = true;
    lsp.package = pkgs.clang-tools;
  };

  env = {
    CMAKE_GENERATOR = "Ninja";
  };

  packages = with pkgs; [
    ccache
    clang
    cmake
    cmake-format
    cmake-lint
    ninja
    vcpkg-tool
  ];

  enterTest = ''
    ccache --version
    clang --version
    clangd --version
    clang-tidy --version
    cmake --version
    cmake-format --version
    cmakelint --version
    ninja --version
    vcpkg version
  '';
}
