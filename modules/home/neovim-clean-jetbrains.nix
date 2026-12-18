{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.neovim.cleanJetbrainsServer;
in {
  options.programs.neovim.cleanJetbrainsServer = {
    enable = lib.mkEnableOption "prune outdated JetBrains Neovim server builds";
    rootDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.dataHome}/nvim/intellij-lsp/server";
    };
    pluginPackage = lib.mkOption {type = lib.types.package;};
  };

  config.home.activation.pruneOldNeovimIntellijServers = lib.mkIf cfg.enable (lib.hm.dag.entryAfter ["writeBoundary"] ''
    (
      shopt -s nullglob
      root=${lib.escapeShellArg cfg.rootDir}
      current=$(${lib.getExe pkgs.luajit} -e 'local v = dofile(arg[1]).version; assert(type(v) == "string" and v ~= ""); io.write(v)' ${cfg.pluginPackage}/lua/intellij-lsp/server_bundles.lua)
      for entry in "$root"/* "$root"/downloads/*; do
        case ''${entry##*/} in
          "$current" | "$current.lock" | "$current.partial" | downloads | "intellij-server-$current."* | "intellij-server-$current-"*) ;;
          *) run rm -rf "$entry" ;;
        esac
      done
    )
  '');
}
