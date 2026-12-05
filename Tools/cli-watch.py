#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The watches' bookkeeping: what to watch today, what was found, whom to tell.

WHAT THIS IS
    The logic behind .github/workflows/claude-code-watch.yml, codex-watch.yml
    and their two "Glint adapted" workflows (PLAN 3.9 part 5; the resilience
    design's AL-1 and AL-4), kept here as tested code rather than in YAML:

      release-ref  the latest Glint release tag (vX.Y.Z), or "" - the default
                   branch, until 1.0
      plan         which (CLI version, Glint ref) pairs to watch today: every
                   version a channel serves, against the latest release and,
                   when the default branch differs, against it too; a pair
                   already accepted for that ref is skipped, so a red one runs
                   again every day until a release fixes it
      verdict      a Claude Code watch report -> red, amber or green, with the
                   one-line headline the run summary opens with
      bundle       a folder of per-pair verdict files -> one line of JSON, a
                   job's output
      record       the day's verdicts -> the new state (what was accepted),
                   the run summary, the amber bundle the "Glint adapted"
                   workflow reads - the day's findings and the last bundle's
                   not told yet - and the exit status: 1 when a pair watched
                   against the release is red or could not be watched
      tell         the "Glint adapted" workflow: each amber finding not told
                   before, once - per (engine, version, release) or per docs
                   change - and exit 3 when it told something, so that run
                   fails and its email's subject says "Glint adapted"

    Red and amber reach the owner as failed-run emails from two workflows
    with different names: red every day until fixed, amber once. The pairs
    watched against the default branch are reported and never alert.

    No secrets, no network: the workflows fetch, this reads files. The state
    is a small JSON file the workflows keep in actions/cache - never pushed.

EXIT CODES
    0  done (plan, verdict, bundle, record with nothing red, tell with nothing new)
    1  record: a pair watched against the release is red or blind
    2  usage
    3  tell: something was told
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

if sys.version_info < (3, 9):  # pragma: no cover
    sys.stderr.write("cli-watch: needs Python 3.9 or newer\n")
    raise SystemExit(2)

PROG = "cli-watch"
EXIT_OK, EXIT_RED, EXIT_USAGE, EXIT_TOLD = 0, 1, 2, 3
STATE_FORMAT = 1
#: How many accepted pairs and told findings the state keeps: a few months.
MAX_REMEMBERED = 400
RELEASE_TAG_RE = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
VERSION_RE = re.compile(r"^\d+\.\d+\.\d+(?:-[A-Za-z0-9.]+)?$")
SHA_RE = re.compile(r"^[0-9a-f]{7,40}$")
ENGINES = ("claude", "codex")
ENGINE_NAMES = {"claude": "Claude Code", "codex": "Codex"}
ACCEPTED = {"green", "amber"}
PART_NAMES = {"tier1": "Tier 1, the source as text", "tier2": "Tier 2, the signed release signed out",
              "schema": "the protocol schema", "watch": "the start-up checks"}


class Usage(Exception):
    pass


# --------------------------------------------------------------------------- #
# Files
# --------------------------------------------------------------------------- #


def read_json(path: Optional[str], default: Any) -> Any:
    """A JSON file, or `default` when it is absent, empty or unreadable."""
    if not path:
        return default
    try:
        text = Path(path).read_text(encoding="utf-8")
    except OSError:
        return default
    if not text.strip():
        return default
    try:
        return json.loads(text)
    except ValueError:
        return default


def write_json(path: str, value: Any) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text(json.dumps(value, indent=1, sort_keys=True) + "\n", encoding="utf-8")


def github_output(path: Optional[str], **values: str) -> None:
    """`name=value` lines for $GITHUB_OUTPUT; every value one line."""
    if not path:
        return
    with open(path, "a", encoding="utf-8") as handle:
        for name, value in values.items():
            if "\n" in value or "\r" in value:
                raise Usage("a job output must be one line: %s" % name)
            handle.write("%s=%s\n" % (name, value))


def compact(value: Any) -> str:
    return json.dumps(value, sort_keys=True, separators=(",", ":"))


def load_state(path: Optional[str]) -> Dict[str, Any]:
    state = read_json(path, {})
    if not isinstance(state, dict) or state.get("format") != STATE_FORMAT:
        state = {}
    watched = state.get("watched") if isinstance(state.get("watched"), dict) else {}
    told = state.get("told") if isinstance(state.get("told"), list) else []
    return {"format": STATE_FORMAT,
            "watched": {k: v for k, v in watched.items() if isinstance(k, str) and v in ACCEPTED},
            "told": [t for t in told if isinstance(t, str)]}


def trimmed(state: Dict[str, Any]) -> Dict[str, Any]:
    watched = list(state["watched"].items())[-MAX_REMEMBERED:]
    return {"format": STATE_FORMAT, "watched": dict(watched), "told": state["told"][-MAX_REMEMBERED:]}


# --------------------------------------------------------------------------- #
# release-ref
# --------------------------------------------------------------------------- #


def release_ref(lines: Sequence[str]) -> str:
    """The newest `vX.Y.Z` tag in `git ls-remote --tags --refs` output; ""
    when there is none (before 1.0: the default branch is the release)."""
    best: Optional[Tuple[Tuple[int, int, int], str]] = None
    for line in lines:
        parts = line.split()
        if len(parts) != 2 or not parts[1].startswith("refs/tags/"):
            continue
        tag = parts[1][len("refs/tags/"):]
        match = RELEASE_TAG_RE.match(tag)
        if match:
            key = (int(match.group(1)), int(match.group(2)), int(match.group(3)))
            if best is None or key > best[0]:
                best = (key, tag)
    return best[1] if best else ""


# --------------------------------------------------------------------------- #
# plan
# --------------------------------------------------------------------------- #


def pair_key(engine: str, version: str, ref_key: str) -> str:
    return "%s %s @ %s" % (engine, version, ref_key)


def plan(engine: str, served: Dict[str, List[str]], release: str, default_sha: str, state: Dict[str, Any],
         requested: Optional[str] = None, ready: Optional[Sequence[str]] = None) -> Dict[str, Any]:
    """Today's pairs. `served` maps each version to where it is served (a
    channel, the newest tag, the cask, npm). `ready`: the versions whose
    binary can be fetched today (Codex's release assets come after its
    tag); `None` means all. Only a version the newest tag alone serves waits
    for its asset: one Homebrew or npm already installs is watched, so an
    asset that is not where the watch looks is red - the watch could not
    finish - and never a wait with no end (WATCH-5)."""
    if engine not in ENGINES:
        raise Usage("--engine is claude or codex")
    if release and not RELEASE_TAG_RE.match(release):
        raise Usage("--release is a vX.Y.Z tag or empty, got %r" % release)
    if not SHA_RE.match(default_sha or ""):
        raise Usage("--default-sha is a commit, got %r" % default_sha)
    refs = [("release", release or default_sha, release or "default-%s" % default_sha[:12])]
    if release:
        refs.append(("default", default_sha, "default-%s" % default_sha[:12]))
    if requested:
        if not VERSION_RE.match(requested):
            raise Usage("not a version: %r" % requested)
        served = {requested: ["requested"]}
    entries, skipped, waiting = [], [], []
    for version in sorted(served, key=_version_sort, reverse=True):
        if not VERSION_RE.match(version):
            continue
        if ready is not None and version not in ready and not requested and set(served[version]) <= {"newest tag"}:
            waiting.append(version)
            continue
        for glint, ref, ref_key in refs:
            key = pair_key(engine, version, ref_key)
            entry = {"id": "%s-%s-%s" % (engine, version, glint), "engine": engine, "version": version,
                     "served": sorted(set(served[version])), "glint": glint, "ref": ref, "refKey": ref_key,
                     "key": key}
            if key in state["watched"] and not requested:
                skipped.append(dict(entry, was=state["watched"][key]))
            else:
                entries.append(entry)
    return {"engine": engine, "release": release, "defaultSha": default_sha, "entries": entries,
            "skipped": skipped, "waiting": waiting, "any": bool(entries),
            "versions": sorted({e["version"] for e in entries}, key=_version_sort, reverse=True)}


def _version_sort(version: str) -> Tuple[Any, ...]:
    numbers = re.findall(r"\d+", version)
    return tuple(int(n) for n in numbers[:3])


# --------------------------------------------------------------------------- #
# verdict: a Claude Code watch report, read
# --------------------------------------------------------------------------- #

CLAUDE_ACCEPT = "**Glint would accept this Claude Code.**"
#: The line ClaudeCodeWatch.report prints on a line of its own when Glint
#: accepted this Claude Code by switching something off or skipping something
#: (lane A's `ClaudeCodeWatch.adaptedMarker`, the line Tools/claude-code-watch.sh
#: greps for): amber, whatever else the report says.
ADAPTED_LINE = "**Glint adapted to this Claude Code.**"
#: A line starting with this names what Glint adapted in its own words: the
#: seam this lane offered before lane A's report existed, still read.
ADAPTED_MARK = "**Glint adapted:**"
_BACKTICKED = re.compile(r"`([^`]+)`")
#: What lane A's report says Glint switched off, skipped or went on past,
#: line by line (ClaudeCodeWatch.report's read-mode and act-mode bullets):
#: the bold words, then the words up to where the names end (None: the rest
#: of the line).
_ADAPTED_LINES = (
    ("Leftover built-in tools: **learned**", " into ", "learns the leftover built-in tools %s into --disallowedTools"),
    ("**Comfort flags dropped**", None, "drops the comfort flags %s after a start-up death that named them"),
    ("**Measured capabilities gone, reported, not refused**", " — ",
     "acts go on without the measured capabilities %s"),
    ("**Accepted as they are**", None, "acts accept the built-ins %s as they are"),
)
#: The bold words, and the first number after them.
_ADAPTED_COUNTS = (
    ("**Stray lines skipped:**", "skips %s stray lines (not stream-json, no `type`, or an unasked response)"),
    ("**Hook lines under managed settings:**", "accepts %s hook lines under managed settings as their residue"),
    ("**Connector status words Glint does not know**", "reads %s connector status words it does not know as pending"),
)
#: The bold words alone.
_ADAPTED_FLAGS = (
    ("**A model id in a form Glint does not read**", "acts go on past a model id in a form Glint does not read"),
)


def _names_after(line: str, start: str, end: Optional[str]) -> List[str]:
    """The backticked names after `start` in `line`, up to `end` when given."""
    rest = line.split(start, 1)[1]
    if end is not None and end in rest:
        rest = rest.split(end, 1)[0]
    return _BACKTICKED.findall(rest)


def _section(report: str, title: str) -> List[str]:
    lines, inside = [], False
    for line in report.splitlines():
        if line.startswith("## "):
            inside = line[3:].strip().startswith(title)
            continue
        if inside and line.strip():
            lines.append(line.strip())
    return lines


def claude_verdict(report: str, version: str, served: Sequence[str], glint: str) -> Dict[str, Any]:
    where = " (%s)" % ", ".join(served) if served else ""
    name = "Claude Code %s%s" % (version, where)
    if CLAUDE_ACCEPT not in report:
        why = [line[2:] for line in _section(report, "Why it is red") if line.startswith("- ")]
        reason = why[0] if why else ("no report was written: the watch did not get as far as running it"
                                     if not report.strip() else "the report does not say Glint would accept it")
        return {"engine": "claude", "version": version, "glint": glint, "verdict": "red",
                "headline": "%s: %s" % (name, reason.rstrip(".")) + ".", "reasons": why or [reason], "report": report}
    signals: List[str] = []
    marked = False
    for line in report.splitlines():
        if line.strip() == ADAPTED_LINE:
            marked = True
        if line.startswith(ADAPTED_MARK):
            signals.append(line[len(ADAPTED_MARK):].strip().rstrip("."))
    for line in report.splitlines():
        for start, end, words in _ADAPTED_LINES:
            if start in line:
                signals.append(words % ", ".join(_names_after(line, start, end) or ["?"]))
        for start, words in _ADAPTED_COUNTS:
            if start in line:
                count = re.search(r"(\d+)", line.split(start, 1)[1])
                signals.append(words % (count.group(1) if count else "some"))
        for start, words in _ADAPTED_FLAGS:
            if start in line:
                signals.append(words)
        if "**New since" in line:
            # The names between "**New since <version>:**" and the dash that
            # begins lane A's advice, never the advice's own code words.
            rest = line.split("**New since", 1)[1]
            rest = rest.split(":**", 1)[1] if ":**" in rest else rest
            new = _BACKTICKED.findall(rest.split(" — ", 1)[0])
            if new:
                signals.append("learns built-in plugins %s on each launch" % ", ".join(new))
        if "**missing**" in line:
            missing = _BACKTICKED.findall(line.split("**missing**", 1)[1])
            signals.append("a measured capability is missing (%s)" % ", ".join(missing or ["?"]))
        if "**not answered locally**" in line:
            signals.append("`/config thinking=false` is not answered locally, so Glint stops sending it")
    unknown = _section(report, "init keys Glint does not know")
    if unknown and unknown[0] != "- None.":
        signals.append("init keys Glint does not know: %s" % ", ".join(_BACKTICKED.findall(" ".join(unknown))))
    signals = list(dict.fromkeys(signals))
    if marked and not signals:
        signals.append("Glint adapted to this Claude Code (the report says what)")
    if signals:
        return {"engine": "claude", "version": version, "glint": glint, "verdict": "amber",
                "headline": "%s: Glint adapted - %s." % (name, "; ".join(signals)), "adapted": signals,
                "report": report}
    return {"engine": "claude", "version": version, "glint": glint, "verdict": "green",
            "headline": "%s: Glint would accept it with nothing to adapt." % name, "report": report}


# --------------------------------------------------------------------------- #
# record
# --------------------------------------------------------------------------- #


def _verdicts_for(entry: Dict[str, Any], bundles: Sequence[Dict[str, Any]]) -> Dict[str, Dict[str, Any]]:
    found: Dict[str, Dict[str, Any]] = {}
    for bundle in bundles:
        item = bundle.get(entry["id"]) if isinstance(bundle, dict) else None
        if isinstance(item, dict):
            for part, verdict in item.items():
                if isinstance(verdict, dict):
                    found[part] = verdict
    return found


def required_parts(entry: Dict[str, Any]) -> List[str]:
    return ["tier1", "tier2"] if entry["engine"] == "codex" else ["watch"]


def judge(entry: Dict[str, Any], parts: Dict[str, Dict[str, Any]]) -> Tuple[str, List[str]]:
    """The pair's verdict from its parts, and the headlines that make it."""
    missing = [p for p in required_parts(entry) if p not in parts]
    colours = {p: (v.get("verdict") if v.get("verdict") in ("green", "amber", "red") else "red")
               for p, v in parts.items()}
    lines = []
    for part in sorted(parts):
        headline = parts[part].get("headline")
        if isinstance(headline, str) and headline:
            lines.append(headline)
    if missing:
        lines.insert(0, "%s %s: the watch could not finish (%s did not report)." % (
            ENGINE_NAMES[entry["engine"]], entry["version"], ", ".join(missing)))
        return "red", lines
    if "red" in colours.values():
        reds = [parts[p].get("headline", "") for p, c in sorted(colours.items()) if c == "red"]
        return "red", reds + [l for l in lines if l not in reds]
    if "amber" in colours.values():
        ambers = [parts[p].get("headline", "") for p, c in sorted(colours.items()) if c == "amber"]
        return "amber", ambers
    return "green", lines


def carried(previous_amber: Optional[Dict[str, Any]], engine: str, told: Sequence[str],
            today: Sequence[str]) -> List[Dict[str, Any]]:
    """The findings of an earlier amber bundle not told yet (WATCH-3). A
    finding is in one bundle only - the run that found it accepts its pair,
    so no later run finds it again - while every run saves a new bundle and
    "Glint adapted" reads the newest: each untold one is carried into the
    next, until `told` (what "Glint adapted" kept) names it. Today's finding
    for the same key wins."""
    if not isinstance(previous_amber, dict) or previous_amber.get("engine") != engine:
        return []
    kept: List[Dict[str, Any]] = []
    seen = set(told) | set(today)
    for item in previous_amber.get("items") or []:
        if not isinstance(item, dict) or not isinstance(item.get("tellKey"), str) or item["tellKey"] in seen:
            continue
        seen.add(item["tellKey"])
        kept.append({"tellKey": item["tellKey"],
                     "headline": item["headline"] if isinstance(item.get("headline"), str) else item["tellKey"],
                     "lines": [l for l in item.get("lines") or [] if isinstance(l, str)],
                     "reports": [r for r in item.get("reports") or [] if isinstance(r, str)]})
    return kept


def record(plan_doc: Dict[str, Any], state: Dict[str, Any], bundles: Sequence[Dict[str, Any]],
           docs: Optional[Dict[str, Any]] = None, previous_amber: Optional[Dict[str, Any]] = None,
           told: Sequence[str] = ()) -> Dict[str, Any]:
    engine = plan_doc.get("engine", "?")
    results = []
    for entry in plan_doc.get("entries", []):
        verdict, lines = judge(entry, _verdicts_for(entry, bundles))
        parts = _verdicts_for(entry, bundles)
        results.append({"entry": entry, "verdict": verdict, "lines": lines,
                        "parts": [(p, parts[p]["report"]) for p in sorted(parts) if isinstance(parts[p].get("report"), str)]})
    new_state = {"format": STATE_FORMAT, "watched": dict(state["watched"]), "told": list(state["told"])}
    for result in results:
        if result["verdict"] in ACCEPTED:
            new_state["watched"][result["entry"]["key"]] = result["verdict"]
    release = [r for r in results if r["entry"]["glint"] == "release"]
    default = [r for r in results if r["entry"]["glint"] == "default"]
    reds = [r for r in release if r["verdict"] == "red"]
    ambers = [r for r in release if r["verdict"] == "amber"]
    amber_items = [{"tellKey": r["entry"]["key"], "headline": r["lines"][0] if r["lines"] else r["entry"]["key"],
                    "lines": r["lines"], "reports": [report for _, report in r["parts"]]} for r in ambers]
    if docs and docs.get("verdict") == "amber" and isinstance(docs.get("tellKey"), str):
        amber_items.append({"tellKey": docs["tellKey"], "headline": docs.get("headline", "The docs changed."),
                            "lines": [docs.get("headline", "")], "reports": [docs.get("report", "")]})
    left = carried(previous_amber, engine, told, [i["tellKey"] for i in amber_items])
    name = ENGINE_NAMES.get(engine, engine)
    if reds:
        first = "Stopped: " + reds[0]["lines"][0] + (" (and %d more red)" % (len(reds) - 1) if len(reds) > 1 else "")
    elif amber_items:
        first = "Glint adapted (told once, by \"%s watch: Glint adapted\"): %s" % (name, amber_items[0]["headline"])
    elif results:
        first = "Nothing stopped: " + "; ".join(r["lines"][0] for r in release if r["lines"])
    elif plan_doc.get("waiting"):
        waiting = plan_doc["waiting"]
        first = ("Waiting: %s %s %s only tagged so far, %s macOS package not yet downloadable, so %s tried again "
                 "tomorrow; nothing else new to watch." % (name, ", ".join(waiting), "is" if len(waiting) == 1 else "are",
                                                           "its" if len(waiting) == 1 else "their",
                                                           "it is" if len(waiting) == 1 else "they are"))
    else:
        first = "Nothing new to watch: every %s version served today was already watched against this Glint." % name
    summary = [first, ""]
    for title, group in (("Against the latest Glint release (%s)" % (plan_doc.get("release") or "the default branch"),
                          release),
                         ("Against the default branch (reported, never alerts)", default)):
        if not group:
            continue
        summary += ["## " + title, ""]
        for result in group:
            summary.append("- **%s** %s %s (served by %s): %s" % (
                result["verdict"], name, result["entry"]["version"], ", ".join(result["entry"]["served"]),
                result["lines"][0] if result["lines"] else ""))
        summary.append("")
    for result in release + default:
        for part, report in result["parts"]:
            summary += ["<details><summary>%s %s against the %s: %s</summary>" % (
                name, result["entry"]["version"], "release" if result["entry"]["glint"] == "release"
                else "default branch", PART_NAMES.get(part, part)), "", report.strip(), "", "</details>", ""]
    if docs and docs.get("report"):
        summary += ["## The docs", "", docs["report"].strip(), ""]
    skipped = plan_doc.get("skipped", [])
    if skipped:
        summary += ["Already watched against this Glint, so not run again: %s." % ", ".join(
            "%s (%s)" % (s["version"], s["refKey"]) for s in skipped), ""]
    if plan_doc.get("waiting"):
        summary += ["Not yet downloadable, so tried again tomorrow: %s." % ", ".join(plan_doc["waiting"]), ""]
    if left:
        summary += ["Not told yet, so left again for \"%s watch: Glint adapted\": %s." % (
            name, ", ".join(i["tellKey"] for i in left)), ""]
    return {"state": trimmed(new_state), "summary": "\n".join(summary).rstrip() + "\n",
            "amber": {"engine": engine, "items": (amber_items + left)[:MAX_REMEMBERED]}, "red": bool(reds),
            "headline": first}


# --------------------------------------------------------------------------- #
# tell
# --------------------------------------------------------------------------- #


def tell(amber: Dict[str, Any], state: Dict[str, Any]) -> Dict[str, Any]:
    items = [i for i in (amber.get("items") or []) if isinstance(i, dict) and isinstance(i.get("tellKey"), str)]
    new = [i for i in items if i["tellKey"] not in state["told"]]
    new_state = {"format": STATE_FORMAT, "watched": dict(state["watched"]),
                 "told": list(state["told"]) + [i["tellKey"] for i in new]}
    if not new:
        return {"state": trimmed(new_state), "told": [], "summary": "Nothing new that Glint adapted to.\n"}
    first = "Glint adapted: " + new[0]["headline"] + (" (and %d more)" % (len(new) - 1) if len(new) > 1 else "")
    summary = [first, "", "Glint keeps working on these. Each is told once; fold what it learned into a release "
               "when convenient (ENGINES 4.10, 4.14).", ""]
    for item in new:
        summary += ["## " + item["tellKey"], ""] + ["- %s" % line for line in item.get("lines") or [] if line] + [""]
        for report in item.get("reports") or []:
            if report:
                summary += [report.strip(), ""]
    return {"state": trimmed(new_state), "told": [i["tellKey"] for i in new],
            "summary": "\n".join(summary).rstrip() + "\n"}


# --------------------------------------------------------------------------- #
# The command line
# --------------------------------------------------------------------------- #


def parse_served(engine: str, args: argparse.Namespace) -> Dict[str, List[str]]:
    served: Dict[str, List[str]] = {}
    if engine == "claude":
        for item in args.channel or []:
            channel, sep, version = item.partition("=")
            if not sep or channel not in ("latest", "stable"):
                raise Usage("--channel takes latest=VERSION or stable=VERSION, got %r" % item)
            if VERSION_RE.match(version.strip()):
                served.setdefault(version.strip(), []).append(channel)
    else:
        doc = read_json(args.versions, None)
        if not isinstance(doc, dict) or not isinstance(doc.get("watch"), list):
            if not args.requested:
                raise Usage("--versions needs codex-watch-source.py versions' JSON")
            doc = {"watch": []}
        for version in doc["watch"]:
            if not isinstance(version, str):
                continue
            where = [label for label, key in (("newest tag", "newest"), ("Homebrew", "brew"), ("npm", "npm"))
                     if doc.get(key) == version]
            served[version] = where or ["served"]
    return served


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog=PROG, description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    ref = sub.add_parser("release-ref")
    ref.add_argument("--tags", required=True, help="git ls-remote --tags --refs output")
    p = sub.add_parser("plan")
    p.add_argument("--engine", required=True, choices=ENGINES)
    p.add_argument("--channel", action="append", help="claude: latest=VERSION, stable=VERSION")
    p.add_argument("--versions", help="codex: codex-watch-source.py versions' JSON")
    p.add_argument("--ready", help="codex: a file of the versions whose release asset is there, one a line")
    p.add_argument("--release", default="")
    p.add_argument("--default-sha", required=True)
    p.add_argument("--state")
    p.add_argument("--requested", default="")
    p.add_argument("--out", required=True)
    p.add_argument("--github-output", help="also write plan= and any= lines here")
    e = sub.add_parser("entries", help="a plan's pairs as tab-separated lines: id, version, glint, served")
    e.add_argument("--plan", required=True)
    v = sub.add_parser("verdict")
    v.add_argument("--claude-report", required=True)
    v.add_argument("--version", required=True)
    v.add_argument("--served", default="")
    v.add_argument("--glint", default="release")
    v.add_argument("--out", required=True)
    b = sub.add_parser("bundle")
    b.add_argument("--dir", required=True, help="files named <entry id>.<part>.json, and their .md reports")
    b.add_argument("--github-output", help="also write a bundle= line here")
    r = sub.add_parser("record")
    r.add_argument("--plan", required=True)
    r.add_argument("--state")
    r.add_argument("--bundle", action="append", default=[])
    r.add_argument("--docs")
    r.add_argument("--previous-amber", help="the newest earlier amber bundle: its findings not told yet are carried")
    r.add_argument("--told", help="what \"Glint adapted\" told, its state file: those are not carried")
    r.add_argument("--out-state", required=True)
    r.add_argument("--amber", required=True)
    r.add_argument("--summary", required=True)
    t = sub.add_parser("tell")
    t.add_argument("--amber")
    t.add_argument("--state")
    t.add_argument("--out-state", required=True)
    t.add_argument("--summary", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "release-ref":
            print(release_ref(Path(args.tags).read_text(encoding="utf-8").splitlines()))
            return EXIT_OK
        if args.command == "plan":
            ready = None
            if args.ready:
                ready = [l.strip() for l in Path(args.ready).read_text(encoding="utf-8").splitlines() if l.strip()]
            doc = plan(args.engine, parse_served(args.engine, args), args.release.strip(), args.default_sha.strip(),
                       load_state(args.state), args.requested.strip() or None, ready)
            write_json(args.out, doc)
            github_output(args.github_output, plan=compact(doc), any="true" if doc["any"] else "false")
            print(compact(doc))
            return EXIT_OK
        if args.command == "entries":
            doc = read_json(args.plan, None)
            if not isinstance(doc, dict):
                raise Usage("--plan is plan's JSON")
            for entry in doc.get("entries", []):
                fields = [entry.get("id", ""), entry.get("version", ""), entry.get("glint", ""),
                          ",".join(entry.get("served", []))]
                if all(isinstance(f, str) and re.fullmatch(r"[A-Za-z0-9.,_ -]*", f) for f in fields):
                    print("\t".join(fields))
            return EXIT_OK
        if args.command == "verdict":
            try:
                report = Path(args.claude_report).read_text(encoding="utf-8")
            except OSError:
                report = ""
            served = [s for s in args.served.split(",") if s]
            doc = claude_verdict(report, args.version, served, args.glint)
            write_json(args.out, doc)
            print(doc["headline"])
            return EXIT_OK
        if args.command == "bundle":
            out: Dict[str, Dict[str, Any]] = {}
            folder = Path(args.dir)
            for path in sorted(folder.glob("*.json")) if folder.is_dir() else []:
                stem = path.name[:-len(".json")]
                entry, _, part = stem.rpartition(".")
                value = read_json(str(path), None)
                if entry and part and isinstance(value, dict):
                    # A report beside it, <id>.<part>.md, rides along.
                    report = path.with_name(stem + ".md")
                    if report.is_file() and not isinstance(value.get("report"), str):
                        value["report"] = report.read_text(encoding="utf-8", errors="replace")
                    out.setdefault(entry, {})[part] = value
            github_output(args.github_output, bundle=compact(out))
            print(compact(out))
            return EXIT_OK
        if args.command == "record":
            plan_doc = read_json(args.plan, None)
            if not isinstance(plan_doc, dict):
                raise Usage("--plan is plan's JSON")
            bundles = [read_json(path, {}) for path in args.bundle]
            docs = read_json(args.docs, None)
            # Read before anything is written: --previous-amber may be the --amber path.
            previous = read_json(args.previous_amber, None)
            result = record(plan_doc, load_state(args.state), bundles, docs if isinstance(docs, dict) else None,
                            previous if isinstance(previous, dict) else None, load_state(args.told)["told"])
            write_json(args.out_state, result["state"])
            write_json(args.amber, result["amber"])
            Path(args.summary).write_text(result["summary"], encoding="utf-8")
            print(result["headline"])
            return EXIT_RED if result["red"] else EXIT_OK
        if args.command == "tell":
            amber = read_json(args.amber, {})
            result = tell(amber if isinstance(amber, dict) else {}, load_state(args.state))
            write_json(args.out_state, result["state"])
            Path(args.summary).write_text(result["summary"], encoding="utf-8")
            print(result["summary"].splitlines()[0])
            return EXIT_TOLD if result["told"] else EXIT_OK
    except Usage as error:
        sys.stderr.write("%s: %s\n" % (PROG, error))
        return EXIT_USAGE
    return EXIT_USAGE


if __name__ == "__main__":
    sys.exit(main())
