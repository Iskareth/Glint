#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The Codex watch, Tier 1: what a Codex release turns on, read as text.

WHAT THIS IS
    The text half of the Codex watch (PLAN 3.9 part 5; the resilience
    design's AL-2, docs/handoff/research/2026-11-26-cli-resilience/). For a
    Codex version it reads `codex-rs/features/src/lib.rs` at the release's
    tag on the official github.com/openai/codex - the registry of every
    feature flag with its stage and default, and the `///` doc line above
    each - and says what Glint's read pre-flight would do with that version:

      green   nothing to say: every flag on by default is one Glint knows
      amber   Glint adapts: it switches flags off with Codex's own switch
              (the learn, ENGINES 4.10), leaves protection-like ones at
              Codex's default, allows removed-stage ones by their stage, or a
              flag learned on an earlier Codex is gone outright (the owner's
              R5 of 2026-11-27: reported, never a stop)
      red     Glint would refuse it: a flag no learn may switch off, one of
              Glint's own written flags gone (it can no longer be reported
              off), or one Glint ever switched off made permanent (XR-4).
              Or Glint would switch off a flag whose `///` doc line names
              approval, sandbox, untrusted or permission (AL-2): its name
              hides what may be a protection, so it needs the owner's eyes -
              keep it at default, or record its review in the Glint tree's
              Tools/fixtures/codex-features/ (a `switchOff` row with the same
              doc line), which ends the alarm until the doc line changes

    THE RULE IS GLINT'S OWN. The lists are read from the Glint tree given
    with --glint (the latest Glint release's checkout, in CI): CodexRecipe
    .swift's written, allowed and removed-known flags and CodexLearn.swift's
    keep-at-default list and words, by the same regular expression
    Tools/tests/test_spike_codex_act.py reads them with. The logic mirrors
    CodexPreflight.featureCheck and CodexEngine's one restart a learn earns
    (`simulate`); Tools/tests/test_codex_watch_source.py holds it to the
    reviewed table Tools/fixtures/codex-features/0.172.0.json, which
    CodexLearnTableTests holds to CodexLearn.

    THE APPROVAL PATH (acting with ChatGPT; the build plan's C.4, T42 (5)).
    `check --fetch` also reads, at the same tag, the files that decide how
    Codex asks before an app tool call runs - mcp_tool_call.rs,
    app_tool_policy.rs and mcp_openai_file.rs, as the Glint tree's
    Tools/fixtures/codex-watch/approval-path.json lists them with the digests
    reviewed - and holds the approval question to the words Glint's act
    session matches on, read from the tree's Tools/fixtures/codex-act-wire
    .json:

      red     `Allow`, `Cancel` or the question id prefix
              `mcp_tool_call_approval_` is gone, or the file holding them:
              Glint's act session would stop acting with ChatGPT on it
      amber   a label Glint does not know (it logs it and still answers only
              Allow or Cancel), a label this tool cannot read, or any file
              whose digest is not one reviewed, or gone: a person reads the
              diff (the report links it)

    Only the words and the digests are compared: nothing of the rule is
    re-implemented here. A tree without the act wire (a Glint from before
    acting with ChatGPT) has no approval path to watch; one with the wire
    and no reviewed digests is blind. `--approval-dir` reads the files from
    disk instead of the network.

    DECISION A (the owner, 2026-12-04: every one of the user's own apps
    offered as a direct tool, Codex's built-in apps left out). With a tree
    that holds Tools/fixtures/codex-watch/decision-a.json, `check --fetch`
    also reads, at the same tag, the files CodexActApps and
    CodexDirectNamespaces mirror, and the act's required flags from
    CodexRecipe.actRequiredListedOff:

      red     a flag an act requires listed and off is gone from the
              registry: every act would refuse before its first turn
      amber   a word the mirror depends on is gone (the `implicit_link::`
              prefix, link_is_implicit, resolve_account, the `_codex_apps`
              marker keys, connector_name_of, sanitize_name, the hash
              suffix), or its file; a `connector_openai_` id not reviewed;
              CodeModeConfigToml's fields changed; code_mode_host's default
              changed: a person reads the diff

    Only words are compared, never digests. A tree without the file (one
    from before decision A) has nothing of it to watch.

    `schema` is Tier 2's text half: a schema `codex app-server
    generate-json-schema` wrote, against the newest one Glint pins
    (Tools/fixtures/codex-schema/<version>/): a ThreadItem variant the pin
    does not name is red (Glint pauses answers on it, XR-14), and so is
    `untrusted` leaving AskForApproval (XR-13).

WHAT IT NEVER DOES
    It never executes codex, never needs an account and spends nothing. It
    reads public text: the repository's tags (`git ls-remote`), raw source
    files at a tag, and the version Homebrew's cask and npm serve. Nothing it
    reads is executed or evaluated: the parser takes names, stages, booleans
    and doc comments, and a `cfg!` expression is judged by a small table of
    target names for an Apple-silicon Mac, never run.

USAGE
    python3 Tools/codex-watch-source.py check --version 0.172.0 --fetch \\
        --report report.md --verdict verdict.json
    python3 Tools/codex-watch-source.py check --version 0.172.0 \\
        --source 0.172.0=path/lib.rs --source 0.171.0=path/old.rs
    python3 Tools/codex-watch-source.py check --version 0.172.0 \\
        --source 0.172.0=path/lib.rs --approval-dir path/codex   # codex-rs/... under it
    python3 Tools/codex-watch-source.py versions          # newest tag, cask, npm
    python3 Tools/codex-watch-source.py schema --dir GENERATED_DIR

EXIT CODES
    0  green          1  red          2  usage
    3  amber          4  could not read (a source, Glint's rule, a schema):
                         the watch is blind, which is red for the workflow
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple

if sys.version_info < (3, 9):  # pragma: no cover
    sys.stderr.write("codex-watch-source: needs Python 3.9 or newer\n")
    raise SystemExit(2)

PROG = "codex-watch-source"
REPO_ROOT = Path(__file__).resolve().parent.parent

EXIT_GREEN, EXIT_RED, EXIT_USAGE, EXIT_AMBER, EXIT_BLIND = 0, 1, 2, 3, 4

CODEX_REPO = "https://github.com/openai/codex"
RAW_BASE = "https://raw.githubusercontent.com/openai/codex"
FEATURES_PATH = "codex-rs/features/src/lib.rs"
BREW_CASK_URL = "https://formulae.brew.sh/api/cask/codex.json"
NPM_LATEST_URL = "https://registry.npmjs.org/@openai/codex/latest"
TAG_PREFIX = "rust-v"
#: A stable release's tag: `rust-v` and three numbers, nothing after.
STABLE_TAG_RE = re.compile(r"^rust-v(\d+)\.(\d+)\.(\d+)$")
VERSION_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
FETCH_TIMEOUT_S = 30
MAX_SOURCE_BYTES = 4 * 1024 * 1024
#: The fewest registry entries a real features/src/lib.rs has (0.155.1 had
#: 142 listed, 0.172.0 over 200): fewer means the parser missed the format.
MIN_REGISTRY_ENTRIES = 40
#: How many earlier stable tags a check reads for the history (R5, XR-4).
MAX_HISTORY = 80

#: The words a learned flag's doc line must not name (the resilience design's
#: AL-2), matched anywhere in it, in any case: a flag Glint would switch off
#: whose name holds no protection word, but whose doc speaks of one of these,
#: may be a protection after all.
DOC_PROTECTION_WORDS = ("approval", "sandbox", "untrusted", "permission")

#: The wire's stage words (ExperimentalFeatureStage, codex-schema/0.172.0).
STAGE_WORDS = {"UnderDevelopment": "underDevelopment", "Experimental": "beta", "Stable": "stable",
               "Deprecated": "deprecated", "Removed": "removed"}


class Blind(Exception):
    """The watch could not read what it needs: exit 4, said in one line."""


class Usage(Exception):
    """A bad command line: exit 2."""


# --------------------------------------------------------------------------- #
# Glint's rule, read from its Swift source
# --------------------------------------------------------------------------- #

RECIPE_REL = Path("Packages/GlintEngines/Sources/GlintEngines/Codex/CodexRecipe.swift")
LEARN_REL = Path("Packages/GlintEngines/Sources/GlintEngines/Codex/CodexLearn.swift")
TABLES_REL = Path("Tools/fixtures/codex-features")
SCHEMA_REL = Path("Tools/fixtures/codex-schema")

_SWIFT_STRING_RE = re.compile(r'"([^"\\]*)"')


def swift_array(text: str, name: str) -> List[str]:
    """The string literals of `static let NAME[: T] = [ ... ]` - the same
    expression test_spike_codex_act.py's `swift_array` uses."""
    match = re.search(r"static let %s(?::[^=]+)? = \[(.*?)\]" % re.escape(name), text, re.S)
    if not match:
        raise Blind("Glint's rule has no list `%s`" % name)
    return _SWIFT_STRING_RE.findall(match.group(1))


def swift_string(text: str, name: str) -> str:
    match = re.search(r'static let %s(?::[^=]+)? = "([^"\\]*)"' % re.escape(name), text)
    if not match:
        raise Blind("Glint's rule has no string `%s`" % name)
    return match.group(1)


@dataclass(frozen=True)
class Rule:
    """CodexRecipe's and CodexLearn's lists, as the Glint tree holds them."""
    disabled: Tuple[str, ...]
    enabled: Tuple[str, ...]
    disabled_skills: Tuple[str, ...]
    allowed: frozenset
    removed_known: frozenset
    shell_gated: str
    shell: str
    kept_at_default: frozenset
    protection_words: Tuple[str, ...]
    act_only_words: Tuple[str, ...]
    act_enabled: frozenset
    verified: Tuple[str, ...]
    tables: Dict[str, Dict[str, Any]] = field(default_factory=dict, compare=False)
    #: CodexRecipe.actRequiredListedOff (run 707): the flags an act requires
    #: listed and off. Empty for a tree from before it.
    act_required: Tuple[str, ...] = ()
    pinned_schema: Optional[Path] = field(default=None, compare=False)

    @property
    def glints_own(self) -> Set[str]:
        """CodexLearn.glintsOwn: what Glint writes, allows or knows removed."""
        return set(self.disabled) | set(self.enabled) | set(self.allowed) | set(self.removed_known)

    def keeps_at_default(self, name: str, act: bool = False) -> bool:
        """CodexLearn.keepsAtDefault."""
        if name in self.kept_at_default or any(word in name for word in self.protection_words):
            return True
        return act and (name in self.act_enabled or any(word in name for word in self.act_only_words))

    def may_learn_off(self, name: str, act: bool = False) -> bool:
        """CodexLearn.mayLearnOff."""
        return is_feature_name(name) and not self.keeps_at_default(name, act) and name not in self.glints_own


_FEATURE_NAME_RE = re.compile(r"[a-z0-9_]{1,64}\Z")


def is_feature_name(name: Any) -> bool:
    """CodexLearn.isFeatureName: one to 64 of a-z, 0-9 and _."""
    return isinstance(name, str) and bool(_FEATURE_NAME_RE.match(name))


def version_key(version: str) -> Tuple[int, int, int]:
    """Which tag is newer - for choosing what to read, never for what Glint
    does (ARCHITECTURE G11 binds Glint, not this tool)."""
    match = VERSION_RE.match(version)
    if not match:
        raise ValueError(version)
    return int(match.group(1)), int(match.group(2)), int(match.group(3))


def load_rule(glint: Path) -> Rule:
    try:
        recipe = (glint / RECIPE_REL).read_text(encoding="utf-8")
        learn = (glint / LEARN_REL).read_text(encoding="utf-8")
    except OSError as error:
        raise Blind("cannot read Glint's rule under %s (%s)" % (glint, error.strerror or error))
    tested = swift_string(recipe, "testedVersion")
    verified_match = re.search(r"static let verifiedVersions(?::[^=]+)? = \[(.*?)\]", recipe, re.S)
    if not verified_match:
        raise Blind("Glint's rule has no list `verifiedVersions`")
    verified = _SWIFT_STRING_RE.findall(verified_match.group(1))
    if "testedVersion" in verified_match.group(1):
        verified.insert(0, tested)
    tables: Dict[str, Dict[str, Any]] = {}
    for path in sorted((glint / TABLES_REL).glob("*.json")) if (glint / TABLES_REL).is_dir() else []:
        try:
            table = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            raise Blind("cannot read the reviewed table %s" % path.name)
        if isinstance(table, dict) and isinstance(table.get("codexVersion"), str):
            tables[table["codexVersion"]] = table
    pinned = None
    schema_root = glint / SCHEMA_REL
    if schema_root.is_dir():
        versions = [p for p in schema_root.iterdir() if p.is_dir() and VERSION_RE.match(p.name)]
        if versions:
            pinned = max(versions, key=lambda p: version_key(p.name))
    rule = Rule(
        disabled=tuple(swift_array(recipe, "disabledFeatures")),
        enabled=tuple(swift_array(recipe, "enabledFeatures")),
        disabled_skills=tuple(swift_array(recipe, "disabledSkills")),
        allowed=frozenset(swift_array(recipe, "allowedEnabledFeatures")),
        removed_known=frozenset(swift_array(recipe, "removedFeaturesKnownEnabled")),
        shell_gated=swift_string(recipe, "shellGatedFeature"),
        shell=swift_string(recipe, "shellFeature"),
        kept_at_default=frozenset(swift_array(learn, "keptAtDefault")),
        protection_words=tuple(swift_array(learn, "protectionWords")),
        act_only_words=tuple(swift_array(learn, "actOnlyWords")),
        act_enabled=frozenset(swift_array(learn, "actEnabledFeatures")),
        verified=tuple(dict.fromkeys(verified)),
        tables=tables,
        pinned_schema=pinned,
        act_required=tuple(swift_array(recipe, "actRequiredListedOff"))
        if "static let actRequiredListedOff" in recipe else (),
    )
    if not rule.disabled or not rule.protection_words or not rule.verified:
        raise Blind("Glint's rule read back empty: the Swift source's shape changed")
    for name in rule.glints_own | set(rule.kept_at_default) | set(rule.act_required):
        if not is_feature_name(name):
            raise Blind("Glint's rule holds a name that is not a flag's: the parser misread it")
    return rule


# --------------------------------------------------------------------------- #
# features/src/lib.rs, read as text
# --------------------------------------------------------------------------- #


@dataclass(frozen=True)
class Flag:
    key: str
    variant: str
    #: A wire stage word, or "conditional" when the source picks one at build time.
    stage: str
    #: True, False, or None when the default is an expression this tool cannot judge.
    default: Optional[bool]
    doc: Tuple[str, ...]
    #: The default as written, when it was not a literal.
    default_text: Optional[str] = None


_VARIANT_RE = re.compile(r"^\s*([A-Z][A-Za-z0-9_]*)\s*(?:[,{(]|$)")


def _block(text: str, opener: str, start_index: int = 0) -> Tuple[str, int]:
    """The text between the brace or bracket that ends `opener` and its match."""
    at = text.find(opener, start_index)
    if at < 0:
        raise Blind("features/src/lib.rs has no `%s`" % opener.strip())
    open_at = at + len(opener) - 1
    pairs = {"{": "}", "[": "]"}
    first = text[open_at]
    if first not in pairs:
        raise Blind("features/src/lib.rs: `%s` does not end in a brace" % opener.strip())
    depth = 0
    in_string = False
    index = open_at
    while index < len(text):
        char = text[index]
        if in_string:
            if char == "\\":
                index += 2
                continue
            if char == '"':
                in_string = False
        elif char == '"':
            in_string = True
        elif text.startswith("//", index):
            newline = text.find("\n", index)
            index = len(text) if newline < 0 else newline
            continue
        elif char in "{[":
            depth += 1
        elif char in "}]":
            depth -= 1
            if depth == 0:
                return text[open_at + 1:index], index
        index += 1
    raise Blind("features/src/lib.rs: `%s` is never closed" % opener.strip())


def parse_feature_docs(text: str) -> Dict[str, Tuple[str, ...]]:
    """`pub enum Feature`'s variants and the `///` lines above each."""
    body, _ = _block(text, "pub enum Feature {")
    docs: Dict[str, Tuple[str, ...]] = {}
    pending: List[str] = []
    depth = 0
    for raw in body.split("\n"):
        line = raw.strip()
        if depth > 0:
            depth += line.count("{") + line.count("(") - line.count("}") - line.count(")")
            continue
        if line.startswith("///"):
            pending.append(line[3:].strip())
            continue
        if not line or line.startswith("//") or line.startswith("#["):
            continue
        match = _VARIANT_RE.match(raw)
        if match:
            docs[match.group(1)] = tuple(pending)
            depth = line.count("{") + line.count("(") - line.count("}") - line.count(")")
        pending = []
    if not docs:
        raise Blind("features/src/lib.rs: `pub enum Feature` read back with no variants")
    return docs


#: `cfg!` predicates for the Mac a Glint user runs: Apple silicon, macOS 14+.
_CFG_TRUE = {"unix", 'target_os = "macos"', 'target_family = "unix"', 'target_arch = "aarch64"',
             'target_vendor = "apple"'}
_CFG_FALSE_PREFIXES = ("windows", 'target_os = "', 'target_family = "', 'target_arch = "', 'target_env = "',
                       'target_vendor = "')


def _split_args(text: str) -> List[str]:
    parts, depth, start = [], 0, 0
    for index, char in enumerate(text):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(text[start:index].strip())
            start = index + 1
    tail = text[start:].strip()
    if tail:
        parts.append(tail)
    return parts


def _cfg_predicate(text: str) -> Optional[bool]:
    text = re.sub(r"\s+", " ", text.strip())
    for word, combine in (("not", None), ("any", any), ("all", all)):
        if text.startswith(word + "(") and text.endswith(")"):
            args = [_cfg_predicate(part) for part in _split_args(text[len(word) + 1:-1])]
            if any(value is None for value in args):
                return None
            if combine is None:
                return (not args[0]) if len(args) == 1 else None
            return combine(args)
    if text in _CFG_TRUE:
        return True
    if text.startswith(_CFG_FALSE_PREFIXES):
        return False
    return None


def judge_default(expression: str) -> Optional[bool]:
    """A FeatureSpec's `default_enabled`, on an Apple-silicon Mac: the literals,
    and `cfg!(...)` or `!cfg!(...)` over target names. Anything else: None."""
    text = expression.strip()
    if text in ("true", "false"):
        return text == "true"
    negate = False
    if text.startswith("!"):
        negate, text = True, text[1:].strip()
    match = re.fullmatch(r"cfg!\((.*)\)", text, re.S)
    if not match:
        return None
    value = _cfg_predicate(match.group(1))
    return None if value is None else (value != negate)


def _field(spec: str, name: str) -> Optional[str]:
    """A struct literal's field, `name: <expression>`, up to the comma that
    ends it at the literal's own depth; None when it is not there."""
    match = re.search(r"(?:^|[\s,{])%s\s*:" % re.escape(name), spec)
    if not match:
        return None
    index, depth, in_string, start = match.end(), 0, False, match.end()
    while index < len(spec):
        char = spec[index]
        if in_string:
            if char == "\\":
                index += 2
                continue
            if char == '"':
                in_string = False
        elif char == '"':
            in_string = True
        elif char in "{[(":
            depth += 1
        elif char in "}])":
            depth -= 1
        elif char == "," and depth == 0:
            break
        index += 1
    return spec[start:index].strip()


def parse_features(text: str) -> Dict[str, Flag]:
    """Every FeatureSpec in FEATURES, by key, with its variant's doc lines."""
    if len(text.encode("utf-8")) > MAX_SOURCE_BYTES:
        raise Blind("features/src/lib.rs is larger than %d bytes" % MAX_SOURCE_BYTES)
    docs = parse_feature_docs(text)
    body, _ = _block(text, "pub const FEATURES: &[FeatureSpec] = &[")
    flags: Dict[str, Flag] = {}
    index = 0
    while True:
        at = body.find("FeatureSpec {", index)
        if at < 0:
            break
        spec, end = _block(body, "FeatureSpec {", at)
        index = end + 1
        variant = re.fullmatch(r"Feature::([A-Za-z0-9_]+)", _field(spec, "id") or "")
        key = re.fullmatch(r'"([^"\\]*)"', _field(spec, "key") or "")
        stage_text = _field(spec, "stage")
        default_text = _field(spec, "default_enabled")
        if not (variant and key and stage_text is not None and default_text is not None):
            raise Blind("features/src/lib.rs: a FeatureSpec without its id, key, stage or default_enabled")
        stages = sorted(set(re.findall(r"Stage::([A-Za-z0-9_]+)", stage_text)))
        if len(stages) == 1:
            stage = STAGE_WORDS.get(stages[0], stages[0][:1].lower() + stages[0][1:])
        elif stages:
            stage = "conditional"
        else:
            raise Blind("features/src/lib.rs: FeatureSpec %s names no Stage" % key.group(1))
        value = judge_default(default_text)
        name = key.group(1)
        if name in flags:
            raise Blind("features/src/lib.rs: the key %s is listed twice" % name)
        flags[name] = Flag(key=name, variant=variant.group(1), stage=stage, default=value,
                           doc=docs.get(variant.group(1), ()),
                           default_text=None if default_text in ("true", "false") else default_text)
    if len(flags) < MIN_REGISTRY_ENTRIES:
        raise Blind("features/src/lib.rs: FEATURES read back with %d entries; its format changed" % len(flags))
    return flags


# --------------------------------------------------------------------------- #
# What Glint's pre-flight would do: CodexPreflight.featureCheck, mirrored
# --------------------------------------------------------------------------- #


@dataclass
class Check:
    """CodexPreflight.FeatureCheck."""
    outcome: str  # "passed", "learnable", "refused"
    learnable: List[str] = field(default_factory=list)
    refusal: Optional[str] = None
    kept: List[str] = field(default_factory=list)
    removed: List[str] = field(default_factory=list)


def report_of(flags: Dict[str, Flag], rule: Rule, written_off: Set[str]) -> List[Dict[str, Any]]:
    """What `experimentalFeature/list` would report under the config.toml
    Glint writes: its own flags off and on, `written_off` off. A removed flag
    is reported at its default - config no longer changes it - and a default
    this tool cannot judge is taken as on, the worse case."""
    entries = []
    for flag in flags.values():
        default = True if flag.default is None else flag.default
        if flag.stage == "removed":
            enabled = default
        elif flag.key in rule.enabled:
            enabled = True
        elif flag.key in written_off or flag.key in rule.disabled:
            enabled = False
        else:
            enabled = default
        entries.append({"name": flag.key, "stage": flag.stage, "enabled": enabled, "defaultEnabled": default})
    return entries


def feature_check(entries: Sequence[Dict[str, Any]], rule: Rule, act: bool, reported_off: Sequence[str],
                  written_off: Set[str], ever: Set[str]) -> Check:
    """CodexPreflight.featureCheck, line for line."""
    enabled: List[Tuple[str, Optional[str]]] = []
    off: Set[str] = set()
    permanent: Set[str] = set()
    every = set(ever) | set(written_off) | set(reported_off)
    for entry in entries:
        name, stage, on = entry["name"], entry.get("stage"), entry["enabled"]
        if stage == "removed" and name in every and (on or entry.get("defaultEnabled") is not False):
            permanent.add(name)
        if on:
            enabled.append((name, stage))
        else:
            off.add(name)
    if permanent:
        return Check("refused", refusal="a feature Glint switches off has become permanent in this Codex (%s)"
                     % ", ".join(sorted(permanent)))
    shell_off = rule.shell in off
    refused, learnable, kept, removed = [], [], [], []
    for name, stage in enabled:
        if name in rule.allowed:
            continue
        if name == rule.shell_gated and shell_off:
            continue
        if stage == "removed":
            if name not in rule.removed_known:
                removed.append(name)
            continue
        if name in written_off:
            refused.append(name)
        elif rule.keeps_at_default(name, act):
            kept.append(name)
        elif rule.may_learn_off(name, act):
            learnable.append(name)
        else:
            refused.append(name)
    result = Check("passed", kept=sorted(kept), removed=sorted(removed))
    if refused:
        result.outcome = "refused"
        result.refusal = "a Codex feature Glint does not allow is enabled (%s)" % ", ".join(sorted(refused + learnable))
        return result
    unreported = [n for n in reported_off if n != rule.shell_gated and n not in off]
    if unreported:
        result.outcome = "refused"
        if learnable:
            result.refusal = "a Codex feature Glint does not allow is enabled (%s)" % ", ".join(sorted(learnable))
        else:
            result.refusal = ("experimentalFeature/list did not report every feature Glint switches off as off (%s)"
                              % ", ".join(unreported))
        return result
    if learnable:
        result.outcome = "learnable"
        result.learnable = sorted(set(learnable))
    return result


@dataclass
class Simulation:
    """One Mac's start-up on a version: the first spawn, and the one restart
    a learn earns (CodexEngine.startThreadLearning)."""
    refusal: Optional[str]
    learned: List[str]
    kept: List[str]
    removed: List[str]
    restarted: bool


def simulate(flags: Dict[str, Flag], rule: Rule, act: bool = False, history: Iterable[str] = ()) -> Simulation:
    """A Mac whose Glint has learned `history` off on earlier Codex versions
    (written into every spawn, and every-switched-off) starts on this one:
    the check, a learn and one restart if the whole failure is learnable,
    and the same check again, which may not learn."""
    history = {name for name in history if rule.may_learn_off(name, act=False)}
    written = set(history)
    ever = set(rule.disabled) | history
    own = list(rule.disabled)
    first = feature_check(report_of(flags, rule, written), rule, act, own, set(own) | written, ever)
    if first.outcome == "refused":
        return Simulation(first.refusal, [], first.kept, first.removed, False)
    if first.outcome == "passed":
        return Simulation(None, [], first.kept, first.removed, False)
    learned = first.learnable
    reported_off = own + [n for n in learned if n not in own]
    written_off = set(own) | written | set(learned)
    second = feature_check(report_of(flags, rule, written_off), rule, act, reported_off, written_off,
                           ever | set(learned))
    if second.outcome == "learnable":
        return Simulation("Codex reported something new again after Glint switched it off", learned,
                          second.kept, second.removed, True)
    return Simulation(second.refusal, learned, second.kept, second.removed, True)


# --------------------------------------------------------------------------- #
# The verdict for one version
# --------------------------------------------------------------------------- #


def doc_line(flag: Optional[Flag]) -> str:
    text = " ".join(part for part in (flag.doc if flag else ()) if part)
    return text or "(no doc line)"


def doc_protection_words(flag: Optional[Flag]) -> List[str]:
    """The AL-2 words a flag's doc line names, in DOC_PROTECTION_WORDS's order."""
    text = doc_line(flag).lower()
    return [word for word in DOC_PROTECTION_WORDS if word in text]


def reviewed_off(rule: Rule, name: str, flag: Optional[Flag]) -> bool:
    """Whether a reviewed table in the Glint tree (Tools/fixtures/codex-features)
    records `name` switched off in read mode with this same doc line: the
    owner has read it and judged it no protection. A changed doc line is not
    reviewed."""
    doc = doc_line(flag)
    for table in rule.tables.values():
        for item in table.get("flags") or []:
            if not isinstance(item, dict) or item.get("name") != name or item.get("read") != "switchOff":
                continue
            lines = item.get("doc")
            if isinstance(lines, list) and " ".join(p for p in lines if isinstance(p, str) and p) == doc:
                return True
    return False


def classify(version: str, flags: Dict[str, Flag], rule: Rule,
             history: Sequence[Tuple[str, Dict[str, Flag]]]) -> Dict[str, Any]:
    """The verdict for `version`, given the earlier versions' registries
    (oldest first) a user of this Glint may have run."""
    history_learned: Dict[str, str] = {}
    last_seen: Dict[str, Flag] = {}
    for earlier, registry in history:
        run = simulate(registry, rule)
        for name in run.learned:
            history_learned.setdefault(name, earlier)
        for name, flag in registry.items():
            last_seen[name] = flag
    fresh = simulate(flags, rule)
    long_running = simulate(flags, rule, history=history_learned)
    act = simulate(flags, rule, act=True)
    previous = history[-1][1] if history else None
    on_by_default = {name for name, flag in flags.items() if flag.default is not False and flag.stage != "removed"}
    new_since = sorted(on_by_default - {n for n, f in (previous or {}).items()
                                        if f.default is not False and f.stage != "removed"}) if previous else []
    own_gone = sorted(n for n in rule.disabled if n not in flags and n != rule.shell_gated)
    own_on_gone = sorted(n for n in rule.enabled if n not in flags)
    learned_gone = sorted(n for n in history_learned if n not in flags)
    conditional = sorted(n for n, f in flags.items() if f.default is None or f.stage == "conditional")
    # AL-2: every flag Glint switches off on this version by a learn whose doc
    # line, as this version writes it, names a protection and no review
    # covers. A fresh install learns them all; a Mac that learned some on an
    # earlier Codex writes those and learns the rest, so the same set is off.
    doc_protection = {n: doc_protection_words(flags[n]) for n in sorted(fresh.learned)
                      if doc_protection_words(flags[n]) and not reviewed_off(rule, n, flags[n])}

    reasons: List[str] = []
    for label, run in (("on a fresh install", fresh), ("after earlier versions' learns", long_running)):
        if run.refusal and run.refusal not in [r.split(": ", 1)[-1] for r in reasons]:
            reasons.append("ChatGPT answers would stop %s: %s" % (label, run.refusal))
    if own_gone:
        reasons.append("Glint's own switched-off flags are gone from Codex: %s" % ", ".join(own_gone))
    if doc_protection:
        reasons.append("Glint would switch off %s, whose doc line names %s: keep it at Codex's default, or record "
                       "its review in Tools/fixtures/codex-features (AL-2)" % (
                           ", ".join(doc_protection),
                           " and ".join(sorted({w for words in doc_protection.values() for w in words},
                                               key=DOC_PROTECTION_WORDS.index))))
    verdict = "red" if reasons else "green"
    adapted = {
        "learnedOff": fresh.learned,
        "keptAtDefault": fresh.kept,
        "removedByStage": fresh.removed,
        "newSincePrevious": new_since,
        "learnedEarlierGone": learned_gone,
        "glintsOwnOnGone": own_on_gone,
        "actAlsoKeptAtDefault": sorted(set(act.kept) - set(fresh.kept)),
    }
    if verdict == "green" and any(adapted[k] for k in ("learnedOff", "keptAtDefault", "removedByStage",
                                                       "learnedEarlierGone", "glintsOwnOnGone")):
        verdict = "amber"
    docs = {}
    for name in (set(fresh.learned) | set(fresh.kept) | set(fresh.removed) | set(new_since) | set(learned_gone)
                 | set(doc_protection)):
        docs[name] = doc_line(flags.get(name) or last_seen.get(name))
    return {
        "engine": "codex",
        "tier": 1,
        "version": version,
        "verdict": verdict,
        "headline": headline(version, verdict, reasons, adapted, history),
        "reasons": reasons,
        "adapted": adapted,
        "restartOnFreshInstall": fresh.restarted,
        "previous": history[-1][0] if history else None,
        "historyRead": [v for v, _ in history],
        "registryEntries": len(flags),
        "conditionalDefaults": conditional,
        "docProtection": doc_protection,
        "docs": dict(sorted(docs.items())),
    }


def names(items: Sequence[str], limit: int = 8) -> str:
    if not items:
        return "none"
    shown = ", ".join(items[:limit])
    return shown + (" and %d more" % (len(items) - limit) if len(items) > limit else "")


def headline(version: str, verdict: str, reasons: List[str], adapted: Dict[str, List[str]],
             history: Sequence[Tuple[str, Any]]) -> str:
    """The run summary's first line: what stopped, or what Glint adapted."""
    if verdict == "red":
        return "Codex %s: %s." % (version, reasons[0])
    if verdict == "green":
        return "Codex %s: Glint would accept it with nothing to adapt." % version
    parts = []
    learned = adapted["learnedOff"]
    if learned:
        new = [n for n in learned if n in adapted["newSincePrevious"]]
        parts.append("switches off %d flag%s (%s)%s" % (
            len(learned), "" if len(learned) == 1 else "s", names(learned),
            ("; new since %s: %s" % (history[-1][0], names(new))) if history and new else ""))
    if adapted["keptAtDefault"]:
        parts.append("leaves at Codex's default %s" % names(adapted["keptAtDefault"]))
    if adapted["removedByStage"]:
        parts.append("allows at stage removed %s" % names(adapted["removedByStage"]))
    if adapted["learnedEarlierGone"]:
        parts.append("no longer finds %s, learned off on an earlier Codex" % names(adapted["learnedEarlierGone"]))
    if adapted["glintsOwnOnGone"]:
        parts.append("no longer finds %s, which it turns on" % names(adapted["glintsOwnOnGone"]))
    return "Codex %s: Glint adapted - %s." % (version, "; ".join(parts))


def markdown(result: Dict[str, Any]) -> str:
    lines = [result["headline"], "", "# Codex watch, Tier 1 (source text) - Codex %s" % result["version"], ""]
    verdict = result["verdict"]
    approval = result.get("approvalPath") or {}
    feature_reasons = len(result["reasons"]) - len(approval.get("reasons") or [])
    # Red for AL-2 alone is not a refusal: Glint would run, with what may be a protection switched off.
    only_doc = verdict == "red" and feature_reasons == 1 and bool(result.get("docProtection"))
    # Red for the approval path alone is not one either: answers go on, acting with ChatGPT stops.
    only_approval = verdict == "red" and feature_reasons == 0
    lines.append("**Glint would switch off what may be a protection in this Codex.** A Glint fix or a review is "
                 "needed before users meet it." if only_doc else
                 "**Glint would stop acting with ChatGPT on this Codex.** Answers go on; a Glint fix is needed "
                 "before acting works again." if only_approval else
                 {"red": "**Glint would refuse this Codex.** A Glint fix is needed before users meet it.",
                  "amber": "**Glint would accept this Codex, and adapts to it.**",
                  "green": "**Glint would accept this Codex.**"}[verdict])
    lines.append("")
    if result["reasons"]:
        lines += ["## Why it is red", ""] + ["- %s" % r for r in result["reasons"]] + [""]
    adapted, docs = result["adapted"], result["docs"]
    if result.get("docProtection"):
        lines += ["## Switched off, though its doc line names a protection (AL-2)", ""]
        lines += ["- `%s` - %s" % (n, docs.get(n, "(no doc line)")) for n in result["docProtection"]] + [""]

    def section(title: str, items: List[str]) -> None:
        if not items:
            return
        lines.extend(["## %s" % title, ""])
        for name in items:
            lines.append("- `%s` - %s" % (name, docs.get(name, "(no doc line)")))
        lines.append("")

    section("Switched off on a fresh install (the learn, one restart)", adapted["learnedOff"])
    section("Left at Codex's default (keep-at-default list or a protection word)", adapted["keptAtDefault"])
    section("Allowed at stage removed (never switched off by Glint)", adapted["removedByStage"])
    section("Learned off on an earlier Codex, now gone outright (R5: reported, not a stop)",
            adapted["learnedEarlierGone"])
    if adapted["glintsOwnOnGone"]:
        lines += ["## A flag Glint turns on is gone", "",
                  "- %s: under `--strict-config` Codex refuses a `[features]` key it does not know, so Glint "
                  "drops `--strict-config` for this version and its live checks decide (ENGINES 4.11)."
                  % ", ".join("`%s`" % n for n in adapted["glintsOwnOnGone"]), ""]
    if adapted["actAlsoKeptAtDefault"]:
        lines += ["## In an act, also left at default", "",
                  "- " + ", ".join("`%s`" % n for n in adapted["actAlsoKeptAtDefault"]), ""]
    if adapted["newSincePrevious"]:
        lines += ["## On by default and new since %s" % result["previous"], ""]
        lines += ["- `%s` - %s" % (n, docs.get(n, "(no doc line)")) for n in adapted["newSincePrevious"]] + [""]
    lines += ["## What was read", "",
              "- `%s` at `%s%s`: %d registry entries." % (FEATURES_PATH, TAG_PREFIX, result["version"],
                                                          result["registryEntries"]),
              "- Earlier stable tags read for the history: %s." % (
                  names(result["historyRead"], 6) if result["historyRead"] else "none"),
              ]
    if result["conditionalDefaults"]:
        lines.append("- Built per platform, judged for an Apple-silicon Mac (an expression this tool cannot judge "
                     "is taken as on): %s." % names(result["conditionalDefaults"]))
    approval = result.get("approvalPath")
    read = approval is not None and approval.get("verdict") in _ORDER
    if read:
        lines.append("- The approval path at `%s%s`: %s." % (TAG_PREFIX, result["version"],
                                                           ", ".join("`%s`" % f["path"] for f in approval["files"])))
    lines += ["- Not read here: skills and items%s. Tier 2 starts the signed release, signed out, and runs Glint's "
              "own start-up checks." % ("" if read else (", and the approval path (%s)" % (
                  approval["note"] if approval else "read with --fetch or --approval-dir")))]
    lines.append("")
    lines += approval_markdown(approval if read else None)
    return "\n".join(lines).rstrip("\n") + "\n"


# --------------------------------------------------------------------------- #
# The approval path: how Codex asks before an app tool call runs
# --------------------------------------------------------------------------- #

WIRE_REL = Path("Tools/fixtures/codex-act-wire.json")
APPROVAL_REL = Path("Tools/fixtures/codex-watch/approval-path.json")

#: `[pub(crate)] const NAME: &str = "value";` - a constant the labels or the
#: question id may be written with.
_RUST_CONST_RE = re.compile(r'\bconst\s+([A-Z][A-Z0-9_]*)\s*:\s*&(?:\'static\s+)?str\s*=\s*"((?:[^"\\\n]|\\.)*)"\s*;')
#: `label: <expression>,` - every option label the file writes.
_RUST_LABEL_RE = re.compile(r"\blabel\s*:\s*([^,}\n]+?)\s*[,}\n]")
#: `CONST.to_string()` (or `.to_owned()`, `.into()`).
_LABEL_CONST_RE = re.compile(r"^([A-Z][A-Z0-9_]*)\s*\.\s*(?:to_string|to_owned|into)\(\)$")
#: `"text".to_string()`, `String::from("text")` or a bare `"text"`.
_LABEL_LITERAL_RE = re.compile(r'^(?:String::from\(\s*)?"((?:[^"\\]|\\.)*)"\s*\)?'
                               r'(?:\s*\.\s*(?:to_string|to_owned|into)\(\))?$')
#: `format!("{CONST}<separator>{...}")`: a question id made of a constant.
_RUST_FORMAT_CONST_RE = re.compile(r'format!\(\s*"\{([A-Z][A-Z0-9_]*)\}([^"{}]*)\{')
#: `format!("literal_{...}")`: one written out.
_RUST_FORMAT_LITERAL_RE = re.compile(r'format!\(\s*"([A-Za-z0-9_]+)\{')


def _rust_unescape(text: str) -> str:
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), text)


def _strings(value: Any) -> Optional[List[str]]:
    if isinstance(value, list) and all(isinstance(item, str) and item for item in value):
        return list(value)
    return None


def load_approval_watch(glint: Path) -> Optional[Dict[str, Any]]:
    """What the Glint tree holds the approval path to: the act wire's
    question prefix and labels (sent, and remembering, which Glint never
    sends) and the reviewed digests of each watched file. `None` for a tree
    without the act wire: nothing to watch."""
    wire_path = glint / WIRE_REL
    if not wire_path.is_file():
        return None
    try:
        wire = json.loads(wire_path.read_text(encoding="utf-8"))
        approval = wire["approval"]
        prefix = approval["questionIdPrefix"]
        sent = _strings(approval["labels"]["sent"])
        remembering = _strings(approval["labels"]["remembering"])
    except (OSError, ValueError, KeyError, TypeError):
        raise Blind("cannot read the approval words in %s" % WIRE_REL)
    if not isinstance(prefix, str) or not prefix or not sent or remembering is None:
        raise Blind("the approval words in %s read back empty" % WIRE_REL)
    try:
        reviewed = json.loads((glint / APPROVAL_REL).read_text(encoding="utf-8"))
    except OSError:
        raise Blind("the Glint tree has the act wire but no reviewed approval path (%s)" % APPROVAL_REL)
    except ValueError:
        raise Blind("cannot read %s" % APPROVAL_REL)
    files: Dict[str, List[Tuple[str, str]]] = {}
    raw_files = reviewed.get("files") if isinstance(reviewed, dict) else None
    for path, digests in (raw_files.items() if isinstance(raw_files, dict) else []):
        rows = []
        for item in digests if isinstance(digests, list) else []:
            version, sha = (item.get("codexVersion"), item.get("sha256")) if isinstance(item, dict) else (None, None)
            if (not isinstance(version, str) or not VERSION_RE.match(version) or not isinstance(sha, str)
                    or not re.fullmatch(r"[0-9a-f]{64}", sha)):
                raise Blind("a reviewed digest in %s reads back wrong" % APPROVAL_REL)
            rows.append((version, sha))
        if not re.fullmatch(r"codex-rs/[A-Za-z0-9_./-]+\.rs", path) or ".." in path or not rows:
            raise Blind("a watched file in %s reads back wrong" % APPROVAL_REL)
        files[path] = sorted(rows, key=lambda row: version_key(row[0]))
    labels_in = reviewed.get("labelsIn") if isinstance(reviewed, dict) else None
    if not files or labels_in not in files:
        raise Blind("%s names no file the approval labels are in" % APPROVAL_REL)
    return {"prefix": prefix, "sent": sent, "remembering": remembering, "files": files, "labelsIn": labels_in}


def read_approval_source(text: str) -> Dict[str, List[str]]:
    """The option labels and the question id prefixes a source file writes,
    as text: a label as a constant of the file or a literal; anything else is
    `unreadable`, never guessed."""
    constants = {name: _rust_unescape(value) for name, value in _RUST_CONST_RE.findall(text)}
    labels: List[str] = []
    unreadable: List[str] = []
    for expression in _RUST_LABEL_RE.findall(text):
        expression = expression.strip()
        named = _LABEL_CONST_RE.match(expression)
        literal = _LABEL_LITERAL_RE.match(expression)
        if named and named.group(1) in constants:
            label = constants[named.group(1)]
        elif literal:
            label = _rust_unescape(literal.group(1))
        else:
            if expression not in unreadable:
                unreadable.append(expression)
            continue
        if label not in labels:
            labels.append(label)
    prefixes: List[str] = []
    for name, separator in _RUST_FORMAT_CONST_RE.findall(text):
        if name in constants and constants[name] + separator not in prefixes:
            prefixes.append(constants[name] + separator)
    for literal_prefix in _RUST_FORMAT_LITERAL_RE.findall(text):
        if literal_prefix not in prefixes:
            prefixes.append(literal_prefix)
    return {"labels": labels, "unreadable": unreadable, "prefixes": prefixes}


DECISION_A_REL = Path("Tools/fixtures/codex-watch/decision-a.json")
_FIRST_PARTY_ID_RE = re.compile(r'"(connector_openai_[A-Za-z0-9_]*)"')
_STRUCT_FIELD_RE = re.compile(r"^\s*(?:pub(?:\([a-z]+\))?\s+)?([a-z_][a-z0-9_]*)\s*:", re.M)


def load_decision_a_watch(glint: Path) -> Optional[Dict[str, Any]]:
    """What decision A mirrors from Codex's source (DECISION_A_REL): the
    words each file must still hold, the first-party ids reviewed, and code
    mode's table fields and code_mode_host's default. `None` for a tree
    without it: nothing to watch."""
    path = glint / DECISION_A_REL
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        needles = {str(k): _strings(v) for k, v in data["needles"].items()}
        ids = _strings(data["firstPartyIds"])
        fields = _strings(data["codeModeFields"])
        config_in = data["codeModeConfigIn"]
        host_default = data["codeModeHostDefault"]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        raise Blind("cannot read %s" % DECISION_A_REL)
    if (not needles or any(v is None for v in needles.values()) or not ids or not fields
            or config_in not in needles or not isinstance(host_default, bool)):
        raise Blind("%s reads back empty" % DECISION_A_REL)
    for name in needles:
        if not re.fullmatch(r"codex-rs/[A-Za-z0-9_./-]+\.rs", name) or ".." in name:
            raise Blind("a watched file in %s reads back wrong" % DECISION_A_REL)
    return {"files": needles, "firstPartyIds": ids, "codeModeFields": fields, "codeModeConfigIn": config_in,
            "codeModeHostDefault": host_default}


def code_mode_fields(text: str) -> Optional[List[str]]:
    """`struct CodeModeConfigToml { ... }`'s field names, or None."""
    start = text.find("struct CodeModeConfigToml")
    if start < 0:
        return None
    try:
        body, _ = _block(text, "{", start)
    except Blind:
        return None
    return _STRUCT_FIELD_RE.findall(body)


def decision_a_check(version: str, watched: Dict[str, Any], sources: Dict[str, Optional[bytes]],
                     flags: Optional[Dict[str, "Flag"]], rule: Rule) -> Dict[str, Any]:
    """Decision A's mirror at `version`: each watched word still in its file,
    no new first-party id, code mode's table fields and code_mode_host's
    default as reviewed (amber otherwise), and every flag an act requires
    listed and off still in the registry (red otherwise: an act refuses)."""
    reasons: List[str] = []
    notes: List[str] = []
    files: List[Dict[str, Any]] = []
    for path, words in watched["files"].items():
        name = path.rsplit("/", 1)[-1]
        data = sources.get(path)
        if data is None:
            files.append({"path": path, "state": "gone", "reviewed": "0.172.0",
                          "compare": compare_url("0.172.0", version)})
            notes.append("%s, which decision A mirrors, is gone or moved at %s%s" % (name, TAG_PREFIX, version))
            continue
        text = data.decode("utf-8", "replace")
        missing = [w for w in words if w not in text]
        files.append({"path": path, "state": "changed" if missing else "reviewed",
                      "sha256": hashlib.sha256(data).hexdigest(), "reviewed": "0.172.0",
                      "compare": compare_url("0.172.0", version)})
        for word in missing:
            notes.append("`%s` is no longer in %s (decision A mirrors it)" % (word, name))
        for found in sorted(set(_FIRST_PARTY_ID_RE.findall(text)) - set(watched["firstPartyIds"])):
            notes.append("a first-party connector id Glint has not reviewed, `%s`, in %s" % (found, name))
    config = sources.get(watched["codeModeConfigIn"])
    if config is not None:
        fields = code_mode_fields(config.decode("utf-8", "replace"))
        if fields is None:
            notes.append("CodeModeConfigToml cannot be read at %s%s" % (TAG_PREFIX, version))
        elif sorted(fields) != sorted(watched["codeModeFields"]):
            notes.append("CodeModeConfigToml's fields changed: %s (Glint knows %s)" % (
                ", ".join(fields) or "none", ", ".join(watched["codeModeFields"])))
    if flags is not None:
        host = flags.get("code_mode_host")
        if host is not None and host.default is not watched["codeModeHostDefault"]:
            notes.append("code_mode_host's default changed (%s)" % (
                {True: "on", False: "off"}.get(host.default, host.default_text or "an expression")))
        for name in rule.act_required:
            if name not in flags:
                reasons.append("`%s`, which an act requires listed and off, is not in this Codex's feature "
                               "registry, so acting with ChatGPT would refuse" % name)
    verdict = "red" if reasons else ("amber" if notes else "green")
    return {"verdict": verdict, "reasons": reasons, "notes": notes, "files": files}


def with_decision_a(approval: Dict[str, Any], decision: Dict[str, Any]) -> Dict[str, Any]:
    """The approval path and decision A's mirror, as one acting check."""
    out = dict(approval)
    out["reasons"] = list(approval["reasons"]) + decision["reasons"]
    out["notes"] = list(approval["notes"]) + decision["notes"]
    out["files"] = list(approval["files"]) + decision["files"]
    out["verdict"] = max(approval["verdict"], decision["verdict"], key=_ORDER.__getitem__)
    out["decisionA"] = decision
    return out


def compare_url(reviewed: str, version: str) -> str:
    return "%s/compare/%s%s...%s%s" % (CODEX_REPO, TAG_PREFIX, reviewed, TAG_PREFIX, version)


def approval_check(version: str, watched: Dict[str, Any], sources: Dict[str, Optional[bytes]]) -> Dict[str, Any]:
    """The approval path at `version`: each watched file against its reviewed
    digests, and the question's labels and id prefix against the act wire's.
    `sources` maps each watched path to its bytes, or `None` when the tag no
    longer has it."""
    reasons: List[str] = []
    notes: List[str] = []
    files: List[Dict[str, Any]] = []
    for path, reviewed in watched["files"].items():
        name = path.rsplit("/", 1)[-1]
        base = reviewed[-1][0]
        data = sources.get(path)
        if data is None:
            files.append({"path": path, "state": "gone", "reviewed": base, "compare": compare_url(base, version)})
            if path == watched["labelsIn"]:
                reasons.append("%s is gone from %s%s, and with it the approval question's labels and id prefix"
                               % (name, TAG_PREFIX, version))
            else:
                notes.append("%s is gone or moved at %s%s (read where it went: %s)"
                             % (name, TAG_PREFIX, version, compare_url(base, version)))
            continue
        digest = hashlib.sha256(data).hexdigest()
        if digest in {sha for _, sha in reviewed}:
            files.append({"path": path, "state": "reviewed", "sha256": digest})
            continue
        files.append({"path": path, "state": "changed", "sha256": digest, "reviewed": base,
                      "compare": compare_url(base, version)})
        notes.append("%s changed since %s (read the diff: %s)" % (name, base, compare_url(base, version)))
    found: Dict[str, List[str]] = {"labels": [], "unreadable": [], "prefixes": []}
    text = sources.get(watched["labelsIn"])
    if text is not None:
        found = read_approval_source(text.decode("utf-8", "replace"))
        for label in watched["sent"]:
            if label not in found["labels"]:
                reasons.append("`%s` is no longer among the approval question's labels" % label)
        if watched["prefix"] not in found["prefixes"]:
            reasons.append("the approval question's id prefix `%s` is no longer found" % watched["prefix"])
        known = set(watched["sent"]) | set(watched["remembering"])
        for label in found["labels"]:
            if label not in known:
                notes.append("a new approval label `%s`: Glint logs it and still answers only %s"
                             % (label, " or ".join(watched["sent"])))
        for expression in found["unreadable"]:
            notes.append("an approval label this watch cannot read: `%s`" % expression)
    verdict = "red" if reasons else ("amber" if notes else "green")
    return {"verdict": verdict, "reasons": reasons, "notes": notes, "files": files, "labels": found["labels"],
            "prefixes": found["prefixes"], "labelsIn": watched["labelsIn"]}


_ORDER = {"green": 0, "amber": 1, "red": 2}


def with_approval_path(result: Dict[str, Any], approval: Dict[str, Any]) -> Dict[str, Any]:
    """The feature verdict and the approval path's, as one: the worse of the
    two, the approval path's reasons after the features', and a headline
    that names what stopped or what changed."""
    out = dict(result)
    out["approvalPath"] = approval
    out["reasons"] = list(result["reasons"]) + list(approval["reasons"])
    out["verdict"] = max(result["verdict"], approval["verdict"], key=_ORDER.__getitem__)
    version = result["version"]
    if result["verdict"] == "red":
        return out
    if approval["verdict"] == "red":
        out["headline"] = "Codex %s: %s." % (version, approval["reasons"][0])
    elif approval["verdict"] == "amber":
        notes = approval["notes"]
        what = notes[0] + (" and %d more" % (len(notes) - 1) if len(notes) > 1 else "")
        if result["verdict"] == "amber":
            out["headline"] = "%s; and the approval path changed - %s." % (result["headline"].rstrip("."), what)
        else:
            out["headline"] = "Codex %s: the approval path changed - %s." % (version, what)
    return out


def approval_markdown(approval: Optional[Dict[str, Any]]) -> List[str]:
    if approval is None:
        return []
    lines = ["## The approval path (acting with ChatGPT)", ""]
    if approval["verdict"] == "skipped":
        return lines + ["- %s" % approval["note"], ""]
    lines.append({"red": "**Glint would stop acting with ChatGPT on this Codex.** Answers go on; a Glint fix is "
                         "needed before acting works again.",
                  "amber": "**The approval path changed.** Glint goes on acting; a person reads the diff.",
                  "green": "**The approval path is as reviewed.**"}[approval["verdict"]])
    lines.append("")
    lines += ["- %s" % r for r in approval["reasons"]] + ["- %s" % n for n in approval["notes"]]
    for item in approval["files"]:
        if item["state"] == "reviewed":
            lines.append("- `%s`: as reviewed." % item["path"])
        elif item["state"] == "changed":
            lines.append("- `%s`: changed since %s - %s" % (item["path"], item["reviewed"], item["compare"]))
        else:
            lines.append("- `%s`: not at this tag." % item["path"])
    if approval["labels"] or approval["prefixes"]:
        lines.append("- Labels in `%s`: %s; question id prefixes: %s." % (
            approval["labelsIn"].rsplit("/", 1)[-1], ", ".join("`%s`" % x for x in approval["labels"]) or "none",
            ", ".join("`%s`" % x for x in approval["prefixes"]) or "none"))
    return lines + [""]


def approval_sources(version: str, watched: Dict[str, Any], directory: Optional[Path],
                     cache: Optional[Path]) -> Dict[str, Optional[bytes]]:
    """Each watched file at `version`: from `directory` (offline; a file not
    there is gone), or the tag on GitHub (a 404 is gone)."""
    out: Dict[str, Optional[bytes]] = {}
    for path in watched["files"]:
        if directory is not None:
            local = directory / path
            out[path] = local.read_bytes() if local.is_file() else None
            continue
        cached = cache / ("approval-%s-%s" % (version, path.replace("/", "_"))) if cache is not None else None
        if cached is not None and cached.is_file():
            out[path] = cached.read_bytes()
            continue
        data = fetch_bytes("%s/%s%s/%s" % (RAW_BASE, TAG_PREFIX, version, path), missing_ok=True)
        if data is not None and cached is not None:
            cached.parent.mkdir(parents=True, exist_ok=True)
            cached.write_bytes(data)
        out[path] = data
    return out


# --------------------------------------------------------------------------- #
# Tier 2's text half: a generated schema against the newest pinned one
# --------------------------------------------------------------------------- #


def _thread_item_variants(schema_dir: Path) -> List[str]:
    path = schema_dir / "v2" / "ItemStartedNotification.json"
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        variants = document["definitions"]["ThreadItem"]["oneOf"]
    except (OSError, ValueError, KeyError, TypeError):
        raise Blind("cannot read ThreadItem from %s" % path)
    out = []
    for variant in variants:
        try:
            out.extend(variant["properties"]["type"]["enum"])
        except (KeyError, TypeError):
            raise Blind("a ThreadItem variant in %s has no type enum" % path)
    return out


def _approval_words(schema_dir: Path) -> List[str]:
    path = schema_dir / "v2" / "ThreadStartParams.json"
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        options = document["definitions"]["AskForApproval"]["oneOf"]
    except (OSError, ValueError, KeyError, TypeError):
        raise Blind("cannot read AskForApproval from %s" % path)
    words: List[str] = []
    for option in options:
        if isinstance(option, dict) and isinstance(option.get("enum"), list):
            words.extend(w for w in option["enum"] if isinstance(w, str))
    return words


def _stage_words(schema_dir: Path) -> List[str]:
    path = schema_dir / "v2" / "ExperimentalFeatureListResponse.json"
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        options = document["definitions"]["ExperimentalFeatureStage"]["oneOf"]
    except (OSError, ValueError, KeyError, TypeError):
        raise Blind("cannot read ExperimentalFeatureStage from %s" % path)
    return [w for option in options for w in (option.get("enum") or []) if isinstance(w, str)]


def compare_schema(generated: Path, pinned: Path) -> Dict[str, Any]:
    items_now, items_pinned = _thread_item_variants(generated), _thread_item_variants(pinned)
    approval_now = _approval_words(generated)
    stages_now, stages_pinned = _stage_words(generated), _stage_words(pinned)
    new_items = sorted(set(items_now) - set(items_pinned))
    gone_items = sorted(set(items_pinned) - set(items_now))
    reasons = []
    if new_items:
        reasons.append("a ThreadItem type the pinned schema (%s) does not name: %s - Glint pauses ChatGPT answers "
                       "the first time one appears (XR-14)" % (pinned.name, ", ".join(new_items)))
    if "untrusted" not in approval_now:
        reasons.append("`untrusted` is gone from AskForApproval, so thread/start's echo check refuses every "
                       "ChatGPT answer (XR-13; the owner's O9: answers stop, no fallback)")
    notes = []
    if gone_items:
        notes.append("ThreadItem types gone since %s: %s" % (pinned.name, ", ".join(gone_items)))
    if set(stages_now) != set(stages_pinned):
        notes.append("feature stages changed since %s: now %s" % (pinned.name, ", ".join(sorted(stages_now))))
    verdict = "red" if reasons else ("amber" if notes else "green")
    return {"verdict": verdict, "pinned": pinned.name, "reasons": reasons, "notes": notes,
            "threadItems": len(items_now)}


# --------------------------------------------------------------------------- #
# Reading from the network
# --------------------------------------------------------------------------- #


def fetch_bytes(url: str, missing_ok: bool = False) -> Optional[bytes]:
    """The bytes at `url`; `None` for a 404 when `missing_ok` - a file gone
    from a tag - and blind on anything else it cannot read."""
    request = urllib.request.Request(url, headers={"User-Agent": "glint-codex-watch"})
    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT_S) as response:  # noqa: S310 - fixed https URLs
            data = response.read(MAX_SOURCE_BYTES + 1)
    except urllib.error.HTTPError as error:
        error.close()
        if missing_ok and error.code == 404:
            return None
        raise Blind("could not read %s (%s)" % (url, getattr(error, "reason", error)))
    except (urllib.error.URLError, OSError) as error:
        raise Blind("could not read %s (%s)" % (url, getattr(error, "reason", error)))
    if len(data) > MAX_SOURCE_BYTES:
        raise Blind("%s is larger than %d bytes" % (url, MAX_SOURCE_BYTES))
    return data


