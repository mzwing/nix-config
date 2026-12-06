"""Disable magpie models that error or whose number fingerprint isn't the model they claim to be.

Run on a timer by the software/ai/magpie feature, with the JSON config it generates. Each model is asked through magpie's own gateway, ranked by lm-detector's fpd against its reference bank, and disabled with `magpie model disable` after two failing rounds, or one where it errored. Models disabled here are kept in the state directory and tried again on every run, so a relay that serves the real model again gets it back. Every disable, and every later verdict on a disabled model, also goes to mzwing's Telegram through software/server/telegram-relay.
"""

import json
import re
import subprocess
import sys
import urllib.error
import urllib.request
from fnmatch import fnmatchcase
from html import escape
from pathlib import Path
from typing import Any, NamedTuple

# Names these calls in magpie's Usage; the loopback gateway takes any key.
KEY = "magpie-verify"
# The reference bank was sampled at low effort.
FPD_ARGS = ["-k", KEY, "-a", "cc", "-e", "low", "--json"]
STATE = Path.home() / ".local/state/magpie-verify"

# Variants providers append to a model id, stripped one at a time until it names a bank identity.
SUFFIX = re.compile(
    r"(@\d+[km]|-\d+[km]|:free|-\d{8}|-\d{4}"
    r"|-(max|high|medium|low|minimal|none|priority|fast|thinking|tiered))$"
)
# Providers write claude-opus-5-5 where the bank writes claude-opus-5.5.
DASHED_VERSION = re.compile(r"(?<=[a-z]-)(\d+)-(\d+)(?=-|$)")
# deepseek-v4-pro-0813 is a dated snapshot of deepseek-v4-pro.
SNAPSHOT = re.compile(r"-\d{4}$")
ALERT_VERDICTS = {
    "disabled": ("🔴", "已禁用"),
    "kept off": ("🟠", "仍禁用"),
    "restored": ("🟢", "已恢复"),
    "released": ("⚪", "不再检测"),
}


class Detail(NamedTuple):
    text: str
    html: str


def quote_detail(label: str, body: str) -> Detail:
    trimmed = body if len(body) <= 1500 else f"{body[:1500]}…"
    tag = (
        "blockquote expandable"
        if len(trimmed) > 160 or "\n" in trimmed
        else "blockquote"
    )
    return Detail(
        f"{label}：{body}",
        f"<{tag}><b>{label}：</b>{escape(trimmed, quote=False)}</blockquote>",
    )


def identity(model: str, bank: set[str], aliases: dict[str, str]) -> str | None:
    name = model.rsplit("/", 1)[-1].lower()
    while True:
        for candidate in (name, DASHED_VERSION.sub(r"\1.\2", name)):
            candidate = aliases.get(candidate, candidate)
            if candidate in bank:
                return candidate
        stripped = SUFFIX.sub("", name)
        if stripped == name:
            return None
        name = stripped


def model_excluded(model: str, claimed: str | None, patterns: list[str]) -> bool:
    names = (model.rsplit("/", 1)[-1].lower(), claimed)
    return any(
        name is not None and fnmatchcase(name, pattern)
        for name in names
        for pattern in patterns
    )


def served(gateway: str) -> list[str]:
    request = urllib.request.Request(
        f"{gateway}/models", headers={"Authorization": f"Bearer {KEY}"}
    )
    with urllib.request.urlopen(request) as response:
        rows = json.load(response)["data"]
    # Routing groups, and the bare ids bareModelIDs adds, don't start with their owner's id.
    return [row["id"] for row in rows if row["id"].startswith(row["owned_by"] + "/")]


def check(
    config: dict[str, Any], model: str, claimed: str
) -> tuple[str, dict[str, Any] | None, Detail]:
    """One fpd round: its verdict, its report, and what it found. The verdict is error when the model fails any sample, and inconclusive when fpd couldn't rank the round otherwise."""
    try:
        run = subprocess.run(
            [config["fpd"], *FPD_ARGS, "-b", config["gateway"], "-m", model],
            capture_output=True,
            # fpd exits 1 for a round it couldn't rank; its JSON still says why.
            check=False,
            text=True,
            # A relay can hold a stream open forever once its first byte is in.
            timeout=600,
        )
    except subprocess.TimeoutExpired:
        return "error", None, quote_detail("出错", "fpd 超过 10 分钟没有完成")
    if not run.stdout:
        return (
            "inconclusive",
            None,
            quote_detail("无法判定", run.stderr.strip() or "fpd 未输出检测结果"),
        )
    report = json.loads(run.stdout)
    round_ = report["rounds"][0]
    errors = [s["error"] for s in round_["samples"] if s.get("error")]
    if errors:
        return "error", report, quote_detail("出错", errors[0])
    analysis = round_["analysis"]
    if analysis["probability_status"] != "reference_calibrated":
        return (
            "inconclusive",
            report,
            quote_detail("无法判定", analysis["evidence"]["reason"]),
        )
    base = SNAPSHOT.sub("", claimed)
    results = analysis["results"]
    share = sum(
        r["probability"] for r in results if SNAPSHOT.sub("", r["model"]) == base
    )
    top = results[0]
    expected = config["threshold"]
    return (
        "ok" if share >= expected else "fake",
        report,
        Detail(
            f"声称：{claimed}，置信度 {share:.0%}（预期 ≥{expected:.0%}）\n"
            f"最像：{top['model']}，{top['probability']:.0%}",
            f"声称：<code>{escape(claimed, quote=False)}</code> · "
            f"置信度 <b>{share:.0%}</b>（预期 ≥{expected:.0%}）\n"
            f"最像：<code>{escape(top['model'], quote=False)}</code> · "
            f"<b>{top['probability']:.0%}</b>",
        ),
    )


