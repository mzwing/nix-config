from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
from pathlib import Path
from typing import Any, BinaryIO

STOP_ROOTS = frozenset(
    Path(p) for p in ("/", "/tmp", "/private/tmp", "/var/tmp", "/private/var/tmp")
)
MAX_LSP_BODY_BYTES = 16 * 1024 * 1024
MAX_LSP_HEADER_LINE_BYTES = 8192
TSC_VERSION_RE = re.compile(r"\bVersion\s+(\d+)\.")


def is_safe_path(path: Path) -> bool:
    try:
        st = path.stat()
    except OSError:
        return False
    return st.st_uid in (os.getuid(), 0) and not (st.st_mode & stat.S_IWOTH)


def parse_fish_single_quoted(text: str) -> list[str]:
    # Matches fish_quote in devenv_async.py ('...' with \\ and \' escapes only)
    items: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        while i < n and text[i] in " \t":
            i += 1
        if i >= n:
            break
        if text[i] != "'":
            return []
        i += 1
        chars: list[str] = []
        while i < n:
            ch = text[i]
            if ch == "\\":
                if i + 1 >= n:
                    return []
                nxt = text[i + 1]
                if nxt in ("\\", "'"):
                    chars.append(nxt)
                else:
                    chars.extend(("\\", nxt))
                i += 2
            elif ch == "'":
                i += 1
                break
            else:
                chars.append(ch)
                i += 1
        else:
            return []
        if i < n and text[i] not in " \t":
            return []
        items.append("".join(chars))
    return items


def load_devenv_apply_paths(apply_fish: Path) -> list[str]:
    try:
        lines = apply_fish.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeDecodeError):
        return []
    prefix = "_devenv_async_prepend_path "
    for line in lines:
        if line.startswith(prefix):
            # Ignore _devenv_async_set lines so .env secrets never leak into LSP processes
            return [
                p
                for p in parse_fish_single_quoted(line.removeprefix(prefix))
                if os.path.isabs(p) and os.path.isdir(p)
            ]
    return []


def is_devenv_allowed(project_dir: Path, env: dict[str, str]) -> bool:
    data_home = Path(env.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
    allowed_file = data_home / "devenv" / "allowed"
    if not (allowed_file.is_file() and is_safe_path(allowed_file)):
        return False
    try:
        lines = allowed_file.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeDecodeError):
        return False
    for line in lines:
        if not line.strip():
            continue
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue
        if (
            isinstance(entry, dict)
            and isinstance(raw_path := entry.get("path"), str)
            and raw_path
            and Path(raw_path).resolve(strict=False) == project_dir
        ):
            return True
    return False


def load_winc_trusted_roots() -> list[Path]:
    state_file = Path.home() / "Library" / "Application Support" / "winc" / "state.json"
    if not (state_file.is_file() and is_safe_path(state_file)):
        return []
    try:
        data = json.loads(state_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError, UnicodeDecodeError):
        return []
    if not isinstance(data, dict):
        return []
    repos = data.get("trustedRepos")
    if not isinstance(repos, list):
        return []
    roots: list[Path] = []
    for entry in repos:
        if (
            isinstance(entry, dict)
            and isinstance(folder := entry.get("folder"), str)
            and folder
        ):
            roots.append(Path(folder).expanduser().resolve(strict=False))
    return roots


