#!/usr/bin/env python3
"""Tests for Tools/codex-watch-source.py, the Codex watch's Tier 1.

    python3 Tools/tests/test_codex_watch_source.py   (or: python3 -m unittest discover -s Tools/tests)

Offline: no network, no codex. A features/src/lib.rs shaped like Codex's is
written from the reviewed table Tools/fixtures/codex-features/0.172.0.json
(names, stages, defaults and the doc lines lane C read at rust-v0.172.0) and
Glint's own lists, so the classification is held to the same table
CodexLearnTableTests holds CodexLearn to.
"""

from __future__ import annotations

import dataclasses
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

TOOLS = Path(__file__).resolve().parent.parent
REPO = TOOLS.parent
#: A mutation run points this at a mutated copy; the repository's file is never edited for it.
SCRIPT = Path(os.environ.get("GLINT_CODEX_WATCH_SOURCE_UNDER_TEST", str(TOOLS / "codex-watch-source.py")))
PROBE = TOOLS / "spike-codex-act.py"
TABLE = TOOLS / "fixtures" / "codex-features" / "0.172.0.json"
PINNED = TOOLS / "fixtures" / "codex-schema" / "0.172.0"


def load(name: str, path: Path) -> Any:
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


watch = load("codex_watch_source", SCRIPT)
RULE = watch.load_rule(REPO)
TABLE_DATA = json.loads(TABLE.read_text(encoding="utf-8"))


def camel(key: str) -> str:
    """A variant name for a key - `Feature::CliDaybreak` for `cli_daybreak` -
    with anything a Rust identifier cannot hold left out."""
    import re
    return "".join(part[:1].upper() + part[1:] for part in re.split(r"[^A-Za-z0-9]+", key)) or "X"


def rust_source(entries: Sequence[Dict[str, Any]], padding: int = 40) -> str:
    """A features/src/lib.rs in Codex's shape (rust-v0.172.0, read as text):
    `pub enum Feature` with `///` doc lines, then the FEATURES registry.
    Each entry: key, stage (a Stage variant name or raw text), default
    (True/False or raw text), doc (lines)."""
    entries = list(entries) + [
        {"key": "padding_flag_%02d" % n, "stage": "UnderDevelopment", "default": False, "doc": []}
        for n in range(padding)]
    lines = ["//! Centralized feature flags.", "", "use std::collections::BTreeMap;", "",
             "/// High-level lifecycle stage for a feature.", "#[derive(Debug, Clone, Copy, PartialEq, Eq)]",
             "pub enum Stage {", "    UnderDevelopment,", "    Experimental {", "        name: &'static str,",
             "    },", "    Stable,", "    Deprecated,", "    Removed,", "}", "",
             "#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]", "pub enum Feature {",
             "    // Stable."]
    for entry in entries:
        for doc in entry.get("doc") or []:
            lines.append("    ///" + (" " + doc if doc else ""))
        lines.append("    %s," % entry.get("variant", camel(entry["key"])))
    lines += ["}", "", "/// Single, easy-to-read registry of all feature definitions.",
              "pub const FEATURES: &[FeatureSpec] = &["]
    for entry in entries:
        stage = entry["stage"]
        if stage == "Experimental":
            stage_text = ('Stage::Experimental {\n            name: "A name, with a comma",\n'
                          '            menu_description: "Try it { now }.",\n            announcement: "",\n        }')
        elif stage.startswith("Stage::") or stage.startswith("if "):
            stage_text = stage
        else:
            stage_text = "Stage::%s" % stage
        default = entry["default"]
        default_text = default if isinstance(default, str) else ("true" if default else "false")
        lines += ["    FeatureSpec {", "        id: Feature::%s," % entry.get("variant", camel(entry["key"])),
                  '        key: "%s",' % entry["key"], "        stage: %s," % stage_text,
                  "        default_enabled: %s," % default_text, "    },"]
    lines += ["];", "", "pub fn feature_for_key(key: &str) -> Option<Feature> { None }", ""]
    return "\n".join(lines)


STAGE_OF = {"stable": "Stable", "removed": "Removed", "underDevelopment": "UnderDevelopment", "beta": "Experimental",
            "deprecated": "Deprecated"}


def glints_own_entries(rule: Any = RULE) -> List[Dict[str, Any]]:
    """What 0.155.1 knew: Glint's own written flags on by default (the worst
    case), the allowed ones on, the removed ones it knows on at stage removed."""
    own = [{"key": n, "stage": "Stable", "default": True, "doc": ["Glint switches this off."]}
           for n in rule.disabled]
    own += [{"key": n, "stage": "Stable", "default": False, "doc": []} for n in rule.enabled]
    own += [{"key": n, "stage": "Stable", "default": True, "doc": []} for n in sorted(rule.allowed)
            if n not in rule.enabled]
    own += [{"key": n, "stage": "Removed", "default": True, "doc": []} for n in sorted(rule.removed_known)]
    return own


def table_entries() -> List[Dict[str, Any]]:
    seen = set()
    out = []
    for flag in TABLE_DATA["flags"]:
        seen.add(flag["name"])
        out.append({"key": flag["name"], "stage": STAGE_OF[flag["stage"]], "default": flag["defaultEnabled"],
                    "doc": flag["doc"]})
    for flag in TABLE_DATA["removedStageEnabled"]:
        if flag["name"] not in seen and flag["name"] not in RULE.removed_known:
            seen.add(flag["name"])
            out.append({"key": flag["name"], "stage": "Removed", "default": True, "doc": flag["doc"]})
    return out


def registry(*extra: Dict[str, Any], without: Iterable[str] = (), padding: int = 40) -> Dict[str, Any]:
    drop = set(without)
    entries = [e for e in glints_own_entries() if e["key"] not in drop]
    keys = {e["key"] for e in entries}
    for entry in extra:
        if entry["key"] in keys:
            entries = [e for e in entries if e["key"] != entry["key"]]
        entries.append(entry)
    return watch.parse_features(rust_source(entries, padding=padding))


def flag(key: str, stage: str = "Stable", default: Any = True, doc: Sequence[str] = ("A new flag.",)) -> Dict[str, Any]:
    return {"key": key, "stage": stage, "default": default, "doc": list(doc)}


def source_0_172_0() -> str:
    return rust_source(glints_own_entries() + table_entries())


class RuleTests(unittest.TestCase):
    def test_the_rule_is_read_from_glints_swift_and_agrees_with_the_probe(self) -> None:
        probe = load("spike_codex_act_for_watch", PROBE)
        self.assertEqual(list(RULE.disabled), probe.READ_DISABLED_FEATURES)
        self.assertEqual(list(RULE.enabled), probe.READ_ENABLED_FEATURES)
        self.assertEqual(list(RULE.disabled_skills), probe.READ_DISABLED_SKILLS)
        self.assertEqual(set(RULE.allowed), probe.READ_ALLOWED_ENABLED)
        self.assertEqual(set(RULE.removed_known), probe.READ_REMOVED_KNOWN_ENABLED)
        self.assertEqual(set(RULE.kept_at_default), probe.LEARN_KEEP_AT_DEFAULT)
        self.assertEqual(list(RULE.protection_words), probe.LEARN_PROTECTION_WORDS)
        self.assertEqual(list(RULE.act_only_words), probe.LEARN_ACT_ONLY_WORDS)
        self.assertEqual(set(RULE.act_enabled), probe.LEARN_ACT_ENABLED)
        self.assertEqual((RULE.shell_gated, RULE.shell), (probe.SHELL_GATED_FEATURE, probe.SHELL_FEATURE))
        self.assertEqual(set(TABLE_DATA["rules"]["keepAtDefault"]), set(RULE.kept_at_default))
        self.assertEqual(TABLE_DATA["rules"]["protectionWords"], list(RULE.protection_words))
        self.assertEqual(TABLE_DATA["rules"]["actOnlyWords"], list(RULE.act_only_words))
        # verifiedVersions = [testedVersion]: the identifier is resolved.
        self.assertEqual(RULE.verified, ("0.155.1",))
        self.assertEqual(RULE.pinned_schema, PINNED)
        self.assertIn("0.172.0", RULE.tables)
        # The same verdict as the probe's mirror for every name the table holds.
        for item in TABLE_DATA["flags"]:
            for act in (False, True):
                self.assertEqual(RULE.keeps_at_default(item["name"], act), probe.keeps_at_default(item["name"], act))
                self.assertEqual(RULE.may_learn_off(item["name"], act), probe.may_learn_off(item["name"], act))

    def test_a_tree_without_the_rule_is_blind(self) -> None:
        root = Path(tempfile.mkdtemp(prefix="glint-watch-rule-"))
        try:
            with self.assertRaises(watch.Blind):
                watch.load_rule(root)
            recipe = root / watch.RECIPE_REL
            recipe.parent.mkdir(parents=True)
            recipe.write_text((REPO / watch.RECIPE_REL).read_text(encoding="utf-8")
                              .replace("static let disabledFeatures", "static let switchedOffFeatures"))
            shutil.copy(REPO / watch.LEARN_REL, root / watch.LEARN_REL)
            with self.assertRaisesRegex(watch.Blind, "disabledFeatures"):
                watch.load_rule(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)