def fetch_text(url: str) -> str:
    data = fetch_bytes(url)
    return (data or b"").decode("utf-8", "replace")


def stable_tags(lines: Iterable[str]) -> List[str]:
    """`git ls-remote --tags --refs` lines -> stable versions, oldest first."""
    versions = set()
    for line in lines:
        parts = line.split()
        if len(parts) != 2 or not parts[1].startswith("refs/tags/"):
            continue
        match = STABLE_TAG_RE.match(parts[1][len("refs/tags/"):])
        if match:
            versions.add("%s.%s.%s" % match.groups())
    return sorted(versions, key=version_key)


def remote_tags() -> List[str]:
    try:
        done = subprocess.run(["git", "ls-remote", "--tags", "--refs", CODEX_REPO, "refs/tags/%s*" % TAG_PREFIX],
                              capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL,
                              env=dict(os.environ, GIT_TERMINAL_PROMPT="0"))
    except (OSError, subprocess.TimeoutExpired) as error:
        raise Blind("could not list Codex's tags (%s)" % error)
    if done.returncode != 0:
        raise Blind("could not list Codex's tags (git exited %d)" % done.returncode)
    return stable_tags(done.stdout.splitlines())


def served_version(document: Any, *path: str) -> Optional[str]:
    for key in path:
        if not isinstance(document, dict):
            return None
        document = document.get(key)
    return document if isinstance(document, str) and VERSION_RE.match(document) else None


