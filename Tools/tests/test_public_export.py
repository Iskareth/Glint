#!/usr/bin/env python3
"""Tools/public-export.py: the public tree is this tree without the withheld files, swept.

    python3 Tools/tests/test_public_export.py   (or: python3 -m unittest discover -s Tools/tests)

Offline. Each test builds a small git repository in a temporary folder, commits a copy of the
script into its Tools/ folder and runs that copy, so the repository it exports is the small one.
Git runs with no user or system configuration and only made-up addresses. The planted secrets and
the login name are put together at run time, so this file never holds anything the sweep would
find in the real export. A mutation run points GLINT_PUBLIC_EXPORT_UNDER_TEST at a mutated copy;
the repository's script is never edited for it.
"""

from __future__ import annotations

import getpass
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, Tuple, Union

REPO = Path(__file__).resolve().parent.parent.parent
SCRIPT = Path(os.environ.get("GLINT_PUBLIC_EXPORT_UNDER_TEST", str(REPO / "Tools" / "public-export.py")))
CONFIG_EMAIL = "someone@example.org"
AUTHOR_EMAIL = "author@example.net"
COMMITTER_EMAIL = "committer@example.com"
LOGIN = getpass.getuser()
WITHHELD = ("docs/HANDOFF.md", "docs/OWNER-CHECKS.md", "docs/BETA.md", "docs/RELEASING.md",
            "docs/handoff/", "docs/design-refs/", ".github/")
#: The tracked tree of every sandbox. The withheld files hold what the sweep refuses, to show
#: they are deleted before it runs; README.md and LICENSE name the login, which they may.
BASE: Dict[str, Union[str, bytes]] = {
    ".gitignore": "*.local.*\nauth.json\n.env\nbuild/\nTools/fixtures/*.jsonl\n",
    "README.md": "# Demo\n\nMade by %s.\n" % LOGIN.capitalize(),
    "LICENSE": "MIT License\n\nCopyright (c) 2026 %s\n" % LOGIN,
    "docs/PLAN.md": "The plan.\n",
    "docs/HANDOFF.md": "Write to %s, from /Users/%s/.\n" % (CONFIG_EMAIL, LOGIN),
    "docs/OWNER-CHECKS.md": "1. Check it, %s.\n" % LOGIN,
    "docs/BETA.md": "Beta.\n",
    "docs/RELEASING.md": "Releasing.\n",
    "docs/handoff/notes.md": "Notes for %s.\n" % LOGIN,
    "docs/design-refs/ref.png": b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR",
    ".github/workflows/ci.yml": "on: push\n",
    "Tools/fixtures/fake.jsonl": '{"type":"result"}\n',
    "build/keep.txt": "kept\n",
    "assets/icon.bin": b"\0\1\2 binary \0",
}
EXECUTABLE = "Tools/run.sh"
LINK = ("docs/plan-link.md", "PLAN.md")
FORCE_ADD = {"Tools/fixtures/fake.jsonl", "build/keep.txt"}
SECRETS = (
    ("an Anthropic API key", "sk-" + "ant-api03-" + "A1b2C3d4" * 6),
    ("an OpenAI API key", "sk-" + "proj-" + "Z9y8X7w6" * 6),
    ("a GitHub token", "gh" + "p_" + "A1b2C3d4E5f6" * 3),
    ("a GitHub token", "github" + "_pat_" + "11ABCDEFG0" + "_" + "x1Y2z3" * 5),
    ("an AWS access key", "AK" + "IA" + "IOSFODNN7EXAMPLE"),
    ("a Slack token", "xo" + "xb-" + "123456789012-abcdefABCDEF"),
    ("a private key", "-----BEGIN " + "OPENSSH PRIVATE KEY" + "-----\nb3BlbnNzaC1rZXktdjE\n-----END KEY-----"),
    ("a signed JWT", "ey" + "JhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9." + "ey" + "JzdWIiOiIxMjM0NTY3ODkwIn0."
     + "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
)


def git_env() -> Dict[str, str]:
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_AUTHOR_NAME="Author",
               GIT_AUTHOR_EMAIL=AUTHOR_EMAIL, GIT_COMMITTER_NAME="Committer", GIT_COMMITTER_EMAIL=COMMITTER_EMAIL)
    return env


