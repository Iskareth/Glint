#!/usr/bin/env python3
"""Tests for Tools/cli-watch.py, the watches' bookkeeping.

    python3 Tools/tests/test_cli_watch.py   (or: python3 -m unittest discover -s Tools/tests)

Offline, on files only. The Claude reports are the shapes
ClaudeCodeWatch.report writes (Packages/GlintEngines/Tests/.../ClaudeCodeWatch.swift).
"""

from __future__ import annotations

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any, Dict, List

TOOLS = Path(__file__).resolve().parent.parent
REPO = TOOLS.parent
SCRIPT = Path(os.environ.get("GLINT_CLI_WATCH_UNDER_TEST", str(TOOLS / "cli-watch.py")))
#: Lane A's reports, as its Tools/claude-code-watch.sh wrote them on fake-claude.sh stand-ins (README there).
LANE_A_REPORTS = TOOLS / "fixtures" / "claude-code-watch"


def load(name: str, path: Path) -> Any:
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


watch = load("cli_watch", SCRIPT)
SHA = "0123456789abcdef0123456789abcdef01234567"

ACCEPTING = """# Claude Code watch — Claude Code 2.1.330

**Glint would accept this Claude Code.**

- Signed out (`CLAUDE_CONFIG_DIR` an empty folder): `claude auth status` answered `loggedIn: false` (exit 1).

## Read mode (the read-only recipe, through `warm()`)

- Start-up check: the pre-flight `/clear`'s init passed G1.
- Built-in plugins: none listed once `--settings` turned the measured ones off.
- `/config thinking=false`: answered locally (`local_command`), so Glint sends it after every `/clear`.

## Capabilities

- What the act recipe relies on (`ActRecipe.measuredCapabilities`): all present.
- Added since 2.1.323 (allowed): none.
- Gone since 2.1.323: none.

## init keys Glint does not know (a warning, not a failure)

- None.
"""

ADAPTING = (ACCEPTING
            .replace("none listed once `--settings` turned the measured ones off.",
                     "listed `x@builtin` before a respawn turned them off. **New since 2.1.323:** `x@builtin` — Glint learns them")
            .replace("## init keys Glint does not know (a warning, not a failure)\n\n- None.",
                     "## init keys Glint does not know (a warning, not a failure)\n\n- `fresh_key`, `other_key`."))

REFUSING = """# Claude Code watch — Claude Code 2.1.331

**Glint would refuse this Claude Code** — or the watch could not finish. A Glint fix is needed before users meet it.

## Why it is red

- Read mode refused this Claude Code: `invariantFailed` — a tool is listed in init.
- Act mode's discovery refused this Claude Code: `cliChanged`.
"""


def state(watched: Dict[str, str] = None, told: List[str] = None) -> Dict[str, Any]:
    return {"format": 1, "watched": dict(watched or {}), "told": list(told or [])}


class ReleaseRefTests(unittest.TestCase):
    def test_the_newest_release_tag_or_the_default_branch(self) -> None:
        self.assertEqual(watch.release_ref([]), "")
        self.assertEqual(watch.release_ref(["a\trefs/tags/v1.0.0-beta.1", "b\trefs/tags/beta-2"]), "")
        lines = ["a\trefs/tags/v1.0.0", "b\trefs/tags/v1.10.0", "c\trefs/tags/v1.9.3", "d\trefs/tags/v2.0.0-rc1",
                 "e\trefs/heads/v3.0.0"]
        self.assertEqual(watch.release_ref(lines), "v1.10.0")


