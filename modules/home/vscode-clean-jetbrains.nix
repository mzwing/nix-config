{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.vscode.cleanJetbrainsServer;
in {
  options.programs.vscode.cleanJetbrainsServer = {
    enable = lib.mkEnableOption "prune outdated JetBrains server builds";
    rootDir = lib.mkOption {
      type = lib.types.str;
      default = "${
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${config.home.homeDirectory}/Library/Application Support"
        else config.xdg.dataHome
      }/JetBrains/IntelliJServer/servers/intellij-server";
    };
    extensionPackage = lib.mkOption {type = lib.types.package;};
  };

  config.home.activation.pruneOldIntellijServers = lib.mkIf cfg.enable (lib.hm.dag.entryAfter ["writeBoundary"] ''
    (
      shopt -s nullglob
      root=${lib.escapeShellArg cfg.rootDir}
      current=$(${lib.getExe pkgs.jq} -r .version ${cfg.extensionPackage}/share/vscode/extensions/${cfg.extensionPackage.vscodeExtUniqueId}/server-bundle.json)
      for entry in "$root"/* "$root"/server-downloads/*; do
        case ''${entry##*/} in
          "$current" | "$current.lock" | server-downloads) ;;
          *) run rm -rf "$entry" ;;
        esac
      done
    )
  '');
}