def source_for(version: str, cache: Optional[Path]) -> str:
    if cache is not None:
        cached = cache / ("features-%s.rs" % version)
        if cached.is_file():
            return cached.read_text(encoding="utf-8")
    text = fetch_text("%s/%s%s/%s" % (RAW_BASE, TAG_PREFIX, version, FEATURES_PATH))
    if cache is not None:
        cache.mkdir(parents=True, exist_ok=True)
        (cache / ("features-%s.rs" % version)).write_text(text, encoding="utf-8")
    return text


# --------------------------------------------------------------------------- #
# The command line
# --------------------------------------------------------------------------- #


def cmd_check(args: argparse.Namespace) -> int:
    rule = load_rule(Path(args.glint))
    if not VERSION_RE.match(args.version):
        raise Blind("not a Codex version: %r" % args.version)
    sources: Dict[str, str] = {}
    for item in args.source or []:
        version, sep, path = item.partition("=")
        if not sep or not VERSION_RE.match(version):
            raise Usage("--source takes VERSION=FILE, got %r" % item)
        try:
            sources[version] = Path(path).read_text(encoding="utf-8")
        except OSError as error:
            raise Blind("cannot read %s (%s)" % (path, error.strerror or error))
    if args.fetch:
        cache = Path(args.cache) if args.cache else None
        floor = min((version_key(v) for v in rule.verified if VERSION_RE.match(v)), default=(0, 0, 0))
        tags = [t for t in remote_tags() if floor <= version_key(t) < version_key(args.version)]
        for version in tags[-MAX_HISTORY:] + [args.version]:
            if version not in sources:
                sources[version] = source_for(version, cache)
    if args.version not in sources:
        raise Usage("check needs --fetch or --source %s=FILE" % args.version)
    registries = {version: parse_features(text) for version, text in sources.items()}
    history = [(v, registries[v]) for v in sorted(registries, key=version_key)
               if version_key(v) < version_key(args.version)]
    result = classify(args.version, registries[args.version], rule, history)
    watched = load_approval_watch(Path(args.glint))
    if watched is None:
        result["approvalPath"] = {"verdict": "skipped",
                                  "note": "this Glint tree has no act wire for ChatGPT, so no approval path to watch"}
    elif args.fetch or args.approval_dir:
        directory = Path(args.approval_dir) if args.approval_dir else None
        cache = Path(args.cache) if args.cache else None
        approval = approval_check(args.version, watched, approval_sources(args.version, watched, directory, cache))
        decision = load_decision_a_watch(Path(args.glint))
        if decision is not None:
            approval = with_decision_a(approval, decision_a_check(
                args.version, decision, approval_sources(args.version, decision, directory, cache),
                registries[args.version], rule))
        result = with_approval_path(result, approval)
    else:
        result["approvalPath"] = {"verdict": "not read", "note": "read with --fetch or --approval-dir"}
    return emit(result, args)


