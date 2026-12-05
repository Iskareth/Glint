#!/bin/sh
# Tools/fake-codex.sh - a stand-in for `codex app-server` that answers from
# committed data instead of spending ChatGPT usage (PLAN 4.11, ENGINES 4.6
# item 3).
#
# WHAT THIS IS
#   A stand-in for
#       codex app-server --strict-config
#   It reads newline-delimited JSON-RPC from stdin (what CodexEngine writes)
#   and answers each request the way the 0.155.1 server's own schema says it
#   does - the pre-flight's calls with the no-usage probe's answers of
#   2026-10-05 (ENGINES 4.8), a turn with the schema's shapes - so CodexEngine
#   can be driven through a real child process: real pipes, a real pid, real
#   signals. It is fake-claude.sh's protocol mode, for Codex.
#
# WHAT THIS IS NOT
#   Not the real server and not a model. Every answer comes from
#   Tools/fixtures/fake-codex-protocol.jsonl, which is schema-derived and
#   probe-derived, NOT captured from a live turn (none has run here): it is
#   kept byte-identical to the tests' CodexWireFixtures, and it proves the
#   process plumbing, not what the real server says mid-turn.
#
# IMPLEMENTATION NOTE - why a .sh file runs Python
#   As for fake-claude.sh: the entry point is POSIX sh (argument handling,
#   --help, finding python3 and the fixture), and the server is an embedded
#   Python 3 program, because answering JSON-RPC means parsing JSON. python3
#   ships with the Command Line Tools (/usr/bin/python3); the program targets
#   3.8+.
#
# COST
#   Zero. It never executes `codex`, never contacts a provider, never reads a
#   credential, and has no flag that adds any of that.

set -u

PROG_NAME=fake-codex.sh

usage() {
	cat <<'EOF'
fake-codex.sh - answer JSON-RPC as if it were `codex app-server`

USAGE
  Tools/fake-codex.sh --protocol MODE [--received PATH] [--quiet] [codex args]

  Reads newline-delimited JSON-RPC on stdin, one message per line, and answers
  each request from Tools/fixtures/fake-codex-protocol.jsonl, resolved
  relative to this script. Exits 0 when stdin closes. The codex arguments the
  engine passes (`app-server --strict-config`) are tolerated; any other codex
  subcommand is refused with status 2, so nothing here can be mistaken for
  real sign-in state (PLAN 5).

  Placeholders in the fixture are filled from where the fake runs:
  @CODEX_HOME@ from $CODEX_HOME, @CWD@ from its working directory,
  @CONFIG_FILE@ as $CODEX_HOME/config.toml, @THREAD_ID@ and @TURN_ID@ as
  thread-N and turn-N, @MODEL@ from thread/start's model (or the fixture's
  default), and @LOGIN_ID@ and @USER_CODE@ with stand-ins - never real values
  (THREAT-MODEL T6).

  A turn/start's input is checked before the turn starts (M5): text items,
  and screenshots as {"type":"image","url":"data:image/png;base64,..." (or
  image/jpeg),"detail":...} whose bytes start with that type's signature,
  then exactly one text item last. Anything else is refused with JSON-RPC
  error -32602 and starts no turn. A turn whose input carries an image echoes
  that input, data URL and all, as its userMessage item - started and
  completed - in place of the fixture's; a text-only turn keeps the fixture's
  lines. A line of several megabytes is read whole.

  Sign-in: account/login/start {"type":"chatgptDeviceCode"} is answered with
  the fixture's device code and left waiting, as before. {"type":"chatgpt"},
  the browser sign-in Glint starts first since 2026-11-29, is answered with
  the fixture's browser_login line - a fixed authUrl on auth.openai.com whose
  redirect_uri is http://localhost:1455/auth/callback, every query value a
  stand-in - and then completed at once with the login_completed line, as if
  the user had finished in the browser; account/read reports the fixture's
  account from then on, GLINT_FAKE_SIGNED_OUT or not. Nothing opens a
  browser: the fake only answers.

