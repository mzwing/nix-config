from __future__ import annotations

import hashlib
import hmac
import json
import os
import sys
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import jwt

from .common import db, post_hook, require_hook, run, state_dir

API = "https://api.github.com"
MAX_PAYLOAD = 48 * 1024


class GitHubRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, newurl):
        redirected = super().redirect_request(request, fp, code, msg, headers, newurl)
        if (
            redirected
            and urllib.parse.urlsplit(request.full_url).netloc
            != urllib.parse.urlsplit(newurl).netloc
        ):
            redirected.remove_header("Authorization")
        return redirected


def github(url: str, token: str, data: bytes | None = None) -> tuple[bytes, object]:
    request = urllib.request.Request(
        url,
        data=data,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "paperclip-ci-gate",
        },
    )
    with urllib.request.build_opener(GitHubRedirect()).open(
        request, timeout=30
    ) as response:
        return response.read(), response.headers


def installation_token(installation: int) -> str:
    now = int(time.time())
    app_token = jwt.encode(
        {"iat": now - 60, "exp": now + 540, "iss": os.environ["GITHUB_APP_ID"]},
        Path(os.environ["GITHUB_APP_KEY_FILE"]).read_bytes(),
        algorithm="RS256",
    )
    body, _ = github(
        f"{API}/app/installations/{installation}/access_tokens", app_token, b"{}"
    )
    return json.loads(body)["token"]


def process(payload: dict) -> None:
    workflow = payload["workflow_run"]
    repo = payload["repository"]["full_name"]
    run_id = workflow["id"]
    attempt = workflow["run_attempt"]
    token = installation_token(payload["installation"]["id"])
    log_dir = state_dir() / "ci" / f"{run_id}-{attempt}"
    log_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    jobs = []
    page = 1
    while True:
        url = f"{API}/repos/{repo}/actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100&page={page}"
        body, _ = github(url, token)
        batch = json.loads(body)["jobs"]
        for job in batch:
            if job["conclusion"] not in {"failure", "timed_out", "startup_failure"}:
                continue
            log, _ = github(f"{API}/repos/{repo}/actions/jobs/{job['id']}/logs", token)
            (log_dir / f"{job['id']}.log").write_bytes(log)
            excerpt = "\n".join(
                log.decode("utf-8", errors="replace").splitlines()[-150:]
            )
            jobs.append(
                {"name": job["name"], "url": job["html_url"], "excerpt": excerpt}
            )
        if len(batch) < 100:
            break
        page += 1
    result = {
        "repo": repo,
        "workflow": workflow["name"],
        "branch": workflow["head_branch"],
        "sha": workflow["head_sha"],
        "url": workflow["html_url"],
        "run_id": run_id,
        "attempt": attempt,
        "failed_jobs": jobs,
    }
    while len(json.dumps(result, ensure_ascii=False).encode()) > MAX_PAYLOAD:
        longest = max(jobs, key=lambda job: len(job["excerpt"].encode()), default=None)
        if longest is None or not longest["excerpt"]:
            raise ValueError("CI payload metadata exceeds 48 KiB")
        longest["excerpt"] = longest["excerpt"][len(longest["excerpt"]) // 4 + 1 :]
    post_hook("CI", result, f"ci-{run_id}-{attempt}")


def process_background(payload: dict, path: Path) -> None:
    workflow = payload["workflow_run"]
    try:
        process(payload)
    except (OSError, ValueError, KeyError) as error:
        print(f"CI processing failed: {error}", file=sys.stderr, flush=True)
        with db(path) as connection:
            connection.execute(
                "DELETE FROM runs WHERE run_id = ? AND attempt = ?",
                (workflow["id"], workflow["run_attempt"]),
            )


class Handler(BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        if self.path != "/github":
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        signature = (
            "sha256="
            + hmac.new(
                os.environ["GITHUB_APP_WEBHOOK_SECRET"].encode(), body, hashlib.sha256
            ).hexdigest()
        )
        if not hmac.compare_digest(
            signature, self.headers.get("X-Hub-Signature-256", "")
        ):
            self.send_error(401)
            return
        try:
            payload = json.loads(body)
            if (
                self.headers.get("X-GitHub-Event") != "workflow_run"
                or payload["action"] != "completed"
            ):
                self.respond()
                return
            workflow = payload["workflow_run"]
            if workflow["conclusion"] not in {
                "failure",
                "timed_out",
                "startup_failure",
            }:
                self.respond()
                return
            run_id = int(workflow["id"])
            attempt = int(workflow["run_attempt"])
            int(payload["installation"]["id"])
            payload["repository"]["full_name"]
        except (ValueError, KeyError, TypeError):
            self.send_error(400)
            return
        path = state_dir() / "ci" / "ci-gate.db"
        with db(path) as connection:
            inserted = connection.execute(
                "INSERT OR IGNORE INTO runs (run_id, attempt) VALUES (?, ?)",
                (run_id, attempt),
            ).rowcount
        if inserted:
            threading.Thread(
                target=process_background, args=(payload, path), daemon=True
            ).start()
        self.respond()

    def respond(self) -> None:
        self.send_response(202)
        self.send_header("Content-Length", "0")
        self.end_headers()


def serve() -> None:
    require_hook("CI")
    for name in ("GITHUB_APP_WEBHOOK_SECRET", "GITHUB_APP_ID", "GITHUB_APP_KEY_FILE"):
        if not os.environ.get(name):
            raise ValueError(f"{name} is required")
    path = state_dir() / "ci" / "ci-gate.db"
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with db(path) as connection:
        connection.execute(
            "CREATE TABLE IF NOT EXISTS runs (run_id INTEGER, attempt INTEGER, PRIMARY KEY (run_id, attempt))"
        )
    host, port = os.environ.get("CI_GATE_LISTEN", "0.0.0.0:3101").rsplit(":", 1)
    ThreadingHTTPServer((host, int(port)), Handler).serve_forever()


def main() -> None:
    run(serve)
