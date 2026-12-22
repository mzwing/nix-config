{
  pkgs,
  tix,
  nox,
  hasJujutsu,
}: let
  inherit (pkgs) lib;
  manifest = {
    "$schema" = "https://winc.si/schema/plugin.schema.json";
    manifestVersion = 1;
    type = "declarative";
    id = "mzwing.nix-config";
    name = "nix-config";
    version = "0.1.0";
    winc = ">=0.3.978";
    description = "Declarative theme, languages, and commands from nix-config";
    # tix is invoked by Nix store path, and Winc requires the broad process permission for absolute-path commands
    permissions = ["process"];
    contributes = {
      themes = ["themes/dark-modern.json"];
      languages = [
        {
          id = "narra";
          name = "Narra";
          extensions = ["nra"];
          extends = "typescript";
          lineComments = ["//"];
          blockComments = [["/*" "*/"]];
          indentAfter = ["{" "[" "("];
          singleQuotes = true;
          backticks = true;
        }
        {
          language = "nginx";
          extensions = [
            "conf.default"
            "conf.template"
            "nginx"
          ];
          fileNames = [
            "nginx.conf"
            "mime.types"
            "fastcgi_params"
            "scgi_params"
            "uwsgi_params"
          ];
        }
      ];
      languageServers = [
        {
          language = "narra";
          command = nox;
          args = ["lsp"];
        }
      ];
      commands =
        [
          {
            id = "tix-check";
            title = "tix: check";
            command = tix;
            args = ["check"];
            shell = false;
            "in" = "terminal";
            when = {
              projectFiles = ["tix.toml"];
              remote = false;
            };
          }
        ]
        ++ lib.optionals hasJujutsu [
          {
            id = "jjui";
            title = "jjui";
            # Bare command so SSH remotes resolve their own jjui
            command = "jjui";
            shell = false;
            "in" = "terminal";
          }
        ];
      keybindings = lib.optionals hasJujutsu [
        {
          key = "alt+shift+j";
          command = "jjui";
        }
      ];
    };
  };
  manifestFile = pkgs.writeText "winc-nix-config-plugin.json" (builtins.toJSON manifest);
in
  # Winc rejects symlinks inside plugin directories, so copy regular files instead of linkFarm/symlinkJoin
  pkgs.runCommand "winc-nix-config-plugin" {} ''
    mkdir -p "$out/themes"
    cp ${manifestFile} "$out/plugin.json"
    cp ${./plugin/themes/dark-modern.json} "$out/themes/dark-modern.json"
  ''
