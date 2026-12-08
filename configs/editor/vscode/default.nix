{
  mzwing.configs."editor/vscode" = {
    triggers = [
      "editor/vscode"
      "vscode"
      "visual-studio-code"
      "vscodium"
      "code-server"
    ];
    managesNixPackage = true;
    darwin.homebrew.casks = ["visual-studio-code"];
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      ext = import ./_data/extensions.nix pkgs;
      settings = import ./_data/settings.nix pkgs;

      core = with ext; base ++ git ++ remote ++ nixTools ++ shellTools;
      web = ext.webUi ++ ext.webJs;

      mkProfile = extensions: userSettings: {
        inherit extensions;
        userSettings = settings.core // userSettings;
        inherit (settings) keybindings;
      };

      profiles = {
        default = mkProfile core {};
        nodejs = mkProfile (core ++ web) settings.webJs;
        react = mkProfile (core ++ web ++ ext.react) settings.webJs;
        vue = mkProfile (core ++ web ++ ext.vue) settings.webJs;
        svelte = mkProfile (core ++ web ++ ext.svelte) (settings.webJs // {"svelte.enable-ts-plugin" = true;});
        lit = mkProfile (core ++ web ++ ext.lit) settings.webJs;
        solid = mkProfile (core ++ web ++ ext.solid) settings.webJs;
        bun = mkProfile (core ++ web ++ ext.bun) settings.webJs;
        deno = mkProfile (core ++ ext.webUi ++ ext.deno) {};
        rust = mkProfile (core ++ ext.rust ++ ext.lldb ++ ext.tauri) {};
        c = mkProfile (core ++ ext.cpp ++ ext.lldb) {"cmake.configureOnOpen" = true;};
        go = mkProfile (core ++ ext.go) {"go.toolsManagement.autoUpdate" = true;};
        java = mkProfile (core ++ ext.java) {
          "[xml]"."editor.defaultFormatter" = "redhat.vscode-xml";
          "redhat.telemetry.enabled" = true;
          "intellij.region" = "apac";
          "intellij.dataSharing" = "none";
        };
        python = mkProfile (core ++ ext.python ++ ext.jupyter) {
          "[python]"."editor.defaultFormatter" = "ms-python.black-formatter";
          "python.analysis.typeCheckingMode" = "strict";
        };
        ruby = mkProfile (core ++ ext.ruby) {};
        swift = mkProfile (core ++ ext.swift ++ ext.lldb) {};
        dart = mkProfile (core ++ ext.dart) {};
        zig = mkProfile (core ++ ext.zig) {};
        narra = mkProfile (core ++ ext.narra) settings.narra;
        nix = mkProfile (core ++ ext.tix) settings.nix;
        shell = mkProfile (core ++ ext.ops) settings.ops;
        typst = mkProfile (core ++ ext.docs) {};
        ctf = mkProfile (core ++ ext.ctf) {};
      };

      intellijServerExtension = lib.findFirst (e: e.vscodeExtUniqueId == "jetbrains.intellij-server") null ext.java;
    in {
      mzwing.ci.packages = [
        pkgs.alejandra
        pkgs.nixd
        pkgs.tix
        pkgs.nur.repos.mzwing.narra
        pkgs.vscode-extensions.vadimcn.vscode-lldb
      ];
      programs = lib.mkMerge [
        (lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          vscode = {
            enable = true;
            package = null;
            inherit profiles;
          };
        })
        (lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          vscodium = {
            enable = true;
            inherit profiles;
          };
        })
        {
          vscode = {
            cleanJetbrainsServer = {
              enable = true;
              extensionPackage = intellijServerExtension;
            };
            profileDefaults.userSettings = lib.mkIf (hasSoftware "git") {
              "git.enableCommitSigning" = config.programs.git.signing.signByDefault;
              "git-graph.repository.sign.commits" = config.programs.git.signing.signByDefault;
              "git-graph.repository.sign.tags" = config.programs.git.signing.signByDefault;
            };
          };
        }
      ];

      xdg.configFile."VSCodium/product.json" = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        source = (pkgs.formats.json {}).generate "vscodium-product.json" {
          extensionsGallery = {
            serviceUrl = "https://marketplace.visualstudio.com/_apis/public/gallery";
            itemUrl = "https://marketplace.visualstudio.com/items";
            publisherUrl = "https://marketplace.visualstudio.com/publishers";
            extensionUrlTemplate = "https://www.vscode-unpkg.net/_gallery/{publisher}/{name}/latest";
            resourceUrlTemplate = "https://{publisher}.vscode-unpkg.net/{publisher}/{name}/{version}/{path}";
            controlUrl = "https://main.vscode-cdn.net/extensions/marketplace.json";
          };
        };
      };
    };
  };
}
