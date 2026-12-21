#!/usr/bin/env python3
from __future__ import annotations

import json
import subprocess
import sys
import threading
import time
from typing import Any

MAX_STAGES = 6
RECONNECT_DELAY_SECONDS = 1.0
VALID_ACTIONS = frozenset({"focus", "pull", "close"})

APP_LABELS = {
    "com.mitchellh.ghostty": "Ghostty",
    "dev.zed.Zed": "Zed",
    "org.gnome.Nautilus": "Files",
    "chromium-browser": "Chromium",
    "zen-beta": "Zen",
    "zen": "Zen",
    "codium": "VSCodium",
    "VSCodium": "VSCodium",
    "code": "VS Code",
    "antigravity": "Antigravity",
    "Bitwarden": "Bitwarden",
    "QQ": "QQ",
    "wechat": "WeChat",
    "wemeet": "Wemeet",
    "com.alibabainc.dingtalk": "DingTalk",
    "winboat": "WinBoat",
    "steam": "Steam",
}


def humanize_app_id(app_id: str) -> str:
    if app_id in APP_LABELS:
        return APP_LABELS[app_id]
    cleaned = app_id.strip()
    if not cleaned:
        return "App"
    segment = cleaned.rsplit(".", 1)[-1].replace("-", " ").replace("_", " ").strip()
    return segment[:1].upper() + segment[1:] if segment else "App"


def focus_timestamp(window: dict[str, Any]) -> tuple[int, int]:
    stamp = window.get("focus_timestamp")
    if isinstance(stamp, dict):
        secs = stamp.get("secs")
        nanos = stamp.get("nanos")
        if isinstance(secs, int) and isinstance(nanos, int):
            return (secs, nanos)
    return (0, 0)


def scrolling_column(window: dict[str, Any]) -> int | None:
    layout = window.get("layout")
    if not isinstance(layout, dict):
        return None
    pos = layout.get("pos_in_scrolling_layout")
    if isinstance(pos, list) and len(pos) == 2 and isinstance(pos[0], int):
        return pos[0]
    return None


def workspace_reference(workspace: dict[str, Any]) -> str | None:
    name = workspace.get("name")
    if isinstance(name, str) and name:
        return name
    idx = workspace.get("idx")
    if isinstance(idx, int):
        return str(idx)
    return None


