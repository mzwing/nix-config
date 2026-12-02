{lib, ...}: let
  inherit (import ./_helpers.nix {inherit lib;}) profileFor ageName ageSecrets subsCheckSecrets clientFragments collectSecretRefs;
  mkOutboundsCommand = import ./_outbounds.nix {inherit lib;};
in {
  config.mzwing.internal."services/sing-box/darwin" = {
    darwin = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: {
      config = lib.mkIf (hasSoftware "sing-box" && config.mzwing.sing-box.profileDir != null) {
        environment.systemPackages = [pkgs.nur.repos.mzwing.sing-box-alpha];
      };
    };
    home = {
      config,
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      ...
    }: let
      cfg = osConfig.mzwing.sing-box;
      fragmentDir = cfg.profileDir;
      profile = profileFor fragmentDir;
      stateDir = "${config.xdg.stateHome}/sing-box";
      # agenix spells the darwin secrets directory as a command substitution, so these paths only resolve inside double quotes.
      secretPath = name: config.age.secrets.${ageName name}.path;

      outboundsCommand = mkOutboundsCommand {
        inherit pkgs secrets secretPath stateDir fragmentDir;
        inherit (cfg) subsCheckConfig;
      };

      targets = [
        "macos"
        "android"
      ];
      profileSecrets = lib.unique (lib.concatMap (target: collectSecretRefs (profile target)) targets);
      staticProfile = target: pkgs.writeText "sing-box-${target}.json" (builtins.toJSON (profile target));

      rawfileArgs = lib.concatImapStringsSep " " (index: name: ''--rawfile s${toString index} "${secretPath name}"'') profileSecrets;
      secretTable = "{${lib.concatImapStringsSep ", " (index: name: "${builtins.toJSON name}: $s${toString index}") profileSecrets}}";

      # SFM and SFA fetch the result as a remote profile.
      profileCommand = pkgs.writeShellApplication {
        name = "sing-box-profile";
        runtimeInputs = [
          outboundsCommand
          pkgs.caddy
          pkgs.jq
          pkgs.nur.repos.mzwing.sing-box-alpha
        ];
        text = ''
          umask 077

          case "''${1:-}" in
            subs-check)
              exec sing-box-outbounds check
              ;;
            google-speed-test | warp-speed-test)
              exec sing-box-outbounds "$@"
              ;;
            macos)
              static=${staticProfile "macos"}
              listen=127.0.0.1:5858
              ;;
            android)
              static=${staticProfile "android"}
              # The phone fetches it over the LAN.
              listen=0.0.0.0:5858
              printf 'http://%s:5858/config.json\n' "$(ipconfig getifaddr en0)"
              ;;
            *)
              echo 'usage: sing-box-profile subs-check|google-speed-test|warp-speed-test|macos|android' >&2
              exit 1
              ;;
          esac
          target=$1
          serve="${stateDir}/serve/$target"
          rendered="${stateDir}/rendered"

          sing-box-outbounds convert
          rm -rf "$rendered"
          mkdir -p "$serve" "$rendered"
          sing-box-outbounds render "$rendered"

          jq ${rawfileArgs} '${secretTable} as $secrets | walk(if type == "object" and has("_secret") then $secrets[._secret] | rtrimstr("\n") else . end)' "$static" > "${stateDir}/$target.json"
          sing-box merge "$serve/config.json" -c "${stateDir}/$target.json" -C "$rendered"

          # `override_android_vpn` is Android-only, and `sing-box check` refuses it everywhere else.
          jq 'del(.route.override_android_vpn)' "$serve/config.json" | sing-box check -c stdin

          exec caddy file-server --browse --listen "$listen" -r "$serve"
        '';
      };
    in
      lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && pkgs.stdenv.hostPlatform.isDarwin) {
        age.secrets = ageSecrets secrets {} (profileSecrets ++ subsCheckSecrets secrets ++ clientFragments secrets);

        home.packages = [profileCommand];
      };
  };
}
