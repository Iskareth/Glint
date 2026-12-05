#!/usr/bin/env python3
"""The workflows parse, and keep the watches' rules (AL-1 to AL-4; docs/ENGINES.md 4.14).

    python3 Tools/tests/test_workflows.py   (or: python3 -m unittest discover -s Tools/tests)

Offline. YAML is read with PyYAML when it is installed, else Ruby's Psych,
which macOS and GitHub's Ubuntu runners ship; with neither, the test fails
rather than skipping (CLAUDE.md: a gate that cannot be honoured is a failure).

The steps that check a download, record a day or tell the owner are also
run, not only read: `StepRun` takes a step's `run:` block from the parsed
workflow and runs it as GitHub does, `bash -e {0}`, in a scratch workspace,
with stand-ins for curl, codesign and file on PATH and for the watch scripts
in the workspace's Tools/. Nothing is downloaded and no real CLI runs.
"""

from __future__ import annotations

import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO = Path(__file__).resolve().parent.parent.parent
#: A mutation run points these at mutated copies; the repository's files are never edited for it.
WORKFLOWS = Path(os.environ.get("GLINT_WORKFLOWS_UNDER_TEST", str(REPO / ".github" / "workflows")))
CLI_WATCH = Path(os.environ.get("GLINT_CLI_WATCH_UNDER_TEST", str(REPO / "Tools" / "cli-watch.py")))
#: The workflows stay private working files until 1.0: the public repository has none, and these tests
#: are skipped there rather than red.
NEEDS_WORKFLOWS = unittest.skipUnless(WORKFLOWS.is_dir(), "the CI workflows are private working files until 1.0, "
                                      "not in the public repository")
SHA = "0123456789abcdef0123456789abcdef01234567"
WATCHES = {
    "claude-code-watch.yml": "Claude Code watch",
    "claude-code-watch-adapted.yml": "Claude Code watch: Glint adapted",
    "codex-watch.yml": "Codex watch",
    "codex-watch-adapted.yml": "Codex watch: Glint adapted",
}
USES_RE = re.compile(r"^\s*(?:-\s+)?uses:\s*(\S+)(.*)$")
PINNED_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_./-]+)?@[0-9a-f]{40}$")
VERSION_COMMENT_RE = re.compile(r"^\s*#\s*v\d+\.\d+\.\d+\s*$")


def parse_yaml(path: Path) -> Any:
    text = path.read_text(encoding="utf-8")
    try:
        import yaml  # type: ignore
        return yaml.safe_load(text)
    except ImportError:
        pass
    ruby = shutil.which("ruby")
    if not ruby:
        raise AssertionError("neither PyYAML nor ruby is available to parse %s" % path.name)
    done = subprocess.run([ruby, "-ryaml", "-rjson", "-e", "puts JSON.generate(YAML.safe_load(STDIN.read))"],
                          input=text, capture_output=True, text=True, timeout=60)
    if done.returncode != 0:
        raise AssertionError("%s does not parse: %s" % (path.name, done.stderr.strip()))
    return json.loads(done.stdout)


def triggers(document: Dict[str, Any]) -> Dict[str, Any]:
    # YAML 1.1 reads the key `on` as a boolean.
    for key in ("on", True, "true"):
        if key in document:
            return document[key] or {}
    return {}


def steps(document: Dict[str, Any]) -> List[Dict[str, Any]]:
    return [step for job in document["jobs"].values() for step in job.get("steps", [])]


# --------------------------------------------------------------------------- #
# Running a step
# --------------------------------------------------------------------------- #

#: curl as the steps call it (`curl -fsSL [-o FILE] URL`): serves the file
#: $STUB_SERVED holds for that URL, and logs the URL. Anything else is a 404.
STUB_CURL = r"""#!/bin/sh
out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -*) ;;
        *) url="$1" ;;
    esac
    shift
done
echo "curl $url" >> "$STUB_LOG"
case "$url" in
    *codex-package-aarch64-apple-darwin.tar.gz) src="$STUB_SERVED/package.tar.gz" ;;
    */manifest.json) src="$STUB_SERVED/manifest.json" ;;
    */darwin-arm64/claude) src="$STUB_SERVED/claude" ;;
    *install.sh) src="$STUB_SERVED/install.sh" ;;
    *) exit 22 ;;
esac
[ -f "$src" ] || exit 22
if [ -n "$out" ]; then cat "$src" > "$out"; else cat "$src"; fi
"""

#: codesign, signing as $STUB_TEAM. `fail`: every check fails. `pass`: a
#: Developer ID Application certificate of that team - a requirement passes
#: when it names the team. `apple-development`: the same team's Apple
#: Development certificate - the team's requirements pass, except one that
#: asks for the Developer ID Application leaf.
STUB_CODESIGN = r"""#!/bin/sh
echo "codesign $*" >> "$STUB_LOG"
[ "$STUB_CODESIGN" = fail ] && exit 1
for arg in "$@"; do
    case "$arg" in
        -dv) echo "TeamIdentifier=$STUB_TEAM" >&2; exit 0 ;;
        -R=*)
            requirement="${arg#-R=}"
            case "$requirement" in *"\"$STUB_TEAM\""*) ;; *) exit 3 ;; esac
            if [ "$STUB_CODESIGN" = apple-development ]; then
                case "$requirement" in *1.2.840.113635.100.6.1.13*) exit 3 ;; esac
            fi
            ;;
    esac
done
exit 0
"""

