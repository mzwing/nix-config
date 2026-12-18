{
  seeds,
  speedTestResults,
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

''