class StageTracker:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._workspaces: dict[int, dict[str, Any]] = {}
        self._windows: dict[int, dict[str, Any]] = {}
        self._window_mru: dict[int, int] = {}
        self._mru_seq = 0
        self._last_emitted = ""

    def _mark_focused(self, window_id: int | None) -> None:
        for wid, window in self._windows.items():
            window["is_focused"] = wid == window_id
        if window_id is not None:
            self._mru_seq += 1
            self._window_mru[window_id] = self._mru_seq

    def _focused_workspace(self) -> dict[str, Any] | None:
        for ws in self._workspaces.values():
            if ws.get("is_focused"):
                return ws
        for ws in self._workspaces.values():
            if ws.get("is_active"):
                return ws
        return None

    def focused_workspace(self) -> tuple[int, str] | None:
        with self._lock:
            ws = self._focused_workspace()
            if ws is None:
                return None
            ws_id = ws.get("id")
            ref = workspace_reference(ws)
            if isinstance(ws_id, int) and ref is not None:
                return (ws_id, ref)
            return None

    def window_workspace_id(self, window_id: int) -> int | None:
        with self._lock:
            window = self._windows.get(window_id)
            if window is None:
                return None
            ws_id = window.get("workspace_id")
            return ws_id if isinstance(ws_id, int) else None

    def apply_event(self, event: dict[str, Any]) -> bool:
        with self._lock:
            if "WorkspacesChanged" in event:
                items = event["WorkspacesChanged"].get("workspaces", [])
                self._workspaces = {
                    ws["id"]: ws
                    for ws in items
                    if isinstance(ws, dict) and isinstance(ws.get("id"), int)
                }
                return True

            if "WorkspaceActivated" in event:
                payload = event["WorkspaceActivated"]
                target_id = payload.get("id")
                focused = bool(payload.get("focused"))
                target = self._workspaces.get(target_id)
                if target is None:
                    return False
                target_output = target.get("output")
                for ws in self._workspaces.values():
                    if ws.get("output") == target_output:
                        ws["is_active"] = ws["id"] == target_id
                    if focused:
                        ws["is_focused"] = ws["id"] == target_id
                return True

            if "WorkspaceActiveWindowChanged" in event:
                payload = event["WorkspaceActiveWindowChanged"]
                ws = self._workspaces.get(payload.get("workspace_id"))
                if ws is None:
                    return False
                ws["active_window_id"] = payload.get("active_window_id")
                return True

            if "WorkspaceUrgencyChanged" in event:
                payload = event["WorkspaceUrgencyChanged"]
                ws = self._workspaces.get(payload.get("id"))
                if ws is None:
                    return False
                ws["is_urgent"] = bool(payload.get("urgent"))
                return True

            if "WindowsChanged" in event:
                items = event["WindowsChanged"].get("windows", [])
                self._windows = {
                    win["id"]: win
                    for win in items
                    if isinstance(win, dict) and isinstance(win.get("id"), int)
                }
                live_ids = set(self._windows)
                self._window_mru = {
                    wid: seq for wid, seq in self._window_mru.items() if wid in live_ids
                }
                for wid, win in self._windows.items():
                    if win.get("is_focused"):
                        self._mru_seq += 1
                        self._window_mru[wid] = self._mru_seq
                return True

            if "WindowOpenedOrChanged" in event:
                win = event["WindowOpenedOrChanged"].get("window")
                if not isinstance(win, dict) or not isinstance(win.get("id"), int):
                    return False
                wid = win["id"]
                self._windows[wid] = win
                if win.get("is_focused"):
                    self._mark_focused(wid)
                return True

            if "WindowClosed" in event:
                wid = event["WindowClosed"].get("id")
                if isinstance(wid, int):
                    self._windows.pop(wid, None)
                    self._window_mru.pop(wid, None)
                    return True
                return False

            if "WindowFocusChanged" in event:
                wid = event["WindowFocusChanged"].get("id")
                self._mark_focused(wid if isinstance(wid, int) else None)
                return True

            if "WindowLayoutsChanged" in event:
                changes = event["WindowLayoutsChanged"].get("changes", [])
                changed = False
                for entry in changes:
                    if isinstance(entry, list) and len(entry) == 2:
                        wid, layout = entry
                        win = self._windows.get(wid)
                        if win is not None and isinstance(layout, dict):
                            win["layout"] = layout
                            changed = True
                return changed

            if "WindowUrgencyChanged" in event:
                payload = event["WindowUrgencyChanged"]
                win = self._windows.get(payload.get("id"))
                if win is None:
                    return False
                win["is_urgent"] = bool(payload.get("urgent"))
                return True

            return False

    def _window_rank(self, window: dict[str, Any]) -> tuple[int, tuple[int, int], int]:
        wid = int(window["id"])
        return (self._window_mru.get(wid, 0), focus_timestamp(window), wid)

    def emit_if_changed(self) -> None:
        with self._lock:
            focused_ws = self._focused_workspace()
            if focused_ws is None:
                payload: dict[str, Any] = {"stages": []}
            else:
                focused_output = focused_ws.get("output")
                active_ws_id = int(focused_ws["id"])
                ws_on_output = {
                    wid: ws
                    for wid, ws in self._workspaces.items()
                    if ws.get("output") == focused_output
                }

                active_window_id: int | None = None
                for win in self._windows.values():
                    if win.get("workspace_id") == active_ws_id and win.get(
                        "is_focused"
                    ):
                        active_window_id = int(win["id"])
                        break
                if active_window_id is None:
                    candidate = focused_ws.get("active_window_id")
                    if isinstance(candidate, int):
                        active_window_id = candidate

                active_col: int | None = None
                if active_window_id is not None and active_window_id in self._windows:
                    active_win = self._windows[active_window_id]
                    if not active_win.get("is_floating"):
                        active_col = scrolling_column(active_win)

                groups: dict[tuple[str, int, int], list[dict[str, Any]]] = {}
                for win in self._windows.values():
                    ws_id = win.get("workspace_id")
                    if not isinstance(ws_id, int) or ws_id not in ws_on_output:
                        continue
                    wid = int(win["id"])
                    if ws_id == active_ws_id:
                        if wid == active_window_id:
                            continue
                        col = None if win.get("is_floating") else scrolling_column(win)
                        if col is not None and col == active_col:
                            continue
                        key = (
                            ("col", ws_id, col)
                            if col is not None
                            else ("win", ws_id, wid)
                        )
                    else:
                        # Group background workspaces into one macOS-style stage card each
                        key = ("ws", ws_id, 0)
                    groups.setdefault(key, []).append(win)

                stages_with_rank: list[
                    tuple[tuple[int, tuple[int, int], int], dict[str, Any]]
                ] = []
                for group in groups.values():
                    primary = max(group, key=self._window_rank)
                    ws_id = int(primary["workspace_id"])
                    ws = ws_on_output[ws_id]
                    raw_app_id = primary.get("app_id")
                    app_id = raw_app_id if isinstance(raw_app_id, str) else ""
                    app_label = humanize_app_id(app_id)
                    raw_title = primary.get("title")
                    title = (
                        raw_title.strip() if isinstance(raw_title, str) else ""
                    ) or app_label
                    stage = {
                        "windowId": int(primary["id"]),
                        "appId": app_id,
                        "appLabel": app_label,
                        "title": title,
                        "count": len(group),
                        "workspace": workspace_reference(ws) or "",
                        "sameWorkspace": ws_id == active_ws_id,
                        "urgent": any(bool(w.get("is_urgent")) for w in group),
                    }
                    stages_with_rank.append((self._window_rank(primary), stage))

                stages_with_rank.sort(key=lambda item: item[0], reverse=True)
                payload = {
                    "stages": [stage for _, stage in stages_with_rank[:MAX_STAGES]],
                }

            encoded = json.dumps(payload, separators=(",", ":"), ensure_ascii=False)
            if encoded == self._last_emitted:
                return
            self._last_emitted = encoded

        sys.stdout.write(encoded + "\n")
        sys.stdout.flush()


