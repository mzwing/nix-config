{lib}: let
  inherit (import ../../../modules/lib/json-fragments.nix) mergeFragments collectSecretRefs mapSecretRefs;
  profileFor = dir: name: mergeFragments (map (fragment: lib.importJSON (dir + "/${fragment}")) (import (dir + "/profiles.nix")).${name});

  ageName = builtins.replaceStrings ["/"] ["-"];

  ageSecrets = secrets: attrs: names:
    lib.listToAttrs (map (name: lib.nameValuePair (ageName name) ({file = secrets.${name};} // attrs)) names);

  selfNodes = secrets: lib.filter (lib.hasPrefix "subs-check/self/") (builtins.attrNames secrets);

  subsCheckSecrets = secrets: ["subs-check/config"] ++ selfNodes secrets;

  clientFragments = secrets: lib.filter (lib.hasPrefix "sing-box/client/") (builtins.attrNames secrets);
in {
  inherit mergeFragments collectSecretRefs mapSecretRefs profileFor ageName ageSecrets selfNodes subsCheckSecrets clientFragments;
}
