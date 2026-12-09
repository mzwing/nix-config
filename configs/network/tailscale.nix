let
  relayPort = 40000;
  inherit (import ../../data/tailscale.nix) userspaceProxy;
in {
  mzwing.configs."network/tailscale" = {
    managesNixPackage = true;
    nixos = {
      config,
      hasSoftware,
      hostname,
      lib,
      secrets,
      type,
      username,
      ...
    }:
      lib.mkIf (!(hasSoftware "sing-box")) (lib.mkMerge [
        {
          services.tailscale = {
            enable = true;
            openFirewall = true;
            disableUpstreamLogging = true;
          };
        }
        (lib.mkIf (type == "server") {
          age.secrets.tailscale-oauth-secret.file = secrets."tailscale/oauth-secret";
          services.tailscale = {
            authKeyFile = config.age.secrets.tailscale-oauth-secret.path;
            authKeyParameters = {
              ephemeral = false;
              preauthorized = true;
            };
            extraUpFlags = [
              "--advertise-tags=tag:server"
              "--accept-dns=false"
            ];
            extraSetFlags = ["--relay-server-port=${toString relayPort}"];
          };
          systemd.services.tailscaled-autoconnect = {
            wants = ["network-online.target"];
            after = ["network-online.target"];
          };
          networking.firewall.allowedUDPPorts = [relayPort];
        })
        (lib.mkIf (type == "container") {
          services.tailscale.userspaceAutoconnect = {
            enable = true;
            authKeyFile = config.home-manager.users.${username}.age.secrets.tailscale-oauth-secret.path;
            proxyListenAddress = userspaceProxy;
            extraUpFlags = [
              "--advertise-tags=tag:container"
              "--hostname=${hostname}"
            ];
          };
        })
      ]);
    home = {
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      type,
      ...
    }: let
      tailscale = osConfig.services.tailscale.package;
      isTailnetPeer = pkgs.writeShellScript "is-tailnet-peer" ''
        ${lib.getExe tailscale} status --json 2>/dev/null | ${lib.getExe pkgs.jq} -e --arg host "$1" '[.Peer[]? | .TailscaleIPs[], (.DNSName | rtrimstr(".") | ., split(".")[0])] | index($host)' >/dev/null
      '';
    in
      lib.mkIf (type == "container") {
        age.secrets.tailscale-oauth-secret = {
          file = secrets."tailscale/oauth-secret";
          path = "${osConfig.age.secretsDir}/tailscale-oauth-secret";
        };
        programs.ssh.settings.tailnet = lib.mkIf (hasSoftware "ssh") {
          header = ''Match exec "${isTailnetPeer} %h"'';
          ProxyCommand = "${lib.getExe tailscale} nc %h %p";
        };
        home.sessionVariables.HTTP_PROXY = "http://${userspaceProxy}";
      };
  };
}
