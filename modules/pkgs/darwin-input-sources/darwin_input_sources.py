from __future__ import annotations

import argparse
import ctypes
import functools
import json
import os
import subprocess
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

_UTF8 = 0x08000100
_CHILD_TIMEOUT_SECONDS = 15.0
_ENABLE_TIMEOUT_SECONDS = 30.0
_DISABLE_TIMEOUT_SECONDS = 15.0
_SELECT_TIMEOUT_SECONDS = 5.0
_POLL_INTERVAL_SECONDS = 0.25
_SELECT_POLL_INTERVAL_SECONDS = 0.2
_TYPE_IM_PARENT = "TISTypeKeyboardInputMethodModeEnabled"
_TYPE_IM_MODE = "TISTypeKeyboardInputMode"


@dataclass(frozen=True)
class _Frameworks:
    cf: ctypes.CDLL
    carbon: ctypes.CDLL
    key_source_id: int
    key_bundle_id: int
    key_source_type: int
    key_select_capable: int


@dataclass(frozen=True)
class VisibleSource:
    source_id: str
    bundle_id: str
    source_type: str
    selectable: bool


@dataclass(frozen=True)
class Snapshot:
    sources: list[VisibleSource]
    current: str

    def visible_ids(self) -> set[str]:
        return {src.source_id for src in self.sources}

    def selectable_ids(self) -> list[str]:
        return [src.source_id for src in self.sources if src.selectable]


@functools.cache
def _load_frameworks() -> _Frameworks:
    cf = ctypes.CDLL(
        "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
    )
    carbon = ctypes.CDLL("/System/Library/Frameworks/Carbon.framework/Carbon")
    vp = ctypes.c_void_p

    cf.CFArrayGetCount.argtypes = [vp]
    cf.CFArrayGetCount.restype = ctypes.c_long
    cf.CFArrayGetValueAtIndex.argtypes = [vp, ctypes.c_long]
    cf.CFArrayGetValueAtIndex.restype = vp
    cf.CFGetTypeID.argtypes = [vp]
    cf.CFGetTypeID.restype = ctypes.c_ulong
    cf.CFStringGetTypeID.argtypes = []
    cf.CFStringGetTypeID.restype = ctypes.c_ulong
    cf.CFBooleanGetTypeID.argtypes = []
    cf.CFBooleanGetTypeID.restype = ctypes.c_ulong
    cf.CFStringGetLength.argtypes = [vp]
    cf.CFStringGetLength.restype = ctypes.c_long
    cf.CFStringGetMaximumSizeForEncoding.argtypes = [ctypes.c_long, ctypes.c_uint32]
    cf.CFStringGetMaximumSizeForEncoding.restype = ctypes.c_long
    cf.CFStringGetCString.argtypes = [
        vp,
        ctypes.c_char_p,
        ctypes.c_long,
        ctypes.c_uint32,
    ]
    cf.CFStringGetCString.restype = ctypes.c_bool
    cf.CFBooleanGetValue.argtypes = [vp]
    cf.CFBooleanGetValue.restype = ctypes.c_bool
    cf.CFURLCreateFromFileSystemRepresentation.argtypes = [
        vp,
        ctypes.c_char_p,
        ctypes.c_long,
        ctypes.c_bool,
    ]
    cf.CFURLCreateFromFileSystemRepresentation.restype = vp
    cf.CFRelease.argtypes = [vp]
    cf.CFRelease.restype = None

    carbon.TISRegisterInputSource.argtypes = [vp]
    carbon.TISRegisterInputSource.restype = ctypes.c_int32
    carbon.TISCreateInputSourceList.argtypes = [vp, ctypes.c_bool]
    carbon.TISCreateInputSourceList.restype = vp
    carbon.TISCopyCurrentKeyboardInputSource.argtypes = []
    carbon.TISCopyCurrentKeyboardInputSource.restype = vp
    carbon.TISGetInputSourceProperty.argtypes = [vp, vp]
    carbon.TISGetInputSourceProperty.restype = vp
    carbon.TISEnableInputSource.argtypes = [vp]
    carbon.TISEnableInputSource.restype = ctypes.c_int32
    carbon.TISDisableInputSource.argtypes = [vp]
    carbon.TISDisableInputSource.restype = ctypes.c_int32
    carbon.TISSelectInputSource.argtypes = [vp]
    carbon.TISSelectInputSource.restype = ctypes.c_int32

    key_source_id = ctypes.c_void_p.in_dll(carbon, "kTISPropertyInputSourceID").value
    key_bundle_id = ctypes.c_void_p.in_dll(carbon, "kTISPropertyBundleID").value
    key_source_type = ctypes.c_void_p.in_dll(
        carbon, "kTISPropertyInputSourceType"
    ).value
    key_select_capable = ctypes.c_void_p.in_dll(
        carbon, "kTISPropertyInputSourceIsSelectCapable"
    ).value
    if (
        key_source_id is None
        or key_bundle_id is None
        or key_source_type is None
        or key_select_capable is None
    ):
        raise RuntimeError("Missing required Carbon TIS property keys")

    return _Frameworks(
        cf=cf,
        carbon=carbon,
        key_source_id=key_source_id,
        key_bundle_id=key_bundle_id,
        key_source_type=key_source_type,
        key_select_capable=key_select_capable,
    )


