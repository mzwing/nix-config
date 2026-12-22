{
  mzwing.configs."editor/winc" = {
    triggers = [
      "editor/winc"
      "winc"
    ];
    darwin.homebrew.casks = ["winc"];
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      inherit (config.mzwing.magpie) gateway;
      nixLsp = import ../../../data/nix-lsp.nix {inherit pkgs;};
      inherit (nixLsp) alejandra nixd tix nixdSettings;
      wincPlugin = import ./_data/plugin.nix {
        inherit pkgs tix;
        nox = lib.getExe pkgs.nox;
        hasJujutsu = hasSoftware "jujutsu";
      };
      devPluginDir = "${config.home.homeDirectory}/Library/Application Support/winc/dev-plugins/mzwing.nix-config";
      wincEnv = pkgs.writeShellScript "winc-env" ''
        exec "${pkgs.python3}/bin/python3" "${./_data/winc_env.py}" "$@"
      '';
      wincLsp = args: {
        command = "${wincEnv}";
        args = ["lsp"] ++ args;
      };
      jsLsp = [
        (wincLsp [
          "tsgo --lsp --stdio"
          "vtsls --stdio"
          "typescript-language-server --stdio"
          "tsc --lsp --stdio"
        ])
        (wincLsp [
          "oxlint --lsp"
          "oxc_language_server"
        ])
      ];
      oxcFormatLanguages = [
        "astro"
        "css"
        "graphql"
        "handlebars"
        "html"
        "javascript"
        "json"
        "less"
        "markdown"
        "mdx"
        "scss"
        "svelte"
        "toml"
        "tsx"
        "typescript"
        "vue"
        "yaml"
      ];
    in
      lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        mzwing.ci.packages = [
          pkgs.alejandra
          pkgs.nginx-language-server
          pkgs.nixd
          pkgs.nox
          pkgs.tix
        ];
        home.file."Library/Application Support/winc/commit-prompt.md".source = ./_data/commit-prompt.md;
        # Winc keys developmentPlugins permission grants by exact path, so copy out of /nix/store
        home.activation.wincDevPlugin = lib.hm.dag.entryAfter ["writeBoundary"] ''
          run bash -euo pipefail -c '
            src=$1
            target=$2
            parent=$(dirname "$target")
            mkdir -p "$parent"
            tmp=$(mktemp -d "$parent/.$(basename "$target").tmp.XXXXXX")
            old=""
            cleanup() {
              if [[ -n $tmp ]]; then
                rm -rf "$tmp"
              fi
              if [[ -n $old ]]; then
                if [[ ! -e $target && ! -L $target ]]; then
                  mv "$old" "$target"
                else
                  rm -rf "$old"
                fi
              fi
            }
            trap cleanup EXIT
            cp -RL "$src"/. "$tmp"/
            chmod -R u+w "$tmp"
            if [[ -e $target || -L $target ]]; then
              mv "$target" "$tmp.old"
              old="$tmp.old"
            fi
            mv "$tmp" "$target"
            tmp=""
          ' _ ${lib.escapeShellArg "${wincPlugin}"} ${lib.escapeShellArg devPluginDir}
        '';
        # Winc follows symlinks on save (failing against /nix/store) and writes 0600 whenever lsp.servers is present
        home.mutableJson.wincConfig = {
          target = "${config.home.homeDirectory}/Library/Application Support/winc/config.json";
          mode = "0600";
          createIfMissing = true;
          secretStrings = lib.optional (gateway.keyFile != null) {
            path = ["ai" "apiKey"];
            file = gateway.keyFile;
          };
          settings = {
            theme = "dark";
            darkTheme = "winc-night";
            keyboard.keymap = "vscode";
            editor = {
              font = "JetBrainsMono Nerd Font";
              size = 13;
              tabWidth = 2;
              insertSpaces = true;
              wordWrap = true;
              autoSave = "onFocusChange";
              minimap = true;
              bracketPairGuides = true;
              inlineDiagnostics = true;
              findInFiles = "sidebar";
              outlinePosition = "sidebar";
            };
            ui.font = "JetBrainsMono Nerd Font";
            tree = {
              confirmDragAndDrop = false;
              showIndentGuides = true;
            };
            markdown.frontVertical = true;
            files = {
              trimTrailingWhitespace = true;
              insertFinalNewline = true;
            };
            terminal = {
              enabled = true;
              external = "Ghostty.app";
              # GUI launches omit Nix bins from PATH
              shell = "/run/current-system/sw/bin/fish";
              position = "bottom";
              markErrors = true;
              gitEditor = true;
            };
            git = {
              enabled = true;
              autoFetch = true;
              stagingArea = true;
              commitTree = true;
              commitHistory = true;
              combinedDiff = true;
              generateCommitMessage = true;
            };
            remote = {
              enabled = true;
              gitIdentity = true;
            };
            update.autoCheck = false;
            ai =
              {
                inherit (gateway) baseUrl;
                protocol = "chatCompletions";
                model = "auto/deepseek-v4.1-flash";
                reasoningEffort = "xhigh";
              }
              // lib.optionalAttrs (gateway.keyFile == null) {
                apiKey = "magpie-winc";
              };
            lsp = {
              enabled = true;
              problems = true;
              inlayHints = true;
              commands = {
                c = wincLsp ["clangd"];
                cpp = wincLsp ["clangd"];
                go = wincLsp ["gopls"];
                javascript = jsLsp;
                latex = wincLsp ["texlab"];
                lua = wincLsp ["lua-language-server"];
                nginx = lib.getExe pkgs.nginx-language-server;
                nix = [
                  nixd
                  {
                    command = tix;
                    args = ["lsp"];
                  }
                ];
                python = [
                  (wincLsp [
                    "ty server"
                    "basedpyright-langserver --stdio"
                    "pyright-langserver --stdio"
                    "pylsp"
                  ])
                  (wincLsp ["ruff server"])
                ];
                rust = wincLsp [
                  "rust-analyzer"
                  "rust-glancer lsp"
                ];
                tsx = jsLsp;
                typescript = jsLsp;
                vue = wincLsp ["vue-language-server --stdio"];
              };
              servers = {
                nixd.settings.nixd = nixdSettings;
                tix.initializationOptions = nixLsp.tixInitOptions;
              };
            };
            format = {
              onSave = true;
              fixOnSave = true;
              commands =
                lib.genAttrs oxcFormatLanguages (_: "${wincEnv} format --file {file} -- oxfmt --stdin-filepath {file}")
                // {
                  nix = "${alejandra} --quiet";
                };
            };
            plugins = {
              enabled = true;
              dev = [devPluginDir];
              active."mzwing.nix-config" = true;
            };
          };
        };
      };
  };
}
