import argparse
import datetime as dt
import uuid

from .common import db, emit, life_dir, run, timezone

KINDS = ("event", "class", "exam", "todo")
FIELDS = ("kind", "title", "start", "end", "due", "rrule", "location", "status")
WEEKDAYS = {
    name: number
    for number, name in enumerate(("MO", "TU", "WE", "TH", "FR", "SA", "SU"))
}


def connect():
    path = life_dir() / "schedule" / "schedule.db"
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = db(path)
    connection.execute("PRAGMA journal_mode=DELETE")
    connection.execute("""CREATE TABLE IF NOT EXISTS items (
        id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL,
        start TEXT, end TEXT, due TEXT, rrule TEXT, location TEXT,
        status TEXT NOT NULL, updated_at TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0
    )""")
    return connection


def parse_time(value):
    if len(value) == 10:
        return dt.datetime.combine(
            dt.date.fromisoformat(value), dt.time.min, timezone()
        )
    parsed = dt.datetime.fromisoformat(value)
    return parsed.replace(tzinfo=timezone()) if parsed.tzinfo is None else parsed


def parse_rule(value):
    rule = {}
    for part in value.removeprefix("RRULE:").upper().split(";"):
        key, separator, content = part.partition("=")
        if (
            not separator
            or key in rule
            or key not in {"FREQ", "INTERVAL", "BYDAY", "COUNT", "UNTIL", "WKST"}
        ):
            raise ValueError("invalid weekly RRULE")
        rule[key] = content
    if rule.get("FREQ") != "WEEKLY":
        raise ValueError("class RRULE must have FREQ=WEEKLY")
    for key in ("INTERVAL", "COUNT"):
        if key in rule and (not rule[key].isdigit() or int(rule[key]) < 1):
            raise ValueError(f"invalid RRULE {key}")
    if "COUNT" in rule and "UNTIL" in rule:
        raise ValueError("RRULE cannot contain both COUNT and UNTIL")
    if "BYDAY" in rule and any(day not in WEEKDAYS for day in rule["BYDAY"].split(",")):
        raise ValueError("invalid RRULE BYDAY")
    if rule.get("WKST", "MO") not in WEEKDAYS:
        raise ValueError("invalid RRULE WKST")
    if "UNTIL" in rule:
        until = rule["UNTIL"]
        if len(until) == 8:
            dt.datetime.strptime(until, "%Y%m%d")
        else:
            dt.datetime.strptime(
                until, "%Y%m%dT%H%M%SZ" if until.endswith("Z") else "%Y%m%dT%H%M%S"
            )
    return rule


def validate(item):
    if item["kind"] not in KINDS or not item["title"].strip():
        raise ValueError("kind and title are required")
    for field in ("start", "end", "due"):
        if item[field]:
            parse_time(item[field])
    if item["kind"] != "todo" and not item["start"]:
        raise ValueError("start is required for events, classes and exams")
    if item["end"] and (
        not item["start"] or parse_time(item["end"]) <= parse_time(item["start"])
    ):
        raise ValueError("end must be after start")
    if item["kind"] == "class":
        if not item["rrule"]:
            raise ValueError("class requires a weekly RRULE")
        parse_rule(item["rrule"])
    elif item["rrule"]:
        raise ValueError("RRULE is only supported for classes")
    if item["status"] not in ("open", "done"):
        raise ValueError("status must be open or done")


def occurrences(item, first, last):
    start = parse_time(item["start"])
    if not item["rrule"]:
        if first <= start < last:
            yield start
        return
    rule = parse_rule(item["rrule"])
    days = (
        sorted({WEEKDAYS[day] for day in rule["BYDAY"].split(",")})
        if "BYDAY" in rule
        else [start.weekday()]
    )
    week_start = WEEKDAYS[rule.get("WKST", "MO")]
    anchor = start.date() - dt.timedelta(days=(start.weekday() - week_start) % 7)
    interval = int(rule.get("INTERVAL", "1"))
    count = int(rule["COUNT"]) if "COUNT" in rule else None
    until = rule.get("UNTIL")
    if until:
        if len(until) == 8:
            until = dt.datetime.combine(
                dt.datetime.strptime(until, "%Y%m%d").date(), dt.time.max, start.tzinfo
            )
        else:
            until = dt.datetime.strptime(
                until, "%Y%m%dT%H%M%SZ" if until.endswith("Z") else "%Y%m%dT%H%M%S"
            ).replace(tzinfo=dt.UTC if until.endswith("Z") else start.tzinfo)
    emitted = 0
    week = 0
    while True:
        base = anchor + dt.timedelta(weeks=week * interval)
        if dt.datetime.combine(base, dt.time.min, start.tzinfo) >= last:
            return
        for day in sorted(days, key=lambda day: (day - week_start) % 7):
            date = base + dt.timedelta(days=(day - week_start) % 7)
            occurrence = dt.datetime.combine(date, start.timetz())
            if occurrence < start:
                continue
            if until and occurrence > until:
                return
            emitted += 1
            if count and emitted > count:
                return
            if first <= occurrence < last:
                yield occurrence
        week += 1


