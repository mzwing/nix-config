{lib}: let
  inherit (lib) concatMapStrings;
  inherit (import ./_helpers.nix {inherit lib;}) selfNodes clientFragments;
  # One subs-check-pro run over every subscription, then the outbounds sing-box routes through, grouped by region and service. The speed tests pick this machine's Google cache node and WARP peer, and `render` fills them into what a profile merges
  mkCtlCommand = {
    pkgs,
    secrets,
    secretPath,
    stateDir,
    fragmentDir,
    subsCheckConfig,
    extraRuntimeInputs ? [],
    preDirectAction ? "",
    extraHelpers ? "",
    extraCases ? "",
    usage,
  }: let
    profileFragments = import (fragmentDir + "/profiles.nix");
    speedTests = import ./_speed-tests.nix {inherit seeds speedTestResults secretPath preDirectAction;};
    # subs-check-pro hands its callback its own environment
    onComplete = pkgs.writeShellScript "subs-check-on-complete" ''
      printf '%s\n' "''${SUCCESS_COUNT:-unknown}" > "$SUBS_CHECK_SENTINEL"
    '';

    serveSelfNodes = concatMapStrings (name: let
      file = "${baseNameOf name}.yaml";
    in ''
      cp "${secretPath name}" "$output/more/self/${file}"
      URL="$self/${file}" yq -i '.["sub-urls"] += [strenv(URL)]' "$config"
    '') (selfNodes secrets);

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
      pkgs.nur.repos.mzwing.cloudflarewarpspeedtest
      pkgs.nur.repos.mzwing.subs-check-pro
    ];
  in
    (pkgs.writeShellApplication {
      name = "sing-box-ctl";
      runtimeInputs =
        [
          pkgs.curl
          pkgs.gawk
          pkgs.jq
          pkgs.yq-go
        ]
        ++ ciPackages
        ++ extraRuntimeInputs;
      text = ''
        # The merged config carries the subscriptions, and the outbounds every node's credentials
        umask 077
        output="${stateDir}/subs-check"

        ${extraHelpers}

        run_check() {
          ${preDirectAction}
          local config pid
          config="${stateDir}/subs-check.yaml"
          export SUBS_CHECK_SENTINEL="$output/.check-complete"
          rm -f "$SUBS_CHECK_SENTINEL"
          # cp gives the copies the secrets' read-only mode, so a rerun can't overwrite them
          rm -rf "$output/more/self"
          mkdir -p "$output/more/self"

          OUTPUT="$output" CALLBACK=${onComplete} yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1) | .["output-dir"] = strenv(OUTPUT) | .["callback-script"] = strenv(CALLBACK)' ${subsCheckConfig} "${secretPath "subs-check/config"}" > "$config"

          local self
          self="http://127.0.0.1$(yq '.["listen-port"]' "$config")/more/self"
          ${serveSelfNodes}
          # There is no run-once mode: with `cron-expression` empty subs-check-pro checks once at startup and then blocks forever
          subs-check-pro -f "$config" &
          pid=$!
          trap 'kill "$pid" 2>/dev/null || true' EXIT

          while [ ! -f "$SUBS_CHECK_SENTINEL" ]; do
            # A crash, a port clash or an unparseable config would otherwise hang here forever
            if ! kill -0 "$pid" 2>/dev/null; then
              echo 'subs-check-pro exited before finishing a check' >&2
              exit 1
            fi
            sleep 5
          done

          printf 'check complete: %s nodes available\n' "$(cat "$SUBS_CHECK_SENTINEL")"
          kill "$pid" 2>/dev/null || true
          wait "$pid" 2>/dev/null || true
          trap - EXIT
        }

        run_convert() {
          local work geo
          work="$(mktemp -d)"
          trap 'rm -rf "$work"' EXIT

          # Unpacked only once a check needed it; entry labels are worth skipping over, not worth failing for
          geo="$output/MaxMindData/GeoLite2-Country.mmdb"
          if [ -f "$geo" ]; then
            set -- --outbound-entry-geo-db "$geo"
          else
            echo "warning: no GeoIP database at $geo; entry locations will be missing" >&2
            set --
          fi

          # `(?<!-)` keeps a region group off the hyphenated qualifiers that sit elsewhere in a name: the CDN-side location in `HK¹-US⁰`, TikTok's `TK-US`, and the `|IN-XX` entry tag. Client fragment tags carry no exit region, so each region group names its own naive nodes; WARP would win every race it entered
          clash2sing-box convert \
            "$output/sub/all.yaml" \
            ${lib.concatMapStringsSep " " (name: ''"${secretPath name}"'') (clientFragments secrets)} \
            "$@" \
            --variant hiddify \
            --outbound-no-urltest warp \
            --outbound-group 'hk=(?<!-)\bHK\b' \
            --outbound-group 'tw=(?<!-)\bTW\b' \
            --outbound-group 'jp=(?<!-)\bJP\b' \
            --outbound-group 'sg=(?<!-)\bSG\b|^azure-naive$' \
            --outbound-group 'us=(?<!-)\bUS\b|^lycheen-us-naive$' \
            --outbound-group 'openai=GPT⁺' \
            --outbound-group 'gemini=(?<!-)\bGM\b' \
            --outbound-group 'copilot=(?<!-)\bCP\b' \
            --outbound-group 'youtube=\bYT\b' \
            --outbound-group 'netflix=\bNF\b' \
            --outbound-group 'disney=D\+' \
            --outbound-group 'tiktok=\bTK\b' \
            -o "$work/outbounds.json"

          # The legacy VMess nodes drop all UDP except DNS, so QUIC through them hangs; TCP-only, each urltest group sends UDP through its fastest member that relays it
          jq '(.outbounds[] | select(.type == "vmess" and .alter_id > 0)).network = "tcp"' "$work/outbounds.json" > "${stateDir}/outbounds.json.new"
          mv "${stateDir}/outbounds.json.new" "${stateDir}/outbounds.json"
          rm -rf "$work"
          trap - EXIT
        }

        run_render() {
          local out_dir="$1" results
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