def _read_string_prop(fw: _Frameworks, source: int, key: int) -> str | None:
    ref = fw.carbon.TISGetInputSourceProperty(source, key)
    if not ref or fw.cf.CFGetTypeID(ref) != fw.cf.CFStringGetTypeID():
        return None
    length = fw.cf.CFStringGetLength(ref)
    size = fw.cf.CFStringGetMaximumSizeForEncoding(length, _UTF8) + 1
    buf = ctypes.create_string_buffer(size)
    if not fw.cf.CFStringGetCString(ref, buf, size, _UTF8):
        return None
    return buf.value.decode("utf-8")


def _read_bool_prop(fw: _Frameworks, source: int, key: int) -> bool:
    ref = fw.carbon.TISGetInputSourceProperty(source, key)
    if not ref or fw.cf.CFGetTypeID(ref) != fw.cf.CFBooleanGetTypeID():
        return False
    return bool(fw.cf.CFBooleanGetValue(ref))


def _cmd_snapshot() -> int:
    fw = _load_frameworks()
    sources: list[dict[str, str | bool]] = []
    # Consult the visible list rather than kTISPropertyInputSourceIsEnabled, which misreports default-state bundles
    arr = fw.carbon.TISCreateInputSourceList(None, False)
    if arr:
        try:
            count = fw.cf.CFArrayGetCount(arr)
            for idx in range(count):
                src = fw.cf.CFArrayGetValueAtIndex(arr, idx)
                sid = _read_string_prop(fw, src, fw.key_source_id)
                if not sid:
                    continue
                sources.append(
                    {
                        "id": sid,
                        "bundle": _read_string_prop(fw, src, fw.key_bundle_id) or "",
                        "type": _read_string_prop(fw, src, fw.key_source_type) or "",
                        "selectable": _read_bool_prop(fw, src, fw.key_select_capable),
                    }
                )
        finally:
            fw.cf.CFRelease(arr)

    current = ""
    current_src = fw.carbon.TISCopyCurrentKeyboardInputSource()
    if current_src:
        try:
            current = _read_string_prop(fw, current_src, fw.key_source_id) or ""
        finally:
            fw.cf.CFRelease(current_src)

    print(json.dumps({"sources": sources, "current": current}))
    return 0


def _cmd_register(bundle_path: str) -> int:
    fw = _load_frameworks()
    raw_path = os.fsencode(bundle_path)
    url = fw.cf.CFURLCreateFromFileSystemRepresentation(
        None, raw_path, len(raw_path), True
    )
    if not url:
        print(f"error: failed to build CFURL for {bundle_path}", file=sys.stderr)
        return 1
    try:
        status = int(fw.carbon.TISRegisterInputSource(url))
    finally:
        fw.cf.CFRelease(url)
    if status != 0:
        print(
            f"error: TISRegisterInputSource({bundle_path}) failed with OSStatus {status}",
            file=sys.stderr,
        )
        return 1
    return 0


def _cmd_act(action: str, source_id: str) -> int:
    fw = _load_frameworks()
    arr = fw.carbon.TISCreateInputSourceList(None, True)
    if not arr:
        print("error: TISCreateInputSourceList returned null", file=sys.stderr)
        return 1
    try:
        target = None
        count = fw.cf.CFArrayGetCount(arr)
        for idx in range(count):
            src = fw.cf.CFArrayGetValueAtIndex(arr, idx)
            if _read_string_prop(fw, src, fw.key_source_id) == source_id:
                target = src
                break
        if target is None:
            if action == "disable":
                return 0
            print(f"error: input source not installed: {source_id}", file=sys.stderr)
            return 1
        fn = {
            "enable": fw.carbon.TISEnableInputSource,
            "disable": fw.carbon.TISDisableInputSource,
            "select": fw.carbon.TISSelectInputSource,
        }[action]
        status = int(fn(target))
    finally:
        fw.cf.CFRelease(arr)
    if status != 0:
        print(
            f"error: {action} {source_id} failed with OSStatus {status}",
            file=sys.stderr,
        )
        return 1
    return 0


