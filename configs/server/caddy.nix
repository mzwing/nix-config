{
  mzwing.configs."server/caddy" = {
    managesNixPackage = true;
    system = {pkgs, ...}: {environment.systemPackages = [pkgs.caddy];};
    nixos = {
      config,
      lib,
      pkgs,
      secrets,
      site,
      useremail,
      ...
    }:
      lib.mkMerge [
        {
          services.caddy.edgeOne = {
            enable = true;
            defaultBehindEdgeOne = true;
            autoUseHostACME = true;
          };
        }
        (lib.mkIf (site != null) {
          age.secrets = {
            cloudflare-dns-api-token = {
              file = secrets."cloudflare/dns-api-token";
              owner = "acme";
            };
            edgeone-origin-auth.file = secrets."edgeone/origin-auth";
          };
          security.acme = {
            acceptTerms = true;
            defaults = {
              email = useremail;
              dnsProvider = "cloudflare";
              environmentFile = config.age.secrets.cloudflare-dns-api-token.path;
            };
          };
          services.caddy = {
            enable = true;
            package = pkgs.nur.repos.mzwing.caddy-naive;
            environmentFile = config.age.secrets.edgeone-origin-auth.path;
          };
          mzwing.ci.packages = [pkgs.nur.repos.mzwing.caddy-naive];
          networking.firewall = {
            allowedTCPPorts = [443];
            allowedUDPPorts = [443];
          };
        })
      ];
  };
}
