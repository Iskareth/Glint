#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The Claude Code reader: what Anthropic's docs and changelog say changed,
where it touches what Glint passes or reads (the resilience design's AL-3 and
CA-12, docs/handoff/research/2026-11-26-cli-resilience/).

WHAT THIS IS
    The signed-out Claude Code watch runs Glint's start-up checks, so it sees
    what a CLI reports about itself - never a permission request, a turn or
    an organisation's managed settings. This reads the words around them,
    once a day, as text:

      pages      the CLI reference, permissions, headless, settings, the
                 settings reference and managed settings
                 (code.claude.com/docs/en/<page>.md) - diffed against
                 yesterday's copy
      changelog  the lines added to anthropics/claude-code's CHANGELOG.md
      Glint's    the flags Glint's two recipes pass, read from the Glint
      words      tree's ClaudeRecipe.swift and ActRecipe.swift, and the init
                 fields, settings keys, variables and commands it reads or
                 sends (GLINT_TERMS)

    A changed page line or a new changelog line that names one of Glint's
    words is amber: the owner is told once ("Claude Code watch: Glint
    adapted"), with the lines. Every other changed page line is listed in the
    run's summary and never alerts - the changelog's MCP and plugin noise
    above all. A macOS managed-settings location the docs name that
    ActRules.managedPolicyPaths does not check is amber too (CA-12: until it
    is added, Always allow could answer an organisation's ask there).

    The first run keeps a copy and says nothing. Copies live in --state-dir,
    which the workflow keeps in actions/cache; nothing is pushed.

WHAT IT NEVER DOES
    It runs no CLI and needs no account. Nothing it reads is executed.

EXIT CODES
    0  done (green or amber: the verdict file says which)
    2  usage
    4  a page could not be read: the verdict says which, amber, told once per
       distinct failure, and yesterday's copies are kept
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple

if sys.version_info < (3, 9):  # pragma: no cover
    sys.stderr.write("claude-docs-watch: needs Python 3.9 or newer\n")
    raise SystemExit(2)

PROG = "claude-docs-watch"
REPO_ROOT = Path(__file__).resolve().parent.parent
EXIT_OK, EXIT_USAGE, EXIT_BLIND = 0, 2, 4
DOCS = "https://code.claude.com/docs/en/%s.md"
PAGES = ("cli-reference", "permissions", "headless", "settings", "settings-reference", "managed-settings")
CHANGELOG = "changelog"
CHANGELOG_URL = "https://raw.githubusercontent.com/anthropics/claude-code/main/CHANGELOG.md"
FETCH_TIMEOUT_S = 30
MAX_BYTES = 4 * 1024 * 1024
MAX_LISTED = 40

RECIPES = (Path("Packages/GlintEngines/Sources/GlintEngines/Claude/ClaudeRecipe.swift"),
           Path("Packages/GlintEngines/Sources/GlintEngines/Claude/ActRecipe.swift"))
ACT_RULES = Path("Packages/GlintEngines/Sources/GlintEngines/Act/ActRules.swift")

#: What Glint reads or sends beyond its argv: the init's fields
#: (StreamJSONMessage, ActInvariant), the control protocol's words, the
#: settings keys and variables the recipes set, and its two local commands.
#: Distinctive words only - "tools" or "plugins" alone would match every
#: changelog entry.
GLINT_TERMS = (
    "apiKeySource", "claude_code_version", "mcp_servers", "permissionMode", "memory_paths", "output_style",
    "local_command", "num_turns", "duration_api_ms", "can_use_tool", "control_request", "control_response",
    "interrupt_receipt_v1", "stream_event", "tool_use", "server_tool_use", "tool_result", "content_block_start",
    "system/init", "stream-json", "enabledPlugins", "disableAllHooks", "autoMemoryEnabled",
    "CLAUDE_CONFIG_DIR", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "CLAUDE_CODE_SKIP_PROMPT_HISTORY",
    "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "EndConversation", "/clear", "/config", "elicitation",
    "managed-settings.json", "com.anthropic.claudecode",
)


class Blind(Exception):
    pass


class Usage(Exception):
    pass


# --------------------------------------------------------------------------- #
# Glint's words
# --------------------------------------------------------------------------- #


def glint_flags(glint: Path) -> List[str]:
    """Every `--flag` string literal in Glint's two recipes."""
    flags: Set[str] = set()
    for rel in RECIPES:
        try:
            text = (glint / rel).read_text(encoding="utf-8")
        except OSError as error:
            raise Blind("cannot read %s (%s)" % (rel, error.strerror or error))
        flags.update(re.findall(r'"(--[a-z][a-zA-Z-]*)"', text))
    if "--tools" not in flags or "--settings" not in flags:
        raise Blind("Glint's recipes read back without --tools and --settings: their shape changed")
    return sorted(flags)


def glint_managed_paths(glint: Path) -> List[str]:
    """ActRules.managedPolicyPaths' literals, `\\(user)` as `{user}`."""
    try:
        text = (glint / ACT_RULES).read_text(encoding="utf-8")
    except OSError as error:
        raise Blind("cannot read %s (%s)" % (ACT_RULES, error.strerror or error))
    match = re.search(r"func managedPolicyPaths\(user: String\) -> \[String\] \{(.*?)\n    \}", text, re.S)
    if not match:
        raise Blind("ActRules.managedPolicyPaths read back empty: its shape changed")
    paths = [p.replace("\\(user)", "{user}") for p in re.findall(r'"([^"]+)"', match.group(1))]
    if not paths:
        raise Blind("ActRules.managedPolicyPaths holds no path")
    return paths


def terms(glint: Path) -> List[str]:
    return glint_flags(glint) + list(GLINT_TERMS)


def named(line: str, words: Sequence[str]) -> List[str]:
    """The words of Glint's that `line` names, whole: `--tools` is not
    `--tools-x`, `/clear` is not `/clearly`."""
    found = []
    for word in words:
        pattern = r"(?<![A-Za-z0-9_-])%s(?![A-Za-z0-9_-])" % re.escape(word)
        if re.search(pattern, line):
            found.append(word)
    return found


# --------------------------------------------------------------------------- #
# Reading and diffing
# --------------------------------------------------------------------------- #


def fetch(url: str) -> str:
    request = urllib.request.Request(url, headers={"User-Agent": "glint-claude-docs-watch"})
    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT_S) as response:  # noqa: S310 - fixed https URLs
            data = response.read(MAX_BYTES + 1)
    except (urllib.error.URLError, OSError) as error:
        raise Blind("could not read %s (%s)" % (url, getattr(error, "reason", error)))
    if len(data) > MAX_BYTES:
        raise Blind("%s is larger than %d bytes" % (url, MAX_BYTES))
    return data.decode("utf-8", "replace")


def lines_of(text: str) -> List[str]:
    """A page's lines, stripped and with runs of spaces collapsed; blank
    lines and fence markers left out, so a re-wrap is not a change."""
    out = []
    for raw in text.splitlines():
        line = re.sub(r"\s+", " ", raw.strip())
        if line and not line.startswith("```"):
            out.append(line)
    return out


def diff(old: Sequence[str], new: Sequence[str]) -> Tuple[List[str], List[str]]:
    """Lines added and removed, each in its own page's order; a line that
    only moved is neither."""
    old_count: Dict[str, int] = {}
    for line in old:
        old_count[line] = old_count.get(line, 0) + 1
    new_count: Dict[str, int] = {}
    for line in new:
        new_count[line] = new_count.get(line, 0) + 1
    added, seen = [], {}
    for line in new:
        seen[line] = seen.get(line, 0) + 1
        if seen[line] > old_count.get(line, 0):
            added.append(line)
    removed, seen = [], {}
    for line in old:
        seen[line] = seen.get(line, 0) + 1
        if seen[line] > new_count.get(line, 0):
            removed.append(line)
    return added, removed


def changelog_additions(old: str, new: str) -> List[Tuple[str, str]]:
    """The changelog's new lines, each with the version heading above it."""
    old_lines = set(lines_of(old))
    heading = ""
    out = []
    for line in lines_of(new):
        if line.startswith("#"):
            heading = line.lstrip("#").strip()
            continue
        if line not in old_lines:
            out.append((heading, line))
    return out


_DOC_PATH_RE = re.compile(r"`(/Library/[^`]+)`")
_PLACEHOLDER_RE = re.compile(r"(\{[^}/]+\}|<[^>/]+>|\$\{?[A-Za-z_]+\}?|\[[^\]/]+\])")


def doc_managed_paths(text: str) -> List[str]:
    return sorted({p.rstrip("/") for p in _DOC_PATH_RE.findall(text)})


def covered(path: str, glint_paths: Sequence[str]) -> bool:
    """Whether Glint's `lstat` of one of its paths would see `path`: the path
    is one of Glint's, or inside one, a user placeholder matching any name."""
    path = _PLACEHOLDER_RE.sub("{user}", path)
    for mine in glint_paths:
        pattern = "^" + re.escape(mine).replace(re.escape("{user}"), "[^/]+") + "(/.*)?$"
        if re.match(pattern, path):
            return True
    return False


# --------------------------------------------------------------------------- #
# The day's reading
# --------------------------------------------------------------------------- #


def read_day(texts: Dict[str, str], previous: Dict[str, Optional[str]], words: Sequence[str],
             glint_paths: Sequence[str]) -> Dict[str, object]:
    pages: Dict[str, Dict[str, object]] = {}
    hits: List[str] = []
    for page in PAGES:
        if page not in texts:
            continue
        old = previous.get(page)
        if old is None:
            pages[page] = {"baseline": True}
            continue
        added, removed = diff(lines_of(old), lines_of(texts[page]))
        glint_lines = [("+" if line in added else "-", line, named(line, words)) for line in added + removed
                       if named(line, words)]
        other = [("+", l) for l in added if not named(l, words)] + [("-", l) for l in removed if not named(l, words)]
        pages[page] = {"baseline": False, "glint": glint_lines, "other": other}
        hits += ["%s %s%s" % (page, sign, line) for sign, line, _ in glint_lines]
    changelog: List[Tuple[str, str, List[str]]] = []
    if CHANGELOG in texts and previous.get(CHANGELOG) is not None:
        for heading, line in changelog_additions(previous[CHANGELOG] or "", texts[CHANGELOG]):
            words_here = named(line, words)
            if words_here:
                changelog.append((heading, line, words_here))
        hits += ["changelog +%s" % line for _, line, _ in changelog]
    documented = doc_managed_paths(texts.get("managed-settings", ""))
    uncovered = [p for p in documented if not covered(p, glint_paths)]
    hits += ["managed path %s" % p for p in uncovered]
    verdict = "amber" if hits else "green"
    tell_key = "claude docs %s" % hashlib.sha256("\n".join(hits).encode("utf-8")).hexdigest()[:16] if hits else None
    return {"pages": pages, "changelog": changelog, "documentedManagedPaths": documented,
            "uncoveredManagedPaths": uncovered, "verdict": verdict, "tellKey": tell_key}


def headline(result: Dict[str, object]) -> str:
    if result["verdict"] != "amber":
        baseline = [p for p, v in result["pages"].items() if v.get("baseline")]
        if baseline:
            return "The Claude Code docs: a first copy kept of %s; nothing to compare yet." % ", ".join(baseline)
        return "The Claude Code docs: nothing changed where Glint looks."
    parts = []
    for page, value in result["pages"].items():
        glint_lines = value.get("glint") or []
        if glint_lines:
            words = sorted({w for _, _, ws in glint_lines for w in ws})
            parts.append("%s names %s (%d line%s)" % (page, ", ".join(words[:5]), len(glint_lines),
                                                       "" if len(glint_lines) == 1 else "s"))
    if result["changelog"]:
        words = sorted({w for _, _, ws in result["changelog"] for w in ws})
        parts.append("the changelog names %s (%d line%s)" % (", ".join(words[:5]), len(result["changelog"]),
                                                              "" if len(result["changelog"]) == 1 else "s"))
    if result["uncoveredManagedPaths"]:
        parts.append("managed settings are documented at %s, which Glint does not check (CA-12)"
                     % ", ".join(result["uncoveredManagedPaths"]))
    return "The Claude Code docs changed where Glint looks: %s." % "; ".join(parts)


def markdown(result: Dict[str, object]) -> str:
    lines = [headline(result), "", "# The Claude Code reader", ""]
    for page, value in result["pages"].items():
        if value.get("baseline"):
            lines.append("- `%s`: first copy kept." % page)
            continue
        glint_lines, other = value.get("glint") or [], value.get("other") or []
        if not glint_lines and not other:
            continue
        lines += ["", "## %s (%s)" % (page, DOCS % page), ""]
        for sign, line, words in glint_lines[:MAX_LISTED]:
            lines.append("- %s %s  — names %s" % (sign, line, ", ".join("`%s`" % w for w in words)))
        if other:
            lines.append("- Also changed, naming nothing of Glint's (no alert): %d line(s)." % len(other))
            lines += ["  - %s %s" % (sign, line[:200]) for sign, line in other[:MAX_LISTED]]
    if result["changelog"]:
        lines += ["", "## CHANGELOG.md, new lines that name Glint's words", ""]
        for heading, line, words in result["changelog"][:MAX_LISTED]:
            lines.append("- %s: %s  — names %s" % (heading or "?", line, ", ".join("`%s`" % w for w in words)))
    lines += ["", "## Managed settings on macOS (CA-12)", ""]
    documented = result["documentedManagedPaths"]
    lines.append("- Documented: %s." % (", ".join("`%s`" % p for p in documented) if documented else "none found"))
    lines.append("- Not checked by Glint (`ActRules.managedPolicyPaths`): %s." % (
        ", ".join("`%s`" % p for p in result["uncoveredManagedPaths"]) or "none"))
    return "\n".join(lines) + "\n"


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog=PROG, description="The Claude Code reader (AL-3).")
    parser.add_argument("--glint", default=str(REPO_ROOT), help="the Glint tree whose words to look for")
    parser.add_argument("--state-dir", required=True, help="yesterday's copies, replaced by today's")
    parser.add_argument("--fetch", action="store_true", help="read the pages and the changelog from the web")
    parser.add_argument("--page", action="append", default=[], help="NAME=FILE: a page already on disk")
    parser.add_argument("--report")
    parser.add_argument("--verdict")
    args = parser.parse_args(argv)
    state = Path(args.state_dir)
    try:
        texts: Dict[str, str] = {}
        for item in args.page:
            name, sep, path = item.partition("=")
            if not sep or name not in PAGES + (CHANGELOG,):
                raise Usage("--page takes NAME=FILE with NAME one of %s" % ", ".join(PAGES + (CHANGELOG,)))
            texts[name] = Path(path).read_text(encoding="utf-8")
        if args.fetch:
            for page in PAGES:
                texts.setdefault(page, fetch(DOCS % page))
            texts.setdefault(CHANGELOG, fetch(CHANGELOG_URL))
        if not texts:
            raise Usage("give --fetch or --page")
        glint = Path(args.glint)
        previous = {}
        for name in texts:
            path = state / ("%s.md" % name)
            previous[name] = path.read_text(encoding="utf-8") if path.is_file() else None
        result = read_day(texts, previous, terms(glint), glint_managed_paths(glint))
    except Usage as error:
        sys.stderr.write("%s: %s\n" % (PROG, error))
        return EXIT_USAGE
    except (Blind, OSError) as error:
        # Told once per distinct failure - a reader that is blind for good
        # must not go quiet, and one that is blind for a day must not mail
        # every day. Yesterday's copies are kept.
        message = "The Claude Code reader could not read what it needs: %s." % error
        sys.stdout.write(message + "\n")
        if args.verdict:
            key = "claude docs unreadable %s" % hashlib.sha256(message.encode("utf-8")).hexdigest()[:16]
            Path(args.verdict).write_text(json.dumps({"engine": "claude", "part": "docs", "verdict": "amber",
                                                      "tellKey": key, "headline": message, "report": message})
                                          + "\n", encoding="utf-8")
        return EXIT_BLIND
    state.mkdir(parents=True, exist_ok=True)
    for name, text in texts.items():
        (state / ("%s.md" % name)).write_text(text, encoding="utf-8")
    report = markdown(result)
    if args.report:
        Path(args.report).write_text(report, encoding="utf-8")
    if args.verdict:
        Path(args.verdict).write_text(json.dumps({
            "engine": "claude", "part": "docs", "verdict": result["verdict"], "tellKey": result["tellKey"],
            "headline": headline(result), "report": report}, sort_keys=True) + "\n", encoding="utf-8")
    sys.stdout.write(report)
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
