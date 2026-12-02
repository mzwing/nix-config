let
  syncthing = import ../../../data/syncthing.nix;
  # Inside <org>/<repo> but outside dot-dirs: .git keeps branch names like fix/build as paths
  # No dist, and .codegraph keeps its .gitignore: some repos commit them
  # devenv writes hooks and pre-commit config pointing to each machine's own Nix store
  mkStignore = lib: hostname: let
    device = syncthing.devices.${hostname};
  in
    builtins.readFile ./_data/stignore
    + lib.optionalString (device ? repos) ''
      ${lib.concatMapStrings (repo: "!/${repo}\n") device.repos}*
    '';
  mkSettings = lib: hostname: path: let
    peers = lib.filterAttrs (name: _: name != hostname) syncthing.devices;
  in {
    options = {
      globalAnnounceEnabled = false;
      localAnnounceEnabled = false;
      relaysEnabled = false;
      natEnabled = false;
      urAccepted = -1;
      crashReportingEnabled = false;
      listenAddresses = ["tcp://0.0.0.0:22000"];
    };
    devices =
      lib.mapAttrs (_: peer: {
        inherit (peer) id;
        addresses = [peer.address];
      })
      peers;
    folders.repos = {
      inherit path;
      devices = builtins.attrNames peers;
    };
  };
in {
  mzwing.configs."network/syncthing" = {
    managesNixPackage = true;
    nixos = {
      config,
      hostname,
      lib,
      pkgs,
      secrets,
      ...
    }: let
      repos = "${config.services.syncthing.dataDir}/repos";
    in
      lib.mkIf (lib.elem hostname syncthing.transit) {
        age.secrets.syncthing-key.file = secrets."syncthing/${hostname}";
        services.syncthing = {
          enable = true;
          cert = "${./_data/certificates/${hostname}.pem}";
          key = config.age.secrets.syncthing-key.path;
          settings = lib.recursiveUpdate (mkSettings lib hostname repos) {
            folders.repos.versioning = {
              type = "trashcan";
              params.cleanoutDays = "14";
            };
          };
        };
        systemd.tmpfiles.rules = [
          "d ${repos} 0750 ${config.services.syncthing.user} ${config.services.syncthing.group} -"
          "L+ ${repos}/.stignore - - - - ${pkgs.writeText "syncthing-stignore" (mkStignore lib hostname)}"
        ];
        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [22000];
      };
    home = {
      config,
      hasSoftware,
      hostname,
      lib,
      secrets,
      type,
      ...
    }:
      lib.mkIf (!lib.elem hostname syncthing.transit) (lib.mkMerge [
        {
          age.secrets.syncthing-key.file = secrets."syncthing/${hostname}";
          services.syncthing = {
            enable = true;
            seedSafeDefaults.enable = true;
            cert = "${./_data/certificates/${hostname}.pem}";
            key = config.age.secrets.syncthing-key.path;
            settings = mkSettings lib hostname "${config.home.homeDirectory}/repos";
          };
          home.file."repos/.stignore".text = mkStignore lib hostname;
          systemd.user.services.syncthing.Unit = {
            Requires = ["agenix.service"];
            After = ["agenix.service"];
          };
        }
        (lib.mkIf (hasSoftware "git") {
          programs.git.includes = [
            {
              condition = "gitdir:~/repos/";
              contents.core = {
                checkStat = "minimal";
                trustctime = false;
              };
            }
          ];
        })
        (lib.mkIf (hasSoftware "tailscale" && type == "container") {
          systemd.user.services.syncthing.Service.Environment = [
            "all_proxy=socks5://${(import ../../../data/tailscale.nix).userspaceProxy}"
            "ALL_PROXY_NO_FALLBACK=1"
          ];
        })
      ]);
  };
}
