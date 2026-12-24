let
  inherit (import ../../data/tailscale.nix) listenPort relayPort derpPort derpServers userspaceProxy;
in {
  mzwing.configs."network/tailscale" = {
    managesNixPackage = true;
    nixos = {
      config,
      hasSoftware,
      hostname,
      lib,
      pkgs,
      secrets,
      type,
      username,
      ...
    }:
      lib.mkIf (!(hasSoftware "sing-box")) (lib.mkMerge [
        {
          services.tailscale = {
            enable = true;
            port = listenPort;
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
            relayServerPort = relayPort;
          };
          systemd.services.tailscaled-autoconnect = {
            wants = ["network-online.target"];
            after = ["network-online.target"];
          };
          systemd.services.tailscaled-set = {
            wants = ["network-online.target"];
            after = ["network-online.target"];
            script = lib.mkForce "${lib.getExe pkgs.tailscale-relay-endpoints} --ip ${lib.getExe' pkgs.iproute2 "ip"} tailscale-set ${lib.getExe config.services.tailscale.package} ${toString relayPort}";
          };
        })
        (lib.mkIf (type == "server" && derpServers ? ${hostname}) (let
          derpIp = derpServers.${hostname}.ipv4;
          derpSecret = "derp/${hostname}";
        in {
          age.secrets.derp-key.file = secrets.${derpSecret};
          networking.firewall = {
            allowedTCPPorts = [derpPort];
            allowedUDPPorts = [derpPort];
          };
          # Nixpkgs' derper module uses DynamicUser and omits -certmode manual/-http-port -1, breaking SO_PEERCRED for -verify-clients and trying to bind :80
          systemd.services.tailscale-derper = {
            wantedBy = ["multi-user.target"];
            wants = ["network-online.target" "tailscaled.service"];
            after = ["network-online.target" "tailscaled.service"];
            restartTriggers = [secrets.${derpSecret}];
            serviceConfig = {
              StateDirectory = "tailscale-derper";
              StateDirectoryMode = "0700";
              RuntimeDirectory = "tailscale-derper";
              RuntimeDirectoryMode = "0700";
              ExecStartPre = "${pkgs.writeShellScript "tailscale-derper-certs" ''
                set -eu
                ${pkgs.coreutils}/bin/install -m 0400 ${../../data/derp/${hostname}.pem} /run/tailscale-derper/${derpIp}.crt
                ${pkgs.coreutils}/bin/install -m 0400 ${config.age.secrets.derp-key.path} /run/tailscale-derper/${derpIp}.key
              ''}";
              ExecStart = "${lib.getExe' pkgs.tailscale.derper "derper"} -a :${toString derpPort} -http-port -1 -stun-port ${toString derpPort} -c /var/lib/tailscale-derper/derper.key -certmode manual -certdir /run/tailscale-derper -hostname ${derpIp} -verify-clients";
              Restart = "on-failure";
            };
          };
        }))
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
