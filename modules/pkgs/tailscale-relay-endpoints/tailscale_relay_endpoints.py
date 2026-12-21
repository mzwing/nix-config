import argparse
import ipaddress
import json
import os
import subprocess
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

IGNORED_INTERFACE_PREFIXES = (
    "tailscale",
    "tun",
    "utun",
    "wg",
    "docker",
    "br-",
    "veth",
    "virbr",
)
IGNORED_ADDR_FLAGS = ("deprecated", "tentative", "temporary", "mngtmpaddr")
PUBLIC_IPV4_SOURCES: tuple[tuple[str, dict[str, str], float], ...] = (
    (
        "http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress/0/publicIpAddress?api-version=2021-02-01&format=text",
        {"Metadata": "true"},
        1.5,
    ),
    ("http://169.254.169.254/latest/meta-data/public-ipv4", {}, 1.5),
    ("https://4.ipw.cn", {}, 3.0),
    ("https://api4.ipify.org", {}, 3.0),
)


def parse_global_addr(raw: str) -> ipaddress.IPv4Address | ipaddress.IPv6Address | None:
    try:
        addr = ipaddress.ip_address(raw.strip())
    except ValueError:
        return None
    return addr if addr.is_global else None


def interface_global_addrs(ip_command: str) -> tuple[list[str], list[str]]:
    v4: list[str] = []
    v6: list[str] = []
    result = subprocess.run(
        [ip_command, "-j", "addr", "show", "scope", "global"],
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        return v4, v6
    try:
        interfaces = json.loads(result.stdout)
    except json.JSONDecodeError:
        return v4, v6
    if not isinstance(interfaces, list):
        return v4, v6

    for iface in interfaces:
        if not isinstance(iface, dict):
            continue
        name = iface.get("ifname", "")
        if (
            not isinstance(name, str)
            or name == "lo"
            or name.startswith(IGNORED_INTERFACE_PREFIXES)
        ):
            continue
        addr_info = iface.get("addr_info", [])
        if not isinstance(addr_info, list):
            continue
        for entry in addr_info:
            if not isinstance(entry, dict):
                continue
            if any(entry.get(flag) for flag in IGNORED_ADDR_FLAGS):
                continue
            local = entry.get("local")
            if not isinstance(local, str):
                continue
            addr = parse_global_addr(local)
            if isinstance(addr, ipaddress.IPv4Address):
                v4.append(str(addr))
            elif isinstance(addr, ipaddress.IPv6Address):
                v6.append(str(addr))
    return v4, v6


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def discover_public_ipv4() -> str | None:
    # Bypass environment proxies and redirects so metadata and echo requests hit the direct interface
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        _NoRedirectHandler(),
    )
    for url, headers, timeout in PUBLIC_IPV4_SOURCES:
        request = urllib.request.Request(url, headers=headers)
        try:
            with opener.open(request, timeout=timeout) as response:
                body = response.read(128).decode("ascii", errors="ignore")
        except (OSError, urllib.error.URLError):
            continue
        addr = parse_global_addr(body)
        if isinstance(addr, ipaddress.IPv4Address):
            return str(addr)
    return None


def discover_endpoints(port: int, ip_command: str) -> list[str]:
    v4, v6 = interface_global_addrs(ip_command)
    if not v4:
        public_v4 = discover_public_ipv4()
        if public_v4 is not None:
            v4.append(public_v4)
    endpoints = [f"{addr}:{port}" for addr in dict.fromkeys(v4)]
    endpoints.extend(f"[{addr}]:{port}" for addr in dict.fromkeys(v6))
    return endpoints


def run_tailscale_set(tailscale_bin: str, port: int, ip_command: str) -> None:
    endpoints = discover_endpoints(port, ip_command)
    cmd = [tailscale_bin, "set", f"--relay-server-port={port}"]
    if endpoints:
        cmd.append(f"--relay-server-static-endpoints={','.join(endpoints)}")
    subprocess.run(cmd, check=True)


def patch_sing_box_config(config_path: Path, ip_command: str) -> None:
    config = json.loads(config_path.read_text())
    endpoints_cfg = config.get("endpoints")
    if not isinstance(endpoints_cfg, list):
        return
    cached: dict[int, list[str]] = {}
    changed = False
    for endpoint in endpoints_cfg:
        if not isinstance(endpoint, dict) or endpoint.get("type") != "tailscale":
            continue
        port = endpoint.get("relay_server_port")
        if not isinstance(port, int) or isinstance(port, bool):
            continue
        if port not in cached:
            cached[port] = discover_endpoints(port, ip_command)
        discovered = cached[port]
        if discovered:
            endpoint["relay_server_static_endpoints"] = discovered
            changed = True
    if not changed:
        return
    tmp_path: str | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            dir=config_path.parent,
            delete=False,
        ) as tmp_file:
            tmp_path = tmp_file.name
            json.dump(config, tmp_file, indent=2)
            tmp_file.write("\n")
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, config_path)
    except Exception:
        if tmp_path is not None and os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ip", default="ip")
    subparsers = parser.add_subparsers(dest="command", required=True)

    tailscale_parser = subparsers.add_parser("tailscale-set")
    tailscale_parser.add_argument("tailscale")
    tailscale_parser.add_argument("port", type=int)

    sing_box_parser = subparsers.add_parser("sing-box-config")
    sing_box_parser.add_argument("config", type=Path)

    args = parser.parse_args()
    if args.command == "tailscale-set":
        run_tailscale_set(args.tailscale, args.port, args.ip)
    elif args.command == "sing-box-config":
        patch_sing_box_config(args.config, args.ip)


if __name__ == "__main__":
    main()
