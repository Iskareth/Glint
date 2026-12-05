#!/usr/bin/env python3
"""Tests for Tools/claude-docs-watch.py, the Claude Code reader (AL-3, CA-12).

    python3 Tools/tests/test_claude_docs_watch.py   (or: python3 -m unittest discover -s Tools/tests)

Offline: pages are written here in the docs' own Markdown shape; Glint's
words are read from this repository's recipes.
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
from typing import Any, Dict

TOOLS = Path(__file__).resolve().parent.parent
REPO = TOOLS.parent
SCRIPT = Path(os.environ.get("GLINT_CLAUDE_DOCS_WATCH_UNDER_TEST", str(TOOLS / "claude-docs-watch.py")))


def load(name: str, path: Path) -> Any:
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


reader = load("claude_docs_watch", SCRIPT)
WORDS = reader.terms(REPO)
GLINT_PATHS = reader.glint_managed_paths(REPO)

CLI_REFERENCE = """# CLI reference

| Flag | Description |
| :- | :- |
| `--tools` | Restrict which built-in tools Claude can use. `""` disables all tools. |
| `--theme` | Pick a colour theme for the terminal. |
| `--no-session-persistence` | Disable session persistence. |
"""

MANAGED = """# Managed settings

On macOS, Claude Code reads `/Library/Application Support/ClaudeCode/managed-settings.json` and the
MDM profiles `/Library/Managed Preferences/com.anthropic.claudecode.plist` and
`/Library/Managed Preferences/<username>/com.anthropic.claudecode.plist`.
"""

CHANGELOG = """# Changelog

## 2.1.330

- Fixed a crash when resizing the terminal
- MCP servers now reconnect faster

## 2.1.329

