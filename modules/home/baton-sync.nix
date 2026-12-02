{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.baton-sync;
  credentialHelper = pkgs.writeShellScript "baton-credential" ''
    [ "$1" = get ] || exit 0
    echo username=${lib.escapeShellArg cfg.credentialUsername}
    # agenix on Darwin spells secret paths with $(getconf ...), so double-quote instead of single-quoting
    echo "password=$(cat "${cfg.tokenFile}")"
  '';
  script = pkgs.writeShellApplication {
    name = "baton-sync";
    runtimeInputs =
      [
        cfg.package
        pkgs.git
        pkgs.git-crypt
        pkgs.flock
        pkgs.coreutils
      ]
      ++ cfg.extraPathPackages;
    text = ''
      export BATON_HOME=${lib.escapeShellArg cfg.dataDir}
      export BATON_HOST=${lib.escapeShellArg cfg.hostName}
      export BATON_PROJECTS=${lib.escapeShellArg cfg.projectsDir}
      export BATON_PATH_MAP=${lib.escapeShellArg cfg.pathMap}

      credentials=(-c credential.helper= -c credential.helper=${credentialHelper})
      repo() {
        git -C "$BATON_HOME" "''${credentials[@]}" -c commit.gpgsign=false "$@"
      }

      if [ ! -e "$BATON_HOME/.git" ]; then
        git "''${credentials[@]}" clone ${lib.escapeShellArg cfg.repository} "$BATON_HOME"
        (cd "$BATON_HOME" && git-crypt unlock "${cfg.gitCryptKeyFile}")
      fi

      baton import
      exec 9>${lib.escapeShellArg "${cfg.cacheDir}/lock"}
      flock 9
      repo add -A
      repo diff --cached --quiet || repo commit -q -m "sync from $BATON_HOST"
      repo pull -q --rebase
      repo push -q
      exec 9>&-
      ${lib.optionalString (cfg.agents != []) "baton materialize ${lib.concatMapStringsSep " " (agent: "--in ${lib.escapeShellArg agent}") cfg.agents}"}
    '';
  };
  loop = pkgs.writeShellScript "baton-sync-loop" ''
    while :; do
      ${lib.getExe script} || :
      sleep ${toString cfg.interval}
    done
  '';
in {
  options.services.baton-sync = {
    enable = lib.mkEnableOption "scheduled Baton encrypted Git session sync";
    package = lib.mkOption {type = lib.types.package;};
    extraPathPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [];
    };
    repository = lib.mkOption {type = lib.types.str;};
    hostName = lib.mkOption {type = lib.types.str;};
    dataDir = lib.mkOption {type = lib.types.str;};
    cacheDir = lib.mkOption {type = lib.types.str;};
    projectsDir = lib.mkOption {type = lib.types.str;};
    pathMap = lib.mkOption {
      type = lib.types.str;
      default = "";
    };
    agents = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    interval = lib.mkOption {
      type = lib.types.int;
      default = 3600;
    };
    credentialUsername = lib.mkOption {
      type = lib.types.str;
      default = "git";
    };
    tokenFile = lib.mkOption {type = lib.types.str;};
    gitCryptKeyFile = lib.mkOption {type = lib.types.str;};
    afterSystemdUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [cfg.package pkgs.git-crypt script];
    launchd.agents.baton-sync = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      enable = true;
      config = {
        ProgramArguments = [(lib.getExe script)];
        StartInterval = cfg.interval;
        RunAtLoad = true;
        StandardOutPath = "${config.home.homeDirectory}/Library/Logs/baton-sync.log";
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/baton-sync.log";
      };
    };
    systemd.user.services.baton-sync = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      Unit = {
        Description = "Sync agent sessions";
        Requires = cfg.afterSystemdUnits;
        After = cfg.afterSystemdUnits;
      };
      Service.ExecStart = "${loop}";
      Install.WantedBy = ["default.target"];
    };
  };
}
