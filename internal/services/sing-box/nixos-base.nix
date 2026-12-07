{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) profileFor ageName ageSecrets collectSecretRefs mapSecretRefs;
in {
  config.mzwing.internal."services/sing-box/nixos-base".nixos = {
    config,
    hasSoftware,
    pkgs,
    secrets,
    ...
  }: let
    cfg = config.mzwing.sing-box;
    fragmentDir = cfg.profileDir;
    profile = profileFor fragmentDir;
    secretPath = name: config.age.secrets.${ageName name}.path;
    checker = "subs-check";
    clientSettings = import ./_client-settings.nix {
      inherit lib fragmentDir profile checker;
      inherit (cfg) clientProfile;
    };
    settings =
      if cfg.role == "server"
      then profile cfg.serverProfile
      else clientSettings;
  in {
    # Every profile here takes over the host through a TUN and joins the tailnet through its tailscale endpoint, so these hosts skip software/network/tailscale.
    config = lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null) {
      services.sing-box = {
        enable = true;
        package = pkgs.nur.repos.mzwing.sing-box-alpha;
        # Merged with every JSON file placed in /run/sing-box before it starts.
        settings = mapSecretRefs secretPath settings;
      };
      mzwing.ci.packages = [config.services.sing-box.package];

      systemd.services.sing-box.serviceConfig = {
        # 1.15 runs it as root and dropped the capabilities its sing-box user had, but nixpkgs still runs it as that user.
        User = lib.mkForce "root";
        Group = lib.mkForce "root";
        # tsnet reads TS_AUTHKEY only while it has no node state; the bare OAuth secret would enroll an ephemeral node, deleted soon after it goes offline.
        ExecStartPre = lib.mkBefore [
          "+${pkgs.writeShellScript "sing-box-tailscale-auth-key" ''
            printf 'TS_AUTHKEY=%s?ephemeral=false&preauthorized=true\n' "$(<${secretPath "tailscale/oauth-secret"})" > /run/sing-box/tailscale.env
          ''}"
        ];
        EnvironmentFile = "-/run/sing-box/tailscale.env";
      };

      # Replies to the TUN arrive on an interface the main table doesn't route their source through.
      networking.firewall.checkReversePath = "loose";

      # networkd otherwise deletes the routes and ip rules auto_route and the tailscale endpoint add whenever it starts or reconfigures a link
      systemd.network.config.networkConfig = {
        ManageForeignRoutes = false;
        ManageForeignRoutingPolicyRules = false;
      };

      # sing-box answers every DNS query here, even lego's to the authoritative servers, and can serve the challenge record's cached absence for longer than lego keeps checking.
      security.acme.defaults.extraLegoFlags = [
        "--dns.propagation.wait"
        "1m"
      ];

      # Without tailscaled, resolved gets no tailnet search domain and so never sends bare peer names to sing-box, which expands them itself.
      services.resolved.settings.Resolve.ResolveUnicastSingleLabel = true;

      age.secrets = ageSecrets secrets {} (collectSecretRefs settings ++ ["tailscale/oauth-secret"]);
    };
  };
}
