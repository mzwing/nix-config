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
        plugins = with pkgs.vimPlugins; [
          intellij-lsp-nvim
          nvim-dap
        ];
        extraPackages =
          (with pkgs; [
            alejandra
            ast-grep
            curl
            luarocks
            nur.repos.mzwing.narra
            nixd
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
            vim.lsp.enable({ "narra", "nixd", "tix" })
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
      xdg.configFile."nvim/lsp/narra.lua".text = ''
        ---@type vim.lsp.Config
        return {
          cmd = { "narrac", "lsp" },
          root_markers = { "narra.toml", ".git" },
          filetypes = { "narra" },
        }
      '';
      xdg.configFile."nvim/ftplugin/narra.lua".text = ''
        vim.bo.commentstring = "// %s"
        vim.bo.tabstop = 2
        vim.bo.shiftwidth = 2
        vim.bo.expandtab = true
      '';
      xdg.configFile."nvim/syntax/narra.vim".text = ''
        if exists("b:current_syntax")
          finish
        endif

        syn keyword narraConditional if else match
        syn keyword narraRepeat while for of in
        syn keyword narraStatement return break continue yield await
        syn keyword narraInclude import export from as
        syn keyword narraKeyword const let function struct enum trait implement type test async mutable opaque distinct unsafe extern uses implements derives is requires ensures typeof
        syn keyword narraType int bool char string void never f32 f64 i8 i16 i32 i64 u8 u16 u32 u64 usize isize
        syn keyword narraBoolean true false
        syn keyword narraConstant None
        syn keyword narraTodo contained TODO FIXME XXX NOTE

        syn match narraAnnotation "@[A-Za-z_][A-Za-z0-9_]*"
        syn match narraTypeName "\<[A-Z][A-Za-z0-9_]*\>"
        syn match narraConstantName "\<[A-Z][0-9]*[A-Z_][A-Z0-9_]*\>"
        syn match narraFunction "\<[a-z_][A-Za-z0-9_]*\ze\s*\(<[^<>()]*>\s*\)\?("

        syn match narraNumber "\<0[xX][0-9A-Fa-f_]\+\>"
        syn match narraNumber "\<0[bB][01_]\+\>"
        syn match narraNumber "\<0[oO][0-7_]\+\>"
        syn match narraNumber "\<[0-9][0-9_]*\(\.[0-9][0-9_]*\)\?\([eE][+-]\?[0-9]\+\)\?\>"

        syn match narraEscape contained "\\\%([ntr0"'\\`]\|x[0-9A-Fa-f]\{2}\|u[0-9A-Fa-f]\{4}\|u{[0-9A-Fa-f]\+}\)"
        syn region narraString start=+"+ skip=+\\\\\|\\"+ end=+"+ contains=narraEscape,@Spell
        syn match narraChar /'\%([^'\\]\|\\.\)*'/ display
        syn region narraBrace matchgroup=Delimiter start="{" end="}" transparent contains=TOP
        syn region narraTemplate start=+`+ skip=+\\\\\|\\`+ end=+`+ contains=narraTemplateExpr,narraEscape,@Spell
        syn region narraTemplateExpr matchgroup=Special start=+\''${+ end=+}+ contained contains=TOP

        syn match narraComment "//.*$" contains=narraTodo,@Spell
        syn region narraComment start="/\*" end="\*/" contains=narraTodo,@Spell

        hi def link narraConditional Conditional
        hi def link narraRepeat Repeat
        hi def link narraStatement Statement
        hi def link narraInclude Include
        hi def link narraKeyword Keyword
        hi def link narraType Type
        hi def link narraBoolean Boolean
        hi def link narraConstant Constant
        hi def link narraTodo Todo
        hi def link narraComment Comment
        hi def link narraAnnotation PreProc
        hi def link narraTypeName Type
        hi def link narraConstantName Constant
        hi def link narraFunction Function
        hi def link narraNumber Number
        hi def link narraEscape SpecialChar
        hi def link narraString String
        hi def link narraChar Character
        hi def link narraTemplate String

        syn sync minlines=100
        let b:current_syntax = "narra"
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
