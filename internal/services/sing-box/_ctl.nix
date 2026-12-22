{lib}: let
  inherit (lib) concatMapStrings;
  inherit (import ./_helpers.nix {inherit lib;}) selfNodes clientFragments;
  # One sing-box-check run over every subscription and self node, then the outbounds sing-box routes through, grouped into Hiddify balancers by region and service. The speed test picks this machine's Google cache node, and `render` fills it into what a profile merges
  mkCtlCommand = {
    pkgs,
    secrets,
    secretPath,
    stateDir,
    fragmentDir,
    checkConfig,
    extraRuntimeInputs ? [],
    preDirectAction ? "",
    extraHelpers ? "",
    extraCases ? "",
    usage,
  }: let
    profileFragments = import (fragmentDir + "/profiles.nix");
    speedTests = import ./_speed-tests.nix {inherit seeds speedTestResults preDirectAction;};
    selfCheckArgs = lib.concatStringsSep " " (
      map (name: ''--self-clash "${secretPath name}"'') (selfNodes secrets)
      ++ map (name: ''--self-singbox "${secretPath name}"'') (clientFragments secrets)
    );

    seeds = fragmentDir + "/speed-test";
    speedTestResults = "${stateDir}/speed-test";

    # A value each machine measures for itself is {"_speedTest": "<name>"}, so a speed test never touches the repository
    fillSpeedTests = ''walk(if type == "object" and has("_speedTest") then $results[._speedTest] // error("no \(._speedTest) result; run its speed test") else . end)'';

    # Everything a profile merges beyond its static fragments
    renderFragments =
      concatMapStrings ({
        name,
        source,
      }: ''
        jq --argjson results "$results" '${fillSpeedTests}' "${source}" > "$out_dir/${name}.json"
      '') ([
          {
            name = "outbounds";
            source = "${stateDir}/outbounds.json";
          }
        ]
        ++ map (fragment: {
          name = lib.removeSuffix ".json" (baseNameOf fragment);
          source = fragmentDir + "/${fragment}";
        })
        profileFragments.measured);
    ciPackages = [
      pkgs.nur.repos.mzwing.clash2sing-box
      pkgs.nur.repos.mzwing.cloudflarespeedtest
      pkgs.sing-box-check
    ];
  in
    (pkgs.writeShellApplication {
      name = "sing-box-ctl";
      runtimeInputs =
        [
          pkgs.curl
          pkgs.gawk
          pkgs.jq
          pkgs.nur.repos.mzwing.hiddify-sing-box-alpha
        ]
        ++ ciPackages
        ++ extraRuntimeInputs;
      text = ''
        # The state and outbounds carry every node's credentials
        umask 077

        ${extraHelpers}

        run_check() {
          ${preDirectAction}
          mkdir -p "${stateDir}"
          sing-box-check check \
            -c ${checkConfig} \
            --subs-config "${secretPath "subs-check/config"}" \
            --entry-geo-db ${pkgs.dbip-country-lite.mmdb} \
            --state "${stateDir}/check-state.json" \
            --sing-box-bin sing-box \
            --clash2sing-box-bin clash2sing-box${lib.optionalString (selfCheckArgs != "") " ${selfCheckArgs}"}
        }

        run_convert() {
          mkdir -p "${stateDir}"
          sing-box-check build \
            --state "${stateDir}/check-state.json" \
            --passthrough "${fragmentDir}/endpoints/warp.json" \
            --no-urltest warp \
            -o "${stateDir}/outbounds.json"
        }

        run_render() {
          local out_dir="$1" results
          rm -f "${speedTestResults}/warp.json"
          results="$(jq -s add "${speedTestResults}"/*.json)"
          ${renderFragments}
        }

        case "''${1:-}" in
          check | subs-check)
            run_check
            ;;

          convert)
            run_convert
            ;;

          ${speedTests}

          render)
            run_render "''${2:?missing output directory}"
            ;;

          ${extraCases}

          *)
            echo ${lib.escapeShellArg usage} >&2
            exit 1
            ;;
        esac
      '';
    }).overrideAttrs (old: {
      passthru = (old.passthru or {}) // {inherit ciPackages;};
    });
in
  mkCtlCommand
