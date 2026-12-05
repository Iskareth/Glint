#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The public tree: this repository at a commit, without its private working files.

WHAT THIS IS
    Glint's public repository is one fresh commit of this tree, with none of
    its private history. This script makes that tree and checks it. It never
    commits, pushes or reaches the network: agents never commit or push the
    public repository, and the owner says yes before any push.

      public-export.py --ref REF --out DIR       export REF into DIR
      public-export.py --check DIR [--ref REF]   sweep a tree already there

    The export is `git archive REF` of the repository this script lives in,
    unpacked into a fresh temporary folder, with WITHHELD deleted; nothing else
    is changed. It is refused when git archive changed a file on the way (an
    export-ignore or export-subst attribute, a line-ending filter: every file
    is checked against REF's blob), when a capture or a secret file is in it
    (CAPTURE_PATTERNS, which .gitignore keeps out for that reason), or when the
    sweep finds anything. Only when all of that passes is everything in DIR
    except DIR/.git replaced with the export. DIR may be missing, empty, or a
    folder with a .git folder, as a previous export is; its .git is never
    touched. Any other DIR is refused, as are this repository, a folder inside
    it or above it, the home folder, and a DIR whose .git holds REF.

    The sweep fails closed and never prints what it matched:
      a. the committer's email address (`git config user.email`, REF's author
         and committer) in any file, text or binary, in any case
      b. a home folder of the current login: /Users/<login>, C:\\Users\\<login>
      c. the login name as a whole word, in text files other than LICENSE and
         README.md (binary files are left to a and b)
      d. secret shapes: Anthropic, OpenAI, GitHub, AWS and Slack keys, a
         private key block, a signed JWT
      e. a withheld path
      f. a file over 20 MB
    File and link names are swept as well as contents; a link is never
    followed.

    The export's files that its own .gitignore ignores are printed as
    `force-add: PATH` lines. They are tracked here (the scrubbed fixtures in
    Tools/fixtures/, for one), so the public commit adds them with
    `git add -f`. Git decides which, through `git check-ignore` in a scratch
    repository with no user configuration.

EXIT CODES
    0  done: the export was written, or the tree is clean
    1  refused by the sweep or a rule; nothing was written to DIR
    2  usage
    3  git failed
"""

from __future__ import annotations

import argparse
import fnmatch
import getpass
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple

if sys.version_info < (3, 9):  # pragma: no cover
    sys.stderr.write("public-export: needs Python 3.9 or newer\n")
    raise SystemExit(2)

PROG = "public-export"
EXIT_OK, EXIT_REFUSED, EXIT_USAGE, EXIT_GIT = 0, 1, 2, 3

#: The private working files, never exported. A path ending in "/" is a whole folder.
WITHHELD = (
    "docs/HANDOFF.md",
    "docs/OWNER-CHECKS.md",
    "docs/BETA.md",
    "docs/RELEASING.md",
    "docs/handoff/",
    "docs/design-refs/",
    ".github/",
)
#: What .gitignore keeps out as a live capture (`*.local.*`) or a secret (its "Secrets and provider
#: state" section). An exported file matching one is refused. A pattern ending in "/" names a folder
#: anywhere in a path; the others match a file's name, in any case. Held to .gitignore by
#: Tools/tests/test_public_export.py.
CAPTURE_PATTERNS = (
    "*.local.*",
    "auth.json",
    "codex-home/",
    ".env",
    ".env.*",
    "*.p12",
    "*.mobileprovision",
    "*.provisionprofile",
    "*.p8",
    "*.keychain",
    "*.keychain-db",
    "sparkle-private-key*",
    "*.sparkle-key",
)
#: The files that may name the login: the licence's copyright line and the README's maker section.
LOGIN_ALLOWED = ("LICENSE", "README.md")
MAX_BYTES = 20 * 1024 * 1024
SECRET_SHAPES = (
    ("an Anthropic API key", re.compile(rb"sk-ant-[A-Za-z0-9_-]{20,}")),
    ("an OpenAI API key", re.compile(rb"(?<![A-Za-z0-9_-])sk-(?!ant-)(?:proj-|svcacct-|admin-)?[A-Za-z0-9_-]{20,}")),
    ("a GitHub token", re.compile(rb"(?<![A-Za-z0-9_])(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,})")),
    ("an AWS access key", re.compile(rb"(?<![A-Za-z0-9])(?:AKIA|ASIA)[0-9A-Z]{16}(?![A-Za-z0-9])")),
    ("a Slack token", re.compile(rb"(?<![A-Za-z0-9])xox[abposr]-[A-Za-z0-9-]{10,}")),
    ("a private key", re.compile(rb"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----")),
    ("a signed JWT", re.compile(rb"(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{15,}\.eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{20,}")),
)
EMAIL_RULE = "the committer's email address"
#: Where a git command learns which repository to use; never inherited.
GIT_LOCATION_VARS = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
                     "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_PREFIX", "GIT_NAMESPACE")

#: (path, rule, where): where is "line N", "its name", "a binary file" or "present".
Finding = Tuple[str, str, str]
#: The addresses being looked for, hidden in everything printed: a file may be named after one.
HIDDEN: List[str] = []


class GitFailed(Exception):
    pass


class Refused(Exception):
    pass


def hide(text: str) -> str:
    for email in HIDDEN:
        text = re.sub(re.escape(email), "<%s>" % EMAIL_RULE, text, flags=re.IGNORECASE)
    return text


def show(text: str) -> None:
    print(hide(text))


def say(message: str) -> None:
    sys.stderr.write(hide("%s: %s\n" % (PROG, message)))


# --- git ------------------------------------------------------------------------------------------

def repo_env() -> Dict[str, str]:
    env = dict(os.environ)
    for name in GIT_LOCATION_VARS:
        env.pop(name, None)
    return env


def scratch_env() -> Dict[str, str]:
    """No user, system or location configuration: only the tree's own .gitignore files count."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    env["GIT_CONFIG_GLOBAL"] = os.devnull
    return env