- Improved plugin marketplace search
"""


class WordsTests(unittest.TestCase):
    def test_glints_flags_come_from_its_recipes(self) -> None:
        flags = reader.glint_flags(REPO)
        for flag in ("--tools", "--settings", "--safe-mode", "--setting-sources", "--strict-mcp-config",
                     "--no-session-persistence", "--disallowedTools", "--permission-prompt-tool", "--restricted"):
            self.assertIn(flag, flags)
        self.assertTrue(all(f.startswith("--") for f in flags))

    def test_glints_managed_paths_come_from_act_rules(self) -> None:
        self.assertEqual(GLINT_PATHS, ["/Library/Application Support/ClaudeCode",
                                       "/Library/Managed Preferences/{user}/com.anthropic.claudecode.plist",
                                       "/Library/Managed Preferences/com.anthropic.claudecode.plist"])

    def test_words_are_matched_whole(self) -> None:
        self.assertEqual(reader.named("Removed `--tools` in favour of --allowed", WORDS), ["--tools"])
        self.assertEqual(reader.named("Added --tools-preset", WORDS), [])
        self.assertEqual(reader.named("/clearly better", WORDS), [])
        self.assertEqual(reader.named("`/clear` now keeps the plan", WORDS), ["/clear"])
        self.assertIn("apiKeySource", reader.named("The init message's apiKeySource field is renamed", WORDS))
        self.assertEqual(reader.named("Improved plugin marketplace search and MCP tools", WORDS), [])

    def test_a_tree_without_the_recipes_is_blind(self) -> None:
        root = Path(tempfile.mkdtemp())
        try:
            with self.assertRaises(reader.Blind):
                reader.glint_flags(root)
            with self.assertRaises(reader.Blind):
                reader.glint_managed_paths(root)
        finally:
            shutil.rmtree(root)


class DiffTests(unittest.TestCase):
    def test_moved_lines_are_no_change_and_rewraps_are_ignored(self) -> None:
        old = reader.lines_of("a\n\nb   c\n```\nd\n")
        new = reader.lines_of("d\n  b c\na\n")
        self.assertEqual(reader.diff(old, new), ([], []))
        self.assertEqual(reader.diff(["a", "a"], ["a"]), ([], ["a"]))

    def test_managed_paths_and_placeholders(self) -> None:
        documented = reader.doc_managed_paths(MANAGED)
        self.assertEqual(len(documented), 3)
        self.assertTrue(all(reader.covered(p, GLINT_PATHS) for p in documented))
        self.assertFalse(reader.covered("/Library/Application Support/AnthropicPolicy/managed.json", GLINT_PATHS))
        self.assertTrue(reader.covered("/Library/Managed Preferences/${USER}/com.anthropic.claudecode.plist", GLINT_PATHS))
        self.assertFalse(reader.covered("/Library/Managed Preferences/a/b/com.anthropic.claudecode.plist", GLINT_PATHS))


class DayTests(unittest.TestCase):
    def day(self, texts: Dict[str, str], previous: Dict[str, Any]) -> Dict[str, Any]:
        return reader.read_day(texts, previous, WORDS, GLINT_PATHS)

    def test_the_first_day_keeps_a_copy_and_says_nothing(self) -> None:
        result = self.day({"cli-reference": CLI_REFERENCE, "managed-settings": MANAGED, "changelog": CHANGELOG}, {})
        self.assertEqual(result["verdict"], "green")
        self.assertIn("a first copy kept of cli-reference, managed-settings", reader.headline(result))

    def test_a_change_that_names_a_glint_flag_is_amber_with_its_line(self) -> None:
        new = CLI_REFERENCE.replace('`""` disables all tools.', '`""` now keeps the Read tool.')
        result = self.day({"cli-reference": new}, {"cli-reference": CLI_REFERENCE})
        self.assertEqual(result["verdict"], "amber")
        self.assertTrue(reader.headline(result).startswith("The Claude Code docs changed where Glint looks: "
                                                           "cli-reference names --tools (2 lines)"))
        report = reader.markdown(result)
        self.assertIn("+ | `--tools` | Restrict which built-in tools Claude can use. `\"\"` now keeps the Read tool. |", report)
        self.assertIn("names `--tools`", report)

    def test_other_changes_are_listed_and_never_alert(self) -> None:
        new = CLI_REFERENCE.replace("Pick a colour theme", "Choose a colour theme")
        result = self.day({"cli-reference": new}, {"cli-reference": CLI_REFERENCE})
        self.assertEqual(result["verdict"], "green")
        self.assertIn("Also changed, naming nothing of Glint's (no alert): 2 line(s).", reader.markdown(result))

    def test_changelog_lines_that_name_glints_words_and_only_those(self) -> None:
        new = CHANGELOG.replace("## 2.1.330\n", "## 2.1.331\n\n- `--setting-sources \"\"` now also skips managed policy\n"
                                                "- Plugins load in parallel\n- New MCP OAuth flow\n\n## 2.1.330\n")
        result = self.day({"changelog": new}, {"changelog": CHANGELOG})
        self.assertEqual(result["verdict"], "amber")
        self.assertEqual([(h, w) for h, _, w in result["changelog"]], [("2.1.331", ["--setting-sources"])])
        self.assertIn("the changelog names --setting-sources (1 line)", reader.headline(result))

    def test_a_managed_location_glint_does_not_check_is_amber(self) -> None:
        moved = MANAGED + "\nNew in 2.1.340: `/Library/Application Support/Anthropic/ClaudeCode/policy.json`.\n"
        result = self.day({"managed-settings": moved}, {})
        self.assertEqual(result["verdict"], "amber", "CA-12 needs no baseline")
        self.assertEqual(result["uncoveredManagedPaths"], ["/Library/Application Support/Anthropic/ClaudeCode/policy.json"])
        self.assertIn("which Glint does not check (CA-12)", reader.headline(result))

    def test_the_tell_key_follows_the_change(self) -> None:
        a = self.day({"changelog": CHANGELOG + "\n- `--tools` changed\n"}, {"changelog": CHANGELOG})
        b = self.day({"changelog": CHANGELOG + "\n- `--tools` changed\n"}, {"changelog": CHANGELOG})
        c = self.day({"changelog": CHANGELOG + "\n- `--settings` changed\n"}, {"changelog": CHANGELOG})
        self.assertEqual(a["tellKey"], b["tellKey"])
        self.assertNotEqual(a["tellKey"], c["tellKey"])
        self.assertTrue(a["tellKey"].startswith("claude docs "))


class CommandLineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.root = Path(tempfile.mkdtemp(prefix="glint-docs-watch-"))

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def run_script(self, *args: str) -> subprocess.CompletedProcess:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}
        return subprocess.run([sys.executable, str(SCRIPT), "--glint", str(REPO), *args], capture_output=True,
                              text=True, env=env, cwd=str(self.root), stdin=subprocess.DEVNULL, timeout=60)

    def test_two_days(self) -> None:
        page = self.root / "cli.md"
        page.write_text(CLI_REFERENCE)
        state, verdict = self.root / "state", self.root / "v.json"
        done = self.run_script("--state-dir", str(state), "--page", "cli-reference=%s" % page, "--verdict", str(verdict))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(json.loads(verdict.read_text())["verdict"], "green")
        self.assertTrue((state / "cli-reference.md").is_file())
        page.write_text(CLI_REFERENCE.replace("Disable session persistence.", "Deprecated: sessions persist."))
        done = self.run_script("--state-dir", str(state), "--page", "cli-reference=%s" % page, "--verdict", str(verdict))
        data = json.loads(verdict.read_text())
        self.assertEqual(data["verdict"], "amber")
        self.assertIn("--no-session-persistence", data["headline"])
        # The third day compares against the second.
        done = self.run_script("--state-dir", str(state), "--page", "cli-reference=%s" % page, "--verdict", str(verdict))
        self.assertEqual(json.loads(verdict.read_text())["verdict"], "green")

    def test_unreadable_is_amber_once_and_keeps_yesterday(self) -> None:
        state, verdict = self.root / "state", self.root / "v.json"
        state.mkdir()
        (state / "cli-reference.md").write_text(CLI_REFERENCE)
        done = self.run_script("--state-dir", str(state), "--page", "cli-reference=%s" % (self.root / "missing.md"),
                               "--verdict", str(verdict))
        self.assertEqual(done.returncode, 4)
        data = json.loads(verdict.read_text())
        self.assertEqual(data["verdict"], "amber")
        self.assertTrue(data["tellKey"].startswith("claude docs unreadable "))
        self.assertEqual((state / "cli-reference.md").read_text(), CLI_REFERENCE)
        self.assertEqual(self.run_script("--state-dir", str(state)).returncode, 2)
        self.assertEqual(self.run_script("--state-dir", str(state), "--page", "faq=x").returncode, 2)


if __name__ == "__main__":
    unittest.main()