class PlanTests(unittest.TestCase):
    def test_before_a_release_one_pair_per_version(self) -> None:
        doc = watch.plan("claude", {"2.1.330": ["latest"], "2.1.326": ["stable"]}, "", SHA, state())
        self.assertEqual([(e["version"], e["glint"], e["refKey"]) for e in doc["entries"]],
                         [("2.1.330", "release", "default-0123456789ab"), ("2.1.326", "release", "default-0123456789ab")])
        self.assertEqual(doc["entries"][0]["ref"], SHA)
        self.assertTrue(doc["any"])

    def test_after_a_release_the_default_branch_too(self) -> None:
        doc = watch.plan("codex", {"0.173.0": ["newest tag", "npm"]}, "v1.0.0", SHA, state())
        self.assertEqual([(e["glint"], e["ref"]) for e in doc["entries"]], [("release", "v1.0.0"), ("default", SHA)])
        self.assertEqual(doc["entries"][0]["key"], "codex 0.173.0 @ v1.0.0")
        self.assertEqual(doc["entries"][0]["served"], ["newest tag", "npm"])

    def test_an_accepted_pair_is_skipped_and_a_red_one_runs_again(self) -> None:
        accepted = state({"claude 2.1.330 @ v1.0.0": "amber"})
        doc = watch.plan("claude", {"2.1.330": ["latest"], "2.1.331": ["latest"]}, "v1.0.0", SHA, accepted)
        ids = [e["id"] for e in doc["entries"]]
        self.assertNotIn("claude-2.1.330-release", ids)
        self.assertIn("claude-2.1.330-default", ids)
        self.assertIn("claude-2.1.331-release", ids)
        self.assertEqual([s["version"] for s in doc["skipped"]], ["2.1.330"])
        # A new release watches every version again.
        again = watch.plan("claude", {"2.1.330": ["latest"]}, "v1.0.1", SHA, accepted)
        self.assertIn("claude-2.1.330-release", [e["id"] for e in again["entries"]])

    def test_a_dispatch_always_runs_the_version_asked_for(self) -> None:
        accepted = state({"codex 0.173.0 @ default-0123456789ab": "green"})
        doc = watch.plan("codex", {"0.173.0": ["newest tag"]}, "", SHA, accepted, requested="0.173.0")
        self.assertEqual([e["version"] for e in doc["entries"]], ["0.173.0"])
        self.assertEqual(doc["entries"][0]["served"], ["requested"])

    def test_a_version_not_yet_downloadable_waits(self) -> None:
        doc = watch.plan("codex", {"0.174.0": ["newest tag"], "0.173.0": ["Homebrew"]}, "", SHA, state(),
                         ready=["0.173.0"])
        self.assertEqual([e["version"] for e in doc["entries"]], ["0.173.0"])
        self.assertEqual(doc["waiting"], ["0.174.0"])

    def test_a_version_homebrew_or_npm_serves_is_watched_without_waiting_for_its_asset(self) -> None:
        # WATCH-5: one already installable that the asset name cannot be
        # found for is a watch that cannot see - red - never a wait with no end.
        for where in (["newest tag", "Homebrew"], ["npm"], ["Homebrew", "npm"], ["served"]):
            with self.subTest(served=where):
                doc = watch.plan("codex", {"0.190.0": where}, "v1.0.0", SHA, state(), ready=[])
                self.assertEqual([e["id"] for e in doc["entries"]], ["codex-0.190.0-release", "codex-0.190.0-default"])
                self.assertTrue(doc["any"])
                self.assertEqual(doc["waiting"], [])
                result = watch.record(doc, state(), [])
                self.assertTrue(result["red"])
                self.assertIn("Codex 0.190.0: the watch could not finish", result["headline"])

    def test_a_version_only_tagged_waits_and_the_summary_says_so(self) -> None:
        doc = watch.plan("codex", {"0.190.0": ["newest tag"]}, "v1.0.0", SHA, state(), ready=[])
        self.assertEqual((doc["entries"], doc["waiting"], doc["any"]), ([], ["0.190.0"], False))
        result = watch.record(doc, state(), [])
        self.assertFalse(result["red"])
        self.assertTrue(result["summary"].startswith(
            "Waiting: Codex 0.190.0 is only tagged so far, its macOS package not yet downloadable, so it is tried "
            "again tomorrow; nothing else new to watch."), result["summary"])
        self.assertNotIn("already watched", result["summary"].splitlines()[0])

    def test_bad_input_is_a_usage_error(self) -> None:
        for args in (("x", {}, "", SHA), ("claude", {}, "1.0", SHA), ("claude", {}, "", "not-a-sha")):
            with self.assertRaises(watch.Usage):
                watch.plan(*args, state())

    def test_a_forged_state_is_dropped(self) -> None:
        root = Path(tempfile.mkdtemp())
        try:
            path = root / "s.json"
            path.write_text(json.dumps({"format": 1, "watched": {"claude 1.0.0 @ v1.0.0": "red", "x": "green", "y": 3},
                                        "told": ["a", 4]}))
            loaded = watch.load_state(str(path))
            self.assertEqual(loaded["watched"], {"x": "green"})
            self.assertEqual(loaded["told"], ["a"])
            path.write_text("{not json")
            self.assertEqual(watch.load_state(str(path)), state())
            path.write_text(json.dumps({"format": 99, "watched": {"x": "green"}}))
            self.assertEqual(watch.load_state(str(path)), state())
        finally:
            shutil.rmtree(root)