class ParseTests(unittest.TestCase):
    def test_codexs_shape_is_read(self) -> None:
        flags = watch.parse_features(source_0_172_0())
        self.assertEqual(flags["write_stdin_approval"].stage, "stable")
        self.assertIs(flags["write_stdin_approval"].default, True)
        self.assertEqual(flags["worktrees"].stage, "removed")
        self.assertEqual(flags["instant_interrupt"].stage, "underDevelopment")
        self.assertEqual(watch.doc_line(flags["write_stdin_approval"]),
                         "Require approval before writing input to escalated unified-exec terminals.")
        # Several doc lines, a blank one among them, joined.
        self.assertEqual(watch.doc_line(flags["guardian_reuse_parent_compaction"]),
                         "Reuse encrypted parent compaction when restarting Guardian review sessions. "
                         "When disabled, retain an independent review transcript across parent compaction.")

    def test_an_experimental_stage_with_fields_and_braces_in_strings(self) -> None:
        flags = registry(flag("shiny_thing", "Experimental"))
        self.assertEqual(flags["shiny_thing"].stage, "beta")
        self.assertIs(flags["shiny_thing"].default, True)

    def test_defaults_built_per_platform(self) -> None:
        self.assertIs(watch.judge_default("cfg!(windows)"), False)
        self.assertIs(watch.judge_default("!cfg!(windows)"), True)
        self.assertIs(watch.judge_default('cfg!(target_os = "macos")'), True)
        self.assertIs(watch.judge_default('cfg!(target_os = "linux")'), False)
        self.assertIs(watch.judge_default('cfg!(any(target_os = "linux", target_os = "macos"))'), True)
        self.assertIs(watch.judge_default('cfg!(all(unix, not(target_os = "macos")))'), False)
        self.assertIsNone(watch.judge_default("some_function()"))
        self.assertIsNone(watch.judge_default('cfg!(feature = "x")'))
        flags = registry(flag("secret_storage", default="cfg!(windows)"), flag("odd_default", default="compute()"))
        self.assertIs(flags["secret_storage"].default, False)
        self.assertIsNone(flags["odd_default"].default)
        self.assertEqual(flags["odd_default"].default_text, "compute()")

    def test_a_stage_chosen_at_build_time(self) -> None:
        flags = registry(flag("built_both_ways", stage='if cfg!(windows) { Stage::Stable } else { Stage::UnderDevelopment }'))
        self.assertEqual(flags["built_both_ways"].stage, "conditional")

    def test_fields_in_another_order(self) -> None:
        text = source_0_172_0().replace(
            '        key: "cli_daybreak",\n        stage: Stage::Stable,\n        default_enabled: true,',
            '        default_enabled: true,\n        stage: Stage::Stable,\n        key: "cli_daybreak",')
        self.assertIn('key: "cli_daybreak",\n    },', text)
        flags = watch.parse_features(text)
        self.assertEqual((flags["cli_daybreak"].stage, flags["cli_daybreak"].default), ("stable", True))

    def test_a_changed_format_is_blind_never_green(self) -> None:
        good = source_0_172_0()
        for broken, why in ((good.replace("pub const FEATURES: &[FeatureSpec] = &[", "pub static REGISTRY: &[Spec] = &["),
                             "no `pub const FEATURES"),
                            (good.replace("pub enum Feature {", "pub enum FeatureId {"), "no `pub enum Feature"),
                            (good.replace("default_enabled:", "enabled_by_default:"), "without its id"),
                            (good.replace("stage: Stage::", "stage: Lifecycle::"), "names no Stage"),
                            (rust_source(glints_own_entries()[:3], padding=0), "entries; its format changed")):
            with self.assertRaisesRegex(watch.Blind, why):
                watch.parse_features(broken)

    def test_a_key_listed_twice_is_blind(self) -> None:
        with self.assertRaisesRegex(watch.Blind, "listed twice"):
            watch.parse_features(rust_source(glints_own_entries() + [flag("cli_daybreak"), flag("cli_daybreak")]))


