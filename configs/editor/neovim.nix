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
      mzwing.ci.packages = [pkgs.tree-sitter-narra];
      programs.neovim = {
        enable = true;
        defaultEditor = lib.mkDefault true;
        viAlias = true;
        vimAlias = true;
        vimdiffAlias = true;
        cleanJetbrainsServer = {
          enable = true;
          pluginPackage = pkgs.vimPlugins.intellij-lsp-nvim;
        };
        plugins =
          (with pkgs.vimPlugins; [
            intellij-lsp-nvim
            nvim-dap
          ])
          ++ [(pkgs.neovimUtils.grammarToPlugin pkgs.tree-sitter-narra)];
        extraPackages =
          (with pkgs; [
            alejandra
            ast-grep
            curl
            luarocks
            nixd
            nox
            tix
          ])
          ++ (
            if pkgs.stdenv.hostPlatform.isDarwin
            then [pkgs.unzip]
            else [
              pkgs.gnutar
              pkgs.gzip
            ]
          );
        initLua = ''
          vim.filetype.add({
            extension = {
              nra = "narra",
            },
          })

          if vim.lsp and vim.lsp.enable then
            vim.lsp.enable({ "nixd", "nox", "tix" })
          end

          local intellij_lsp = require("intellij-lsp")
          local intellij_opts = {
            accept_eula = true,
            region = "apac",
            data_sharing = "none",
            default_sdk = vim.env.JAVA_HOME,
            colorscheme = false,
          }

          if require("intellij-lsp.server_download").status({}) == "cached" then
            intellij_lsp.setup(intellij_opts)
          else
            -- setup() downloads the ~400 MB server bundle immediately even outside Java/Kotlin projects
            local group = vim.api.nvim_create_augroup("IntellijLspBootstrap", { clear = true })
            local function bootstrap()
              vim.api.nvim_del_augroup_by_id(group)
              intellij_lsp.setup(intellij_opts)
            end
            vim.api.nvim_create_autocmd("FileType", {
              group = group,
              pattern = { "java", "kotlin" },
              callback = bootstrap,
            })
            vim.api.nvim_create_autocmd("VimEnter", {
              group = group,
              once = true,
              callback = function()
                local cwd = vim.fs.normalize(vim.uv.cwd() or "")
                local home = vim.fs.normalize(vim.uv.os_homedir() or "")
                if
                  vim.fn.argc() == 0
                  and not vim.bo.modified
                  and cwd ~= ""
                  and cwd ~= home
                  and vim.fs.find(
                    require("intellij-lsp.client").BUILD_FILE_MARKERS,
                    { path = cwd, upward = true, type = "file", stop = home }
                  )[1]
                then
                  bootstrap()
                end
              end,
            })
          end
        '';
      };
      programs.fish.shellAliases = lib.mkIf (hasSoftware "fish") {
        n = "nvim";
      };
      xdg.configFile."nvim/lsp/nox.lua".text = ''
        ---@type vim.lsp.Config
        return {
          cmd = { "${lib.getExe pkgs.nox}", "lsp" },
          root_markers = { "nox.toml", ".nox.toml", "narra.toml", ".git" },
          filetypes = { "narra" },
        }
      '';
      xdg.configFile."nvim/ftplugin/narra.lua".text = ''
        vim.treesitter.start()
        vim.bo.commentstring = "// %s"
        vim.bo.tabstop = 2
        vim.bo.shiftwidth = 2
        vim.bo.expandtab = true
      '';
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
