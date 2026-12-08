let
  endpoint = import ../../data/magpie.nix;
in {
  mzwing.configs."editor/zed" = {
    triggers = [
      "editor/zed"
      "zed"
      "zed-editor"
    ];
    managesNixPackage = true;
    home = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      nixLsp = import ../../data/nix-lsp.nix {inherit pkgs;};
      inherit (nixLsp) alejandra nixd tix nixdSettings;
      jsLanguages = [
        "JavaScript"
        "TypeScript"
        "TSX"
      ];
      typescriptServers = [
        "typescript-ls"
        "!vtsls"
        "!typescript-language-server"
        "!deno"
        "..."
      ];
      oxfmtLanguages = [
        "CSS"
        "GraphQL"
        "Handlebars"
        "HTML"
        "JavaScript"
        "JSON"
        "JSON5"
        "JSONC"
        "JSX"
        "LESS"
        "Markdown"
        "MDX"
        "SCSS"
        "Svelte"
        "TOML"
        "TSX"
        "TypeScript"
        "Vue.js"
        "YAML"
      ];
      magpieModel = lib.recursiveUpdate {
        reasoning_effort = "high";
        capabilities = {
          tools = true;
          images = true;
          parallel_tool_calls = false;
          prompt_cache_key = false;
          interleaved_reasoning = true;
        };
      };
    in
      lib.mkMerge [
        (lib.mkIf (hasSoftware "magpie") {
          home.guiSessionDarwinAgentName = "zed-magpie-api-key";
          home.guiSessionVariables.MAGPIE_API_KEY = "magpie-zed";
        })
        {
          mzwing.ci.packages = [
            pkgs.alejandra
            pkgs.nginx-language-server
            pkgs.nixd
            pkgs.tix
          ];
          programs.zed-editor = {
            enable = true;
            extensions = [
              "assembly"
              "bookmark"
              "caddyfile"
              "crates-lsp"
              "dart"
              "deno"
              "desktop"
              "dockerfile"
              "editorconfig"
              "emmet"
              "env"
              "fish"
              "flutter-snippets"
              "git-firefly"
              "github-actions"
              "github-actions-snippets"
              "go-snippets"
              "gosum"
              "graphql"
              "java"
              "javascript-snippets"
              "json5"
              "jsonl"
              "just"
              "kotlin"
              "make"
              "markdown-snippets"
              "markdownlint"
              "mcp-server-context7"
              "neocmake"
              "nginx"
              "nix"
              "oxc"
              "path-server-lsp"
              "powershell"
              "python-autodoc-lsp"
              "python-snippets"
              "rainbow-csv"
              "rlsp-yaml"
              "ruby"
              "scss"
              "seti-icons"
              "solid-typescript-snippets"
              "svelte"
              "swift"
              "todo-highlight-language-server"
              "toml"
              "tsgo"
              "typescript-snippets"
              "typst"
              "vscode-dark-modern"
              "vue"
              "xml"
              "zig"
            ];
            userSettings = {
              base_keymap = "VSCode";
              theme = "VSCode Dark Modern";
              icon_theme = "Seti Icon Theme";
              ui_font_family = "JetBrainsMono Nerd Font";
              buffer_font_family = "JetBrainsMono Nerd Font";
              buffer_font_size = 13;
              tab_size = 2;
              soft_wrap = "editor_width";
              autosave = "on_focus_change";
              minimap.show = "always";
              indent_guides.background_coloring = "indent_aware";
              diagnostics.inline.enabled = true;
              use_smartcase_search = true;
              search = {
                center_on_match = true;
                include_ignored = true;
              };
              status_bar.active_encoding_button = "enabled";
              project_panel.dock = "left";
              git_panel.dock = "left";
              agent = {
                dock = "right";
                default_model = {
                  provider = "magpie";
                  model = "claude-opus-5-5";
                  enable_thinking = true;
                };
              };
              # Zed forwards user settings to SSH remotes, where a local /nix/store path would not exist
              agent_servers =
                lib.optionalAttrs (hasSoftware "omp") {
                  omp = {
                    type = "custom";
                    command = "omp";
                    args = ["acp"];
                  };
                }
                // lib.optionalAttrs (hasSoftware "antigravity") {
                  Antigravity = {
                    type = "custom";
                    command = "agy";
                    args = ["acp"];
                    default_config_options.mode = "accept-edits";
                  };
                };
              language_models.openai_compatible.magpie = {
                api_url = endpoint.baseUrl;
                available_models = map magpieModel [
                  {
                    name = "claude-opus-5-5";
                    max_tokens = 1000000;
                    max_output_tokens = 128000;
                  }
                  {
                    name = "gpt-6.1-sol";
                    max_tokens = 500000;
                    max_output_tokens = 128000;
                  }
                  {
                    name = "deepseek-v4-pro";
                    max_tokens = 1000000;
                    max_output_tokens = 393216;
                    capabilities.images = false;
                  }
                  {
                    name = "deepseek-flash";
                    max_tokens = 1000000;
                    max_output_tokens = 393216;
                  }
                  {
                    name = "k3";
                    max_tokens = 1048576;
                    max_output_tokens = 131072;
                  }
                ];
              };
              telemetry = {
                diagnostics = false;
                metrics = false;
              };
              lsp = {
                nixd = {
                  binary.path = nixd;
                  settings.nixd = nixdSettings;
                };
                # Zed's nix extension only registers nixd and nil slots, so tix runs in nil's slot alongside nixd
                nil = {
                  binary = {
                    path = tix;
                    arguments = ["lsp"];
                  };
                  initialization_options = nixLsp.tixInitOptions;
                };
                nginx.binary.path = lib.getExe pkgs.nginx-language-server;
              };
              prettier.allowed = true;
              languages =
                lib.genAttrs jsLanguages (_: {language_servers = typescriptServers;})
                // {
                  Nix = {
                    language_servers = [
                      "nixd"
                      "nil"
                      "..."
                    ];
                    formatter.external = {
                      command = alejandra;
                      arguments = ["--quiet"];
                    };
                  };
                  Python.language_servers = [
                    "ty"
                    "ruff"
                    "!basedpyright"
                    "!pyright"
                    "!pylsp"
                    "..."
                  ];
                };
              profiles = {
                Deno.settings = {
                  lsp.deno.settings.deno.enable = true;
                  languages = lib.genAttrs jsLanguages (_: {
                    language_servers = [
                      "deno"
                      "!typescript-ls"
                      "!vtsls"
                      "!typescript-language-server"
                      "!eslint"
                      "!oxlint"
                      "!oxfmt"
                      "..."
                    ];
                    formatter.language_server.name = "deno";
                  });
                };
                Web.settings.languages = lib.genAttrs oxfmtLanguages (_: {formatter.language_server.name = "oxfmt";});
              };
            };
            userTasks = [
              {
                label = "tix: check";
                command = tix;
                args = ["check"];
              }
            ];
            installRemoteServer = !pkgs.stdenv.hostPlatform.isDarwin;
          };
        }
      ];
  };
}