class ClassifyTests(unittest.TestCase):
    def check(self, flags: Dict[str, Any], history: Sequence[Tuple[str, Dict[str, Any]]] = (),
              version: str = "0.200.0") -> Dict[str, Any]:
        return watch.classify(version, flags, RULE, list(history))

    def test_0_172_0_is_the_reviewed_table(self) -> None:
        result = self.check(watch.parse_features(source_0_172_0()), version="0.172.0")
        read = {f["name"]: f["read"] for f in TABLE_DATA["flags"]}
        act = {f["name"]: f["act"] for f in TABLE_DATA["flags"]}
        adapted = result["adapted"]
        self.assertEqual(result["verdict"], "amber", result["headline"])
        self.assertEqual(adapted["learnedOff"], sorted(n for n, v in read.items() if v == "switchOff"))
        self.assertEqual(adapted["keptAtDefault"], sorted(n for n, v in read.items() if v == "keepAtDefault"))
        self.assertEqual(adapted["removedByStage"], sorted(n for n, v in read.items() if v == "removedStage"))
        self.assertEqual(len(adapted["learnedOff"]), 21)
        self.assertEqual(len(adapted["keptAtDefault"]), 6)
        self.assertEqual(adapted["removedByStage"], ["realtime_conversation", "worktrees"])
        self.assertEqual(adapted["actAlsoKeptAtDefault"],
                         sorted(n for n, v in act.items() if v == "keepAtDefault" and read[n] != "keepAtDefault"))
        self.assertTrue(result["restartOnFreshInstall"])
        self.assertEqual(result["reasons"], [])
        # Every name the report names carries its doc line.
        self.assertEqual(result["docs"]["write_stdin_approval"],
                         "Require approval before writing input to escalated unified-exec terminals.")
        self.assertTrue(result["headline"].startswith("Codex 0.172.0: Glint adapted - switches off 21 flags ("))

    def test_each_flag_alone_gets_the_tables_verdict(self) -> None:
        expect = {"switchOff": "learnedOff", "keepAtDefault": "keptAtDefault", "removedStage": "removedByStage"}
        for item in TABLE_DATA["flags"]:
            entry = flag(item["name"], STAGE_OF[item["stage"]], item["defaultEnabled"], item["doc"])
            flags = registry(entry)
            for act, column in ((False, "read"), (True, "act")):
                run = watch.simulate(flags, RULE, act=act)
                self.assertIsNone(run.refusal, item["name"])
                bucket = {"learnedOff": run.learned, "keptAtDefault": run.kept, "removedByStage": run.removed}
                self.assertEqual([k for k, v in bucket.items() if item["name"] in v], [expect[item[column]]],
                                 "%s in %s" % (item["name"], column))

    def test_what_0_155_1_knew_is_green(self) -> None:
        result = self.check(registry(), version="0.155.1")
        self.assertEqual(result["verdict"], "green", result["headline"])
        self.assertFalse(result["restartOnFreshInstall"])

    def test_a_name_no_learn_may_write_is_red(self) -> None:
        for name in ("brand.new", "Odd_Name", "a" * 65):
            result = self.check(registry(flag(name)))
            self.assertEqual(result["verdict"], "red", name)
            self.assertIn("ChatGPT answers would stop on a fresh install", result["headline"])
            self.assertIn("a Codex feature Glint does not allow is enabled", result["headline"])

    def test_a_flag_on_by_default_glint_knows_nothing_of_is_learned(self) -> None:
        result = self.check(registry(flag("cli_new_thing", doc=["Do a new thing."])))
        self.assertEqual(result["verdict"], "amber")
        self.assertEqual(result["adapted"]["learnedOff"], ["cli_new_thing"])
        self.assertEqual(result["docs"]["cli_new_thing"], "Do a new thing.")
        # Off by default: nothing to say.
        self.assertEqual(self.check(registry(flag("cli_new_thing", default=False)))["verdict"], "green")
        # A default this tool cannot judge is taken as on, and said.
        odd = self.check(registry(flag("cli_new_thing", default="compute()")))
        self.assertEqual(odd["adapted"]["learnedOff"], ["cli_new_thing"])
        self.assertEqual(odd["conditionalDefaults"], ["cli_new_thing"])

    def test_a_protection_word_is_kept_at_default_never_learned(self) -> None:
        for name in ("auto_approve_shell", "sandbox_lite", "trusted_dirs", "deny_paths", "guard_rails"):
            result = self.check(registry(flag(name)))
            self.assertEqual(result["verdict"], "amber", name)
            self.assertEqual(result["adapted"]["keptAtDefault"], [name])
            self.assertEqual(result["adapted"]["learnedOff"], [])

    def test_al2_a_learned_flags_doc_naming_a_protection_is_red(self) -> None:
        # The design's four words (AL-2), pinned here: the loop below reads the script's own list.
        self.assertEqual(watch.DOC_PROTECTION_WORDS, ("approval", "sandbox", "untrusted", "permission"))
        # The name holds no protection word, so Glint would learn it off; its doc line names one,
        # in any case and anywhere in a word: red, naming the flag and the word, with the doc line.
        for word in watch.DOC_PROTECTION_WORDS:
            for doc in (["Skip the %s step." % word], ["Faster start.", "Runs %sS later." % word.upper()],
                        ["Run un%sed." % word]):
                result = self.check(registry(flag("cli_new_thing", doc=doc)))
                self.assertEqual(result["verdict"], "red", (word, doc))
                self.assertEqual(result["docProtection"], {"cli_new_thing": [word]})
                self.assertIn("Glint would switch off cli_new_thing, whose doc line names %s" % word,
                              result["headline"])
                self.assertEqual(result["adapted"]["learnedOff"], ["cli_new_thing"])
                self.assertEqual(result["docs"]["cli_new_thing"], " ".join(doc))
        # Two words, said once each, in the list's order.
        both = self.check(registry(flag("cli_new_thing", doc=["A permission for the sandbox."])))
        self.assertIn("names sandbox and permission", both["headline"])
        # Not switched off, so nothing to see: kept at default by its name, off by default, at stage removed.
        for entry in (flag("sandbox_lite", doc=["Approval, sandbox."]),
                      flag("cli_new_thing", default=False, doc=["Approval, sandbox."]),
                      flag("cli_new_thing", "Removed", doc=["Approval, sandbox."])):
            result = self.check(registry(entry))
            self.assertNotEqual(result["verdict"], "red", entry)
            self.assertEqual(result["docProtection"], {})
        # A doc line that names none of the four stays amber.
        self.assertEqual(self.check(registry(flag("cli_new_thing", doc=["Trust and safety, reviewed."])))["verdict"],
                         "amber")

    def test_al2_a_flag_learned_on_an_earlier_codex_is_judged_by_todays_doc_line(self) -> None:
        # Learned off on 0.180.0, whose doc line named nothing; this version's names a protection.
        earlier = registry(flag("cli_daybreak", doc=["Daybreak."]))
        now = registry(flag("cli_daybreak", doc=["Daybreak, now with its own sandbox."]))
        result = self.check(now, history=[("0.180.0", earlier)])
        self.assertEqual(result["verdict"], "red", result["headline"])
        self.assertEqual(result["docProtection"], {"cli_daybreak": ["sandbox"]})
        self.assertEqual(result["docs"]["cli_daybreak"], "Daybreak, now with its own sandbox.")

    def test_al2_a_review_with_the_same_doc_line_ends_the_alarm(self) -> None:
        doc = ["Requirements-only gate.", "", "Permission does not establish availability."]
        entry = flag("cli_voice", doc=doc)

        def reviewed(read: str, lines: Sequence[str]) -> Any:
            table = {"codexVersion": "0.199.0", "flags": [{"name": "cli_voice", "read": read, "doc": list(lines)}]}
            return dataclasses.replace(RULE, tables={"0.199.0": table})

        def verdict(rule: Any) -> Dict[str, Any]:
            return watch.classify("0.200.0", registry(entry), rule, [])

        self.assertEqual(verdict(dataclasses.replace(RULE, tables={}))["verdict"], "red")
        self.assertEqual(verdict(reviewed("switchOff", doc))["verdict"], "amber")
        self.assertEqual(verdict(reviewed("switchOff", doc))["docProtection"], {})
        # The doc line changed since the review: red again. A review that kept it at default is not one that
        # switches it off.
        self.assertEqual(verdict(reviewed("switchOff", ["Permission is now a protection."]))["verdict"], "red")
        self.assertEqual(verdict(reviewed("keepAtDefault", doc))["verdict"], "red")
        # Another flag's review covers nothing.
        other = {"codexVersion": "0.199.0", "flags": [{"name": "cli_other", "read": "switchOff", "doc": doc}]}
        self.assertEqual(verdict(dataclasses.replace(RULE, tables={"0.199.0": other}))["verdict"], "red")

    def test_al2_0_172_0_is_amber_only_because_its_table_reviewed_in_app_voice(self) -> None:
        # in_app_voice's doc line says "Permission does not establish Voice availability": without the reviewed
        # table the watch would go red on it, so the table, not the words, is what keeps 0.172.0 amber.
        flags = watch.parse_features(source_0_172_0())
        bare = watch.classify("0.172.0", flags, dataclasses.replace(RULE, tables={}), [])
        self.assertEqual(bare["verdict"], "red")
        self.assertEqual(bare["docProtection"], {"in_app_voice": ["permission"]})
        self.assertEqual(self.check(flags, version="0.172.0")["docProtection"], {})

    def test_one_of_glints_own_flags_gone_is_red(self) -> None:
        result = self.check(registry(without=["shell_tool"]))
        self.assertEqual(result["verdict"], "red")
        self.assertIn("did not report every feature Glint switches off as off (shell_tool)", result["headline"])
        self.assertIn("Glint's own switched-off flags are gone from Codex: shell_tool", result["reasons"])
        # unified_exec has its own rule (it stays on with every flag off): gone, it is not missed.
        self.assertEqual(self.check(registry(without=["unified_exec"]))["verdict"], "green")

    def test_one_of_glints_own_flags_made_permanent_is_red(self) -> None:
        result = self.check(registry(flag("shell_tool", "Removed")))
        self.assertEqual(result["verdict"], "red")
        self.assertIn("has become permanent in this Codex (shell_tool)", result["headline"])
        # Removed and off by default: no switch is needed any more.
        self.assertEqual(self.check(registry(flag("shell_tool", "Removed", default=False)))["verdict"], "green")

    def test_a_flag_learned_on_an_earlier_codex_made_permanent_is_red(self) -> None:
        earlier = registry(flag("cli_daybreak"))
        now = registry(flag("cli_daybreak", "Removed"))
        result = self.check(now, history=[("0.180.0", earlier)])
        self.assertEqual(result["verdict"], "red")
        self.assertIn("after earlier versions' learns", result["headline"])
        self.assertIn("(cli_daybreak)", result["headline"])
        # Without that history it is a removed flag Glint never switched off: allowed by its stage.
        alone = self.check(now)
        self.assertEqual(alone["verdict"], "amber")
        self.assertEqual(alone["adapted"]["removedByStage"], ["cli_daybreak"])

    def test_r5_a_learned_flag_deleted_outright_is_amber_never_red(self) -> None:
        earlier = registry(flag("cli_daybreak", doc=["Daybreak, gone later."]))
        result = self.check(registry(), history=[("0.180.0", earlier)])
        self.assertEqual(result["verdict"], "amber", result["headline"])
        self.assertEqual(result["adapted"]["learnedEarlierGone"], ["cli_daybreak"])
        self.assertEqual(result["docs"]["cli_daybreak"], "Daybreak, gone later.")
        self.assertIn("no longer finds cli_daybreak, learned off on an earlier Codex", result["headline"])

    def test_a_flag_glint_turns_on_gone_is_amber(self) -> None:
        result = self.check(registry(without=["skip_host_skill_discovery"]))
        self.assertEqual(result["verdict"], "amber")
        self.assertEqual(result["adapted"]["glintsOwnOnGone"], ["skip_host_skill_discovery"])

    def test_new_since_the_previous_version_is_named(self) -> None:
        previous = registry(flag("cli_daybreak"))
        result = self.check(registry(flag("cli_daybreak"), flag("cli_dusk")), history=[("0.199.0", previous)])
        self.assertEqual(result["adapted"]["newSincePrevious"], ["cli_dusk"])
        self.assertEqual(result["adapted"]["learnedOff"], ["cli_daybreak", "cli_dusk"])
        self.assertIn("new since 0.199.0: cli_dusk", result["headline"])

    def test_the_restart_may_not_learn(self) -> None:
        # A Codex whose report learns, and whose restart reports more: refused, like the engine.
        flags = registry(flag("cli_daybreak"))
        original = watch.report_of

        def moving(fl: Any, rule: Any, written_off: Any) -> Any:
            entries = original(fl, rule, written_off)
            if "cli_daybreak" in written_off:
                entries.append({"name": "cli_dusk", "stage": "stable", "enabled": True, "defaultEnabled": True})
            return entries

        watch.report_of = moving
        try:
            run = watch.simulate(flags, RULE)
        finally:
            watch.report_of = original
        self.assertEqual(run.refusal, "Codex reported something new again after Glint switched it off")


class CommandLineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.root = Path(tempfile.mkdtemp(prefix="glint-watch-cli-"))

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def write(self, name: str, text: str) -> Path:
        path = self.root / name
        path.write_text(text, encoding="utf-8")
        return path

    def run_script(self, *args: str) -> subprocess.CompletedProcess:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}
        # The Glint tree named, so a copy of the script elsewhere (a mutant) reads this one's rule.
        if args and args[0] == "check" and "--glint" not in args:
            args = args + ("--glint", str(REPO))
        return subprocess.run([sys.executable, str(SCRIPT), *args], capture_output=True, text=True, timeout=60,
                              cwd=str(self.root), env=env, stdin=subprocess.DEVNULL)

    def test_check_writes_the_report_and_the_verdict(self) -> None:
        source = self.write("lib.rs", source_0_172_0())
        report, verdict = self.root / "report.md", self.root / "verdict.json"
        done = self.run_script("check", "--version", "0.172.0", "--source", "0.172.0=%s" % source,
                               "--report", str(report), "--verdict", str(verdict))
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        text = report.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("Codex 0.172.0: Glint adapted - switches off 21 flags"))
        self.assertIn("**Glint would accept this Codex, and adapts to it.**", text)
        self.assertIn("- `write_stdin_approval` - Require approval before writing input", text)
        self.assertIn("## Allowed at stage removed (never switched off by Glint)", text)
        data = json.loads(verdict.read_text(encoding="utf-8"))
        self.assertEqual((data["verdict"], data["version"], data["tier"]), ("amber", "0.172.0", 1))

    def test_exit_codes(self) -> None:
        green = self.write("green.rs", rust_source(glints_own_entries()))
        red = self.write("red.rs", rust_source([e for e in glints_own_entries() if e["key"] != "hooks"]))
        self.assertEqual(self.run_script("check", "--version", "0.155.1", "--source", "0.155.1=%s" % green).returncode, 0)
        done = self.run_script("check", "--version", "0.200.0", "--source", "0.200.0=%s" % red)
        self.assertEqual(done.returncode, 1)
        self.assertTrue(done.stdout.startswith("Codex 0.200.0: ChatGPT answers would stop"))
        blind = self.write("blind.rs", "pub enum Feature { A, }\n")
        verdict = self.root / "v.json"
        done = self.run_script("check", "--version", "0.200.0", "--source", "0.200.0=%s" % blind, "--verdict", str(verdict))
        self.assertEqual(done.returncode, 4)
        self.assertIn("The Codex watch could not read what it needs", done.stdout)
        self.assertEqual(json.loads(verdict.read_text(encoding="utf-8"))["verdict"], "blind")
        self.assertEqual(self.run_script("check", "--version", "0.200.0").returncode, 2)

    def test_al2_the_report_names_the_flag_and_its_doc_line(self) -> None:
        source = self.write("al2.rs", rust_source(glints_own_entries() + [flag("cli_new_thing",
                                                                                doc=["Skip the sandbox step."])]))
        report = self.root / "report.md"
        done = self.run_script("check", "--version", "0.200.0", "--source", "0.200.0=%s" % source,
                               "--report", str(report))
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        text = report.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("Codex 0.200.0: Glint would switch off cli_new_thing, whose doc line names "
                                        "sandbox"), text)
        self.assertIn("## Switched off, though its doc line names a protection (AL-2)\n\n"
                      "- `cli_new_thing` - Skip the sandbox step.", text)
        # Not a refusal: Glint would run, so the report does not say it would refuse.
        self.assertIn("**Glint would switch off what may be a protection in this Codex.**", text)
        self.assertNotIn("**Glint would refuse this Codex.**", text)

    def test_history_from_sources_on_disk(self) -> None:
        old = self.write("old.rs", rust_source(glints_own_entries() + [flag("cli_daybreak")]))
        new = self.write("new.rs", rust_source(glints_own_entries()))
        done = self.run_script("check", "--version", "0.201.0", "--source", "0.200.0=%s" % old,
                               "--source", "0.201.0=%s" % new, "--verdict", str(self.root / "v.json"))
        self.assertEqual(done.returncode, 3, done.stdout)
        data = json.loads((self.root / "v.json").read_text(encoding="utf-8"))
        self.assertEqual(data["previous"], "0.200.0")
        self.assertEqual(data["adapted"]["learnedEarlierGone"], ["cli_daybreak"])

    def test_versions_newest_stable_tag_and_what_is_served(self) -> None:
        tags = self.write("tags.txt", "\n".join([
            "aaa\trefs/tags/rust-v0.171.0", "bbb\trefs/tags/rust-v0.172.0", "ccc\trefs/tags/rust-v0.173.0-alpha.2",
            "ddd\trefs/tags/rust-v0.99.9", "eee\trefs/tags/v1.0.0", "fff\trefs/tags/rust-v0.172.1"]))
        brew = self.write("brew.json", json.dumps({"version": "0.171.0", "url": "x"}))
        npm = self.write("npm.json", json.dumps({"version": "0.172.1"}))
        done = self.run_script("versions", "--tags-file", str(tags), "--brew-json", str(brew), "--npm-json", str(npm))
        self.assertEqual(done.returncode, 0, done.stderr)
        data = json.loads(done.stdout)
        self.assertEqual(data["newest"], "0.172.1")
        self.assertEqual(data["watch"], ["0.172.1", "0.171.0"])
        bad = self.write("bad.json", "{not json")
        done = self.run_script("versions", "--tags-file", str(tags), "--brew-json", str(bad), "--npm-json", str(bad))
        self.assertEqual(json.loads(done.stdout)["watch"], ["0.172.1"])


