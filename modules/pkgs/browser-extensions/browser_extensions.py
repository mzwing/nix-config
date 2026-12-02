"""Manage Chromium and Zen extension lists and Chromium pins."""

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

UPDATE_SERVICE = "https://clients2.google.com/service/update2/crx"
NAMESPACE = {"gupdate": "http://www.google.com/update2/response"}
AMO_ADDON_API = "https://addons.mozilla.org/api/v5/addons/addon"

# chromewebstore.google.com/detail/<name>/<id>, or the older chrome.google.com/webstore/detail/<name>/<id>.
WEB_STORE_PAGE = re.compile(r"/detail/(?:([^/]+)/)?([a-p]{32})")
AMO_PAGE = re.compile(r"addons\.mozilla\.org/(?:[^/]+/)?firefox/addon/([^/?#]+)")


def read_json(path: Path) -> dict:
    return json.loads(path.read_text())


def write_json(path: Path, data: dict) -> None:
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def pin(extension_ids: list[str]) -> tuple[dict[str, dict[str, str]], list[str]]:
    # Higher than any real Chromium, so the service answers with each extension's newest release.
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

    pins = {}
    unavailable = []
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


def update(chromium_extensions: Path, chromium_lock: Path) -> int:
    names_by_id = {
        extension_id: name
        for name, extension_id in read_json(chromium_extensions).items()
    }
    pins, unavailable = pin(list(names_by_id))
    if unavailable:
        names = ", ".join(sorted(names_by_id[i] for i in unavailable))
        print(f"not served by the Chrome Web Store: {names}", file=sys.stderr)
        return 1

    write_json(chromium_lock, pins)
    print(f"pinned {len(pins)} extensions in {chromium_lock}")
    return 0


def add(
    page: str,
    name: str | None,
    chromium_extensions: Path,
    chromium_lock: Path,
    zen_extensions: Path,
) -> int:
    if web_store := WEB_STORE_PAGE.search(page):
        listing, extension_id = chromium_extensions, web_store[2]
        name = name or web_store[1]
    elif amo := AMO_PAGE.search(page):
        with urllib.request.urlopen(f"{AMO_ADDON_API}/{amo[1]}/") as response:
            listing, extension_id = zen_extensions, json.load(response)["guid"]
        name = name or amo[1]
    else:
        print(
            "expected an extension's Chrome Web Store or addons.mozilla.org page",
            file=sys.stderr,
        )
        return 2
    if name is None:
        print("the page's URL carries no name; pass one after it", file=sys.stderr)
        return 2

    extensions = read_json(listing)
    if extension_id in extensions.values():
        print(f"{extension_id} is already in {listing}")
        return 0
    if name in extensions:
        print(f"{name} already names {extensions[name]} in {listing}", file=sys.stderr)
        return 1

    if web_store:
        pins, unavailable = pin([extension_id])
        if unavailable:
            print(f"{name} is not served by the Chrome Web Store", file=sys.stderr)
            return 1
        write_json(chromium_lock, read_json(chromium_lock) | pins)

    write_json(listing, extensions | {name: extension_id})
    print(f"added {name} to {listing}")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--chromium-extensions", type=Path, default=Path("chromium-extensions.json")
    )
    parser.add_argument(
        "--chromium-lock", type=Path, default=Path("chromium-extensions.lock.json")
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
    if args.command == "add":
        return add(
            args.page,
            args.name,
            args.chromium_extensions,
            args.chromium_lock,
            args.zen_extensions,
        )
    return update(args.chromium_extensions, args.chromium_lock)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
