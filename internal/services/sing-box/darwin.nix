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
        environment.systemPackages = [pkgs.nur.repos.mzwing.hiddify-sing-box-alpha];
        mzwing.ci.packages = [pkgs.nur.repos.mzwing.hiddify-sing-box-alpha];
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
      baseProfile = profileFor fragmentDir;
      profile = target:
        if target == "openwrt"
        then let
          base = baseProfile "linux";
          apiCors = {
            access_control_allow_origin = ["*"];
            access_control_allow_private_network = true;
          };
        in
          base
          // {
            endpoints =
              map (
                endpoint:
                  if endpoint.tag == "mzwing-tailscale-endpoint"
                  then
                    endpoint
                    # The OAuth secret only enrolls tagged nodes
                    // {advertise_tags = ["tag:server"];}
                  else endpoint
              )
              base.endpoints;
            experimental =
              base.experimental
              // {
                clash_api =
                  base.experimental.clash_api
                  // apiCors
                  // {external_controller = "[::]:9090";};
              };
            services =
              map (
                service:
                  if service.tag == "sing-box-api"
                  then
                    service
                    // apiCors
                    // {listen = "::";}
                  else service
              )
              base.services;
          }
        else baseProfile target;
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
        "openwrt"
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
          pkgs.nur.repos.mzwing.hiddify-sing-box-alpha
        ];
        text = ''
          umask 077
          out_file="''${2:-}"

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
              # Remote devices fetch it over the LAN unless written directly to out_file
              listen=0.0.0.0:5858
              ;;
            openwrt)
              static=${staticProfile "openwrt"}
              listen=0.0.0.0:5858
              ;;
            *)
              echo 'usage: sing-box-profile subs-check|google-speed-test|warp-speed-test|macos|android|openwrt [output-file]' >&2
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

          if [ "$target" = "openwrt" ]; then
            # Default naive's 128 MiB HTTP/2 stream receive window to 8 MiB for low-RAM routers
            jq '(.outbounds[]? | select(.type? == "naive")).stream_receive_window //= 8388608' "$serve/config.json" > "$serve/config.json.tmp"
            mv "$serve/config.json.tmp" "$serve/config.json"
          fi

          # `override_android_vpn` is Android-only and `auto_redirect` is Linux-only, so `sing-box check` refuses them on macOS
          jq 'del(.route.override_android_vpn, .inbounds[].auto_redirect)' "$serve/config.json" | sing-box check -c stdin

          if [ -n "$out_file" ]; then
            cp "$serve/config.json" "$out_file"
            exit 0
          fi

          if [ "$listen" = "0.0.0.0:5858" ]; then
            printf 'http://%s:5858/config.json\n' "$(ipconfig getifaddr en0)"
          fi

          exec caddy file-server --browse --listen "$listen" -r "$serve"
        '';
      };
    in
      lib.mkIf (hasSoftware "sing-box" && cfg.profileDir != null && pkgs.stdenv.hostPlatform.isDarwin) {
        age.secrets = ageSecrets secrets {} (profileSecrets ++ subsCheckSecrets secrets ++ clientFragments secrets);

        home.packages = [profileCommand];
        mzwing.ci.packages = outboundsCommand.ciPackages;
      };
  };
}