def load_script():
    spec = importlib.util.spec_from_file_location("public_export", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)  # type: ignore[union-attr]
    return module


def snapshot(root: Path) -> Dict[str, Tuple[bytes, int]]:
    """Every file under root, .git included, with its bytes and mode."""
    found = {}
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            path = Path(dirpath) / name
            content = os.fsencode(os.readlink(path)) if path.is_symlink() else path.read_bytes()
            found[path.relative_to(root).as_posix()] = (content, path.lstat().st_mode)
    return found


class Sandbox:
    """A small repository holding BASE and a copy of the script, and an output folder beside it."""

    def __init__(self, test: unittest.TestCase) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="public-export-test-")).resolve()
        test.addCleanup(shutil.rmtree, self.tmp, True)
        self.repo = self.tmp / "repo"
        self.out = self.tmp / "out"
        self.env = git_env()
        self.git("init", "-q", "--template=", str(self.repo), cwd=self.tmp)
        self.git("config", "user.email", CONFIG_EMAIL)
        self.git("config", "user.name", "Someone")
        for rel, content in BASE.items():
            self.write(rel, content)
        self.write(EXECUTABLE, "#!/bin/sh\necho ok\n", executable=True)
        os.symlink(LINK[1], self.repo / LINK[0])
        shutil.copy2(SCRIPT, self.repo / "Tools" / "public-export.py")
        self.commit()

    def git(self, *args: str, cwd: Path = None) -> str:  # type: ignore[assignment]
        done = subprocess.run(["git", *args], cwd=str(cwd or self.repo), env=self.env, capture_output=True,
                              text=True, stdin=subprocess.DEVNULL, timeout=60)
        if done.returncode != 0:
            raise AssertionError("git %s: %s" % (" ".join(args), done.stderr))
        return done.stdout

    def write(self, rel: str, content: Union[str, bytes], executable: bool = False, root: Path = None) -> None:  # type: ignore[assignment]
        path = (root or self.repo) / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content.encode("utf-8") if isinstance(content, str) else content)
        if executable:
            path.chmod(0o755)

    def commit(self) -> None:
        self.git("add", "-A", "-f", ".")
        self.git("commit", "-q", "--no-gpg-sign", "--allow-empty", "-m", "tree")

    def plant(self, rel: str, content: Union[str, bytes]) -> None:
        self.write(rel, content)
        self.commit()

    def prepare_out(self) -> None:
        """A previous export: a .git folder with something in it, and files the export replaces."""
        self.git("init", "-q", "--template=", str(self.out), cwd=self.tmp)
        self.write(".git/sentinel", "kept\n", root=self.out)
        self.write("stale.txt", "old\n", root=self.out)
        self.write("docs/PLAN.md", "An old plan.\n", root=self.out)

    def run(self, *args: str, script: Path = None) -> subprocess.CompletedProcess:  # type: ignore[assignment]
        return subprocess.run([sys.executable, str(script or self.repo / "Tools" / "public-export.py"), *args],
                              cwd=str(self.tmp), env=self.env, capture_output=True, text=True,
                              stdin=subprocess.DEVNULL, timeout=300)

    def export(self) -> subprocess.CompletedProcess:
        return self.run("--ref", "HEAD", "--out", str(self.out))


def force_added(stdout: str) -> set:
    return {line[len("force-add: "):] for line in stdout.splitlines() if line.startswith("force-add: ")}


