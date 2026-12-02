{
  config,
  lib,
  pkgs,
  ...
}: let
  jsonFormat = pkgs.formats.json {};
  defaults = config.programs.vscode.profileDefaults;
  profileType = lib.types.attrsOf (lib.types.submodule {
    config = lib.mkMerge [
      (lib.mkIf (defaults.extensions != []) {extensions = defaults.extensions;})
      (lib.mkIf (defaults.userSettings != {}) {userSettings = lib.mapAttrs (_: lib.mkDefault) defaults.userSettings;})
      (lib.mkIf defaults.enableMcpIntegration {enableMcpIntegration = lib.mkDefault true;})
    ];
  });
in {
  options.programs.vscode = {
    profileDefaults = {
      extensions = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
      };
      userSettings = lib.mkOption {
        type = jsonFormat.type;
        default = {};
      };
      enableMcpIntegration = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };
    };
    profiles = lib.mkOption {type = profileType;};
  };
  options.programs.vscodium.profiles = lib.mkOption {type = profileType;};
}