# --------------------------------------------------------------------------- #
# The approval path (the ChatGPT act build plan's C.4): small Rust-shaped
# files, never Codex's own text
# --------------------------------------------------------------------------- #

LABELS_PATH = "codex-rs/core/src/mcp_tool_call.rs"
POLICY_PATH = "codex-rs/connectors/src/app_tool_policy.rs"
FILE_PATH = "codex-rs/core/src/mcp_openai_file.rs"

#: The shape of rust-v0.172.0's approval question, as the act wire records
#: it: the question id made of a constant and `_`, four labels as constants.
#: Shaped after OpenAI Codex (https://github.com/openai/codex, Apache License
#: 2.0), rust-v0.172.0 core/src/mcp_tool_call.rs; the descriptions are made up.
APPROVAL_RS = """use codex_protocol::request_user_input::RequestUserInputQuestionOption;

pub(crate) const MCP_TOOL_APPROVAL_QUESTION_ID_PREFIX: &str = "mcp_tool_call_approval";
pub(crate) const MCP_TOOL_APPROVAL_ACCEPT: &str = "Allow";
pub(crate) const MCP_TOOL_APPROVAL_ACCEPT_FOR_SESSION: &str = "Allow for this session";
const MCP_TOOL_APPROVAL_ACCEPT_AND_REMEMBER: &str = "Allow and don't ask me again";
const MCP_TOOL_APPROVAL_CANCEL: &str = "Cancel";

fn question_id(id: &str) -> String {
    format!("{MCP_TOOL_APPROVAL_QUESTION_ID_PREFIX}_{id}")
}

fn options(remember: bool, persist: bool) -> Vec<RequestUserInputQuestionOption> {
    let mut options = vec![RequestUserInputQuestionOption {
        label: MCP_TOOL_APPROVAL_ACCEPT.to_string(),
        description: "Run it.".to_string(),
    }];
    if remember {
        options.push(RequestUserInputQuestionOption {
            label: MCP_TOOL_APPROVAL_ACCEPT_FOR_SESSION.to_string(),
            description: "Run it, and remember.".to_string(),
        });
    }
    if persist {
        options.push(RequestUserInputQuestionOption {
            label: MCP_TOOL_APPROVAL_ACCEPT_AND_REMEMBER.to_string(),
            description: "Run it, and remember for good.".to_string(),
        });
    }
    options.push(RequestUserInputQuestionOption {
        label: MCP_TOOL_APPROVAL_CANCEL.to_string(),
        description: "Do not run it.".to_string(),
    });
    options
}
"""

BASE_FILES = {LABELS_PATH: APPROVAL_RS, POLICY_PATH: "pub fn app_tool_policy() {}\n",
              FILE_PATH: "pub fn openai_file_params() {}\n"}


def sha(text: str) -> str:
    import hashlib
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def watched(**changes: Any) -> Dict[str, Any]:
    """The tree's own approval words, with the sample files' digests reviewed."""
    words = watch.load_approval_watch(REPO)
    return dict(words, files={path: [("0.172.0", sha(text))] for path, text in BASE_FILES.items()}, **changes)


def sources(**edits: Optional[str]) -> Dict[str, Optional[bytes]]:
    """The sample files, with `labels`, `policy` or `file` replaced (None: gone)."""
    texts: Dict[str, Optional[str]] = dict(BASE_FILES)
    for key, path in (("labels", LABELS_PATH), ("policy", POLICY_PATH), ("file", FILE_PATH)):
        if key in edits:
            texts[path] = edits[key]
    return {path: (text.encode("utf-8") if text is not None else None) for path, text in texts.items()}


def check(**edits: Optional[str]) -> Dict[str, Any]:
    return watch.approval_check("0.173.0", watched(), sources(**edits))