def apply_direnv_env(env: dict[str, str], envrc_dir: Path) -> bool:
    direnv_bin = shutil.which("direnv", path=env.get("PATH"))
    if direnv_bin is None:
        return False
    direnv_env = {k: v for k, v in env.items() if not k.startswith("DIRENV_")}
    direnv_env["DIRENV_LOG_FORMAT"] = ""
    try:
        proc = subprocess.run(
            [direnv_bin, "export", "json"],
            cwd=envrc_dir,
            env=direnv_env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    if proc.returncode != 0:
        return False
    if proc.stdout.strip():
        try:
            exported = json.loads(proc.stdout)
        except json.JSONDecodeError:
            return True
        if isinstance(exported, dict):
            for key, value in exported.items():
                if not isinstance(key, str):
                    continue
                if value is None:
                    env.pop(key, None)
                elif isinstance(value, str):
                    env[key] = value
    return True


def resolve_project_env(start_dir: Path) -> tuple[dict[str, str], str]:
    home = Path.home().resolve()
    under_home = start_dir.is_relative_to(home)
    nearest_devenv: Path | None = None
    nearest_envrc: Path | None = None
    candidate_node_bins: list[tuple[Path, Path]] = []

    for directory in (start_dir, *start_dir.parents):
        if not under_home and directory in STOP_ROOTS:
            break
        if nearest_devenv is None and (
            (directory / "devenv.nix").exists() or (directory / ".devenv").is_dir()
        ):
            nearest_devenv = directory
        if nearest_envrc is None and (directory / ".envrc").is_file():
            nearest_envrc = directory
        node_bin = directory / "node_modules" / ".bin"
        if (
            node_bin.is_dir()
            and is_safe_path(directory)
            and is_safe_path(node_bin.parent)
            and is_safe_path(node_bin)
        ):
            candidate_node_bins.append((directory, node_bin))
        if under_home and directory == home:
            break

    env = dict(os.environ)
    trusted_roots: list[Path] = []

    if nearest_envrc is not None and apply_direnv_env(env, nearest_envrc):
        trusted_roots.append(nearest_envrc)

    devenv_paths: list[str] = []
    if nearest_devenv is not None:
        project_hash = hashlib.sha256(str(nearest_devenv).encode("utf-8")).hexdigest()[
            :16
        ]
        cache_home = Path(env.get("XDG_CACHE_HOME") or Path.home() / ".cache")
        apply_fish = cache_home / "devenv-async" / project_hash / "apply.fish"
        devenv_trusted = False
        if apply_fish.is_file() and is_safe_path(apply_fish):
            devenv_trusted = True
            devenv_paths.extend(load_devenv_apply_paths(apply_fish))
        elif is_devenv_allowed(nearest_devenv, env):
            devenv_trusted = True
        if devenv_trusted:
            trusted_roots.append(nearest_devenv)
            profile_bin = nearest_devenv / ".devenv" / "profile" / "bin"
            if profile_bin.is_dir() and is_safe_path(profile_bin):
                devenv_paths.append(str(profile_bin))

    trusted_node_bins: list[str] = []
    if candidate_node_bins:
        trusted_roots.extend(load_winc_trusted_roots())
        trusted_node_bins = [
            str(bin_dir)
            for pkg_dir, bin_dir in candidate_node_bins
            if any(pkg_dir.is_relative_to(root) for root in trusted_roots)
        ]

    search_path = ":".join(
        dict.fromkeys(
            p
            for p in [
                *trusted_node_bins,
                *devenv_paths,
                *env.get("PATH", "").split(":"),
            ]
            if p
        )
    )
    env["PATH"] = search_path
    return env, search_path


def is_tsgo_tsc(exe: str, env: dict[str, str]) -> bool:
    try:
        proc = subprocess.run(
            [exe, "-v"],
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    if proc.returncode != 0:
        return False
    match = TSC_VERSION_RE.search(proc.stdout)
    return match is not None and int(match.group(1)) >= 7


def read_lsp_message(stream: BinaryIO) -> dict[str, Any] | None:
    content_length: int | None = None
    while True:
        line = stream.readline(MAX_LSP_HEADER_LINE_BYTES)
        if not line or not line.endswith(b"\n"):
            return None
        if line in (b"\r\n", b"\n"):
            break
        name, sep, value = line.partition(b":")
        if sep and name.strip().lower() == b"content-length":
            if content_length is not None:
                return None
            raw_length = value.strip()
            if not raw_length.isdigit():
                return None
            parsed = int(raw_length)
            if parsed > MAX_LSP_BODY_BYTES:
                return None
            content_length = parsed
    if content_length is None:
        return None
    body = stream.read(content_length)
    if len(body) != content_length:
        return None
    try:
        message = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return None
    return message if isinstance(message, dict) else None


def write_lsp_message(stream: BinaryIO, payload: dict[str, Any]) -> None:
    body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    stream.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body)
    stream.flush()


def serve_noop_lsp() -> int:
    # Keeps Winc from showing crash popups when no project LSP is installed
    stdin = sys.stdin.buffer
    stdout = sys.stdout.buffer
    try:
        while True:
            message = read_lsp_message(stdin)
            if message is None:
                return 0
            method = message.get("method")
            if method == "exit":
                return 0
            if "id" not in message or not isinstance(method, str):
                continue
            if method == "initialize":
                reply: dict[str, Any] = {
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "result": {"capabilities": {}},
                }
            elif method == "shutdown":
                reply = {"jsonrpc": "2.0", "id": message["id"], "result": None}
            else:
                reply = {
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "error": {"code": -32601, "message": "Method not found"},
                }
            write_lsp_message(stdout, reply)
    except BrokenPipeError:
        return 0


def run_format(args: list[str]) -> int:
    sep = args.index("--") if "--" in args else -1
    if sep < 0 or sep + 1 >= len(args):
        sys.stderr.write("usage: winc-env format --file <path> -- <binary> [args...]\n")
        return 2
    opts, cmd = args[:sep], args[sep + 1 :]
    filepath = ""
    i = 0
    while i < len(opts):
        opt = opts[i]
        if opt == "--file" and i + 1 < len(opts):
            filepath = opts[i + 1]
            i += 2
        elif opt.startswith("--file="):
            filepath = opt.removeprefix("--file=")
            i += 1
        else:
            sys.stderr.write(f"winc-env format: unexpected argument: {opt}\n")
            return 2
    start_dir = Path.cwd().resolve()
    if filepath and filepath != "{file}":
        parent = Path(filepath).expanduser().resolve(strict=False).parent
        if parent.is_dir():
            start_dir = parent
    env, search_path = resolve_project_env(start_dir)
    binary, *binary_args = cmd
    exe = shutil.which(binary, path=search_path)
    if exe is None:
        sys.stderr.write(f"{binary}: not found in project environment\n")
        return 127
    os.execvpe(exe, [exe, *binary_args], env)


def run_lsp(candidates: list[str]) -> int:
    if not candidates:
        sys.stderr.write("usage: winc-env lsp <candidate> [<candidate>...]\n")
        return 2
    env, search_path = resolve_project_env(Path.cwd().resolve())
    for candidate in candidates:
        parts = candidate.split()
        if not parts:
            continue
        binary, *args = parts
        exe = shutil.which(binary, path=search_path)
        if exe is None:
            continue
        # TS 5/6 tsc lacks --lsp and exits with TS5023
        if binary == "tsc" and "--lsp" in args and not is_tsgo_tsc(exe, env):
            continue
        os.execvpe(exe, [exe, *args], env)
    return serve_noop_lsp()


def main(argv: list[str]) -> int:
    if not argv:
        sys.stderr.write("usage: winc-env <format|lsp> ...\n")
        return 2
    subcommand, rest = argv[0], argv[1:]
    if subcommand == "format":
        return run_format(rest)
    if subcommand == "lsp":
        return run_lsp(rest)
    sys.stderr.write(f"winc-env: unknown subcommand: {subcommand}\n")
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
