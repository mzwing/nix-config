"""Synchronize Nix-locked extensions and mutable preferences into Yab."""

from __future__ import annotations

import argparse
import base64
import fcntl
import hashlib
import io
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid
import zipfile
from contextlib import ExitStack
from pathlib import Path
from typing import Any

LOCK_EXIT_CODE = 20
CRX_MAGIC = b"Cr24"
EXT_ID_RE = re.compile(r"^[a-p]{32}$")
MSG_PLACEHOLDER_RE = re.compile(r"__MSG_([A-Za-z0-9_@]+)__")
PRESERVED_EXTENSION_ENTRIES = frozenset({"Faces", "Sign-Ins", "installed.json"})

# Matches Yab's ExtensionShims.yabAnswered + ChromiumInstallWords.chromeOnly
# so neither engine prompts on install or update for declared permissions
YAB_ANSWERED_PERMS = frozenset(
    {
        "clipboardRead",
        "userScripts",
        "history",
        "bookmarks",
        "downloads",
        "privacy",
        "browsingData",
        "management",
        "notifications",
        "sessions",
        "topSites",
        "readingList",
        "pageCapture",
        "proxy",
        "geolocation",
    }
)
CHROME_ONLY_WARNED_PERMS = frozenset(
    {
        "desktopCapture",
        "tabCapture",
        "contentSettings",
        "debugger",
    }
)


