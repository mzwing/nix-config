import argparse
import calendar
import datetime as dt
import fcntl
import hashlib
import html
import json
import re
import subprocess
import tomllib
from collections import defaultdict
from contextlib import contextmanager
from decimal import Decimal

from beancount import loader
from beancount.core import convert, data

from .common import emit, life_dir, post_hook, require_hook, run, state_dir, timezone


def ledger_dir():
    return life_dir() / "ledger"


def today():
    return dt.datetime.now(timezone()).date()


def date_arg(value):
    try:
        return dt.date.fromisoformat(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError(str(error)) from error


def amount_arg(value):
    try:
        amount = Decimal(value)
        if not amount.is_finite() or amount <= 0:
            raise ValueError("amount must be positive and finite")
        return amount
    except ArithmeticError as error:
        raise argparse.ArgumentTypeError("invalid amount") from error
    except ValueError as error:
        raise argparse.ArgumentTypeError(str(error)) from error


def currency_arg(value):
    if not re.fullmatch(r"[A-Z][A-Z0-9._'-]*", value):
        raise argparse.ArgumentTypeError("invalid currency")
    return value


def account_arg(value):
    if not re.fullmatch(r"[A-Z][A-Za-z0-9-]*(?::[A-Z][A-Za-z0-9-]*)+", value):
        raise argparse.ArgumentTypeError("invalid account")
    return value


@contextmanager
def locked_ledger():
    directory = ledger_dir()
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".paperclip.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield directory


def commit(directory, filename, message):
    if not (directory / ".git").exists():
        subprocess.run(
            ["git", "init", "--quiet", "--shared=group", str(directory)], check=True
        )
    subprocess.run(["git", "-C", str(directory), "add", "--", filename], check=True)
    subprocess.run(
        [
            "git",
            "-C",
            str(directory),
            "-c",
            "user.name=paperclip",
            "-c",
            "user.email=paperclip@localhost",
            "commit",
            "--quiet",
            "--only",
            "-m",
            message,
            "--",
            filename,
        ],
        check=True,
    )


def load_ledger(path):
    if not path.exists():
        return []
    entries, errors, _ = loader.load_file(str(path))
    if errors:
        raise ValueError("\n".join(str(error) for error in errors))
    return entries


def append_ledger(path, directive, message):
    with locked_ledger() as directory:
        original = path.read_bytes() if path.exists() else None
        try:
            with path.open("a", encoding="utf-8") as file:
                if original and not original.endswith(b"\n"):
                    file.write("\n")
                file.write("\n" + directive)
            load_ledger(path)
        except Exception:
            if original is None:
                path.unlink(missing_ok=True)
            else:
                path.write_bytes(original)
            raise
        commit(directory, path.name, message)


def ledger():
    parser = argparse.ArgumentParser(prog="ledger")
    commands = parser.add_subparsers(dest="command", required=True)
    add = commands.add_parser("add")
    add.add_argument("--date", type=date_arg, required=True)
    add.add_argument("--payee", required=True)
    add.add_argument("--narration", required=True)
    add.add_argument(
        "--posting",
        nargs=3,
        action="append",
        required=True,
        metavar=("ACCOUNT", "AMOUNT", "CUR"),
    )
    open_account = commands.add_parser("open")
    open_account.add_argument("--date", type=date_arg, required=True)
    open_account.add_argument("--account", type=account_arg, required=True)
    open_account.add_argument(
        "--currency", type=currency_arg, action="append", default=[]
    )
    query = commands.add_parser("query")
    query.add_argument("bql")
    commands.add_parser("accounts")
    args = parser.parse_args()
    path = ledger_dir() / "main.beancount"
    if args.command == "add":
        postings = []
        for account, value, currency in args.posting:
            account_arg(account)
            currency_arg(currency)
            amount = Decimal(value)
            if not amount.is_finite():
                raise ValueError("posting amount must be finite")
            postings.append(f"  {account}  {amount} {currency}")
        transaction = (
            f"{args.date} * {json.dumps(args.payee, ensure_ascii=False)} {json.dumps(args.narration, ensure_ascii=False)}\n"
            + "\n".join(postings)
            + "\n"
        )
        append_ledger(path, transaction, "Add ledger transaction")
        emit(
            {
                "date": args.date.isoformat(),
                "payee": args.payee,
                "narration": args.narration,
            }
        )
    elif args.command == "open":
        currencies = f" {', '.join(args.currency)}" if args.currency else ""
        directive = f"{args.date} open {args.account}{currencies}\n"
        append_ledger(path, directive, "Open ledger account")
        emit(
            {
                "date": args.date.isoformat(),
                "account": args.account,
                "currency": args.currency,
            }
        )
    elif args.command == "accounts":
        entries = load_ledger(path)
        accounts = {entry.account for entry in entries if isinstance(entry, data.Open)}
        accounts.update(
            posting.account
            for entry in entries
            if isinstance(entry, data.Transaction)
            for posting in entry.postings
        )
        emit(sorted(accounts))
    else:
        import beanquery

        entries, errors, options = loader.load_file(str(path))
        if errors:
            raise ValueError("\n".join(str(error) for error in errors))
        connection = beanquery.connect(
            "beancount:", entries=entries, errors=errors, options=options
        )
        cursor = connection.execute(args.bql)
        emit(
            {
                "columns": [column.name for column in cursor.description],
                "rows": [
                    [json_value(value) for value in row] for row in cursor.fetchall()
                ],
            }
        )


def json_value(value):
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    return str(value)


def subscriptions(path):
    if not path.exists():
        return []
    with path.open("rb") as file:
        items = tomllib.load(file).get("subscription", [])
    for item in items:
        item["amount"] = Decimal(str(item["amount"]))
        item["next_renewal"] = date_arg(str(item["next_renewal"]))
    return items


def subscription_json(item):
    return {
        **item,
        "amount": str(item["amount"]),
        "next_renewal": item["next_renewal"].isoformat(),
    }


def save_subscriptions(path, items):
    lines = []
    for item in items:
        lines.append("[[subscription]]")
        for key in ("name", "amount", "currency", "period", "next_renewal", "account"):
            lines.append(f"{key} = {json.dumps(str(item[key]), ensure_ascii=False)}")
        lines.append("")
    contents = "\n".join(lines)
    if path.exists() and path.read_text(encoding="utf-8") == contents:
        return False
    path.write_text(contents, encoding="utf-8")
    return True


def sub():
    parser = argparse.ArgumentParser(prog="sub")
    commands = parser.add_subparsers(dest="command", required=True)
    for command in ("add", "update"):
        command_parser = commands.add_parser(command)
        command_parser.add_argument("name")
        required = command == "add"
        command_parser.add_argument("--amount", type=amount_arg, required=required)
        command_parser.add_argument("--currency", type=currency_arg, required=required)
        command_parser.add_argument(
            "--period", choices=("monthly", "yearly", "weekly"), required=required
        )
        command_parser.add_argument("--next-renewal", type=date_arg, required=required)
        command_parser.add_argument("--account", type=account_arg, required=required)
    cancel = commands.add_parser("cancel")
    cancel.add_argument("name")
    commands.add_parser("list")
    args = parser.parse_args()
    path = ledger_dir() / "subscriptions.toml"
    if args.command == "list":
        emit([subscription_json(item) for item in subscriptions(path)])
        return
    with locked_ledger() as directory:
        items = subscriptions(path)
        matches = [item for item in items if item["name"] == args.name]
        if args.command == "add":
            if matches:
                raise ValueError(f"subscription already exists: {args.name}")
            item = {
                key: getattr(args, key)
                for key in (
                    "name",
                    "amount",
                    "currency",
                    "period",
                    "next_renewal",
                    "account",
                )
            }
            items.append(item)
        else:
            if not matches:
                raise ValueError(f"subscription not found: {args.name}")
            item = matches[0]
            if args.command == "cancel":
                items.remove(item)
            else:
                for key in ("amount", "currency", "period", "next_renewal", "account"):
                    value = getattr(args, key)
                    if value is not None:
                        item[key] = value
        if save_subscriptions(path, items):
            commit(
                directory,
                path.name,
                f"{args.command.capitalize()} subscription {args.name}",
            )
    emit(subscription_json(item))


def shift_month(date, offset):
    year, month = divmod(date.year * 12 + date.month - 1 + offset, 12)
    return dt.date(
        year, month + 1, min(date.day, calendar.monthrange(year, month + 1)[1])
    )


def renewals(items, start, end):
    result = []
    for item in items:
        initial = item["next_renewal"]
        index = 0
        while True:
            if item["period"] == "weekly":
                date = initial + dt.timedelta(weeks=index)
            else:
                date = shift_month(
                    initial, index * (12 if item["period"] == "yearly" else 1)
                )
            if date > end:
                break
            if date >= start:
                result.append({**item, "next_renewal": date})
            index += 1
    return sorted(result, key=lambda item: (item["next_renewal"], item["name"]))


def category(account):
    return ":".join(account.split(":")[:2])


def report(months, current_date):
    first = current_date.replace(day=1)
    start = shift_month(first, -max(months - 1, 3))
    totals = defaultdict(Decimal)
    for entry in load_ledger(ledger_dir() / "main.beancount"):
        if (
            not isinstance(entry, data.Transaction)
            or not start <= entry.date <= current_date
        ):
            continue
        for posting in entry.postings:
            if posting.account.startswith("Expenses:"):
                amount = convert.get_cost(posting)
                totals[
                    (
                        entry.date.strftime("%Y-%m"),
                        category(posting.account),
                        amount.currency,
                    )
                ] += amount.number
    items = subscriptions(ledger_dir() / "subscriptions.toml")
    next_month = shift_month(first, 1)
    next_end = shift_month(first, 2) - dt.timedelta(days=1)
    next_renewals = renewals(items, next_month, next_end)
    currencies = {currency for _, _, currency in totals} | {
        item["currency"] for item in next_renewals
    }
    categories = {(cat, currency) for _, cat, currency in totals} | {
        (category(item["account"]), item["currency"]) for item in next_renewals
    }
    previous = [shift_month(first, -i).strftime("%Y-%m") for i in range(1, 4)]
    current = first.strftime("%Y-%m")
    monthly = {}
    for i in range(months - 1, -1, -1):
        month = shift_month(first, -i).strftime("%Y-%m")
        monthly[month] = {
            cat: {
                currency: str(value)
                for (m, c, currency), value in sorted(totals.items())
                if m == month and c == cat
            }
            for cat in sorted({c for m, c, _ in totals if m == month})
        }
    comparison = {
        currency: {
            "current": str(
                sum(
                    (
                        value
                        for (month, _, cur), value in totals.items()
                        if month == current and cur == currency
                    ),
                    Decimal(0),
                )
            ),
            "trailing_mean": str(
                sum(
                    (
                        value
                        for (month, _, cur), value in totals.items()
                        if month in previous and cur == currency
                    ),
                    Decimal(0),
                )
                / 3
            ),
        }
        for currency in sorted(currencies)
    }
    forecast = {}
    for cat, currency in sorted(categories):
        mean = (
            sum((totals[(month, cat, currency)] for month in previous), Decimal(0)) / 3
        )
        renewal_total = sum(
            (
                item["amount"]
                for item in next_renewals
                if category(item["account"]) == cat and item["currency"] == currency
            ),
            Decimal(0),
        )
        forecast.setdefault(cat, {})[currency] = str(mean + renewal_total)
    upcoming = renewals(items, current_date, current_date + dt.timedelta(days=30))
    return {
        "monthly": monthly,
        "comparison": comparison,
        "forecast": forecast,
        "upcoming_renewals": [subscription_json(item) for item in upcoming],
    }


def finance_report():
    parser = argparse.ArgumentParser(prog="finance-report")
    parser.add_argument("--months", type=int, default=6)
    args = parser.parse_args()
    if args.months < 1:
        parser.error("--months must be positive")
    emit(report(args.months, today()))


def markdown_text(value):
    text = " ".join(
        "".join(char if char.isprintable() else " " for char in value).split()
    )
    return re.sub(r"([\\`*_{}\[\]()#+.!|~-])", r"\\\1", html.escape(text, quote=False))


def finance_watch():
    parser = argparse.ArgumentParser(prog="finance-watch")
    parser.parse_args()
    require_hook("FINANCE")
    current_date = today()
    result = report(1, current_date)
    due = renewals(
        subscriptions(ledger_dir() / "subscriptions.toml"),
        current_date,
        current_date + dt.timedelta(days=14),
    )
    lines = ["# Finance status", "", "## Month to date"]
    for currency, values in result["comparison"].items():
        lines.append(
            f"- {markdown_text(currency)}: {values['current']} (trailing mean: {values['trailing_mean']})"
        )
    lines.extend(["", "## Categories"])
    current = result["monthly"][current_date.strftime("%Y-%m")]
    category_amounts = [
        (currency, Decimal(amount), cat)
        for cat, amounts in current.items()
        for currency, amount in amounts.items()
    ]
    for currency, amount, cat in sorted(
        category_amounts, key=lambda item: (item[0], -item[1], item[2])
    ):
        lines.append(f"- {markdown_text(cat)}: {amount} {markdown_text(currency)}")
    lines.extend(["", "## Renewals in the next 14 days"])
    for item in due:
        lines.append(
            f"- {item['next_renewal']}: {markdown_text(item['name'])} — {item['amount']} {markdown_text(item['currency'])}"
        )
    status = life_dir() / "status" / "finance-status.md"
    status.parent.mkdir(parents=True, exist_ok=True)
    status.write_text("\n".join(lines) + "\n", encoding="utf-8")
    state = state_dir() / "finance-watch.json"
    announced = (
        set(json.loads(state.read_text(encoding="utf-8"))) if state.exists() else set()
    )
    pending = [
        item
        for item in due
        if item["next_renewal"] <= current_date + dt.timedelta(days=3)
        and json.dumps(
            [item["name"], item["next_renewal"].isoformat()], ensure_ascii=False
        )
        not in announced
    ]
    for item in pending:
        key = json.dumps(
            [item["name"], item["next_renewal"].isoformat()], ensure_ascii=False
        )
        post_hook(
            "FINANCE", subscription_json(item), hashlib.sha256(key.encode()).hexdigest()
        )
        announced.add(key)
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text(
            json.dumps(sorted(announced), ensure_ascii=False), encoding="utf-8"
        )
    print("\n".join(lines))


def ledger_main():
    run(ledger)


def sub_main():
    run(sub)


def finance_report_main():
    run(finance_report)


def finance_watch_main():
    run(finance_watch)
