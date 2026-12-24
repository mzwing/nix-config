{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) ageName ageSecrets;
  inherit (import ../../../data/tailscale.nix) derpPort derpServers;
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
    secretPath = name: config.age.secrets.${ageName name}.path;
    inbounds = "sing-box/${hostname}/inbounds";
    caddySites = "caddy/${hostname}";
    hasDerp = derpServers ? ${hostname};
    derpKey = "derp/${hostname}";
  in {
    config = lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && cfg.role == "server") {
      age.secrets =
        ageSecrets secrets {} ([inbounds] ++ lib.optional hasDerp derpKey)
        // ageSecrets secrets {owner = config.services.caddy.user;} [caddySites];

      services.caddy.extraConfig = "import ${secretPath caddySites}";
      systemd.services.caddy.reloadTriggers = [secrets.${caddySites}];

      services.sing-box.settings.services = lib.mkIf hasDerp [
        {
          type = "derp";
          tag = "derp";
          listen = "::";
          listen_port = derpPort;
          config_path = "derp.json";
          verify_client_endpoint = ["mzwing-tailscale-endpoint"];
          stun = {
            enabled = true;
            listen = "::";
            listen_port = derpPort;
          };
          tls = {
            enabled = true;
            # sing-box reads certificate_path and key_path from disk instead of inlining JSON contents
            certificate_path = "${../../../data/derp/${hostname}.pem}";
            key_path = secretPath derpKey;
          };
        }
      ];

      networking.firewall = {
        allowedTCPPorts = lib.optional hasDerp derpPort;
        allowedUDPPorts = lib.optional hasDerp derpPort;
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
          ExecStartPre = lib.mkMerge [
            ["+${pkgs.coreutils}/bin/ln -sf ${secretPath inbounds} /run/sing-box/inbounds.json"]
            (lib.mkAfter ["+${lib.getExe pkgs.tailscale-relay-endpoints} --ip ${lib.getExe' pkgs.iproute2 "ip"} sing-box-config /run/sing-box/config.json"])
          ];
        };
        restartTriggers = [secrets.${inbounds}] ++ lib.optional hasDerp secrets.${derpKey};
      };
    };
  };
}
