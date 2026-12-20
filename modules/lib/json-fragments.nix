let
  # type: mergeFragments :: [{ ... }] -> { ... }
  mergeFragments = builtins.zipAttrsWith (
    _: values:
      if builtins.all builtins.isAttrs values
      then mergeFragments values
      else if builtins.all builtins.isList values
      then builtins.concatLists values
      else builtins.head values
  );

  collectSecretRefs = value:
    if builtins.isAttrs value
    then
      if value ? _secret
      then [value._secret]
      else builtins.concatLists (builtins.map collectSecretRefs (builtins.attrValues value))
    else if builtins.isList value
    then builtins.concatLists (builtins.map collectSecretRefs value)
    else [];

  mapSecretRefs = fn: value:
    if builtins.isAttrs value
    then
      if value ? _secret
      then value // {_secret = fn value._secret;}
      else builtins.mapAttrs (_: mapSecretRefs fn) value
    else if builtins.isList value
    then builtins.map (mapSecretRefs fn) value
    else value;

  stripSecretRefs = value:
    if builtins.isAttrs value
    then
      if value ? _secret
      then builtins.removeAttrs value ["_secret"]
      else builtins.mapAttrs (_: stripSecretRefs) value
    else if builtins.isList value
    then builtins.map stripSecretRefs value
    else value;
in {
  inherit mergeFragments collectSecretRefs mapSecretRefs stripSecretRefs;
}
