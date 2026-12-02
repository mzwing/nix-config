{
  config,
  lib,
  pkgs,
  ...
}: let
  variables = config.home.guiSessionVariables;
in {
  options.home.guiSessionVariables = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = {};
  };
  options.home.guiSessionDarwinAgentName = lib.mkOption {
    type = lib.types.str;
    default = "gui-session-env";
  };

  config = lib.mkIf (variables != {}) {
    systemd.user.sessionVariables = lib.mkIf pkgs.stdenv.hostPlatform.isLinux variables;
    launchd.agents.${config.home.guiSessionDarwinAgentName} = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      enable = true;
      config = {
        ProgramArguments = ["/bin/sh" "-c" (lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "/bin/launchctl setenv ${lib.escapeShellArg name} ${lib.escapeShellArg value}") variables))];
        RunAtLoad = true;
      };
    };
  };
}
