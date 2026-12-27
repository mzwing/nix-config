{
  lib,
  profile,
  checker,
  clientProfile,
  type,
}: let
  base = profile clientProfile;
  campusRule = lib.findFirst (rule: (rule.mode or null) == "and" && (builtins.head rule.rules) ? ip_cidr) (throw "missing campus route rule") base.route.rules;
  campusTarget = builtins.head campusRule.rules;
  routeRules =
    if clientProfile == "matrix"
    then
      map (
        rule:
          if rule == campusRule
          then
            campusTarget
            // {
              ip_cidr = campusTarget.ip_cidr ++ ["172.18.198.0/24" "192.168.134.0/24"];
              action = "route";
              outbound = "direct";
            }
          else rule
      )
      base.route.rules
    else base.route.rules;
in
  base
  // {
    endpoints =
      map (endpoint:
        if endpoint.tag == "mzwing-tailscale-endpoint"
        then
          endpoint
          # The OAuth secret only enrolls tagged nodes
          // lib.optionalAttrs (type == "server") {
            advertise_tags = ["tag:server"];
          }
          # The exit node also routes every network the campus rule sends direct
          // lib.optionalAttrs (endpoint.advertise_exit_node or false) {
            advertise_routes = campusTarget.ip_cidr ++ endpoint.advertise_routes or [];
          }
        else endpoint)
      base.endpoints;
    route =
      base.route
      // {
        # The checker measures each node from this network, not through the proxy its last results picked
        rules =
          lib.optional (checker != null) {
            user = [checker];
            action = "route";
            outbound = "direct";
          }
          ++ routeRules;
      };
  }
