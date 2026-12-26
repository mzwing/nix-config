let
  providersFor = hostname: {
    omp.enabled = true;
    pi.enabled = true;
    antigravity =
      if hostname == "mzwing-matrix"
      then {
        enabled = true;
        # systemd starts outside SSH, while agy on a headless server is signed in over SSH
        env.SSH_CONNECTION = "paseo";
      }
      else {
        enabled = false;
      };
    claude.enabled = false;
    codex.enabled = false;
    copilot.enabled = false;
    muse.enabled = false;
    opencode.enabled = false;
  };
in {
  mzwing.configs."ai/paseo" = {
    managesNixPackage = true;

    darwin.homebrew.casks = ["paseo"];

    nixos = {
      config,
      hostname,
      inputs,
      lib,
      pkgs,
      secrets,
      type,
      username,
      ...
    }: let
      hm = config.home-manager.users.${username};
      desktopPackage = inputs.paseo.packages.${pkgs.stdenv.hostPlatform.system}.desktop;
    in {
      imports = [inputs.paseo.nixosModules.paseo];
      config = lib.mkMerge [
        (lib.mkIf (type == "desktop") {
          environment.systemPackages = [desktopPackage];
          mzwing.ci.packages = [desktopPackage];
        })
        (lib.mkIf (type != "desktop") {
          services.paseo = {
            enable = true;
            package = pkgs.symlinkJoin {
              name = "paseo-wrapped-${pkgs.paseo.version}";
              paths = [pkgs.paseo];
              nativeBuildInputs = [pkgs.makeWrapper];
              postBuild = ''
                wrapProgram $out/bin/paseo-server --run 'export XDG_RUNTIME_DIR=/run/user/$(${lib.getExe' pkgs.coreutils "id"} -u)'
              '';
            };
            user = username;
            group = config.users.users.${username}.group;
            dataDir = "${config.users.users.${username}.home}/.paseo";
            relay.enable = false;
            hostnames = [hostname];
            settings = {
              agents.providers = providersFor hostname;
              daemon.mcp.injectIntoAgents = true;
            };
          };
          systemd.services.paseo.serviceConfig.EnvironmentFile =
            if type == "container"
            then hm.age.secrets.paseo-password.path
            else config.age.secrets.paseo-password.path;
        })
        (lib.mkIf (type == "server") {
          age.secrets.paseo-password.file = secrets."${lib.removePrefix "mzwing-" hostname}/paseo/password";
          services.paseo.listenAddress = "0.0.0.0";
          networking.firewall.interfaces.tailscale0.allowedTCPPorts = [config.services.paseo.port];
        })
        (lib.mkIf (type == "container") {
          services.paseo.environment = {
            HTTP_PROXY = hm.home.sessionVariables.HTTP_PROXY;
            # Every ephemeral container starts with an empty ~/.paseo, where the daemon would mint a new server ID
            PASEO_SERVER_ID = hostname;
          };
          systemd.services.paseo.preStart = lib.mkBefore "install -d -m 0700 ${config.services.paseo.dataDir}";
        })
      ];
    };

    home = {
      config,
      hostname,
      lib,
      osConfig,
      secrets,
      type,
      ...
    }: {
      age.secrets.paseo-password = lib.mkIf (type == "container") {
        file = secrets."${lib.removePrefix "mzwing-" hostname}/paseo/password";
        path = "${osConfig.age.secretsDir}/paseo-password";
      };
      home.mutableJson.paseoProviders = lib.mkIf (type == "desktop") {
        target = "${config.home.homeDirectory}/.paseo/config.json";
        settings.agents.providers = providersFor hostname;
        mode = "0600";
        createIfMissing = false;
      };
    };
  };
}