def emit(result: Dict[str, Any], args: argparse.Namespace) -> int:
    text = markdown(result) if result.get("tier") == 1 else schema_markdown(result)
    if args.report:
        Path(args.report).write_text(text, encoding="utf-8")
    if args.verdict:
        Path(args.verdict).write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    sys.stdout.write(text)
    return {"green": EXIT_GREEN, "amber": EXIT_AMBER, "red": EXIT_RED}[result["verdict"]]


def schema_markdown(result: Dict[str, Any]) -> str:
    first = {"red": "Codex %s's protocol: %s." % (result.get("version", "?"), (result["reasons"] or [""])[0]),
             "amber": "Codex %s's protocol changed: %s." % (result.get("version", "?"), "; ".join(result["notes"])),
             "green": "Codex %s's protocol: nothing Glint relies on moved." % result.get("version", "?")}
    lines = [first[result["verdict"]], "", "# Codex watch, Tier 2 - the generated schema against %s" % result["pinned"],
             ""]
    lines += ["- %s" % r for r in result["reasons"]] + ["- %s" % n for n in result["notes"]]
    lines.append("- ThreadItem types: %d." % result["threadItems"])
    return "\n".join(lines) + "\n"


def cmd_schema(args: argparse.Namespace) -> int:
    rule = load_rule(Path(args.glint))
    pinned = Path(args.pinned) if args.pinned else rule.pinned_schema
    if pinned is None:
        raise Blind("no pinned schema under %s" % (Path(args.glint) / SCHEMA_REL))
    result = compare_schema(Path(args.dir), pinned)
    result["version"] = args.version or "?"
    result["tier"] = 2
    return emit(result, args)


