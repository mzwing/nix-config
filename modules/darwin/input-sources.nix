{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.system.inputSources;
  hasEntries = cfg.register != [] || cfg.enabled != [] || cfg.disabled != [];
  cliArgs =
    ["apply"]
    ++ lib.concatMap (path: ["--register" path]) cfg.register
    ++ lib.concatMap (id: ["--enable" id]) cfg.enabled
    ++ lib.concatMap (id: ["--disable" id]) cfg.disabled;
in {
  options.system.inputSources = {
    package = lib.mkPackageOption pkgs "darwin-input-sources" {};
    user = lib.mkOption {
      type = lib.types.str;
      default = config.system.primaryUser;
      defaultText = lib.literalExpression "config.system.primaryUser";
    };
    register = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    enabled = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    disabled = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
  };

  config = lib.mkIf hasEntries {
    system.requiresPrimaryUser =
      lib.mkIf
      (options.system.inputSources.user.highestPrio == (lib.mkOptionDefault {}).priority)
      ["system.inputSources"];

    # Run after Homebrew installs input method bundles and Home Manager links their data
    system.activationScripts.postActivation.text = lib.mkAfter ''
      (
        inputSourcesUser=${lib.escapeShellArg cfg.user}
        inputSourcesUid="$(/usr/bin/id -u -- "$inputSourcesUser")"
        inputSourcesParentArgs="$(/bin/ps -p "$PPID" -ww -o args= || true)"
        if [[ -v DRY_RUN || "$inputSourcesParentArgs" == *" --dry-run"* ]]; then
          echo >&2 "Would apply macOS input sources for $inputSourcesUser"
        elif ! /bin/launchctl print "gui/$inputSourcesUid" >/dev/null 2>&1; then
          echo >&2 "warning: no active GUI session for $inputSourcesUser; skipping input source updates"
        else
          echo >&2 "configuring input sources..."
          /bin/launchctl asuser "$inputSourcesUid" /usr/bin/sudo --user="$inputSourcesUser" --set-home ${lib.escapeShellArg (lib.getExe cfg.package)} ${lib.escapeShellArgs cliArgs}
        fi
      )
    '';
  };
}