def judge(
    config: dict[str, Any], model: str, claimed: str, rounds: int
) -> tuple[str, list[dict[str, Any] | None], Detail]:
    """Up to rounds fpd rounds, stopping at the first that isn't fake."""
    reports = []
    for _ in range(rounds):
        verdict, report, found = check(config, model, claimed)
        reports.append(report)
        if verdict != "fake":
            return verdict, reports, found
    return "fake", reports, found


def magpie(config: dict[str, Any], verb: str, model: str) -> None:
    subprocess.run(
        [config["magpie"], "model", verb, model], check=True, stdout=subprocess.DEVNULL
    )


def disabled_models(config: dict[str, Any]) -> set[str]:
    run = subprocess.run(
        [config["magpie"], "model", "disabled"],
        capture_output=True,
        check=True,
        text=True,
    )
    entries = (
        line.split(" · ", 1) for line in run.stdout.splitlines() if " · " in line
    )
    return {
        hit.lower()
        for _, hits in entries
        for hit in hits.split(", ")
        if hit != "matches no model magpie serves now"
    }


def disable(
    config: dict[str, Any], model: str, reports: list[dict[str, Any] | None]
) -> None:
    magpie(config, "disable", model)
    state = STATE / f"{model.replace('/', '--')}.json"
    state.write_text(json.dumps({"model": model, "reports": reports}, indent=2))


def log(verdict: str, model: str, found: str) -> None:
    # Under systemd stdout is a pipe, and print would hold back a whole run's lines.
    print(f"{verdict:<12} {model}  {found}".replace("\n", "；"), flush=True)


def alert(config: dict[str, Any], verdict: str, model: str, found: Detail) -> None:
    log(verdict, model, found.text)
    badge, title = ALERT_VERDICTS[verdict]
    host = escape(config["host"], quote=False)
    body = (
        f"{badge} <b>{title}</b> · <code>{host}</code>\n"
        f"模型：<code>{escape(model, quote=False)}</code>\n"
        f"{found.html}"
    ).encode()
    chats = [""] + [
        chat
        for prefix, chat in config["providerChats"].items()
        if model.startswith(prefix)
    ]
    for chat in chats:
        try:
            request = urllib.request.Request(
                f"{config['notify']}/{chat}",
                data=body,
                headers={"Content-Type": "text/html; charset=utf-8"},
            )
            urllib.request.urlopen(request, timeout=30).close()
        except urllib.error.URLError as error:
            print(
                f"telegram relay failed for chat {chat or 'default'}: {error}",
                flush=True,
            )


def release(config: dict[str, Any], path: Path, model: str, reason: str) -> None:
    path.unlink()
    alert(
        config,
        "released",
        model,
        Detail(reason, f"原因：{escape(reason, quote=False)}"),
    )


def main() -> None:
    config = json.loads(Path(sys.argv[1]).read_text())
    bank = {m["id"] for m in json.loads(Path(config["bank"]).read_text())["models"]}
    excluded_providers = set(config["excludeProviders"])
    excluded_models = [p.lower() for p in config["excludeModels"]]
    STATE.mkdir(parents=True, exist_ok=True)
    models = served(config["gateway"])
    known = {model.lower() for model in models} | disabled_models(config)
    disabled_this_run = set()

    # The gateway refuses a disabled model before any upstream call, so each one disabled here is let back in for its round.
    retested = set()
    for path in sorted(STATE.glob("*.json")):
        model = json.loads(path.read_text())["model"]
        magpie(config, "enable", model)
        if model.lower() not in known:
            release(config, path, model, "magpie 已不再提供它")
            continue
        if model.split("/", 1)[0] in excluded_providers:
            release(config, path, model, "它的供应商已被排除")
            continue
        retested.add(model)
        claimed = identity(model, bank, config["aliases"])
        if model_excluded(model, claimed, excluded_models):
            release(config, path, model, "它已被排除")
            continue
        if claimed is None:
            release(config, path, model, "lmfpd 参考库里已没有它")
            continue
        verdict, reports, found = judge(config, model, claimed, 1)
        if verdict == "ok":
            path.unlink()
            alert(config, "restored", model, found)
        else:
            disable(config, model, reports)
            disabled_this_run.add(model.lower())
            alert(config, "kept off", model, found)

    for model in models:
        if model.split("/", 1)[0] in excluded_providers or model in retested:
            continue
        if model.lower() in disabled_this_run:
            log("skipped", model, "disabled through a case variant")
            continue
        claimed = identity(model, bank, config["aliases"])
        if model_excluded(model, claimed, excluded_models):
            continue
        if claimed is None:
            log("skipped", model, "not in the reference bank")
            continue
        verdict, reports, found = judge(config, model, claimed, 2)
        if verdict in ("fake", "error"):
            disable(config, model, reports)
            disabled_this_run.add(model.lower())
            alert(config, "disabled", model, found)
        else:
            log(verdict, model, found.text)


if __name__ == "__main__":
    main()
