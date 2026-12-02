{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) profileFor ageName ageSecrets;
in {
  config.mzwing.internal."services/sing-box/server".nixos = {
    config,
    hostname,
    hasSoftware,
    pkgs,
    secrets,
    ...
  }: let
    cfg = config.mzwing.sing-box;
    settings = profileFor cfg.profileDir cfg.serverProfile;
    secretPath = name: config.age.secrets.${ageName name}.path;
    inbounds = "sing-box/${hostname}/inbounds";
    caddySites = "caddy/${hostname}";
  in {
    config = lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && cfg.role == "server") {
      age.secrets =
        ageSecrets secrets {} [inbounds]
        // ageSecrets secrets {owner = config.services.caddy.user;} [caddySites];

      services.caddy.extraConfig = "import ${secretPath caddySites}";
      systemd.services.caddy.reloadTriggers = [secrets.${caddySites}];

      networking.firewall = {
        allowedUDPPorts = lib.catAttrs "listen_port" settings.endpoints ++ lib.catAttrs "relay_server_port" settings.endpoints;
        # The proxy ports are in the inbounds secret; loopback inbounds sit behind Caddy.
        extraCommands = ''
          for port in $(${lib.getExe pkgs.jq} -r '.inbounds[] | select(.listen != "127.0.0.1") | .listen_port' ${secretPath inbounds}); do
            ip46tables -A nixos-fw -p tcp --dport "$port" -j nixos-fw-accept
            ip46tables -A nixos-fw -p udp --dport "$port" -j nixos-fw-accept
          done
        '';
      };
      systemd.services.firewall.restartTriggers = [secrets.${inbounds}];

      systemd.services.sing-box = {
        serviceConfig = {
          ExecStartPre = ["+${pkgs.coreutils}/bin/ln -sf ${secretPath inbounds} /run/sing-box/inbounds.json"];
        };
        restartTriggers = [secrets.${inbounds}];
      };
    };
  };
}