def git(args: Sequence[str], cwd: Optional[Path] = None, env: Optional[Dict[str, str]] = None,
        ok: Tuple[int, ...] = (0,), stdin: Optional[bytes] = None) -> subprocess.CompletedProcess:
    try:
        done = subprocess.run(["git", *args], cwd=str(cwd) if cwd else None, env=env or repo_env(),
                              input=stdin if stdin is not None else b"", capture_output=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired) as error:
        raise GitFailed("git %s: %s" % (args[0], error)) from None
    if done.returncode not in ok:
        last = done.stderr.decode("utf-8", "replace").strip().splitlines()
        raise GitFailed("git %s exited %d%s" % (args[0], done.returncode, ": " + last[-1] if last else ""))
    return done


def git_text(args: Sequence[str], cwd: Path) -> str:
    return git(args, cwd=cwd).stdout.decode("utf-8", "surrogateescape").strip()


def committer_emails(repo: Path, sha: str) -> List[str]:
    found = git(["config", "user.email"], cwd=repo, ok=(0, 1)).stdout.decode("utf-8", "replace").split()
    found += git_text(["log", "-1", "--format=%ae%n%ce", sha], cwd=repo).split()
    emails = sorted({email.lower() for email in found if "@" in email})
    HIDDEN[:] = emails
    return emails


# --- the tree -------------------------------------------------------------------------------------

def tree_entries(root: Path, skip_git: bool) -> List[str]:
    """Every file and link under root, relative and with "/", links never followed."""
    entries = []
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        here = Path(dirpath)
        if skip_git and here == root:
            dirnames[:] = [name for name in dirnames if name != ".git"]
            filenames = [name for name in filenames if name != ".git"]
        for name in dirnames:
            if (here / name).is_symlink():
                entries.append((here / name).relative_to(root).as_posix())
        for name in filenames:
            entries.append((here / name).relative_to(root).as_posix())
    return sorted(entries)


