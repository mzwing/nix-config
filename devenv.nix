{
  inputs,
  pkgs,
  ...
}: {
  languages.nix.enable = true;

  languages.shell.enable = true;

  languages.python = {
    enable = true;
    directory = "./internal/_pkgs/paperclip-tools";

    venv.enable = true;

    uv = {
      enable = true;
      sync.enable = true;
    };

    lsp.package = pkgs.ty;
  };

  packages = with pkgs; [
    act
    actionlint
    alejandra
    just
    nixos-rebuild-ng
    ruff
    inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.tix.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.nur-packages.packages.${pkgs.stdenv.hostPlatform.system}.cnb-cli
  ];

  files = let
    mcpServers.devenv = {
      command = "devenv";
      args = ["mcp"];
    };
  in {
    ".mcp.json".json = {inherit mcpServers;};
    ".agents/plugins/devenv/plugin.json".json.name = "devenv";
    ".agents/plugins/devenv/mcp_config.json".json = {inherit mcpServers;};
  };

  enterTest = ''
    act --version
    actionlint -version
    alejandra --version
    which agenix
    just --version
    nixd --version
    ruff --version
    shellcheck --version
    shfmt --version
    python --version
    uv --version
    ty --version
    tix --version
  '';
}