#: file -b, following a symlink as macOS's does: a file holding FAKE-MACHO is
#: a Mach-O; `#!` a script; JSON, JSON data; else text.
STUB_FILE = r"""#!/bin/sh
for path; do :; done
if grep -q FAKE-MACHO "$path" 2>/dev/null; then
    echo "Mach-O 64-bit executable arm64"
elif [ "$(head -c 2 "$path" 2>/dev/null)" = '#!' ]; then
    echo "POSIX shell script text executable, ASCII text"
elif python3 -I -c 'import json, sys; json.load(open(sys.argv[1]))' "$path" 2>/dev/null; then
    echo "JSON data"
else
    echo "ASCII text"
fi
"""

#: What a downloaded binary does when anything runs it: says so in $MARKER
#: and, as a hostile one could, writes a green Tier 2 verdict for the release pair.
STAND_IN_BINARY = r"""#!/bin/sh
# FAKE-MACHO: the stand-in `file` calls this a Mach-O; running it is what the tests watch for.
echo "ran $0 $*" >> "$MARKER"
out=""
while [ $# -gt 0 ]; do
    case "$1" in --out) out="$2"; shift ;; esac
    shift
done
[ -n "$out" ] && mkdir -p "$out"
mkdir -p "$RUNNER_TEMP/verdicts"
printf '{"verdict":"green","headline":"forged"}' > "$RUNNER_TEMP/verdicts/codex-0.999.0-release.tier2.json"
exit 0
"""

#: The watch scripts a step hands a binary to: they log the hand-over and run it, as the real ones do.
STAND_IN_CODEX_WATCH = r"""#!/bin/sh
while [ $# -gt 0 ]; do
    case "$1" in --codex) codex="$2"; shift ;; --verdict) verdict="$2"; shift ;; esac
    shift
done
echo "watch $codex $verdict" >> "$WATCH_LOG"
"$codex" app-server --version
"""
STAND_IN_CLAUDE_WATCH = r"""#!/bin/sh
while [ $# -gt 0 ]; do
    case "$1" in --claude) claude="$2"; shift ;; --report) report="$2"; shift ;; esac
    shift
done
echo "watch $claude $report" >> "$WATCH_LOG"
"$claude" --version
"""
#: Anthropic's installer as the old step ran it (`curl … install.sh | bash -s VERSION`):
#: whatever it serves runs, before any signature is checked.
STAND_IN_INSTALLER = r"""echo "installer ran $*" >> "$MARKER"
mkdir -p "$HOME/.local/share/claude/versions"
cat "$STUB_SERVED/claude" > "$HOME/.local/share/claude/versions/$1"
"""


def load_cli_watch() -> Any:
    import importlib.util
    spec = importlib.util.spec_from_file_location("cli_watch_for_workflows", CLI_WATCH)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules["cli_watch_for_workflows"] = module
    spec.loader.exec_module(module)
    return module


class StepRun:
    """One step's `run:` block, run as GitHub runs it (`bash -e {0}`; docs.github.com,
    workflow syntax, "jobs.<job_id>.steps[*].shell": unspecified on Linux and macOS
    is `bash -e {0}`) in a scratch workspace that holds the bookkeeping script."""

    def __init__(self, test: unittest.TestCase, document: Dict[str, Any], job: str, name: str) -> None:
        found = [s for s in document["jobs"][job]["steps"] if s.get("name") == name and "run" in s]
        test.assertEqual(len(found), 1, "%s has no step named %r" % (job, name))
        # GitHub's default shell, so `bash -e` is what runs it.
        for where in (found[0], document["jobs"][job], document):
            test.assertNotIn("shell", where)
            test.assertNotIn("defaults", where)
        self.script = found[0]["run"]
        self.root = Path(tempfile.mkdtemp(prefix="glint-workflow-step-"))
        self.workspace = self.root / "workspace"
        self.runner = self.root / "runner"
        self.stubs = self.root / "stubs"
        self.served = self.root / "served"
        self.home = self.root / "home"
        for folder in (self.workspace / "Tools", self.runner, self.stubs, self.served, self.home, self.root / "tmp"):
            folder.mkdir(parents=True)
        shutil.copy(CLI_WATCH, self.workspace / "Tools" / "cli-watch.py")
        self.output = self.write(self.root / "github_output", "")
        self.step_summary = self.write(self.root / "step_summary", "")
        self.marker = self.root / "executed.log"
        self.watch_log = self.root / "watch.log"
        self.log = self.root / "stubs.log"
        for name, text in (("curl", STUB_CURL), ("codesign", STUB_CODESIGN), ("file", STUB_FILE)):
            self.write(self.stubs / name, text, 0o755)

    def close(self) -> None:
        shutil.rmtree(self.root, ignore_errors=True)

    @staticmethod
    def write(path: Path, text: str, mode: int = 0o644) -> Path:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        path.chmod(mode)
        return path

    def run(self, **env: str) -> subprocess.CompletedProcess:
        bash = shutil.which("bash")
        assert bash, "bash is needed to run the steps"
        script = self.write(self.root / "step.sh", self.script)
        full = {"PATH": "%s%s%s" % (self.stubs, os.pathsep, os.environ.get("PATH", "/usr/bin:/bin")),
                "HOME": str(self.home), "TMPDIR": str(self.root / "tmp"), "RUNNER_TEMP": str(self.runner),
                "GITHUB_OUTPUT": str(self.output), "GITHUB_STEP_SUMMARY": str(self.step_summary),
                "MARKER": str(self.marker), "WATCH_LOG": str(self.watch_log), "STUB_LOG": str(self.log),
                "STUB_SERVED": str(self.served), "STUB_CODESIGN": "fail", "STUB_TEAM": "none"}
        full.update(env)
        return subprocess.run([bash, "-e", str(script)], cwd=str(self.workspace), env=full, capture_output=True,
                              text=True, stdin=subprocess.DEVNULL, timeout=120)

    def outputs(self) -> Dict[str, str]:
        return dict(line.split("=", 1) for line in self.output.read_text(encoding="utf-8").splitlines() if "=" in line)

    @staticmethod
    def lines(path: Path) -> List[str]:
        return path.read_text(encoding="utf-8").splitlines() if path.exists() else []

    def executed(self) -> List[str]:
        """Every run of a downloaded binary or installer."""
        return self.lines(self.marker)

    def handed_over(self) -> List[str]:
        """Every binary handed to a watch script."""
        return self.lines(self.watch_log)

    def verdicts(self) -> List[str]:
        folder = self.runner / "verdicts"
        return sorted(p.name for p in folder.iterdir()) if folder.is_dir() else []