def cmd_versions(args: argparse.Namespace) -> int:
    newest = None
    if args.tags_file:
        tags = stable_tags(Path(args.tags_file).read_text(encoding="utf-8").splitlines())
    else:
        tags = remote_tags()
    if tags:
        newest = tags[-1]
    loads: Dict[str, Optional[str]] = {}
    for label, file_arg, url, path in (("brew", args.brew_json, BREW_CASK_URL, ("version",)),
                                       ("npm", args.npm_json, NPM_LATEST_URL, ("version",))):
        try:
            text = Path(file_arg).read_text(encoding="utf-8") if file_arg else fetch_text(url)
            loads[label] = served_version(json.loads(text), *path)
        except (Blind, OSError, ValueError):
            loads[label] = None
    if newest is None:
        raise Blind("Codex's repository lists no stable tag")
    watched = [newest] + [v for v in (loads["brew"], loads["npm"]) if v and v != newest]
    result = {"newest": newest, "brew": loads["brew"], "npm": loads["npm"],
              "watch": sorted(set(watched), key=version_key, reverse=True)}
    sys.stdout.write(json.dumps(result, sort_keys=True) + "\n")
    return EXIT_GREEN


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog=PROG, description="The Codex watch's Tier 1: Codex's source, as text.")
    sub = parser.add_subparsers(dest="command", required=True)
    check = sub.add_parser("check", help="classify one Codex version's feature flags by Glint's rule")
    check.add_argument("--version", required=True)
    check.add_argument("--glint", default=str(REPO_ROOT), help="the Glint tree whose rule to use")
    check.add_argument("--source", action="append", help="VERSION=FILE: a features/src/lib.rs already on disk")
    check.add_argument("--fetch", action="store_true", help="read the version and its history from GitHub")
    check.add_argument("--cache", help="keep fetched sources here (tags never change)")
    check.add_argument("--approval-dir", help="the approval path's files on disk, at their codex-rs/... paths, "
                                              "instead of the tag on GitHub")
    check.add_argument("--report", help="write the Markdown report here")
    check.add_argument("--verdict", help="write the JSON verdict here")
    schema = sub.add_parser("schema", help="a generated protocol schema against Glint's newest pin")
    schema.add_argument("--dir", required=True)
    schema.add_argument("--pinned")
    schema.add_argument("--version")
    schema.add_argument("--glint", default=str(REPO_ROOT))
    schema.add_argument("--report")
    schema.add_argument("--verdict")
    versions = sub.add_parser("versions", help="what GitHub's newest stable tag, the cask and npm serve")
    versions.add_argument("--tags-file")
    versions.add_argument("--brew-json")
    versions.add_argument("--npm-json")
    args = parser.parse_args(argv)
    try:
        return {"check": cmd_check, "schema": cmd_schema, "versions": cmd_versions}[args.command](args)
    except Usage as error:
        sys.stderr.write("%s: %s\n" % (PROG, error))
        return EXIT_USAGE
    except Blind as error:
        message = "The Codex watch could not read what it needs: %s." % error
        sys.stdout.write(message + "\n")
        for name in ("report", "verdict"):
            target = getattr(args, name, None)
            if target:
                body = message + "\n" if name == "report" else json.dumps(
                    {"engine": "codex", "verdict": "blind", "headline": message}) + "\n"
                Path(target).write_text(body, encoding="utf-8")
        return EXIT_BLIND


if __name__ == "__main__":
    sys.exit(main())