class ClaudeVerdictTests(unittest.TestCase):
    def test_accepting_with_nothing_to_adapt_is_green(self) -> None:
        verdict = watch.claude_verdict(ACCEPTING, "2.1.330", ["latest"], "release")
        self.assertEqual(verdict["verdict"], "green")
        self.assertEqual(verdict["headline"], "Claude Code 2.1.330 (latest): Glint would accept it with nothing to adapt.")

    def test_what_glint_adapts_is_amber(self) -> None:
        verdict = watch.claude_verdict(ADAPTING, "2.1.330", ["latest", "stable"], "release")
        self.assertEqual(verdict["verdict"], "amber")
        self.assertIn("learns built-in plugins x@builtin on each launch", verdict["headline"])
        self.assertIn("init keys Glint does not know: fresh_key, other_key", verdict["headline"])
        self.assertTrue(verdict["headline"].startswith("Claude Code 2.1.330 (latest, stable): Glint adapted - "))

    def test_each_amber_signal(self) -> None:
        cases = {
            ACCEPTING.replace("all present.", "**missing** `interrupt_receipt_v1` — reported (O3)."):
                "a measured capability is missing (interrupt_receipt_v1)",
            ACCEPTING.replace("answered locally (`local_command`), so Glint sends it after every `/clear`.",
                              "**not answered locally** (`num_turns` 1)."):
                "`/config thinking=false` is not answered locally",
            ACCEPTING + "\n**Glint adapted:** learned the leftover tool `EndConversation` off.\n":
                "learned the leftover tool `EndConversation` off",
        }
        for report, words in cases.items():
            verdict = watch.claude_verdict(report, "2.1.330", [], "release")
            self.assertEqual(verdict["verdict"], "amber", words)
            self.assertIn(words, verdict["headline"])

    def test_refusing_or_no_report_is_red(self) -> None:
        verdict = watch.claude_verdict(REFUSING, "2.1.331", ["latest"], "release")
        self.assertEqual(verdict["verdict"], "red")
        self.assertEqual(verdict["headline"],
                         "Claude Code 2.1.331 (latest): Read mode refused this Claude Code: `invariantFailed` — a tool is listed in init.")
        self.assertEqual(len(verdict["reasons"]), 2)
        empty = watch.claude_verdict("", "2.1.331", [], "release")
        self.assertEqual(empty["verdict"], "red")
        self.assertIn("no report was written", empty["headline"])
        # "accept" said anywhere but the verdict line does not accept.
        self.assertEqual(watch.claude_verdict("Glint would accept this Claude Code", "1.0.0", [], "release")["verdict"],
                         "red")