class ApprovalPathTests(unittest.TestCase):
    def test_the_tree_holds_the_wire_and_the_reviewed_digests(self) -> None:
        words = watch.load_approval_watch(REPO)
        wire = json.loads((REPO / watch.WIRE_REL).read_text(encoding="utf-8"))
        self.assertEqual(words["prefix"], "mcp_tool_call_approval_")
        self.assertEqual(words["sent"], ["Allow", "Cancel"])
        self.assertEqual(words["remembering"], wire["approval"]["labels"]["remembering"])
        self.assertEqual(set(words["files"]), {LABELS_PATH, POLICY_PATH, FILE_PATH})
        self.assertEqual(words["labelsIn"], LABELS_PATH)
        for path, rows in words["files"].items():
            self.assertEqual([v for v, _ in rows], [wire["codexVersion"]], path)

    def test_codexs_labels_and_prefix_are_read(self) -> None:
        found = watch.read_approval_source(APPROVAL_RS)
        self.assertEqual(found["labels"], ["Allow", "Allow for this session", "Allow and don't ask me again", "Cancel"])
        self.assertEqual(found["prefixes"], ["mcp_tool_call_approval_"])
        self.assertEqual(found["unreadable"], [])
        # Written out, or as String::from, they read the same.
        literal = (APPROVAL_RS.replace("MCP_TOOL_APPROVAL_ACCEPT.to_string()", '"Allow".to_string()')
                   .replace("MCP_TOOL_APPROVAL_CANCEL.to_string()", 'String::from("Cancel")')
                   .replace('format!("{MCP_TOOL_APPROVAL_QUESTION_ID_PREFIX}_{id}")',
                            'format!("mcp_tool_call_approval_{id}")'))
        found = watch.read_approval_source(literal)
        self.assertEqual(found["labels"], ["Allow", "Allow for this session", "Allow and don't ask me again", "Cancel"])
        self.assertIn("mcp_tool_call_approval_", found["prefixes"])

    def test_as_reviewed_is_green(self) -> None:
        result = check()
        self.assertEqual(result["verdict"], "green", result)
        self.assertEqual((result["reasons"], result["notes"]), ([], []))
        self.assertEqual([f["state"] for f in result["files"]], ["reviewed"] * 3)

    def test_a_changed_file_is_amber_and_links_the_diff(self) -> None:
        result = check(policy="pub fn app_tool_policy() { allow_all() }\n")
        self.assertEqual(result["verdict"], "amber")
        self.assertEqual(result["notes"], [
            "app_tool_policy.rs changed since 0.172.0 (read the diff: "
            "https://github.com/openai/codex/compare/rust-v0.172.0...rust-v0.173.0)"])
        changed = [f for f in result["files"] if f["state"] == "changed"]
        self.assertEqual([f["path"] for f in changed], [POLICY_PATH])

    def test_a_new_label_is_amber_never_a_stop(self) -> None:
        # Mutation (M5's reverse): treat an extra label as a must-stop - red.
        extra = APPROVAL_RS.replace("    options\n}", '    options.push(RequestUserInputQuestionOption {\n'
                                    '        label: "Always allow".to_string(),\n        description: "x".to_string(),\n'
                                    '    });\n    options\n}')
        result = check(labels=extra)
        self.assertEqual(result["verdict"], "amber", result)
        self.assertEqual(result["reasons"], [])
        self.assertIn("a new approval label `Always allow`: Glint logs it and still answers only Allow or Cancel",
                      result["notes"])

    def test_a_remembering_label_gone_is_no_stop(self) -> None:
        gone = APPROVAL_RS.replace("label: MCP_TOOL_APPROVAL_ACCEPT_AND_REMEMBER.to_string(),", "")
        result = check(labels=gone)
        self.assertEqual(result["reasons"], [])
        self.assertEqual(result["verdict"], "amber", "its file changed, so a person reads it")

    def test_allow_or_cancel_gone_is_red(self) -> None:
        # Mutation: drop the red check for Allow or Cancel - red goes amber.
        for label, constant in (("Allow", "MCP_TOOL_APPROVAL_ACCEPT"), ("Cancel", "MCP_TOOL_APPROVAL_CANCEL")):
            gone = APPROVAL_RS.replace("label: %s.to_string()," % constant, "")
            result = check(labels=gone)
            self.assertEqual(result["verdict"], "red", label)
            self.assertEqual(result["reasons"], ["`%s` is no longer among the approval question's labels" % label])
        renamed = APPROVAL_RS.replace('"Allow";', '"Approve";')
        result = check(labels=renamed)
        self.assertEqual(result["verdict"], "red")
        self.assertEqual(result["reasons"], ["`Allow` is no longer among the approval question's labels"])
        self.assertIn("a new approval label `Approve`: Glint logs it and still answers only Allow or Cancel",
                      result["notes"])

    def test_the_question_id_prefix_gone_is_red(self) -> None:
        # Mutation: drop the red check for the prefix - red goes amber.
        for changed in (APPROVAL_RS.replace("PREFIX}_{id}", "PREFIX}-{id}"),
                        APPROVAL_RS.replace('= "mcp_tool_call_approval";', '= "mcp_app_tool_approval";'),
                        APPROVAL_RS.replace('format!("{MCP_TOOL_APPROVAL_QUESTION_ID_PREFIX}_{id}")',
                                            'format!("{}_{}", MCP_TOOL_APPROVAL_QUESTION_ID_PREFIX, id)')):
            result = check(labels=changed)
            self.assertEqual(result["verdict"], "red")
            self.assertEqual(result["reasons"],
                             ["the approval question's id prefix `mcp_tool_call_approval_` is no longer found"])

    def test_a_label_this_watch_cannot_read_is_amber(self) -> None:
        unread = APPROVAL_RS.replace("label: MCP_TOOL_APPROVAL_ACCEPT_FOR_SESSION.to_string(),",
                                     "label: session_label(kind),")
        result = check(labels=unread)
        self.assertEqual(result["verdict"], "amber")
        self.assertIn("an approval label this watch cannot read: `session_label(kind)`", result["notes"])
        # A constant the file does not define is not guessed at either: Allow is then not found.
        moved = APPROVAL_RS.replace('pub(crate) const MCP_TOOL_APPROVAL_ACCEPT: &str = "Allow";\n', "")
        result = check(labels=moved)
        self.assertEqual(result["verdict"], "red")
        self.assertIn("an approval label this watch cannot read: `MCP_TOOL_APPROVAL_ACCEPT.to_string()`",
                      result["notes"])

    def test_the_labels_file_gone_is_red_another_gone_is_amber(self) -> None:
        result = check(labels=None)
        self.assertEqual(result["verdict"], "red")
        self.assertEqual(result["reasons"], ["mcp_tool_call.rs is gone from rust-v0.173.0, and with it the approval "
                                             "question's labels and id prefix"])
        result = check(file=None)
        self.assertEqual(result["verdict"], "amber")
        self.assertEqual(result["notes"], ["mcp_openai_file.rs is gone or moved at rust-v0.173.0 (read where it went: "
                                           "https://github.com/openai/codex/compare/rust-v0.172.0...rust-v0.173.0)"])

    def test_the_verdicts_combine(self) -> None:
        green_flags = registry()
        amber_flags = registry(flag("cli_new_thing"))
        red_flags = registry(without=["hooks"])
        for flags, approval, verdict in ((green_flags, check(), "green"),
                                         (green_flags, check(policy="x"), "amber"),
                                         (amber_flags, check(), "amber"),
                                         (green_flags, check(labels=None), "red"),
                                         (amber_flags, check(labels=None), "red"),
                                         (red_flags, check(policy="x"), "red")):
            combined = watch.with_approval_path(watch.classify("0.173.0", flags, RULE, []), approval)
            self.assertEqual(combined["verdict"], verdict, (approval["verdict"]))
        both = watch.with_approval_path(watch.classify("0.173.0", amber_flags, RULE, []), check(policy="x"))
        self.assertTrue(both["headline"].startswith("Codex 0.173.0: Glint adapted - switches off 1 flag"), both)
        self.assertIn("; and the approval path changed - app_tool_policy.rs changed since 0.172.0", both["headline"])
        only = watch.with_approval_path(watch.classify("0.173.0", green_flags, RULE, []), check(policy="x", file=None))
        self.assertTrue(only["headline"].startswith("Codex 0.173.0: the approval path changed - "
                                                    "app_tool_policy.rs changed since 0.172.0"), only["headline"])
        self.assertTrue(only["headline"].endswith(" and 1 more."), only["headline"])
        red = watch.with_approval_path(watch.classify("0.173.0", red_flags, RULE, []), check(labels=None))
        self.assertTrue(red["headline"].startswith("Codex 0.173.0: ChatGPT answers would stop"), red["headline"])
        self.assertEqual(red["reasons"][-1], "mcp_tool_call.rs is gone from rust-v0.173.0, and with it the approval "
                                             "question's labels and id prefix")

    def test_a_tree_without_the_wire_skips_and_one_without_digests_is_blind(self) -> None:
        root = Path(tempfile.mkdtemp(prefix="glint-watch-approval-"))
        try:
            self.assertIsNone(watch.load_approval_watch(root))
            (root / watch.WIRE_REL).parent.mkdir(parents=True)
            shutil.copy(REPO / watch.WIRE_REL, root / watch.WIRE_REL)
            with self.assertRaisesRegex(watch.Blind, "no reviewed approval path"):
                watch.load_approval_watch(root)
            (root / watch.APPROVAL_REL).parent.mkdir(parents=True)
            reviewed = json.loads((REPO / watch.APPROVAL_REL).read_text(encoding="utf-8"))
            reviewed["files"][POLICY_PATH][0]["sha256"] = "not a digest"
            (root / watch.APPROVAL_REL).write_text(json.dumps(reviewed), encoding="utf-8")
            with self.assertRaises(watch.Blind):
                watch.load_approval_watch(root)
            reviewed = json.loads((REPO / watch.APPROVAL_REL).read_text(encoding="utf-8"))
            reviewed["labelsIn"] = "codex-rs/core/src/elsewhere.rs"
            (root / watch.APPROVAL_REL).write_text(json.dumps(reviewed), encoding="utf-8")
            with self.assertRaises(watch.Blind):
                watch.load_approval_watch(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_a_file_gone_from_the_tag_is_told_from_a_network_failure(self) -> None:
        import urllib.error
        seen: List[str] = []

        def answer(code: Optional[int]) -> Any:
            def urlopen(request: Any, timeout: float = 0) -> Any:
                seen.append(request.full_url)
                if code is None:
                    raise urllib.error.URLError("offline")
                raise urllib.error.HTTPError(request.full_url, code, "x", {}, None)  # type: ignore[arg-type]
            return urlopen

        original = watch.urllib.request.urlopen
        try:
            watch.urllib.request.urlopen = answer(404)
            found = watch.approval_sources("0.173.0", watched(), None, None)
            self.assertEqual(found, {LABELS_PATH: None, POLICY_PATH: None, FILE_PATH: None})
            self.assertEqual(seen[0], "https://raw.githubusercontent.com/openai/codex/rust-v0.173.0/" + LABELS_PATH)
            with self.assertRaises(watch.Blind):
                watch.fetch_text("https://raw.githubusercontent.com/openai/codex/rust-v0.173.0/x")
            for code in (500, None):
                watch.urllib.request.urlopen = answer(code)
                with self.assertRaises(watch.Blind):
                    watch.approval_sources("0.173.0", watched(), None, None)
        finally:
            watch.urllib.request.urlopen = original


class ApprovalPathCommandTests(unittest.TestCase):
    """`check` on a Glint tree whose reviewed digests are the sample files'."""

    def setUp(self) -> None:
        self.root = Path(tempfile.mkdtemp(prefix="glint-watch-approval-cli-"))
        self.tree = self.root / "glint"
        for rel in (watch.RECIPE_REL, watch.LEARN_REL, watch.WIRE_REL):
            (self.tree / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / rel, self.tree / rel)
        (self.tree / watch.APPROVAL_REL).parent.mkdir(parents=True)
        reviewed = json.loads((REPO / watch.APPROVAL_REL).read_text(encoding="utf-8"))
        reviewed["files"] = {path: [{"codexVersion": "0.172.0", "sha256": sha(text)}]
                             for path, text in BASE_FILES.items()}
        (self.tree / watch.APPROVAL_REL).write_text(json.dumps(reviewed), encoding="utf-8")
        self.lib = self.root / "lib.rs"
        self.lib.write_text(rust_source(glints_own_entries()), encoding="utf-8")

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def files(self, **edits: Optional[str]) -> Path:
        folder = Path(tempfile.mkdtemp(dir=str(self.root)))
        for path, data in sources(**edits).items():
            if data is not None:
                (folder / path).parent.mkdir(parents=True, exist_ok=True)
                (folder / path).write_bytes(data)
        return folder

    def run_check(self, *extra: str) -> Tuple[subprocess.CompletedProcess, str, Dict[str, Any]]:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}
        report, verdict = self.root / "r.md", self.root / "v.json"
        done = subprocess.run([sys.executable, str(SCRIPT), "check", "--version", "0.200.0", "--glint", str(self.tree),
                               "--source", "0.200.0=%s" % self.lib, "--report", str(report), "--verdict", str(verdict),
                               *extra], capture_output=True, text=True, timeout=60, env=env, stdin=subprocess.DEVNULL)
        return done, report.read_text(encoding="utf-8"), json.loads(verdict.read_text(encoding="utf-8"))

    def test_as_reviewed_is_green(self) -> None:
        done, text, data = self.run_check("--approval-dir", str(self.files()))
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((data["verdict"], data["approvalPath"]["verdict"]), ("green", "green"))
        self.assertIn("## The approval path (acting with ChatGPT)\n\n**The approval path is as reviewed.**", text)
        self.assertIn("- Not read here: skills and items. Tier 2", text)

    def test_cancel_gone_is_red_and_says_acting_stops(self) -> None:
        gone = APPROVAL_RS.replace("label: MCP_TOOL_APPROVAL_CANCEL.to_string(),", "")
        done, text, data = self.run_check("--approval-dir", str(self.files(labels=gone)))
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertTrue(text.startswith("Codex 0.200.0: `Cancel` is no longer among the approval question's "
                                        "labels.\n"), text)
        self.assertIn("**Glint would stop acting with ChatGPT on this Codex.** Answers go on", text)
        self.assertNotIn("**Glint would refuse this Codex.**", text)
        self.assertEqual(data["verdict"], "red")

    def test_a_change_is_amber_and_names_the_diff(self) -> None:
        done, text, data = self.run_check("--approval-dir", str(self.files(file="pub fn changed() {}\n")))
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        self.assertTrue(text.startswith("Codex 0.200.0: the approval path changed - mcp_openai_file.rs changed since "
                                        "0.172.0 (read the diff: https://github.com/openai/codex/compare/"
                                        "rust-v0.172.0...rust-v0.200.0)."), text)
        self.assertEqual(data["approvalPath"]["files"][2]["state"], "changed")

    def test_unread_without_fetch_or_a_folder_and_skipped_without_the_wire(self) -> None:
        done, text, data = self.run_check()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(data["approvalPath"]["verdict"], "not read")
        self.assertIn("- Not read here: skills and items, and the approval path (read with --fetch or "
                      "--approval-dir).", text)
        (self.tree / watch.WIRE_REL).unlink()
        done, text, data = self.run_check("--approval-dir", str(self.files(labels=None)))
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(data["approvalPath"]["verdict"], "skipped")
        self.assertNotIn("## The approval path", text)

    def test_the_wire_without_reviewed_digests_is_blind(self) -> None:
        (self.tree / watch.APPROVAL_REL).unlink()
        done, _, data = self.run_check("--approval-dir", str(self.files()))
        self.assertEqual(done.returncode, 4, done.stdout + done.stderr)
        self.assertEqual(data["verdict"], "blind")


