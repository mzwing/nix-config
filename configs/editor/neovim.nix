{
  mzwing.configs."editor/neovim" = {
    managesNixPackage = true;
    # TODO: Configure neovim completely.
    home = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      nixLsp = import ../../data/nix-lsp.nix {inherit pkgs;};
    in {
      mzwing.ci.packages = [pkgs.tix];
      programs.neovim = {
        enable = true;
        defaultEditor = lib.mkDefault true;
        viAlias = true;
        vimAlias = true;
        vimdiffAlias = true;
        extraPackages = with pkgs; [
          alejandra
          ast-grep
          luarocks
          nixd
          tix
        ];
        initLua = ''
          if vim.lsp and vim.lsp.enable then
            vim.lsp.enable({ "nixd", "tix" })
          end
        '';
      };
      programs.fish.shellAliases = lib.mkIf (hasSoftware "fish") {
        n = "nvim";
      };
      xdg.configFile."nvim/lsp/nixd.lua".text = ''
        ---@type vim.lsp.Config
        return {
          cmd = { "${nixLsp.nixd}" },
          root_markers = { "flake.nix", ".git" },
          filetypes = { "nix" },
          settings = vim.json.decode([==[${builtins.toJSON {nixd = nixLsp.nixdSettings;}}]==]),
        }
      '';
      xdg.configFile."nvim/lsp/tix.lua".text = ''
        ---@type vim.lsp.Config
        return {
          cmd = { "${nixLsp.tix}", "lsp" },
          root_markers = { "tix.toml", "flake.nix", ".git" },
          filetypes = { "nix" },
          init_options = vim.json.decode([==[${builtins.toJSON nixLsp.tixInitOptions}]==]),
          on_attach = function(client)
            client.server_capabilities.documentFormattingProvider = false
          end,
        }
      '';
    };
  };
}