def _run_child(
    *args: str, timeout: float = _CHILD_TIMEOUT_SECONDS
) -> subprocess.CompletedProcess[str]:
    # Carbon caches TIS state per process, so isolate each snapshot and mutation in a fresh child
    return subprocess.run(
        [sys.executable, str(Path(__file__).resolve()), *args],
        check=False,
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def _require_child(
    *args: str, deadline: float | None = None
) -> subprocess.CompletedProcess[str]:
    timeout = _CHILD_TIMEOUT_SECONDS
    if deadline is not None:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError(f"timed out before running {' '.join(args)}")
        timeout = min(timeout, remaining)
    result = _run_child(*args, timeout=timeout)
    if result.returncode != 0:
        detail = result.stderr.strip() or f"exit status {result.returncode}"
        raise RuntimeError(f"{' '.join(args)} failed: {detail}")
    return result


def read_snapshot(*, deadline: float | None = None) -> Snapshot:
    result = _require_child("_snapshot", deadline=deadline)
    data = json.loads(result.stdout)
    if (
        not isinstance(data, dict)
        or not isinstance(data.get("sources"), list)
        or not isinstance(data.get("current"), str)
    ):
        raise TypeError(f"Unexpected snapshot payload: {result.stdout!r}")
    sources: list[VisibleSource] = []
    for item in data["sources"]:
        if (
            not isinstance(item, dict)
            or not isinstance(item.get("id"), str)
            or not isinstance(item.get("bundle"), str)
            or not isinstance(item.get("type"), str)
            or not isinstance(item.get("selectable"), bool)
        ):
            raise TypeError(f"Unexpected snapshot source entry: {item!r}")
        sources.append(
            VisibleSource(
                source_id=item["id"],
                bundle_id=item["bundle"],
                source_type=item["type"],
                selectable=item["selectable"],
            )
        )
    return Snapshot(sources=sources, current=data["current"])


def _pick_replacement(
    snap: Snapshot, enabled: list[str], disabled_set: set[str]
) -> str | None:
    selectable = snap.selectable_ids()
    selectable_set = set(selectable)
    for sid in enabled:
        if sid in selectable_set and sid not in disabled_set:
            return sid
    if "com.apple.keylayout.ABC" in selectable_set and (
        "com.apple.keylayout.ABC" not in disabled_set
    ):
        return "com.apple.keylayout.ABC"
    for sid in selectable:
        if sid not in disabled_set:
            return sid
    return None


def _plan_disables(
    snap: Snapshot, disabled: list[str]
) -> tuple[set[str], list[tuple[str, set[str]]]]:
    # HIToolbox ignores TISDisableInputSource on a parent IME's last active mode, requiring parent disable instead
    requested = set(disabled)
    by_id = {src.source_id: src for src in snap.sources}
    modes_by_bundle: dict[str, list[str]] = {}
    for src in snap.sources:
        if src.source_type == _TYPE_IM_MODE and src.bundle_id:
            modes_by_bundle.setdefault(src.bundle_id, []).append(src.source_id)

    steps: list[tuple[str, set[str]]] = []
    whole_bundles: set[str] = set()
    for src in snap.sources:
        if src.source_type != _TYPE_IM_PARENT:
            continue
        modes = modes_by_bundle.get(src.bundle_id, [])
        if src.source_id not in requested and not (
            modes and all(mode in requested for mode in modes)
        ):
            continue
        if src.bundle_id:
            whole_bundles.add(src.bundle_id)
        expected_gone = {src.source_id} | {
            item.source_id
            for item in snap.sources
            if src.bundle_id
            and item.bundle_id == src.bundle_id
            and item.source_type in (_TYPE_IM_PARENT, _TYPE_IM_MODE)
        }
        steps.append((src.source_id, expected_gone))

    for sid in dict.fromkeys(disabled):
        src = by_id.get(sid)
        if src is None:
            continue
        if (
            src.bundle_id
            and src.bundle_id in whole_bundles
            and src.source_type in (_TYPE_IM_PARENT, _TYPE_IM_MODE)
        ):
            continue
        steps.append((sid, {sid}))

    doomed_ids = {gid for _, gone in steps for gid in gone}
    return doomed_ids, steps


def _wait_for_snapshot(
    initial: Snapshot,
    predicate: Callable[[Snapshot], bool],
    deadline: float,
    interval_seconds: float,
) -> tuple[bool, Snapshot]:
    last_snap = initial
    while True:
        if deadline - time.monotonic() <= 0:
            return False, last_snap
        try:
            snap = read_snapshot(deadline=deadline)
        except (TimeoutError, subprocess.TimeoutExpired):
            return False, last_snap
        last_snap = snap
        if predicate(snap):
            return True, snap
        sleep_seconds = min(interval_seconds, max(deadline - time.monotonic(), 0.0))
        if sleep_seconds <= 0:
            return False, last_snap
        time.sleep(sleep_seconds)


def apply(register: list[str], enabled: list[str], disabled: list[str]) -> int:
    snap = read_snapshot()
    visible = snap.visible_ids()

    if any(sid not in visible for sid in enabled):
        for bundle_path in register:
            if Path(bundle_path).is_dir():
                _require_child("_register", bundle_path)
            else:
                print(
                    f"warning: input method bundle not found, skipping registration: {bundle_path}",
                    file=sys.stderr,
                )

        enable_deadline = time.monotonic() + _ENABLE_TIMEOUT_SECONDS
        for sid in enabled:
            if sid in snap.visible_ids():
                continue
            _require_child("_act", "enable", sid, deadline=enable_deadline)
            # Wait for each enabled source before enabling dependent child modes
            ok, snap = _wait_for_snapshot(
                snap,
                lambda state, target=sid: target in state.visible_ids(),
                enable_deadline,
                _POLL_INTERVAL_SECONDS,
            )
            if not ok:
                print(
                    f"error: timed out waiting for input source to become enabled: {sid}",
                    file=sys.stderr,
                )
                return 1

    doomed_ids, disable_steps = _plan_disables(snap, disabled)
    if snap.current in doomed_ids:
        replacement = _pick_replacement(snap, enabled, doomed_ids)
        if replacement is None:
            print(
                f"error: no replacement input source available before disabling {snap.current}",
                file=sys.stderr,
            )
            return 1
        select_deadline = time.monotonic() + _SELECT_TIMEOUT_SECONDS
        _require_child("_act", "select", replacement, deadline=select_deadline)
        ok, snap = _wait_for_snapshot(
            snap,
            lambda state: state.current not in doomed_ids,
            select_deadline,
            _SELECT_POLL_INTERVAL_SECONDS,
        )
        if not ok:
            print(
                f"error: timed out waiting to switch away from {snap.current} to {replacement}",
                file=sys.stderr,
            )
            return 1

    if disable_steps:
        disable_deadline = time.monotonic() + _DISABLE_TIMEOUT_SECONDS
        for target_id, expected_gone in disable_steps:
            current_visible = snap.visible_ids()
            if not (expected_gone & current_visible):
                continue
            if target_id in current_visible:
                _require_child("_act", "disable", target_id, deadline=disable_deadline)
            ok, snap = _wait_for_snapshot(
                snap,
                lambda state, gone=expected_gone: not (gone & state.visible_ids()),
                disable_deadline,
                _POLL_INTERVAL_SECONDS,
            )
            if not ok:
                still_visible = ", ".join(sorted(expected_gone & snap.visible_ids()))
                print(
                    f"error: timed out waiting for input source to be disabled: {still_visible}",
                    file=sys.stderr,
                )
                return 1

    return 0


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="darwin-input-sources")
    subparsers = parser.add_subparsers(dest="command", required=True)

    apply_parser = subparsers.add_parser("apply")
    apply_parser.add_argument("--register", action="append", default=[])
    apply_parser.add_argument("--enable", action="append", default=[])
    apply_parser.add_argument("--disable", action="append", default=[])

    subparsers.add_parser("_snapshot")

    register_parser = subparsers.add_parser("_register")
    register_parser.add_argument("bundle_path")

    act_parser = subparsers.add_parser("_act")
    act_parser.add_argument("action", choices=("enable", "disable", "select"))
    act_parser.add_argument("source_id")

    return parser


def main(argv: list[str] | None = None) -> int:
    args = _build_parser().parse_args(argv)
    if args.command == "_snapshot":
        return _cmd_snapshot()
    if args.command == "_register":
        return _cmd_register(args.bundle_path)
    if args.command == "_act":
        return _cmd_act(args.action, args.source_id)
    try:
        return apply(args.register, args.enable, args.disable)
    except (
        RuntimeError,
        TypeError,
        TimeoutError,
        subprocess.TimeoutExpired,
        json.JSONDecodeError,
    ) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
