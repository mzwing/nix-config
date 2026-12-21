{writers}: writers.writePython3Bin "tailscale-relay-endpoints" {flakeIgnore = ["E501"];} (builtins.readFile ./tailscale_relay_endpoints.py)