PROTOCOL MODES
  normal            every request answered; a turn streams the fixture's
                    answer and completes
  tool-item         a turn begins a commandExecution item after turn/started
                    - the T19 tripwire
  approval-request  a turn asks item/commandExecution/requestApproval
                    (id "srv-1") after turn/started; the answer is noted in
                    --received
  feature-enabled   experimentalFeature/list reports shell_tool enabled - the
                    pre-flight must refuse before any turn/start
  not-signed-in     account/read reports no account
  rate-limited      a turn fails on the usage limit, with the rate-limit push
                    that names the spent window
  die-mid-turn      a turn's first six lines, then exit 1
  silent            answers nothing; exits 0 on stdin EOF
  wedged            answers everything, then is deaf to stdin EOF and
                    outlives SIGINT, SIGTERM and SIGHUP - each noted in
                    --received - so only SIGKILL ends it, or its own 60 s
                    alarm, so a failed test cannot leave one behind
  codex-0.172.0     answers as Codex 0.172.0 would by its source: every
                    thread on cliVersion 0.172.0; the 29 default-on flags
                    and the removed ones of
                    Tools/fixtures/codex-features/0.172.0.json, each on
                    unless the config.toml in $CODEX_HOME sets it false (a
                    removed one stays on whatever it says); the bundled
                    skill create-statusline enabled unless the config names
                    it off, and plugin-creator gone. [skills.bundled] alone
                    is taken to hide nothing (unmeasured: the worse case)
  codex-0.172.0-stuck-flag
                    as codex-0.172.0, but cli_daybreak stays on whatever
                    the config says - a switch that does not work
  codex-0.172.0-user-skill
                    as codex-0.172.0, with a skill of the user's own
                    enabled - never one Glint may switch off
  strict-config-refused
                    started with --strict-config, writes clap's line for a
                    flag it does not take ("unexpected argument
                    '--strict-config'") to stderr and exits 1 before reading
                    stdin, as a Codex that refuses the flag would; started
                    without it, answers as normal
  dies-at-startup   however it is started, writes a dyld line that names
                    nothing of Glint's to stderr and exits 1 before reading
                    stdin: a death that is not the flag's
  browser-page-elsewhere
                    as normal, but the browser sign-in's authUrl is on
                    login.evil.example instead of auth.openai.com, and the
                    sign-in is left waiting: a page Glint must refuse to open,
                    and cancel (account/login/cancel, noted in --received)
  SIGTERM ends every other mode with status 143.

OPTIONS
  --protocol MODE   required; one of the modes above
  --received PATH   append every stdin line to PATH as it arrives, and a
                    {"fake_codex_event": ...} line for stdin closing and for
                    each signal `wedged` outlives. A screenshot's data URL is
                    noted as "sha256:<hex>:<length>" of the URL, never the
                    image. For tests only: it puts what the caller sent on
                    disk, so never point it at a session carrying real text.
                    Owner-only.
  --quiet           no notes on stderr
  -h, --help        this text

ENVIRONMENT
  GLINT_FAKE_PROTOCOL, GLINT_FAKE_RECEIVED and GLINT_FAKE_QUIET (1/true/yes)
  stand for the three options, for a caller that cannot pass flags.
  GLINT_FAKE_SIGNED_OUT (1/true/yes): account/read reports no account in
  every mode, as a Codex with an empty CODEX_HOME does - the Codex watch's
  proofs run signed out, as the watch does (Tools/codex-watch.sh).

EXIT CODES
  0  stdin closed, or --help printed
  1  no fixture, an unreadable fixture, or a bad option
  2  a codex subcommand other than app-server
EOF
}

for arg in "$@"; do
	case $arg in
	-h | --help)
		usage
		exit 0
		;;
	esac
done