class ExportTests(unittest.TestCase):
    def test_the_withheld_paths_are_left_out_and_the_rest_is_exported_unchanged(self) -> None:
        box = Sandbox(self)
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("the sweep found nothing", done.stdout)
        for entry in WITHHELD:
            self.assertFalse(os.path.lexists(box.out / entry.rstrip("/")), entry)
        tracked = set(box.git("ls-files").split())
        kept = {rel for rel in tracked if not any(rel == w or rel.startswith(w) for w in WITHHELD)}
        self.assertEqual(set(snapshot(box.out)), kept)
        for rel in kept - {LINK[0]}:
            self.assertEqual((box.out / rel).read_bytes(), (box.repo / rel).read_bytes(), rel)
        self.assertEqual(os.readlink(box.out / LINK[0]), LINK[1])
        self.assertTrue(os.access(box.out / EXECUTABLE, os.X_OK))
        self.assertFalse(os.access(box.out / "docs/PLAN.md", os.X_OK))

    def test_dir_git_is_kept_and_everything_else_is_replaced(self) -> None:
        box = Sandbox(self)
        box.prepare_out()
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((box.out / ".git" / "sentinel").read_text(), "kept\n")
        self.assertTrue((box.out / ".git" / "HEAD").is_file())
        self.assertFalse((box.out / "stale.txt").exists())
        self.assertEqual((box.out / "docs" / "PLAN.md").read_text(), "The plan.\n")

    def test_an_empty_dir_is_filled(self) -> None:
        box = Sandbox(self)
        box.out.mkdir()
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertTrue((box.out / "README.md").is_file())

    def test_a_dir_with_files_and_no_git_is_refused_and_left_alone(self) -> None:
        box = Sandbox(self)
        box.write("mine.txt", "mine\n", root=box.out)
        before = snapshot(box.out)
        done = box.export()
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("not a previous export", done.stdout)
        self.assertEqual(snapshot(box.out), before)

    def test_the_repository_and_folders_inside_or_above_it_are_refused(self) -> None:
        box = Sandbox(self)
        before = snapshot(box.repo)
        for out in (box.repo, box.repo / "docs", box.repo / "new", box.tmp):
            with self.subTest(out=out.name):
                done = box.run("--ref", "HEAD", "--out", str(out))
                self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
                self.assertIn("this repository", done.stdout)
        self.assertEqual(snapshot(box.repo), before)
        self.assertFalse((box.repo / "new").exists())

    def test_the_home_folder_is_refused_even_with_a_git_folder(self) -> None:
        box = Sandbox(self)
        home = box.tmp / "home"
        box.git("init", "-q", "--template=", str(home), cwd=box.tmp)
        box.write("Documents/mine.txt", "mine\n", root=home)
        before = snapshot(home)
        box.env["HOME"] = str(home)
        done = box.run("--ref", "HEAD", "--out", str(home))
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("the home folder", done.stdout)
        self.assertEqual(snapshot(home), before)

    def test_a_dir_whose_git_holds_this_history_is_refused(self) -> None:
        box = Sandbox(self)
        box.git("clone", "-q", str(box.repo), str(box.out), cwd=box.tmp)
        before = snapshot(box.out)
        done = box.export()
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("history", done.stdout)
        self.assertEqual(snapshot(box.out), before)

    def test_the_force_add_lines_are_what_git_add_would_skip(self) -> None:
        box = Sandbox(self)
        box.prepare_out()
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(force_added(done.stdout), FORCE_ADD)
        would_add = {line.split("'", 2)[1] for line in box.git("add", "-A", "--dry-run", cwd=box.out).splitlines()}
        exported = set(snapshot(box.out)) - {rel for rel in snapshot(box.out) if rel.startswith(".git/")}
        self.assertEqual(would_add | FORCE_ADD, exported)
        self.assertFalse(would_add & FORCE_ADD)

    def test_a_file_git_archive_would_change_is_refused(self) -> None:
        cases = (
            (".gitattributes", "docs/PLAN.md export-ignore\n", "export-ignore"),
            (".gitattributes", "docs/PLAN.md export-subst\n", "differs from its blob"),
        )
        for rel, attributes, expected in cases:
            with self.subTest(attributes=attributes.strip()):
                box = Sandbox(self)
                box.write("docs/PLAN.md", "The plan at $Format:%H$.\n")
                box.plant(rel, attributes)
                done = box.export()
                self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
                self.assertIn(expected, done.stdout)
                self.assertFalse(box.out.exists())


