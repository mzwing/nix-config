from __future__ import annotations

import argparse
import hashlib
import os
import re
import tomllib
from datetime import UTC, datetime
from email.message import Message
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import feedparser
import trafilatura

from .common import db, emit, life_dir, post_hook, require_hook, run, timezone


def article() -> None:
    parser = argparse.ArgumentParser(prog="article")
    commands = parser.add_subparsers(dest="command", required=True)
    listing = commands.add_parser("list")
    listing.add_argument("--since")
    listing.add_argument("--feed")
    get = commands.add_parser("get")
    get.add_argument("id")
    args = parser.parse_args()
    news = life_dir() / "news"
    with db(news / "news.db") as connection:
        if args.command == "get":
            row = connection.execute(
                "SELECT id FROM articles WHERE id = ?", (args.id,)
            ).fetchone()
            if row is None:
                raise ValueError(f"unknown article: {args.id}")
            print((news / "articles" / f"{row['id']}.md").read_text(), end="")
            return
        clauses = []
        values = []
        if args.since:
            datetime.strptime(args.since, "%Y-%m-%d")
            clauses.append("published >= ?")
            values.append(args.since)
        if args.feed:
            clauses.append("feed = ?")
            values.append(args.feed)
        where = " WHERE " + " AND ".join(clauses) if clauses else ""
        rows = connection.execute(
            "SELECT id, feed, title, link, published FROM articles"
            + where
            + " ORDER BY published DESC, id",
            values,
        )
        emit([dict(row) for row in rows])


def article_main() -> None:
    run(article)


def request(url: str, headers: dict[str, str]) -> Request:
    return Request(url, headers={"User-Agent": "paperclip-tools", **headers})


def fetch(url: str, headers: dict[str, str]) -> tuple[bytes | None, Message]:
    try:
        with urlopen(request(url, headers), timeout=60) as response:
            return response.read(), response.headers
    except HTTPError as error:
        if error.code == 304:
            return None, error.headers
        raise


def rss_fetch() -> None:
    require_hook("NEWS")
    with open(os.environ["PAPERCLIP_FEEDS_FILE"], "rb") as source:
        feeds = tomllib.load(source).get("feed", [])
    news = life_dir() / "news"
    articles = news / "articles"
    articles.mkdir(parents=True, exist_ok=True)
    new_items = []
    with db(news / "news.db") as connection:
        connection.execute(
            "CREATE TABLE IF NOT EXISTS articles (id TEXT PRIMARY KEY, guid TEXT NOT NULL, feed TEXT NOT NULL, title TEXT NOT NULL, link TEXT NOT NULL, published TEXT NOT NULL)"
        )
        connection.execute(
            "CREATE TABLE IF NOT EXISTS feeds (url TEXT PRIMARY KEY, etag TEXT, modified TEXT)"
        )
        for feed in feeds:
            previous = connection.execute(
                "SELECT etag, modified FROM feeds WHERE url = ?", (feed["url"],)
            ).fetchone()
            headers = {}
            if previous and previous["etag"]:
                headers["If-None-Match"] = previous["etag"]
            if previous and previous["modified"]:
                headers["If-Modified-Since"] = previous["modified"]
            content, response_headers = fetch(feed["url"], headers)
            if content is None:
                continue
            parsed = feedparser.parse(content)
            if parsed.bozo:
                raise ValueError(f"invalid feed {feed['url']}: {parsed.bozo_exception}")
            for entry in parsed.entries:
                link = entry.get("link")
                guid = entry.get("id") or link
                if not guid or not link:
                    raise ValueError(f"feed entry in {feed['url']} has no GUID or link")
                if connection.execute(
                    "SELECT 1 FROM articles WHERE guid = ? OR link = ?", (guid, link)
                ).fetchone():
                    continue
                with urlopen(request(link, {}), timeout=60) as response:
                    text = trafilatura.extract(
                        response.read(), output_format="markdown"
                    )
                if not text:
                    raise ValueError(f"could not extract article: {link}")
                identifier = hashlib.sha256(guid.encode()).hexdigest()
                title = entry.get("title", link)
                published = entry.get("published_parsed") or entry.get("updated_parsed")
                date = (
                    datetime(*published[:6], tzinfo=UTC)
                    .astimezone(timezone())
                    .isoformat()
                    if published
                    else datetime.now(timezone()).isoformat()
                )
                (articles / f"{identifier}.md").write_text(f"# {title}\n\n{text}\n")
                connection.execute(
                    "INSERT INTO articles VALUES (?, ?, ?, ?, ?, ?)",
                    (identifier, guid, feed["name"], title, link, date),
                )
                extract = re.sub(r"\s+", " ", text).strip()[:400]
                new_items.append(
                    {
                        "id": identifier,
                        "feed": feed["name"],
                        "title": title,
                        "link": link,
                        "extract": extract,
                    }
                )
            connection.execute(
                "INSERT INTO feeds VALUES (?, ?, ?) ON CONFLICT(url) DO UPDATE SET etag = excluded.etag, modified = excluded.modified",
                (
                    feed["url"],
                    response_headers.get("ETag"),
                    response_headers.get("Last-Modified"),
                ),
            )
        if new_items:
            key = hashlib.sha256(
                "\n".join(sorted(item["id"] for item in new_items)).encode()
            ).hexdigest()
            post_hook("NEWS", {"items": new_items}, key)
    emit({"items": new_items})


def rss_fetch_main() -> None:
    run(rss_fetch)
