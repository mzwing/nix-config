{lib, ...}: let
  inherit (lib) mkOption types;

  moduleOption = description:
    mkOption {
      type = types.nullOr types.deferredModule;
      default = null;
      inherit description;
    };

  commonHostOptions = name: {
    hostname = mkOption {
      type = types.str;
      default = name;
    };
    type = mkOption {
      type = types.enum [
        "container"
        "desktop"
        "server"
      ];
    };
    username = mkOption {type = types.str;};
    useremail = mkOption {
      type = types.str;
      default = "";
    };
    site = mkOption {
      type = types.nullOr types.str;
      default = null;
    };
    platforms = mkOption {
      type = types.listOf types.str;
      default = [];
    };
    configs = mkOption {
      type = types.listOf types.str;
      default = [];
      description = "Config paths under configs/ enabled on this host.";
    };
    modules = mkOption {
      type = types.listOf types.deferredModule;
      default = [];
    };
    packages = {
      system = mkOption {
        type = types.functionTo (types.listOf types.package);
        default = _: [];
      };
      home = mkOption {
        type = types.functionTo (types.listOf types.package);
        default = _: [];
      };
      taps = mkOption {
        type = types.listOf (types.either types.str types.attrs);
        default = [];
      };
      brews = mkOption {
        type = types.listOf (types.either types.str types.attrs);
        default = [];
      };
      casks = mkOption {
        type = types.listOf (types.either types.str types.attrs);
        default = [];
      };
      mas = mkOption {
        type = types.attrsOf types.int;
        default = {};
      };
      qiuchenly = mkOption {
        type = types.attrsOf (types.submodule {
          options = {
            precracked = mkOption {
              type = types.bool;
              default = false;
            };
            channel = mkOption {
              type = types.strMatching "[^[:space:]]+";
              default = "default";
            };
          };
        });
        default = {};
      };
      qiuchenlyInject = mkOption {
        type = types.listOf types.str;
        default = [];
      };
      flatpaks = mkOption {
        type = types.listOf types.str;
        default = [];
      };
    };
  };
in {
  options.mzwing = {
    internal = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          system = moduleOption "Fragment applied on both darwin and nixos.";
          darwin = moduleOption "nix-darwin module fragment.";
          nixos = moduleOption "NixOS module fragment.";
          home = moduleOption "Home Manager module fragment.";
        };
      });
      default = {};
      description = "Internal core baselines and personal services.";
    };
    platforms = mkOption {
      type = types.attrsOf (types.submodule ({name, ...}: {
        options = {
          name = mkOption {
            type = types.str;
            default = name;
          };
          system = moduleOption "Platform fragment applied on both darwin and nixos.";
          darwin = moduleOption "nix-darwin platform fragment.";
          nixos = moduleOption "NixOS platform fragment.";
          home = moduleOption "Home Manager platform fragment.";
        };
      }));
      default = {};
    };
    configs = mkOption {
      type = types.attrsOf (types.submodule ({name, ...}: {
        options = {
          name = mkOption {
            type = types.str;
            default = name;
          };
          triggers = mkOption {
            type = types.listOf types.str;
            default = let
              base = builtins.baseNameOf name;
            in
              if
                builtins.elem base [
                  "communication"
                  "document"
                  "email"
                  "ingress"
                  "player"
                  "server"
                  "tools"
                ]
              then [name]
              else
                lib.unique [
                  name
                  base
                ];
            description = "Config paths or software names that activate this config.";
          };
          managesNixPackage = mkOption {
            type = types.bool;
            default = false;
            description = "Whether this config installs its own Nix package or upstream program module.";
          };
          system = moduleOption "Config fragment applied on both darwin and nixos.";
          darwin = moduleOption "nix-darwin config fragment.";
          nixos = moduleOption "NixOS config fragment.";
          home = moduleOption "Home Manager config fragment.";
        };
      }));
      default = {};
    };
    hosts = {
      darwin = mkOption {
        type = types.attrsOf (types.submodule ({name, ...}: {
          options =
            commonHostOptions name
            // {
              system = mkOption {
                type = types.enum ["aarch64-darwin"];
                default = "aarch64-darwin";
              };
            };
        }));
        default = {};
      };
      nixos = mkOption {
        type = types.attrsOf (types.submodule ({name, ...}: {
          options =
            commonHostOptions name
            // {
              system = mkOption {
                type = types.enum [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                default = "x86_64-linux";
              };
              username = mkOption {
                type = types.str;
                default = "mzwing";
              };
            };
        }));
        default = {};
      };
      home = mkOption {
        type = types.attrsOf (types.submodule ({name, ...}: {
          options =
            commonHostOptions name
            // {
              system = mkOption {
                type = types.enum [
                  "x86_64-linux"
                  "aarch64-linux"
                  "aarch64-darwin"
                ];
                default = "x86_64-linux";
              };
              username = mkOption {
                type = types.str;
                default = "mzwing";
              };
              homeDirectory = mkOption {
                type = types.nullOr types.str;
                default = null;
              };
            };
        }));
        default = {};
      };
      openwrt = mkOption {
        type = types.attrsOf (types.submodule ({name, ...}: {
          options = {
            hostname = mkOption {
              type = types.str;
              default = name;
            };
            target = mkOption {
              type = types.str;
            };
            secrets = mkOption {
              type = types.listOf types.str;
              default = [];
            };
            singBoxProfile = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            modules = mkOption {
              type = types.listOf types.deferredModule;
              default = [];
            };
          };
        }));
        default = {};
      };
    };
    patches = mkOption {
      type = types.attrsOf types.raw;
      default = {};
      description = "Overlays fixing broken upstream packages, one per file in patches/.";
    };
    lib = mkOption {
      type = types.attrsOf types.raw;
      default = {};
    };
  };
}
