{
  config,
  lib,
  ...
}: let
  cfg = config.homebrew.mirrors;
  mirrorEnv = lib.filterAttrs (_: value: value != null) {
    HOMEBREW_API_DOMAIN = cfg.apiDomain;
    HOMEBREW_BOTTLE_DOMAIN = cfg.bottleDomain;
    HOMEBREW_BREW_GIT_REMOTE = cfg.brewGitRemote;
    HOMEBREW_CORE_GIT_REMOTE = cfg.coreGitRemote;
    HOMEBREW_PIP_INDEX_URL = cfg.pipIndexUrl;
  };
  envScript = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}") mirrorEnv);
in {
  options.homebrew.mirrors = {
    enable = lib.mkEnableOption "Homebrew mirror environment injection";
    apiDomain = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    bottleDomain = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    brewGitRemote = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    coreGitRemote = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    pipIndexUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
  };

  config = lib.mkIf cfg.enable {
    environment.variables = mirrorEnv;
    system.activationScripts.homebrew.text = lib.mkBefore ''
      ${envScript}
    '';
  };
}