def send_niri_action(args: list[str]) -> None:
    try:
        subprocess.run(
            ["niri", "msg", "action", *args],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError as exc:
        sys.stderr.write(f"niri-stage-bridge: failed to run niri msg action: {exc}\n")
        sys.stderr.flush()


def command_loop(tracker: StageTracker) -> None:
    for raw_line in sys.stdin:
        parts = raw_line.strip().split()
        if len(parts) != 2:
            continue
        action, raw_id = parts
        if action not in VALID_ACTIONS or not (raw_id.isascii() and raw_id.isdigit()):
            continue
        win_id = int(raw_id)
        if action == "focus":
            send_niri_action(["focus-window", "--id", str(win_id)])
        elif action == "close":
            send_niri_action(["close-window", "--id", str(win_id)])
        elif action == "pull":
            target = tracker.focused_workspace()
            if target is None:
                continue
            target_ws_id, target_ref = target
            if tracker.window_workspace_id(win_id) == target_ws_id:
                send_niri_action(["focus-window", "--id", str(win_id)])
            else:
                send_niri_action(
                    [
                        "move-window-to-workspace",
                        "--window-id",
                        str(win_id),
                        "--focus",
                        "false",
                        "--",
                        target_ref,
                    ]
                )


def main() -> int:
    tracker = StageTracker()
    cmd_thread = threading.Thread(target=command_loop, args=(tracker,), daemon=True)
    cmd_thread.start()

    while True:
        try:
            proc = subprocess.Popen(
                ["niri", "msg", "--json", "event-stream"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
        except OSError:
            time.sleep(RECONNECT_DELAY_SECONDS)
            continue

        assert proc.stdout is not None
        try:
            for line in proc.stdout:
                line = line.strip()
                if not line:
                    continue
                try:
                    event = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if isinstance(event, dict) and tracker.apply_event(event):
                    tracker.emit_if_changed()
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()

        time.sleep(RECONNECT_DELAY_SECONDS)


if __name__ == "__main__":
    raise SystemExit(main())
