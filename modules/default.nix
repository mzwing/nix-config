let
  stripNix = name: builtins.substring 0 (builtins.stringLength name - 4) name;
  hasNixSuffix = name: let
    len = builtins.stringLength name;
  in
    len > 4 && builtins.substring (len - 4) 4 name == ".nix";
  isHidden = name: builtins.substring 0 1 name == "_";
  nixFiles = dir: let
    entries = builtins.readDir dir;
  in
    builtins.filter (name: !isHidden name && entries.${name} == "regular" && hasNixSuffix name) (builtins.attrNames entries);

  discoverModules = prefix: dir: let
    entries = builtins.readDir dir;
    discover = name: let
      path = dir + "/${name}";
      key =
        if prefix == ""
        then stripNix name
        else if name == "default.nix"
        then prefix
        else "${prefix}/${stripNix name}";
      nextPrefix =
        if prefix == ""
        then name
        else "${prefix}/${name}";
    in
      if isHidden name
      then {}
      else if entries.${name} == "directory"
      then discoverModules nextPrefix path
      else if entries.${name} == "regular" && hasNixSuffix name && !(prefix == "" && name == "default.nix")
      then {${key} = path;}
      else {};
  in
    builtins.foldl' (acc: name: acc // discover name) {} (builtins.attrNames entries);

  discoverLib = dir:
    builtins.foldl' (acc: name: let
      value = import (dir + "/${name}");
      duplicates = builtins.filter (key: builtins.hasAttr key acc) (builtins.attrNames value);
    in
      if duplicates != []
      then throw "duplicate discovered library names: ${builtins.concatStringsSep ", " duplicates}"
      else acc // value) {} (nixFiles dir);

  discoverOverlays = dir:
    builtins.listToAttrs (map (name: {
      name = stripNix name;
      value = import (dir + "/${name}");
    }) (nixFiles dir));
  darwin = discoverModules "" ./darwin;
  nixos = discoverModules "" ./nixos;
  home = discoverModules "" ./home;
  discoveredOverlays =
    if builtins.pathExists ./overlays
    then discoverOverlays ./overlays
    else {};
in {
  lib = discoverLib ./lib;
  overlays =
    discoveredOverlays
    // {
      default = final: prev: builtins.foldl' (acc: overlay: acc // overlay final (prev // acc)) {} (builtins.attrValues discoveredOverlays);
    };
  darwinModules = darwin // {default.imports = builtins.attrValues darwin;};
  nixosModules = nixos // {default.imports = builtins.attrValues nixos;};
  homeModules = home // {default.imports = builtins.attrValues home;};
  packagesFor = pkgs: let
    dir = ./pkgs;
    entries = builtins.readDir dir;
    names = builtins.filter (name: !isHidden name && ((entries.${name} == "regular" && hasNixSuffix name) || (entries.${name} == "directory" && builtins.pathExists (dir + "/${name}/default.nix")))) (builtins.attrNames entries);
    packageName = name:
      if entries.${name} == "directory"
      then name
      else stripNix name;
    packageFile = name:
      if entries.${name} == "directory"
      then dir + "/${name}/default.nix"
      else dir + "/${name}";
    autoArgsFor = file:
      builtins.listToAttrs (builtins.concatMap (arg:
        if builtins.hasAttr arg result
        then [
          {
            name = arg;
            value = result.${arg};
          }
        ]
        else []) (builtins.attrNames (builtins.functionArgs (import file))));
    result = builtins.listToAttrs (map (name: let
        file = packageFile name;
      in {
        name = packageName name;
        value = pkgs.callPackage file (autoArgsFor file);
      })
      names);
  in
    result;
}
