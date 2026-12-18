{
  seeds,
  speedTestResults,
  secretPath,
  preDirectAction ? "",
}: ''
  google-speed-test)
    ${preDirectAction}
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    # dl.google.com resolves per client subnet, so ECS queries from every province and ISP collect the cache nodes all over China.
    awk '{ print "https://dns.alidns.com/resolve?name=dl.google.com&type=A&edns_client_subnet=" $0 }' "${seeds}/google-subnets" | xargs curl -fsS --max-time 10 | jq -r '.Answer[]? | select(.type == 1) | .data' | sort -u > "$work/ip.txt"

    # TCPing means nothing under the TUN, which completes every handshake locally.
    CloudflareSpeedTest -httping -url https://dl.google.com/go/go1.25.1.linux-amd64.tar.gz -f "$work/ip.txt" -o "$work/result.csv"

    # The CSV is sorted by download speed (column 6), so a 0 on the first row means every download failed.
    best="$(awk -F, 'NR == 2 && $6 > 0 { print $1 }' "$work/result.csv")"
    if [ -z "$best" ]; then
      echo 'no node could download from dl.google.com' >&2
      exit 1
    fi

    mkdir -p "${speedTestResults}"
    jq -n --arg ip "$best" '{"google-pin": $ip}' > "${speedTestResults}/google.json"
    echo "google cache node -> $best"
    ;;

  warp-speed-test)
    ${preDirectAction}
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    endpoint="${secretPath "sing-box/client/warp"}"
    private_key="$(jq -r '.endpoints[0].private_key' "$endpoint")"
    public_key="$(jq -r '.endpoints[0].peers[0].public_key' "$endpoint")"
    reserved="$(jq -r '.endpoints[0].peers[0].reserved | "[\(join(", "))]"' "$endpoint")"

    # A scan that finds nothing writes no CSV. Rows read `IP:Port,Loss,Latency`, IPv6 ones `[2606:...]:port`
    touch "$work/candidates"
    for family in ipv4 ipv6; do
      CloudflareWarpSpeedTest -all -pri "$private_key" -pub "$public_key" -reserved "$reserved" -f "${seeds}/warp-$family" -o "$work/$family.csv"
      if [ -f "$work/$family.csv" ]; then
        tail -n +2 "$work/$family.csv" >> "$work/candidates"
      fi
    done

    best="$(sort -t, -k2,2n -k3,3n "$work/candidates" | awk -F, 'NR == 1 { print $1 }')"
    if [ -z "$best" ]; then
      echo 'scan found no endpoint under the latency/loss limits' >&2
      exit 1
    fi
    address="$(printf '%s' "''${best%:*}" | tr -d '[]')"
    port="''${best##*:}"

    mkdir -p "${speedTestResults}"
    jq -n --arg address "$address" --argjson port "$port" '{"warp-address": $address, "warp-port": $port}' > "${speedTestResults}/warp.json"
    echo "warp peer -> $address:$port"
    ;;

''