def _read_varint(buf: bytes, offset: int) -> tuple[int, int]:
    value = 0
    shift = 0
    while offset < len(buf):
        byte = buf[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if not (byte & 0x80):
            return value, offset
        shift += 7
    raise ValueError("truncated protobuf varint")


def _parse_protobuf_fields(buf: bytes) -> list[tuple[int, bytes]]:
    fields: list[tuple[int, bytes]] = []
    offset = 0
    while offset < len(buf):
        tag, offset = _read_varint(buf, offset)
        field_num = tag >> 3
        wire_type = tag & 0x07
        if wire_type == 0:
            _, offset = _read_varint(buf, offset)
        elif wire_type == 1:
            offset += 8
        elif wire_type == 2:
            length, offset = _read_varint(buf, offset)
            end = offset + length
            if end > len(buf):
                raise ValueError("truncated protobuf length-delimited field")
            fields.append((field_num, buf[offset:end]))
            offset = end
        elif wire_type == 5:
            offset += 4
        else:
            raise ValueError(f"unsupported protobuf wire type {wire_type}")
    return fields


def _encode_crx_id(digest_prefix: bytes) -> str:
    return "".join(
        chr(97 + nibble)
        for byte in digest_prefix
        for nibble in (byte >> 4, byte & 0x0F)
    )


def _parse_crx3(crx_bytes: bytes, expected_id: str) -> tuple[bytes, bytes]:
    if len(crx_bytes) <= 12 or crx_bytes[:4] != CRX_MAGIC:
        raise ValueError(f"{expected_id}: invalid CRX header")
    version, header_size = struct.unpack_from("<II", crx_bytes, 4)
    if version != 3 or 12 + header_size > len(crx_bytes):
        raise ValueError(f"{expected_id}: unsupported CRX version or header size")

    header = crx_bytes[12 : 12 + header_size]
    zip_bytes = crx_bytes[12 + header_size :]
    fields = _parse_protobuf_fields(header)

    signed_headers = [val for num, val in fields if num == 10000]
    if not signed_headers:
        raise ValueError(f"{expected_id}: missing CRX3 signed header data")
    signed_fields = _parse_protobuf_fields(signed_headers[0])
    crx_ids = [val for num, val in signed_fields if num == 1]
    if (
        not crx_ids
        or len(crx_ids[0]) != 16
        or _encode_crx_id(crx_ids[0]) != expected_id
    ):
        raise ValueError(f"{expected_id}: CRX3 signed identity mismatch")

    for num, proof_bytes in fields:
        if num != 2:
            continue
        proof_fields = _parse_protobuf_fields(proof_bytes)
        keys = [val for pnum, val in proof_fields if pnum == 1]
        if not keys:
            continue
        pub_key = keys[0]
        if _encode_crx_id(hashlib.sha256(pub_key).digest()[:16]) == expected_id:
            return zip_bytes, pub_key

    raise ValueError(f"{expected_id}: no matching RSA publisher key in CRX3 header")


def _extract_zip(zip_bytes: bytes, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        for info in zf.infolist():
            mode = (info.external_attr >> 16) & 0o170000
            if mode == 0o120000:
                raise ValueError(
                    f"refusing symbolic link in extension archive: {info.filename}"
                )
            rel = Path(info.filename)
            if rel.is_absolute() or ".." in rel.parts:
                raise ValueError(f"unsafe path in extension archive: {info.filename}")
            target = dest / rel
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(info, "r") as src, target.open("wb") as dst:
                shutil.copyfileobj(src, dst)


def _atomic_write_bytes(path: Path, data: bytes, mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(tmp, mode)
        tmp.replace(path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


def _atomic_write_json(path: Path, payload: Any, mode: int = 0o644) -> None:
    encoded = json.dumps(payload, ensure_ascii=False, sort_keys=True)
    _atomic_write_bytes(path, encoded.encode("utf-8"), mode=mode)


def _replace_dir_from_zip(
    zip_bytes: bytes,
    dest: Path,
    manifest: dict[str, Any] | None = None,
    receipt: str | None = None,
) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=f".staged-{dest.name}-", dir=dest.parent))
    backup: Path | None = None
    try:
        _extract_zip(zip_bytes, staging)
        if manifest is not None:
            _atomic_write_json(staging / "manifest.json", manifest)
        if receipt is not None:
            _atomic_write_bytes(
                staging / ".yab-native-package", receipt.encode("utf-8")
            )
        os.chmod(staging, 0o755)
        if dest.exists():
            backup = dest.parent / f".old-{dest.name}-{uuid.uuid4().hex}"
            dest.replace(backup)
        staging.replace(dest)
        if backup is not None:
            shutil.rmtree(backup, ignore_errors=True)
    except BaseException:
        if backup is not None and backup.exists() and not dest.exists():
            backup.replace(dest)
        shutil.rmtree(staging, ignore_errors=True)
        raise


def _resolve_display_name(
    ext_id: str,
    manifest: dict[str, Any],
    zip_bytes: bytes,
    old_entry: dict[str, Any] | None,
) -> str:
    raw_name = str(manifest.get("name") or ext_id)
    if "__MSG_" not in raw_name:
        return raw_name
    if old_entry is not None:
        old_name = old_entry.get("name")
        if isinstance(old_name, str) and old_name and "__MSG_" not in old_name:
            return old_name

    candidates: list[str] = []
    default_locale = manifest.get("default_locale")
    if isinstance(default_locale, str) and default_locale:
        candidates.extend([default_locale, default_locale.replace("-", "_")])
    candidates.extend(["en", "en_US", "en_GB"])

    messages: dict[str, str] = {}
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        names = set(zf.namelist())
        chosen_path: str | None = None
        for loc in candidates:
            probe = f"_locales/{loc}/messages.json"
            if probe in names:
                chosen_path = probe
                break
        if chosen_path is None:
            locale_files = sorted(
                n
                for n in names
                if n.startswith("_locales/") and n.endswith("/messages.json")
            )
            if locale_files:
                chosen_path = locale_files[0]
        if chosen_path is not None:
            parsed = json.loads(zf.read(chosen_path).decode("utf-8-sig"))
            if isinstance(parsed, dict):
                messages = {
                    k.lower(): str(v["message"])
                    for k, v in parsed.items()
                    if isinstance(v, dict) and "message" in v
                }

    resolved = MSG_PLACEHOLDER_RE.sub(
        lambda m: messages.get(m.group(1).lower(), m.group(0)), raw_name
    )
    return resolved if "__MSG_" not in resolved else ext_id


def _compute_grants(
    manifest: dict[str, Any], old_entry: dict[str, Any] | None, version: str
) -> list[str]:
    grants: set[str] = set()
    for perm in manifest.get("permissions") or []:
        if not isinstance(perm, str):
            continue
        if "://" in perm or perm == "<all_urls>":
            grants.add(f"site:{perm}")
        else:
            grants.add(perm)
            if perm in YAB_ANSWERED_PERMS:
                grants.add(f"yab:{perm}")
            if perm in CHROME_ONLY_WARNED_PERMS:
                grants.add(f"permission:{perm}")

    for host_pat in manifest.get("host_permissions") or []:
        if isinstance(host_pat, str):
            grants.add(f"site:{host_pat}")

    for script in manifest.get("content_scripts") or []:
        if isinstance(script, dict):
            for match in script.get("matches") or []:
                if isinstance(match, str):
                    grants.add(f"site:{match}")

    if old_entry is not None and str(old_entry.get("version") or "") == version:
        for old_perm in old_entry.get("permissions") or []:
            if isinstance(old_perm, str) and not old_perm.startswith("fast:"):
                grants.add(old_perm)

    return sorted(grants)


def _stage_extension(
    ext_id: str,
    crx_path: Path,
    yab_dir: Path,
    old_entry: dict[str, Any] | None,
) -> tuple[dict[str, Any], str]:
    crx_bytes = crx_path.read_bytes()
    zip_bytes, pub_key = _parse_crx3(crx_bytes, ext_id)
    digest = hashlib.sha256(crx_bytes).hexdigest()

    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        manifest = json.loads(zf.read("manifest.json").decode("utf-8-sig"))
    if not isinstance(manifest, dict):
        raise TypeError(f"{ext_id}: manifest.json is not a JSON object")

    pkg_parent = yab_dir / "ChromiumPackages" / ext_id
    pkg_parent.mkdir(parents=True, exist_ok=True)
    os.chmod(pkg_parent, 0o700)

    crx_dest = pkg_parent / f"{digest}.crx"
    pkg_dest = pkg_parent / digest
    receipt_file = pkg_dest / ".yab-native-package"
    package_ready = (
        receipt_file.is_file()
        and receipt_file.read_text(encoding="utf-8") == digest
        and crx_dest.is_file()
    )
    if not package_ready:
        _atomic_write_bytes(crx_dest, crx_bytes)
        native_manifest = dict(manifest)
        native_manifest["key"] = base64.b64encode(pub_key).decode("ascii")
        _replace_dir_from_zip(
            zip_bytes, pkg_dest, manifest=native_manifest, receipt=digest
        )

    for sibling in pkg_parent.iterdir():
        if sibling.name in {digest, f"{digest}.crx"}:
            continue
        if sibling.is_dir() and not sibling.is_symlink():
            shutil.rmtree(sibling)
        else:
            sibling.unlink(missing_ok=True)

    version = str(manifest.get("version") or "")
    ext_dest = yab_dir / "Extensions" / ext_id
    ext_manifest_file = ext_dest / "manifest.json"
    current_version: str | None = None
    if ext_manifest_file.is_file():
        try:
            current_version = str(
                json.loads(ext_manifest_file.read_text(encoding="utf-8-sig")).get(
                    "version"
                )
                or ""
            )
        except (OSError, ValueError):
            current_version = None
    if current_version != version:
        _replace_dir_from_zip(zip_bytes, ext_dest)

    display_name = _resolve_display_name(ext_id, manifest, zip_bytes, old_entry)
    return manifest, display_name


def _read_installed_map(installed_file: Path) -> dict[str, dict[str, Any]]:
    if not installed_file.is_file():
        return {}
    try:
        parsed = json.loads(installed_file.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(parsed, list):
        return {}
    return {
        str(row["id"]): row
        for row in parsed
        if isinstance(row, dict) and isinstance(row.get("id"), str)
    }


def _remove_entry(path: Path) -> None:
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    else:
        path.unlink(missing_ok=True)


def _prune_unlisted(yab_dir: Path, declared_ids: set[str], old_ids: set[str]) -> None:
    removed_ids = old_ids - declared_ids
    ext_root = yab_dir / "Extensions"
    if ext_root.is_dir():
        for item in ext_root.iterdir():
            if item.name in PRESERVED_EXTENSION_ENTRIES or item.name in declared_ids:
                continue
            if EXT_ID_RE.match(item.name):
                removed_ids.add(item.name)
            _remove_entry(item)

    pkg_root = yab_dir / "ChromiumPackages"
    if pkg_root.is_dir():
        for item in pkg_root.iterdir():
            if item.name == "Unpacked" and item.is_dir():
                for unpacked in item.iterdir():
                    if unpacked.name not in declared_ids:
                        _remove_entry(unpacked)
                continue
            if item.name not in declared_ids:
                if EXT_ID_RE.match(item.name):
                    removed_ids.add(item.name)
                _remove_entry(item)

    cef_root = yab_dir / "Chromium"
    if cef_root.is_dir():
        for space_dir in cef_root.iterdir():
            cef_exts = space_dir / "Extensions"
            if not cef_exts.is_dir():
                continue
            for ext_dir in cef_exts.iterdir():
                if EXT_ID_RE.match(ext_dir.name) and ext_dir.name not in declared_ids:
                    removed_ids.add(ext_dir.name)

    # Seed removed IDs into ChromiumImports joined sets so Yab's next converge pass drops them from CEF
    imports_root = yab_dir / "ChromiumImports"
    if removed_ids and imports_root.is_dir():
        for import_file in imports_root.glob("*.json"):
            if not import_file.is_file():
                continue
            try:
                data = json.loads(import_file.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            if not isinstance(data, dict) or not isinstance(data.get("joined"), list):
                continue
            joined = {str(x) for x in data["joined"]}
            updated = sorted(joined | removed_ids)
            if updated != data["joined"]:
                data["joined"] = updated
                _atomic_write_json(import_file, data, mode=0o600)


def _defaults_write(bundle_id: str, key: str, *args: str) -> None:
    subprocess.run(["/usr/bin/defaults", "write", bundle_id, key, *args], check=True)


def _read_domain_plist(bundle_id: str) -> dict[str, Any]:
    raw = subprocess.run(
        ["/usr/bin/defaults", "export", bundle_id, "-"],
        capture_output=True,
        check=True,
    ).stdout
    parsed = plistlib.loads(raw) if raw else {}
    if not isinstance(parsed, dict):
        raise TypeError(
            f"unexpected plist root for {bundle_id}: {type(parsed).__name__}"
        )
    return parsed


def _preference_args(key: str, val: Any) -> list[str]:
    if isinstance(val, bool):
        return ["-bool", "true" if val else "false"]
    if isinstance(val, int):
        return ["-int", str(val)]
    if isinstance(val, float):
        return ["-float", repr(val)]
    if isinstance(val, str):
        return ["-string", val]
    if isinstance(val, list):
        return ["-array", *val]
    raise TypeError(
        f"unsupported mutable preference type for {key}: {type(val).__name__}"
    )


def _apply_mutable_preferences(bundle_id: str, prefs: dict[str, Any]) -> None:
    disabled = prefs.get("sync.disabledCategories")
    if isinstance(disabled, list):
        old_disabled = _read_domain_plist(bundle_id).get("sync.disabledCategories")
        if isinstance(old_disabled, list) and (
            {str(x) for x in old_disabled} - set(disabled)
        ):
            # Reset journal cursor on launch so re-enabled categories replay missed records
            _defaults_write(bundle_id, "sync.categoryReplay", "-bool", "true")
    for key, val in prefs.items():
        _defaults_write(bundle_id, key, *_preference_args(key, val))


def _read_json_file(path: Path, default: Any) -> Any:
    if not path.is_file() or path.is_symlink():
        return default
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def _write_regular_json(path: Path, payload: Any, mode: int = 0o600) -> None:
    if path.is_symlink():
        path.unlink()
    _atomic_write_json(path, payload, mode=mode)


def _strip_plist_array_items(
    plist: dict[str, Any], bundle_id: str, key: str, excluded: set[str]
) -> None:
    existing = plist.get(key)
    if not isinstance(existing, list):
        return
    current = [str(item) for item in existing]
    filtered = [item for item in current if item not in excluded]
    if filtered != current:
        _defaults_write(bundle_id, key, "-array", *filtered)


def _plist_strings(plist: dict[str, Any], key: str) -> list[str]:
    raw = plist.get(key)
    return [str(item) for item in raw] if isinstance(raw, list) else []


def _sync_claude_accounts(
    yab_dir: Path, bundle_id: str, accounts_spec: list[dict[str, Any]]
) -> None:
    plans_root = yab_dir / "plans"
    managed_file = plans_root / ".nix-managed.json"
    if not accounts_spec and not managed_file.exists():
        return

    raw_prev = _read_json_file(managed_file, [])
    prev_managed = {str(x) for x in raw_prev} if isinstance(raw_prev, list) else set()

    if accounts_spec:
        plans_root.mkdir(parents=True, exist_ok=True)
        os.chmod(plans_root, 0o700)

    curr_ids: list[str] = []
    managed_entries: list[dict[str, Any]] = []
    for acct in accounts_spec:
        acct_id = str(acct["id"])
        label = str(acct.get("label") or acct_id)
        home_dir = plans_root / acct_id
        home_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(home_dir, 0o700)

        _write_regular_json(home_dir / "settings.json", acct.get("settings") or {})

        claude_json_path = home_dir / ".claude.json"
        existing_claude = _read_json_file(claude_json_path, {})
        if not isinstance(existing_claude, dict):
            existing_claude = {}
        existing_claude["hasCompletedOnboarding"] = True
        existing_claude["oauthAccount"] = {
            "accountUuid": acct_id,
            "emailAddress": label,
        }
        _write_regular_json(claude_json_path, existing_claude)

        curr_ids.append(acct_id)
        managed_entries.append(
            {
                "id": acct_id,
                "cli": "claude",
                "home": str(home_dir),
                "email": label,
            }
        )

    curr_set = set(curr_ids)
    for stale_id in prev_managed - curr_set:
        shutil.rmtree(plans_root / stale_id, ignore_errors=True)

    if curr_ids:
        _write_regular_json(managed_file, curr_ids)
    else:
        managed_file.unlink(missing_ok=True)

    all_managed = prev_managed | curr_set
    plist = _read_domain_plist(bundle_id)

    raw_accounts = plist.get("plans.accounts")
    user_accounts: list[dict[str, Any]] = []
    if isinstance(raw_accounts, (bytes, str)):
        try:
            decoded = json.loads(raw_accounts)
            if isinstance(decoded, list):
                user_accounts = [
                    entry
                    for entry in decoded
                    if isinstance(entry, dict) and entry.get("id") not in all_managed
                ]
        except ValueError:
            pass
    accounts_bytes = json.dumps(
        managed_entries + user_accounts, ensure_ascii=False, separators=(",", ":")
    ).encode("utf-8")
    # Yab reads plans.accounts with UserDefaults.data(forKey:), which requires plist <data>
    _defaults_write(bundle_id, "plans.accounts", "-data", accounts_bytes.hex())

    kept_order = [
        item for item in _plist_strings(plist, "plans.order") if item not in all_managed
    ]
    if curr_ids and "claude" not in kept_order:
        kept_order.append("claude")
    _defaults_write(bundle_id, "plans.order", "-array", *(curr_ids + kept_order))

    _strip_plist_array_items(plist, bundle_id, "plans.signedOut", all_managed)
    _strip_plist_array_items(plist, bundle_id, "plans.lost", all_managed)

    if curr_ids:
        _defaults_write(bundle_id, "agents.consent-migrated.v1", "-bool", "true")
        _defaults_write(bundle_id, "agents.consent-migrated.v2", "-bool", "true")
        explicit = _plist_strings(plist, "agents.explicit-connections.v1")
        if "claude" not in explicit:
            _defaults_write(
                bundle_id,
                "agents.explicit-connections.v1",
                "-array",
                "claude",
                *explicit,
            )
        _strip_plist_array_items(
            plist, bundle_id, "agents.revoked-connections.v1", {"claude"}
        )


def _acquire_yab_lock(stack: ExitStack, yab_dir: Path) -> bool:
    lock_path = yab_dir / "yab.lock"
    if not lock_path.exists():
        return True
    try:
        lock_fd = os.open(lock_path, os.O_RDWR)
    except FileNotFoundError:
        return True
    stack.callback(os.close, lock_fd)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print(
            "Yab is running, so its extensions and mutable settings were left unchanged; quit it and switch again.",
            file=sys.stderr,
        )
        return False
    return True


def _sync_extensions(yab_dir: Path, spec: dict[str, Any]) -> None:
    extensions_spec: list[dict[str, str]] = spec.get("extensions") or []
    pkg_root = yab_dir / "ChromiumPackages"
    pkg_root.mkdir(parents=True, exist_ok=True)
    os.chmod(pkg_root, 0o700)

    ext_root = yab_dir / "Extensions"
    ext_root.mkdir(parents=True, exist_ok=True)
    os.chmod(ext_root, 0o755)

    installed_file = ext_root / "installed.json"
    old_by_id = _read_installed_map(installed_file)

    pinned_order: list[str] = list(spec.get("pinnedIds") or [])
    pinned_set = set(pinned_order)
    allow_user_scripts = bool(spec.get("autoAllowUserScripts", True))

    entries_by_id: dict[str, dict[str, Any]] = {}
    declared_order: list[str] = []
    for ext in extensions_spec:
        ext_id = ext["id"]
        crx_path = Path(ext["crxPath"])
        old_entry = old_by_id.get(ext_id)
        manifest, display_name = _stage_extension(ext_id, crx_path, yab_dir, old_entry)
        version = str(manifest.get("version") or ext.get("version") or "")
        grants = _compute_grants(manifest, old_entry, version)

        entry: dict[str, Any] = {
            "id": ext_id,
            "name": display_name,
            "version": version,
            "enabled": True,
            "fromStore": True,
            "permissions": grants,
        }
        if ext_id in pinned_set:
            entry["pinned"] = True
        declared_and_optional = set(manifest.get("permissions") or []) | set(
            manifest.get("optional_permissions") or []
        )
        if allow_user_scripts and "userScripts" in declared_and_optional:
            entry["userScripts"] = True
        if old_entry is not None and old_entry.get("installedAt") is not None:
            entry["installedAt"] = old_entry["installedAt"]

        entries_by_id[ext_id] = entry
        declared_order.append(ext_id)

    ordered_ids = dict.fromkeys(
        [pid for pid in pinned_order if pid in entries_by_id] + declared_order
    )
    _atomic_write_json(installed_file, [entries_by_id[eid] for eid in ordered_ids])

    if spec.get("pruneUnlisted", False):
        _prune_unlisted(yab_dir, set(entries_by_id), set(old_by_id))


def sync(yab_dir: Path, spec: dict[str, Any]) -> int:
    with ExitStack() as stack:
        if not _acquire_yab_lock(stack, yab_dir):
            return LOCK_EXIT_CODE

        yab_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(yab_dir, 0o700)

        if spec.get("extensions") or spec.get("pruneUnlisted", False):
            _sync_extensions(yab_dir, spec)

        bundle_id = str(spec["bundleId"])
        _sync_claude_accounts(
            yab_dir, bundle_id, list(spec.get("claudeAccounts") or [])
        )

        mutable_prefs: dict[str, Any] = spec.get("mutablePreferences") or {}
        if mutable_prefs:
            _apply_mutable_preferences(bundle_id, mutable_prefs)

    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--yab-dir", type=Path, required=True)
    parser.add_argument("--spec", type=Path, required=True)
    args = parser.parse_args(argv[1:])
    spec = json.loads(args.spec.read_text(encoding="utf-8"))
    return sync(args.yab_dir, spec)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
