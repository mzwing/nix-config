let
  # Providers left out keep Paseo's default, which turns most of them on
  providers = {
    omp.enabled = true;
    pi.enabled = true;
    antigravity.enabled = false;
    claude.enabled = false;
    codex.enabled = false;
    copilot.enabled = false;
    muse.enabled = false;
    opencode.enabled = false;
  };
in {
  mzwing.features."software/ai/paseo" = {
    meta.platforms = [
      "darwin"
      "nixos"
    ];

    requires = [
      "darwin/homebrew"
      "home/agenix"
      "software/network/tailscale"
    ];

    darwin.homebrew.casks = ["paseo"];

    nixos = {
      config,
      hostname,
      inputs,
      lib,
      pkgs,
      secrets,
      system,
      type,
      username,
      ...
    }: let
      hm = config.home-manager.users.${username};
    in {
      imports = [inputs.paseo.nixosModules.paseo];

      config = lib.mkMerge [
        {
          services.paseo = {
            enable = true;
            # Cached on cache.numtide.com, unlike the paseo flake's own
            package = let
              paseo = inputs.llm-agents.packages.${system}.paseo;
            in
              pkgs.symlinkJoin {
                name = "paseo-wrapped-${paseo.version}";
                paths = [paseo];
                nativeBuildInputs = [pkgs.makeWrapper];
                # Agents read Home Manager's agenix secrets under XDG_RUNTIME_DIR, which systemd leaves unset for system services
                postBuild = ''
                  wrapProgram $out/bin/paseo-server --run 'export XDG_RUNTIME_DIR=/run/user/$(${lib.getExe' pkgs.coreutils "id"} -u)'
                '';
              };
            user = username;
            group = config.users.users.${username}.group;
            # The module guesses /home/<user>, which root's isn't
            dataDir = "${config.users.users.${username}.home}/.paseo";
            # No relay, so the apps dial the daemon over the tailnet; hostnames lets them use the MagicDNS name, not only the IP.
            relay.enable = false;
            hostnames = [hostname];
            settings = {
              agents.providers = providers;
              daemon.mcp.injectIntoAgents = true;
            };
          };

          # settings is rendered into the world-readable store, so the password comes in as PASEO_PASSWORD instead.
          systemd.services.paseo.serviceConfig.EnvironmentFile =
            if type == "container"
            then hm.age.secrets.paseo-password.path
            else config.age.secrets.paseo-password.path;
        }

        (lib.mkIf (type != "container") {
          age.secrets.paseo-password.file = secrets."${lib.removePrefix "mzwing-" hostname}/paseo/password";

          services.paseo.listenAddress = "0.0.0.0";

          networking.firewall.interfaces.tailscale0.allowedTCPPorts = [config.services.paseo.port];
        })

        (lib.mkIf (type == "container") {
          # tailscaled runs in userspace there: it hands tailnet connections to loopback, where the daemon listens by default, and the agents reach the tailnet only through its proxy
          services.paseo.environment.HTTP_PROXY = hm.home.sessionVariables.HTTP_PROXY;

          # The module creates dataDir with tmpfiles, which can't run on CNB's 5.4 kernel
          systemd.services.paseo.preStart = lib.mkBefore "install -d -m 0700 ${config.services.paseo.dataDir}";
        })
      ];
    };

    home = {
      config,
      hostname,
      lib,
      osConfig,
      pkgs,
      secrets,
      type,
      ...
    }: let
      mergeProviders = pkgs.writeShellApplication {
        name = "paseo-merge-providers";
        runtimeInputs = [pkgs.jq];
        text = ''
          umask 077
          jq --argjson settings ${lib.escapeShellArg (builtins.toJSON {agents.providers = providers;})} '. * $settings' "$1" > "$1.tmp"
          mv "$1.tmp" "$1"
        '';
      };
    in {
      # A container decrypts only the user's secrets, so the password is linked to where a system secret would land
      age.secrets.paseo-password = lib.mkIf (type == "container") {
        file = secrets."${lib.removePrefix "mzwing-" hostname}/paseo/password";
        path = "${osConfig.age.secretsDir}/paseo-password";
      };

      # Paseo.app writes its own settings to this file, so it can't be a store link
      home.activation.paseoProviders = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (lib.hm.dag.entryAfter ["writeBoundary"] ''
        config=${lib.escapeShellArg "${config.home.homeDirectory}/.paseo/config.json"}
        if [[ -f $config ]]; then
          run ${lib.getExe mergeProviders} "$config"
        fi
      '');
    };
  };
}
