from __future__ import annotations

import hashlib
import json
import os
import re
import tomllib
from typing import Any
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, urlopen

from .common import emit, post_hook, require_hook, run, state_dir


class GitHub:
    def __init__(self, token: str, cache: dict):
        self.token = token
        self.cache = cache

    def get(self, url: str) -> tuple[Any, str | None]:
        cached = self.cache.get(url, {})
        headers = {
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {self.token}",
            "User-Agent": "paperclip-tools",
            "X-GitHub-Api-Version": "2022-11-28",
        }
        if cached.get("etag"):
            headers["If-None-Match"] = cached["etag"]
        try:
            with urlopen(Request(url, headers=headers), timeout=60) as response:
                data = json.load(response)
                links = response.headers.get("Link")
                self.cache[url] = {
                    "etag": response.headers.get("ETag"),
                    "data": data,
                    "link": links,
                }
                return data, links
        except HTTPError as error:
            if error.code == 304:
                return cached["data"], cached.get("link")
            raise

    def releases(self, repo: str):
        url = f"https://api.github.com/repos/{repo}/releases?per_page=100"
        while url:
            releases, links = self.get(url)
            yield from (release for release in releases if not release["draft"])
            match = re.search(r'<([^>]+)>;\s*rel="next"', links or "")
            url = match.group(1) if match else None


def is_fixed(github: GitHub, patch: dict) -> bool:
    match = re.fullmatch(
        r"https://github\.com/([^/]+/[^/]+)/(pull|issues|commit)/([^/?#]+)/?",
        patch["upstream"],
    )
    if not match:
        raise ValueError(f"invalid GitHub URL: {patch['upstream']}")
    repo, kind, reference = match.groups()
    condition = patch["fixed_when"]
    if condition not in ("merged", "closed", "released"):
        raise ValueError(f"invalid fixed_when: {condition}")
    if (
        kind == "issues"
        and condition != "closed"
        or kind == "commit"
        and condition != "released"
    ):
        raise ValueError(f"{condition} is not supported for {kind} URLs")
    api = f"https://api.github.com/repos/{repo}"
    if kind == "pull":
        item, _ = github.get(f"{api}/pulls/{reference}")
        if condition == "merged":
            return bool(item["merged"])
        if condition == "closed":
            return item["state"] == "closed"
        if not item["merged"]:
            return False
        reference = item["merge_commit_sha"]
    elif kind == "issues":
        item, _ = github.get(f"{api}/issues/{reference}")
        return item["state"] == "closed"
    for release in github.releases(repo):
        tag = quote(release["tag_name"], safe="")
        comparison, _ = github.get(f"{api}/compare/{quote(reference, safe='')}...{tag}")
        if comparison["status"] in ("ahead", "identical"):
            return True
    return False


def patch_watch() -> None:
    require_hook("PATCHES")
    token = os.environ["GITHUB_TOKEN"]
    if not token:
        raise ValueError("GITHUB_TOKEN is required")
    with open(os.environ["PAPERCLIP_PATCHES_FILE"], "rb") as source:
        patches = tomllib.load(source).get("patch", [])
    path = state_dir() / "patch-watch.json"
    state = json.loads(path.read_text()) if path.exists() else {}
    github = GitHub(token, state.setdefault("cache", {}))
    previous = state.get("patches", {})
    current = {}
    newly_fixed = []
    for patch in patches:
        identity = json.dumps(
            [patch["name"], patch["location"], patch["upstream"], patch["fixed_when"]],
            separators=(",", ":"),
        )
        old = previous.get(identity, {})
        fixed = is_fixed(github, patch)
        generation = old.get("generation", 0)
        if fixed and not old.get("fixed", False):
            generation += 1
            newly_fixed.append((patch, identity, generation))
        current[identity] = {"fixed": fixed, "generation": generation}
    state["patches"] = current
    if newly_fixed:
        key_data = sorted(
            (identity, generation) for _, identity, generation in newly_fixed
        )
        key = hashlib.sha256(
            json.dumps(key_data, separators=(",", ":")).encode()
        ).hexdigest()
        post_hook("PATCHES", {"items": [patch for patch, _, _ in newly_fixed]}, key)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(state, ensure_ascii=False) + "\n")
    temporary.replace(path)
    emit({"items": [patch for patch, _, _ in newly_fixed]})


def patch_watch_main() -> None:
    run(patch_watch)
