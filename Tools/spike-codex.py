#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Glint M0 spike - the ChatGPT engine via the official `codex app-server`.

This is the reference implementation for the Swift `CodexEngine` (PLAN 4.4, built
in M4). It speaks newline-delimited JSON-RPC 2.0 over the app-server's stdio and
answers the questions docs/ENGINES.md 5.2 (Q1, Q3-Q11) leaves TODO.

WHAT IT DOES (only with --execute; without it the script prints the plan and exits)
  1. Locates the `codex` binary and reports its version.
  2. Spawns `codex app-server` and performs the initialize / initialized handshake.
  3. Reads account status and what it discloses about how the turn is billed.
     If you are not signed in it prints how to sign in yourself and exits.
  4. Lists models.
  5. Starts one thread configured for pure text generation (read-only sandbox,
     an approval policy that never prompts, ephemeral, web search off, no MCP
     servers) and prints the exact parameters it sent. It refuses to run any
     turn on a thread whose accepted parameters no longer carry that config.
  6. Runs one short turn, streams the assistant text deltas, measures time to
     first token and total time, and checks whether developerInstructions
     reached the model.
  7. Runs a second turn and interrupts it mid-stream, recording everything the
     server sends back.
  8. Reads rate limits, then diffs CODEX_HOME before/after and reports whether
     any new or grown file there contains this run's prompt nonce.
  9. Prints a summary that answers the PLAN 4.4 open questions (ENGINES 2.4
     U2/U3/U4) explicitly, plus the M0 acceptance line.

WHAT IT NEVER DOES (PLAN 11, the hard rules)
  - It never collects, reads, stores or forwards a credential, and it never
    completes or automates a sign-in. Sign-in happens in Codex's own binary.
    `--probe-login` only asks that binary for the device-code URL and code and
    prints them for you; the transcript is redacted while it runs.
  - It never enables a tool, an MCP server, a plugin, web search or sandbox
    write access, and it refuses to run a turn unless the accepted thread
    parameters carry the tool-disabling config and nothing is reported enabled.
  - It never writes a prompt or a result anywhere except the local
    `.local.jsonl` transcript, which is git-ignored.

MACHINE NOTE (2026-09-19, this dev Mac) - docs/ENGINES.md 4.7
  Executing `codex` on this machine raises a blocking security dialog,
  repeatedly. The cause is NOT quarantine (there is no `com.apple.quarantine`
  attribute - S10) and is unidentified (U9). No attribute check, signature check
  or `spctl` result lifts this: run this spike only after the user has stated
  that running `codex` no longer raises a dialog. That is why executing anything
  requires an explicit --execute; the default prints the plan and runs nothing.

COST
  --execute spends real usage on the user's own ChatGPT plan: three turns - the
  measured one, one interrupted early, and one tiny follow-up on the interrupted
  thread that measures the state the interrupt left it in (ENGINES 5.2 Q5 asks
  for exactly that). --probe-base-instructions adds two `thread/start` requests
  (no usage) and, if one of them is accepted, one extra tiny turn. --probe-login
  and the two unknown-field controls spend no usage. --no-turn spends none at
  all. Run it deliberately, one run at a time, never in a loop and never in a
  retry wrapper (CLAUDE.md, "Spikes").

USAGE
  python3 Tools/spike-codex.py                    # executes nothing, prints the plan
  python3 Tools/spike-codex.py --execute [--home shared|isolated|PATH] [options]
  python3 Tools/spike-codex.py --help

  The two auth layouts of PLAN 4.4 are compared by running it twice:
      python3 Tools/spike-codex.py --execute --home shared      # layout (a)
      python3 Tools/spike-codex.py --execute --home isolated    # layout (b)
  Each run reports whether that layout preserved the sign-in, whether any of the
  user's own Codex config reached the session, and what appeared on disk.

EXIT CODES
  0 ok - 1 error - 2 codex not found - 3 not signed in - 4 handshake failed
  5 the server refused a safe thread configuration (protocol drift)
  6 the run finished but the M0 acceptance line says NO - 130 ^C