class SweepTests(unittest.TestCase):
    def assert_refused(self, box: Sandbox, rule: str, rel: str, hidden: str = "") -> subprocess.CompletedProcess:
        box.prepare_out()
        before = snapshot(box.out)
        done = box.export()
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("  %s: %s" % (rel, rule), done.stdout)
        self.assertIn("nothing was written", done.stdout)
        self.assertEqual(snapshot(box.out), before)
        if hidden:
            self.assertNotIn(hidden.lower(), (done.stdout + done.stderr).lower())
        return done

    def test_the_committer_email_is_refused_in_any_case_and_never_printed(self) -> None:
        for email in (CONFIG_EMAIL, AUTHOR_EMAIL, COMMITTER_EMAIL):
            with self.subTest(email=email):
                box = Sandbox(self)
                box.plant("docs/notes.md", "Line one.\nWrite to %s.\n" % email.upper())
                done = self.assert_refused(box, "the committer's email address", "docs/notes.md", hidden=email)
                self.assertIn("line 2", done.stdout)

    def test_a_file_named_after_the_email_is_refused_and_its_name_hidden(self) -> None:
        box = Sandbox(self)
        box.plant("docs/%s.md" % AUTHOR_EMAIL.upper(), "Notes.\n")
        self.assert_refused(box, "the committer's email address", "docs/<the committer's email address>.md",
                            hidden=AUTHOR_EMAIL)

    def test_an_email_in_a_binary_file_is_refused(self) -> None:
        box = Sandbox(self)
        box.plant("assets/meta.bin", b"\0\0\xffEXIF" + CONFIG_EMAIL.encode() + b"\0")
        done = self.assert_refused(box, "the committer's email address", "assets/meta.bin", hidden=CONFIG_EMAIL)
        self.assertIn("a binary file", done.stdout)

    def test_a_home_folder_of_the_login_is_refused(self) -> None:
        for path in ("/Users/%s/Documents" % LOGIN, "C:\\Users\\%s\\AppData" % LOGIN.upper(),
                     '{"cwd": "C:\\\\Users\\\\%s"}' % LOGIN, "/users/%s." % LOGIN):
            with self.subTest(path=path):
                box = Sandbox(self)
                box.plant("docs/notes.md", "Ran in %s\n" % path)
                self.assert_refused(box, "a home folder of the login", "docs/notes.md")

    def test_the_login_as_a_word_is_refused_outside_the_licence_and_readme(self) -> None:
        for rel, content in (("docs/notes.md", "Thanks, %s.\n" % LOGIN.capitalize()),
                             ("docs/README.md", "By %s\n" % LOGIN),
                             ("docs/%s-notes.md" % LOGIN, "Notes.\n")):
            with self.subTest(rel=rel):
                box = Sandbox(self)
                box.plant(rel, content)
                self.assert_refused(box, "the login name as a word", rel)

    def test_the_login_inside_a_longer_word_is_not_a_finding(self) -> None:
        box = Sandbox(self)
        box.plant("docs/notes.md", "%sKnown, un%s, %s_x, %s9.\n" % (LOGIN.capitalize(), LOGIN, LOGIN, LOGIN))
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)

    def test_a_link_to_a_home_folder_is_refused_and_never_followed(self) -> None:
        box = Sandbox(self)
        os.symlink("/Users/%s/Documents/notes.md" % LOGIN, box.repo / "docs" / "notes.md")
        box.commit()
        done = self.assert_refused(box, "a home folder of the login", "docs/notes.md")
        self.assertIn("line 1", done.stdout)

    def test_each_secret_shape_is_refused_and_never_printed(self) -> None:
        for label, secret in SECRETS:
            with self.subTest(label=label, start=secret[:6]):
                box = Sandbox(self)
                box.plant("Sources/Config.swift", 'let key = "%s"\n' % secret)
                self.assert_refused(box, label, "Sources/Config.swift", hidden=secret)

    def test_a_placeholder_short_of_a_real_key_is_not_a_finding(self) -> None:
        box = Sandbox(self)
        box.plant("docs/notes.md", "Keys look like sk-ant-api03-... or ghp_xxxx; AKIA123; xoxb-1; "
                  "request=eyJhbGciOiJub25lIn0.eyJyZWRpcmVjdF91cmkiOiJodHRwczovL2V2aWwuZXhhbXBsZSJ9.\n")
        done = box.export()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)

    def test_a_capture_or_secret_file_is_refused(self) -> None:
        for rel in ("Tools/fixtures/claude-run.local.jsonl", "notes.LOCAL.txt", "config/auth.json", ".env"):
            with self.subTest(rel=rel):
                box = Sandbox(self)
                box.plant(rel, "{}\n")
                done = box.export()
                self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
                self.assertIn("  %s: a capture or secret file" % rel, done.stdout)
                self.assertFalse(box.out.exists(), "a refusal created DIR")

    def test_a_withheld_path_in_a_checked_tree_is_refused(self) -> None:
        for entry in WITHHELD + ("docs/Handoff/",):
            with self.subTest(entry=entry):
                box = Sandbox(self)
                tree = box.tmp / "tree"
                box.write("README.md", "Hello.\n", root=tree)
                box.write(entry + "x.md" if entry.endswith("/") else entry, "Benign.\n", root=tree)
                done = box.run("--check", str(tree))
                self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
                self.assertIn(": a withheld path", done.stdout)

    def test_a_withheld_path_is_found_in_any_case_on_any_disk(self) -> None:
        # On a case-insensitive disk the file check finds docs/Handoff/ too; on Linux only this one does.
        module = load_script()
        with tempfile.TemporaryDirectory() as empty:
            found = module.withheld_present(Path(empty), ["docs/Handoff/x.md", "Docs/HANDOFF.MD", ".GitHub/ci.yml",
                                                          "docs/PLAN.md", "docs/handoffs.md"])
        self.assertEqual({rel for rel, _rule, _where in found}, {"docs/Handoff/x.md", "Docs/HANDOFF.MD", ".GitHub/ci.yml"})

    def test_a_file_over_20_mb_is_refused(self) -> None:
        box = Sandbox(self)
        tree = box.tmp / "tree"
        box.write("README.md", "Hello.\n", root=tree)
        with (tree / "big.bin").open("wb") as handle:
            handle.truncate(20 * 1024 * 1024 + 1)
        done = box.run("--check", str(tree))
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("  big.bin: a file over 20 MB", done.stdout)

    def test_check_skips_dir_git_and_lists_what_to_force_add(self) -> None:
        box = Sandbox(self)
        self.assertEqual(box.export().returncode, 0)
        box.write(".git/notes", "Write to %s.\n" % CONFIG_EMAIL, root=box.out)
        before = snapshot(box.out)
        done = box.run("--check", str(box.out))
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("is clean", done.stdout)
        self.assertEqual(force_added(done.stdout), FORCE_ADD)
        self.assertEqual(snapshot(box.out), before)