def blob_id(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    if path.is_symlink():
        target = os.fsencode(os.readlink(path))
        digest.update(b"blob %d\0" % len(target) + target)
        return digest.hexdigest()
    digest.update(b"blob %d\0" % path.stat().st_size)
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def unchanged_by_archive(repo: Path, sha: str, root: Path) -> List[str]:
    """What git archive changed: each file must be REF's blob, with its mode and nothing more."""
    algorithm = git_text(["rev-parse", "--show-object-format"], cwd=repo) or "sha1"
    listing = git(["ls-tree", "-r", "-z", "--full-tree", sha], cwd=repo).stdout
    expected: Dict[str, Tuple[str, str]] = {}
    for line in listing.split(b"\0"):
        if line:
            meta, name = line.split(b"\t", 1)
            mode, _kind, obj = meta.decode().split(" ")
            expected[os.fsdecode(name)] = (mode, obj)
    problems = []
    present = set(tree_entries(root, skip_git=False))
    for rel in sorted(present - set(expected)):
        problems.append("%s is in the archive and not in %s" % (rel, sha[:8]))
    for rel, (mode, obj) in sorted(expected.items()):
        path = root / rel
        if mode == "160000":
            problems.append("%s is a submodule, which git archive leaves empty" % rel)
        elif rel not in present:
            problems.append("%s is in %s and not in the archive (export-ignore?)" % (rel, sha[:8]))
        elif (mode == "120000") != path.is_symlink():
            problems.append("%s changed between a file and a link" % rel)
        elif blob_id(path, algorithm) != obj:
            problems.append("%s differs from its blob (export-subst or a line-ending filter?)" % rel)
        elif mode != "120000" and (mode == "100755") != bool(path.stat().st_mode & 0o100):
            problems.append("%s lost or gained its executable bit" % rel)
    return problems


def archive_into(repo: Path, sha: str, scratch: Path) -> Path:
    tar_path = scratch / "export.tar"
    git(["archive", "--format=tar", "-o", str(tar_path), sha], cwd=repo)
    root = scratch / "tree"
    root.mkdir()
    with tarfile.open(tar_path) as archive:
        if hasattr(tarfile, "tar_filter"):
            archive.extractall(root, filter="tar")
        else:  # pragma: no cover - Python before the extraction filters
            archive.extractall(root)
    tar_path.unlink()
    return root


def remove_withheld(root: Path) -> List[str]:
    removed = []
    for entry in WITHHELD:
        target = root / entry.rstrip("/")
        if target.is_dir() and not target.is_symlink():
            shutil.rmtree(target)
            removed.append(entry)
        elif os.path.lexists(target):
            target.unlink()
            removed.append(entry)
    return removed


def force_add(root: Path, entries: Sequence[str], scratch: Path) -> List[str]:
    """The entries the tree's own .gitignore files ignore, as git itself decides."""
    probe = scratch / "probe"
    git(["init", "-q", "--template=", str(probe)], env=scratch_env())
    done = git(["--git-dir", str(probe / ".git"), "--work-tree", str(root), "-c", "core.excludesFile=" + os.devnull,
                "check-ignore", "--stdin", "-z", "--no-index"], cwd=root, env=scratch_env(), ok=(0, 1),
               stdin=b"".join(os.fsencode(rel) + b"\0" for rel in entries))
    return sorted(os.fsdecode(name) for name in done.stdout.split(b"\0") if name)


# --- the sweep ------------------------------------------------------------------------------------

def withheld_present(root: Path, entries: Sequence[str]) -> List[Finding]:
    found = [(entry, "a withheld path", "present") for entry in WITHHELD
             if os.path.lexists(root / entry.rstrip("/"))]
    for rel in entries:
        lowered = rel.lower()
        for entry in WITHHELD:
            withheld = entry.lower()
            if lowered == withheld.rstrip("/") or (withheld.endswith("/") and lowered.startswith(withheld)):
                found.append((rel, "a withheld path", "present"))
    return found


def capture_files(entries: Sequence[str]) -> List[Finding]:
    found = []
    for rel in entries:
        parts = rel.lower().split("/")
        for pattern in CAPTURE_PATTERNS:
            if pattern.endswith("/"):
                hit = any(fnmatch.fnmatchcase(part, pattern[:-1].lower()) for part in parts)
            else:
                hit = fnmatch.fnmatchcase(parts[-1], pattern.lower())
            if hit:
                found.append((rel, "a capture or secret file (.gitignore: %s)" % pattern, "present"))
    return found


def too_large(rel: str, size: int) -> List[Finding]:
    return [(rel, "a file over %d MB" % (MAX_BYTES // (1024 * 1024)), "%.1f MB" % (size / 1048576))] \
        if size > MAX_BYTES else []


def line_of(data: bytes, offset: int) -> int:
    return data.count(b"\n", 0, offset) + 1


def where(data: bytes, offset: int, place: str) -> str:
    return place if place != "text" else "line %d" % line_of(data, offset)


def email_hits(rel: str, data: bytes, emails: Sequence[str], place: str) -> List[Finding]:
    lowered = data.lower()
    found = []
    for email in emails:
        at = lowered.find(email.encode("utf-8"))
        while at >= 0:
            found.append((rel, EMAIL_RULE, where(data, at, place)))
            at = lowered.find(email.encode("utf-8"), at + 1)
    return found


def home_hits(rel: str, data: bytes, home: "re.Pattern[bytes]", place: str) -> List[Finding]:
    return [(rel, "a home folder of the login", where(data, m.start(), place)) for m in home.finditer(data)]


def login_hits(rel: str, data: bytes, word: "re.Pattern[str]", place: str) -> List[Finding]:
    text = data.decode("utf-8", "replace")
    return [(rel, "the login name as a word", place if place != "text" else "line %d" % (text.count("\n", 0, m.start()) + 1))
            for m in word.finditer(text)]


def secret_hits(rel: str, data: bytes, place: str) -> List[Finding]:
    return [(rel, label, where(data, m.start(), place)) for label, shape in SECRET_SHAPES for m in shape.finditer(data)]


def home_pattern(login: str) -> "re.Pattern[bytes]":
    # "/", an escaped "\/", or one or two backslashes: /Users/x, \/Users\/x, C:\Users\x, C:\\Users\\x.
    separator = rb"(?:\\{0,2}/|\\{1,2})"
    return re.compile(separator + rb"users" + separator + re.escape(os.fsencode(login)) + rb"(?![A-Za-z0-9_])",
                      re.IGNORECASE)


def login_pattern(login: str) -> "re.Pattern[str]":
    return re.compile(r"(?<!\w)" + re.escape(login) + r"(?!\w)", re.IGNORECASE)


class Sweeper:
    def __init__(self, emails: Sequence[str], login: str) -> None:
        self.emails = emails
        self.home = home_pattern(login)
        self.word = login_pattern(login)

    def scan(self, rel: str, data: bytes, place: str) -> List[Finding]:
        """One file's contents (place "text" or "a binary file") or one name (place "its name")."""
        found: List[Finding] = []
        found += email_hits(rel, data, self.emails, place)
        found += home_hits(rel, data, self.home, place)
        if place != "a binary file" and (place == "its name" or rel not in LOGIN_ALLOWED):
            found += login_hits(rel, data, self.word, place)
        found += secret_hits(rel, data, place)
        return found


def sweep(root: Path, entries: Sequence[str], emails: Sequence[str], login: str) -> List[Finding]:
    sweeper = Sweeper(emails, login)
    found: List[Finding] = []
    found += withheld_present(root, entries)
    found += capture_files(entries)
    for rel in entries:
        path = root / rel
        found += sweeper.scan(rel, os.fsencode(rel), "its name")
        if path.is_symlink():
            found += sweeper.scan(rel, os.fsencode(os.readlink(path)), "text")
            continue
        size = path.stat().st_size
        found += too_large(rel, size)
        if size > MAX_BYTES:
            continue
        data = path.read_bytes()
        found += sweeper.scan(rel, data, "a binary file" if b"\0" in data[:8192] else "text")
    return found


def report(found: Sequence[Finding]) -> None:
    grouped: Dict[Tuple[str, str], List[str]] = {}
    for rel, rule, place in found:
        places = grouped.setdefault((rel, rule), [])
        if place not in places:
            places.append(place)
    for (rel, rule), places in sorted(grouped.items()):
        shown = ", ".join(places[:8]) + (", and %d more" % (len(places) - 8) if len(places) > 8 else "")
        show("  %s: %s (%s)" % (rel, rule, shown))


def files_word(count: int) -> str:
    return "%d file%s" % (count, "" if count == 1 else "s")


# --- DIR ------------------------------------------------------------------------------------------

def check_out_dir(out: Path, repo: Path, sha: str) -> None:
    common = Path(git_text(["rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=repo)).resolve()
    for guarded in {repo, common.parent}:
        if out == guarded or guarded in out.parents or out in guarded.parents:
            raise Refused("%s is this repository, a folder inside it or a folder above it" % out)
    home = Path.home().resolve()
    if out == home or out in home.parents:
        raise Refused("%s is the home folder or above it" % out)
    if not os.path.lexists(out):
        return
    if not out.is_dir():
        raise Refused("%s is not a folder" % out)
    if not any(out.iterdir()):
        return
    dot_git = out / ".git"
    if dot_git.is_symlink() or not dot_git.is_dir():
        raise Refused("%s holds files and no .git folder, so it is not a previous export" % out)
    roots = git_text(["rev-list", "--max-parents=0", sha], cwd=repo).split()
    for obj in [sha, *roots]:
        if git(["--git-dir", str(dot_git), "cat-file", "-e", obj + "^{commit}"], env=scratch_env(),
               ok=(0, 1, 128)).returncode == 0:
            raise Refused("%s/.git holds this repository's history" % out)


def replace_contents(source: Path, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    for entry in sorted(out.iterdir()):
        if entry.name == ".git":
            continue
        if entry.is_dir() and not entry.is_symlink():
            shutil.rmtree(entry)
        else:
            entry.unlink()
    for entry in sorted(source.iterdir()):
        target = out / entry.name
        if entry.is_dir() and not entry.is_symlink():
            shutil.copytree(entry, target, symlinks=True)
        else:
            shutil.copy2(entry, target, follow_symlinks=False)


# --- the two modes --------------------------------------------------------------------------------

def resolve(repo: Path, ref: str) -> str:
    done = git(["rev-parse", "--verify", "--quiet", ref + "^{commit}"], cwd=repo, ok=(0, 1, 128))
    if done.returncode != 0:
        raise GitFailed("no commit named %s in %s" % (ref, repo))
    return done.stdout.decode().strip()


def export(repo: Path, ref: str, out: Path, login: str) -> int:
    sha = resolve(repo, ref)
    emails = committer_emails(repo, sha)
    check_out_dir(out, repo, sha)
    scratch = Path(tempfile.mkdtemp(prefix=PROG + "-"))
    try:
        root = archive_into(repo, sha, scratch)
        changed = unchanged_by_archive(repo, sha, root)
        if changed:
            for problem in changed:
                show("  " + problem)
            raise Refused("git archive changed %s; nothing was written to %s." % (files_word(len(changed)), out))
        removed = remove_withheld(root)
        if (root / ".git").exists():
            raise Refused("the archive holds a .git; nothing was written to %s." % out)
        entries = tree_entries(root, skip_git=False)
        found = sweep(root, entries, emails, login)
        if found:
            report(found)
            raise Refused("%d finding%s in %s; nothing was written to %s." % (
                len(found), "" if len(found) == 1 else "s", files_word(len({f[0] for f in found})), out))
        ignored = force_add(root, entries, scratch)
        replace_contents(root, out)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    for rel in ignored:
        show("force-add: " + rel)
    show("%s: wrote %s of %s to %s, %d withheld path%s left out, %d to add with git add -f; the sweep found nothing."
          % (PROG, files_word(len(entries)), sha[:8], out, len(removed), "" if len(removed) == 1 else "s", len(ignored)))
    return EXIT_OK


def check(repo: Path, ref: str, tree: Path, login: str) -> int:
    sha = resolve(repo, ref)
    emails = committer_emails(repo, sha)
    if not tree.is_dir():
        say("%s is not a folder" % tree)
        return EXIT_USAGE
    entries = tree_entries(tree, skip_git=True)
    found = sweep(tree, entries, emails, login)
    if found:
        report(found)
        show("%s: %s is not clean, %d finding%s in %s." % (
            PROG, tree, len(found), "" if len(found) == 1 else "s", files_word(len({f[0] for f in found}))))
        return EXIT_REFUSED
    scratch = Path(tempfile.mkdtemp(prefix=PROG + "-"))
    try:
        ignored = force_add(tree, entries, scratch)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    for rel in ignored:
        show("force-add: " + rel)
    show("%s: %s is clean: %s swept, %d to add with git add -f." % (PROG, tree, files_word(len(entries)), len(ignored)))
    return EXIT_OK


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog=PROG, description="Export this repository's public tree, or sweep one.")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", metavar="DIR", help="replace DIR's contents, its .git kept, with the export of --ref")
    mode.add_argument("--check", metavar="DIR", help="sweep DIR as it is (its .git skipped), writing nothing")
    parser.add_argument("--ref", metavar="REF", help="the commit to export; with --check, whose emails to look for "
                        "(default HEAD)")
    args = parser.parse_args(argv)
    if args.out is not None and not args.ref:
        parser.error("--out needs --ref")
    try:
        login = getpass.getuser()
    except Exception:  # noqa: BLE001 - no login name means the sweep cannot run
        say("refused: the login name cannot be read, so the sweep cannot run")
        return EXIT_REFUSED
    try:
        repo = Path(git_text(["rev-parse", "--show-toplevel"], cwd=Path(__file__).resolve().parent)).resolve()
        if args.out is not None:
            return export(repo, args.ref, Path(args.out).expanduser().resolve(), login)
        return check(repo, args.ref or "HEAD", Path(args.check).expanduser().resolve(), login)
    except Refused as refusal:
        show("%s: refused: %s" % (PROG, refusal))
        return EXIT_REFUSED
    except GitFailed as failure:
        say(str(failure))
        return EXIT_GIT


if __name__ == "__main__":
    sys.exit(main())