class LaneAReportTests(unittest.TestCase):
    """The seam with lane A: `claude_verdict` on the reports lane A's watch really writes. Before this, lane
    A's marker and its learned-tools, comfort-flag and stray-line lines read green, so "Claude Code watch:
    Glint adapted" would never have told the owner (AL-4)."""

    @staticmethod
    def report(name: str) -> str:
        return (LANE_A_REPORTS / name).read_text(encoding="utf-8")

    def test_each_report_gets_its_colour_and_says_what_glint_did(self) -> None:
        cases = {
            "accepted-2.1.323.md": ("green", None),
            "adapted-leftover-tool.md": ("amber", "learns the leftover built-in tools EndConversation into "
                                                  "--disallowedTools"),
            "adapted-comfort-flag.md": ("amber", "drops the comfort flags noEffort after a start-up death that "
                                                 "named them"),
            "adapted-stray-lines.md": ("amber", "skips 6 stray lines"),
            "adapted-new-builtin.md": ("amber", "learns built-in plugins cc-plugin-new-thing@builtin on each launch"),
            "adapted-act-capability-gone.md": ("amber", "acts go on without the measured capabilities msg_lifecycle_v1"),
            "adapted-act-end-conversation.md": ("amber", "acts accept the built-ins EndConversation as they are"),
        }
        self.assertEqual(sorted(cases), sorted(p.name for p in LANE_A_REPORTS.glob("*.md") if p.name != "README.md"))
        for name, (colour, words) in cases.items():
            verdict = watch.claude_verdict(self.report(name), "2.1.330", ["latest"], "release")
            self.assertEqual(verdict["verdict"], colour, (name, verdict["headline"]))
            if words:
                self.assertIn(words, verdict["headline"], name)
                self.assertTrue(verdict["headline"].startswith("Claude Code 2.1.330 (latest): Glint adapted - "))
                self.assertNotIn("Glint adapted to this Claude Code (the report says what)", verdict["headline"],
                                 "%s: only the marker was read" % name)
        # The advice after the dash names code words that are not plugins.
        builtin = watch.claude_verdict(self.report("adapted-new-builtin.md"), "2.1.330", [], "release")
        self.assertNotIn("ClaudeBuiltInPlugins.measured", builtin["headline"])
        self.assertEqual(builtin["adapted"], ["learns built-in plugins cc-plugin-new-thing@builtin on each launch"])

    def test_lane_as_marker_alone_is_amber(self) -> None:
        marked = ACCEPTING.replace("**Glint would accept this Claude Code.**\n",
                                   "**Glint would accept this Claude Code.**\n\n%s\n" % watch.ADAPTED_LINE)
        verdict = watch.claude_verdict(marked, "2.1.330", [], "release")
        self.assertEqual(verdict["verdict"], "amber")
        self.assertIn("Glint adapted to this Claude Code (the report says what)", verdict["headline"])
        # The script's own closing sentence is not the marker, and the marker never accepts a refusal.
        spoken = ACCEPTING + "\nGlint adapted to this Claude Code: accepted, with what it switched off above.\n"
        self.assertEqual(watch.claude_verdict(spoken, "2.1.330", [], "release")["verdict"], "green")
        self.assertEqual(watch.claude_verdict(REFUSING + watch.ADAPTED_LINE + "\n", "2.1.331", [], "release")["verdict"],
                         "red")

    def test_lane_as_counted_lines(self) -> None:
        # Lane A's own words (ClaudeCodeWatch.report at 01b5bfe) for the lines no fixture shows.
        for line, words in (("- **Stray lines skipped:** 2 (not stream-json).", "skips 2 stray lines"),
                            ("- **Hook lines under managed settings:** 3, accepted as their residue (THREAT-MODEL T26).",
                             "accepts 3 hook lines under managed settings as their residue"),
                            ("- **Connector status words Glint does not know**, read as `pending`: 2 entries.",
                             "reads 2 connector status words it does not know as pending"),
                            ("- **A model id in a form Glint does not read**, reported, not refused (CA-4).",
                             "acts go on past a model id in a form Glint does not read")):
            report = ACCEPTING.replace("- Start-up check:", line + "\n- Start-up check:")
            verdict = watch.claude_verdict(report, "2.1.330", [], "release")
            self.assertEqual(verdict["verdict"], "amber", line)
            self.assertIn(words, verdict["headline"])

    def test_every_marker_glints_tree_prints_is_read_as_amber(self) -> None:
        # Since the merge (2026-11-28) the Swift report's marker and the script's grep are both in this tree: each
        # must be there, once, and be the line claude_verdict reads, as must the fixtures' (written from it).
        swift = (REPO / "Packages/GlintEngines/Tests/GlintEnginesTests/ClaudeCodeWatch.swift").read_text(encoding="utf-8")
        script = (REPO / "Tools/claude-code-watch.sh").read_text(encoding="utf-8")
        import re
        in_swift = re.findall(r'static let adaptedMarker = "([^"]+)"', swift)
        in_script = re.findall(r"^ADAPTED='([^']+)'$", script, re.M)
        self.assertEqual(len(in_swift), 1, "ClaudeCodeWatch.swift's adaptedMarker was not found")
        self.assertEqual(len(in_script), 1, "claude-code-watch.sh's ADAPTED line was not found")
        in_fixtures = [line for line in self.report("adapted-leftover-tool.md").splitlines()
                       if line.startswith("**Glint adapted")]
        self.assertEqual(len(in_fixtures), 1)
        for marker in in_swift + in_script + in_fixtures:
            self.assertEqual(marker, watch.ADAPTED_LINE)
            verdict = watch.claude_verdict(ACCEPTING + "\n" + marker + "\n", "2.1.330", [], "release")
            self.assertEqual(verdict["verdict"], "amber", marker)