"""

from __future__ import annotations

import argparse
import atexit
import json
import os
import queue
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

if sys.version_info < (3, 9):  # pragma: no cover - guard for old interpreters
    sys.stderr.write("spike-codex: needs Python 3.9 or newer\n")
    raise SystemExit(1)

PROG = "spike-codex"
REPO_ROOT = Path(__file__).resolve().parent.parent

# --------------------------------------------------------------------------- #
# What PLAN 4.4 says the protocol looks like.
#
# Everything in this block is the EXPECTED shape, not a verified one: PLAN 4.4
# is written from the app-server docs and the protocol source, and ENGINES 2.4
# marks the field casing (U4/S14) and several method names as unverified. The
# script sends these first and then reports, at runtime, where reality diverged
# - it never assumes the answer.
# --------------------------------------------------------------------------- #

M_INITIALIZE = "initialize"
N_INITIALIZED = "initialized"
M_THREAD_START = "thread/start"
M_TURN_START = "turn/start"
M_TURN_INTERRUPT = "turn/interrupt"
M_MODEL_LIST = "model/list"
M_ACCOUNT_READ = "account/read"
M_RATE_LIMITS = "account/rateLimits/read"
M_LOGIN_START = "account/login/start"

# Alternate spellings probed only when the primary name comes back as
# "method not found" (-32601). These are guesses, labelled as such in the
# output; the point is to find the real name rather than to give up.
METHOD_FALLBACKS: Dict[str, List[str]] = {
    M_ACCOUNT_READ: ["account/get", "account/status", "auth/status"],
    M_MODEL_LIST: ["models/list", "model/list_models"],
    M_RATE_LIMITS: [
        "account/rate_limits/read",
        "account/rateLimits/get",
        "account/usage/read",
    ],
    M_TURN_INTERRUPT: ["turn/abort", "turn/cancel", "thread/interrupt"],
    # Start-shaped names only. A bare `account/login` on a build that exposes it
    # means "log in now", which for Codex is the browser/localhost-callback flow
    # - not the device-code variant PLAN 4.4 names, and not something this spike
    # may ever start on the user's behalf (hard rule 1).
    M_LOGIN_START: ["account/loginStart", "login/start"],
}

JSONRPC_METHOD_NOT_FOUND = -32601
JSONRPC_INVALID_PARAMS = -32602

CLIENT_INFO = {"name": "glint-spike-codex", "title": "Glint M0 spike", "version": "0.1.0"}

# Identity/voice goes in developerInstructions, never in custom base
# instructions (PLAN 4.4: those may be rejected by the backend - U3).
#
# The marker is the measurement half of ENGINES 5.2 Q7: it is named ONLY here,
# never in the prompt, so its presence in the answer is evidence that
# developerInstructions reached the model rather than evidence that the prompt
# asked for it. Do not repeat any of this wording in DEFAULT_PROMPT.
DEVELOPER_INSTRUCTIONS_MARKER = "GLINT-OK"
DEVELOPER_INSTRUCTIONS = (
    "You are a writing assistant embedded in the user's apps. Reply with plain "
    "text only: no preamble, no quotation marks around the answer, no markdown "
    "unless asked. Keep the user's language. Match the length of the task. "
    "Always end your reply with the exact token {0}.".format(DEVELOPER_INSTRUCTIONS_MARKER)
)

# A token unique to this run, carried by the default prompt so the CODEX_HOME
# diff can answer ENGINES 5.2 Q8/Q9 ("no prompt or response text was written")
# by content and not only by file name. It is never written anywhere by us.
RUN_NONCE = "GLINT-NONCE-" + uuid.uuid4().hex[:12].upper()


def default_prompt(nonce: str) -> str:
    """The short rewrite task, with the run nonce inside the text to rewrite.

    The instruction deliberately does NOT restate anything from
    DEVELOPER_INSTRUCTIONS - otherwise an honoured instruction and an ignored
    one would produce the same output (ENGINES 5.2 Q7).
    """
    return (
        "Rewrite this sentence so it is shorter and warmer: "
        "'Please be advised that the meeting about project {0} has been moved to "
        "Thursday afternoon.'".format(nonce)
    )


DEFAULT_PROMPT = default_prompt(RUN_NONCE)
INTERRUPT_PROMPT = (
    "List the eight planets of the solar system in order from the sun. For each "
    "one write two full sentences about its atmosphere."
)
BASE_INSTRUCTIONS_PROBE = "You are a terse assistant. Answer in exactly three words."
BASE_INSTRUCTIONS_PROBE_PROMPT = "Name the largest ocean on Earth."
# A key no build can know. If thread/start accepts it, this build ignores
# unknown params and "accepted" proves nothing about the fields we care about.
UNKNOWN_FIELD_PROBE = "glintProbeUnknownField"

# Discovery order, same strategy as the Claude engine (PLAN 4.3, ENGINES 4.1).
CODEX_PATH_CANDIDATES = [
    "~/.local/bin/codex",
    "/opt/homebrew/bin/codex",
    "/usr/local/bin/codex",
]
SHELL_PROBE = ["/bin/zsh", "-lic", "command -v codex"]
SHELL_PROBE_TIMEOUT = 10.0

# What an argument parser says when it does not know a flag. Only this - never
# "the child died" on its own - may be reported as "--ignore-user-config was
# rejected" (ENGINES 5.2 Q8 / U2), and only this justifies a second execution.
ARG_ERROR_RX = re.compile(
    r"unexpected argument|unrecognized|unrecognised|unknown (option|flag|argument)|"
    r"invalid value|USAGE|Usage:",
    re.IGNORECASE,
)
# ...and it has to be complaining about THIS flag. ARG_ERROR_RX alone also
# matches "error: unrecognized subcommand 'app-server'" and a bare usage banner,
# i.e. an older or partial install - the degradation case. Reporting that as
# "app-server REJECTED --ignore-user-config" would write a false finding into
# ENGINES 5.2 Q8 and would respawn the binary, and on this machine every
# execution can raise a blocking security dialog (ENGINES 4.7).
IGNORE_USER_CONFIG_RX = re.compile(r"ignore[-_]user[-_]config", re.IGNORECASE)

# An error that is about who you are, not about the shape of what you sent.
# Used so a signed-out run is reported as "sign in" (exit 3) rather than as
# protocol drift (exit 5).
AUTH_ERROR_RX = re.compile(
    r"auth|login|sign[ -]?in|unauthor|not logged|\b401\b", re.IGNORECASE
)


def looks_like_auth_error(text: str) -> bool:
    return bool(text) and bool(AUTH_ERROR_RX.search(text))

# PLAN 4.4 layout (b): the isolated home, which must exist before spawn.
ISOLATED_HOME_DEFAULT = Path.home() / "Library/Application Support/Glint/codex-home"

DEFAULT_TIMEOUT = 30.0
HANDSHAKE_TIMEOUT = 20.0
TURN_TIMEOUT = 120.0
INTERRUPT_OBSERVE_SECONDS = 12.0


# --------------------------------------------------------------------------- #
# Errors and small helpers
# --------------------------------------------------------------------------- #


class SpikeError(Exception):
    """An expected failure. Reported as one line, never as a traceback."""

    def __init__(self, message: str, exit_code: int = 1) -> None:
        super().__init__(message)
        self.exit_code = exit_code


class SpikeTimeout(Exception):
    """No message arrived before the deadline."""


def say(text: str = "") -> None:
    sys.stdout.write(text + "\n")
    sys.stdout.flush()


def warn(text: str) -> None:
    sys.stdout.write("  ! " + text + "\n")
    sys.stdout.flush()


def section(title: str) -> None:
    say("")
    say("== " + title + " " + "=" * max(0, 74 - len(title)))


def j(obj: Any, indent: Optional[int] = 2, limit: int = 4000) -> str:
    """Pretty JSON, truncated so one huge payload cannot bury the report."""
    try:
        text = json.dumps(obj, indent=indent, ensure_ascii=False, sort_keys=False)
    except (TypeError, ValueError):
        text = repr(obj)
    if len(text) > limit:
        text = text[:limit] + "\n  ... [truncated, full message is in the transcript]"
    return text


def block(text: str, pad: str = "    ") -> str:
    """Indent a multi-line payload so it sits under its heading."""
    return "\n".join(pad + line for line in text.splitlines())


def compact(obj: Any, limit: int = 240) -> str:
    try:
        text = json.dumps(obj, ensure_ascii=False)
    except (TypeError, ValueError):
        text = repr(obj)
    return text if len(text) <= limit else text[: limit - 3] + "..."


def message_shape(msg: Any) -> Dict[str, Any]:
    """A message reduced to its method name and its key paths - never a value.

    Shared by the transcript's redacted records and by the --debug echo. The
    redaction rationale (a login payload or its completion notification could
    carry something credential-shaped, PLAN 11 hard rule 1) applies to terminal
    scrollback exactly as it applies to the .local.jsonl file, so both use this.
    """
    shape: Dict[str, Any] = {}
    if isinstance(msg, dict):
        shape["method"] = msg.get("method")
        shape["keys"] = sorted(
            p for p, _ in walk(msg) if p.count(".") <= 1 and "[" not in p
        )
    return shape


def camel_to_snake(name: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def snakeify(obj: Any) -> Any:
    """Recursively convert dict keys from camelCase to snake_case (U4 probe)."""
    if isinstance(obj, dict):
        return {camel_to_snake(k): snakeify(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [snakeify(v) for v in obj]
    return obj


def walk(obj: Any, path: str = "") -> List[Tuple[str, Any]]:
    """Every (json path, value) pair in a nested structure."""
    out: List[Tuple[str, Any]] = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            p = "{0}.{1}".format(path, k) if path else str(k)
            out.append((p, v))
            out.extend(walk(v, p))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            p = "{0}[{1}]".format(path, i)
            # Elements are appended exactly as dict values are. Without this,
            # every scalar inside a list is invisible to find_first_string and
            # find_key_paths: `{"models": ["gpt-5"]}` would yield no model id,
            # and a delta shaped `{"delta": ["..."]}` would stream nothing.
            # The leaf of `models[0]` is `models`, so the existing finders match
            # list-borne values under the key that carries them.
            out.append((p, v))
            out.extend(walk(v, p))
    return out


def find_first_string(obj: Any, key_names: Tuple[str, ...]) -> Optional[Tuple[str, str]]:
    """First (path, value) whose leaf key is one of key_names and value is a str."""
    for path, value in walk(obj):
        leaf = path.split(".")[-1].split("[")[0]
        if leaf in key_names and isinstance(value, str):
            return path, value
    return None


def find_thread_id(result: Any) -> Optional[Tuple[str, str]]:
    """The thread id, searched in priority order rather than in document order.

    `find_first_string(result, ("threadId", "thread_id", "id"))` returns the
    first leaf in DOCUMENT order whose key is any of the three, so a response
    that echoes `{"model":{"id":"gpt-5-codex"}, "threadId":"th_..."}` yields the
    model id. Every later turn/start and turn/interrupt would then carry a bogus
    threadId and fail as an unexplained server error. So: the explicit names
    first, and a bare `id` only where a thread id can plausibly live.
    """
    found = find_first_string(result, ("threadId", "thread_id"))
    if found is not None:
        return found
    for path, value in walk(result):
        if not isinstance(value, str) or not value:
            continue
        leaf = path.split(".")[-1].split("[")[0]
        if leaf != "id":
            continue
        if path == "id" or re.fullmatch(r"(thread|session)\.id", path):
            return path, value
    return None


def find_key_paths(obj: Any, pattern: str) -> List[Tuple[str, Any]]:
    """Every (path, value) whose leaf key matches. Values are returned as they
    are - never pre-formatted, or `[]` would arrive as the truthy string "[]"."""
    rx = re.compile(pattern, re.IGNORECASE)
    hits = []
    for path, value in walk(obj):
        leaf = path.split(".")[-1].split("[")[0]
        if rx.search(leaf):
            hits.append((path, value))
    return hits


def truthy(value: Any) -> bool:
    """Does this value look like 'something is enabled / non-empty'?"""
    if value is None or value is False:
        return False
    if isinstance(value, (list, dict, str)):
        return len(value) > 0
    if isinstance(value, (int, float)):
        return value != 0
    return bool(value)


# --------------------------------------------------------------------------- #
# Transcript
# --------------------------------------------------------------------------- #


class Recorder:
    """Every JSON-RPC message, in and out, appended to a .local.jsonl file.

    `.local.` is the repo's marker for "captured from a live session, never
    committable" (.gitignore: Tools/fixtures/*.local.*). A scrubbed, hand-checked
    copy under Tools/fixtures/<name>.jsonl is what the M4 parser and protocol-drift
    tests get to use.
    """

    def __init__(self, path: Path) -> None:
        self.path = path
        self.t0 = time.monotonic()
        path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._fh = open(str(path), "a", encoding="utf-8")
        # While True, values are dropped and only the shape is recorded. Set for
        # the duration of the login probe: a login payload or its completion
        # notification could carry something credential-shaped, and hard rule 1
        # says we never store one (PLAN 11).
        self.redact = False

    def write(
        self,
        direction: str,
        raw: Optional[str] = None,
        msg: Any = None,
        note: Optional[str] = None,
    ) -> None:
        rec: Dict[str, Any] = {
            "t": round(time.monotonic() - self.t0, 4),
            "dir": direction,
        }
        if self.redact:
            shape: Dict[str, Any] = {"redacted": "login probe - values not recorded"}
            shape.update(message_shape(msg))
            rec["note"] = note or "redacted"
            rec["msg"] = shape
            line = json.dumps(rec, ensure_ascii=False)
            with self._lock:
                self._fh.write(line + "\n")
                self._fh.flush()
            return
        if note is not None:
            rec["note"] = note
        if msg is not None:
            rec["msg"] = msg
        if raw is not None:
            rec["raw"] = raw
        line = json.dumps(rec, ensure_ascii=False)
        with self._lock:
            self._fh.write(line + "\n")
            self._fh.flush()

    def close(self) -> None:
        try:
            self._fh.close()
        except OSError:
            pass


# --------------------------------------------------------------------------- #
# The app-server child process and the JSON-RPC client
# --------------------------------------------------------------------------- #


class Reply:
    def __init__(self, method: str, message: Dict[str, Any], elapsed: float) -> None:
        self.method = method
        self.message = message
        self.elapsed = elapsed

    @property
    def ok(self) -> bool:
        return "result" in self.message and "error" not in self.message

    @property
    def result(self) -> Any:
        return self.message.get("result")

    @property
    def error(self) -> Optional[Dict[str, Any]]:
        err = self.message.get("error")
        return err if isinstance(err, dict) else None

    @property
    def error_code(self) -> Optional[int]:
        err = self.error
        code = err.get("code") if err else None
        return code if isinstance(code, int) else None

    @property
    def error_text(self) -> str:
        err = self.error
        if not err:
            return ""
        parts = [str(err.get("message", ""))]
        if err.get("data") is not None:
            parts.append(compact(err["data"], 200))
        return " ".join(p for p in parts if p)

    @property
    def method_not_found(self) -> bool:
        if self.error_code == JSONRPC_METHOD_NOT_FOUND:
            return True
        text = self.error_text.lower()
        return bool(self.error) and ("method not found" in text or "unknown method" in text)

    @property
    def invalid_params(self) -> bool:
        if self.error_code == JSONRPC_INVALID_PARAMS:
            return True
        text = self.error_text.lower()
        return bool(self.error) and (
            "invalid params" in text
            or "unknown field" in text
            or "missing field" in text
            or "unknown variant" in text
        )


class AppServer:
    """`codex app-server` over stdio: newline-framed JSON-RPC 2.0."""

    def __init__(
        self,
        argv: List[str],
        env: Dict[str, str],
        rec: Recorder,
        debug: bool,
        cwd: Optional[Path] = None,
    ) -> None:
        self.argv = argv
        self.env = env
        self.rec = rec
        self.debug = debug
        # The process runs in the same empty, app-owned directory the thread uses,
        # so no AGENTS.md, .codex/ or project config can be picked up from a real
        # working tree (PLAN 4.4, the Codex half of the "empty cwd" rule).
        self.cwd = cwd or Path.home()
        self.proc: Optional[subprocess.Popen] = None
        self._q: "queue.Queue[Tuple[str, Optional[str]]]" = queue.Queue()
        self._threads: List[threading.Thread] = []
        self._next_rid = 1
        self._sent_at: Dict[int, float] = {}
        self._methods: Dict[int, str] = {}
        self._replies: Dict[int, Reply] = {}
        self.stderr_lines: List[str] = []
        self.notification_stats: Dict[str, Dict[str, Any]] = {}
        self.server_requests: List[Dict[str, Any]] = []
        # JSON-RPC responses with id=null: the server rejecting something we
        # sent (parse error / invalid request). A direct answer to ENGINES Q1.
        self.protocol_errors: List[Dict[str, Any]] = []
        self.closed = False

    # -- lifecycle ---------------------------------------------------------- #

    def start(self) -> None:
        self.rec.write("meta", note="spawn: " + " ".join(shlex.quote(a) for a in self.argv))
        try:
            self.proc = subprocess.Popen(  # noqa: S603 - argv is built from known paths
                self.argv,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                env=self.env,
                cwd=str(self.cwd),
                text=True,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
                start_new_session=True,
            )
        except FileNotFoundError:
            raise SpikeError("codex binary vanished between discovery and spawn", 2)
        except PermissionError:
            raise SpikeError("codex binary is not executable: " + self.argv[0], 2)
        except OSError as exc:
            raise SpikeError("could not start codex app-server: {0}".format(exc), 1)

        self._spawn_reader(self.proc.stdout, "stdout")
        self._spawn_reader(self.proc.stderr, "stderr")
        atexit.register(self.close)

    def _spawn_reader(self, stream: Any, kind: str) -> None:
        def run() -> None:
            try:
                for line in stream:
                    self._q.put((kind, line.rstrip("\n")))
            except (ValueError, OSError):
                pass
            finally:
                self._q.put((kind + "_eof", None))

        t = threading.Thread(target=run, name="codex-" + kind, daemon=True)
        t.start()
        self._threads.append(t)

    def close(self) -> None:
        """Close stdin, then SIGTERM, then SIGKILL. Never leave the child running."""
        if self.closed or self.proc is None:
            return
        self.closed = True
        proc = self.proc
        try:
            if proc.stdin and not proc.stdin.closed:
                proc.stdin.close()
        except OSError:
            pass
        try:
            proc.wait(timeout=2.0)
            return
        except subprocess.TimeoutExpired:
            pass
        try:
            proc.terminate()
            proc.wait(timeout=2.0)
            return
        except (subprocess.TimeoutExpired, OSError):
            pass
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except OSError:
            try:
                proc.kill()
            except OSError:
                pass
        try:
            proc.wait(timeout=2.0)
        except subprocess.TimeoutExpired:
            pass

    @property
    def exited(self) -> bool:
        return self.proc is not None and self.proc.poll() is not None

    @property
    def exit_status(self) -> str:
        if self.proc is None:
            return "never started"
        code = self.proc.poll()
        return "still running" if code is None else "exit {0}".format(code)

    def drain_stderr(self, seconds: float = 0.4) -> None:
        """Pull pending stderr out of the queue without waiting for a message.

        Used when the child dies before the handshake: the reader thread has the
        error text, but nothing has pumped the queue yet.
        """
        deadline = time.monotonic() + seconds
        keep: List[Tuple[str, Optional[str]]] = []
        while time.monotonic() < deadline:
            try:
                kind, payload = self._q.get(timeout=0.05)
            except queue.Empty:
                continue
            if kind == "stderr" and payload is not None:
                self.stderr_lines.append(payload)
                self.rec.write("stderr", raw=payload)
            elif not kind.endswith("_eof"):
                keep.append((kind, payload))
        for item in keep:
            self._q.put(item)

    def stderr_tail(self, n: int = 3) -> str:
        tail = [ln for ln in self.stderr_lines[-n:] if ln.strip()]
        return " | ".join(tail) if tail else "(no stderr output)"

    # -- wire --------------------------------------------------------------- #

    def _write(self, obj: Dict[str, Any]) -> None:
        if self.proc is None or self.proc.stdin is None:
            raise SpikeError("app-server stdin is gone")
        line = json.dumps(obj, ensure_ascii=False)
        self.rec.write("send", raw=line, msg=obj)
        if self.debug:
            # While the login probe runs, the echo is the shape only. --debug
            # must not be the hole the transcript's redaction does not cover.
            say("  -> " + compact(message_shape(obj) if self.rec.redact else obj, 400))
        try:
            self.proc.stdin.write(line + "\n")
            self.proc.stdin.flush()
        except (BrokenPipeError, ValueError, OSError):
            raise SpikeError(
                "codex app-server closed its input ({0}); stderr: {1}".format(
                    self.exit_status, self.stderr_tail()
                )
            )

    def notify(self, method: str, params: Optional[Dict[str, Any]] = None) -> None:
        msg: Dict[str, Any] = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        self._write(msg)

    def send_request(self, method: str, params: Optional[Dict[str, Any]] = None) -> int:
        rid = self._next_rid
        self._next_rid += 1
        msg: Dict[str, Any] = {"jsonrpc": "2.0", "id": rid, "method": method}
        if params is not None:
            msg["params"] = params
        self._sent_at[rid] = time.monotonic()
        self._methods[rid] = method
        self._write(msg)
        return rid

    def request(
        self,
        method: str,
        params: Optional[Dict[str, Any]] = None,
        timeout: float = DEFAULT_TIMEOUT,
        on_notification: Optional[Callable[[Dict[str, Any]], None]] = None,
    ) -> Reply:
        rid = self.send_request(method, params)
        return self.await_reply(rid, timeout, on_notification)

    def request_with_fallbacks(
        self,
        method: str,
        params: Optional[Dict[str, Any]] = None,
        timeout: float = DEFAULT_TIMEOUT,
        on_notification: Optional[Callable[[Dict[str, Any]], None]] = None,
    ) -> Tuple[str, Reply]:
        """Try the PLAN name, then the guessed alternates if it is not recognised.

        `on_notification` is passed through to both request paths. A caller that
        is streaming (the interrupt probe) must not lose the notifications that
        arrive while this waits for the reply: they are consumed from the queue
        either way, and without a handler they never reach the watcher at all.
        """
        reply = self.request(method, params, timeout, on_notification)
        if not reply.method_not_found:
            return method, reply
        tried = method
        for alt in METHOD_FALLBACKS.get(method, []):
            warn("{0} is not recognised by this version; probing {1}".format(tried, alt))
            reply = self.request(alt, params, timeout, on_notification)
            if not reply.method_not_found:
                return alt, reply
            tried = alt
        return method, reply

    # -- receiving ---------------------------------------------------------- #

    def _next_message(self, deadline: float) -> Optional[Dict[str, Any]]:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise SpikeTimeout()
            try:
                kind, payload = self._q.get(timeout=min(remaining, 0.5))
            except queue.Empty:
                if self.exited:
                    self.drain_stderr(0.2)
                    raise SpikeError(
                        "codex app-server exited ({0}); stderr: {1}".format(
                            self.exit_status, self.stderr_tail()
                        )
                    )
                continue

            if kind == "stderr":
                if payload is not None:
                    self.stderr_lines.append(payload)
                    self.rec.write("stderr", raw=payload)
                    if self.debug and payload.strip():
                        say("  [stderr] " + payload)
                continue
            if kind.endswith("_eof"):
                if kind == "stdout_eof":
                    self.drain_stderr(0.2)
                    raise SpikeError(
                        "codex app-server closed its output ({0}); stderr: {1}".format(
                            self.exit_status, self.stderr_tail()
                        )
                    )
                continue
            if payload is None or not payload.strip():
                continue

            try:
                msg = json.loads(payload)
            except json.JSONDecodeError:
                # Not JSON: log lines on stdout would be a framing violation.
                self.rec.write("recv", raw=payload, note="not JSON - framing drift")
                warn("non-JSON line on stdout (framing drift): " + payload[:120])
                continue
            self.rec.write("recv", raw=payload, msg=msg)
            if self.debug:
                say("  <- " + compact(message_shape(msg) if self.rec.redact else msg, 400))
            if not isinstance(msg, dict):
                warn("JSON value on stdout that is not an object: " + compact(msg, 120))
                continue
            return msg

    def _dispatch(
        self, msg: Dict[str, Any], on_notification: Optional[Callable[[Dict[str, Any]], None]]
    ) -> None:
        has_id = "id" in msg and msg["id"] is not None
        is_response = has_id and ("result" in msg or "error" in msg)

        if is_response:
            rid = msg["id"]
            method = self._methods.get(rid, "?")
            sent = self._sent_at.get(rid, time.monotonic())
            self._replies[rid] = Reply(method, msg, time.monotonic() - sent)
            return

        if "id" in msg and msg["id"] is None and ("error" in msg or "result" in msg):
            # JSON-RPC 2.0 mandates id=null for the reply to a parse error or an
            # Invalid Request, i.e. the server rejecting a message WE sent (for
            # instance a bare `initialized` notification this build considers
            # malformed). It is neither a response to a pending request nor a
            # notification, and burying it in a generic warning would surface the
            # real protocol error later, as an unexplained request timeout.
            self.rec.write("recv", msg=msg, note="server-level JSON-RPC error (id=null)")
            warn("server rejected a message we sent: " + compact(msg.get("error"), 200))
            self.protocol_errors.append(msg)
            return

        if has_id and "method" in msg:
            # A server -> client request. approvalPolicy "never" plus a read-only
            # sandbox means nothing should ever ask us for anything. If it does,
            # answer with an error: never auto-approve (PLAN 11).
            self.server_requests.append(msg)
            warn("server sent a request we did not expect: " + str(msg.get("method")))
            self._write(
                {
                    "jsonrpc": "2.0",
                    "id": msg["id"],
                    "error": {
                        "code": JSONRPC_METHOD_NOT_FOUND,
                        "message": "glint-spike does not implement client methods "
                        "and never approves anything",
                    },
                }
            )
            return

        method = msg.get("method")
        if isinstance(method, str):
            stat = self.notification_stats.setdefault(
                method, {"count": 0, "param_keys": set(), "sample": None}
            )
            stat["count"] += 1
            params = msg.get("params")
            if isinstance(params, dict):
                for path, _ in walk(params):
                    if path.count(".") <= 1 and "[" not in path:
                        stat["param_keys"].add(path)
            if stat["sample"] is None:
                stat["sample"] = msg
            if on_notification is not None:
                on_notification(msg)
            return

        warn("message that is neither a response nor a notification: " + compact(msg, 160))

    def has_reply(self, rid: int) -> bool:
        """Has the response to this request already arrived? It is not consumed."""
        return rid in self._replies

    def peek_reply(self, rid: int) -> Optional[Reply]:
        """The response, if it has arrived, without consuming it."""
        return self._replies.get(rid)

    def await_reply(
        self,
        rid: int,
        timeout: float = DEFAULT_TIMEOUT,
        on_notification: Optional[Callable[[Dict[str, Any]], None]] = None,
    ) -> Reply:
        deadline = time.monotonic() + timeout
        while True:
            if rid in self._replies:
                return self._replies.pop(rid)
            try:
                msg = self._next_message(deadline)
            except SpikeTimeout:
                method = self._methods.get(rid, "?")
                raise SpikeError(
                    "no reply to {0} within {1:.0f}s (stderr: {2})".format(
                        method, timeout, self.stderr_tail()
                    )
                )
            if msg is not None:
                self._dispatch(msg, on_notification)

    def pump(
        self,
        seconds: float,
        on_notification: Optional[Callable[[Dict[str, Any]], None]] = None,
        stop: Optional[Callable[[], bool]] = None,
    ) -> None:
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if stop is not None and stop():
                return
            try:
                msg = self._next_message(deadline)
            except SpikeTimeout:
                return
            if msg is not None:
                self._dispatch(msg, on_notification)


# --------------------------------------------------------------------------- #
# Discovery, environment, homes
# --------------------------------------------------------------------------- #


def locate_codex(explicit: Optional[str]) -> Tuple[str, str]:
    """Return (path, how it was found). Executes nothing."""
    if explicit:
        p = Path(explicit).expanduser()
        if not p.exists():
            raise SpikeError("--codex path does not exist: " + str(p), 2)
        if not os.access(str(p), os.X_OK):
            raise SpikeError("--codex path is not executable: " + str(p), 2)
        return str(p), "--codex"

    for candidate in CODEX_PATH_CANDIDATES:
        p = Path(candidate).expanduser()
        if p.exists() and os.access(str(p), os.X_OK):
            return str(p), "well-known path"

    # GUI apps do not inherit the shell PATH, so the real engine ends with a
    # login-shell probe too (PLAN 4.3). `command -v` does not execute codex.
    try:
        out = subprocess.run(  # noqa: S603
            SHELL_PROBE,
            capture_output=True,
            text=True,
            timeout=SHELL_PROBE_TIMEOUT,
        )
        found = out.stdout.strip().splitlines()
        if found and Path(found[-1]).exists():
            return found[-1], "login-shell PATH"
    except (subprocess.TimeoutExpired, OSError):
        pass

    raise SpikeError(
        "codex is not installed (looked in {0} and the login-shell PATH); "
        "install it with: brew install --cask codex".format(", ".join(CODEX_PATH_CANDIDATES)),
        2,
    )


def codex_version(codex: str) -> str:
    """`codex --version`. The one and only execution before app-server."""
    try:
        out = subprocess.run(  # noqa: S603
            [codex, "--version"], capture_output=True, text=True, timeout=20.0
        )
    except subprocess.TimeoutExpired:
        return "unknown (codex --version timed out after 20s)"
    except OSError as exc:
        return "unknown ({0})".format(exc)
    text = (out.stdout or out.stderr or "").strip().splitlines()
    if not text:
        return "unknown (no output, exit {0})".format(out.returncode)
    if out.returncode != 0:
        return "{0} (exit {1})".format(text[0], out.returncode)
    return text[0]


def resolve_home(spec: str) -> Tuple[str, Optional[Path], Path]:
    """Return (layout label, CODEX_HOME to set or None, the directory in use).

    Pure: it resolves paths and refuses impossible ones, and it creates nothing
    and changes no mode. It runs BEFORE the --execute gate, and the default
    invocation prints "nothing is executed" - so it must not touch the disk
    either. `create_isolated_home()` does the creating, after that gate.
    """
    if spec == "shared":
        inherited = os.environ.get("CODEX_HOME")
        used = Path(inherited).expanduser() if inherited else Path.home() / ".codex"
        return "shared", None, used
    path = ISOLATED_HOME_DEFAULT if spec == "isolated" else Path(spec).expanduser()
    if spec != "isolated":
        # `--home ~/.codex` is a plausible way to spell layout (a), and it is not
        # one: it would put the user's own Codex home under this script's
        # creation and permission rules. Layout (a) is `--home shared`.
        inherited = os.environ.get("CODEX_HOME")
        shared = Path(inherited).expanduser() if inherited else Path.home() / ".codex"
        try:
            same = path.resolve() == shared.resolve()
        except OSError:
            same = str(path) == str(shared)
        if same:
            raise SpikeError(
                "--home {0} resolves to the Codex home this shell already uses ({1}). "
                "That is layout (a): run it as `--home shared`, which touches nothing "
                "in that directory.".format(spec, shared)
            )
    return "isolated", path, path


def create_isolated_home(path: Path) -> None:
    """Create the isolated CODEX_HOME if it is missing. Called only after the
    --execute gate, and only for a directory this script is meant to own.

    A directory that already exists keeps the mode it has: chmod-ing a
    pre-existing home would silently change permissions the user set.
    """
    if path.exists():
        return
    try:
        path.mkdir(parents=True)
        os.chmod(str(path), 0o700)
    except OSError as exc:
        raise SpikeError("could not create CODEX_HOME at {0}: {1}".format(path, exc))


def child_env(codex_home: Optional[Path]) -> Dict[str, str]:
    """The inherited environment, minus anything that could change who pays.

    PLAN 4.3 strips ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN from the Claude
    engine so the turn is always billed to the user's subscription. PLAN 4.4
    does not say the same for Codex, but the promise is identical ("runs on
    your own ChatGPT subscription"), so the same removal is applied here and
    flagged in the summary as a decision to confirm.
    """
    env = dict(os.environ)
    removed = []
    for key in ("OPENAI_API_KEY", "OPENAI_API_BASE", "OPENAI_BASE_URL"):
        if key in env:
            env.pop(key, None)
            removed.append(key)
    env["GLINT_SPIKE"] = "1"
    if codex_home is not None:
        env["CODEX_HOME"] = str(codex_home)
    env["_GLINT_REMOVED"] = ",".join(removed)  # read back for the report only
    return env


def inspect_home(path: Path) -> Dict[str, Any]:
    """Names only - never the contents of auth.json, never a credential."""
    info: Dict[str, Any] = {
        "path": str(path),
        "exists": path.exists(),
        "entries": [],
        "has_auth_json": False,
        "has_config_toml": False,
        "config_tables": [],
    }
    if not path.exists():
        return info
    try:
        entries = sorted(p.name for p in path.iterdir())
    except OSError as exc:
        info["entries"] = ["<unreadable: {0}>".format(exc)]
        return info
    info["entries"] = entries
    info["has_auth_json"] = "auth.json" in entries
    cfg = path / "config.toml"
    info["has_config_toml"] = cfg.exists()
    if cfg.exists():
        try:
            text = cfg.read_text(encoding="utf-8", errors="replace")
        except OSError:
            text = ""
        # Table headers only: which features the user configured, never values.
        info["config_tables"] = sorted(
            set(re.findall(r"^\s*\[\[?([^\]\[]+)\]\]?\s*$", text, flags=re.MULTILINE))
        )
    return info


# The directories ENGINES 5.2 Q8/Q9 names by hand. A hit anywhere under the home
# matters; a hit under one of these is the one hard rule 6 is about.
SENSITIVE_HOME_DIRS = ("sessions", "rollouts", "history", "log", "logs", "tmp", "archived_sessions")
NONCE_SCAN_MAX_BYTES = 8_000_000


def snapshot_home(path: Path) -> Dict[str, Tuple[int, int]]:
    """Every file under the home as `relative path -> (size, mtime_ns)`.

    Names and stat only - never contents. Taken before the spawn and again after
    the last turn so the run can answer ENGINES 5.2 Q8/Q9 with a diff instead of
    an assumption (ENGINES 4.3 makes that diff the second of the two conditions
    for choosing layout (a)).
    """
    out: Dict[str, Tuple[int, int]] = {}
    if not path.exists():
        return out
    try:
        walker = path.rglob("*")
    except OSError:
        return out
    while True:
        try:
            p = next(walker)
        except StopIteration:
            break
        except OSError:
            continue
        try:
            if p.is_symlink() or not p.is_file():
                continue
            st = p.stat()
            rel = str(p.relative_to(path))
        except (OSError, ValueError):
            continue
        out[rel] = (st.st_size, st.st_mtime_ns)
    return out


def diff_home(
    before: Dict[str, Tuple[int, int]], after: Dict[str, Tuple[int, int]]
) -> Tuple[List[str], List[str]]:
    """(added, changed) relative paths."""
    added = sorted(k for k in after if k not in before)
    changed = sorted(k for k in after if k in before and after[k] != before[k])
    return added, changed


def scan_for_nonce(path: Path, names: List[str], nonce: str) -> Tuple[List[str], List[str]]:
    """Which of these files contain the run nonce. Returns (hits, not scanned).

    Reads bytes and prints nothing from them: the question is only whether our
    own prompt text reached the disk.
    """
    hits: List[str] = []
    skipped: List[str] = []
    if not nonce:
        return hits, names[:]
    needle = nonce.encode("utf-8")
    for rel in names:
        f = path / rel
        try:
            if f.stat().st_size > NONCE_SCAN_MAX_BYTES:
                skipped.append(rel + " (larger than 8 MB)")
                continue
            data = f.read_bytes()
        except OSError as exc:
            skipped.append("{0} ({1})".format(rel, exc.__class__.__name__))
            continue
        if needle in data:
            hits.append(rel)
    return hits, skipped


def in_sensitive_dir(rel: str) -> bool:
    head = rel.replace("\\", "/").split("/")[0].lower()
    return any(head == d or head.startswith(d) for d in SENSITIVE_HOME_DIRS)


# --------------------------------------------------------------------------- #
# Thread and turn parameter builders (PLAN 4.4, with drift fallbacks)
# --------------------------------------------------------------------------- #


def thread_params(cwd: Path, model: Optional[str]) -> Dict[str, Any]:
    """Pure text generation: nothing can run, nothing is written, nothing persists."""
    params: Dict[str, Any] = {
        "cwd": str(cwd),
        "developerInstructions": DEVELOPER_INSTRUCTIONS,
        "sandbox": "read-only",
        "approvalPolicy": "never",
        "ephemeral": True,
        "config": {
            "features": {"web_search": False},
            "tools": {"web_search": False},
            "mcp_servers": {},
        },
        "disabledPluginIds": [],
    }
    if model:
        params["model"] = model
    return params


def thread_variants(cwd: Path, model: Optional[str]) -> List[Tuple[str, Dict[str, Any], bool]]:
    """Attempts in order, as (label, params, carries_tool_config).

    `sandbox: "read-only"`, `approvalPolicy: "never"` and `ephemeral: true` are
    non-negotiable and appear in every variant: the first two are what PLAN 4.4
    asks for, and `ephemeral` is what keeps the thread out of Codex's rollout and
    session files (ENGINES 4.2). A variant without `ephemeral` would write the
    prompt and the response into the user's own ~/.codex under layout (a),
    against PLAN 11 hard rule 6 - so no variant drops it, and a build that
    rejects `ephemeral` exhausts the ladder and forces layout (b).

    The last two variants are **diagnostic only**. They drop the tool-disabling
    parameters (`config`, `disabledPluginIds`) to locate the field this build
    rejects; `carries_tool_config` is False for them and run() refuses to start
    any turn on such a thread (PLAN 11, hard rule 2). The spike stops instead of
    loosening the configuration.
    """
    full = thread_params(cwd, model)
    reduced = dict(full)
    reduced.pop("config", None)
    reduced.pop("disabledPluginIds", None)
    minimal = {
        "cwd": str(cwd),
        "sandbox": "read-only",
        "approvalPolicy": "never",
        "ephemeral": True,
    }
    if model:
        minimal["model"] = model
    return [
        ("PLAN 4.4 camelCase", full, True),
        ("PLAN 4.4 snake_case (U4 probe)", snakeify(full), True),
        ("diagnostic: no config/disabledPluginIds", reduced, False),
        ("diagnostic: cwd + sandbox + approvalPolicy + ephemeral", minimal, False),
    ]


def turn_variants(
    thread_id: Any, prompt: str, effort: Optional[str]
) -> List[Tuple[str, Dict[str, Any]]]:
    base = {"threadId": thread_id, "input": [{"type": "text", "text": prompt}]}
    with_effort = dict(base)
    if effort:
        with_effort["effort"] = effort
    variants = []
    if effort:
        variants.append(("PLAN 4.4 camelCase + effort", with_effort))
    variants.append(("PLAN 4.4 camelCase, no effort", base))
    variants.append(("snake_case (U4 probe)", snakeify(with_effort if effort else base)))
    variants.append(
        ("input as a plain string", {"threadId": thread_id, "input": prompt})
    )
    return variants


def guard_user_text(text: str) -> str:
    """PLAN 4.5: a user message must never start with '/'.

    Codex takes structured input items rather than a command line, so this is
    belt-and-braces here - but the rule is uniform across engines and the Swift
    PromptBuilder enforces it for both, so the spike does too.
    """
    stripped = text.lstrip()
    if stripped.startswith("/"):
        return "Regarding the following request: " + stripped
    return text


# --------------------------------------------------------------------------- #
# Assertions on what the server says it enabled
# --------------------------------------------------------------------------- #

TOOLISH = r"^(tools?|mcp_?servers?|plugins?|web_?search|sandbox|approval_?policy|" \
          r"disabled_?plugin_?ids|network_?access|writable_?roots)$"


# ENGINES S18 reads the `SandboxMode` enum out of the 0.155.1 binary: exactly
# `read-only` / `workspace-write` / `danger-full-access`. `none` is not one of
# them; if some build ever answers it, the only sane reading is "no sandbox",
# i.e. strictly weaker than what we asked for. It must fall into the refusal
# branch, not through the gate that decides whether a live turn may run.
SANDBOX_ACCEPTED = ("read-only", "read_only", "readonly")
APPROVAL_ACCEPTED = ("never",)
# Where a structured sandbox/approval object would keep the value itself.
MODE_LEAVES = ("mode", "policy", "type", "name", "value", "kind")


def resolve_mode(value: Any) -> Optional[str]:
    """The string a sandbox/approvalPolicy field carries, flat or nested.

    PLAN 4.4's field shapes are UNVERIFIED (U4), so `{"mode": "read-only"}` is
    as plausible a wire shape as `"read-only"`. Judging the dict itself would
    report a correctly configured thread as "weaker than requested" and refuse
    the turn, which costs Q4/Q5/Q7 and the acceptance line for the whole run.
    """
    if isinstance(value, str):
        return value
    if isinstance(value, dict):
        for path, inner in walk(value):
            leaf = path.split(".")[-1].split("[")[0].lower()
            if isinstance(inner, str) and inner and leaf in MODE_LEAVES:
                return inner
    return None


def _sent_index(sent: Optional[Dict[str, Any]]) -> Dict[str, List[Any]]:
    """Every value we sent, indexed by every suffix of its path."""
    index: Dict[str, List[Any]] = {}
    if not isinstance(sent, dict):
        return index
    for path, value in walk(sent):
        parts = path.split(".")
        for i in range(len(parts)):
            index.setdefault(".".join(parts[i:]), []).append(value)
    return index


def is_echo_of_request(path: str, value: Any, index: Dict[str, List[Any]]) -> bool:
    """Is this (path, value) a verbatim copy of something we just sent?

    Matched on the path's tail, so a response nesting our map under
    `thread.config.tools` still matches the `config.tools` we sent, and only
    when the value is equal too. Erring towards "echo" understates the evidence,
    which is the safe direction: an echo is our own request read back, not a
    disclosure about the thread (ENGINES 4.2 needs the latter for the M4
    invariant to assert against).
    """
    parts = path.split(".")
    for i in range(len(parts)):
        for sent_value in index.get(".".join(parts[i:]), ()):
            if sent_value == value:
                return True
    return False


def assess_tool_state(
    payload: Any, sent: Optional[Dict[str, Any]] = None
) -> Tuple[str, List[str]]:
    """The Codex equivalent of the Claude `init` invariants (ENGINES 5.2 Q6).

    `sent` is the parameter dict this response is answering. Pass it whenever it
    is known: without it, a build that simply echoes the accepted thread
    configuration is indistinguishable from one that discloses its own.

    Returns (verdict, evidence lines). Verdicts:
      "off"          - a real capability key (tools / mcp_servers / plugins /
                       web search / network / writable roots) is disclosed by
                       the server itself, and every one of them is empty or false
      "on"           - something is enabled, or `sandbox`/`approvalPolicy` came
                       back weaker than we asked for: the turn is refused
      "echo"         - every capability key found is a verbatim copy of what we
                       sent, so this response discloses nothing of its own
      "undisclosed"  - nothing that names a capability is present

    `sandbox` and `approvalPolicy` are deliberately NOT a disclosure on their
    own. ENGINES 4.2 (from S18) records that `read-only` + `never` means a tool
    call runs *unprompted*, limited to reads - it is the loosest-prompting
    setting, not an absence of tools. A response echoing only those two would
    otherwise be reported to ENGINES 5.2 Q6 as "confirmed off" on evidence this
    repo has already documented as not being evidence. Their values are still
    checked, because a server that answers `workspace-write` or `on-request` has
    ignored what we asked for.
    """
    hits = find_key_paths(payload, TOOLISH)
    if not hits:
        return "undisclosed", []
    index = _sent_index(sent)
    evidence: List[str] = []
    enabled: List[str] = []
    capability_hits: List[Tuple[str, Any]] = []
    echoed = 0
    for path, value in hits:
        leaf = path.split(".")[-1].split("[")[0]
        echo = is_echo_of_request(path, value, index)
        evidence.append("{0} = {1}{2}".format(
            path, compact(value, 120), " (echo of our request)" if echo else ""))
        if re.match(r"^sandbox$", leaf, re.IGNORECASE):
            mode = resolve_mode(value)
            if mode is None or mode.lower() not in SANDBOX_ACCEPTED:
                enabled.append("{0} = {1} (we asked for read-only)".format(
                    path, compact(value, 60)))
            continue
        if re.match(r"^approval_?policy$", leaf, re.IGNORECASE):
            mode = resolve_mode(value)
            if mode is None or mode.lower() not in APPROVAL_ACCEPTED:
                enabled.append("{0} = {1} (we asked for never)".format(
                    path, compact(value, 60)))
            continue
        if re.match(r"^disabled_?plugin_?ids$", leaf, re.IGNORECASE):
            # Inverted sense: a LONGER list means MORE plugins are disabled, so
            # a non-empty one is not an enablement - and an empty one is not a
            # disclosure that plugins are off either. Recorded as evidence and
            # counted as neither.
            continue
        if echo:
            echoed += 1
            continue
        capability_hits.append((path, value))
        if isinstance(value, dict):
            # A container, whose leaves walk() has already yielded on their own
            # paths. `truthy()` calls any non-empty dict "enabled", which would
            # judge a `{"web_search": false}` map as an enablement. Judge the map
            # by what is inside it instead: it is on only if something in it is.
            inner = [v for _, v in walk(value) if not isinstance(v, (dict, list))]
            if any(truthy(v) for v in inner):
                enabled.append(path)
            continue
        if truthy(value):
            enabled.append(path)
    if enabled:
        return "on", evidence + ["ENABLED / WEAKER THAN REQUESTED: " + ", ".join(enabled)]
    if not capability_hits:
        return ("echo" if echoed else "undisclosed"), evidence
    return "off", evidence


# --------------------------------------------------------------------------- #
# Turn streaming
# --------------------------------------------------------------------------- #

DELTA_TEXT_KEYS = ("text", "delta", "content", "chunk")

# Only a TURN-scoped event ends the turn. PLAN 4.4 and ENGINES 4.2 describe an
# item-scoped stream (`item/agentMessage/delta`, and PLAN 4.4 names
# `item.completed`), so an item lifecycle notification - the reasoning item
# finishing before the message item, for instance - arrives first and ends with
# "completed". Stopping the pump there would truncate the text, report the wrong
# total time and the wrong completion-event name for ENGINES 5.2 Q4, and leave a
# live turn running underneath section 8's interrupt probe.
#
# The `.*` spans separators, so this alone also matches `turn/item/completed`,
# `thread/item/completed` and `turn/item/agentMessage/completed` - an item
# lifecycle event namespaced under the turn or thread prefix, which is exactly
# the shape the paragraph above says must NOT end the turn. The caller therefore
# excludes any name containing "item" before applying it (see TurnWatcher).
TURN_END_RX = re.compile(
    r"^(turn|thread)[./].*(completed|failed|aborted|interrupted|error|done)$", re.IGNORECASE
)
ITEM_SCOPED_RX = re.compile(r"item", re.IGNORECASE)
ITEM_END_RX = re.compile(r"(completed|complete|finished|done)$", re.IGNORECASE)
ITEM_FAIL_RX = re.compile(r"(failed|error|aborted|interrupted)", re.IGNORECASE)
# Codex streams reasoning as well as assistant text. A reasoning delta must
# never reach the answer buffer: M4 builds the popover's streaming path on the
# method reported here, and chain-of-thought would then be rendered into the
# user's document.
REASONING_RX = re.compile(r"reason|thought|thinking", re.IGNORECASE)
MESSAGE_RX = re.compile(r"agent_?message|assistant|(^|[./])message([./]|$)", re.IGNORECASE)


class TurnWatcher:
    """Extracts streamed text without assuming the notification name or shape.

    Delta streams are kept in separate buckets per method. The answer is the
    message-scoped stream if the build sends one; nothing is merged, and the
    summary reports every other stream it saw by name.
    """

    def __init__(self, echo: bool) -> None:
        self.echo = echo
        self.t_start = time.monotonic()
        self.t_completed: Optional[float] = None
        self.by_method: Dict[str, List[str]] = {}
        self.delta_order: List[str] = []
        self.first_at: Dict[str, float] = {}
        self.text_path: Dict[str, str] = {}
        self.reasoning_chunks: List[str] = []
        self.reasoning_method: Optional[str] = None
        self.reasoning_count = 0
        self.completed_method: Optional[str] = None
        self.completed_message: Optional[Dict[str, Any]] = None
        self.turn_id: Optional[Any] = None
        self.turn_id_path: Optional[str] = None
        self.methods: List[str] = []
        self.item_events: List[str] = []
        self.item_error_message: Optional[Dict[str, Any]] = None
        self.failed_message: Optional[Dict[str, Any]] = None

    # -- what counts as the answer ------------------------------------------ #

    @property
    def answer_method(self) -> Optional[str]:
        for method in self.delta_order:
            if MESSAGE_RX.search(method.lower()):
                return method
        return self.delta_order[0] if self.delta_order else None

    @property
    def answer_confirmed(self) -> bool:
        """Does the stream we are calling the answer actually name a message?"""
        method = self.answer_method
        return bool(method and MESSAGE_RX.search(method.lower()))

    @property
    def delta_method(self) -> Optional[str]:
        return self.answer_method

    @property
    def delta_path(self) -> Optional[str]:
        method = self.answer_method
        return self.text_path.get(method) if method else None

    @property
    def chunks(self) -> List[str]:
        method = self.answer_method
        return self.by_method.get(method, []) if method else []

    @property
    def text(self) -> str:
        return "".join(self.chunks)

    @property
    def t_first(self) -> Optional[float]:
        method = self.answer_method
        return self.first_at.get(method) if method else None

    @property
    def other_delta_methods(self) -> List[str]:
        answer = self.answer_method
        return [m for m in self.delta_order if m != answer]

    @property
    def completed(self) -> bool:
        return self.t_completed is not None

    # -- the notification handler -------------------------------------------- #

    def __call__(self, msg: Dict[str, Any]) -> None:
        method = str(msg.get("method", ""))
        params = msg.get("params")
        self.methods.append(method)

        if self.turn_id is None and isinstance(params, (dict, list)):
            found = find_first_string(params, ("turnId", "turn_id"))
            if found:
                self.turn_id_path, self.turn_id = found

        lowered = method.lower()
        if "delta" in lowered:
            found = find_first_string(params, DELTA_TEXT_KEYS) if params is not None else None
            if found is None:
                warn("delta notification with no text field: " + compact(msg, 160))
                return
            path, value = found
            if REASONING_RX.search(lowered):
                # Chain-of-thought. Counted and named, never concatenated into
                # the answer and never allowed to set the reported TTFT.
                if self.reasoning_method is None:
                    self.reasoning_method = method
                self.reasoning_count += 1
                self.reasoning_chunks.append(value)
                return
            if method not in self.by_method:
                self.by_method[method] = []
                self.delta_order.append(method)
                self.first_at[method] = time.monotonic()
                self.text_path[method] = path
            self.by_method[method].append(value)
            if self.echo:
                sys.stdout.write(value)
                sys.stdout.flush()
            return

        if TURN_END_RX.match(method) and not ITEM_SCOPED_RX.search(lowered):
            self.t_completed = time.monotonic()
            self.completed_method = method
            self.completed_message = msg
            if ITEM_FAIL_RX.search(lowered):
                self.failed_message = msg
            return

        if ITEM_END_RX.search(lowered):
            # Item lifecycle, not the end of the turn. Kept visible so drift
            # between this build and PLAN 4.4 stays reportable.
            if method not in self.item_events:
                self.item_events.append(method)
            return

        if ITEM_FAIL_RX.search(lowered):
            # An item-level error does not end the turn either.
            if method not in self.item_events:
                self.item_events.append(method)
            if self.item_error_message is None:
                self.item_error_message = msg


TERMINAL_STATUS_RX = re.compile(
    r"^(completed|complete|finished|done|failed|error|errored|aborted|interrupted|"
    r"cancelled|canceled|stopped)$",
    re.IGNORECASE,
)


def find_turn_status(result: Any) -> Optional[Tuple[str, str]]:
    """A terminal status carried by a turn/start RESPONSE, if it carries one.

    PLAN 4.4 names `turn/completed{turn.status}` as a notification, but marks the
    whole Codex shape UNVERIFIED, and run_turn's own comment anticipates the
    alternative in so many words: the response may be the ack or the whole turn.
    A build that returns the terminal status there would otherwise be reported as
    "no turn-scoped completion event arrived" and would fail the M0 acceptance
    line (PLAN 7) on a run where text did stream on the user's plan.

    The `turn.status` path PLAN 4.4 names wins; any other terminal-looking
    `status`/`state` leaf is the fallback. A non-terminal value ("in_progress")
    is not a completion signal and returns None.
    """
    if result is None:
        return None
    candidates: List[Tuple[str, str]] = []
    for path, value in walk(result):
        leaf = path.split(".")[-1].split("[")[0].lower()
        if leaf in ("status", "state") and isinstance(value, str) and value:
            candidates.append((path, value))
    terminal = [(p, v) for p, v in candidates if TERMINAL_STATUS_RX.match(v)]
    if not terminal:
        return None
    for path, value in terminal:
        if path.lower().endswith("turn.status"):
            return path, value
    return terminal[0]


def run_turn(
    server: AppServer,
    thread_id: Any,
    prompt: str,
    effort: Optional[str],
    echo: bool,
    timeout: float,
    findings: Dict[str, Any],
) -> Tuple[Optional[TurnWatcher], Optional[Reply], Optional[str]]:
    """Start a turn and stream it. Returns (watcher, reply, accepted variant)."""
    watcher = TurnWatcher(echo=echo)
    reply: Optional[Reply] = None
    accepted: Optional[str] = None

    attempts = 0
    for label, params in turn_variants(thread_id, guard_user_text(prompt), effort):
        watcher = TurnWatcher(echo=echo)
        attempts += 1
        findings["turn_start_attempts"] = attempts
        rid = server.send_request(M_TURN_START, params)
        try:
            reply = server.await_reply(rid, timeout, watcher)
        except SpikeError as exc:
            warn(str(exc))
            return watcher, None, None
        if reply.ok:
            accepted = label
            break
        if reply.invalid_params:
            warn("{0} rejected turn/start ({1}); trying the next shape".format(label, reply.error_text))
            continue
        if reply.method_not_found:
            # No fallback probing here: every probe that is NOT rejected spends a
            # real turn on the user's plan. Report the drift instead.
            warn("this build does not recognise {0} - protocol drift from PLAN 4.4".format(M_TURN_START))
            findings["turn_start_method"] = "NOT RECOGNISED by this build"
            return watcher, reply, None
        # A generic failure. It was not a shape rejection, so "rejected in every
        # shape tried" would be wrong on two counts; the caller reports the text
        # verbatim, and treats an auth failure as "sign in", not as drift.
        warn("turn/start failed: " + reply.error_text)
        findings["turn_start_error"] = reply.error_text
        return watcher, reply, None

    if accepted is None:
        return watcher, reply, None

    # The response may be the ack or the whole turn; keep pumping either way.
    # `watcher.completed` is turn-scoped, so item lifecycle events cannot end
    # this early; the pump's own `timeout` is the hard stop for a build that
    # never sends a turn-scoped terminal event, and the caller reports that as
    # "no turn-scoped completion event observed" rather than guessing one.
    if not watcher.completed:
        server.pump(timeout, watcher, stop=lambda: watcher.completed)
    return watcher, reply, accepted


# --------------------------------------------------------------------------- #
# Reporting
# --------------------------------------------------------------------------- #


def print_notification_table(server: AppServer) -> None:
    if not server.notification_stats:
        say("  (no notifications were received at all)")
        return
    say("  {0:<44} {1:>5}  {2}".format("notification method (as sent by the server)", "n", "params"))
    say("  " + "-" * 96)
    for method in sorted(server.notification_stats):
        stat = server.notification_stats[method]
        keys = sorted(stat["param_keys"])
        shown = ", ".join(keys[:6]) + (", ..." if len(keys) > 6 else "")
        say("  {0:<44} {1:>5}  {2}".format(method[:44], stat["count"], shown))


def print_summary(findings: Dict[str, Any], server: Optional[AppServer]) -> None:
    section("SUMMARY - paste into docs/ENGINES.md 5.2 and 5.3")
    say("")
    say("  binary           : {0}  ({1})".format(findings.get("codex_path"), findings.get("found_via")))
    say("  version          : {0}".format(findings.get("codex_version")))
    say("  auth layout      : {0}   CODEX_HOME={1}".format(findings.get("layout"), findings.get("home_dir")))
    say("  transcript       : {0}".format(findings.get("fixture")))
    say("  billed to        : {0}".format(findings.get("billed_to", "not reached")))
    say("")
    say("  Q1  handshake          : {0}".format(findings.get("q1", "not reached")))
    say("  Q2  device-code login  : {0}".format(findings.get(
        "q2",
        "UNANSWERED - deferred to M4. ENGINES 5.2 Q2 stays TODO. This run did "
        "not call account/login/start; rerun with --probe-login while signed "
        "out to answer it here.")))
    say("  Q3  model/list         : {0}".format(findings.get("q3", "not reached")))
    say("  Q4  streaming turn     : {0}".format(findings.get("q4", "not reached")))
    say("  Q5  turn/interrupt     : {0}".format(findings.get("q5", "not reached")))
    say("  Q6  tools off?         : {0}".format(findings.get("q6", "not reached")))
    say("  Q7a developerInstr.    : {0}".format(findings.get("q7_dev", "not reached")))
    say("  Q7b base instructions  : {0}".format(findings.get("q7_base", "not probed")))
    say("  Q8  --ignore-user-config on app-server : {0}".format(findings.get("q8", "not reached")))
    say("  Q8  disk (CODEX_HOME diff) : {0}".format(findings.get("q8_disk", "not reached")))
    say("  Q9  isolated CODEX_HOME: {0}".format(findings.get("q9", "not reached")))
    say("  Q10 field casing       : {0}".format(findings.get("q10", "not reached")))
    say("  Q11 rate limits        : {0}".format(findings.get("q11", "not reached")))
    say("  Q12 codex exec --json  : out of scope for this script (app-server only)")
    if server is not None and server.protocol_errors:
        say("")
        say("  server-level JSON-RPC errors (id=null), i.e. messages this build")
        say("  rejected outright - part of the Q1 answer:")
        for msg in server.protocol_errors[:5]:
            say("    " + compact(msg.get("error"), 200))

    section("OPEN QUESTIONS FROM PLAN 4.4 - explicit answers")
    say("")
    say("  1. Does --ignore-user-config apply to `codex app-server`?  (ENGINES U2/S13)")
    say("     {0}".format(findings.get("a_ignore_user_config", "UNANSWERED - the run did not get that far")))
    say("")
    say("  2. Are custom base instructions accepted or rejected?  (ENGINES U3)")
    say("     {0}".format(findings.get("a_base_instructions", "UNANSWERED - rerun with --probe-base-instructions")))
    say("")
    say("  3. What are the real notification names?  (ENGINES U4/S14)")
    if server is not None:
        print_notification_table(server)
    else:
        say("     UNANSWERED - no session")
    say("     expected by PLAN 4.4: item/agentMessage/delta, turn/completed")
    say("     observed for text  : {0}".format(findings.get("a_delta_name", "none observed")))
    say("     observed for end   : {0}".format(findings.get("a_completed_name", "none observed")))
    say("     other delta streams: {0}".format(findings.get("a_other_deltas", "none observed")))
    say("     item-level events  : {0}".format(findings.get("a_item_events", "none observed")))
    say("")
    say("  4. What does the rate-limit payload contain?")
    say("     {0}".format(findings.get("a_rate_limits", "UNANSWERED - the run did not get that far")))

    section("AUTH LAYOUT COMPARISON (PLAN 4.4 a/b) - one column per run")
    say("")
    say("  {0:<34} {1:<20} {2}".format("", "(a) shared ~/.codex", "(b) isolated CODEX_HOME"))
    layout = findings.get("layout")
    this_col, other_col = (1, 2) if layout == "shared" else (2, 1)

    def row(label: str, value: str) -> None:
        cells = ["not run", "not run"]
        cells[this_col - 1] = value[:20]
        say("  {0:<34} {1:<20} {2}".format(label, cells[0], cells[1]))

    row("sign-in preserved", findings.get("layout_signed_in", "?"))
    row("user config loaded", findings.get("layout_user_config", "?"))
    row("auth.json in that home", findings.get("layout_auth_file", "?"))
    row("config.toml in that home", findings.get("layout_config_file", "?"))
    row("prompt text on disk", findings.get("layout_prompt_on_disk", "?"))
    say("")
    say("  user config, in full: {0}".format(
        findings.get("layout_user_config_detail", "not determined")))
    say("  disk check, in full : {0}".format(
        findings.get("q8_disk", "not run - the run did not get that far")))
    other = "isolated" if layout == "shared" else "shared"
    say("  Fill the other column with:  python3 Tools/spike-codex.py --execute --home {0}".format(other))
    say("")
    say("  Decision rule (ENGINES 4.3): prefer (a); choose it only if BOTH hold.")
    say("    1. This run showed that no user config, MCP server, hook or plugin")
    say("       reached the session. An UNDETERMINED verdict fails this condition:")
    say("       a server that never echoes its loaded configuration is not evidence")
    say("       of isolation, and neither is a home with nothing in it to load -")
    say("       the user can add MCP servers or hooks the week after this run.")
    say("    2. After a full turn, no prompt or response text appeared anywhere")
    say("       under CODEX_HOME (sessions/, rollouts/, history*, log/, tmp/),")
    say("       established by the before/after diff above.")
    say("  If either condition is unmet, not run, or undetermined, choose (b).")

    section("ACCEPTANCE (PLAN 7 / ENGINES 5)")
    say("")
    say("  streamed text on the user's plan : {0}".format(findings.get("acceptance", "NO - not reached")))
    say("  characters streamed              : {0}".format(findings.get("acceptance_chars", 0)))
    say("  turn-scoped completion event     : {0}".format(
        findings.get("a_completed_name", "none observed")))
    say("  billed to                        : {0}".format(findings.get("billed_to", "UNDISCLOSED")))

    if findings.get("decisions"):
        section("DECISIONS THIS SCRIPT MADE (confirm or overrule)")
        for d in findings["decisions"]:
            say("  - " + d)

    say("")
    say("  Transcript: {0}".format(findings.get("fixture")))
    say("  It is git-ignored (Tools/fixtures/*.local.*). Scrub it by hand before")
    say("  copying anything into Tools/fixtures/<name>.jsonl for the M4 tests.")
    say("")


# --------------------------------------------------------------------------- #
# Dry run
# --------------------------------------------------------------------------- #


def do_dry_run(args: argparse.Namespace, codex_path: Optional[str], home_dir: Path,
               codex_home: Optional[Path], cwd: Path, fixture: Path) -> int:
    section("DRY RUN (the default) - nothing is executed, nothing is sent")
    say("")
    say("  This is what --execute would do. It has NOT been done.")
    say("")
    say("  Why this is the default (docs/ENGINES.md 4.7): executing `codex` on")
    say("  this machine raises a blocking security dialog, repeatedly. The cause")
    say("  is unidentified (U9) and is NOT quarantine - there is no")
    say("  com.apple.quarantine attribute (S10) - so no xattr check, signature")
    say("  check or spctl result lifts this. The one thing that does: the user")
    say("  states that running codex no longer raises the dialog. Only then pass")
    say("  --execute. ENGINES 5.2 also needs a completed sign-in first (S11).")
    say("")
    say("  codex binary   : {0}".format(codex_path or "NOT FOUND (that is fine here)"))
    say("  version check  : skipped (this path never executes codex)")
    say("  CODEX_HOME     : {0}".format(codex_home if codex_home else "(inherited: {0})".format(home_dir)))
    say("  thread cwd     : {0}".format(cwd))
    say("  transcript     : {0}".format(fixture))
    say("  run nonce      : {0} (in the default prompt; the CODEX_HOME diff looks for it)".format(
        RUN_NONCE))
    argv = [codex_path or "codex", "app-server"]
    if args.ignore_user_config:
        argv.append("--ignore-user-config")
    say("")
    say("  spawn: " + " ".join(shlex.quote(a) for a in argv))
    env = child_env(codex_home)
    removed = env.get("_GLINT_REMOVED", "")
    say("  env  : inherited, minus [{0}], plus GLINT_SPIKE=1{1}".format(
        removed or "nothing", ", CODEX_HOME" if codex_home else ""))

    say("")
    say("  1. -> " + compact({"jsonrpc": "2.0", "id": 1, "method": M_INITIALIZE,
                              "params": {"clientInfo": CLIENT_INFO}}, 400))
    say("  2. -> " + compact({"jsonrpc": "2.0", "method": N_INITIALIZED}))
    say("  3. -> " + compact({"jsonrpc": "2.0", "id": 2, "method": M_ACCOUNT_READ}))
    say("  4. -> " + compact({"jsonrpc": "2.0", "id": 3, "method": M_MODEL_LIST}))
    say("")
    say("  5. two unknown-field controls (cost no usage), to find out whether this")
    say("     build rejects params it does not know. If it accepts them, then")
    say("     'accepted' proves nothing about the fields below. They are separate")
    say("     facts: a build can be strict about its thread/start struct and still")
    say("     take any key inside a free-form `config` map - and `config` is where")
    say("     the fields Q6 and Q10 turn on actually live.")
    say("     -> " + compact({"jsonrpc": "2.0", "id": 4, "method": M_THREAD_START,
                              "params": {"cwd": str(cwd), "sandbox": "read-only",
                                         "approvalPolicy": "never", "ephemeral": True,
                                         UNKNOWN_FIELD_PROBE: True}}, 300))
    say("     -> " + compact({"jsonrpc": "2.0", "id": 5, "method": M_THREAD_START,
                              "params": {"cwd": str(cwd), "sandbox": "read-only",
                                         "approvalPolicy": "never", "ephemeral": True,
                                         "config": {UNKNOWN_FIELD_PROBE: True}}}, 300))
    say("")
    say("  6. thread/start attempts, in order (first accepted one wins):")
    for label, params, carries in thread_variants(cwd, args.model):
        say("     - {0}  [tool-disabling config: {1}]".format(
            label, "yes" if carries else "NO - diagnostic only, no turn runs on it"))
        say(block(j(params), "       "))
    say("")
    say("  7. turn/start attempts, in order:")
    for label, params in turn_variants("<threadId>", guard_user_text(args.prompt), args.effort):
        say("     - {0}: {1}".format(label, compact(params, 300)))
    say("")
    say("  8. interrupt (PLAN 4.4 names no params for it, so these are guesses,")
    say("     sent in the casing turn/start accepted and retried on invalid_params):")
    say("     -> " + compact(
        {"jsonrpc": "2.0", "id": "n", "method": M_TURN_INTERRUPT,
         "params": {"threadId": "<threadId>", "turnId": "<turnId if observed>"}}))
    say("     then, only if that is rejected for its shape: the other casing,")
    say("     then the thread id alone, then the turn id alone.")
    say("     then one tiny follow-up turn on the SAME thread, which is how the")
    say("     'state the thread is left in' half of ENGINES 5.2 Q5 is measured.")
    say("  9. -> " + compact({"jsonrpc": "2.0", "id": "n", "method": M_RATE_LIMITS}))
    say(" 10. CODEX_HOME diff: snapshot {0} before the spawn, close the".format(home_dir))
    say("     app-server and wait for it to exit, then snapshot again so writes")
    say("     made at shutdown are included, and scan every new or grown file")
    say("     for {0}.".format(RUN_NONCE))
    if args.probe_login:
        say("")
        say("  --probe-login (only if account/read says you are signed OUT):")
        say("     -> " + compact({"jsonrpc": "2.0", "id": "n", "method": M_LOGIN_START,
                                  "params": {"mode": "device_code"}}))
        say("     then, only if that is rejected for its shape: {0}.".format(
            compact({"deviceCode": True})))
        say("     Every variant names the device-code flow: no unparameterised")
        say("     login is ever sent, because that would start this build's")
        say("     DEFAULT flow (browser + localhost callback) and could land a")
        say("     completed sign-in in your own CODEX_HOME.")
        say("     The reply must carry BOTH a user code and a verification URL or")
        say("     the app-server is closed at once and Q2 is reported unanswered.")
        say("     Only those two fields' values are printed; every other field is")
        say("     named but not shown. The transcript is redacted while this runs")
        say("     (and so is the --debug echo), and no credential is read or stored.")
    say("")
    say("  Fallback method names probed only on -32601:")
    for primary, alts in METHOD_FALLBACKS.items():
        say("     {0:<28} -> {1}".format(primary, ", ".join(alts)))
    say("")
    say("  Nothing above has been sent and `codex` has not been executed.")
    say("  Pass --execute to run it for real - see the note at the top of this output.")
    say("")
    return 0


# --------------------------------------------------------------------------- #
# The run
# --------------------------------------------------------------------------- #


def run(args: argparse.Namespace) -> int:
    findings: Dict[str, Any] = {"decisions": []}

    layout, codex_home, home_dir = resolve_home(args.home)
    findings["layout"] = layout
    findings["home_dir"] = str(home_dir)

    fixture = (
        Path(args.fixture).expanduser()
        if args.fixture
        else REPO_ROOT / "Tools/fixtures" / "codex-app-server-{0}.local.jsonl".format(layout)
    )

    # Discovery executes nothing; the version check is the first execution.
    # It comes BEFORE the temp directory is created: `--execute` on a machine
    # without codex re-raises here, out of run() and past both cleanup paths,
    # which used to leave an empty glint-spike-cwd-* behind on every such run.
    codex_path: Optional[str] = None
    found_via = "-"
    try:
        codex_path, found_via = locate_codex(args.codex)
    except SpikeError:
        if args.execute:
            raise

    cwd_tmp: Optional[str] = None
    if args.cwd:
        cwd = Path(args.cwd).expanduser()
        cwd.mkdir(parents=True, exist_ok=True)
    else:
        cwd_tmp = tempfile.mkdtemp(prefix="glint-spike-cwd-")
        cwd = Path(cwd_tmp)

        def _remove_cwd_tmp(path: str = cwd_tmp) -> None:
            try:
                os.rmdir(path)
            except OSError:
                pass

        # Belt and braces for the paths between here and the main try/finally.
        atexit.register(_remove_cwd_tmp)

    # The dry run is the DEFAULT. Executing `codex` on this machine raises a
    # blocking security dialog (ENGINES 4.7), so nothing is executed - not
    # `--version`, not `app-server` - unless --execute is passed deliberately,
    # after the user has said the dialog no longer appears. A docstring is not a
    # guard: the default invocation has to be the safe one.
    if not args.execute:
        try:
            return do_dry_run(args, codex_path, home_dir, codex_home, cwd, fixture)
        finally:
            if cwd_tmp:
                try:
                    os.rmdir(cwd_tmp)
                except OSError:
                    pass

    if codex_path is None:  # unreachable: locate_codex raises instead
        raise SpikeError("codex binary could not be located", 2)

    # The isolated home is created HERE, after the --execute gate: a run that
    # prints "nothing is executed, nothing is sent" must also write nothing.
    if codex_home is not None:
        create_isolated_home(codex_home)
    findings["codex_path"] = codex_path
    findings["found_via"] = found_via
    findings["fixture"] = str(fixture)

    section("1. binary")
    say("  path    : {0}  ({1})".format(codex_path, found_via))
    version = codex_version(codex_path)
    findings["codex_version"] = version
    say("  version : {0}".format(version))
    if "0.155.1" not in version:
        warn("PLAN 4.4 pins 0.155.1; this is a different build, so a protocol")
        warn("difference found here may be a version difference, not a plan error.")

    home_info = inspect_home(home_dir)
    say("  home    : {0}  ({1})".format(home_dir, "exists" if home_info["exists"] else "does not exist"))
    if home_info["entries"]:
        say("            contains: {0}".format(", ".join(home_info["entries"][:12])))
    findings["layout_auth_file"] = "yes" if home_info["has_auth_json"] else "no"
    findings["layout_config_file"] = "yes" if home_info["has_config_toml"] else "no"
    if home_info["config_tables"]:
        say("            config.toml tables: {0}".format(", ".join(home_info["config_tables"])))

    # Taken for BOTH layouts, before anything is spawned. Shared is exactly the
    # layout where a write lands in the user's own home, and ENGINES 5.2 Q8 asks
    # for this measurement by name (resolves U11).
    home_before = snapshot_home(home_dir)
    say("  files   : {0} under {1} before the run".format(len(home_before), home_dir))
    nonce = RUN_NONCE if RUN_NONCE in args.prompt else ""
    if not nonce:
        warn("the prompt does not carry this run's nonce (custom --prompt), so the")
        warn("disk check can only compare file names, not content.")

    rec = Recorder(fixture)
    # The transcript is opened in append mode, so several runs can share a file;
    # this record is the separator between them.
    rec.write("meta", note="glint {0} started {1} layout={2} codex={3} version={4}".format(
        PROG, time.strftime("%Y-%m-%dT%H:%M:%S"), layout, codex_path, version))
    rec.write("meta", msg={"home": home_info})

    env = child_env(codex_home)
    removed = env.pop("_GLINT_REMOVED", "")
    if removed:
        findings["decisions"].append(
            "Removed {0} from the child environment so the turn is billed to the "
            "ChatGPT subscription, mirroring what PLAN 4.3 does for Claude. PLAN 4.4 "
            "does not state this; confirm it is what you want.".format(removed)
        )

    argv = [codex_path, "app-server"]
    used_ignore_flag = args.ignore_user_config
    if used_ignore_flag:
        argv.append("--ignore-user-config")

    server = AppServer(argv, env, rec, args.debug, cwd)

    # The child runs in its own session (start_new_session=True), so it never
    # receives the terminal's SIGINT/SIGHUP, and atexit does not run on SIGTERM
    # or SIGHUP. Without these handlers, closing the terminal window during one
    # of the long timeouts orphans `codex app-server` holding the user's ChatGPT
    # session. `current` is a box so the post-respawn instance is the one closed.
    current: Dict[str, Optional[AppServer]] = {"server": server}
    previous_handlers: Dict[int, Any] = {}

    def _teardown(signum: int, _frame: Any) -> None:
        srv = current.get("server")
        if srv is not None:
            srv.close()
        sys.exit(128 + signum)

    for _sig in (signal.SIGTERM, signal.SIGHUP):
        try:
            previous_handlers[_sig] = signal.signal(_sig, _teardown)
        except (ValueError, OSError, AttributeError):  # not the main thread / no such signal
            pass

    def respawn_without_ignore_flag() -> AppServer:
        srv = AppServer([codex_path, "app-server"], env, rec, args.debug, cwd)
        current["server"] = srv
        srv.start()
        return srv

    exit_code = 0
    try:
        section("2. spawn + handshake")
        say("  $ " + " ".join(shlex.quote(a) for a in argv))
        server.start()

        # --ignore-user-config demonstrably exists for `codex exec` (S13) but has
        # never been shown to apply to app-server (U2). If the ARGUMENT PARSER
        # rejects it the process dies at once - but so does a process killed by
        # the security dialog (ENGINES 4.7), a missing dylib, a panic or a fatal
        # auth error. Only an argument error may be reported as "rejected", and
        # only an argument error justifies a second execution of the binary.
        if used_ignore_flag and server.proc is not None:
            try:
                server.proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                pass
            if server.exited:
                server.drain_stderr()
                tail = server.stderr_tail(6)
                code = server.proc.returncode if server.proc else "?"
                # The stderr has to name THIS flag. ARG_ERROR_RX alone also
                # matches "unrecognized subcommand 'app-server'" and a bare usage
                # banner, i.e. an older or partial install - and on that stderr
                # the two things below would both be wrong: a false Q8 finding
                # pasted into ENGINES, and a second execution of the binary.
                if ARG_ERROR_RX.search(tail) and IGNORE_USER_CONFIG_RX.search(tail):
                    findings["q8"] = "app-server REJECTED --ignore-user-config"
                    findings["a_ignore_user_config"] = (
                        "NO - `codex app-server --ignore-user-config` is rejected by "
                        "the argument parser and the process exits immediately "
                        "(exit {0}): {1}. Layout (a) therefore cannot rely on it; the "
                        "per-thread config map is the only isolation left, which pushes "
                        "the decision toward layout (b).".format(code, tail)
                    )
                    warn("app-server rejected --ignore-user-config; respawning without it")
                    server.close()
                    argv = [codex_path, "app-server"]
                    used_ignore_flag = False
                    server = respawn_without_ignore_flag()
                else:
                    findings["q8"] = (
                        "UNDETERMINED - the process died at startup and stderr does not "
                        "name --ignore-user-config (exit {0}): {1}".format(code, tail)
                    )
                    raise SpikeError(
                        "codex app-server exited immediately (exit {0}) and stderr does "
                        "not name --ignore-user-config: {1}. Not respawning - on this "
                        "machine an execution attempt can raise a security dialog "
                        "(ENGINES 4.7), and nothing here shows the flag was the "
                        "cause.".format(code, tail),
                        1,
                    )

        def do_handshake(srv: AppServer) -> Reply:
            try:
                reply = srv.request(
                    M_INITIALIZE, {"clientInfo": CLIENT_INFO}, timeout=HANDSHAKE_TIMEOUT
                )
            except SpikeError as exc:
                raise SpikeError("handshake failed: {0}".format(exc), 4)
            if not reply.ok:
                raise SpikeError(
                    "initialize failed: {0} (stderr: {1})".format(
                        reply.error_text or "no result", srv.stderr_tail()
                    ),
                    4,
                )
            return reply

        try:
            init_reply = do_handshake(server)
        except SpikeError:
            # A build whose parser rejects the flag but takes longer than 2 s to
            # die (or dies only after the first write) lands here. The stderr we
            # already captured answers Q8; reporting it as "not reached" would
            # close an answerable question as unanswered.
            tail = server.stderr_tail(6)
            if (
                used_ignore_flag
                and ARG_ERROR_RX.search(tail)
                and IGNORE_USER_CONFIG_RX.search(tail)
            ):
                findings["q8"] = "app-server REJECTED --ignore-user-config"
                findings["a_ignore_user_config"] = (
                    "NO - the handshake failed and stderr names the argument: {0}. "
                    "Layout (a) cannot rely on the flag; the per-thread config map is "
                    "the only isolation left, which pushes the decision toward layout "
                    "(b).".format(tail)
                )
                warn("app-server rejected --ignore-user-config; respawning without it")
                server.close()
                argv = [codex_path, "app-server"]
                used_ignore_flag = False
                server = respawn_without_ignore_flag()
                init_reply = do_handshake(server)
            else:
                if used_ignore_flag:
                    findings["q8"] = (
                        "UNDETERMINED - the handshake failed and stderr does not name "
                        "--ignore-user-config: {0}".format(tail)
                    )
                raise
        say("  initialize ok in {0:.2f}s".format(init_reply.elapsed))
        say(block(j(init_reply.result)))
        server.notify(N_INITIALIZED)
        findings["q1"] = "initialize + {0} accepted in {1:.2f}s; result keys: {2}".format(
            N_INITIALIZED,
            init_reply.elapsed,
            ", ".join(sorted(init_reply.result.keys())) if isinstance(init_reply.result, dict) else type(init_reply.result).__name__,
        )
        if server.protocol_errors:
            findings["q1"] += "; {0} server-level JSON-RPC error(s) with id=null: {1}".format(
                len(server.protocol_errors),
                compact(server.protocol_errors[0].get("error"), 160),
            )

        if used_ignore_flag:
            findings["q8"] = "app-server accepted --ignore-user-config on the command line"
            findings["a_ignore_user_config"] = (
                "The flag is ACCEPTED by `codex app-server` (the process started and "
                "completed the handshake with it). Whether it is HONOURED is the "
                "separate question below: compare the config.toml tables listed for "
                "this home against anything the session reports."
            )
        elif args.ignore_user_config is False:
            findings["q8"] = "not tested (--no-ignore-user-config was passed)"
            findings["a_ignore_user_config"] = "not tested this run (--no-ignore-user-config)"

        # ---- 3. account ------------------------------------------------- #
        section("3. account")
        acct_method, acct = server.request_with_fallbacks(M_ACCOUNT_READ)
        if acct.method_not_found:
            raise SpikeError(
                "cannot read account status: {0} and every fallback returned "
                "'method not found' - the protocol has drifted from PLAN 4.4".format(M_ACCOUNT_READ),
                5,
            )
        if not acct.ok:
            raise SpikeError("{0} failed: {1}".format(acct_method, acct.error_text), 3)
        say("  {0} ->".format(acct_method))
        say(block(j(acct.result)))

        # How this turn will be billed. The acceptance criterion is that the
        # spike streams text "on the user's plans" (PLAN 2.1), and an
        # ~/.codex/auth.json created by `codex login --api-key` would pass every
        # signed-in check here while the turn is billed to API credits.
        # Stripping OPENAI_API_KEY from the child env does not cover that.
        billing, mode_evidence = account_billing_mode(acct.result)
        findings["billed_to"] = billing
        findings["auth_mode"] = "; ".join(mode_evidence) or "no auth-mode field in the payload"
        say("  billed to: {0}".format(billing))
        if mode_evidence:
            for line in mode_evidence[:6]:
                say("    " + line)
        if billing != "ChatGPT subscription":
            warn("this run cannot be shown to be on the ChatGPT SUBSCRIPTION ({0}).".format(billing))
            warn("PLAN 2.1's sanctioned path is a subscription sign-in through Codex's")
            warn("own binary; an API-key session measures something the product does not do.")

        signed_in = account_is_signed_in(acct.result)
        findings["layout_signed_in"] = {True: "yes", False: "no", None: "undisclosed"}[signed_in]
        if signed_in is False:
            if args.probe_login:
                section("3b. account/login/start (device code) - ENGINES 5.2 Q2")
                findings["q2"] = probe_login(server, rec, args.login_observe)
            else:
                # Signed out is the ONLY state in which Q2 can be captured: the
                # instructions below end with a working sign-in, after which
                # asking for a device code means asking to sign in again. Say so
                # before the user acts on them (S11: ~/.codex has no auth.json
                # today, so this is that one moment).
                say("")
                warn("You are signed out. That is the only state in which ENGINES 5.2")
                warn("Q2 (the account/login/start device-code shape) can be captured -")
                warn("after you sign in, asking for a device code means asking to sign")
                warn("in again. To answer Q2, rerun with --probe-login BEFORE you do")
                warn("anything below:")
                warn("    python3 Tools/spike-codex.py --execute --home {0} --probe-login".format(
                    args.home))
            print_signin_instructions(acct.result, layout, codex_home)
            findings["q4"] = "not run (not signed in)"
            findings["layout_user_config"] = "no session"
            findings["layout_user_config_detail"] = (
                "not determined: the run stopped at the sign-in check")
            return 3  # the summary is printed by the finally block below
        if signed_in is None:
            warn("the account payload does not say plainly whether you are signed in; continuing")

        # ---- 4. models ---------------------------------------------------- #
        section("4. models")
        models_method, models = server.request_with_fallbacks(M_MODEL_LIST)
        if models.ok:
            say("  {0} ->".format(models_method))
            say(block(j(models.result, limit=2500)))
            ids = [v for p, v in walk(models.result) if p.split(".")[-1].split("[")[0] in ("id", "slug", "name") and isinstance(v, str)]
            findings["q3"] = "{0} -> {1} model id-ish values: {2}".format(
                models_method, len(ids), ", ".join(ids[:10]) or "(none found at id/slug/name)")
        else:
            warn("{0} failed: {1}".format(models_method, models.error_text))
            findings["q3"] = "{0} failed: {1}".format(models_method, models.error_text)

        # ---- 5. thread ---------------------------------------------------- #
        section("5. thread/start - pure text generation")
        # Free positive controls first: a thread/start costs no usage, and if this
        # build accepts a key no build can know, then "camelCase accepted" says
        # nothing about whether `config` and `disabledPluginIds` were understood
        # or silently dropped (ENGINES 5.2 Q10).
        #
        # Two of them, because they test different structs. The fields Q6 and Q10
        # actually turn on (`features.web_search`, `tools`, `mcp_servers`) are
        # nested inside `config`, and a Rust build can deny unknown fields on its
        # thread/start request struct while still taking a free-form config map -
        # the usual shape for a TOML override bag. Top-level strictness is
        # therefore not evidence about the `config` sub-keys.
        unknown_rejected = probe_unknown_field_tolerance(server, cwd, args.model)
        nested_unknown_rejected = probe_unknown_field_tolerance(
            server, cwd, args.model, nested=True
        )

        thread_id, thread_reply, thread_label, thread_params_sent, tools_config_sent, id_path = (
            start_thread(server, cwd, args.model, findings, layout, codex_home)
        )
        say("  parameters sent ({0}):".format(thread_label))
        say(block(j(thread_params_sent)))
        say("  response:")
        say(block(j(thread_reply.result)))
        say("  thread id read from: params.{0}".format(id_path))
        strictness = {
            True: "REJECTS unknown fields",
            False: "ACCEPTS unknown fields (they are ignored)",
            None: "inconclusive",
        }
        config_claim = (
            "The `config` map's contents were understood rather than silently "
            "dropped: the nested control was rejected too."
            if nested_unknown_rejected is True
            else
            "The `config` map's CONTENTS remain UNVERIFIED: an unknown key nested "
            "inside `config` was {0}, so `features.web_search`, `tools` and "
            "`mcp_servers` may have been dropped without complaint - which is "
            "precisely what the M4 invariant would rest on.".format(
                "accepted" if nested_unknown_rejected is False else
                "not conclusively rejected")
        )
        findings["q10"] = (
            "thread/start accepted: {0}. Control probes - top level: {1}; inside the "
            "`config` map: {2}. {3}"
        ).format(
            thread_label,
            strictness[unknown_rejected],
            strictness[nested_unknown_rejected],
            config_claim,
        )
        findings["q10_nested_control"] = strictness[nested_unknown_rejected]

        # `sent=` is what separates a disclosure from an echo. Without it a build
        # that simply reads the accepted configuration back would have its own
        # copy of our request recorded in ENGINES 5.2 Q6 as verification.
        verdict, evidence = assess_tool_state(thread_reply.result, sent=thread_params_sent)
        if verdict == "on":
            for line in evidence:
                warn(line)
            findings["q6"] = "REFUSED: the server reports something enabled or weaker " \
                             "than requested - " + "; ".join(evidence[-1:])
            raise SpikeError(
                "the thread reports tools/web search/MCP enabled, or a sandbox or "
                "approval policy weaker than we asked for; refusing to send a turn "
                "(PLAN 11, hard rule 2). See the transcript.",
                5,
            )
        if verdict == "off":
            say("  tool state: capabilities disclosed and empty/off ->")
            for line in evidence:
                say("    " + line)
            findings["q6"] = (
                "confirmed off in the thread/start response - tools/MCP/plugins/web "
                "search were themselves disclosed as empty or false, and at least one "
                "of those values is NOT a copy of what we sent: " + "; ".join(evidence[:4])
            )
        elif verdict == "echo":
            warn("the thread/start response only echoes the configuration we sent.")
            warn("Every capability key in it is our own request read back, so it is")
            warn("not an independent disclosure about the thread (ENGINES 4.2).")
            for line in evidence:
                say("    " + line)
            findings["q6"] = (
                "ECHO ONLY: every capability key in the thread/start response is "
                "identical to the value we submitted, so this response verifies "
                "nothing about the thread - it is our own request read back. The M4 "
                "invariant still needs a server-originated capability event. "
                "Evidence: " + "; ".join(evidence[:4])
            )
        else:
            warn("the thread/start response does not disclose tool state at all.")
            warn("sandbox/approvalPolicy alone are NOT that disclosure: ENGINES 4.2 (S18)")
            warn("records that read-only + never means a tool call runs unprompted.")
            warn("The Swift engine needs a real capability disclosure to assert against.")
            findings["q6"] = (
                "NOT DISCLOSED: nothing in the thread/start response names tools, MCP "
                "servers, plugins or web search (sandbox/approvalPolicy do not count - "
                "ENGINES 4.2/S18). The M4 invariant cannot be based on this response; "
                "find another event or treat the request parameters as the only "
                "guarantee."
            )
        # A build that ignores unknown params weakens this evidence too: the
        # `config` keys may never have been read. Q10 carries the same caveat.
        findings["q6"] += " [unknown-field control, inside `config`: {0}]".format(
            findings["q10_nested_control"])

        # The turn gate. The last two ladder variants exist to locate the field a
        # build rejects, not to run on: without `config`/`disabledPluginIds` the
        # accepted thread may carry the user's own MCP servers and web search,
        # with approvalPolicy "never" meaning nothing would stop a tool call
        # (ENGINES 4.2/S18) - a direct breach of PLAN 11 hard rule 2.
        may_run_turn = True
        if not tools_config_sent:
            dropped = "config (features/tools web_search, mcp_servers) and disabledPluginIds"
            warn("the only accepted thread shape dropped " + dropped)
            findings["q6"] = (
                "REFUSED: no thread shape carrying the tool-disabling config was "
                "accepted ({0} was, without {1}). PLAN 4.4's `config` map needs its "
                "real wire shape before a turn is safe.".format(thread_label, dropped)
            )
            findings["q4"] = (
                "not run: the only accepted thread shape dropped the tool-disabling "
                "parameters")
            may_run_turn = False

        findings["layout_user_config"], findings["layout_user_config_detail"] = (
            user_config_verdict(home_info, thread_reply.result, init_reply.result, used_ignore_flag)
        )

        if not may_run_turn:
            raise SpikeError(
                "the accepted thread does not carry the tool-disabling configuration; "
                "refusing to run any turn on it (PLAN 11, hard rule 2). Re-run once "
                "the real wire shape of PLAN 4.4's `config` map is known.",
                5,
            )

        # ---- 6. base-instructions probe ----------------------------------- #
        if args.probe_base_instructions:
            section("6. base instructions probe (ENGINES U3)")
            findings["q7_base"], findings["a_base_instructions"] = probe_base_instructions(
                server, thread_params_sent, args
            )
            say("  " + findings["a_base_instructions"])
        else:
            findings["a_base_instructions"] = (
                "not probed this run. PLAN 4.4 keeps Codex's base prompt and puts "
                "identity/voice in developerInstructions, which WAS accepted by "
                "thread/start above. Rerun with --probe-base-instructions to test "
                "whether a custom base-instructions field is accepted at all."
            )

        # ---- 7. the turn --------------------------------------------------- #
        if args.no_turn:
            say("")
            say("  --no-turn: stopping before any model call.")
            findings["q4"] = "skipped (--no-turn)"
        else:
            section("7. streaming turn")
            say("  prompt: " + args.prompt)
            say("  ---- streamed text ----")
            watcher, turn_reply, turn_label = run_turn(
                server, thread_id, args.prompt, args.effort, True, args.turn_timeout, findings
            )
            say("")
            say("  ---- end ----")
            if turn_label is None:
                # "rejected in every shape tried" is only true when the ladder was
                # actually walked. A single generic failure - an auth error, say -
                # is one attempt that was not rejected for its shape at all.
                turn_error = findings.get("turn_start_error", "")
                if turn_error and findings.get("turn_start_attempts", 0) <= 1:
                    warn("turn/start failed on the first shape tried; see the transcript")
                    findings["q4"] = "turn/start failed: {0}".format(turn_error)
                else:
                    warn("no turn/start shape was accepted; see the transcript")
                    findings["q4"] = "turn/start rejected in every shape tried"
                if looks_like_auth_error(turn_error) or (
                    findings.get("layout_signed_in") == "undisclosed" and turn_error
                ):
                    # Not protocol drift: this reads as "who are you?". Report it
                    # as the sign-in problem it is, with the exit code that says so.
                    print_signin_instructions(acct.result, layout, codex_home)
                    raise SpikeError(
                        "turn/start failed with what reads as an authentication error: "
                        "{0}. Sign in with `codex login` (above) and run this "
                        "again.".format(turn_error),
                        3,
                    )
            else:
                ttft = (watcher.t_first - watcher.t_start) if watcher.t_first else None
                total = (watcher.t_completed - watcher.t_start) if watcher.t_completed else None
                other = ", ".join(
                    "{0} ({1} chunks)".format(m, len(watcher.by_method.get(m, [])))
                    for m in watcher.other_delta_methods
                ) or "none"
                reasoning = (
                    "{0} ({1} chunks, NOT included in the text above)".format(
                        watcher.reasoning_method, watcher.reasoning_count)
                    if watcher.reasoning_method else "none"
                )
                say("  accepted shape       : " + turn_label)
                say("  time to first token  : {0}".format("{0:.3f}s".format(ttft) if ttft else "never arrived"))
                say("  total                : {0}".format(
                    "{0:.3f}s".format(total) if total
                    else "no turn-scoped completion event observed"))
                say("  characters streamed  : {0}".format(len(watcher.text)))
                say("  delta notification   : {0} (text at params.{1}){2}".format(
                    watcher.delta_method or "none", watcher.delta_path or "-",
                    "" if watcher.answer_confirmed
                    else "  [UNCONFIRMED - the method name does not name an agent message]"))
                say("  reasoning stream     : {0}".format(reasoning))
                say("  other delta streams  : {0}".format(other))
                say("  completion event     : {0}".format(
                    watcher.completed_method or "none (turn-scoped)"))
                say("  item-level events    : {0}".format(", ".join(watcher.item_events) or "none"))

                # PLAN 4.4 names `turn/completed{turn.status}` as a notification,
                # but the shape is UNVERIFIED and the response may itself be the
                # finished turn. Look for the status in both places and say which
                # one carried it, rather than reporting "no completion" on a run
                # that completed.
                status_source = "notification" if watcher.completed_method else None
                status_found = find_turn_status(
                    watcher.completed_message.get("params")
                    if isinstance(watcher.completed_message, dict) else None
                )
                if status_found is None and turn_reply is not None and turn_reply.ok:
                    status_found = find_turn_status(turn_reply.result)
                    if status_found is not None:
                        status_source = status_source or "turn/start response"
                if status_found is not None:
                    say("  turn status          : {0} = {1}  (from the {2})".format(
                        status_found[0], status_found[1], status_source))
                    findings["turn_status"] = "{0} = {1} (from the {2})".format(
                        status_found[0], status_found[1], status_source)
                else:
                    say("  turn status          : no terminal status field found")
                if watcher.completed_message is not None:
                    say(block(j(watcher.completed_message, limit=1200)))
                elif turn_reply is not None and turn_reply.ok and status_found is not None:
                    say("  the turn/start RESPONSE carried the terminal status:")
                    say(block(j(turn_reply.result, limit=1200)))
                if watcher.item_error_message is not None:
                    say("  an item-level error was seen (it did not end the turn):")
                    say(block(j(watcher.item_error_message, limit=600)))
                findings["a_delta_name"] = "{0} with text at params.{1}{2}".format(
                    watcher.delta_method or "none observed", watcher.delta_path or "-",
                    "" if watcher.answer_confirmed
                    else " [UNCONFIRMED - method name does not name an agent message]")
                findings["a_other_deltas"] = "{0}; reasoning: {1}".format(other, reasoning)
                findings["a_item_events"] = ", ".join(watcher.item_events) or "none observed"
                if watcher.completed_method:
                    findings["a_completed_name"] = watcher.completed_method
                elif status_found is not None:
                    findings["a_completed_name"] = (
                        "no turn-scoped NOTIFICATION; the turn/start response carried "
                        "the terminal status instead ({0} = {1})".format(*status_found)
                    )
                else:
                    findings["a_completed_name"] = (
                        "no turn-level completion event observed within {0:.0f}s; "
                        "item-level events seen: {1}".format(
                            args.turn_timeout, ", ".join(watcher.item_events) or "none")
                    )
                findings["turn_shape"] = turn_label
                findings["streamed_chars"] = len(watcher.text)
                findings["answer_confirmed"] = watcher.answer_confirmed
                findings["turn_completed_event"] = watcher.completed_method
                # Either source counts as "the turn completed"; the distinction is
                # kept so the acceptance line says which one it saw.
                findings["turn_completed_source"] = status_source
                findings["q4"] = (
                    "{0}: TTFT {1}, total {2}, {3} chars, deltas via {4}, ended by {5}"
                    "{6}".format(
                        turn_label,
                        "{0:.3f}s".format(ttft) if ttft else "n/a",
                        "{0:.3f}s".format(total) if total else "n/a",
                        len(watcher.text),
                        watcher.delta_method or "none",
                        watcher.completed_method or "no turn-scoped event",
                        "; turn status: " + findings["turn_status"]
                        if findings.get("turn_status") else "",
                    )
                )
                if watcher.delta_method and watcher.delta_method != "item/agentMessage/delta":
                    warn("PLAN 4.4 expects item/agentMessage/delta; this build sends {0}".format(
                        watcher.delta_method))
                if not watcher.answer_confirmed and watcher.delta_method:
                    warn("no delta stream named an agent message, so the text above is")
                    warn("this build's first non-reasoning delta stream and may not be")
                    warn("the answer. M4 must not be built on it without confirmation.")

                # ENGINES 5.2 Q7, first half: did developerInstructions reach the
                # model? The marker is named only in DEVELOPER_INSTRUCTIONS, never
                # in the prompt, so its presence is evidence and not an echo.
                if DEVELOPER_INSTRUCTIONS_MARKER in watcher.text:
                    findings["q7_dev"] = (
                        "HONOURED: the {0}-char reply carries the marker {1}, which is "
                        "named only in developerInstructions".format(
                            len(watcher.text), DEVELOPER_INSTRUCTIONS_MARKER)
                    )
                elif watcher.text:
                    findings["q7_dev"] = (
                        "NOT visibly honoured: the marker {0} is absent from the {1}-char "
                        "reply, although developerInstructions was accepted at "
                        "thread/start. Voice parity across engines (PLAN 3.5) cannot be "
                        "assumed - take this back to the user.".format(
                            DEVELOPER_INSTRUCTIONS_MARKER, len(watcher.text))
                    )
                    warn("developerInstructions marker {0} not found in the reply".format(
                        DEVELOPER_INSTRUCTIONS_MARKER))
                else:
                    findings["q7_dev"] = "not determined: no text streamed"

            # ---- 8. interrupt ---------------------------------------------- #
            # Skipped when section 7 accepted no shape: starting another turn
            # would only produce a second rejection, and interrupting a turn that
            # never existed is not an answer to Q5.
            if args.no_interrupt:
                findings["q5"] = "skipped (--no-interrupt)"
            elif findings.get("turn_shape") is None:
                findings["q5"] = "skipped (no turn/start shape was accepted)"
            else:
                section("8. interrupt mid-stream")
                findings["q5"] = interrupt_probe(server, thread_id, args, findings)

        # ---- 9. rate limits ------------------------------------------------ #
        section("9. rate limits")
        rl_method, rl = server.request_with_fallbacks(M_RATE_LIMITS)
        if rl.ok:
            say("  {0} ->".format(rl_method))
            say(block(j(rl.result, limit=3000)))
            paths = [p for p, v in walk(rl.result) if not isinstance(v, (dict, list))]
            has_camel = any("ordinaryUsageAllowed" in p for p in paths)
            has_snake = any("ordinary_usage_allowed" in p for p in paths)
            findings["q11"] = "{0} -> keys: {1}".format(rl_method, ", ".join(paths[:24]) or "(empty)")
            findings["a_rate_limits"] = (
                "{0} returned {1} leaf fields. Full paths: {2}. "
                "'ordinary usage allowed' appears as: {3}."
            ).format(
                rl_method,
                len(paths),
                ", ".join(paths[:24]) + (", ..." if len(paths) > 24 else ""),
                "ordinaryUsageAllowed (camelCase)" if has_camel
                else "ordinary_usage_allowed (snake_case)" if has_snake
                else "NEITHER - PLAN 4.4 and S14 are both wrong about this field",
            )
        else:
            warn("{0} failed: {1}".format(rl_method, rl.error_text))
            findings["q11"] = "{0} failed: {1}".format(rl_method, rl.error_text)
            findings["a_rate_limits"] = "{0} failed: {1}".format(rl_method, rl.error_text)

        # ---- 10. what the run put on disk ---------------------------------- #
        # Run for BOTH layouts. ENGINES 4.3 makes this the second of the two
        # conditions for choosing layout (a), and shared is precisely the layout
        # where a write lands in the user's own home (Q8/Q9, U11).
        # The child is shut down FIRST. Any session, rollout, history or log file
        # Codex flushes or renames at process shutdown is written after a
        # snapshot taken while it is still running, and this diff is the whole of
        # ENGINES 4.3 condition 2 - the question of whether Glint ships a design
        # that writes the user's prompts into their own ~/.codex. Nothing after
        # section 9 needs the child: print_summary reads notification_stats and
        # protocol_errors, which survive close(), and close() is idempotent, so
        # the call in `finally` stays a no-op.
        say("")
        say("  closing app-server before the snapshot so shutdown-time writes are included")
        current["server"] = None
        server.close()  # closes stdin, waits, then SIGTERM/SIGKILL with waits
        time.sleep(0.3)  # let the filesystem settle after the child has exited

        section("10. CODEX_HOME before/after (snapshot taken after the app-server process exited)")
        after_info = inspect_home(home_dir)
        after_snapshot = snapshot_home(home_dir)
        added, changed = diff_home(home_before, after_snapshot)
        touched = added + changed
        say("  {0}".format(home_dir))
        say("  files added  : {0}".format(", ".join(added[:20]) or "none"))
        if len(added) > 20:
            say("                 ... and {0} more".format(len(added) - 20))
        say("  files changed: {0}".format(", ".join(changed[:20]) or "none"))
        if len(changed) > 20:
            say("                 ... and {0} more".format(len(changed) - 20))
        sensitive = [p for p in touched if in_sensitive_dir(p)]
        say("  under sessions/rollouts/history*/log/tmp: {0}".format(
            ", ".join(sensitive[:20]) or "none"))
        nonce_hits, not_scanned = scan_for_nonce(home_dir, touched, nonce)
        if nonce:
            say("  files containing this run's prompt nonce: {0}".format(
                ", ".join(nonce_hits) or "none"))
            if not_scanned:
                say("  not scanned  : {0}".format(", ".join(not_scanned[:10])))
        findings["layout_auth_file"] = "yes" if after_info["has_auth_json"] else "no"
        findings["layout_prompt_on_disk"] = (
            "YES" if nonce_hits else ("no" if nonce else "not checked")
        )
        if nonce_hits:
            warn("PROMPT TEXT FOUND ON DISK in: {0}".format(", ".join(nonce_hits)))
            warn("That breaks PLAN 11 hard rule 6 for this layout. ENGINES 4.3's second")
            warn("condition fails, so this layout cannot be chosen as it stands.")
            findings["q8_disk"] = (
                "PROMPT TEXT FOUND in {0} (layout: {1}). {2} file(s) added, {3} "
                "changed under {4}.".format(
                    ", ".join(nonce_hits), layout, len(added), len(changed), home_dir)
            )
        elif nonce:
            findings["q8_disk"] = (
                "no prompt text found: {0} file(s) added and {1} changed under {2} "
                "during the run ({3}); none of them contains this run's nonce. "
                "Added: {4}".format(
                    len(added), len(changed), home_dir, layout,
                    ", ".join(added[:12]) or "none")
            )
        else:
            findings["q8_disk"] = (
                "content NOT checked (a custom --prompt carried no nonce): {0} file(s) "
                "added and {1} changed under {2}. Added: {3}".format(
                    len(added), len(changed), home_dir, ", ".join(added[:12]) or "none")
            )
        findings["q8_disk"] += " (snapshot taken after the app-server process exited)"
        if layout == "isolated":
            findings["q9"] = "isolated home now contains: {0}; {1}".format(
                ", ".join(after_info["entries"]) or "(nothing)", findings["q8_disk"])
        else:
            findings["q9"] = "not tested this run (layout: shared); see the Q8 disk line"

        # ---- acceptance (PLAN 7 / ENGINES 5) -------------------------------- #
        findings["acceptance"], findings["acceptance_chars"] = acceptance_verdict(args, findings)
        if findings["acceptance"].startswith("NO") and exit_code == 0:
            exit_code = 6

    except SpikeError as exc:
        say("")
        sys.stderr.write("{0}: {1}\n".format(PROG, exc))
        exit_code = exc.exit_code
    except KeyboardInterrupt:
        say("")
        sys.stderr.write("{0}: interrupted\n".format(PROG))
        exit_code = 130
    finally:
        current["server"] = None
        server.close()
        for _sig, _handler in previous_handlers.items():
            try:
                signal.signal(_sig, _handler)
            except (ValueError, OSError, TypeError):
                pass
        if "acceptance" not in findings:
            findings["acceptance"], findings["acceptance_chars"] = acceptance_verdict(
                args, findings
            )
        print_summary(findings, server)
        rec.close()
        if cwd_tmp:
            try:
                os.rmdir(cwd_tmp)
            except OSError:
                pass

    return exit_code


def acceptance_verdict(args: argparse.Namespace, findings: Dict[str, Any]) -> Tuple[str, int]:
    """The M0 acceptance criterion: "both spikes stream text on the user's plans".

    ENGINES 5 states it and nothing in this script used to have a verdict for it,
    so a run that streamed nothing exited 0 exactly like a run that worked.
    "On the user's plans" is the second half: an API-key session measures
    something the product does not do (PLAN 2.1).
    """
    chars = int(findings.get("streamed_chars") or 0)
    # A turn-scoped notification is one way a build can report completion; the
    # other is the terminal status in the turn/start response itself, which
    # PLAN 4.4 leaves open (see find_turn_status). Either counts; the source is
    # kept in the verdict so the reader knows which one this build used.
    completed = findings.get("turn_completed_event")
    status = findings.get("turn_status")
    source = findings.get("turn_completed_source")
    billing = findings.get("billed_to", "UNDISCLOSED")
    if args.no_turn:
        return "not attempted (--no-turn was passed)", chars
    if not chars:
        return "NO - no assistant text was streamed", chars
    if not completed and not status:
        return "NO - text streamed but no turn-scoped completion event arrived", chars
    if billing == "API key":
        return "NO - text streamed, but this session is billed to an API key, not a plan", chars
    if billing != "ChatGPT subscription":
        return (
            "NO - text streamed, but the account payload does not disclose whether "
            "this is the ChatGPT subscription or an API key",
            chars,
        )
    if findings.get("answer_confirmed") is False:
        # watcher.text fell back to the first non-reasoning delta stream because
        # no stream named an agent message. The report already warns that M4 must
        # not be built on it; the acceptance line must not print YES over it.
        return (
            "QUALIFIED - text streamed and the turn completed, but no delta stream "
            "named an agent message, so the characters counted may not be the answer",
            chars,
        )
    if source == "turn/start response" or (not completed and status):
        return "YES (completion reported in the turn/start response, not a notification)", chars
    return "YES", chars


BILLING_API_KEY_RX = re.compile(r"api[_ -]?key|apikey", re.IGNORECASE)
BILLING_SUBSCRIPTION_RX = re.compile(
    r"chatgpt|subscription|plus|pro\b|team|business|enterprise|free", re.IGNORECASE
)


def account_billing_mode(payload: Any) -> Tuple[str, List[str]]:
    """(verdict, evidence lines) for how this session is billed.

    "ChatGPT subscription" / "API key" / "UNDISCLOSED". Reads only what
    account/read already returned - never auth.json, never a credential.

    Classified from VALUES, never from key names. The evidence lines read
    "<path> = <value>" and the key-finder's vocabulary overlaps the classifier's,
    so matching the joined evidence let the path text alone decide the answer:
    `subscriptionStatus: null` was reported as "ChatGPT subscription" and the
    acceptance line printed YES although nothing disclosed a plan, while
    `apiKeyConfigured: false` was reported as "API key" and exited 6 on a
    perfectly good subscription run. Only a non-empty string value counts, and an
    explicit auth-mode leaf, when the payload has one, decides on its own.
    """
    hits = find_key_paths(
        payload,
        r"(auth_?mode|authentication_?method|auth_?type|account_?type|plan_?type|"
        r"plan|subscription|billing|credits?|api_?key)",
    )
    evidence = [
        "{0} = {1}".format(p, compact(v, 80))
        for p, v in hits
        if not isinstance(v, (dict, list))
    ]

    def classify(text: str) -> Optional[str]:
        if BILLING_API_KEY_RX.search(text):
            return "API key"
        if BILLING_SUBSCRIPTION_RX.search(text):
            return "ChatGPT subscription"
        return None

    # An explicit auth-mode field, if this build has one, is the answer by itself.
    explicit = find_key_paths(
        payload, r"^(auth_?mode|authentication_?method|auth_?type)$")
    for _, value in explicit:
        if isinstance(value, str) and value.strip():
            verdict = classify(value)
            if verdict:
                return verdict, evidence

    values = " ".join(
        value.strip() for _, value in hits
        if isinstance(value, str) and value.strip()
    )
    return classify(values) or "UNDISCLOSED", evidence


def probe_unknown_field_tolerance(
    server: AppServer, cwd: Path, model: Optional[str], nested: bool = False
) -> Optional[bool]:
    """Does this build reject `thread/start` params it does not know?

    Returns True (unknown fields are rejected, so acceptance of a casing variant
    means something), False (they are ignored, so acceptance proves nothing) or
    None (inconclusive). Costs no usage: a thread/start starts no turn, and this
    one is ephemeral like every other shape the spike sends.

    `nested=True` puts the unknown key inside the `config` map instead of at the
    top level. The two answers are different facts: a Rust build can deny unknown
    fields on its thread/start request struct while still accepting a free-form
    config-overrides map - the usual shape for a TOML override bag. The fields Q6
    and Q10 turn on (`features.web_search`, `tools`, `mcp_servers`) all live
    inside `config`, so only the nested answer licenses the claim that they were
    understood.
    """
    where = "inside `config`" if nested else "at the top level"
    params: Dict[str, Any] = {
        "cwd": str(cwd),
        "sandbox": "read-only",
        "approvalPolicy": "never",
        "ephemeral": True,
    }
    if nested:
        params["config"] = {UNKNOWN_FIELD_PROBE: True}
    else:
        params[UNKNOWN_FIELD_PROBE] = True
    if model:
        params["model"] = model
    try:
        reply = server.request(M_THREAD_START, params)
    except SpikeError as exc:
        warn("unknown-field control ({0}) could not run: {1}".format(where, exc))
        return None
    if reply.ok:
        warn("control ({0}): this build ACCEPTED a thread/start param no build".format(where))
        warn("can know ({0}), so 'accepted' says nothing about whether the".format(
            UNKNOWN_FIELD_PROBE))
        warn("fields there were understood rather than silently dropped.")
        return False
    if reply.invalid_params:
        say("  control ({0}): unknown params are rejected by this build, so an".format(where))
        say("           accepted shape there really was understood ({0})".format(
            reply.error_text[:80]))
        return True
    warn("unknown-field control ({0}) was inconclusive: {1}".format(
        where, reply.error_text[:120]))
    return None


def probe_login(server: AppServer, rec: Recorder, observe: float) -> str:
    """ENGINES 5.2 Q2: the device-code flow's shape. Opt-in (--probe-login).

    PLAN 4.4 and ENGINES 4.2/4.3 make `account/login/start` the sanctioned path:
    the official binary performs and stores the auth, and Glint only displays the
    URL and the code. Hard rule 1 forbids handling tokens and automating a
    sign-in - not asking the provider's own binary for a URL and a code. So this
    probe prints what comes back, opens nothing, polls no credential, reads no
    auth.json, and completes nothing. The transcript is redacted while it runs,
    because a completion notification could carry something credential-shaped.

    Those are enforced, not just asserted: only device-code-shaped requests are
    sent, only start-shaped method names are probed, and the reply has to carry
    both a user code and a verification URL before anything is printed or
    listened for. Otherwise the app-server is closed at once, so a login flow
    this build may have started under some other name cannot complete into the
    user's home while we wait.
    """
    say("  Asking Codex's own binary for a device-code URL and user code.")
    say("  Nothing is stored and no browser is opened; sign in yourself if you want to.")
    # Every variant names the device-code flow explicitly. A bare, unparameterised
    # `account/login/start` would start this build's DEFAULT login, which for
    # Codex is the browser/localhost-callback flow - and under `--home shared`
    # a completed sign-in would land auth.json in the user's real ~/.codex while
    # this function's own docstring says it completes nothing. So: no such
    # variant, and the result is checked below for a device-code payload before
    # anything is printed or pumped, because a build that silently ignores an
    # unknown `mode` is otherwise indistinguishable from one that honours it.
    variants: List[Tuple[str, Optional[Dict[str, Any]]]] = [
        ("mode=device_code", {"mode": "device_code"}),
        ("deviceCode=true", {"deviceCode": True}),
    ]
    rec.redact = True
    try:
        used = M_LOGIN_START
        reply: Optional[Reply] = None
        for label, params in variants:
            used, reply = server.request_with_fallbacks(M_LOGIN_START, params)
            if reply.ok:
                say("  {0} accepted with {1}".format(used, label))
                break
            if reply.method_not_found:
                return ("{0} and every fallback name returned 'method not found' - "
                        "this build does not expose the login flow under the names "
                        "PLAN 4.4 lists".format(M_LOGIN_START))
            if not reply.invalid_params:
                return "{0} failed: {1}".format(used, reply.error_text)
            warn("{0} rejected with {1}: {2}".format(used, label, reply.error_text[:100]))
        if reply is None or not reply.ok:
            return "{0} was rejected in every parameter shape tried".format(M_LOGIN_START)

        leaves = [p for p, v in walk(reply.result) if not isinstance(v, (dict, list))]
        values = {p: v for p, v in walk(reply.result) if not isinstance(v, (dict, list))}
        urls = [p for p in leaves if re.search(r"url|uri|link", p, re.I)]
        codes = [p for p in leaves if re.search(r"code", p, re.I)]
        user_codes = [p for p in codes if re.search(r"user_?code", p, re.I)]
        expiry = [p for p in leaves if re.search(r"expir|ttl|interval|timeout", p, re.I)]

        # The gate. A device-code payload carries a user code AND a verification
        # URL. Anything else means a different flow was started - most likely the
        # browser/localhost-callback one - and this probe must not keep the
        # app-server and its callback listener alive across the window in which
        # such a sign-in would complete.
        if not user_codes or not urls:
            warn("this response is not a device-code payload (user code field(s): {0}; "
                 "URL field(s): {1}).".format(
                     ", ".join(user_codes) or "none", ", ".join(urls) or "none"))
            warn("A non-device-code login may have been started - if a browser window")
            warn("or a localhost callback appeared, cancel it in your browser.")
            warn("Closing the app-server now so any pending callback listener dies.")
            server.close()
            return (
                "Q2 UNANSWERED: this build did not return a device-code payload to {0} "
                "(leaves present: {1}). The app-server was closed immediately; no "
                "credential was read, stored or polled.".format(
                    used, ", ".join(leaves[:16]) or "(none)")
            )

        # Values are printed only for the two fields the user needs to sign in.
        # Everything else is named, not shown: a device-code response also carries
        # the polling secret (`device_code`), which is exactly the credential-shaped
        # thing the transcript is redacted for (PLAN 11, hard rule 1).
        say("  use these yourself; they are not recorded:")
        for path in urls + user_codes:
            say("    {0} = {1}".format(path, values.get(path)))
        for path in expiry:
            say("    {0} = {1}".format(path, values.get(path)))
        other = [p for p in leaves if p not in urls and p not in user_codes and p not in expiry]
        say("  other fields present (names only, values not shown): {0}".format(
            ", ".join(other) or "none"))

        say("  listening {0:.0f}s for the notification that signals completion".format(observe))
        seen: List[str] = []

        def note(msg: Dict[str, Any]) -> None:
            method = str(msg.get("method", ""))
            if method and method not in seen:
                seen.append(method)
                # Method names and top-level param keys only - never values.
                params_obj = msg.get("params")
                keys = sorted(
                    p for p, _ in walk(params_obj) if p.count(".") == 0 and "[" not in p
                ) if isinstance(params_obj, dict) else []
                say("    <- {0}  params: {1}".format(method, ", ".join(keys) or "(none)"))

        server.pump(observe, note)
        return (
            "{0} answered. URL field(s): {1}; code field(s): {2}; expiry/interval "
            "field(s): {3}; all leaves: {4}. Notifications during the following "
            "{5:.0f}s: {6}. No credential was read, stored or polled."
        ).format(
            used,
            ", ".join(urls) or "none found",
            ", ".join(codes) or "none found",
            ", ".join(expiry) or "none found",
            ", ".join(leaves[:16]) or "(none)",
            observe,
            ", ".join(seen) or "none",
        )
    finally:
        rec.redact = False


def account_is_signed_in(payload: Any) -> Optional[bool]:
    """True / False / None (the payload does not say)."""
    if payload is None:
        return None
    for path, value in walk(payload):
        leaf = path.split(".")[-1].split("[")[0]
        if leaf in ("loggedIn", "logged_in", "signedIn", "signed_in", "authenticated"):
            if isinstance(value, bool):
                return value
        if leaf in ("status", "authStatus", "auth_status", "state") and isinstance(value, str):
            low = value.lower()
            if low in ("signed_out", "signedout", "logged_out", "loggedout", "unauthenticated", "none"):
                return False
            if low in ("signed_in", "signedin", "logged_in", "loggedin", "authenticated", "ok"):
                return True
    # An account id / email / plan present at all is good evidence of a session.
    for path, value in walk(payload):
        leaf = path.split(".")[-1].split("[")[0]
        if leaf in ("accountId", "account_id", "email", "planType", "plan_type", "plan") and truthy(value):
            return True
    return None


def print_signin_instructions(payload: Any, layout: str, codex_home: Optional[Path]) -> None:
    prefix = "CODEX_HOME={0} ".format(shlex.quote(str(codex_home))) if codex_home else ""
    say("")
    say("  You are not signed in to Codex.")
    say("  account payload: " + compact(payload, 300))
    say("")
    say("  Sign in yourself, in your own Terminal. Glint never collects a credential")
    say("  and never automates a sign-in (PLAN 11), and neither does this spike:")
    say("")
    say("      {0}codex login".format(prefix))
    say("")
    say("  `codex login --help` lists the variants, including the device-code flow")
    say("  (a URL plus a code, no localhost callback) that the app will surface in M4.")
    if layout == "isolated":
        say("  Note: this run uses an isolated CODEX_HOME, so it needs its own sign-in,")
        say("  separate from any sign-in in ~/.codex. That is the cost of layout (b).")
    say("")
    say("  Then run this spike again.")


def user_config_verdict(
    home_info: Dict[str, Any], thread_result: Any, init_result: Any, ignore_flag: bool
) -> Tuple[str, str]:
    """Returns (short verdict for the table, the detail line under it).

    Three outcomes, not two. Absence of disclosure is not evidence of isolation:
    this verdict is the first of the two conditions in ENGINES 4.3's decision
    rule, printed one line above the recommendation to prefer layout (a), and a
    server that simply never echoes its loaded configuration would otherwise
    push the decision to (a) on no evidence - the exact risk 4.3 records for it.
    UNDETERMINED fails condition 1 and selects layout (b).
    """
    tables = home_info.get("config_tables") or []
    interesting = [t for t in tables if re.search(r"mcp|hook|plugin|profile|project", t, re.I)]
    session_hits: List[Tuple[str, Any]] = []
    for payload in (init_result, thread_result):
        session_hits.extend(find_key_paths(
            payload, r"^(config|mcp_?servers?|plugins?|hooks?|profiles?)$"))
    loaded = [(p, v) for p, v in session_hits if truthy(v)]
    flag_note = (
        " [--ignore-user-config was in effect]"
        if ignore_flag
        else " [without --ignore-user-config]"
    )
    if loaded:
        return (
            "VISIBLE",
            "the session reports {0}; config.toml tables: {1}{2}".format(
                compact(loaded, 200), ", ".join(tables[:8]) or "none", flag_note
            ),
        )
    if not session_hits:
        return (
            "UNDETERMINED",
            "neither the initialize nor the thread/start response discloses loaded "
            "config, MCP servers, hooks or profiles, so this run cannot show whether "
            "the user's config reached the session. config.toml tables: {0}{1}. "
            "ENGINES 4.3 condition 1 therefore fails -> layout (b).".format(
                ", ".join(tables[:8]) or "none parsed",
                "; relevant: " + ", ".join(interesting) if interesting else "",
            ),
        )
    if not home_info.get("has_config_toml"):
        # Deliberately the same short word as the branch above, because the
        # decision rule printed in the summary is written for exactly two
        # outcomes. A home with nothing in it to load is not evidence that user
        # config would not load: the user can add MCP servers or hooks the week
        # after this run, and on this machine ~/.codex is days old.
        return (
            "UNDETERMINED",
            "this home has no config.toml, so there was nothing to load and the "
            "question could not be tested here; the session enumerated "
            "config/MCP/plugin/hook/profile fields and they were empty. A home with "
            "nothing to load is not evidence that user config would not load, so "
            "ENGINES 4.3 condition 1 fails -> layout (b)" + flag_note,
        )
    return (
        "none visible",
        "config.toml exists (tables: {0}{1}); the session enumerated {2} and every "
        "one was empty{3}".format(
            ", ".join(tables[:8]) or "none parsed",
            "; relevant: " + ", ".join(interesting) if interesting else "",
            ", ".join(sorted({p for p, _ in session_hits})[:8]),
            flag_note,
        ),
    )


def start_thread(
    server: AppServer,
    cwd: Path,
    model: Optional[str],
    findings: Dict[str, Any],
    layout: str = "shared",
    codex_home: Optional[Path] = None,
) -> Tuple[Any, Reply, str, Dict[str, Any], bool, str]:
    """Returns (thread id, reply, label, params sent, carries_tool_config, id path).

    `carries_tool_config` is False when the accepted shape was one of the
    diagnostic variants; the caller refuses to run a turn on such a thread.
    """
    last: Optional[Reply] = None
    for label, params, carries_tool_config in thread_variants(cwd, model):
        name, reply = server.request_with_fallbacks(M_THREAD_START, params)
        last = reply
        if reply.ok:
            found = find_thread_id(reply.result)
            if found is None:
                raise SpikeError(
                    "thread/start succeeded but the response carries no thread id "
                    "(keys: {0}) - the protocol has drifted from PLAN 4.4".format(
                        compact(reply.result, 200)),
                    5,
                )
            if name != M_THREAD_START:
                findings["thread_start_method"] = name
            return found[1], reply, label, params, carries_tool_config, found[0]
        if reply.invalid_params:
            warn("{0} rejected: {1}".format(label, reply.error_text))
            continue
        if reply.method_not_found:
            raise SpikeError(
                "this codex build does not recognise {0} or any fallback - the "
                "app-server protocol has drifted from PLAN 4.4".format(M_THREAD_START),
                5,
            )
        warn("{0} failed: {1}".format(label, reply.error_text))
    last_error = last.error_text if last else "no reply"
    # "The server rejected every safe thread configuration" with exit 5 means
    # protocol drift. A signed-out session produces the same shape of failure and
    # is not drift at all, and the run already has the sign-in instructions - so
    # say so, and exit 3, when the error text reads like an auth failure or when
    # the account payload never disclosed whether we are signed in.
    if looks_like_auth_error(last_error) or findings.get("layout_signed_in") == "undisclosed":
        print_signin_instructions(
            "the account payload did not disclose sign-in state", layout, codex_home)
        raise SpikeError(
            "thread/start failed with what reads as an authentication problem: {0}. "
            "This is not protocol drift: sign in with `codex login` (above) and run "
            "this again.".format(last_error),
            3,
        )
    raise SpikeError(
        "the server rejected every safe thread configuration ({0}). Refusing to "
        "loosen the sandbox or the approval policy to make it pass.".format(last_error),
        5,
    )


def probe_base_instructions(
    server: AppServer, accepted_params: Dict[str, Any], args: argparse.Namespace
) -> Tuple[str, str]:
    """Is a custom BASE instructions field accepted? (ENGINES U3)

    The field name is a guess - PLAN 4.4 only names `developerInstructions`
    (confirmed present in the binary, S12). Both spellings are probed and the
    result is reported as what it is: a probe.

    It builds on the parameter dict `thread/start` actually ACCEPTED rather than
    rebuilding the camelCase shape: on a build that only takes snake_case, a
    rebuilt camelCase probe comes back as invalid_params for the casing of the
    surrounding fields, and recording that as "base instructions rejected" would
    answer U3 with a false negative.

    Acceptance of the field is only half of Q7. The 2025 issue PLAN 4.4 cites was
    a rejection at TURN time, so when a probe thread is accepted this also runs
    one tiny turn on it (unless --no-turn), which is where a backend-side
    rejection can surface.
    """
    snake = any("_" in key for key in accepted_params)
    fields = ["base_instructions", "baseInstructions"] if snake \
        else ["baseInstructions", "base_instructions"]
    dev_keys = [k for k in accepted_params if camel_to_snake(k) == "developer_instructions"]
    say("  probing on the accepted shape ({0} casing), fields in order: {1}".format(
        "snake_case" if snake else "camelCase", ", ".join(fields)))

    results = []
    accepted_field: Optional[str] = None
    accepted_reply: Optional[Reply] = None
    probe_params_sent: Dict[str, Any] = {}
    for field in fields:
        params = dict(accepted_params)
        for key in dev_keys:
            params.pop(key, None)
        params[field] = BASE_INSTRUCTIONS_PROBE
        reply = server.request(M_THREAD_START, params)
        if reply.ok:
            results.append("{0}: ACCEPTED at thread/start".format(field))
            if accepted_field is None:
                accepted_field, accepted_reply = field, reply
                probe_params_sent = params
        elif reply.invalid_params:
            lowered = reply.error_text.lower()
            names_field = field.lower() in lowered or camel_to_snake(field) in lowered
            if names_field:
                results.append("{0}: REJECTED, and the error names the field ({1})".format(
                    field, reply.error_text[:120]))
            else:
                results.append(
                    "{0}: inconclusive - rejected without naming the field ({1})".format(
                        field, reply.error_text[:120]))
        else:
            results.append("{0}: failed ({1})".format(field, reply.error_text[:120]))

    turn_note = ""
    if accepted_field and accepted_reply is not None and not args.no_turn:
        found = find_thread_id(accepted_reply.result)
        if found is None:
            turn_note = (
                " The probe thread was accepted but carries no readable thread id, so "
                "the turn-time half of U3 could not be tested."
            )
        else:
            # Section 5's rule holds here too: the RESPONSE, not the request,
            # decides whether a turn may be sent (PLAN 11 hard rule 2 - the
            # engine "refuses to send otherwise"). These params are not the
            # assessed ones either - developerInstructions is removed and a
            # base-instructions field added - so the server may have answered
            # with a different configuration.
            probe_verdict, probe_evidence = assess_tool_state(
                accepted_reply.result, sent=probe_params_sent)
            if probe_verdict == "on":
                for line in probe_evidence:
                    warn(line)
                turn_note = (
                    " Turn time: NOT TESTED - the probe thread reported something "
                    "enabled or weaker than requested, so no turn was sent on it "
                    "({0}).".format("; ".join(probe_evidence[-1:]))
                )
                summary = "; ".join(results)
                return summary, (
                    summary + "." + turn_note
                    + " developerInstructions is the supported path and is what the "
                      "engine uses."
                )
            say("  running one tiny turn on the {0} thread (this is where the 2025 "
                "backend rejection would appear)".format(accepted_field))
            sink: Dict[str, Any] = {}
            watcher, reply, label = run_turn(
                server, found[1], BASE_INSTRUCTIONS_PROBE_PROMPT, args.effort,
                False, args.turn_timeout, sink,
            )
            if label is None:
                err = reply.error_text if reply is not None else "no reply"
                turn_note = (
                    " Turn time: the turn on that thread was REJECTED ({0}) - which is "
                    "the failure mode PLAN 4.4 warns about.".format(err[:160])
                )
            else:
                turn_note = (
                    " Turn time: the turn ran and streamed {0} chars, so this build's "
                    "backend did not reject the field at turn time either. Reply: "
                    "{1}".format(len(watcher.text), compact(watcher.text, 160))
                )
    elif accepted_field and args.no_turn:
        turn_note = " Turn time: not tested (--no-turn)."

    summary = "; ".join(results)
    answer = (
        summary
        + "." + turn_note
        + " developerInstructions is the supported path and is what the engine uses."
    )
    return summary, answer


def interrupt_probe(
    server: AppServer, thread_id: Any, args: argparse.Namespace, findings: Dict[str, Any]
) -> str:
    watcher = TurnWatcher(echo=False)
    # Reuse the shape section 7 found acceptable: on a build that only takes
    # snake_case, the camelCase params would be rejected and nothing would stream.
    shape = findings.get("turn_shape")
    variants = turn_variants(thread_id, guard_user_text(INTERRUPT_PROMPT), args.effort)
    params = next((pr for label, pr in variants if label == shape), variants[0][1])
    turn_rid = server.send_request(M_TURN_START, params)

    say("  started a long turn; waiting for the first delta before interrupting")

    def stop() -> bool:
        # The first delta is what we are waiting for. An ERROR response to our
        # own turn/start also ends the wait: without this the pump would run the
        # full --turn-timeout (120 s by default) on a rejection that arrived in
        # milliseconds, and would then interrupt a turn that never existed. A
        # successful ack does NOT stop the wait - on a build that acks turn/start
        # immediately, stopping there would interrupt before anything streamed.
        if watcher.t_first is not None:
            return True
        pending = server.peek_reply(turn_rid)
        return pending is not None and not pending.ok

    server.pump(args.turn_timeout, watcher, stop=stop)

    turn_ack: Optional[Reply] = None
    if server.has_reply(turn_rid):
        turn_ack = server.await_reply(turn_rid, 0.1, watcher)
        if not turn_ack.ok:
            say("  turn/start for the interrupt turn was rejected:")
            say(block(j(turn_ack.message, limit=800)))
            return (
                "turn/start for the interrupt turn was rejected: {0}. No interrupt was "
                "sent - Q5 not answered this run.".format(turn_ack.error_text)
            )
        # Some builds may carry the turn id in the ack rather than in a
        # notification; PLAN 4.4 does not say which.
        if watcher.turn_id is None:
            found = find_first_string(turn_ack.result, ("turnId", "turn_id"))
            if found:
                watcher.turn_id_path, watcher.turn_id = "result." + found[0], found[1]
                say("  turnId came from the turn/start ack at result.{0}".format(found[0]))

    if watcher.t_first is None:
        if turn_ack is None:
            return (
                "no delta and no reply to turn/start within {0:.0f}s; no interrupt was "
                "sent, because there is nothing to interrupt - Q5 not answered this "
                "run.".format(args.turn_timeout)
            )
        warn("turn/start was acknowledged but no delta arrived; interrupting anyway")
    else:
        say("  first delta after {0:.3f}s; {1} chars so far".format(
            watcher.t_first - watcher.t_start, len(watcher.text)))
        # Pump, never sleep. time.sleep() dispatches nothing, and the request
        # that follows would then consume everything queued during the wait with
        # no handler - so the deltas produced before the interrupt would be
        # dropped, `before` and `after - before` would both be wrong, and a
        # turn/completed arriving in that window would never be recorded. Q5 is
        # exactly "what comes back and what state the thread is left in".
        server.pump(min(args.interrupt_after, 5.0), watcher)

    # The interrupt must be sent in the casing the build accepted for turn/start:
    # request_with_fallbacks retries method NAMES on -32601, never parameter
    # shapes, so a snake_case build would answer invalid_params and Q5 would be
    # recorded as an error after a live turn had already been spent on it.
    # PLAN 4.4 names no params for turn/interrupt at all, so `turnId` is a guess
    # too - hence the id-only shapes in the ladder below.
    snake_shape = bool(shape) and "snake_case" in str(shape)
    int_params: Dict[str, Any] = {"threadId": thread_id}
    if watcher.turn_id is not None:
        int_params["turnId"] = watcher.turn_id
    other_params = snakeify(int_params) if not snake_shape else dict(int_params)
    if snake_shape:
        int_params = snakeify(int_params)

    int_shapes: List[Tuple[str, Dict[str, Any]]] = [
        ("snake_case" if snake_shape else "camelCase", int_params),
        ("camelCase" if snake_shape else "snake_case", other_params),
    ]
    thread_only = {k: v for k, v in int_params.items() if "turn" not in k.lower()}
    if thread_only != int_params:
        int_shapes.append(("thread id only", thread_only))
    if watcher.turn_id is not None:
        turn_only = {k: v for k, v in int_params.items() if "turn" in k.lower()}
        if turn_only:
            int_shapes.append(("turn id only", turn_only))

    t_int = time.monotonic()
    say("  -> {0} {1}  [{2}, from the accepted turn shape]".format(
        M_TURN_INTERRUPT, compact(int_params), int_shapes[0][0]))
    method, reply = server.request_with_fallbacks(
        M_TURN_INTERRUPT, int_params, timeout=30.0, on_notification=watcher
    )
    int_shape_used = int_shapes[0][0]
    for label, params_variant in int_shapes[1:]:
        if not reply.invalid_params:
            break
        warn("{0} rejected the {1} params ({2}); retrying as {3}".format(
            method, int_shape_used, reply.error_text[:80], label))
        reply = server.request(method, params_variant, 30.0, watcher)
        int_shape_used = label

    say("  {0} replied in {1:.3f}s (params accepted as: {2}):".format(
        method, reply.elapsed, int_shape_used if reply.ok else "none of the shapes tried"))
    say(block(j(reply.message, limit=1500)))

    before = len(watcher.chunks)
    say("  observing for {0:.0f}s after the interrupt".format(args.interrupt_observe))
    server.pump(args.interrupt_observe, watcher)
    after = len(watcher.chunks)

    if turn_ack is not None:
        turn_outcome = "turn/start had already returned before the interrupt: " + compact(
            turn_ack.message, 300)
    else:
        try:
            turn_reply = server.await_reply(turn_rid, 2.0, watcher)
            turn_outcome = "turn/start returned: " + compact(turn_reply.message, 300)
        except SpikeError:
            turn_outcome = "turn/start never returned a response after the interrupt"

    tail_methods = []
    for m in watcher.methods[-12:]:
        if m not in tail_methods:
            tail_methods.append(m)

    say("  deltas after the interrupt : {0}".format(after - before))
    say("  {0}".format(turn_outcome))
    say("  last notification methods  : {0}".format(", ".join(tail_methods) or "none"))
    if watcher.completed_message is not None:
        say("  final event:")
        say(block(j(watcher.completed_message, limit=1200)))

    # The terminal status of the interrupted turn, wherever this build puts it.
    status_found = find_turn_status(
        watcher.completed_message.get("params")
        if isinstance(watcher.completed_message, dict) else None
    )
    if status_found is None and turn_ack is not None and turn_ack.ok:
        status_found = find_turn_status(turn_ack.result)
    status_note = (
        "turn status after the interrupt: {0} = {1}".format(*status_found)
        if status_found else "no terminal turn status field was found"
    )
    say("  {0}".format(status_note))

    # ENGINES 5.2 Q5 asks two things: what the server sends back, AND the state
    # the thread is left in. Only the first is answered above. PLAN 3.2 requires
    # exactly this behaviour in the product - Esc interrupts, then Tab starts a
    # follow-up that continues the same conversation - so M4 would otherwise be
    # built on an untested assumption. One tiny turn measures it.
    state_note = "thread state after the interrupt: not tested (--no-turn)"
    if not args.no_turn:
        say("  running one tiny follow-up turn on the SAME thread to measure the")
        say("  state the interrupt left it in (this is the second half of Q5)")
        sink: Dict[str, Any] = {}
        follow_watcher, follow_reply, follow_label = run_turn(
            server, thread_id, "Reply with the single word OK.", args.effort,
            False, min(args.turn_timeout, 30.0), sink,
        )
        if follow_label is None:
            err = follow_reply.error_text if follow_reply is not None else "no reply"
            state_note = (
                "thread state after the interrupt: UNUSABLE - a follow-up turn on the "
                "same thread was not accepted ({0})".format(err[:160])
            )
        else:
            follow_status = find_turn_status(
                follow_watcher.completed_message.get("params")
                if isinstance(follow_watcher.completed_message, dict) else None
            ) or (find_turn_status(follow_reply.result) if follow_reply is not None else None)
            state_note = (
                "thread state after the interrupt: USABLE - a follow-up turn was "
                "accepted ({0}), streamed {1} chars, completion: {2}".format(
                    follow_label,
                    len(follow_watcher.text),
                    follow_watcher.completed_method
                    or ("turn/start response: {0} = {1}".format(*follow_status)
                        if follow_status else "no turn-scoped completion observed"),
                )
            )
        say("  " + state_note)

    return (
        "{0} (params accepted as: {1}) -> {2} in {3:.3f}s; {4} further deltas "
        "({5} chars) arrived after it; {6}; {7}; trailing notifications: {8}; {9}"
    ).format(
        method,
        int_shape_used if reply.ok else "none of the shapes tried",
        "ok" if reply.ok else "error " + reply.error_text[:80],
        reply.elapsed,
        after - before,
        len(watcher.text),
        turn_outcome,
        status_note,
        ", ".join(tail_methods) or "none",
        state_note,
    )


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="Tools/spike-codex.py",
        description=(
            "Glint M0 spike: exercise the ChatGPT engine through the official "
            "`codex app-server`. Never signs in, never enables a tool, never "
            "stores a prompt or a result anywhere but the local transcript. "
            "It executes nothing unless --execute is passed."
        ),
        epilog=(
            "exit codes: 0 ok | 1 error | 2 codex not found | 3 not signed in | "
            "4 handshake failed | 5 protocol drift | 6 acceptance line says NO | "
            "130 interrupted"
        ),
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    p.add_argument(
        "--execute", action="store_true",
        help="actually execute codex. Pass this ONLY after the user has stated that "
        "running codex no longer raises a security dialog (docs/ENGINES.md 4.7: the "
        "cause is unidentified, U9, and is NOT quarantine, so no attribute check "
        "lifts it). Without it the script prints the plan and runs nothing.",
    )
    p.add_argument(
        "--home",
        default="shared",
        metavar="shared|isolated|PATH",
        help="auth layout (PLAN 4.4): 'shared' uses the inherited CODEX_HOME or "
        "~/.codex; 'isolated' creates and uses {0}; a PATH uses that directory. "
        "Run once with each to fill the comparison table. (default: shared)".format(
            ISOLATED_HOME_DEFAULT),
    )
    p.add_argument("--codex", metavar="PATH", help="explicit path to the codex binary")
    p.add_argument("--model", metavar="ID", help="model id for thread/start (default: the server's)")
    p.add_argument("--effort", metavar="LEVEL", default=None,
                   help="reasoning effort for turn/start; omitted by default")
    p.add_argument("--prompt", default=DEFAULT_PROMPT, help="the short turn's prompt")
    p.add_argument("--cwd", metavar="DIR",
                   help="thread cwd (default: a fresh empty temp dir, removed on exit)")
    p.add_argument("--fixture", metavar="PATH",
                   help="transcript path (default: Tools/fixtures/codex-app-server-<layout>.local.jsonl)")
    p.add_argument("--ignore-user-config", dest="ignore_user_config", action="store_true",
                   default=True, help="pass --ignore-user-config to app-server (default: on)")
    p.add_argument("--no-ignore-user-config", dest="ignore_user_config", action="store_false",
                   help="do not pass --ignore-user-config")
    p.add_argument("--probe-base-instructions", action="store_true",
                   help="also probe whether a custom base-instructions field is accepted "
                        "and, if one is, run one tiny extra turn on that thread so a "
                        "backend-side rejection can surface (ENGINES U3)")
    p.add_argument("--probe-login", action="store_true",
                   help="when account/read says you are signed OUT, ask "
                        "account/login/start for the device-code URL and code and print "
                        "them (ENGINES 5.2 Q2). Reads no credential, stores nothing, "
                        "opens no browser, completes no sign-in; the transcript is "
                        "redacted while it runs.")
    p.add_argument("--login-observe", type=float, default=60.0, metavar="S",
                   help="seconds to listen for the login-completion notification "
                        "during --probe-login (default: 60)")
    p.add_argument("--no-turn", action="store_true", help="stop before any model call (no usage spent)")
    p.add_argument("--no-interrupt", action="store_true", help="skip the interrupt turn")
    p.add_argument("--interrupt-after", type=float, default=1.5, metavar="S",
                   help="seconds of streaming before interrupting (default: 1.5)")
    p.add_argument("--interrupt-observe", type=float, default=INTERRUPT_OBSERVE_SECONDS,
                   metavar="S", help="seconds to keep listening after the interrupt (default: 12)")
    p.add_argument("--turn-timeout", type=float, default=TURN_TIMEOUT, metavar="S",
                   help="per-turn timeout (default: 120)")
    p.add_argument("--dry-run", action="store_true",
                   help="the default behaviour, kept as an explicit alias: print the "
                        "spawn command and every message that would be sent, then exit. "
                        "Executes nothing - safe while executing codex is blocked "
                        "(ENGINES 4.7).")
    p.add_argument("--debug", action="store_true", help="echo every message and raise tracebacks")
    return p


def main(argv: Optional[List[str]] = None) -> int:
    args = build_parser().parse_args(argv)
    if args.dry_run:
        # --dry-run is now a no-op alias for the default. It stays so that an
        # existing command line, or a reader following the old USAGE, still gets
        # exactly what it asked for.
        args.execute = False
    try:
        return run(args)
    except SpikeError as exc:
        sys.stderr.write("{0}: {1}\n".format(PROG, exc))
        return exc.exit_code
    except KeyboardInterrupt:
        sys.stderr.write("{0}: interrupted\n".format(PROG))
        return 130
    except Exception as exc:  # noqa: BLE001 - one line, never a traceback
        if args.debug:
            raise
        sys.stderr.write(
            "{0}: unexpected {1}: {2} (rerun with --debug for the traceback)\n".format(
                PROG, type(exc).__name__, exc
            )
        )
        return 1


if __name__ == "__main__":
    sys.exit(main())
