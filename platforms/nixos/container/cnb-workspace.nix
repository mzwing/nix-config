let
  identities = import ../../../data/identities.nix;
  syncthing = import ../../../data/syncthing.nix;
in {
  mzwing.platforms."nixos/container/cnb-workspace".nixos = {
    config,
    hostname,
    lib,
    secrets,
    username,
    ...
  }: let
    hm = config.home-manager.users.${username};
  in {
    networking.hostName = hostname;

    mzwing.ci.packages = [config.services.openssh.package];

    mzwing.nix = {
      unreachableSubstituters = ["https://cache.nixos-cuda.org"];
      useCacheCdn = true;
    };

    home-manager.users.${username} = {lib, ...}: {
      # CNB skips roaming ~/.gitconfig when one already exists, and its tools write to it via git config --global
      home.activation.gitconfig = lib.hm.dag.entryAfter ["linkGeneration"] ''
        run touch ~/.gitconfig
      '';

      age.secrets.registry-token.file = secrets."cnb/registry-token";
    };

    services.cnbWorkspace = {
      enable = true;
      user = username;
      vscodeServer.profiles =
        lib.optionalAttrs (hm.programs.vscodium.enable or false)
        (lib.mapAttrs (_: profile: profile.extensions) hm.programs.vscodium.profiles);
      agenixUnlock.enable = true;
      snapshot = {
        enable = true;
        excludes = map (path: "repos/${path}") ([
            ".stfolder"
            ".stignore"
          ]
          ++ (syncthing.devices.${hostname}.repos or []));
        recipients = [
          identities.hosts.${hostname}
          identities.age.mzwing
        ];
        registryDeleteTokenFile = hm.age.secrets.registry-token.path;
      };
      syncthingWait = {
        enable = true;
        peerDeviceId = syncthing.devices.${syncthing.hub}.id;
        guiAddress = hm.services.syncthing.guiAddress;
      };
    };
  };
}