class ExitCodeTests(unittest.TestCase):
    def test_usage_is_2(self) -> None:
        box = Sandbox(self)
        for args in ((), ("--out", str(box.out)), ("--out", str(box.out), "--check", str(box.out)),
                     ("--ref", "HEAD")):
            with self.subTest(args=args):
                self.assertEqual(box.run(*args).returncode, 2)
        self.assertFalse(box.out.exists())

    def test_git_failing_is_3(self) -> None:
        box = Sandbox(self)
        done = box.run("--ref", "no-such-ref", "--out", str(box.out))
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        self.assertIn("no commit named no-such-ref", done.stderr)
        loose = box.tmp / "loose"
        loose.mkdir()
        shutil.copy2(SCRIPT, loose / "public-export.py")
        self.assertEqual(box.run("--check", str(loose), script=loose / "public-export.py").returncode, 3)
        self.assertFalse(box.out.exists())


class GitignoreTests(unittest.TestCase):
    """CAPTURE_PATTERNS is what this repository's .gitignore keeps out as a capture or a secret."""

    def setUp(self) -> None:
        self.module = load_script()
        self.lines = [line.strip() for line in (REPO / ".gitignore").read_text(encoding="utf-8").splitlines()]

    def test_every_capture_pattern_is_a_line_of_the_gitignore(self) -> None:
        for pattern in self.module.CAPTURE_PATTERNS:
            self.assertIn(pattern, self.lines)

    def test_every_pattern_of_the_secrets_section_is_a_capture_pattern(self) -> None:
        start = next(i for i, line in enumerate(self.lines) if line.startswith("# Secrets and provider state"))
        section = []
        for line in self.lines[start + 2:]:
            if line.startswith("# ---"):
                break
            if line and not line.startswith("#"):
                section.append(line)
        self.assertTrue(section)
        self.assertEqual(sorted(set(section) - set(self.module.CAPTURE_PATTERNS)), [])
        self.assertIn("*.local.*", self.module.CAPTURE_PATTERNS)

    def test_the_withheld_list_is_the_owners(self) -> None:
        self.assertEqual(self.module.WITHHELD, WITHHELD)


if __name__ == "__main__":
    unittest.main()