# This script's directory, following symlinks, so a copy linked as `codex`
# on a PATH still finds Tools/fixtures/.
self=$0
hops=0
while [ -L "$self" ] && [ "$hops" -lt 16 ]; do
	target=$(readlink "$self") || break
	case $target in
	/*) self=$target ;;
	*) self=${self%/*}/$target ;;
	esac
	hops=$((hops + 1))
done
case $self in
*/*) FAKE_CODEX_DIR=$(cd "${self%/*}" && pwd) ;;
*) FAKE_CODEX_DIR=$(pwd) ;;
esac
export FAKE_CODEX_DIR

PYTHON=""
if command -v python3 >/dev/null 2>&1; then
	PYTHON=python3
elif [ -x /usr/bin/python3 ]; then
	PYTHON=/usr/bin/python3
else
	echo "$PROG_NAME: python3 not found; it ships with the Xcode Command Line Tools" >&2
	exit 1
fi

PROGRAM=$(
	cat <<'__FAKE_CODEX_PY__'
"""The server behind Tools/fake-codex.sh. See that file's --help."""

import base64
import hashlib
import json
import os
import signal
import sys
import time

PROG = "fake-codex.sh"
FIXTURE = "fake-codex-protocol.jsonl"
SECTIONS = ("results", "after_initialized", "after_thread_start", "turn", "interrupted", "rate_limited_turn",
            "tool_item", "approval_request", "login_completed", "browser_login", "after_unsubscribe")
MODES = ("normal", "tool-item", "approval-request", "feature-enabled", "not-signed-in", "rate-limited",
         "die-mid-turn", "silent", "wedged", "codex-0.172.0", "codex-0.172.0-stuck-flag",
         "codex-0.172.0-user-skill", "strict-config-refused", "dies-at-startup", "browser-page-elsewhere")
# browser-page-elsewhere: the browser sign-in's page moved off OpenAI's host.
BROWSER_HOST = "https://auth.openai.com/"
ELSEWHERE_HOST = "https://login.evil.example/"
# The fixture's version, and the later one the codex-0.172.0 modes answer as.
FIXTURE_VERSION = "0.155.1"
LATER_VERSION = "0.172.0"
STUCK_FLAG = "cli_daybreak"
DEFAULT_MODEL = "gpt-6-astra"
LOGIN_ID = "login-fixture-1"
USER_CODE = "ABCD-1234"
# die-mid-turn: turn/started, two items, the agent item and two deltas.
DIE_AFTER_LINES = 6
WEDGED_ALARM_SECONDS = 60
TRUE_WORDS = ("1", "true", "yes", "on")


# The one screenshot shape Glint sends: an inline base64 data URL of one of
# these media types, whose bytes start with the type's signature (M5).
DATA_URL_SIGNATURES = {
    "data:image/png;base64,": b"\x89PNG\r\n\x1a\n",
    "data:image/jpeg;base64,": b"\xff\xd8\xff",
}
# The schema's ImageDetail values.
IMAGE_DETAILS = ("auto", "low", "high", "original")
# JSON-RPC 2.0's own "Invalid params".
INVALID_PARAMS = -32602


class Bad(Exception):
    """A usage error: message, exit code 1."""


def read_written(home):
    """What the config.toml in `home` sets in [features] and which skills
    it names off, read line by line in the form CodexRecipe writes them."""
    features, skills_off = {}, set()
    try:
        with open(os.path.join(home, "config.toml"), encoding="utf-8") as handle:
            text = handle.read()
    except OSError:
        return features, skills_off
    table, skill = "", None
    for raw in text.split("\n"):
        line = raw.strip()
        if line.startswith("["):
            table, skill = line, None
            continue
        key, sep, value = line.partition("=")
        if not sep:
            continue
        key, value = key.strip(), value.strip()
        if table == "[features]":
            features[key] = value == "true"
        elif table == "[[skills.config]]":
            if key == "name":
                skill = value.strip('"')
            elif key == "enabled" and value == "false" and skill:
                skills_off.add(skill)
    return features, skills_off


def later_version(mode, base):
    """The reviewed table for the codex-0.172.0 modes, else None."""
    if not mode.startswith("codex-" + LATER_VERSION):
        return None
    path = os.path.join(base, "fixtures", "codex-features", LATER_VERSION + ".json")
    if not os.path.isfile(path):
        raise Bad("no feature table at %s" % path)
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def data_url_problem(url):
    """None for a data URL of the one shape Glint sends, else why not."""
    if not isinstance(url, str):
        return "invalid image data URL"
    prefix = next((known for known in DATA_URL_SIGNATURES if url.startswith(known)), None)
    if prefix is None:
        return "invalid image data URL"
    try:
        data = base64.b64decode(url[len(prefix):], validate=True)
    except (ValueError, TypeError):
        return "invalid image data URL"
    if not data.startswith(DATA_URL_SIGNATURES[prefix]):
        return "invalid image data URL"
    return None


def input_problem(items):
    """None when a turn/start's input is screenshots and text, the text one
    item and last; else the refusal's message. An item of any other type is
    refused without being named."""
    if not isinstance(items, list) or not items:
        return "a turn needs input"
    for item in items:
        if not isinstance(item, dict):
            return "unsupported input"
        kind = item.get("type")
        if kind == "text":
            if set(item) - {"type", "text", "text_elements"} or not isinstance(item.get("text"), str):
                return "unsupported input"
        elif kind == "image":
            if set(item) - {"type", "url", "detail"}:
                return "unsupported input"
            if item.get("detail") not in IMAGE_DETAILS + (None,):
                return "unsupported image detail"
            problem = data_url_problem(item.get("url"))
            if problem is not None:
                return problem
        else:
            return "unsupported input"
    texts = [item for item in items if item.get("type") == "text"]
    if len(texts) != 1 or items[-1].get("type") != "text":
        return "unsupported input"
    return None


def carries_image(items):
    return isinstance(items, list) and any(isinstance(item, dict) and item.get("type") == "image"
                                           for item in items)


def digest(text):
    """What --received keeps of a data URL: its SHA-256 and length."""
    return "sha256:%s:%d" % (hashlib.sha256(text.encode("utf-8")).hexdigest(), len(text))


def redacted(message):
    """A turn/start with every image's URL replaced by its digest, as bytes;
    None for any other line."""
    if not isinstance(message, dict) or message.get("method") != "turn/start":
        return None
    items = (message.get("params") or {}).get("input")
    if not carries_image(items):
        return None
    copy = json.loads(json.dumps(message))
    for item in copy["params"]["input"]:
        if isinstance(item, dict) and item.get("type") == "image" and isinstance(item.get("url"), str):
            item["url"] = digest(item["url"])
    return dump(copy).encode("utf-8")


def echoing(lines, items):
    """The turn's lines with its userMessage item echoing `items` - text
    items with the schema's default `text_elements` - when they carry an
    image; the fixture's lines otherwise."""
    if not carries_image(items):
        return lines
    echo = [dict(item, text_elements=item.get("text_elements", [])) if item.get("type") == "text" else item
            for item in items]
    echoed = []
    for line in lines:
        obj = json.loads(line)
        item = (obj.get("params") or {}).get("item")
        if isinstance(item, dict) and item.get("type") == "userMessage":
            item["content"] = echo
            line = dump(obj)
        echoed.append(line)
    return echoed


def note(msg):
    sys.stderr.write("%s: %s\n" % (PROG, msg))


def dump(obj):
    return json.dumps(obj, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def read_fixture(path):
    """{section: [raw line text]}, in file order."""
    if not os.path.isfile(path):
        raise Bad("no protocol fixture at %s" % path)
    sections = {}
    current = None
    with open(path, encoding="utf-8") as handle:
        for raw in handle.read().split("\n"):
            if not raw.strip():
                continue
            obj = json.loads(raw)
            if "fake_codex_protocol" in obj:
                continue
            if "fake_codex_section" in obj:
                current = obj["fake_codex_section"]
                sections[current] = []
                continue
            if current is None:
                raise Bad("%s: a line comes before any section header" % path)
            sections[current].append(raw)
    missing = [name for name in SECTIONS if not sections.get(name)]
    if missing:
        raise Bad("%s has no %s section" % (path, ", ".join(missing)))
    return sections


class Received(object):
    """--received, as raw appends to an O_APPEND descriptor: `wedged` notes
    signals from a handler, which may run in the middle of a buffered write.
    Owner-only, because it holds what the caller sent."""

    def __init__(self, path):
        self.fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)

    def line(self, raw):
        data = raw if raw.endswith(b"\n") else raw + b"\n"
        while data:
            data = data[os.write(self.fd, data):]

    def event(self, what):
        self.line(dump({"fake_codex_event": what}).encode("utf-8"))


class Server(object):
    def __init__(self, mode, sections, later=None):
        self.mode = mode
        self.sections = sections
        self.later = later
        self.home = os.environ.get("CODEX_HOME", "/missing-codex-home")
        self.signed_out = os.environ.get("GLINT_FAKE_SIGNED_OUT", "").lower() in TRUE_WORDS
        self.cwd = os.getcwd()
        self.threads = 0
        self.turns = 0
        self.live = None
        self.results = {}
        for raw in sections["results"]:
            obj = json.loads(raw)
            self.results[obj["method"]] = raw

    def values(self, thread="thread-0", turn="turn-0", model=DEFAULT_MODEL):
        return {"CODEX_HOME": self.home, "CWD": self.cwd, "CONFIG_FILE": os.path.join(self.home, "config.toml"),
                "THREAD_ID": thread, "TURN_ID": turn, "MODEL": model, "LOGIN_ID": LOGIN_ID,
                "USER_CODE": USER_CODE}

    @staticmethod
    def filled(raw, values):
        for name, value in values.items():
            raw = raw.replace("@%s@" % name, json.dumps(value)[1:-1])
        return raw

    def lines(self, section, **values):
        lines = [self.filled(raw, self.values(**values)) for raw in self.sections[section]]
        if self.later is not None:
            old, new = '"cliVersion":"%s"' % FIXTURE_VERSION, '"cliVersion":"%s"' % LATER_VERSION
            lines = [line.replace(old, new) for line in lines]
        return lines

    def result(self, method, **values):
        raw = self.results.get(method)
        if raw is None:
            return None
        result = json.loads(self.filled(raw, self.values(**values)))["result"]
        if self.later is not None:
            result = self.as_later(method, result)
        return result

    def as_later(self, method, result):
        """A fixture answer as the later version would give it, the config
        Glint wrote honoured."""
        features, skills_off = read_written(self.home)
        if method == "initialize" and isinstance(result.get("userAgent"), str):
            result["userAgent"] = result["userAgent"].replace("/%s " % FIXTURE_VERSION, "/%s " % LATER_VERSION)
        elif method == "thread/start":
            result["thread"]["cliVersion"] = LATER_VERSION
        elif method == "skills/list":
            entry = result["data"][0]
            gone = set(self.later.get("skillsGone") or [])
            skills = [skill for skill in entry["skills"] if skill.get("name") not in gone]
            for skill in self.later.get("skills") or []:
                name = skill["name"]
                skills.append({"description": "A skill Codex ships with.", "enabled": name not in skills_off,
                               "name": name, "path": "%s/skills/.system/%s/SKILL.md" % (self.home, name),
                               "pluginId": None, "scope": "system"})
            if self.mode == "codex-0.172.0-user-skill":
                skills.append({"description": "A skill of the user's.", "enabled": True, "name": "my-notes",
                               "path": "/Users/tester/.agents/skills/my-notes/SKILL.md", "pluginId": None,
                               "scope": "user"})
            entry["skills"] = skills
        elif method == "experimentalFeature/list":
            data = result["data"]
            index = {entry["name"]: position for position, entry in enumerate(data)}

            def put(name, stage, enabled):
                entry = {"name": name, "stage": stage, "displayName": None, "description": None,
                         "announcement": None, "enabled": enabled, "defaultEnabled": True}
                if name in index:
                    data[index[name]] = entry
                else:
                    index[name] = len(data)
                    data.append(entry)

            for flag in self.later.get("flags") or []:
                name, stage = flag["name"], flag["stage"]
                off = features.get(name) is False and stage != "removed"
                if self.mode == "codex-0.172.0-stuck-flag" and name == STUCK_FLAG:
                    off = False
                put(name, stage, not off)
            for flag in self.later.get("removedStageEnabled") or []:
                put(flag["name"], "removed", True)
        return result

    def handle(self, message, write):
        method = message.get("method")
        if method is None:
            return
        if "id" not in message:
            if method == "initialized" and self.mode != "silent":
                for line in self.lines("after_initialized"):
                    write(line)
            return
        if self.mode == "silent":
            return
        request_id = message["id"]
        params = message.get("params") or {}

        def answer(result):
            write(dump({"id": request_id, "result": result}))

        if method == "thread/start":
            self.threads += 1
            thread = "thread-%d" % self.threads
            model = params.get("model") or DEFAULT_MODEL
            answer(self.result(method, thread=thread, model=model))
            for line in self.lines("after_thread_start", thread=thread, model=model):
                write(line)
        elif method == "turn/start":
            problem = input_problem(params.get("input"))
            if problem is not None:
                note("refused a turn/start: %s" % problem)
                write(dump({"id": request_id, "error": {"code": INVALID_PARAMS, "message": problem}}))
                return
            self.turn(params.get("threadId", "?"), answer, write, params.get("input"))
        elif method == "turn/interrupt":
            answer({})
            if self.live is not None:
                thread, turn = self.live
                self.live = None
                for line in self.lines("interrupted", thread=thread, turn=turn):
                    write(line)
        elif method == "thread/unsubscribe":
            thread = params.get("threadId", "?")
            answer({"status": "unsubscribed"})
            for line in self.lines("after_unsubscribe", thread=thread):
                write(line)
        elif method == "account/login/start" and params.get("type") == "chatgpt":
            self.browser_login(answer, write)
        elif method == "account/read" and (self.mode == "not-signed-in" or self.signed_out):
            answer({"account": None, "requiresOpenaiAuth": True})
        elif method == "experimentalFeature/list" and self.mode == "feature-enabled":
            result = self.result(method)
            for entry in result["data"]:
                if entry["name"] == "shell_tool":
                    entry["enabled"] = True
            answer(result)
        else:
            result = self.result(method)
            if result is None:
                write(dump({"id": request_id, "error": {"code": -32601, "message": "Method not found"}}))
            else:
                answer(result)

    def browser_login(self, answer, write):
        """The browser sign-in's start: the fixture's page, then - as if
        the user had finished in the browser - its completion; or, in
        browser-page-elsewhere, a page off OpenAI's host, left waiting for
        the cancel Glint must send."""
        result = json.loads(self.lines("browser_login")[0])["result"]
        if self.mode == "browser-page-elsewhere":
            result["authUrl"] = result["authUrl"].replace(BROWSER_HOST, ELSEWHERE_HOST, 1)
            answer(result)
            return
        answer(result)
        self.signed_out = False
        for line in self.lines("login_completed"):
            write(line)

    def turn(self, thread, answer, write, items):
        self.turns += 1
        turn = "turn-%d" % self.turns
        answer(self.result("turn/start", turn=turn))
        lines = echoing(self.lines("turn", thread=thread, turn=turn), items)
        if self.mode == "tool-item":
            self.live = (thread, turn)
            for line in lines[:1] + self.lines("tool_item", thread=thread, turn=turn):
                write(line)
        elif self.mode == "approval-request":
            self.live = (thread, turn)
            for line in lines[:1] + self.lines("approval_request", thread=thread, turn=turn):
                write(line)
        elif self.mode == "rate-limited":
            for line in self.lines("rate_limited_turn", thread=thread, turn=turn):
                write(line)
        elif self.mode == "die-mid-turn":
            for line in lines[:DIE_AFTER_LINES]:
                write(line)
            sys.stdout.flush()
            os._exit(1)
        else:
            for line in lines:
                write(line)


def write_line(line):
    sys.stdout.buffer.write(line.encode("utf-8") + b"\n")
    sys.stdout.flush()


def split_argv(argv):
    ours = {}
    rest = []
    index = 0
    while index < len(argv):
        arg = argv[index]
        index += 1
        name, inline = arg, None
        if arg.startswith("--") and "=" in arg:
            name, inline = arg.split("=", 1)
        if name == "--quiet":
            ours[name] = True
        elif name in ("--protocol", "--received"):
            if inline is None:
                if index >= len(argv):
                    raise Bad("%s needs a value" % name)
                inline = argv[index]
                index += 1
            ours[name] = inline
        else:
            rest.append(arg)
    return ours, rest


def main(argv):
    ours, rest = split_argv(argv)
    command = next((arg for arg in rest if not arg.startswith("-")), None)
    if command not in (None, "app-server"):
        note("`%s` is a real codex subcommand and this stand-in does not implement it; "
             "sign-in state must come from the real server's account/read (PLAN 5)." % command)
        return 2
    quiet = bool(ours.get("--quiet")) or os.environ.get("GLINT_FAKE_QUIET", "").lower() in TRUE_WORDS
    mode = ours.get("--protocol") or os.environ.get("GLINT_FAKE_PROTOCOL")
    if mode not in MODES:
        raise Bad("--protocol takes %s" % ", ".join(MODES))
    if mode == "strict-config-refused" and "--strict-config" in rest:
        # Before stdin is read: a start-up that ends with nothing answered.
        # Written whatever --quiet says: it is what the caller reads.
        sys.stderr.write("error: unexpected argument '--strict-config' found\n")
        return 1
    if mode == "dies-at-startup":
        sys.stderr.write("dyld[%d]: Symbol not found: _NSNewerThing\n" % os.getpid())
        return 1
    base = os.environ.get("FAKE_CODEX_DIR") or os.getcwd()
    path = os.path.join(base, "fixtures", FIXTURE)
    server = Server(mode, read_fixture(path), later_version(mode, base))

    received = None
    received_path = ours.get("--received") or os.environ.get("GLINT_FAKE_RECEIVED")
    if received_path:
        try:
            received = Received(os.path.expanduser(received_path))
        except OSError as error:
            raise Bad("cannot open --received %s: %s" % (received_path, error))

    if mode == "wedged":
        def outlive(number, _frame):
            # Noted, then ignored: a test asserts each rung of the quit
            # sequence, and SIGKILL still has to end the process.
            if received is not None:
                received.event(signal.Signals(number).name)
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(number, outlive)
        signal.alarm(WEDGED_ALARM_SECONDS)
    else:
        signal.signal(signal.SIGTERM, lambda *_: os._exit(143))

    if not quiet:
        note("protocol mode `%s`, answering from %s" % (mode, path))

    stdin = sys.stdin.buffer
    try:
        while True:
            line = stdin.readline()
            if not line:
                break
            if not line.strip():
                continue
            try:
                message = json.loads(line.decode("utf-8", "replace"))
            except ValueError:
                message = None
            if received is not None:
                # A screenshot's bytes never reach the disk: its digest does.
                kept = redacted(message)
                received.line(kept if kept is not None else line)
            if message is None:
                note("a stdin line is not JSON; not answered")
                continue
            if isinstance(message, dict):
                server.handle(message, write_line)
    except BrokenPipeError:
        quiet_exit()
    except KeyboardInterrupt:
        return 0

    if received is not None:
        received.event("stdin closed")
    if mode == "wedged":
        while True:
            time.sleep(3600)
    return 0


def quiet_exit():
    try:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
    except Exception:
        pass
    os._exit(0)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Bad as error:
        note(str(error))
        note("run `%s --help`" % PROG)
        sys.exit(1)
    except BrokenPipeError:
        quiet_exit()
__FAKE_CODEX_PY__
)

exec "$PYTHON" -c "$PROGRAM" "$@"