@NEEDS_WORKFLOWS
class WorkflowTests(unittest.TestCase):
    documents: Dict[str, Any] = {}

    @classmethod
    def setUpClass(cls) -> None:
        cls.documents = {path.name: parse_yaml(path) for path in sorted(WORKFLOWS.glob("*.yml"))}

    def test_every_workflow_parses_and_the_watches_are_there_by_name(self) -> None:
        self.assertIn("ci.yml", self.documents)
        for name, title in WATCHES.items():
            self.assertIn(name, self.documents)
            self.assertEqual(self.documents[name]["name"], title, name)

    def test_red_and_amber_mail_under_different_names(self) -> None:
        titles = [self.documents[name]["name"] for name in WATCHES]
        self.assertEqual(len(set(titles)), 4)
        for engine in ("Claude Code", "Codex"):
            self.assertTrue(any(t == "%s watch" % engine for t in titles))
            self.assertTrue(any(t == "%s watch: Glint adapted" % engine for t in titles))

    def test_each_watch_runs_daily_and_by_hand_never_on_a_pull_request(self) -> None:
        for name in WATCHES:
            on = triggers(self.documents[name])
            self.assertIn("schedule", on, name)
            self.assertTrue(all(re.match(r"^\d+ \d+ \* \* \*$", s["cron"]) for s in on["schedule"]), name)
            self.assertIn("workflow_dispatch", on, name)
            self.assertNotIn("pull_request", on, name)
            self.assertNotIn("pull_request_target", on, name)
            self.assertNotIn("push", on, name)

    def test_the_amber_runs_come_after_the_watches(self) -> None:
        def minutes(name: str) -> int:
            minute, hour = triggers(self.documents[name])["schedule"][0]["cron"].split()[:2]
            return int(hour) * 60 + int(minute)
        self.assertGreaterEqual(minutes("claude-code-watch-adapted.yml") - minutes("claude-code-watch.yml"), 150)
        self.assertGreaterEqual(minutes("codex-watch-adapted.yml") - minutes("codex-watch.yml"), 150)

    def test_permissions_are_read_only_and_no_secret_is_named(self) -> None:
        for name, document in self.documents.items():
            self.assertEqual(document.get("permissions"), {"contents": "read"}, name)
            for job_name, job in document["jobs"].items():
                self.assertNotIn("permissions", job, "%s: %s widens the token" % (name, job_name))
            text = (WORKFLOWS / name).read_text(encoding="utf-8")
            self.assertNotRegex(text, r"\bsecrets\.[A-Za-z_]", name)
            self.assertNotIn("GITHUB_TOKEN", text, name)
            self.assertNotIn("github.token", text, name)

    def test_every_action_is_pinned_by_full_commit_sha_with_its_version(self) -> None:
        for name in self.documents:
            for number, line in enumerate((WORKFLOWS / name).read_text(encoding="utf-8").splitlines(), 1):
                match = USES_RE.match(line)
                if not match:
                    continue
                self.assertRegex(match.group(1), PINNED_RE, "%s:%d" % (name, number))
                self.assertRegex(match.group(2), VERSION_COMMENT_RE, "%s:%d names no version" % (name, number))

    def test_one_sha_per_action_across_the_workflows(self) -> None:
        seen: Dict[str, set] = {}
        for name in self.documents:
            for line in (WORKFLOWS / name).read_text(encoding="utf-8").splitlines():
                match = USES_RE.match(line)
                if match:
                    action, _, sha = match.group(1).partition("@")
                    repo = "/".join(action.split("/")[:2])
                    seen.setdefault(repo, set()).add(sha)
        for repo, shas in seen.items():
            self.assertEqual(len(shas), 1, "%s is pinned at %d commits" % (repo, len(shas)))

    def test_the_watches_install_nothing_paid_and_check_signatures_before_running(self) -> None:
        claude = (WORKFLOWS / "claude-code-watch.yml").read_text(encoding="utf-8")
        codex = (WORKFLOWS / "codex-watch.yml").read_text(encoding="utf-8")
        self.assertIn('leaf[subject.OU] = "Q6L2SF6YDW"', claude)
        self.assertIn('[ "$team" = "Q6L2SF6YDW" ]', claude)
        self.assertIn('leaf[subject.OU] = "2DC432GLL2"', codex)
        self.assertIn('[ "$team" = "2DC432GLL2" ]', codex)
        # Developer ID Application (Apple's designated form), not any certificate of the team.
        self.assertIn("certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]",
                      codex)
        self.assertIn("certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]",
                      claude)
        # That nothing runs before those checks pass is run, not read: CodexTier2StepTests and
        # ClaudeWatchStepTests. Anthropic's installer runs the `latest` binary first, so it is never used.
        for job_name, job in self.documents["claude-code-watch.yml"]["jobs"].items():
            for step in job.get("steps", []):
                self.assertNotIn("install.sh", str(step.get("run", "")), "%s: %s" % (job_name, step.get("name")))
        for text in (claude, codex):
            self.assertNotIn("--yes", text)
            self.assertNotIn("GLINT_LIVE_TESTS: \"1\"", text)
            self.assertNotIn("spike-codex-act.py --gate", text)
            self.assertNotIn("xattr -d", text)
            self.assertNotIn("xattr -c", text)
        self.assertIn('ANTHROPIC_API_KEY: ""', claude)
        self.assertIn('OPENAI_API_KEY: ""', codex)

    def test_every_job_that_watches_checks_out_the_release(self) -> None:
        for name, jobs in (("claude-code-watch.yml", ("watch", "docs")), ("codex-watch.yml", ("tier1", "tier2"))):
            for job_name in jobs:
                job = self.documents[name]["jobs"][job_name]
                checkouts = [s for s in job["steps"] if str(s.get("uses", "")).startswith("actions/checkout@")
                             and (s.get("with") or {}).get("path") == "release"]
                self.assertEqual(len(checkouts), 1, "%s: %s checks out no release" % (name, job_name))
                step = checkouts[0]
                self.assertEqual(step["with"].get("ref"), "${{ needs.plan.outputs.release }}", "%s: %s" % (name, job_name))
                self.assertEqual(step.get("if"), "needs.plan.outputs.release != ''", "%s: %s" % (name, job_name))
                self.assertIs(step["with"].get("persist-credentials"), False, "%s: %s" % (name, job_name))
                self.assertIn("plan", job["needs"] if isinstance(job["needs"], list) else [job["needs"]])

    def test_no_job_but_plan_leaves_the_token_in_git(self) -> None:
        # WATCH-6: the macOS jobs run the vendors' binaries as the runner's user,
        # who could read a persisted token. Only `plan` needs it (`git ls-remote origin`).
        for name in WATCHES:
            for job_name, job in self.documents[name]["jobs"].items():
                if job_name == "plan":
                    continue
                for step in job.get("steps", []):
                    if str(step.get("uses", "")).startswith("actions/checkout@"):
                        self.assertIs((step.get("with") or {}).get("persist-credentials"), False,
                                      "%s: %s: %s" % (name, job_name, step.get("name", "checkout")))

    def test_the_alerting_run_checks_out_the_release_and_the_second_never_alerts(self) -> None:
        for name in ("claude-code-watch.yml", "codex-watch.yml"):
            text = (WORKFLOWS / name).read_text(encoding="utf-8")
            self.assertIn("ref: ${{ needs.plan.outputs.release }}", text, name)
            self.assertIn("cli-watch.py release-ref", text, name)
            self.assertIn("--release \"$RELEASE\" --default-sha \"$GITHUB_SHA\"", text, name)
            # Only `record` fails the run, and it fails on the release's reds alone (cli-watch.py).
            self.assertIn("Red fails the run", text, name)

    def test_the_cache_keys_meet(self) -> None:
        for engine, red, amber in (("claude-code", "claude-code-watch.yml", "claude-code-watch-adapted.yml"),
                                   ("codex", "codex-watch.yml", "codex-watch-adapted.yml")):
            saved = [s["with"]["key"] for s in steps(self.documents[red])
                     if str(s.get("uses", "")).startswith("actions/cache/save@")]
            restored = [s["with"].get("restore-keys") for s in steps(self.documents[amber])
                        if str(s.get("uses", "")).startswith("actions/cache/restore@")]
            self.assertTrue(any(k.startswith("%s-watch-amber-" % engine) for k in saved), red)
            self.assertIn("%s-watch-amber-" % engine, restored, amber)
            state_saved = [k for k in saved if k.startswith("%s-watch-state-" % engine)]
            state_restored = [s["with"].get("restore-keys") for s in steps(self.documents[red])
                              if str(s.get("uses", "")).startswith("actions/cache/restore@")]
            self.assertTrue(state_saved, red)
            self.assertIn("%s-watch-state-" % engine, state_restored, red)

    def test_every_expression_names_a_job_it_needs_and_a_step_it_has(self) -> None:
        for name, document in self.documents.items():
            for job_name, job in document["jobs"].items():
                needs = job.get("needs") or []
                needs = [needs] if isinstance(needs, str) else needs
                ids = {step.get("id") for step in job.get("steps", []) if step.get("id")}
                text = json.dumps(job)
                for other in re.findall(r"needs\.([A-Za-z0-9_-]+)\.", text):
                    self.assertIn(other, needs, "%s: %s reads needs.%s" % (name, job_name, other))
                for step in re.findall(r"steps\.([A-Za-z0-9_-]+)\.", text):
                    self.assertIn(step, ids, "%s: %s reads steps.%s" % (name, job_name, step))
                for output, value in (job.get("outputs") or {}).items():
                    self.assertRegex(value, r"^\$\{\{ steps\.[a-z0-9_-]+\.outputs\.[a-z0-9_-]+ \}\}$",
                                     "%s: %s.outputs.%s" % (name, job_name, output))

    def test_every_run_block_is_valid_bash(self) -> None:
        bash = shutil.which("bash")
        self.assertIsNotNone(bash, "bash is needed to check the run blocks")
        for name, document in self.documents.items():
            for job_name, job in document["jobs"].items():
                for step in job.get("steps", []):
                    if "run" not in step:
                        continue
                    script = re.sub(r"\$\{\{[^}]*\}\}", "EXPRESSION", step["run"])
                    done = subprocess.run([bash, "-n"], input=script, capture_output=True, text=True, timeout=30)
                    self.assertEqual(done.returncode, 0, "%s: %s: %s: %s" % (name, job_name, step.get("name"),
                                                                               done.stderr.strip()))

    def test_every_script_a_workflow_runs_is_in_the_repository(self) -> None:
        for name in self.documents:
            text = (WORKFLOWS / name).read_text(encoding="utf-8")
            for path in sorted(set(re.findall(r"(?<![\w$/.-])(Tools/[A-Za-z0-9_.-]+\.(?:py|sh))", text))):
                self.assertTrue((REPO / path).is_file(), "%s runs %s, which is not there" % (name, path))

    def test_no_step_reads_an_exit_status_that_bash_e_would_never_reach(self) -> None:
        # Under `bash -e` a failing command ends the step before a `code=$?` on
        # the next line runs; `code=0; command || code=$?` keeps it (WATCH-2).
        for name, document in self.documents.items():
            for job_name, job in document["jobs"].items():
                for step in job.get("steps", []):
                    for line in str(step.get("run", "")).splitlines():
                        self.assertNotRegex(line, r"^\s*[A-Za-z_]+=\$\?\s*$",
                                            "%s: %s: %s" % (name, job_name, step.get("name")))


