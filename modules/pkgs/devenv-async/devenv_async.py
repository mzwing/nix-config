"""Non-blocking background builder and Fish hook helper for devenv"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import urllib.parse
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

DEFAULT_WATCH_FILES = (
    "devenv.nix",
    "devenv.yaml",
    "devenv.lock",
    "devenv.local.nix",
    "devenv.local.yaml",
)

EXCLUDED_ENV_VARS = frozenset(
    {
        "BASH",
        "BASHOPTS",
        "EUID",
        "FISH_VERSION",
        "HOME",
        "LOGNAME",
        "NIX_BUILD_TOP",
        "OLDPWD",
        "PATH",
        "PPID",
        "PWD",
        "SHELL",
        "SHELLOPTS",
        "SHLVL",
        "STARSHIP_SESSION_KEY",
        "STARSHIP_SHELL",
        "TEMP",
        "TEMPDIR",
        "TERM",
        "TERM_PROGRAM",
        "TERM_PROGRAM_VERSION",
        "TMP",
        "TMPDIR",
        "UID",
        "USER",
        "XDG_DATA_DIRS",
        "_",
        "_DEVENV_CALLER",
        "__CF_USER_TEXT_ENCODING",
        "fish_pid",
        "history",
        "hostname",
        "pipestatus",
        "status",
        "version",
    }
)

PATH_SENTINEL = "/__devenv_async_path_sentinel__"
XDG_SENTINEL = "/__devenv_async_xdg_sentinel__"
MAX_HASH_BYTES = 4 * 1024 * 1024
POLL_INTERVAL_SECONDS = 0.5
DEBOUNCE_SECONDS = 0.15
KEEPALIVE_INTERVAL_SECONDS = 2.0


def fish_quote(value: str) -> str:
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"


def is_excluded_var(name: str) -> bool:
    return name in EXCLUDED_ENV_VARS or name.startswith(
        ("_DEVENV_ASYNC_", "_DEVENV_STATUS_")
    )


def resolve_self_cmd() -> list[str]:
    configured = os.environ.get("_DEVENV_ASYNC_BIN")
    if configured:
        return [configured]
    return [sys.executable, str(Path(__file__).resolve())]


def resolve_hook_fish() -> Path:
    configured = os.environ.get("_DEVENV_ASYNC_HOOK_FISH")
    if configured:
        return Path(configured)
    return Path(__file__).with_name("hook.fish")


def resolve_bash() -> str:
    configured = os.environ.get("_DEVENV_ASYNC_BASH")
    if configured:
        return configured
    return shutil.which("bash") or "bash"


def storage_dirs(project_dir: str) -> tuple[Path, Path]:
    project_hash = hashlib.sha256(project_dir.encode("utf-8")).hexdigest()[:16]
    cache_home = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    cache_dir = cache_home / "devenv-async" / project_hash
    cache_dir.mkdir(parents=True, exist_ok=True)

    runtime_env = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_env:
        runtime_root = Path(runtime_env) / "devenv-async"
    else:
        runtime_root = Path(tempfile.gettempdir()) / f"devenv-async-{os.getuid()}"
    runtime_root.mkdir(parents=True, exist_ok=True)
    os.chmod(runtime_root, 0o700)

    runtime_dir = runtime_root / project_hash
    runtime_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(runtime_dir, 0o700)
    (runtime_dir / "clients").mkdir(exist_ok=True)
    return cache_dir, runtime_dir


def atomic_write(path: Path, content: str, mode: int | None = None) -> None:
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    tmp.write_text(content, encoding="utf-8")
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def read_json(path: Path) -> dict[str, Any] | None:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None


def decode_url_list(raw: str) -> list[str]:
    if raw == "=":
        return []
    return [urllib.parse.unquote(item) for item in raw.split(",")]


def clean_host_env(environ: Mapping[str, str]) -> dict[str, str]:
    cleaned = {
        k: v
        for k, v in environ.items()
        if not k.startswith(("_DEVENV_ASYNC_", "_DEVENV_STATUS_"))
        and k not in {"OLDPWD", "PWD", "SHLVL", "_"}
    }
    encoded_state = environ.get("_DEVENV_ASYNC_STATE")
    if not encoded_state:
        return cleaned

    parts = encoded_state.split("|")
    if len(parts) != 10:
        return cleaned

    (
        _,
        _,
        pre_path_raw,
        injected_path_raw,
        had_xdg_raw,
        pre_xdg_raw,
        _,
        added_raw,
        saved_keys_raw,
        saved_vals_raw,
    ) = parts

    for key in decode_url_list(added_raw):
        cleaned.pop(key, None)

    for key, value in zip(
        decode_url_list(saved_keys_raw),
        decode_url_list(saved_vals_raw),
        strict=True,
    ):
        cleaned[key] = value

    pre_path = decode_url_list(pre_path_raw)
    injected_set = set(decode_url_list(injected_path_raw))
    pre_path_set = set(pre_path)
    current_path = [p for p in cleaned.get("PATH", "").split(":") if p]
    user_extra = [
        p for p in current_path if p not in injected_set and p not in pre_path_set
    ]
    cleaned["PATH"] = ":".join([*user_extra, *pre_path])

    if urllib.parse.unquote(had_xdg_raw) == "1":
        pre_xdg = urllib.parse.unquote(pre_xdg_raw)
        if pre_xdg:
            cleaned["XDG_DATA_DIRS"] = pre_xdg
        else:
            cleaned.pop("XDG_DATA_DIRS", None)
    else:
        cleaned.pop("XDG_DATA_DIRS", None)

    return cleaned


def watch_paths(project_dir: Path) -> list[str]:
    dot_devenv = project_dir / ".devenv"
    candidates: set[str] = {str(project_dir / name) for name in DEFAULT_WATCH_FILES}
    input_paths_file = dot_devenv / "input-paths.txt"
    try:
        lines = input_paths_file.read_text(
            encoding="utf-8", errors="surrogateescape"
        ).splitlines()
    except OSError:
        lines = []

    for raw in lines:
        entry = raw.strip()
        if not entry:
            continue
        candidate = Path(entry) if os.path.isabs(entry) else (project_dir / entry)
        candidate_str = str(candidate)
        if (
            candidate == dot_devenv
            or candidate.is_relative_to(dot_devenv)
            or re.search(r"/devenv-[0-9a-f]+/", candidate_str)
        ):
            # Ignore internal devenv state, eval cache, and process runtime files so exports never self-trigger
            continue
        candidates.add(candidate_str)

    return sorted(candidates)


def compute_fingerprint(
    project_dir: Path,
    stat_cache: dict[str, tuple[int, int, str]],
) -> dict[str, str]:
    fingerprint: dict[str, str] = {}
    for path_str in watch_paths(project_dir):
        try:
            st = os.stat(path_str)
        except OSError:
            fingerprint[path_str] = "missing"
            continue

        if stat.S_ISDIR(st.st_mode):
            try:
                entries = sorted(os.listdir(path_str))
                digest = hashlib.sha256(
                    "\0".join(entries).encode("utf-8", "surrogateescape")
                ).hexdigest()
                fingerprint[path_str] = f"dir:{digest}"
            except OSError:
                fingerprint[path_str] = "unreadable"
            continue

        if st.st_size <= MAX_HASH_BYTES:
            cached = stat_cache.get(path_str)
            if (
                cached is not None
                and cached[0] == st.st_mtime_ns
                and cached[1] == st.st_size
            ):
                fingerprint[path_str] = cached[2]
                continue
            try:
                data = Path(path_str).read_bytes()
            except OSError:
                fingerprint[path_str] = "unreadable"
                continue
            value = "sha256:" + hashlib.sha256(data).hexdigest()
            stat_cache[path_str] = (st.st_mtime_ns, st.st_size, value)
            fingerprint[path_str] = value
        else:
            fingerprint[path_str] = f"stat:{st.st_mtime_ns}:{st.st_size}"

    return fingerprint


def send_osc9_4(tty_path: str | None, osc9_4: bool, code: str) -> None:
    if not osc9_4 or not tty_path or not tty_path.startswith("/dev/"):
        return
    try:
        fd = os.open(tty_path, os.O_WRONLY | os.O_NOCTTY | os.O_NONBLOCK)
    except OSError:
        return
    try:
        os.write(fd, f"\x1b]9;4;{code}\x1b\\".encode("ascii"))
    except OSError:
        pass
    finally:
        os.close(fd)


def pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def live_clients(runtime_dir: Path, prune: bool = False) -> list[dict[str, Any]]:
    clients_dir = runtime_dir / "clients"
    if not clients_dir.is_dir():
        return []
    result: list[dict[str, Any]] = []
    for entry in clients_dir.iterdir():
        if entry.suffix != ".json":
            continue
        info = read_json(entry)
        if info is None:
            if prune:
                entry.unlink(missing_ok=True)
            continue
        pid = info.get("pid")
        if not isinstance(pid, int) or not pid_alive(pid):
            if prune:
                entry.unlink(missing_ok=True)
            continue
        result.append(info)
    return result


def notify_clients(
    clients: list[dict[str, Any]], osc_code: str | None, send_signal: bool
) -> None:
    for client in clients:
        if osc_code is not None:
            send_osc9_4(client.get("tty"), bool(client.get("osc9_4")), osc_code)
        if send_signal:
            try:
                os.kill(int(client["pid"]), signal.SIGUSR2)
            except OSError:
                pass


def write_status_fish(runtime_dir: Path, status: str, gen: int) -> None:
    content = (
        f"set -g __devenv_async_daemon_status {fish_quote(status)}\n"
        f"set -g __devenv_async_daemon_gen {gen}\n"
    )
    atomic_write(runtime_dir / "status.fish", content)


def extract_prepended_paths(
    after_value: str, sentinel: str, base_value: str
) -> list[str]:
    if not after_value:
        return []
    raw_entries = [
        entry.rstrip("/") or "/" for entry in after_value.split(":") if entry
    ]
    base_set = {entry.rstrip("/") or "/" for entry in base_value.split(":") if entry}
    if sentinel in raw_entries:
        idx = raw_entries.index(sentinel)
        prioritized, rest = raw_entries[:idx], raw_entries[idx + 1 :]
    else:
        prioritized, rest = [], raw_entries

    deduped: list[str] = []
    seen: set[str] = set()
    for entry in prioritized:
        if entry not in seen:
            seen.add(entry)
            deduped.append(entry)
    for entry in rest:
        if entry not in base_set and entry not in seen:
            seen.add(entry)
            deduped.append(entry)
    return deduped


def render_apply_fish(
    before: dict[str, str],
    after: dict[str, str],
    base_env: dict[str, str],
    gen: int,
) -> str:
    devenv_paths = extract_prepended_paths(
        after.get("PATH", ""), PATH_SENTINEL, base_env.get("PATH", "")
    )
    devenv_xdg = extract_prepended_paths(
        after.get("XDG_DATA_DIRS", ""), XDG_SENTINEL, base_env.get("XDG_DATA_DIRS", "")
    )

    lines = ["_devenv_async_begin_apply"]
    if devenv_paths:
        lines.append(
            "_devenv_async_prepend_path "
            + " ".join(fish_quote(p) for p in devenv_paths)
        )
    if devenv_xdg:
        lines.append(
            "_devenv_async_prepend_xdg " + " ".join(fish_quote(p) for p in devenv_xdg)
        )

    for key in sorted(after):
        if is_excluded_var(key):
            continue
        val = after[key]
        if before.get(key) != val:
            lines.append(f"_devenv_async_set {fish_quote(key)} {fish_quote(val)}")

    for key in sorted(before):
        if is_excluded_var(key) or key in after:
            continue
        lines.append(f"_devenv_async_unset {fish_quote(key)}")

    lines.append(f"_devenv_async_finish_apply {gen}")
    return "\n".join(lines) + "\n"


def evaluate_export_script(
    export_script: Path,
    project_dir: Path,
    base_env: dict[str, str],
    log_path: Path,
) -> tuple[dict[str, str], dict[str, str]] | None:
    eval_env = dict(base_env)
    eval_env["PATH"] = (
        f"{PATH_SENTINEL}:{base_env['PATH']}" if base_env.get("PATH") else PATH_SENTINEL
    )
    eval_env["XDG_DATA_DIRS"] = (
        f"{XDG_SENTINEL}:{base_env['XDG_DATA_DIRS']}"
        if base_env.get("XDG_DATA_DIRS")
        else XDG_SENTINEL
    )
    bash_bin = resolve_bash()

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        before_json = tmp / "before.json"
        after_json = tmp / "after.json"
        dump_code = (
            "import json, os, sys; json.dump(dict(os.environ), open(sys.argv[1], 'w'))"
        )
        bash_script = (
            "__py=$1; __code=$2; __before=$3; __script=$4; __after=$5\n"
            "set --\n"
            '"$__py" -c "$__code" "$__before"\n'
            'source "$__script" >&2 || exit $?\n'
            'if [[ -n "${NIX_BUILD_TOP+x}" && "$NIX_BUILD_TOP" == */nix-shell.* && -d "$NIX_BUILD_TOP" ]]; then\n'
            '  rm -rf "$NIX_BUILD_TOP"\n'
            "fi\n"
            '"$__py" -c "$__code" "$__after"\n'
        )
        with log_path.open("ab") as log_file:
            proc = subprocess.run(
                [
                    bash_bin,
                    "--noprofile",
                    "--norc",
                    "-c",
                    bash_script,
                    "devenv-async-eval",
                    sys.executable,
                    dump_code,
                    str(before_json),
                    str(export_script),
                    str(after_json),
                ],
                cwd=project_dir,
                env=eval_env,
                stdout=log_file,
                stderr=log_file,
                check=False,
            )
        if proc.returncode != 0 or not before_json.exists() or not after_json.exists():
            return None
        return json.loads(before_json.read_text(encoding="utf-8")), json.loads(
            after_json.read_text(encoding="utf-8")
        )


def build_project_env(
    project_dir: Path,
    cache_dir: Path,
    runtime_dir: Path,
    base_env: dict[str, str],
    gen: int,
    on_tick: Callable[[], None],
) -> bool:
    export_env = dict(base_env)
    export_env["_DEVENV_CALLER"] = "direnv"
    log_path = cache_dir / "build.log"
    export_script = runtime_dir / "direnv-export.sh"

    with export_script.open("wb") as out_file, log_path.open("wb") as log_file:
        proc = subprocess.Popen(
            ["devenv", "--no-tui", "direnv-export"],
            cwd=project_dir,
            env=export_env,
            stdout=out_file,
            stderr=log_file,
        )
        last_tick = time.monotonic()
        while proc.poll() is None:
            time.sleep(0.25)
            now = time.monotonic()
            if now - last_tick >= KEEPALIVE_INTERVAL_SECONDS:
                on_tick()
                last_tick = now

    if proc.returncode != 0:
        return False

    evaluated = evaluate_export_script(export_script, project_dir, base_env, log_path)
    export_script.unlink(missing_ok=True)
    if evaluated is None:
        return False

    before, after = evaluated
    atomic_write(
        cache_dir / "apply.fish", render_apply_fish(before, after, base_env, gen)
    )
    return True


def run_hook_should_activate(pwd: str) -> tuple[int, str, str]:
    proc = subprocess.run(
        ["devenv", "hook-should-activate"],
        cwd=pwd,
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr


def spawn_daemon_if_needed(project_dir: str, runtime_dir: Path) -> None:
    lock_path = runtime_dir / "daemon.lock"
    with lock_path.open("a+", encoding="utf-8") as lock_file:
        try:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_UN)

    subprocess.Popen(
        [*resolve_self_cmd(), "daemon", "--project-dir", project_dir],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def unregister_client(project_dir: str, pid: int) -> None:
    if not project_dir:
        return
    _, runtime_dir = storage_dirs(project_dir)
    (runtime_dir / "clients" / f"{pid}.json").unlink(missing_ok=True)


def emit_deactivate_commands(prev_root: str) -> list[str]:
    lines = [
        "if set -q _DEVENV_STATUS_BUILDING; or set -q _DEVENV_STATUS_FAILED",
        "  _devenv_async_clear_progress",
        "end",
        "_devenv_async_set_badge none",
    ]
    if prev_root:
        lines.append("_devenv_async_revert")
    lines.append(
        "set -e __devenv_async_root __devenv_async_cache_dir __devenv_async_runtime_dir __devenv_async_gen __devenv_async_seen_status __devenv_async_seen_gen"
    )
    return lines


def require_trusted_project(pwd: str) -> str | None:
    code, project_dir, stderr_text = run_hook_should_activate(pwd)
    if code == 0 and project_dir:
        return project_dir
    if stderr_text:
        sys.stderr.write(stderr_text)
    else:
        print(f"no trusted devenv project for {pwd}", file=sys.stderr)
    return None


def cmd_hook(shell: str) -> int:
    if shell != "fish":
        print(f"unsupported shell: {shell}", file=sys.stderr)
        return 2
    content = resolve_hook_fish().read_text(encoding="utf-8")
    self_cmd = " ".join(fish_quote(part) for part in resolve_self_cmd())
    sys.stdout.write(content.replace("@DEVENV_ASYNC_BIN@", self_cmd))
    return 0


def cmd_activate(args: argparse.Namespace) -> int:
    code, project_dir, stderr_text = run_hook_should_activate(args.pwd)

    if code != 0 or not project_dir:
        if code != 0 and args.untrusted_pwd != args.pwd and stderr_text:
            sys.stderr.write(stderr_text)
        unregister_client(args.prev_root, args.pid)
        untrusted = args.pwd if code != 0 else ""
        lines = [
            f"set -g __devenv_async_untrusted {fish_quote(untrusted)}",
            f"set -g __devenv_async_last_pwd {fish_quote(args.pwd)}",
            *emit_deactivate_commands(args.prev_root),
        ]
        sys.stdout.write("\n".join(lines) + "\n")
        return 0

    if args.prev_root and args.prev_root != project_dir:
        unregister_client(args.prev_root, args.pid)

    cache_dir, runtime_dir = storage_dirs(project_dir)
    base_env = clean_host_env(os.environ)
    atomic_write(runtime_dir / "base-env.json", json.dumps(base_env), mode=0o600)
    client_info = {
        "pid": args.pid,
        "tty": args.tty or None,
        "osc9_4": bool(args.osc9_4),
    }
    atomic_write(runtime_dir / "clients" / f"{args.pid}.json", json.dumps(client_info))

    meta = read_json(cache_dir / "meta.json") or {}
    apply_fish = cache_dir / "apply.fish"
    apply_exists = apply_fish.exists()
    cur_fp = compute_fingerprint(Path(project_dir), {})

    meta_gen = int(meta.get("gen", 0))
    fp_matches = apply_exists and meta.get("fingerprint") == cur_fp
    failed_same_fp = (
        meta.get("attempted_fingerprint") == cur_fp and meta.get("status") == "failed"
    )

    spawn_daemon_if_needed(project_dir, runtime_dir)

    if fp_matches:
        initial_badge = "none"
        seen_status = "ready"
    elif failed_same_fp:
        initial_badge = "failed"
        seen_status = "failed"
    else:
        initial_badge = "building"
        seen_status = "building"

    lines = [
        "set -g __devenv_async_untrusted ''",
        f"set -g __devenv_async_last_pwd {fish_quote(args.pwd)}",
    ]
    if args.prev_root and args.prev_root != project_dir:
        lines.append("_devenv_async_revert")

    lines.extend(
        [
            f"set -g __devenv_async_root {fish_quote(project_dir)}",
            f"set -g __devenv_async_cache_dir {fish_quote(str(cache_dir))}",
            f"set -g __devenv_async_runtime_dir {fish_quote(str(runtime_dir))}",
        ]
    )

    if apply_exists:
        lines.append(
            f'if test {fish_quote(args.prev_root)} != {fish_quote(project_dir)} -o "$__devenv_async_gen" != {fish_quote(str(meta_gen))}'
        )
        lines.append(f"  source {fish_quote(str(apply_fish))}")
        lines.append("end")

    lines.extend(
        [
            f"set -g __devenv_async_seen_gen {meta_gen}",
            f"set -g __devenv_async_seen_status {fish_quote(seen_status)}",
            f"_devenv_async_set_badge {fish_quote(initial_badge)}",
        ]
    )

    if initial_badge == "building":
        send_osc9_4(args.tty or None, bool(args.osc9_4), "3")
    elif initial_badge == "failed":
        send_osc9_4(args.tty or None, bool(args.osc9_4), "2;100")

    sys.stdout.write("\n".join(lines) + "\n")
    return 0


def cmd_unregister(args: argparse.Namespace) -> int:
    unregister_client(args.root, args.pid)
    return 0


def cmd_reload(args: argparse.Namespace) -> int:
    project_dir = require_trusted_project(args.pwd)
    if project_dir is None:
        return 1
    _, runtime_dir = storage_dirs(project_dir)
    (runtime_dir / "force-rebuild").touch()
    spawn_daemon_if_needed(project_dir, runtime_dir)
    return 0


def cmd_log(args: argparse.Namespace) -> int:
    project_dir = require_trusted_project(args.pwd)
    if project_dir is None:
        return 1
    cache_dir, _ = storage_dirs(project_dir)
    log_path = cache_dir / "build.log"
    if not log_path.exists():
        print(f"no build log yet for {project_dir}")
        return 0
    sys.stdout.write(log_path.read_text(encoding="utf-8", errors="replace"))
    return 0


def cmd_daemon(args: argparse.Namespace) -> int:
    project_dir = str(Path(args.project_dir).resolve())
    cache_dir, runtime_dir = storage_dirs(project_dir)
    lock_file = (runtime_dir / "daemon.lock").open("a+", encoding="utf-8")
    try:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return 0

    meta_path = cache_dir / "meta.json"
    apply_fish = cache_dir / "apply.fish"
    meta = read_json(meta_path) or {}
    current_gen = int(meta.get("gen", 0))
    last_attempted_fp: dict[str, str] | None = (
        meta.get("attempted_fingerprint")
        if apply_fish.exists() or meta.get("status") == "failed"
        else None
    )
    stat_cache: dict[str, tuple[int, int, str]] = {}
    project_path = Path(project_dir)
    force_flag = runtime_dir / "force-rebuild"
    empty_polls = 0

    try:
        while True:
            clients = live_clients(runtime_dir, prune=True)
            forced = force_flag.exists()
            if forced:
                force_flag.unlink(missing_ok=True)
            cur_fp = compute_fingerprint(project_path, stat_cache)
            needs_build = (
                forced
                or (not apply_fish.exists() and meta.get("status") != "failed")
                or (cur_fp != last_attempted_fp)
            )

            if not needs_build:
                if not clients:
                    empty_polls += 1
                    if empty_polls >= 2:
                        return 0
                else:
                    empty_polls = 0
                time.sleep(POLL_INTERVAL_SECONDS)
                continue

            empty_polls = 0
            time.sleep(DEBOUNCE_SECONDS)
            force_flag.unlink(missing_ok=True)
            pre_build_fp = compute_fingerprint(project_path, stat_cache)
            base_env = read_json(runtime_dir / "base-env.json") or clean_host_env(
                os.environ
            )

            write_status_fish(runtime_dir, "building", current_gen)
            notify_clients(live_clients(runtime_dir, prune=True), "3", send_signal=True)

            next_gen = current_gen + 1

            def keepalive() -> None:
                notify_clients(
                    live_clients(runtime_dir, prune=True), "3", send_signal=False
                )

            ok = build_project_env(
                project_path, cache_dir, runtime_dir, base_env, next_gen, keepalive
            )
            clients = live_clients(runtime_dir, prune=True)

            if ok:
                current_gen = next_gen
                post_build_fp = compute_fingerprint(project_path, stat_cache)
                pre_unchanged = all(
                    post_build_fp.get(k) == v for k, v in pre_build_fp.items()
                )
                recorded_fp = post_build_fp if pre_unchanged else pre_build_fp
                last_attempted_fp = recorded_fp
                meta = {
                    "gen": current_gen,
                    "project_dir": project_dir,
                    "status": "ready",
                    "fingerprint": recorded_fp,
                    "attempted_fingerprint": recorded_fp,
                }
                atomic_write(meta_path, json.dumps(meta))
                write_status_fish(runtime_dir, "ready", current_gen)
                notify_clients(clients, "0", send_signal=True)
            else:
                last_attempted_fp = pre_build_fp
                meta = {
                    "gen": current_gen,
                    "project_dir": project_dir,
                    "status": "failed",
                    "fingerprint": meta.get("fingerprint"),
                    "attempted_fingerprint": pre_build_fp,
                }
                atomic_write(meta_path, json.dumps(meta))
                write_status_fish(runtime_dir, "failed", current_gen)
                notify_clients(clients, "2;100", send_signal=True)
    finally:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_UN)
        lock_file.close()


def main() -> int:
    parser = argparse.ArgumentParser(prog="devenv-async")
    sub = parser.add_subparsers(dest="command", required=True)

    p_hook = sub.add_parser("hook")
    p_hook.add_argument("shell")

    p_act = sub.add_parser("activate")
    p_act.add_argument("--pid", type=int, required=True)
    p_act.add_argument("--pwd", required=True)
    p_act.add_argument("--prev-root", default="")
    p_act.add_argument("--untrusted-pwd", default="")
    p_act.add_argument("--tty", default="")
    p_act.add_argument("--osc9-4", type=int, default=0)

    p_unreg = sub.add_parser("unregister")
    p_unreg.add_argument("--pid", type=int, required=True)
    p_unreg.add_argument("--root", default="")

    p_reload = sub.add_parser("reload")
    p_reload.add_argument("--pwd", required=True)

    p_log = sub.add_parser("log")
    p_log.add_argument("--pwd", required=True)

    p_daemon = sub.add_parser("daemon")
    p_daemon.add_argument("--project-dir", required=True)

    args = parser.parse_args()
    if args.command == "hook":
        return cmd_hook(args.shell)
    if args.command == "activate":
        return cmd_activate(args)
    if args.command == "unregister":
        return cmd_unregister(args)
    if args.command == "reload":
        return cmd_reload(args)
    if args.command == "log":
        return cmd_log(args)
    if args.command == "daemon":
        return cmd_daemon(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