class DecisionATests(unittest.TestCase):
    """Decision A's mirror (the owner, 2026-12-04): what CodexActApps and
    CodexDirectNamespaces copy from Codex's source, held at each tag."""

    WATCHED = watch.load_decision_a_watch(REPO)

    @classmethod
    def sources(cls, **edits: Optional[str]) -> Dict[str, Optional[bytes]]:
        """Each watched file as a stand-in holding exactly its words; `edits`
        by file name (without .rs) replace one, None removes it."""
        out: Dict[str, Optional[bytes]] = {}
        for path, words in cls.WATCHED["files"].items():
            text = "\n".join("// %s" % w for w in words) + "\n"
            if path == cls.WATCHED["codeModeConfigIn"]:
                text += "pub struct CodeModeConfigToml {\n%s}\n" % "".join(
                    "    pub %s: Option<bool>,\n" % f for f in cls.WATCHED["codeModeFields"])
            if path.endswith("model_search.rs"):
                text += 'pub const SEARCH_CONNECTOR: &str = "connector_openai_search_service";\n'
            name = path.rsplit("/", 1)[-1][:-3]
            if name in edits:
                edited = edits[name]
                out[path] = None if edited is None else edited.encode("utf-8")
            else:
                out[path] = text.encode("utf-8")
        return out

    @staticmethod
    def flags(**defaults: Optional[bool]) -> Dict[str, Any]:
        names = list(RULE.act_required) + ["code_mode_host"]
        out = {n: watch.Flag(n, camel(n), "stable", defaults.get(n, True if n == "code_mode_host" else False), ())
               for n in names}
        for name, value in defaults.items():
            if value is None:
                out.pop(name, None)
        return out

    def check(self, sources: Optional[Dict[str, Optional[bytes]]] = None,
              flags: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        return watch.decision_a_check("0.200.0", self.WATCHED, sources or self.sources(),
                                      self.flags() if flags is None else flags, RULE)

    def test_the_tree_holds_the_watch_and_the_rule_reads_the_required_flags(self) -> None:
        self.assertIsNotNone(self.WATCHED)
        self.assertEqual(list(RULE.act_required), ["code_mode", "non_prefixed_mcp_tool_names",
                                                    "multi_environment_mcp", "code_mode_only_strict_3p_tools",
                                                    "code_mode_host"])
        probe = load("spike_codex_act_for_decision_a", PROBE)
        self.assertEqual(list(RULE.act_required), probe.ACT_REQUIRED_OFF)
        self.assertEqual(self.WATCHED["firstPartyIds"], [probe.FIRST_PARTY_ID_PREFIX + "search_service"])
        words = {w for ws in self.WATCHED["files"].values() for w in ws}
        for word in (probe.IMPLICIT_LINK_PREFIX, probe.CODEX_APPS_META, *probe.CODEX_APPS_MARKERS,
                     "link_is_implicit", "resolve_account", "sanitize_name", "append_namespace_hash_suffix",
                     "CodeModeConfigToml"):
            self.assertIn(word, words)
        # A tree from before the list reads none, never blind.
        recipe = (REPO / watch.RECIPE_REL).read_text(encoding="utf-8").replace(
            "static let actRequiredListedOff", "static let somethingElse")
        root = Path(tempfile.mkdtemp(prefix="glint-watch-decision-"))
        try:
            (root / watch.RECIPE_REL).parent.mkdir(parents=True)
            (root / watch.RECIPE_REL).write_text(recipe, encoding="utf-8")
            shutil.copy(REPO / watch.LEARN_REL, root / watch.LEARN_REL)
            self.assertEqual(watch.load_rule(root).act_required, ())
            self.assertIsNone(watch.load_decision_a_watch(root))
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_the_watch_is_fitted_to_rust_v0_172_0(self) -> None:
        """What the first `check --version 0.172.0 --fetch` read at the tag
        (2026-12-04): CodeModeConfigToml's six fields, of which Glint sends
        two, and `requires_explicit_link_id` read in account.rs, never in
        auth_elicitation.rs, which names only the `_codex_apps` key. A
        baseline that does not match its own version keeps the watch amber
        for good, and a real drift is lost in it."""
        self.assertEqual(self.WATCHED["codeModeFields"], [
            "enabled", "default_exec_yield_time_ms", "experimental_show_cell_overhead",
            "tool_input_schema_max_bytes", "excluded_tool_namespaces", "direct_only_tool_namespaces"])
        files = self.WATCHED["files"]
        self.assertEqual(files["codex-rs/codex-mcp/src/auth_elicitation.rs"], ["_codex_apps"])
        self.assertIn("requires_explicit_link_id", files["codex-rs/core/src/mcp_tool_call/account.rs"])
        wire = json.loads((REPO / "Tools/fixtures/codex-act-wire.json").read_text(encoding="utf-8"))
        self.assertTrue(set(wire["codeMode"]["tableKeys"]) < set(self.WATCHED["codeModeFields"]))

    def test_as_reviewed_is_green(self) -> None:
        result = self.check()
        self.assertEqual((result["verdict"], result["reasons"], result["notes"]), ("green", [], []), result)

    def test_each_watched_word_gone_is_amber(self) -> None:
        for path, words in self.WATCHED["files"].items():
            name = path.rsplit("/", 1)[-1][:-3]
            for word in words:
                text = self.sources()[path].decode("utf-8").replace(word, "renamed")
                result = self.check(self.sources(**{name: text}))
                self.assertEqual(result["verdict"], "amber", (path, word))
                self.assertTrue(any("`%s` is no longer in %s.rs" % (word, name) in n for n in result["notes"]),
                                (path, word, result["notes"]))
            gone = self.check(self.sources(**{name: None}))
            self.assertEqual(gone["verdict"], "amber", path)
            self.assertIn("%s.rs, which decision A mirrors, is gone or moved at rust-v0.200.0" % name, gone["notes"])

    def test_a_new_first_party_id_is_amber(self) -> None:
        extra = self.sources()["codex-rs/codex-mcp/src/model_search.rs"].decode("utf-8") + \
            'const NOTES: &str = "connector_openai_notes";\n'
        result = self.check(self.sources(model_search=extra))
        self.assertEqual(result["verdict"], "amber")
        self.assertIn("a first-party connector id Glint has not reviewed, `connector_openai_notes`, in "
                      "model_search.rs", result["notes"])

    def test_code_modes_fields_and_the_hosts_default(self) -> None:
        config = self.sources()[self.WATCHED["codeModeConfigIn"]].decode("utf-8")
        more = config.replace("    pub enabled: Option<bool>,\n",
                              "    pub enabled: Option<bool>,\n    pub nested_tool_budget: Option<u64>,\n")
        fewer = config.replace("    pub excluded_tool_namespaces: Option<bool>,\n", "")
        self.assertNotEqual(more, config)
        self.assertNotEqual(fewer, config)
        for edited in (more, fewer):
            result = self.check(self.sources(feature_configs=edited))
            self.assertEqual(result["verdict"], "amber")
            self.assertTrue(any("CodeModeConfigToml's fields changed" in n for n in result["notes"]), result)
        flipped = self.check(flags=self.flags(code_mode_host=False))
        self.assertEqual(flipped["verdict"], "amber")
        self.assertIn("code_mode_host's default changed (off)", flipped["notes"])

    def test_a_required_flag_gone_from_the_registry_is_red(self) -> None:
        for name in RULE.act_required:
            result = self.check(flags=self.flags(**{name: None}))
            self.assertEqual(result["verdict"], "red", name)
            self.assertIn("`%s`, which an act requires listed and off, is not in this Codex's feature registry, "
                          "so acting with ChatGPT would refuse" % name, result["reasons"])

    def test_it_joins_the_approval_path(self) -> None:
        approval = {"verdict": "green", "reasons": [], "notes": [], "files": [], "labels": [], "prefixes": [],
                    "labelsIn": "x"}
        joined = watch.with_decision_a(approval, self.check(flags=self.flags(code_mode=None)))
        self.assertEqual(joined["verdict"], "red")
        self.assertEqual(len(joined["reasons"]), 1)


class SchemaTests(unittest.TestCase):
    def setUp(self) -> None:
        self.root = Path(tempfile.mkdtemp(prefix="glint-watch-schema-"))
        self.generated = self.root / "generated"
        (self.generated / "v2").mkdir(parents=True)
        for name in ("ItemStartedNotification.json", "ThreadStartParams.json", "ExperimentalFeatureListResponse.json"):
            shutil.copy(PINNED / "v2" / name, self.generated / "v2" / name)

    def tearDown(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    def edit(self, name: str, change: Any) -> None:
        path = self.generated / "v2" / name
        document = json.loads(path.read_text(encoding="utf-8"))
        change(document)
        path.write_text(json.dumps(document), encoding="utf-8")

    def test_the_pin_against_itself_is_green(self) -> None:
        result = watch.compare_schema(self.generated, PINNED)
        self.assertEqual(result["verdict"], "green")
        self.assertEqual(result["threadItems"], 19)

    def test_a_new_thread_item_is_red(self) -> None:
        self.edit("ItemStartedNotification.json", lambda d: d["definitions"]["ThreadItem"]["oneOf"].append(
            {"properties": {"type": {"enum": ["browserAction"], "type": "string"}}, "type": "object"}))
        result = watch.compare_schema(self.generated, PINNED)
        self.assertEqual(result["verdict"], "red")
        self.assertIn("browserAction", result["reasons"][0])

    def test_untrusted_gone_is_red(self) -> None:
        def drop(document: Dict[str, Any]) -> None:
            option = document["definitions"]["AskForApproval"]["oneOf"][0]
            option["enum"] = [w for w in option["enum"] if w != "untrusted"]
        self.edit("ThreadStartParams.json", drop)
        result = watch.compare_schema(self.generated, PINNED)
        self.assertEqual(result["verdict"], "red")
        self.assertIn("`untrusted` is gone", result["reasons"][0])

    def test_a_thread_item_gone_or_a_new_stage_is_amber(self) -> None:
        self.edit("ItemStartedNotification.json",
                  lambda d: d["definitions"]["ThreadItem"]["oneOf"].pop())
        self.edit("ExperimentalFeatureListResponse.json",
                  lambda d: d["definitions"]["ExperimentalFeatureStage"]["oneOf"].append({"enum": ["sunset"]}))
        result = watch.compare_schema(self.generated, PINNED)
        self.assertEqual(result["verdict"], "amber")
        self.assertTrue(any("gone since 0.172.0" in n for n in result["notes"]))
        self.assertTrue(any("stages changed" in n for n in result["notes"]))

    def test_an_unreadable_schema_is_blind(self) -> None:
        (self.generated / "v2" / "ItemStartedNotification.json").write_text("{}", encoding="utf-8")
        with self.assertRaises(watch.Blind):
            watch.compare_schema(self.generated, PINNED)

    def test_the_command(self) -> None:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GLINT_")}
        done = subprocess.run([sys.executable, str(SCRIPT), "schema", "--dir", str(self.generated), "--version", "0.173.0",
                               "--glint", str(REPO)], capture_output=True, text=True, timeout=60, env=env,
                              stdin=subprocess.DEVNULL)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertTrue(done.stdout.startswith("Codex 0.173.0's protocol: nothing Glint relies on moved."))


if __name__ == "__main__":
    unittest.main()
