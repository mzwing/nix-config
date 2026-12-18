{
  lib,
  fragmentDir,
  profile,
  checker,
  clientProfile,
}: let
  base = profile clientProfile;
  campusRule = lib.findFirst (rule: (rule.mode or null) == "and" && (builtins.head rule.rules) ? ip_cidr) (throw "missing campus route rule") (lib.importJSON (fragmentDir + "/routes/rules/client/common.json")).route.rules;
in
  base
  // {
    endpoints =
      map (endpoint:
        if endpoint.tag == "mzwing-tailscale-endpoint"
        then
          endpoint
          # The OAuth secret only enrolls tagged nodes
          // {advertise_tags = ["tag:server"];}
          # The exit node also routes every network the campus rule sends direct
          // lib.optionalAttrs (endpoint.advertise_exit_node or false) {
            advertise_routes = (builtins.head campusRule.rules).ip_cidr ++ endpoint.advertise_routes or [];
          }
        else endpoint)
      base.endpoints;
    route =
      base.route
      // {
        # The checker measures each node from this network, not through the proxy its last results picked.
        rules =
          [
            {
              user = [checker];
              action = "route";
              outbound = "direct";
            }
          ]
          ++ base.route.rules;
      };
  }