class RecordTests(unittest.TestCase):
    def plan(self, release: str = "v1.0.0", engine: str = "codex") -> Dict[str, Any]:
        served = {"0.173.0": ["newest tag"]} if engine == "codex" else {"2.1.330": ["latest"]}
        return watch.plan(engine, served, release, SHA, state())

    @staticmethod
    def part(verdict: str, headline: str, report: str = "") -> Dict[str, Any]:
        return {"verdict": verdict, "headline": headline, "report": report}

    def test_green_parts_are_remembered_and_nothing_fails(self) -> None:
        plan = self.plan()
        bundle = {"codex-0.173.0-release": {"tier1": self.part("green", "T1 fine"), "tier2": self.part("green", "T2 fine")},
                  "codex-0.173.0-default": {"tier1": self.part("green", "d"), "tier2": self.part("green", "d")}}
        result = watch.record(plan, state(), [bundle])
        self.assertFalse(result["red"])
        self.assertEqual(result["state"]["watched"],
                         {"codex 0.173.0 @ v1.0.0": "green", "codex 0.173.0 @ default-0123456789ab": "green"})
        self.assertEqual(result["amber"]["items"], [])
        self.assertTrue(result["summary"].startswith("Nothing stopped: "))

    def test_a_red_part_fails_the_run_and_is_not_remembered(self) -> None:
        plan = self.plan()
        bundle = {"codex-0.173.0-release": {"tier1": self.part("amber", "Codex 0.173.0: Glint adapted - x"),
                                            "tier2": self.part("red", "Codex 0.173.0: answers would stop")}}
        result = watch.record(plan, state(), [bundle])
        self.assertTrue(result["red"])
        self.assertNotIn("codex 0.173.0 @ v1.0.0", result["state"]["watched"])
        self.assertTrue(result["summary"].startswith("Stopped: Codex 0.173.0: answers would stop"))
        self.assertEqual(result["amber"]["items"], [], "a red pair is told by the red email, not the amber one")

    def test_a_missing_part_is_red(self) -> None:
        result = watch.record(self.plan(), state(), [{"codex-0.173.0-release": {"tier1": self.part("green", "ok")}}])
        self.assertTrue(result["red"])
        self.assertIn("the watch could not finish (tier2 did not report)", result["headline"])
        self.assertEqual(watch.record(self.plan(), state(), [])["red"], True)

    def test_an_unknown_verdict_word_is_red(self) -> None:
        bundle = {"codex-0.173.0-release": {"tier1": self.part("blind", "could not read"),
                                            "tier2": self.part("green", "ok")}}
        self.assertTrue(watch.record(self.plan(), state(), [bundle])["red"])

    def test_the_default_branch_never_alerts(self) -> None:
        bundle = {"codex-0.173.0-release": {"tier1": self.part("green", "ok"), "tier2": self.part("green", "ok")},
                  "codex-0.173.0-default": {"tier1": self.part("red", "default red"), "tier2": self.part("amber", "a")}}
        result = watch.record(self.plan(), state(), [bundle])
        self.assertFalse(result["red"])
        self.assertEqual(result["amber"]["items"], [])
        self.assertIn("Against the default branch (reported, never alerts)", result["summary"])
        self.assertIn("**red** Codex 0.173.0", result["summary"])

    def test_amber_goes_to_the_bundle_with_its_reports(self) -> None:
        bundle = {"claude-2.1.330-release": {"watch": self.part("amber", "Claude Code 2.1.330 (latest): Glint adapted - y",
                                                                "# the report")}}
        result = watch.record(self.plan(engine="claude"), state(), [bundle])
        self.assertFalse(result["red"])
        items = result["amber"]["items"]
        self.assertEqual([i["tellKey"] for i in items], ["claude 2.1.330 @ v1.0.0"])
        self.assertEqual(items[0]["reports"], ["# the report"])
        self.assertTrue(result["summary"].startswith('Glint adapted (told once, by "Claude Code watch: Glint adapted"): '
                                                     "Claude Code 2.1.330 (latest): Glint adapted - y"))
        self.assertEqual(result["state"]["watched"]["claude 2.1.330 @ v1.0.0"], "amber")

    def test_the_docs_reader_goes_to_the_amber_bundle(self) -> None:
        empty = watch.plan("claude", {}, "", SHA, state())
        docs = {"verdict": "amber", "tellKey": "claude docs abc123", "headline": "The CLI reference changed.",
                "report": "## cli-reference\n- +--new-flag"}
        result = watch.record(empty, state(), [], docs)
        self.assertEqual([i["tellKey"] for i in result["amber"]["items"]], ["claude docs abc123"])
        self.assertFalse(result["red"])
        self.assertIn("## The docs", result["summary"])
        quiet = watch.record(empty, state(), [], {"verdict": "green", "report": "nothing"})
        self.assertTrue(quiet["summary"].startswith("Nothing new to watch"))


class TellTests(unittest.TestCase):
    AMBER = {"engine": "codex", "items": [
        {"tellKey": "codex 0.173.0 @ v1.0.0", "headline": "Codex 0.173.0: Glint adapted - switches off 2 flags",
         "lines": ["Codex 0.173.0: Glint adapted - switches off 2 flags"], "reports": ["- `a` - doc a"]}]}

    def test_told_once(self) -> None:
        first = watch.tell(self.AMBER, state())
        self.assertEqual(first["told"], ["codex 0.173.0 @ v1.0.0"])
        self.assertTrue(first["summary"].startswith("Glint adapted: Codex 0.173.0: Glint adapted - switches off 2 flags"))
        self.assertIn("- `a` - doc a", first["summary"])
        again = watch.tell(self.AMBER, watch.load_state(None) | first["state"])
        self.assertEqual(again["told"], [])
        self.assertEqual(watch.tell({}, state())["told"], [])

    def test_the_command_exits_3_when_it_told_and_0_after(self) -> None:
        root = Path(tempfile.mkdtemp())
        try:
            amber = root / "amber.json"
            amber.write_text(json.dumps(self.AMBER))
            env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}

            def run(state_in: Path, state_out: Path) -> int:
                return subprocess.run([sys.executable, str(SCRIPT), "tell", "--amber", str(amber), "--state",
                                       str(state_in), "--out-state", str(state_out), "--summary",
                                       str(root / "summary.md")], capture_output=True, text=True, env=env,
                                      stdin=subprocess.DEVNULL, timeout=60).returncode

            self.assertEqual(run(root / "none.json", root / "s1.json"), 3)
            self.assertEqual(run(root / "s1.json", root / "s2.json"), 0)
            # No bundle at all (no amber that day): nothing to tell.
            amber.unlink()
            self.assertEqual(run(root / "none.json", root / "s3.json"), 0)
        finally:
            shutil.rmtree(root)