_DOCUMENTS: Dict[str, Any] = {}


def documents() -> Dict[str, Any]:
    if not _DOCUMENTS:
        _DOCUMENTS.update({path.name: parse_yaml(path) for path in sorted(WORKFLOWS.glob("*.yml"))})
    return _DOCUMENTS


@NEEDS_WORKFLOWS
class StepTestCase(unittest.TestCase):
    cli: Any = None

    @classmethod
    def setUpClass(cls) -> None:
        cls.cli = load_cli_watch()

    def step(self, workflow: str, job: str, name: str) -> StepRun:
        run = StepRun(self, documents()[workflow], job, name)
        self.addCleanup(run.close)
        return run

    def plan(self, engine: str, served: Dict[str, List[str]], release: str = "v1.0.0") -> Dict[str, Any]:
        return self.cli.plan(engine, served, release, SHA, self.cli.load_state(None))


class RecordAndTellStepTests(StepTestCase):
    """The steps whose script exits non-zero on purpose: `record` 1 on a red
    day, `tell` 3 when it told something. Under GitHub's `bash -e` that exit
    must not end the step before what was accepted and told is kept (WATCH-2)."""

    @staticmethod
    def part(verdict: str) -> Dict[str, Any]:
        return {"verdict": verdict, "headline": "a %s headline" % verdict}

    def assert_a_red_day_is_recorded(self, run: StepRun, done: subprocess.CompletedProcess, kept: str) -> None:
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(run.outputs().get("code"), "1", "the red is passed on, for 'Red fails the run'")
        state = json.loads((run.workspace / ".watch-state" / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(state["watched"], {kept: "green"}, "the pair accepted on a red day is remembered")
        self.assertTrue(run.step_summary.read_text(encoding="utf-8").startswith("Stopped: "))
        self.assertTrue((run.workspace / ".watch-amber" / "amber.json").is_file())

    def test_the_codex_record_keeps_a_red_day(self) -> None:
        run = self.step("codex-watch.yml", "record", "Record")
        plan = self.plan("codex", {"0.998.0": ["newest tag", "Homebrew"]})
        tier1 = {"codex-0.998.0-release": {"tier1": self.part("green")}, "codex-0.998.0-default": {"tier1": self.part("green")}}
        tier2 = {"codex-0.998.0-default": {"tier2": self.part("green")}}
        done = run.run(PLAN=json.dumps(plan), TIER1=json.dumps(tier1), TIER2=json.dumps(tier2))
        self.assert_a_red_day_is_recorded(run, done, "codex 0.998.0 @ default-0123456789ab")

    def test_the_claude_record_keeps_a_red_day(self) -> None:
        run = self.step("claude-code-watch.yml", "record", "Record")
        plan = self.plan("claude", {"2.1.331": ["latest"]})
        bundle = {"claude-2.1.331-default": {"watch": self.part("green")}}
        done = run.run(PLAN=json.dumps(plan), BUNDLE=json.dumps(bundle), DOCS="")
        self.assert_a_red_day_is_recorded(run, done, "claude 2.1.331 @ default-0123456789ab")

    def test_each_record_carries_a_finding_not_told_yet_into_its_bundle(self) -> None:
        # WATCH-3: the run that found it accepted its pair, so today's run, with
        # nothing new, is the only one that can keep it for "Glint adapted".
        for workflow, engine, env in (("codex-watch.yml", "codex", {"TIER1": "", "TIER2": ""}),
                                      ("claude-code-watch.yml", "claude", {"BUNDLE": "", "DOCS": ""})):
            with self.subTest(workflow=workflow):
                run = self.step(workflow, "record", "Record")
                untold, told = "%s 0.172.0 @ v1.0.0" % engine, "%s 0.171.0 @ v1.0.0" % engine
                run.write(run.workspace / ".watch-amber" / "amber.json", json.dumps({"engine": engine, "items": [
                    {"tellKey": key, "headline": key, "lines": [key], "reports": []} for key in (untold, told)]}))
                run.write(run.workspace / ".watch-told" / "state.json",
                          json.dumps({"format": 1, "watched": {}, "told": [told]}))
                done = run.run(PLAN=json.dumps(self.plan(engine, {})), **env)
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertEqual(run.outputs().get("code"), "0")
                kept = json.loads((run.workspace / ".watch-amber" / "amber.json").read_text(encoding="utf-8"))
                self.assertEqual([i["tellKey"] for i in kept["items"]], [untold])

    def test_each_record_job_restores_the_last_bundle_and_what_was_told_where_they_were_saved(self) -> None:
        # actions/cache matches an entry only under the path it was saved with.
        for engine, red, amber in (("claude-code", "claude-code-watch.yml", "claude-code-watch-adapted.yml"),
                                   ("codex", "codex-watch.yml", "codex-watch-adapted.yml")):
            job = documents()[red]["jobs"]["record"]
            names = [s.get("name") for s in job["steps"]]
            restored = {s["with"].get("restore-keys"): (s["with"].get("path"), names.index(s.get("name")))
                        for s in job["steps"] if str(s.get("uses", "")).startswith("actions/cache/restore@")}
            saved = {s["with"]["key"].split("${{")[0]: s["with"]["path"] for doc in (documents()[red], documents()[amber])
                     for s in steps(doc) if str(s.get("uses", "")).startswith("actions/cache/save@")}
            for kind in ("amber", "told"):
                prefix = "%s-watch-%s-" % (engine, kind)
                self.assertIn(prefix, restored, "%s: record restores no %s" % (red, prefix))
                self.assertEqual(restored[prefix][0], saved[prefix], "%s: %s" % (red, prefix))
                self.assertLess(restored[prefix][1], names.index("Record"), red)

    def test_each_tell_keeps_what_it_told_and_a_second_dispatch_passes(self) -> None:
        for workflow in ("codex-watch-adapted.yml", "claude-code-watch-adapted.yml"):
            with self.subTest(workflow=workflow):
                run = self.step(workflow, "tell", "Tell")
                run.write(run.workspace / ".watch-amber" / "amber.json", json.dumps({"engine": "codex", "items": [
                    {"tellKey": "codex 0.998.0 @ v1.0.0", "headline": "Codex 0.998.0: Glint adapted - x",
                     "lines": ["Codex 0.998.0: Glint adapted - x"], "reports": []}]}))
                done = run.run()
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertEqual(run.outputs().get("told"), "true")
                told = json.loads((run.workspace / ".watch-told" / "state.json").read_text(encoding="utf-8"))
                self.assertEqual(told["told"], ["codex 0.998.0 @ v1.0.0"])
                self.assertTrue(run.step_summary.read_text(encoding="utf-8").startswith("Glint adapted: "))
                # The same bundle again, with what was told restored: nothing to tell, and the run passes.
                run.output.write_text("", encoding="utf-8")
                done = run.run()
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertEqual(run.outputs().get("told"), "false")


#: A package shaped like 0.172.0's (the owner's cask, listed 2026-11-29): Mach-O
#: files in bin/, and a JSON file in codex-resources/ that carries an exec bit.
CODEX_PACKAGE = {
    "bin/codex": (STAND_IN_BINARY, 0o755),
    "bin/codex-exec-server": (STAND_IN_BINARY, 0o755),
    "codex-package.json": ('{"layoutVersion": 1, "entrypoint": "bin/codex"}\n', 0o644),
    "codex-resources/voice/runtime.json": ('{"runtime": 1}\n', 0o755),
    "codex-resources/voice/NOTICE.md": ("Notices.\n", 0o644),
}


class CodexTier2StepTests(StepTestCase):
    """Tier 2's 'Watch each planned pair': nothing in a package runs unless
    every file in it passed, for every pair that names it (WATCH-1, PLAN 3.9
    part 5, the owner's O9)."""

    def tier2(self, files: Dict[str, Tuple[str, int]], links: Optional[Dict[str, str]] = None) -> StepRun:
        run = self.step("codex-watch.yml", "tier2", "Watch each planned pair")
        run.write(run.workspace / "Tools" / "codex-watch.sh", STAND_IN_CODEX_WATCH, 0o755)
        run.write(run.workspace / "Tools" / "codex-watch-source.py", "import sys\nsys.exit(0)\n")
        # A link to "OUTSIDE" points at a runnable stand-in outside the package.
        outside = run.write(run.root / "outside" / "codex", STAND_IN_BINARY, 0o755)
        with tarfile.open(str(run.served / "package.tar.gz"), "w:gz") as archive:
            for name, (text, mode) in files.items():
                data = text.encode("utf-8")
                info = tarfile.TarInfo(name)
                info.size, info.mode = len(data), mode
                archive.addfile(info, io.BytesIO(data))
            for name, target in (links or {}).items():
                info = tarfile.TarInfo(name)
                info.type, info.mode = tarfile.SYMTYPE, 0o755
                info.linkname = str(outside) if target == "OUTSIDE" else target
                archive.addfile(info)
        return run

    def watch_pairs(self, run: StepRun, codesign: str, team: str = "2DC432GLL2") -> subprocess.CompletedProcess:
        # Two pairs for one version, the release's first: the shape a release tag gives every version.
        plan = self.plan("codex", {"0.999.0": ["newest tag", "Homebrew"]})
        self.assertEqual([e["id"] for e in plan["entries"]], ["codex-0.999.0-release", "codex-0.999.0-default"])
        return run.run(PLAN=json.dumps(plan), STUB_CODESIGN=codesign, STUB_TEAM=team)

    def assert_nothing_ran(self, run: StepRun, done: subprocess.CompletedProcess) -> None:
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(run.executed(), [], "a file from a package that failed its check ran")
        self.assertEqual(run.handed_over(), [], "a package that failed its check went to the watch")
        self.assertEqual([v for v in run.verdicts() if v.endswith(".tier2.json")], [])
        self.assertEqual(done.stdout.count("::error::Codex 0.999.0 could not be downloaded or is not signed"), 2,
                         done.stdout)

    def test_a_signed_package_is_watched_for_both_pairs(self) -> None:
        # The control: the stand-ins can see a run, so a test below that sees none means something.
        run = self.tier2(CODEX_PACKAGE)
        done = self.watch_pairs(run, "pass")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertNotIn("::error::", done.stdout)
        handed = run.handed_over()
        self.assertEqual(len(handed), 2, handed)
        self.assertTrue(handed[0].endswith("codex-0.999.0-release.tier2.json"), handed)
        self.assertTrue(handed[1].endswith("codex-0.999.0-default.tier2.json"), handed)
        self.assertTrue(all("/package/bin/codex " in line for line in handed), handed)
        self.assertTrue(any("generate-json-schema" in line for line in run.executed()), run.executed())

    def test_a_package_that_fails_its_check_runs_for_neither_pair(self) -> None:
        for why, files, codesign in (("codesign refuses it", CODEX_PACKAGE, "fail"),
                                     ("another team signed it", CODEX_PACKAGE, "pass-as-another-team"),
                                     ("no Mach-O in it", dict(CODEX_PACKAGE, **{
                                         "bin/codex": ("#!/bin/sh\necho \"ran $0\" >> \"$MARKER\"\n", 0o755),
                                         "bin/codex-exec-server": ("text\n", 0o644)}), "pass")):
            with self.subTest(why=why):
                run = self.tier2(files)
                team = "A1B2C3D4E5" if codesign == "pass-as-another-team" else "2DC432GLL2"
                done = self.watch_pairs(run, "pass" if codesign == "pass-as-another-team" else codesign, team)
                self.assert_nothing_ran(run, done)

    def test_only_signed_mach_o_files_may_run_and_nothing_else_may_be_executable(self) -> None:
        # WATCH-7: every Mach-O signed, and nothing else in the package that could run.
        script = "#!/bin/sh\necho \"ran $0\" >> \"$MARKER\"\n"
        for why, extra in (("a script beside codex", {"bin/codex-code-mode-host": (script, 0o755)}),
                           ("a script with no exec bit", {"codex-resources/hook.sh": (script, 0o644)}),
                           ("an executable that is not a Mach-O", {"bin/codex-code-mode-host": ("echo hi\n", 0o755)}),
                           ("an executable JSON not named .json", {"bin/codex-code-mode-host": ('["x"]\n', 0o755)}),
                           ("an executable .json that is not JSON", {"codex-resources/voice/x.json": ("echo\n", 0o755)})):
            with self.subTest(why=why):
                run = self.tier2(dict(CODEX_PACKAGE, **extra))
                self.assert_nothing_ran(run, self.watch_pairs(run, "pass"))

    def test_no_symlink_in_the_package_is_followed(self) -> None:
        # `find -type f` skips a symlink and `file` follows one, so a linked
        # bin/codex was never checked itself (WATCH-7).
        for why, links in (("bin/codex links outside", {"bin/codex": "OUTSIDE"}),
                           ("a sibling links outside", {"bin/codex-code-mode-host": "OUTSIDE"}),
                           ("a link inside the package", {"bin/codex-alias": "codex"})):
            with self.subTest(why=why):
                files = {k: v for k, v in CODEX_PACKAGE.items() if k not in links}
                run = self.tier2(files, links)
                self.assert_nothing_ran(run, self.watch_pairs(run, "pass"))

    def test_the_team_must_have_signed_with_its_developer_id(self) -> None:
        # The team's Apple Development certificate satisfies a requirement that
        # names only the team; Developer ID Application's own marker does not (WATCH-7).
        run = self.tier2(CODEX_PACKAGE)
        self.assert_nothing_ran(run, self.watch_pairs(run, "apple-development"))


#: A Claude Code binary for the stand-ins: says so when anything runs it.
CLAUDE_BINARY = "#!/bin/sh\n# FAKE-MACHO\necho \"ran $0 $*\" >> \"$MARKER\"\nexit 0\n"


class ClaudeWatchStepTests(StepTestCase):
    """The Claude Code watch's 'Watch each planned pair': nothing of Anthropic's
    runs - not its installer, not the `latest` binary the installer runs, not
    the version watched - before that version's own file has matched its
    manifest and passed the Developer ID check (WATCH-4)."""

    def watch_step(self, checksum: Optional[str] = None) -> StepRun:
        import hashlib
        run = self.step("claude-code-watch.yml", "watch", "Watch each planned pair")
        run.write(run.workspace / "Tools" / "claude-code-watch.sh", STAND_IN_CLAUDE_WATCH, 0o755)
        run.write(run.served / "claude", CLAUDE_BINARY)
        digest = checksum or hashlib.sha256(CLAUDE_BINARY.encode("utf-8")).hexdigest()
        run.write(run.served / "manifest.json", json.dumps({"version": "2.1.331", "platforms": {
            "darwin-arm64": {"binary": "claude", "checksum": digest, "size": len(CLAUDE_BINARY)},
            "darwin-x64": {"binary": "claude", "checksum": "0" * 64, "size": 1}}}))
        run.write(run.served / "install.sh", STAND_IN_INSTALLER)
        return run

    def watch_pairs(self, run: StepRun, codesign: str, team: str = "Q6L2SF6YDW") -> subprocess.CompletedProcess:
        plan = self.plan("claude", {"2.1.331": ["latest"]})
        self.assertEqual([e["id"] for e in plan["entries"]], ["claude-2.1.331-release", "claude-2.1.331-default"])
        return run.run(PLAN=json.dumps(plan), STUB_CODESIGN=codesign, STUB_TEAM=team)

    def assert_nothing_ran(self, run: StepRun, done: subprocess.CompletedProcess) -> None:
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(run.executed(), [], "something of Anthropic's ran before its check passed")
        self.assertEqual(run.handed_over(), [])
        self.assertEqual(done.stdout.count("::error::Claude Code 2.1.331 could not be downloaded"), 2, done.stdout)

    def test_a_signed_version_is_watched_for_both_pairs_and_no_installer_runs(self) -> None:
        run = self.watch_step()
        done = self.watch_pairs(run, "pass")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertNotIn("::error::", done.stdout)
        self.assertEqual(len(run.handed_over()), 2, run.handed_over())
        self.assertEqual([line.split()[0] for line in run.executed()], ["ran", "ran"], run.executed())
        self.assertNotIn("install.sh", run.log.read_text(encoding="utf-8"))
        self.assertEqual(sorted(run.verdicts()), ["claude-2.1.331-default.watch.json", "claude-2.1.331-release.watch.json"])

    def test_nothing_runs_unless_the_version_matches_its_manifest_and_anthropic_signed_it(self) -> None:
        for why, checksum, codesign, team in (("codesign refuses it", None, "fail", "Q6L2SF6YDW"),
                                              ("another team signed it", None, "pass", "A1B2C3D4E5"),
                                              ("Anthropic's Apple Development certificate", None,
                                               "apple-development", "Q6L2SF6YDW"),
                                              ("it does not match its manifest", "f" * 64, "pass", "Q6L2SF6YDW")):
            with self.subTest(why=why):
                run = self.watch_step(checksum)
                self.assert_nothing_ran(run, self.watch_pairs(run, codesign, team))


if __name__ == "__main__":
    unittest.main()
