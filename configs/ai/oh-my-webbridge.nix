{
  mzwing.configs."ai/oh-my-webbridge" = {
    triggers = [
      "ai/oh-my-webbridge"
      "oh-my-webbridge"
      "omw"
    ];
    managesNixPackage = true;

    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      inherit (import ../../modules/lib/text-edits.nix) applyEdits;
      omw = pkgs.nur.repos.mzwing.oh-my-webbridge;
      skillSource = config.programs.agent-skills.sources.oh-my-webbridge-skills;
      dataDir =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${config.home.homeDirectory}/Library/Application Support/oh-my-webbridge"
        else "${config.xdg.configHome}/oh-my-webbridge";
    in {
      mzwing.ci.packages = [omw];
      home = {
        packages = [omw];
        sessionVariables.OMW_UPDATE = "off";
        guiSessionVariables.OMW_UPDATE = "off";
      };

      launchd.agents.oh-my-webbridge = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        enable = true;
        restartTriggers = [omw];
        config = {
          Label = "app.oh-my-webbridge";
          ProgramArguments = [
            (lib.getExe omw)
            "serve"
          ];
          EnvironmentVariables = {
            OMW_HOME = dataDir;
            OMW_UPDATE = "off";
          };
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 5;
          ProcessType = "Background";
          StandardOutPath = "/dev/null";
          StandardErrorPath = "/dev/null";
        };
      };

      systemd.user.services.oh-my-webbridge = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        Unit = {
          Description = "oh-my-webbridge local browser bridge";
          After = ["network.target"];
          StartLimitIntervalSec = 60;
          StartLimitBurst = 5;
        };
        Service = {
          ExecStart = "${lib.getExe omw} serve";
          Environment = [
            "OMW_HOME=${dataDir}"
            "OMW_UPDATE=off"
          ];
          Restart = "on-failure";
          RestartSec = 3;
          UMask = "0077";
          NoNewPrivileges = true;
        };
        Install.WantedBy = ["default.target"];
      };

      programs.agent-skills.skills.explicit.oh-my-webbridge = lib.mkIf (hasSoftware "skills") {
        from = "oh-my-webbridge-skills";
        path = "skills/oh-my-webbridge";
        transform = _:
          applyEdits [
            {
              from = " or `dist/omw` in a checkout";
              to = "";
            }
            {
              from = "## Windows\n";
              until = "## Hand back the pages";
            }
          ]
          (builtins.readFile "${toString skillSource.path}/skills/oh-my-webbridge/SKILL.md");
      };
    };
  };
}
