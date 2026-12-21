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
      nixLsp = import ../../../data/nix-lsp.nix {inherit pkgs;};
      inherit (nixLsp) alejandra nixd tix nixdSettings;
      wincPlugin = import ./_data/plugin.nix {
        inherit pkgs tix;
        hasJujutsu = hasSoftware "jujutsu";
      };
    in
      lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        mzwing.ci.packages = [
          pkgs.alejandra
          pkgs.nginx-language-server
          pkgs.nixd
          pkgs.nox
          pkgs.tix
        ];
        # Winc follows symlinks on save (failing against /nix/store) and writes 0600 whenever lsp.servers is present
        home.mutableJson.wincConfig = {
          target = "${config.home.homeDirectory}/Library/Application Support/winc/config.json";
          mode = "0600";
          createIfMissing = true;
          settings = {
            theme = "dark";
            darkTheme = "plugin:mzwing.nix-config/themes/dark-modern.json";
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
            terminal = {
              enabled = true;
              external = "Ghostty.app";
              shell = "fish";
              position = "bottom";
            };
            git = {
              enabled = true;
              autoFetch = true;
            };
            remote.enabled = true;
            lsp = {
              enabled = true;
              inlayHints = true;
              commands = {
                nix = [
                  nixd
                  {
                    command = tix;
                    args = ["lsp"];
                  }
                ];
                nginx = lib.getExe pkgs.nginx-language-server;
                narra = {
                  command = lib.getExe pkgs.nox;
                  args = ["lsp"];
                };
              };
              servers = {
                nixd.settings.nixd = nixdSettings;
                tix.initializationOptions = nixLsp.tixInitOptions;
              };
            };
            format.commands.nix = "${alejandra} --quiet";
            plugins = {
              enabled = true;
              dev = ["${wincPlugin}"];
              active."mzwing.nix-config" = true;
            };
          };
        };
      };
  };
}
