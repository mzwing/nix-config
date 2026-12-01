import base64
import datetime as dt
import html
import os
import re
import sqlite3
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, urlopen

from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
from icalendar import Calendar, Event, vRecur

from .common import db, life_dir, run, state_dir, timezone
from .schedule import occurrences, parse_time


def plain_text(value):
    return re.sub(
        r"([\\`*_{}\[\]()#+.!|>~-])", r"\\\1", html.escape(" ".join(value.split()))
    )


def read_schedule():
    path = life_dir() / "schedule" / "schedule.db"
    if not path.exists():
        return None
    connection = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)
    connection.row_factory = sqlite3.Row
    return connection


def render_status():
    now = dt.datetime.now(timezone())
    end = now + dt.timedelta(days=14)
    upcoming = []
    todos = []
    overdue = []
    connection = read_schedule()
    if connection is not None:
        for row in connection.execute(
            "SELECT * FROM items WHERE deleted = 0 AND status = 'open'"
        ):
            item = dict(row)
            title = plain_text(item["title"])
            location = f" | {plain_text(item['location'])}" if item["location"] else ""
            if item["kind"] == "todo":
                if item["due"]:
                    due = parse_time(item["due"])
                    line = (
                        due,
                        f"- todo | {title} | DDL {plain_text(item['due'])}" + location,
                    )
                    (
                        overdue
                        if due < now
                        and (len(item["due"]) != 10 or due.date() < now.date())
                        else todos
                    ).append(line)
                continue
            for start in occurrences(item, now, end):
                text = start.isoformat(timespec="minutes")
                if item["end"]:
                    duration = parse_time(item["end"]) - parse_time(item["start"])
                    text += f" – {(start + duration).isoformat(timespec='minutes')}"
                upcoming.append(
                    (start, f"- {item['kind']} | {title} | {text}" + location)
                )
            if not item["rrule"] and parse_time(item["end"] or item["start"]) < now:
                overdue.append(
                    (
                        parse_time(item["start"]),
                        f"- {item['kind']} | {title} | {plain_text(item['start'])}"
                        + location,
                    )
                )
        connection.close()
    sections = [("Upcoming", upcoming), ("Open todos", todos), ("Overdue", overdue)]
    content = "# Life status\n"
    for title, entries in sections:
        content += (
            f"\n## {title}\n\n"
            + ("\n".join(line for _, line in sorted(entries)) if entries else "None")
            + "\n"
        )
    path = life_dir() / "status" / "life-status.md"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    print(content, end="")


def event_times(item):
    if item["kind"] == "todo":
        date = dt.date.fromisoformat(item["due"][:10])
        return date, date + dt.timedelta(days=1)
    start = parse_time(item["start"])
    end = parse_time(item["end"]) if item["end"] else start + dt.timedelta(hours=1)
    return start, end


def sync():
    schedule = read_schedule()
    if schedule is None:
        render_status()
        return
    required = (
        "GOOGLE_CLIENT_ID",
        "GOOGLE_CLIENT_SECRET",
        "GOOGLE_REFRESH_TOKEN",
        "GOOGLE_CALENDAR_ID",
        "ICLOUD_USERNAME",
        "ICLOUD_APP_PASSWORD",
        "ICLOUD_CALENDAR_URL",
    )
    missing = [key for key in required if not os.environ.get(key)]
    if missing:
        raise ValueError("missing environment variables: " + ", ".join(missing))
    credentials = Credentials(
        None,
        refresh_token=os.environ["GOOGLE_REFRESH_TOKEN"],
        token_uri="https://oauth2.googleapis.com/token",
        client_id=os.environ["GOOGLE_CLIENT_ID"],
        client_secret=os.environ["GOOGLE_CLIENT_SECRET"],
        scopes=["https://www.googleapis.com/auth/calendar.events"],
    )
    google = build(
        "calendar", "v3", credentials=credentials, cache_discovery=False
    ).events()
    calendar_id = os.environ["GOOGLE_CALENDAR_ID"]
    auth = base64.b64encode(
        f"{os.environ['ICLOUD_USERNAME']}:{os.environ['ICLOUD_APP_PASSWORD']}".encode()
    ).decode()
    root = os.environ["ICLOUD_CALENDAR_URL"].rstrip("/") + "/"
    state_path = state_dir() / "life-sync.db"
    state_path.parent.mkdir(parents=True, exist_ok=True)
    with schedule, db(state_path) as state:
        state.execute(
            "CREATE TABLE IF NOT EXISTS synced (item_id TEXT NOT NULL, provider TEXT NOT NULL, remote_id TEXT NOT NULL, updated_at TEXT NOT NULL, PRIMARY KEY (item_id, provider))"
        )
        for row in schedule.execute("SELECT * FROM items"):
            item = dict(row)
            remote_id = item["id"]
            remove = item["deleted"] or item["kind"] == "todo" and not item["due"]
            for provider in ("google", "icloud"):
                previous = state.execute(
                    "SELECT * FROM synced WHERE item_id = ? AND provider = ?",
                    (item["id"], provider),
                ).fetchone()
                if previous and previous["updated_at"] == item["updated_at"]:
                    continue
                if provider == "google":
                    if remove:
                        try:
                            google.delete(
                                calendarId=calendar_id, eventId=remote_id
                            ).execute()
                        except HttpError as error:
                            if error.resp.status not in (404, 410):
                                raise
                    else:
                        start, end = event_times(item)

                        def google_time(value):
                            return (
                                {"dateTime": value.isoformat()}
                                if isinstance(value, dt.datetime)
                                else {"date": value.isoformat()}
                            )

                        body = {
                            "id": remote_id,
                            "summary": item["title"],
                            "start": google_time(start),
                            "end": google_time(end),
                        }
                        if item["location"]:
                            body["location"] = item["location"]
                        if item["rrule"]:
                            body["recurrence"] = [
                                "RRULE:" + item["rrule"].removeprefix("RRULE:")
                            ]
                        try:
                            google.insert(calendarId=calendar_id, body=body).execute()
                        except HttpError as error:
                            if error.resp.status == 409:
                                google.update(
                                    calendarId=calendar_id, eventId=remote_id, body=body
                                ).execute()
                            else:
                                raise
                else:
                    url = root + quote(remote_id + ".ics")
                    data = None
                    if not remove:
                        start, end = event_times(item)
                        event = Event()
                        event.add("uid", remote_id)
                        event.add("dtstamp", dt.datetime.now(dt.UTC))
                        event.add("dtstart", start)
                        event.add("dtend", end)
                        event.add("summary", item["title"])
                        if item["location"]:
                            event.add("location", item["location"])
                        if item["rrule"]:
                            event.add(
                                "rrule",
                                vRecur.from_ical(item["rrule"].removeprefix("RRULE:")),
                            )
                        calendar = Calendar()
                        calendar.add("version", "2.0")
                        calendar.add("prodid", "-//Paperclip//Life//EN")
                        calendar.add_component(event)
                        data = calendar.to_ical()
                    request = Request(
                        url,
                        data=data,
                        method="DELETE" if remove else "PUT",
                        headers={
                            "Authorization": "Basic " + auth,
                            "Content-Type": "text/calendar; charset=utf-8",
                        },
                    )
                    try:
                        with urlopen(request):
                            pass
                    except HTTPError as error:
                        if not remove or error.code not in (404, 410):
                            raise
                state.execute(
                    "INSERT OR REPLACE INTO synced VALUES (?, ?, ?, ?)",
                    (item["id"], provider, remote_id, item["updated_at"]),
                )
                state.commit()
    render_status()


def sync_main():
    run(sync)


def status_main():
    run(render_status)