def command():
    parser = argparse.ArgumentParser(prog="schedule")
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("add", "update"):
        sub = commands.add_parser(name)
        if name == "update":
            sub.add_argument("id")
        sub.add_argument("--kind", choices=KINDS, required=name == "add")
        sub.add_argument("--title", required=name == "add")
        for field in ("start", "end", "due", "rrule", "location"):
            sub.add_argument(f"--{field}")
        sub.add_argument("--status", choices=("open", "done"))
    for name in ("done", "delete"):
        commands.add_parser(name).add_argument("id")
    listing = commands.add_parser("list")
    listing.add_argument("--from", dest="start")
    listing.add_argument("--to", dest="end")
    listing.add_argument("--kind", choices=KINDS)
    listing.add_argument("--open", action="store_true")
    args = parser.parse_args()
    with connect() as connection:
        if args.command == "list":
            first = parse_time(args.start) if args.start else None
            last = (
                parse_time(args.end)
                + (
                    dt.timedelta(days=1)
                    if args.end and len(args.end) == 10
                    else dt.timedelta()
                )
                if args.end
                else None
            )
            if first and last and first >= last:
                raise ValueError("--from must be before --to")
            results = []
            for row in connection.execute(
                "SELECT * FROM items WHERE deleted = 0 ORDER BY COALESCE(start, due, updated_at), id"
            ):
                item = dict(row)
                if (
                    args.kind
                    and item["kind"] != args.kind
                    or args.open
                    and item["status"] != "open"
                ):
                    continue
                if first or last:
                    value = item["start"] or item["due"]
                    if not value:
                        continue
                    lower = first or dt.datetime.min.replace(tzinfo=dt.UTC)
                    upper = last or dt.datetime.max.replace(tzinfo=dt.UTC)
                    in_range = (
                        any(occurrences(item, lower, upper))
                        if item["start"]
                        else lower <= parse_time(value) < upper
                    )
                    if not in_range:
                        continue
                results.append(item)
            emit(results)
            return
        now = dt.datetime.now(dt.UTC).isoformat(timespec="microseconds")
        if args.command == "add":
            item = {field: getattr(args, field) for field in FIELDS}
            item.update(
                id=uuid.uuid4().hex,
                status=item["status"] or "open",
                updated_at=now,
                deleted=0,
            )
            validate(item)
            connection.execute(
                "INSERT INTO items (id, kind, title, start, end, due, rrule, location, status, updated_at, deleted) VALUES (:id, :kind, :title, :start, :end, :due, :rrule, :location, :status, :updated_at, :deleted)",
                item,
            )
        else:
            row = connection.execute(
                "SELECT * FROM items WHERE id = ? AND deleted = 0", (args.id,)
            ).fetchone()
            if row is None:
                raise ValueError(f"schedule item not found: {args.id}")
            item = dict(row)
            if args.command == "update":
                item.update(
                    {
                        field: getattr(args, field)
                        for field in FIELDS
                        if getattr(args, field) is not None
                    }
                )
                for field in ("start", "end", "due", "rrule", "location"):
                    item[field] = item[field] or None
                validate(item)
            elif args.command == "done":
                item["status"] = "done"
            else:
                item["deleted"] = 1
            item["updated_at"] = now
            connection.execute(
                "UPDATE items SET kind=:kind, title=:title, start=:start, end=:end, due=:due, rrule=:rrule, location=:location, status=:status, updated_at=:updated_at, deleted=:deleted WHERE id=:id",
                item,
            )
        emit(item)


def main():
    run(command)
