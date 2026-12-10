"""Manage Chromium, Yab, and Zen extension lists and CRX pins."""

from __future__ import annotations

import argparse
import base64
import json
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

UPDATE_SERVICE = "https://clients2.google.com/service/update2/crx"
NAMESPACE = {"gupdate": "http://www.google.com/update2/response"}
AMO_ADDON_API = "https://addons.mozilla.org/api/v5/addons/addon"

# chromewebstore.google.com/detail/<name>/<id>, or the older chrome.google.com/webstore/detail/<name>/<id>
WEB_STORE_PAGE = re.compile(r"/detail/(?:([^/]+)/)?([a-p]{32})")
AMO_PAGE = re.compile(r"addons\.mozilla\.org/(?:[^/]+/)?firefox/addon/([^/?#]+)")


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text())


def write_json(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def pin(extension_ids: list[str]) -> tuple[dict[str, dict[str, str]], list[str]]:
    # Higher than any real Chromium, so the service answers with each extension's newest release
    query = [
        ("response", "updatecheck"),
        ("acceptformat", "crx3"),
        ("prodversion", "999.0"),
    ]
    query += [("x", f"id={extension_id}&uc") for extension_id in extension_ids]
    with urllib.request.urlopen(
        f"{UPDATE_SERVICE}?{urllib.parse.urlencode(query)}"
    ) as response:
        apps = ET.fromstring(response.read()).findall("gupdate:app", NAMESPACE)

    pins: dict[str, dict[str, str]] = {}
    unavailable: list[str] = []
    for app in apps:
        extension_id = app.attrib["appid"]
        release = app.find("gupdate:updatecheck", NAMESPACE)
        if release is None or release.get("status") != "ok":
            unavailable.append(extension_id)
            continue
        digest = bytes.fromhex(release.attrib["hash_sha256"])
        pins[extension_id] = {
            "hash": "sha256-" + base64.b64encode(digest).decode(),
            "url": release.attrib["codebase"],
            "version": release.attrib["version"],
        }
    return pins, unavailable


def update(crx_targets: list[tuple[Path, Path]]) -> int:
    if not crx_targets:
        print("expected at least one --crx EXTENSIONS LOCK pair", file=sys.stderr)
        return 2

    loaded = [
        (ext_path, lock_path, read_json(ext_path))
        for ext_path, lock_path in crx_targets
    ]
    names_by_id = {
        extension_id: name
        for _, _, ext_map in loaded
        for name, extension_id in ext_map.items()
    }
    pins, unavailable = pin(sorted(names_by_id))
    if unavailable:
        names = ", ".join(sorted(names_by_id[i] for i in unavailable))
        print(f"not served by the Chrome Web Store: {names}", file=sys.stderr)
        return 1

    for _, lock_path, ext_map in loaded:
        target_pins = {ext_id: pins[ext_id] for ext_id in sorted(set(ext_map.values()))}
        write_json(lock_path, target_pins)
        print(f"pinned {len(target_pins)} extensions in {lock_path}")
    return 0


def _check_target(
    ext_path: Path,
    extensions: dict[str, Any],
    extension_id: str,
    resolved_name: str,
) -> str:
    if extension_id in extensions.values():
        print(f"{extension_id} is already in {ext_path}")
        return "present"
    if resolved_name in extensions:
        print(
            f"{resolved_name} already names {extensions[resolved_name]} in {ext_path}",
            file=sys.stderr,
        )
        return "conflict"
    return "pending"


def add(
    page: str,
    name: str | None,
    crx_targets: list[tuple[Path, Path]],
    zen_extensions: Path,
) -> int:
    if web_store := WEB_STORE_PAGE.search(page):
        if not crx_targets:
            print("expected at least one --crx EXTENSIONS LOCK pair", file=sys.stderr)
            return 2
        resolved_name = name or web_store[1]
        if resolved_name is None:
            print("the page's URL carries no name; pass one after it", file=sys.stderr)
            return 2
        extension_id = web_store[2]
        loaded = [
            (ext_path, lock_path, read_json(ext_path))
            for ext_path, lock_path in crx_targets
        ]
        pending: list[tuple[Path, Path, dict[str, Any]]] = []
        for ext_path, lock_path, extensions in loaded:
            status = _check_target(ext_path, extensions, extension_id, resolved_name)
            if status == "conflict":
                return 1
            if status == "pending":
                pending.append((ext_path, lock_path, extensions))
        if not pending:
            return 0
        pins, unavailable = pin([extension_id])
        if unavailable:
            print(
                f"{resolved_name} is not served by the Chrome Web Store",
                file=sys.stderr,
            )
            return 1
        for ext_path, lock_path, extensions in pending:
            write_json(lock_path, read_json(lock_path) | pins)
            write_json(ext_path, extensions | {resolved_name: extension_id})
            print(f"added {resolved_name} to {ext_path}")
        return 0

    if amo := AMO_PAGE.search(page):
        resolved_name = name or amo[1]
        with urllib.request.urlopen(f"{AMO_ADDON_API}/{amo[1]}/") as response:
            extension_id = json.load(response)["guid"]
        extensions = read_json(zen_extensions)
        status = _check_target(zen_extensions, extensions, extension_id, resolved_name)
        if status == "present":
            return 0
        if status == "conflict":
            return 1
        write_json(zen_extensions, extensions | {resolved_name: extension_id})
        print(f"added {resolved_name} to {zen_extensions}")
        return 0

    print(
        "expected an extension's Chrome Web Store or addons.mozilla.org page",
        file=sys.stderr,
    )
    return 2


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--crx",
        action="append",
        nargs=2,
        type=Path,
        default=[],
        metavar=("EXTENSIONS", "LOCK"),
    )
    parser.add_argument(
        "--zen-extensions", type=Path, default=Path("zen-extensions.json")
    )
    commands = parser.add_subparsers(dest="command", required=True)
    add_parser = commands.add_parser("add")
    add_parser.add_argument("page")
    add_parser.add_argument("name", nargs="?")
    commands.add_parser("update")
    args = parser.parse_args(argv[1:])
    crx_targets = [(ext, lock) for ext, lock in args.crx]
    if args.command == "add":
        return add(
            args.page,
            args.name,
            crx_targets,
            args.zen_extensions,
        )
    return update(crx_targets)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
