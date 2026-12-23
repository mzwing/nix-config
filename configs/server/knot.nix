let
  domain = "knot.service.mzwing.eu.org";
in {
  mzwing.configs."server/knot" = {
    managesNixPackage = true;
    nixos = {
      config,
      hasSoftware,
      inputs,
      lib,
      secrets,
      useremail,
      ...
    }: {
      imports = [inputs.tangled.nixosModules.knot-rs];
      age.secrets.knot-master-key.file = secrets."knot/master-key";
      services.tangled.knot-rs = {
        enable = true;
        environmentFile = config.age.secrets.knot-master-key.path;
        settings = {
          server = {
            hostname = domain;
            admins = ["did:plc:7dyew72wqsqj5ahpa6bmfwzx"];
            # HTTPS-only behind Caddy and EdgeOne; keep the built-in SSH listener loopback-only
            ssh_listen_addr = "127.0.0.1:2222";
          };
          git.object_format = "sha1";
          atproto.plc_directory = "https://plc.directory";
          contact.email = useremail;
          xrpc = {
            trusted_proxy_header = "x-forwarded-for";
            trusted_proxies = [
              "127.0.0.1"
              "::1"
            ];
          };
        };
      };
      services.caddy.virtualHosts = lib.mkIf (hasSoftware "caddy") {
        ${domain}.extraConfig = ''
          reverse_proxy ${config.services.tangled.knot-rs.settings.server.listen_addr} {
            header_up X-Forwarded-For {header.EO-Connecting-IP}
          }
        '';
      };
    };
  };
}