class CarryForwardTests(unittest.TestCase):
    """An amber finding lives in the bundle of the run that found it, and that
    run accepts its pair, so no later run finds it again. Every run saves a
    new bundle and "Glint adapted" reads the newest, so a finding not yet
    told is carried into each new bundle until it is (WATCH-3)."""

    KEY = "codex 0.172.0 @ v1.0.0"
    ITEM = {"tellKey": KEY, "headline": "Codex 0.172.0: Glint adapted - switches off 21 flags",
            "lines": ["Codex 0.172.0: Glint adapted - switches off 21 flags"], "reports": ["- `a` - doc a"]}

    def empty_plan(self) -> Dict[str, Any]:
        return watch.plan("codex", {}, "v1.0.0", SHA, state())

    def test_an_untold_finding_outlives_a_run_with_nothing_new(self) -> None:
        result = watch.record(self.empty_plan(), state(), [], previous_amber={"engine": "codex", "items": [self.ITEM]},
                              told=[])
        self.assertEqual(result["amber"]["items"], [self.ITEM])
        self.assertFalse(result["red"])
        self.assertTrue(result["summary"].startswith("Nothing new to watch"), "the day's own first line")
        self.assertIn('Not told yet, so left again for "Codex watch: Glint adapted": %s.' % self.KEY, result["summary"])
        self.assertEqual(watch.tell(result["amber"], state())["told"], [self.KEY])

    def test_a_finding_already_told_is_not_carried(self) -> None:
        result = watch.record(self.empty_plan(), state(), [], previous_amber={"engine": "codex", "items": [self.ITEM]},
                              told=[self.KEY])
        self.assertEqual(result["amber"]["items"], [])
        self.assertNotIn("Not told yet", result["summary"])

    def test_todays_findings_come_first_and_one_key_is_kept_once(self) -> None:
        plan = watch.plan("codex", {"0.173.0": ["newest tag"]}, "v1.0.0", SHA, state())
        bundle = {"codex-0.173.0-release": {"tier1": {"verdict": "amber", "headline": "Codex 0.173.0: Glint adapted - y"},
                                            "tier2": {"verdict": "green", "headline": "ok"}}}
        older = dict(self.ITEM, tellKey="codex 0.173.0 @ v1.0.0", headline="yesterday's words")
        result = watch.record(plan, state(), [bundle], told=[],
                              previous_amber={"engine": "codex", "items": [older, self.ITEM, {"tellKey": 3}, "x"]})
        items = result["amber"]["items"]
        self.assertEqual([i["tellKey"] for i in items], ["codex 0.173.0 @ v1.0.0", self.KEY])
        self.assertEqual(items[0]["headline"], "Codex 0.173.0: Glint adapted - y")
        self.assertTrue(result["summary"].startswith('Glint adapted (told once, by "Codex watch: Glint adapted"): '
                                                     "Codex 0.173.0: Glint adapted - y"))

    def test_another_engines_bundle_is_not_carried(self) -> None:
        result = watch.record(self.empty_plan(), state(), [], previous_amber={"engine": "claude", "items": [self.ITEM]},
                              told=[])
        self.assertEqual(result["amber"]["items"], [])

    def test_the_command_carries_it_until_it_is_told(self) -> None:
        root = Path(tempfile.mkdtemp())
        try:
            env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}

            def run(*args: str) -> int:
                return subprocess.run([sys.executable, str(SCRIPT), *args], capture_output=True, text=True, env=env,
                                      stdin=subprocess.DEVNULL, timeout=60).returncode

            (root / "plan.json").write_text(json.dumps(self.empty_plan()))
            amber = root / "amber.json"
            amber.write_text(json.dumps({"engine": "codex", "items": [self.ITEM]}))
            record = ["record", "--plan", str(root / "plan.json"), "--state", str(root / "none.json"),
                      "--previous-amber", str(amber), "--amber", str(amber), "--out-state", str(root / "state.json"),
                      "--summary", str(root / "summary.md")]
            # Read and written in place, as the record job does with the restored .watch-amber.
            self.assertEqual(run(*record, "--told", str(root / "none.json")), 0)
            self.assertEqual([i["tellKey"] for i in json.loads(amber.read_text())["items"]], [self.KEY])
            tell = ["tell", "--amber", str(amber), "--state", str(root / "none.json"), "--out-state",
                    str(root / "told.json"), "--summary", str(root / "told.md")]
            self.assertEqual(run(*tell), 3)
            # The next day, with what was told restored: no longer carried, and nothing to tell.
            self.assertEqual(run(*record, "--told", str(root / "told.json")), 0)
            self.assertEqual(json.loads(amber.read_text())["items"], [])
            self.assertEqual(run(*tell), 0)
        finally:
            shutil.rmtree(root)


class CommandLineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.root = Path(tempfile.mkdtemp(prefix="glint-cli-watch-"))

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def run_script(self, *args: str) -> subprocess.CompletedProcess:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}
        return subprocess.run([sys.executable, str(SCRIPT), *args], capture_output=True, text=True, env=env,
                              cwd=str(self.root), stdin=subprocess.DEVNULL, timeout=60)

    def test_a_day_end_to_end(self) -> None:
        versions = self.root / "versions.json"
        versions.write_text(json.dumps({"newest": "0.173.0", "brew": "0.172.0", "npm": "0.173.0",
                                        "watch": ["0.173.0", "0.172.0"]}))
        ready = self.root / "ready.txt"
        ready.write_text("0.173.0\n0.172.0\n")
        done = self.run_script("plan", "--engine", "codex", "--versions", str(versions), "--ready", str(ready),
                               "--default-sha", SHA, "--state", str(self.root / "none.json"),
                               "--out", str(self.root / "plan.json"))
        self.assertEqual(done.returncode, 0, done.stderr)
        plan = json.loads((self.root / "plan.json").read_text())
        self.assertEqual([e["served"] for e in plan["entries"]], [["newest tag", "npm"], ["Homebrew"]])
        verdicts = self.root / "verdicts"
        verdicts.mkdir()
        for entry in plan["entries"]:
            for part in ("tier1", "tier2"):
                (verdicts / ("%s.%s.json" % (entry["id"], part))).write_text(json.dumps(
                    {"verdict": "amber" if entry["version"] == "0.173.0" else "green", "headline": "%s %s" % (entry["id"], part)}))
        (verdicts / ("%s.tier1.md" % plan["entries"][0]["id"])).write_text("# the tier 1 report\n- `a` - doc a\n")
        bundle = self.run_script("bundle", "--dir", str(verdicts))
        self.assertEqual(bundle.returncode, 0)
        self.assertEqual(json.loads(bundle.stdout)[plan["entries"][0]["id"]]["tier1"]["report"],
                         "# the tier 1 report\n- `a` - doc a\n")
        self.assertEqual(len(bundle.stdout.strip().splitlines()), 1, "one line: a job output")
        (self.root / "bundle.json").write_text(bundle.stdout)
        done = self.run_script("record", "--plan", str(self.root / "plan.json"), "--state", str(self.root / "none.json"),
                               "--bundle", str(self.root / "bundle.json"), "--out-state", str(self.root / "state.json"),
                               "--amber", str(self.root / "amber.json"), "--summary", str(self.root / "summary.md"))
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        new_state = json.loads((self.root / "state.json").read_text())
        self.assertEqual(sorted(new_state["watched"]), ["codex 0.172.0 @ default-0123456789ab",
                                                        "codex 0.173.0 @ default-0123456789ab"])
        amber = json.loads((self.root / "amber.json").read_text())
        self.assertEqual([i["tellKey"] for i in amber["items"]], ["codex 0.173.0 @ default-0123456789ab"])
        self.assertEqual(amber["items"][0]["reports"], ["# the tier 1 report\n- `a` - doc a\n"])
        # The next day: nothing new.
        done = self.run_script("plan", "--engine", "codex", "--versions", str(versions), "--ready", str(ready),
                               "--default-sha", SHA, "--state", str(self.root / "state.json"),
                               "--out", str(self.root / "plan2.json"))
        self.assertFalse(json.loads((self.root / "plan2.json").read_text())["any"])

    def test_a_renamed_asset_turns_the_day_red(self) -> None:
        # WATCH-5's day: 0.190.0 tagged, 0.189.0 what Homebrew and npm serve, and
        # no asset found at the expected name for either.
        versions = self.root / "versions.json"
        versions.write_text(json.dumps({"newest": "0.190.0", "brew": "0.189.0", "npm": "0.189.0",
                                        "watch": ["0.190.0", "0.189.0"]}))
        (self.root / "ready.txt").write_text("")
        out = self.root / "github_output"
        done = self.run_script("plan", "--engine", "codex", "--versions", str(versions), "--ready",
                               str(self.root / "ready.txt"), "--release", "v1.0.0", "--default-sha", SHA,
                               "--out", str(self.root / "plan.json"), "--github-output", str(out))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("any=true", out.read_text().splitlines())
        plan = json.loads((self.root / "plan.json").read_text())
        self.assertEqual([e["version"] for e in plan["entries"]], ["0.189.0", "0.189.0"])
        self.assertEqual(plan["waiting"], ["0.190.0"])
        # Tier 2 found no asset, so it reported nothing.
        done = self.run_script("record", "--plan", str(self.root / "plan.json"), "--out-state",
                               str(self.root / "state.json"), "--amber", str(self.root / "amber.json"),
                               "--summary", str(self.root / "summary.md"))
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertTrue((self.root / "summary.md").read_text().startswith(
            "Stopped: Codex 0.189.0: the watch could not finish (tier1, tier2 did not report)."))

    def test_entries_and_job_outputs(self) -> None:
        out = self.root / "github_output"
        done = self.run_script("plan", "--engine", "claude", "--channel", "latest=2.1.331", "--channel",
                               "stable=2.1.326", "--release", "v1.0.0", "--default-sha", SHA,
                               "--out", str(self.root / "plan.json"), "--github-output", str(out))
        self.assertEqual(done.returncode, 0, done.stderr)
        lines = out.read_text().splitlines()
        self.assertEqual([l.split("=", 1)[0] for l in lines], ["plan", "any"])
        self.assertEqual(lines[1], "any=true")
        self.assertEqual(json.loads(lines[0].split("=", 1)[1])["release"], "v1.0.0")
        rows = self.run_script("entries", "--plan", str(self.root / "plan.json")).stdout.splitlines()
        self.assertEqual(rows, ["claude-2.1.331-release\t2.1.331\trelease\tlatest",
                                "claude-2.1.331-default\t2.1.331\tdefault\tlatest",
                                "claude-2.1.326-release\t2.1.326\trelease\tstable",
                                "claude-2.1.326-default\t2.1.326\tdefault\tstable"])
        # Nothing a version could smuggle reaches the shell loop.
        doc = json.loads((self.root / "plan.json").read_text())
        doc["entries"][0]["version"] = "1.0.0; rm -rf /"
        (self.root / "evil.json").write_text(json.dumps(doc))
        rows = self.run_script("entries", "--plan", str(self.root / "evil.json")).stdout.splitlines()
        self.assertEqual(len(rows), 3)
        verdicts = self.root / "verdicts"
        verdicts.mkdir()
        (verdicts / "claude-2.1.331-release.watch.json").write_text(json.dumps({"verdict": "green", "headline": "h"}))
        self.run_script("bundle", "--dir", str(verdicts), "--github-output", str(out))
        self.assertTrue(out.read_text().splitlines()[-1].startswith('bundle={"claude-2.1.331-release"'))

    def test_claude_channels_and_a_red_record(self) -> None:
        done = self.run_script("plan", "--engine", "claude", "--channel", "latest=2.1.331", "--channel",
                               "stable=2.1.331", "--default-sha", SHA, "--out", str(self.root / "plan.json"))
        self.assertEqual(done.returncode, 0, done.stderr)
        plan = json.loads((self.root / "plan.json").read_text())
        self.assertEqual([(e["version"], e["served"]) for e in plan["entries"]], [("2.1.331", ["latest", "stable"])])
        report = self.root / "report.md"
        report.write_text(REFUSING)
        verdicts = self.root / "verdicts"
        verdicts.mkdir()
        done = self.run_script("verdict", "--claude-report", str(report), "--version", "2.1.331", "--served",
                               "latest,stable", "--out", str(verdicts / "claude-2.1.331-release.watch.json"))
        self.assertEqual(done.returncode, 0)
        (self.root / "bundle.json").write_text(self.run_script("bundle", "--dir", str(verdicts)).stdout)
        done = self.run_script("record", "--plan", str(self.root / "plan.json"), "--bundle", str(self.root / "bundle.json"),
                               "--out-state", str(self.root / "state.json"), "--amber", str(self.root / "amber.json"),
                               "--summary", str(self.root / "summary.md"))
        self.assertEqual(done.returncode, 1)
        self.assertTrue((self.root / "summary.md").read_text().startswith(
            "Stopped: Claude Code 2.1.331 (latest, stable): Read mode refused this Claude Code"))
        self.assertEqual(self.run_script("plan", "--engine", "claude", "--channel", "nightly=1.0.0", "--default-sha", SHA,
                                         "--out", str(self.root / "p.json")).returncode, 2)


if __name__ == "__main__":
    unittest.main()
