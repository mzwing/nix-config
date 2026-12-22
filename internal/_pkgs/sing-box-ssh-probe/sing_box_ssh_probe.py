import asyncio
import contextlib
import json
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

SKIP_TYPES = {"selector", "balancer", "urltest", "direct", "block", "dns"}
PROBE_CONCURRENCY = 32
BATCH_SIZE = 64
PROBE_ATTEMPTS = 2
CONNECT_TIMEOUT = 6
START_ATTEMPTS = 3
READY_POLLS = 150
READY_POLL_INTERVAL = 0.1
SSH_BANNER_PREFIX = b"SSH-2.0-"


def load_nodes(path: Path) -> list[dict[str, Any]]:
    data = json.loads(path.read_text())
    nodes = []
    for outbound in data["outbounds"]:
        if outbound["type"] in SKIP_TYPES:
            continue
        node = dict(outbound)
        if node["type"] == "vmess" and node.get("alter_id", 0) > 0:
            node["network"] = "tcp"
        nodes.append(node)
    return nodes


def reserve_ports(count: int) -> list[int]:
    sockets = []
    try:
        for _ in range(count):
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            sock.bind(("127.0.0.1", 0))
            sockets.append(sock)
        return [sock.getsockname()[1] for sock in sockets]
    finally:
        for sock in sockets:
            sock.close()


def build_config(nodes: list[dict[str, Any]], ports: list[int]) -> dict[str, Any]:
    inbounds = []
    rules = []
    for index, (node, port) in enumerate(zip(nodes, ports[:-1], strict=True)):
        tag = f"probe-{index}"
        inbounds.append(
            {
                "type": "direct",
                "tag": tag,
                "listen": "127.0.0.1",
                "listen_port": port,
                "network": "tcp",
                "override_address": "github.com",
                "override_port": 22,
            }
        )
        rules.append({"inbound": [tag], "action": "route", "outbound": node["tag"]})
    # Appended last so accepting a connection here confirms every probe listener is up without dialing upstream
    inbounds.append(
        {
            "type": "mixed",
            "tag": "ready",
            "listen": "127.0.0.1",
            "listen_port": ports[-1],
        }
    )
    return {
        "log": {"level": "error"},
        "dns": {"servers": [{"type": "local", "tag": "local"}]},
        "inbounds": inbounds,
        "outbounds": [*nodes, {"type": "direct", "tag": "direct"}],
        "route": {"rules": rules, "default_domain_resolver": "local"},
    }


def stop_process(process: subprocess.Popen[bytes]) -> None:
    if process.poll() is not None:
        return
    process.terminate()
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


def start_sing_box(
    nodes: list[dict[str, Any]], temp_dir: Path
) -> tuple[subprocess.Popen[bytes], list[int]]:
    config_path = temp_dir / "config.json"
    stderr_path = temp_dir / "sing-box.stderr"
    last_error = ""
    for _ in range(START_ATTEMPTS):
        ports = reserve_ports(len(nodes) + 1)
        ready_port = ports[-1]
        config_path.write_text(json.dumps(build_config(nodes, ports)))
        with stderr_path.open("w") as stderr_file:
            process = subprocess.Popen(
                [
                    "sing-box",
                    "run",
                    "--disable-color",
                    "-c",
                    str(config_path),
                    "-D",
                    str(temp_dir),
                ],
                stdout=subprocess.DEVNULL,
                stderr=stderr_file,
            )
        for _ in range(READY_POLLS):
            if process.poll() is not None:
                last_error = stderr_path.read_text().strip()
                break
            try:
                with socket.create_connection(("127.0.0.1", ready_port), timeout=0.2):
                    return process, ports[:-1]
            except OSError:
                time.sleep(READY_POLL_INTERVAL)
        else:
            stop_process(process)
            last_error = (
                stderr_path.read_text().strip() or "sing-box did not become ready"
            )
    raise RuntimeError(last_error or "sing-box exited before becoming ready")


async def probe_port(port: int, semaphore: asyncio.Semaphore) -> bool:
    async with semaphore:
        for attempt in range(PROBE_ATTEMPTS):
            writer = None
            try:
                reader, writer = await asyncio.wait_for(
                    asyncio.open_connection("127.0.0.1", port),
                    timeout=CONNECT_TIMEOUT,
                )
                banner = await asyncio.wait_for(
                    reader.readexactly(len(SSH_BANNER_PREFIX)),
                    timeout=CONNECT_TIMEOUT,
                )
                if banner == SSH_BANNER_PREFIX:
                    return True
            except (asyncio.IncompleteReadError, OSError, TimeoutError):
                pass
            finally:
                if writer is not None:
                    writer.close()
                    with contextlib.suppress(OSError):
                        await writer.wait_closed()
            if attempt + 1 < PROBE_ATTEMPTS:
                await asyncio.sleep(0.2)
    return False


async def probe_all(ports: list[int]) -> list[bool]:
    semaphore = asyncio.Semaphore(PROBE_CONCURRENCY)
    return list(await asyncio.gather(*(probe_port(port, semaphore) for port in ports)))


def main() -> None:
    nodes = load_nodes(Path(sys.argv[1]))
    if not nodes:
        print("ssh check: 0/0 nodes passed", file=sys.stderr, flush=True)
        print("[]")
        return

    passed = []
    with tempfile.TemporaryDirectory() as temp_dir:
        temp_path = Path(temp_dir)
        for offset in range(0, len(nodes), BATCH_SIZE):
            batch = nodes[offset : offset + BATCH_SIZE]
            try:
                process, ports = start_sing_box(batch, temp_path)
            except RuntimeError as error:
                sys.exit(f"sing-box-ssh-probe failed to start sing-box: {error}")
            try:
                results = asyncio.run(probe_all(ports))
            finally:
                stop_process(process)
            passed.extend(
                node["tag"] for node, ok in zip(batch, results, strict=True) if ok
            )

    print(
        f"ssh check: {len(passed)}/{len(nodes)} nodes passed",
        file=sys.stderr,
        flush=True,
    )
    # go-yaml in yq rejects the UTF-16 surrogate escapes that ensure_ascii=True emits for flag emojis
    print(json.dumps(passed, ensure_ascii=False))


if __name__ == "__main__":
    main()
