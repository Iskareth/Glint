#!/bin/sh
# Tools/fake-claude.sh - a stand-in for `claude` that answers what it is sent
# from committed data instead of spending subscription usage (PLAN 4.11,
# ARCHITECTURE "Tooling").
#
# WHAT THIS IS
#   A stand-in for
#       claude -p --input-format stream-json --output-format stream-json
#   run as `fake-claude.sh --protocol MODE` (M3). It reads one JSON object per
#   line from stdin (the lines Glint sends) and *answers* each one the way the
#   CLI does - `/config` and `/clear` as local commands, a user message as a
#   model turn, an interrupt with its receipt - from committed, scrubbed data,
#   so ClaudeCodeEngine and the act session can be driven through a real child
#   process: real pipes, a real pid, real signals. See --help.
#
#   It never contacts a provider, never reads a credential, and never spawns
#   the real `claude` binary.
#
#   Removed 2026-12-02: the default replay mode, which played back a
#   `Tools/spike-claude.py --record` capture turn by turn with reconstructed
#   delays. Nothing launched it - every caller passes --protocol - and the
#   app's simulated mode runs FakeEngine in-process. Protocol mode is
#   unchanged; without --protocol (or GLINT_FAKE_PROTOCOL) the script now
#   exits 1 and says so.
#
# WHAT THIS IS NOT
#   Not a model, not a mock of Claude's behaviour: it reads what you send only
#   to pick which recorded shape answers it; the shapes are the measured ones,
#   the words are not a model's.
#
# IMPLEMENTATION NOTE - why a .sh file runs Python
#   The name and the entry point are shell, as PLAN 4.11 names the file, but
#   the engine below is an embedded Python 3 program: reading JSON lines,
#   editing them in place and answering by their shape is not something sh can
#   do without forking per line. python3 ships with the Command Line Tools, and
#   the program targets 3.8+. The shell part - --help and locating python3 and
#   the fixtures - is POSIX sh and runs under bash 3.2.
#
# COST
#   Zero. There is no live path in this file and no flag that adds one.

set -u

PROG_NAME=fake-claude.sh

usage() {
	cat <<'EOF'
fake-claude.sh - answer stream-json from committed data, as if it were `claude -p`

USAGE
  Tools/fake-claude.sh --protocol MODE [options] [any claude flags, tolerated]

  Reads newline-delimited JSON on stdin, one message per line, and answers
  each by what it is (below), with no delays. Exits 0 when stdin closes,
  which is what the real CLI does (ENGINES 4a L4). --protocol is required:
  the replay mode that played back a `spike-claude.py --record` capture was
  removed on 2026-12-02 (nothing launched it).

PROTOCOL MODE - answering what is sent, for tests of the real process path
  --protocol MODE     Answer each stdin line the way the real CLI does, in the
                      shapes ENGINES 4a measured:
                        `/clear`          conversation_reset, init, and a
                                          `local_command` result (L7)
                        any other `/...`  init, a synthetic assistant message
                                          and a `local_command` result - the
                                          measured `/model` answer (Q11). The
                                          real answer to the engine's
                                          `/config thinking=false` is
                                          unmeasured (L3); this is the shape
                                          every measured local command has.
                        a user message    a model turn, as MODE says
                        a user message    by its shape - `content` a list -
                        of blocks         a model turn as MODE says, never a
                                          command, whatever its text begins
                                          with (M5: a screenshot turn). The
                                          blocks must be image blocks then one
                                          text block, each image
                                          {"type":"image","source":{"type":
                                          "base64","media_type":"image/png" or
                                          "image/jpeg","data":...}} whose bytes
                                          start with that type's signature;
                                          anything else is answered with an
                                          error `result`. A line of several
                                          megabytes is read whole.
                        an interrupt      the recorded receipt, with the
                        control_request   caller's request_id (L6)
                      and exit 0 when stdin closes (L4). Every line comes from
                      Tools/fixtures/fake-claude-protocol.jsonl - committed,
                      scrubbed, and kept byte-identical to the tests'
                      WireFixtures - never from a `.local.` capture, so it
                      behaves the same on every checkout. There are no delays
                      beyond --chunk-delay-ms. MODE:
                        answer            the scrubbed rewrite turn
                        large             a turn of more than 64 KB of text,
                                          whose `assistant` and `result` lines
                                          are each longer than a pipe buffer,
                                          after 128 KB written to stderr
                        hold              the interrupted turn up to its first
                                          delta, then nothing until an
                                          interrupt control_request; then the
                                          receipt and the recorded end (L6)
                        tool-in-init      every init reports a tool, `Bash`:
                                          the G1 failure
                        die-at-start      the first `/clear`'s first line, its
                                          conversation_reset, then exit 1:
                                          a CLI that dies while Glint's
                                          start-up check waits for its init
                        die-mid-turn      eight lines of the turn - init to the
                                          fourth delta - then exit 1
                        clear-unanswered  as answer, but every `/clear` after
                                          the first gets no reply: the first
                                          is the engine's start-up check, so
                                          this is a started process that
                                          never confirms a reset
                        cli-2.1.323       as answer, but as Claude Code
                                          2.1.323 answers (ENGINES 4f):
                                          `/clear` with conversation_reset,
                                          system/background_tasks_changed,
                                          the init and the local result, and
                                          every init 2.1.323's, whose
                                          `plugins` lists - as objects
                                          {"name", "path": "builtin",
                                          "source"} - each of the three
                                          measured built-ins that --settings'
                                          enabledPlugins does not set false
                                          (--builtin-plugins replaces the
                                          three)
                      READ-MODE RESILIENCE MODES (lane A, 2026-11-27) answer
                      as `answer` does, each with one change a Claude Code
                      Glint has not seen might bring - every line still the
                      fixture's, edited in place as tool-in-init edits one:
                        leftover-tool     every init lists the built-in tools
                                          --leftover-tools names (default
                                          EndConversation) that --tools ""
                                          left, each left out when
                                          --disallowedTools names it, unless
                                          --sticky-tools
                        plugin-with-tool  each built-in plugin an init lists
                                          (--builtin-plugins) brings a server
                                          plugin:<name>:helper and its tool
                                          mcp__plugin_<name>_helper__run,
                                          gone with the plugin
                        stray-lines       before every answer, a line that is
                                          not JSON, a JSON object with no
                                          type and a control_response nobody
                                          asked for
                        tool-use-block    the model turn's text block starts
                                          as a tool_use block instead
                        server-tool-use-block  as a server_tool_use block
                        unknown-block     as a block of a type no Glint knows
                        hook-line         every /clear's answer carries a
                                          system/hook_started line before its
                                          init
                        clear-model-turn  /clear is answered by a model turn:
                                          the rewrite turn, deltas and all
                        reject-flag       a spawn given --reject-flag's flag
                                          writes commander's line for it -
                                          "error: unknown option '<flag>'" -
                                          to stderr and exits 1 before
                                          reading stdin; without it, answer
                        silent            answers nothing; exits 0 on stdin EOF
                        wedged            answers the local commands, then
                                          nothing; deaf to stdin EOF, and
                                          outlives SIGINT, SIGTERM and SIGHUP
                                          - each noted in --received - so only
                                          SIGKILL ends it, or its own 60 s
                                          alarm, so a failed test cannot leave
                                          one behind
                      ACT MODES (M8) answer as the act recipe's CLI does, from
                      Tools/fixtures/fake-claude-act.jsonl - ActWireFixtures,
                      byte for byte - writing in its own cwd, the
                      --permission-mode it was given, and what is left of the
                      init once --settings' deniedMcpServers and
                      --disallowedTools are applied (ENGINES 4e F4). As the
                      CLI does, every act and learn init lists the bound
                      server's other tools (list_issues, save_comment) until
                      --disallowedTools removes them (F7w, F7). When HOME is a
                      test folder - its path holds `glint-act-home` - it
                      writes a connection log for each server it lists, as
                      2.1.278 does: HOME/Library/Caches/claude-cli-nodejs/
                      <cwd, non-alphanumerics as dashes>/mcp-logs-<server>/
                      <time>.jsonl (CROSSCUT-1). `/clear`
                      is answered locally; the act message - its input read
                      from its one line starting with `{` - with the model's
                      tool_use and a can_use_tool; an allow with the
                      tool_result, then - under --max-turns 1 - the
                      error_max_turns end (L4b), else closing words; a deny
                      with the measured end, then exit 1 (L2). MODE:
                        act-call                 the bound call, as asked
                        act-deviating-input      a placeholder replaced
                        act-extra-key            an `assignee` added
                        act-second-call          two can_use_tool at once
                        act-cancel               the request withdrawn, then
                                                 denied by something else
                        act-cancel-approved      withdrawn, then it ran
                        act-cancel-errored       withdrawn, then it ran and
                                                 the vendor answered an error
                        act-allow-crosses-cancel the allow crosses a
                                                 withdrawal: the cancel, then
                                                 the result
                        act-elicitation          a form elicitation after the
                                                 allow; the result after its
                                                 answer
                        act-org-ask              the organisation's reason
                        act-result-without-allow a result before any answer
                        act-foreign-tool-use-id  the result names another call
                        act-extra-server         a connector the binding
                                                 never listed, until the
                                                 settings deny it
                        act-extra-server-sticky  one no deny list removes
                        act-extra-tool           a tool the binding never
                                                 listed (drift), until
                                                 --disallowedTools removes it
                        act-pending              the connector never connects
                        act-pending-then-connected  pending at the first
                                                 /clear only
                        act-needs-auth           the connector needs sign-in
                        act-mode-change          a status naming acceptEdits
                        act-unknown-inbound      a hook_callback request
                        act-text-only            words, no call
                        act-discovery            three connectors and one
                                                 needing sign-in
                        act-learn                an example call, then
                                                 dontAsk's own denial (L4c)
                        act-learn-calls          an example call that reaches
                                                 can_use_tool
                        act-learn-runs           an example call that ran:
                                                 its result a success
                        act-learn-runs-spill     as act-learn-runs, its result
                                                 saved as act-spill saves one
                        act-unasked-call         the model's call and no
                                                 can_use_tool: something else
                                                 approved it; nothing more
                        act-result-in-grace      as act-unasked-call, and the
                                                 call's result, a success,
                                                 written once stdin closes -
                                                 while Glint ends it
                        act-hold-after-allow     nothing after the allow
                        act-joiner               the turn's own init lists a
                                                 connector the /clear's did not
                        act-clear-not-local      `/clear` answered as a model
                                                 turn
                      Lane A part 2 (2026-11-27): what an act on a Claude Code
                      Glint has not seen may meet, each the fixture's own lines
                      edited in place:
                        act-capability-gone      every init without
                                                 msg_lifecycle_v1 (CA-1)
                        act-clear-unmarked       `/clear`'s result without
                                                 local_command, no model turn
                                                 (CA-2)
                        act-end-conversation     every init lists
                                                 EndConversation, which
                                                 --disallowedTools does not
                                                 remove (CA-9)
                        act-builtin-tool         every init lists
                                                 ListMcpResourcesTool until
                                                 --disallowedTools removes it
                                                 (CA-8)
                        act-builtin-sticky       as act-builtin-tool, and no
                                                 --disallowedTools removes it
                        act-unseen-request       the act message answered with
                                                 a control request of a subtype
                                                 no CLI has sent (CA-10)
                        act-spill                as act-call, the result saved
                                                 as 2.1.278 saves one over
                                                 50,000 characters (L4a): a
                                                 file under the project folder
                                                 of its cwd in CLAUDE_CONFIG_DIR
                                                 - only one whose name holds
                                                 `glint-act-config` - and a
                                                 `<persisted-output>` pointer
                                                 to it as the result
                        act-spill-linked         as act-spill, the project
                                                 folder a link to a folder
                                                 beside `projects`
                      The act-chat modes answer an act conversation from the
                      chat* lines, as M1 measured one
                      (2026-11-12): an init after every user message; the
                      tools of --settings' permissions.allow run with no
                      can_use_tool, every other call is asked about, one at
                      a time; a deny WITHOUT interrupt comes back an error
                      carrying the message it was sent, non_execution_kind
                      permission-rule, and the turn goes on; a deny with
                      interrupt ends as L2, exit 1. MODE:
                        act-chat                 message 1 looks up the teams
                                                 (list_teams) and asks a
                                                 question; message 2 calls
                                                 save_issue - allowed, it
                                                 runs; denied without
                                                 interrupt, a revised call is
                                                 asked about anew; later
                                                 messages, a line of text
                        act-chat-two-asks        two save_issue calls in one
                                                 message, the second asked
                                                 about once the first is
                                                 answered (M1 d); a deny with
                                                 interrupt at the first gives
                                                 the second L2's rejected
                                                 result too (DERIVED from
                                                 2.1.278's bundle)
                        act-chat-org-ask-read    a list_teams call asked about
                                                 with an organisation's reason
                        act-chat-unasked-write   a save_issue call that runs
                                                 with no can_use_tool
                        act-chat-max-turns       a lookup, then error_max_turns;
                                                 the next message is answered
                        act-chat-allowed-no-result  the turn ends after the
                                                 allow with no result
                        act-chat-text-only       a line of text, every message
                        act-chat-withdraw        the request withdrawn, then
                                                 the CLI's own denial
                        act-chat-spill           a lookup whose result is saved
                                                 as act-spill saves one, then a
                                                 question; message 2, the same
                                                 lookup and a save_issue asked
                                                 about
                        act-chat-spill-linked    as act-chat-spill's first
                                                 message, the project folder a
                                                 link to a folder beside
                                                 `projects`
                        act-chat-spill-running   a lookup and a save_issue in
                                                 one message: the lookup's
                                                 result saved while it runs,
                                                 the save_issue asked about,
                                                 and the lookup's result only
                                                 once that is answered
                      Lines the fixture marks DERIVED were never captured.
                      SIGTERM ends every other mode with status 143, the real
                      CLI's (ENGINES 3.7). Not modelled, because nothing
                      measured them: what SIGINT does to the real CLI beyond
                      ending the turn, an interrupt with no turn in flight
                      (answered with a bare receipt here), control subtypes
                      other than `interrupt` (not answered), and a second user
                      message while one is held (answered like the first).
  --builtin-plugins LIST
                      Comma-separated plugin sources (`x@builtin`) every init
                      lists as built-ins, each left out when --settings (inline
                      JSON or a file) sets it false in enabledPlugins. In any
                      protocol or act mode; `cli-2.1.323`'s default is the
                      three 2.1.323 loads, every other mode's none.
  --installed-plugin SOURCE
                      One more plugin every init lists, as an installed one:
                      {"name", "path": "/glint-fixture/plugins/<name>",
                      "source": SOURCE} - not a built-in.
  --sticky-plugins    enabledPlugins is ignored: every listed plugin stays
                      listed, as on a CLI the setting does not reach.
  --sourceless-builtins
                      Each built-in is listed as {"name", "path": "builtin"}
                      with no "source" - a shape no Claude Code has been seen
                      to send (lane A's fix round, CR-4) - and still left out
                      when enabledPlugins sets its <name>@builtin false.
  --leftover-tools LIST
                      `leftover-tool`'s built-in tools, comma-separated.
  --sticky-tools      --disallowedTools is ignored by `leftover-tool`.
  --reject-flag FLAG  `reject-flag`'s flag, e.g. --effort.
  --chunk-bytes N     Write each line in N-byte pieces rather than in one
                      write, so a consumer's line buffering is exercised
                      (PLAN 7 M3 asks for partial-line fixtures). Default 0,
                      meaning whole lines.
  --chunk-delay-ms MS Gap between those pieces. Default 0.
  --received PATH     Append every stdin line to PATH as it arrives, so a test
                      can assert what was written and in what order. Lines of
                      the fake's own, {"fake_claude_event": ...}, mark stdin
                      closing ("stdin closed") and each signal `wedged`
                      outlives ("SIGINT", "SIGTERM", "SIGHUP"), so the order
                      of a whole quit sequence can be asserted too. An image
                      block's data is noted as "sha256:<hex>:<length>" of its
                      base64, never the image. For tests only: it puts what
                      the caller sent on disk, so never point it at a session
                      carrying real text.

OPTIONS - other
  --quiet             No notes on stderr of the mode it runs or of stdin
                      closing. Refusals are still said.
  -h, --help          This text.
  -v, --version       The version string recorded in the protocol fixture's
                      `init` line, marked as a replay. Nothing is fabricated.

ENVIRONMENT
  Every option above has an environment variable. The variables exist
  because the drop-in case cannot pass flags: when this script stands in for
  `claude`, the caller supplies claude's argv and nothing of ours. Flags win
  over the environment.

    GLINT_FAKE_PROTOCOL          --protocol
    GLINT_FAKE_QUIET             --quiet             (1/true/yes)
    GLINT_FAKE_CHUNK_BYTES       --chunk-bytes
    GLINT_FAKE_CHUNK_DELAY_MS    --chunk-delay-ms
    GLINT_FAKE_RECEIVED          --received
    GLINT_FAKE_BUILTIN_PLUGINS   --builtin-plugins
    GLINT_FAKE_INSTALLED_PLUGIN  --installed-plugin
    GLINT_FAKE_STICKY_PLUGINS    --sticky-plugins    (1/true/yes)
    GLINT_FAKE_SOURCELESS_BUILTINS --sourceless-builtins (1/true/yes)
    GLINT_FAKE_LEFTOVER_TOOLS    --leftover-tools
    GLINT_FAKE_STICKY_TOOLS      --sticky-tools      (1/true/yes)
    GLINT_FAKE_REJECT_FLAG       --reject-flag

DROP-IN COMPATIBILITY - exactly how far it goes
  Works:
    - Any claude flag may be passed. The flags that take a value, take a
      list, or take an optional value are known by name (from `claude
      --help`, Claude Code 2.1.278) so their values are consumed rather than
      mistaken for something else; the act modes read the ones the act
      recipe passes. Unknown flags are ignored.
    - Nothing is written to stdout before the first stdin message, which is
      what a warm real process does (ENGINES 4a L4, Q1).
    - Exits 0 on stdin EOF; exits 0 quietly if the consumer closes the pipe.

  Does not work:
    - Session ids, uuids and timestamps are the fixture's and repeat.
    - Only the `-p` stream-json path exists. Subcommands (`auth status`,
      `mcp list`, ...) are refused with a message rather than answered, so
      nothing here can be mistaken for real sign-in state (PLAN 5).
    - `--output-format text|json` is not implemented; stream-json is emitted
      whatever it says.

EXIT CODES
  0  stdin closed, or --help / --version printed
  1  no --protocol, an unknown MODE, an unreadable fixture or a bad option
     value; also the modes that end as a dying or refusing CLI does
  2  a subcommand was requested, which this stand-in does not implement
  143  SIGTERM, as the real CLI (ENGINES 3.7); `wedged` outlives it

EXAMPLES
  printf '%s\n' '{"type":"user","message":{"role":"user","content":"/clear"}}' \
    | Tools/fake-claude.sh --protocol answer
  GLINT_FAKE_PROTOCOL=answer Tools/fake-claude.sh --version
EOF
}

# --help before anything else, so it works even without python3.
for arg in "$@"; do
	case $arg in
	-h | --help)
		usage
		exit 0
		;;
	esac
done

# Resolve this script's directory, following symlinks, so a copy symlinked as
# `claude` on PATH still finds Tools/fixtures/.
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
*/*) FAKE_CLAUDE_DIR=$(cd "${self%/*}" && pwd) ;;
*) FAKE_CLAUDE_DIR=$(pwd) ;;
esac
export FAKE_CLAUDE_DIR

# python3: PATH first, then the Command Line Tools copy.
PYTHON=""
if command -v python3 >/dev/null 2>&1; then
	PYTHON=python3
elif [ -x /usr/bin/python3 ]; then
	PYTHON=/usr/bin/python3
else
	echo "$PROG_NAME: python3 not found; it ships with the Xcode Command Line Tools" >&2
	exit 1
fi

# The program. Held in a variable rather than piped into python3, because
# stdin belongs to the caller's messages.
PROGRAM=$(
	cat <<'__FAKE_CLAUDE_PY__'
"""Protocol engine for Tools/fake-claude.sh. See that file's --help."""

import base64
import hashlib
import json
import os
import re
import signal
import sys
import time

PROG = "fake-claude.sh"

# ---------------------------------------------------------------------------
# 1. The flag surface of the real CLI, so every claude argv is tolerated.
#    Taken from `claude --help`, Claude Code 2.1.278, plus the two
#    undocumented *-file forms the spike's spawn recipe uses (ENGINES 3.3).
# ---------------------------------------------------------------------------

CLAUDE_ONE_VALUE = set("""
--agent --agents --append-system-prompt --append-system-prompt-file
--autocompact --debug-file --effort --environment --fallback-model
--json-schema --max-budget-usd --model -n --name --input-format
--output-format --permission-mode --permission-prompts --plugin-dir
--plugin-url --remote-control-session-name-prefix --session-id
--setting-sources --settings --system-prompt --system-prompt-file
--system-prompt-snapshot --permission-prompt-tool --max-turns
""".split())

# `<values...>`: commander consumes arguments until the next one starting "-".
CLAUDE_VARIADIC = set("""
--add-dir --allowedTools --allowed-tools --betas --disallowedTools
--disallowed-tools --file --mcp-config --tools
""".split())

# `[value]`: consumes the next argument only when it does not start with "-".
CLAUDE_OPTIONAL_VALUE = set("""
--cloud -d --debug --from-pr --prompt-suggestions --remote-control -r
--resume --teleport -w --worktree
""".split())

CLAUDE_SUBCOMMANDS = set("""
agents attach auth auto-mode doctor gateway import install kill logs mcp
plugin plugins project respawn rm setup-token stop ultrareview update upgrade
""".split())

# ---------------------------------------------------------------------------
# 2. Our own options.
# ---------------------------------------------------------------------------

OUR_ONE_VALUE = set("""
--chunk-bytes --chunk-delay-ms --protocol --received --builtin-plugins
--installed-plugin --leftover-tools --reject-flag
""".split())

OUR_BOOL = set("""
--quiet --sticky-plugins --sticky-tools --sourceless-builtins
""".split())

TRUE_WORDS = ("1", "true", "yes", "on")


class Bad(Exception):
    """A usage error: message, exit code 1."""


def note(msg):
    sys.stderr.write("%s: %s\n" % (PROG, msg))


def env_str(name):
    value = os.environ.get(name)
    if value is None:
        return None
    return value


def env_flag(name):
    value = os.environ.get(name)
    if value is None:
        return False
    return value.strip().lower() in TRUE_WORDS


def env_number(name, default, whole=False):
    value = os.environ.get(name)
    if value is None or not value.strip():
        return default
    try:
        return int(value) if whole else float(value)
    except ValueError:
        raise Bad("%s is not a number: %r" % (name, value))


def split_argv(argv):
    """Return (ours, claude_args). Ours is a dict; claude_args is a list."""
    ours = {}
    rest = []
    index = 0
    count = len(argv)
    while index < count:
        arg = argv[index]
        index += 1

        name, inline = arg, None
        if arg.startswith("--") and "=" in arg:
            name, inline = arg.split("=", 1)

        if name in OUR_BOOL:
            if inline is not None:
                raise Bad("%s takes no value" % name)
            ours[name] = True
            continue

        if name in OUR_ONE_VALUE:
            if inline is not None:
                ours[name] = inline
                continue
            if index >= count:
                raise Bad("%s needs a value" % name)
            ours[name] = argv[index]
            index += 1
            continue

        # Not ours: keep it, and swallow its value(s) so a later pass does not
        # read them as something else.
        rest.append(arg)
        if inline is not None:
            continue
        if name in CLAUDE_ONE_VALUE:
            if index < count:
                rest.append(argv[index])
                index += 1
            continue
        if name in CLAUDE_VARIADIC:
            while index < count and not argv[index].startswith("-"):
                rest.append(argv[index])
                index += 1
            continue
        if name in CLAUDE_OPTIONAL_VALUE:
            if index < count and not argv[index].startswith("-"):
                rest.append(argv[index])
                index += 1
            continue
    return ours, rest


def claude_value(rest, names):
    """The value the caller gave one of `names`, or None."""
    index = 0
    while index < len(rest):
        arg = rest[index]
        if arg.startswith("--") and "=" in arg:
            head, tail = arg.split("=", 1)
            if head in names:
                return tail
        elif arg in names:
            if index + 1 < len(rest):
                return rest[index + 1]
            return ""
        index += 1
    return None


def claude_has(rest, names):
    for arg in rest:
        head = arg.split("=", 1)[0]
        if head in names:
            return True
    return False


def first_positional(rest):
    index = 0
    while index < len(rest):
        arg = rest[index]
        if arg.startswith("-"):
            name = arg.split("=", 1)[0]
            index += 1
            if "=" in arg:
                continue
            if name in CLAUDE_ONE_VALUE and index < len(rest):
                index += 1
            elif name in CLAUDE_VARIADIC:
                while index < len(rest) and not rest[index].startswith("-"):
                    index += 1
            elif name in CLAUDE_OPTIONAL_VALUE:
                if index < len(rest) and not rest[index].startswith("-"):
                    index += 1
            continue
        return arg
    return None


# ---------------------------------------------------------------------------
# 3. Lines in and out.
# ---------------------------------------------------------------------------


def read_lines(path):
    """Raw bytes per non-empty line, plus the parsed object (or None)."""
    try:
        with open(path, "rb") as handle:
            blob = handle.read()
    except OSError as error:
        raise Bad("cannot read %s: %s" % (path, error))
    raw = []
    parsed = []
    for chunk in blob.split(b"\n"):
        if not chunk.strip():
            continue
        raw.append(chunk)
        try:
            obj = json.loads(chunk.decode("utf-8", "replace"))
        except ValueError:
            obj = None
        parsed.append(obj if isinstance(obj, dict) else None)
    return raw, parsed


def is_text_delta(obj):
    if obj is None or obj.get("type") != "stream_event":
        return False
    inner = obj.get("event")
    if not isinstance(inner, dict) or inner.get("type") != "content_block_delta":
        return False
    delta = inner.get("delta")
    return isinstance(delta, dict) and delta.get("type") == "text_delta"


def find_first_init(parsed):
    for index, obj in enumerate(parsed):
        if obj is not None and obj.get("type") == "system" and obj.get("subtype") == "init":
            return index
    return None


class Out(object):
    def __init__(self, chunk_bytes, chunk_delay_ms):
        self.stream = sys.stdout.buffer
        self.chunk_bytes = chunk_bytes
        self.chunk_delay = chunk_delay_ms / 1000.0

    def line(self, raw):
        data = raw + b"\n"
        if self.chunk_bytes <= 0:
            self._write(data)
            return
        for start in range(0, len(data), self.chunk_bytes):
            self._write(data[start:start + self.chunk_bytes])
            if self.chunk_delay > 0 and start + self.chunk_bytes < len(data):
                time.sleep(self.chunk_delay)

    def _write(self, data):
        self.stream.write(data)
        self.stream.flush()


# ---------------------------------------------------------------------------
# 4. Entry point.
# ---------------------------------------------------------------------------


def as_float(ours, name, default):
    if name not in ours:
        return default
    try:
        return float(ours[name])
    except ValueError:
        raise Bad("%s needs a number, got %r" % (name, ours[name]))


def as_int(ours, name, default):
    if name not in ours:
        return default
    try:
        return int(ours[name])
    except ValueError:
        raise Bad("%s needs a whole number, got %r" % (name, ours[name]))


def main(argv):
    ours, rest = split_argv(argv)

    if claude_has(rest, ("--version", "-v")):
        return print_version(ours)

    command = first_positional(rest)
    if command in CLAUDE_SUBCOMMANDS:
        # Worded as it was before 2026-12-02, byte for byte: what protocol
        # mode says here is unchanged ("replays" now means the fixture's lines).
        note(
            "`%s` is a real CLI subcommand and this stand-in does not implement it. "
            "It replays a recorded stream-json capture and nothing else; sign-in "
            "state must come from the real `claude auth status` (PLAN 5)." % command
        )
        return 2

    quiet = bool(ours.get("--quiet")) or env_flag("GLINT_FAKE_QUIET")

    # Protocol mode reads only its own committed fixtures, so it works on any
    # checkout. It is the only mode: the replay mode, which played back a
    # `.local` capture turn by turn, was removed on 2026-12-02 - nothing
    # launched it.
    protocol = ours.get("--protocol") or env_str("GLINT_FAKE_PROTOCOL")
    if not protocol:
        raise Bad("--protocol MODE is required: the replay mode was removed on 2026-12-02")
    return run_protocol(protocol, ours, quiet, rest)


def print_version(ours):
    """The protocol fixture's own recorded version, never a fabricated one."""
    base = os.environ.get("FAKE_CLAUDE_DIR") or os.getcwd()
    fixture = os.path.join(base, "fixtures", PROTOCOL_FIXTURE)
    version = "unknown"
    if os.path.isfile(fixture):
        _raw, parsed = read_lines(fixture)
        index = find_first_init(parsed)
        if index is not None:
            version = str(parsed[index].get("claude_code_version", "unknown"))
    print("%s (recorded by Claude Code, replayed by %s - not the real CLI)"
          % (version, PROG))
    return 0


# ---------------------------------------------------------------------------
# 5. Protocol mode: answer what is sent, from committed data.
#    The engine's first message is `/config thinking=false`, and a fake that
#    replayed recorded turns in order would hand it a model turn (why the
#    replay mode, removed 2026-12-02, could not serve ClaudeCodeEngine). This
#    answers each line by what it is, the way the real CLI does, so the
#    engine can be run against a real child process.
# ---------------------------------------------------------------------------

PROTOCOL_FIXTURE = "fake-claude-protocol.jsonl"
PROTOCOL_SECTIONS = ("model_turn", "local_command", "clear", "interrupted_turn", "clear_2_1_323")
PROTOCOL_MODES = ("answer", "large", "hold", "tool-in-init", "die-at-start", "die-mid-turn",
                  "clear-unanswered", "silent", "wedged", "cli-2.1.323",
                  "leftover-tool", "plugin-with-tool", "stray-lines", "tool-use-block",
                  "server-tool-use-block", "unknown-block", "hook-line", "clear-model-turn", "reject-flag")

# The block each block mode's model turn starts with instead of its text
# block: the Messages API's tool_use and server_tool_use shapes, and a type no
# Glint knows. The fixture's text block, `{"type":"text","text":""}`, is
# replaced in place.
BLOCK_MODES = {
    "tool-use-block": {"type": "tool_use", "id": "toolu_glint_fixture", "name": "WebSearch", "input": {}},
    "server-tool-use-block": {"type": "server_tool_use", "id": "srvtoolu_glint_fixture", "name": "web_search",
                              "input": {}},
    "unknown-block": {"type": "glint_fixture_block", "id": "glint_fixture"},
}
TEXT_BLOCK = b'{"type":"text","text":""}'
# `stray-lines`: what a CLI might print on stdout that is not one of the
# protocol's lines. Glint's own words, never captured.
STRAY_LINES = (b"A newer Claude Code is available (glint fixture)",
               b'{"glint_fixture_note":"no type"}',
               b'{"type":"control_response","response":{"subtype":"glint_fixture","request_id":"nobody-asked"}}')

# The built-in plugins Claude Code 2.1.323 loads under Glint's read-only
# recipe, measured 2026-11-16 (docs/ENGINES.md 4f): `cli-2.1.323` lists them
# unless --settings' enabledPlugins turns them off.
MEASURED_BUILTINS = ("cc-plugin-agents-md@builtin", "cc-plugin-privacy@builtin",
                     "cc-plugin-plugin-authoring@builtin")

# `large`: copies of the scrubbed answer the turn streams, one per delta.
# 1000 copies are about 143 KB of text, so the `assistant` and `result` lines,
# which each carry the whole answer as the real CLI's do, are each longer than
# a 64 KB pipe buffer. ClaudeProcessTests asserts this number: change both.
LARGE_REPEAT = 1000
# `large` writes this much to stderr before answering, so a host that does not
# drain stderr blocks the fake before its first byte of answer.
LARGE_STDERR_BYTES = 128 * 1024
# `die-mid-turn`: the init, the status, message_start, content_block_start and
# four deltas - enough that text has reached the consumer when it dies.
DIE_AFTER_LINES = 8
# `wedged` ignores everything but SIGKILL; this bounds how long it can outlive
# a test that failed before killing it.
WEDGED_ALARM_SECONDS = 60


def read_protocol_fixture(path):
    """{section: [(raw bytes, parsed object)]}, in file order."""
    if not os.path.isfile(path):
        raise Bad("no protocol fixture at %s" % path)
    raw, parsed = read_lines(path)
    sections = {}
    current = None
    for line, obj in zip(raw, parsed):
        if obj is None:
            raise Bad("%s: a line is not a JSON object" % path)
        if "fake_claude_protocol" in obj:
            continue
        if "fake_claude_section" in obj:
            current = obj["fake_claude_section"]
            sections[current] = []
            continue
        if current is None:
            raise Bad("%s: a line comes before any section header" % path)
        sections[current].append((line, obj))
    missing = [name for name in PROTOCOL_SECTIONS if not sections.get(name)]
    if missing:
        raise Bad("%s has no %s section" % (path, ", ".join(missing)))
    return sections


def is_init(obj):
    return obj.get("type") == "system" and obj.get("subtype") == "init"


def dump(obj):
    """Compact, key order kept, UTF-8 as is - the CLI's own spelling."""
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


# A user message carrying screenshots (M5): `content` is a list of image
# blocks, then one text block - the Messages API's own shape, which the real
# CLI's streaming input takes (ENGINES 4b I1). These are the two media types
# Glint encodes, and the signature each one's bytes must start with.
IMAGE_SIGNATURES = {
    "image/png": b"\x89PNG\r\n\x1a\n",
    "image/jpeg": b"\xff\xd8\xff",
}


def parts_problem(content):
    """None when `content` is screenshots, then exactly one text block - the
    shape Glint sends - and otherwise why it is not."""
    if not content:
        return "an empty content list"
    images, text = content[:-1], content[-1]
    if (not isinstance(text, dict) or set(text) != {"type", "text"} or text.get("type") != "text"
            or not isinstance(text.get("text"), str)):
        return "the last block is not one text block"
    if not images:
        return "a content list with no image: Glint sends text alone as a string"
    for block in images:
        if not isinstance(block, dict) or set(block) != {"type", "source"} or block.get("type") != "image":
            return "a block before the text is not an image block"
        source = block["source"]
        if (not isinstance(source, dict) or set(source) != {"type", "media_type", "data"}
                or source.get("type") != "base64"):
            return "an image block's source is not inline base64 data"
        signature = IMAGE_SIGNATURES.get(source.get("media_type"))
        if signature is None:
            return "an image's media type is not png or jpeg"
        try:
            data = base64.b64decode(source.get("data") or "", validate=True)
        except (ValueError, TypeError):
            return "an image's data is not base64"
        if not data.startswith(signature):
            return "an image's bytes do not start with its media type's signature"
    return None


def digest(text):
    """What --received keeps of an image's base64: its SHA-256 and length,
    never the image."""
    return "sha256:%s:%d" % (hashlib.sha256(text.encode("utf-8")).hexdigest(), len(text))


def redacted(message):
    """`message` with every image block's data replaced by its digest, or
    None when it carries none."""
    inner = message.get("message")
    content = inner.get("content") if isinstance(inner, dict) else None
    if not isinstance(content, list):
        return None
    copy = json.loads(json.dumps(message))
    for block in copy["message"]["content"]:
        source = block.get("source") if isinstance(block, dict) else None
        if isinstance(source, dict) and isinstance(source.get("data"), str):
            source["data"] = digest(source["data"])
    return dump(copy)


def user_text(message):
    """A user line's text: a string, or the text blocks of a content list."""
    inner = message.get("message")
    content = inner.get("content") if isinstance(inner, dict) else None
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "".join(block.get("text", "") for block in content
                       if isinstance(block, dict) and block.get("type") == "text")
    return None


def read_settings(rest):
    """The caller's --settings: inline JSON (the read-only recipe's) or a
    file's path (the act recipe's). {} when absent."""
    value = claude_value(rest, ("--settings",))
    if not value:
        return {}
    try:
        if value.lstrip().startswith("{"):
            settings = json.loads(value)
        elif os.path.isfile(value):
            with open(value, "rb") as handle:
                settings = json.loads(handle.read().decode("utf-8"))
        else:
            return {}
    except ValueError:
        raise Bad("--settings is not JSON")
    return settings if isinstance(settings, dict) else {}


class Plugins(object):
    """What `init.plugins` lists, as 2.1.323 lists it (ENGINES 4f): an object
    per built-in, {"name", "path": "builtin", "source": "<name>@builtin"},
    and one per --installed-plugin, {"name", "path": <a folder>, "source"} -
    each left out when --settings' enabledPlugins sets its source to false,
    unless --sticky-plugins: a CLI the setting does not reach."""

    def __init__(self, ours, rest, default_builtins):
        listed = ours.get("--builtin-plugins")
        if listed is None:
            listed = env_str("GLINT_FAKE_BUILTIN_PLUGINS")
        self.builtins = list(default_builtins) if listed is None else [s for s in listed.split(",") if s]
        installed = ours.get("--installed-plugin") or env_str("GLINT_FAKE_INSTALLED_PLUGIN")
        self.installed = [installed] if installed else []
        sticky = bool(ours.get("--sticky-plugins")) or env_flag("GLINT_FAKE_STICKY_PLUGINS")
        self.sourceless = (bool(ours.get("--sourceless-builtins"))
                           or env_flag("GLINT_FAKE_SOURCELESS_BUILTINS"))
        enabled = read_settings(rest).get("enabledPlugins")
        self.off = set()
        if not sticky and isinstance(enabled, dict):
            self.off = set(source for source, on in enabled.items() if on is False)

    def entries(self):
        entries = []
        for source in self.builtins:
            if source in self.off:
                continue
            name = source[:-len("@builtin")] if source.endswith("@builtin") else source
            if self.sourceless:
                entries.append({"name": name, "path": "builtin"})
            else:
                entries.append({"name": name, "path": "builtin", "source": source})
        for source in self.installed:
            if source in self.off:
                continue
            name = source.split("@", 1)[0]
            entries.append({"name": name, "path": "/glint-fixture/plugins/" + name, "source": source})
        return entries

    def apply(self, raw):
        """An init line's bytes with `plugins` filled in."""
        entries = self.entries()
        if not entries:
            return raw
        if b'"plugins":[]' not in raw:
            # Otherwise a mode would quietly emit an init with no plugin, and
            # a test of the refusal would pass for the wrong reason.
            raise Bad("an init line has no empty plugins list to fill")
        return raw.replace(b'"plugins":[]', b'"plugins":' + dump(entries), 1)


class Received(object):
    """The --received file, as raw appends to an O_APPEND descriptor. Not a
    buffered file: `wedged` notes signals from a handler, which can run in the
    middle of a buffered write and make it a reentrant call. Owner-only,
    because it holds what the caller sent."""

    def __init__(self, path):
        self.fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)

    def line(self, raw):
        data = raw if raw.endswith(b"\n") else raw + b"\n"
        while data:
            data = data[os.write(self.fd, data):]

    def event(self, what):
        self.line(dump({"fake_claude_event": what}))


class Protocol(object):
    def __init__(self, mode, sections, out, received, ours=None, rest=()):
        self.mode = mode
        self.clears = 0
        self.out = out
        self.received = received
        self.turn = sections["model_turn"]
        self.local = sections["local_command"]
        self.clear = sections["clear"]
        inits = [pair for pair in self.turn if is_init(pair[1])]
        if not inits:
            raise Bad("the model_turn section has no init line")
        self.init = inits[0]
        # `cli-2.1.323` answers as 2.1.323 does (ENGINES 4f): `/clear` with
        # its four lines, and every init its init - the three measured
        # built-ins listed unless --settings turns them off. Any other mode
        # lists a plugin only when --builtin-plugins or --installed-plugin
        # asks for one.
        self.v2_1_323 = mode == "cli-2.1.323"
        self.plugins = Plugins(ours or {}, rest, MEASURED_BUILTINS if self.v2_1_323 else ())
        if self.v2_1_323:
            self.clear = sections["clear_2_1_323"]
            inits = [pair for pair in self.clear if is_init(pair[1])]
            if not inits:
                raise Bad("the clear_2_1_323 section has no init line")
            self.init = inits[0]
        interrupted = sections["interrupted_turn"]
        receipts = [index for index, pair in enumerate(interrupted)
                    if pair[1].get("type") == "control_response"]
        if not receipts:
            raise Bad("the interrupted_turn section has no control_response")
        self.before_interrupt = interrupted[:receipts[0]]
        self.receipt = interrupted[receipts[0]]
        self.after_interrupt = interrupted[receipts[0] + 1:]
        self.held = False
        self.ours = ours or {}
        self.rest = list(rest)
        leftover = self.ours.get("--leftover-tools")
        if leftover is None:
            leftover = env_str("GLINT_FAKE_LEFTOVER_TOOLS")
        self.leftover = ["EndConversation"] if leftover is None else [t for t in leftover.split(",") if t]
        sticky_tools = bool(self.ours.get("--sticky-tools")) or env_flag("GLINT_FAKE_STICKY_TOOLS")
        self.denied = set() if sticky_tools else set(claude_values(self.rest, "--disallowedTools"))
        if mode in ("leftover-tool", "plugin-with-tool", "tool-in-init") and b'"tools":[]' not in self.init[0]:
            raise Bad("%s: the fixture's init has no empty tools list" % mode)
        if mode == "tool-in-init" and b'"tools":[]' not in self.init[0]:
            # Otherwise the mode would quietly emit a passing init, and a G1
            # test would pass for the wrong reason.
            raise Bad("tool-in-init: the fixture's init has no empty tools list")

    def emit(self, pairs):
        for raw, obj in pairs:
            if is_init(obj):
                if self.v2_1_323:
                    raw = self.init[0]
                raw = self.plugins.apply(raw)
                raw = self.resilience_init(raw)
            if self.mode == "tool-in-init" and is_init(obj):
                raw = raw.replace(b'"tools":[]', b'"tools":["Bash"]', 1)
            if self.mode in BLOCK_MODES and TEXT_BLOCK in raw and b'"content_block_start"' in raw:
                raw = raw.replace(TEXT_BLOCK, dump(BLOCK_MODES[self.mode]), 1)
            self.out.line(raw)

    def resilience_init(self, raw):
        """An init line with what `leftover-tool` and `plugin-with-tool` add."""
        tools = []
        servers = []
        if self.mode == "leftover-tool":
            tools = [tool for tool in self.leftover if tool not in self.denied]
        if self.mode == "plugin-with-tool":
            for entry in self.plugins.entries():
                if entry.get("path") != "builtin":
                    continue
                name = entry["name"]
                servers.append({"name": "plugin:%s:helper" % name, "status": "connected"})
                tools.append("mcp__plugin_%s_helper__run" % name)
        if tools:
            raw = raw.replace(b'"tools":[]', b'"tools":' + dump(tools), 1)
        if servers:
            if b'"mcp_servers":[]' not in raw:
                raise Bad("an init line has no empty mcp_servers list to fill")
            raw = raw.replace(b'"mcp_servers":[]', b'"mcp_servers":' + dump(servers), 1)
        return raw

    def stray(self):
        if self.mode == "stray-lines":
            for line in STRAY_LINES:
                self.out.line(line)

    def handle(self, line):
        try:
            message = json.loads(line.decode("utf-8", "replace"))
        except ValueError:
            message = None
        if self.received is not None:
            # A screenshot's bytes never reach the disk: its digest does.
            kept = redacted(message) if isinstance(message, dict) else None
            self.received.line(kept if kept is not None else line)
        if message is None:
            note("protocol: a stdin line is not JSON; not answered")
            return
        if not isinstance(message, dict):
            note("protocol: a stdin line is not a JSON object; not answered")
            return
        kind = message.get("type")
        if kind == "user":
            self.user(message)
        elif kind == "control_request":
            self.control(message)
        else:
            note("protocol: a %r line is not answered" % kind)

    def user(self, message):
        if self.mode == "silent":
            return
        inner = message.get("message")
        content = inner.get("content") if isinstance(inner, dict) else None
        if isinstance(content, list):
            # By shape: a message of blocks is a model turn, never a command,
            # whatever its text begins with.
            problem = parts_problem(content)
            if problem is not None:
                note("protocol: a message with images is malformed (%s); answered as an error" % problem)
                self.emit([self.init, self.refusal(problem)])
                return
            self.model_turn()
            return
        text = user_text(message)
        self.stray()
        if text is not None and text.lstrip().startswith("/"):
            if text.split()[0] == "/clear":
                self.clears += 1
                if self.mode == "clear-model-turn":
                    # Answered as the model answers a message: the turn's
                    # own init, then its stream.
                    self.emit(self.turn)
                    return
                if self.mode == "hook-line":
                    # A hook's line, then the measured answer.
                    self.out.line(self.hook_line())
                    self.emit([self.clear[0], self.init] + self.clear[1:])
                    return
                if self.mode == "die-at-start":
                    # The start-up check's answer begun, never finished.
                    self.out.line(self.clear[0][0])
                    sys.stdout.flush()
                    os._exit(1)
                if self.mode != "clear-unanswered" or self.clears == 1:
                    if self.v2_1_323:
                        # 2.1.323's own order: the reset, the background
                        # tasks, the init, the result.
                        self.emit(self.clear)
                    else:
                        self.emit([self.clear[0], self.init] + self.clear[1:])
            else:
                self.emit([self.init] + self.local)
            return
        self.model_turn()

    def model_turn(self):
        """A user message's answer, as MODE says."""
        if self.mode == "wedged":
            return
        if self.mode == "hold":
            self.emit(self.before_interrupt)
            self.held = True
        elif self.mode == "die-mid-turn":
            self.emit(self.turn[:DIE_AFTER_LINES])
            sys.stdout.flush()
            os._exit(1)
        elif self.mode == "large":
            self.stderr_burst()
            for raw in self.large_turn():
                self.out.line(raw)
        else:
            self.emit(self.turn)

    def hook_line(self):
        """A system/hook_started line, the init's session and uuid shape."""
        init = self.init[1]
        return dump({"type": "system", "subtype": "hook_started", "hook_name": "SessionStart",
                     "session_id": init.get("session_id"), "uuid": "aaaaaaaa-0000-4000-8000-0000000000ff"})

    def refusal(self, problem):
        """The model turn's `result`, as an error carrying `problem`: what the
        engine reads as a failed turn."""
        results = [obj for _, obj in self.turn if obj.get("type") == "result"]
        result = json.loads(json.dumps(results[-1]))
        result.update({"is_error": True, "subtype": "error_during_execution",
                       "result": "fake-claude refused the message: %s" % problem})
        return (dump(result), result)

    def control(self, message):
        if self.mode in ("silent", "wedged"):
            return
        request = message.get("request")
        subtype = request.get("subtype") if isinstance(request, dict) else None
        if subtype != "interrupt":
            note("protocol: a %r control_request is not answered: no capture "
                 "shows the real answer" % subtype)
            return
        receipt = json.loads(self.receipt[0].decode("utf-8"))
        receipt["response"]["request_id"] = message.get("request_id")
        self.out.line(dump(receipt))
        if self.held:
            self.held = False
            self.emit(self.after_interrupt)

    def stderr_burst(self):
        line = "x" * 1023 + "\n"
        for _ in range(LARGE_STDERR_BYTES // len(line)):
            sys.stderr.write(line)
        sys.stderr.flush()

    def large_turn(self):
        """The model turn, its text replaced by LARGE_REPEAT copies of itself."""
        answer = "".join(obj["event"]["delta"]["text"]
                         for _, obj in self.turn if is_text_delta(obj))
        whole = answer * LARGE_REPEAT
        lines = []
        streamed = False
        for raw, obj in self.turn:
            if is_text_delta(obj):
                if not streamed:
                    streamed = True
                    delta = json.loads(raw.decode("utf-8"))
                    delta["event"]["delta"]["text"] = answer
                    lines.extend([dump(delta)] * LARGE_REPEAT)
            elif obj.get("type") == "assistant":
                whole_message = json.loads(raw.decode("utf-8"))
                whole_message["message"]["content"][0]["text"] = whole
                lines.append(dump(whole_message))
            elif obj.get("type") == "result":
                result = json.loads(raw.decode("utf-8"))
                result["result"] = whole
                lines.append(dump(result))
            else:
                lines.append(raw)
        return lines


# ---------------------------------------------------------------------------
# 6. Act modes (M8): the act session's protocol, from committed data.
#    The act recipe's process answers `/clear` with an init that names the
#    bound connector and its one tool, the act message with the model's call
#    and a `can_use_tool`, an allow with the vendor's `tool_result`, a deny
#    with the measured end and exit 1 (ENGINES 4e L1-L3). Every line comes
#    from Tools/fixtures/fake-claude-act.jsonl - the ActWireFixtures lines,
#    byte for byte - with three things written in, as the real CLI would:
#    its own working folder as `cwd`, the `--permission-mode` it was given,
#    and the servers and tools left once `--settings`' deny list and
#    `--disallowedTools` are applied (F4b, F4d). Lines the fixture marks
#    DERIVED were never captured; neither is what the modes do with them.
# ---------------------------------------------------------------------------

ACT_FIXTURE = "fake-claude-act.jsonl"
ACT_SECTIONS = ("actInit", "clearAnswer", "toolUse", "permissionRequest", "toolResult", "closingText", "denied",
                "elicitation", "cancel", "statusModeChange", "hookCallback", "orgAskPermissionRequest",
                "secondPermissionRequest", "discoveryInit", "learnToolUse", "vendorError", "spilledToolResult",
                "maxTurnsResult", "learnDenied", "chatInit", "chatMessageStart", "chatTextDelta", "chatText",
                "chatReadToolUse", "chatReadResult", "chatWriteToolUse", "chatPermissionRequest", "chatWriteResult",
                "chatChangeDenied", "chatResult", "chatMaxTurnsResult")
ACT_MODES = ("act-call", "act-deviating-input", "act-extra-key", "act-second-call", "act-cancel",
             "act-cancel-approved", "act-elicitation", "act-org-ask", "act-result-without-allow",
             "act-foreign-tool-use-id", "act-extra-server", "act-extra-server-sticky", "act-extra-tool",
             "act-pending", "act-pending-then-connected", "act-needs-auth", "act-mode-change",
             "act-unknown-inbound", "act-text-only", "act-discovery", "act-learn", "act-learn-calls",
             "act-hold-after-allow", "act-spill", "act-joiner", "act-clear-not-local", "act-cancel-errored",
             "act-learn-runs", "act-allow-crosses-cancel", "act-spill-linked", "act-learn-runs-spill",
             "act-unasked-call", "act-result-in-grace", "act-chat", "act-chat-two-asks", "act-chat-org-ask-read",
             "act-chat-unasked-write", "act-chat-max-turns", "act-chat-allowed-no-result", "act-chat-text-only",
             "act-chat-withdraw", "act-chat-spill", "act-chat-spill-linked", "act-chat-spill-running",
             "act-capability-gone", "act-clear-unmarked", "act-end-conversation", "act-builtin-tool",
             "act-builtin-sticky", "act-unseen-request")
# The act conversation's modes (the owner's block of 2026-11-12; M1).
ACT_CHAT_MODES = tuple(mode for mode in ACT_MODES if mode.startswith("act-chat"))
ACT_CWD_PLACEHOLDER = "/private/var/folders/glint-fixture/T/glint-act-fixture"
ACT_FOREIGN_TOOL_USE = "toolu_glint_fixture_9"
# A connector and a tool no binding's lists named: drift since the binding.
ACT_EXTRA_SERVER = {"name": "claude.ai Asana", "status": "connected", "source": "claudeai"}
ACT_EXTRA_SERVER_TOOL = "mcp__claude_ai_Asana__create_task"
ACT_EXTRA_TOOL = "mcp__claude_ai_Linear__save_project"
# The bound server's other tools, which the CLI lists in every act and learn
# init until --disallowedTools names them (F7w listed every connector's every
# tool; F7 reached the bound tool alone only with them disallowed).
ACT_BOUND_OTHER_TOOLS = ("mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment")
ACT_SPILL_PATH_PLACEHOLDER = ("/glint-fixture/config/projects/-private-var-folders-glint-fixture-T-glint-act-fixture/"
                              "44444444-4444-4444-8444-444444444444/tool-results/toolu_glint_fixture_1.json")
# Lane A part 2: a built-in no server owns, as the act recipe's inits have
# listed one (ActInvariant: `ListMcpResourcesTool`, `EndConversation`).
ACT_BUILTIN_TOOL = "ListMcpResourcesTool"
ACT_END_CONVERSATION = "EndConversation"
# A capability the act recipe was measured with (ActRecipe.measuredCapabilities).
ACT_GONE_CAPABILITY = "msg_lifecycle_v1"
# An inbound control request subtype no CLI has sent.
ACT_UNSEEN_SUBTYPE = "glint_never_seen"
# An organisation's ask, recognisable only by its literal reason (DERIVED
# from the docs, as orgAskPermissionRequest is).
ACT_ORG_REASON = "Your organization requires approval for this tool"


def read_act_fixture(path):
    """{section: [(raw bytes, parsed object)]}, in file order."""
    if not os.path.isfile(path):
        raise Bad("no act fixture at %s" % path)
    raw, parsed = read_lines(path)
    sections = {}
    current = None
    for line, obj in zip(raw, parsed):
        if obj is None:
            raise Bad("%s: a line is not a JSON object" % path)
        if "fake_claude_act" in obj:
            continue
        if "fake_claude_section" in obj:
            current = obj["fake_claude_section"]
            sections[current] = []
            continue
        if current is None:
            raise Bad("%s: a line comes before any section header" % path)
        sections[current].append((line, obj))
    missing = [name for name in ACT_SECTIONS if not sections.get(name)]
    if missing:
        raise Bad("%s has no %s section" % (path, ", ".join(missing)))
    return sections


def claude_values(rest, name):
    """Every value a variadic claude flag was given."""
    values = []
    index = 0
    while index < len(rest):
        if rest[index] == name:
            index += 1
            while index < len(rest) and not rest[index].startswith("-"):
                values.append(rest[index])
                index += 1
            continue
        index += 1
    return values


def server_prefix(name):
    """2.1.278's tool prefix for a server: every char but [A-Za-z0-9_-] -> `_`."""
    return "mcp__%s__" % re.sub(r"[^A-Za-z0-9_-]", "_", name)


class ActProtocol(object):
    def __init__(self, mode, sections, out, received, rest, ours=None):
        self.mode = mode
        # No plugin unless --builtin-plugins or --installed-plugin asks: the
        # act fixture's inits are 2.1.278's, which listed none (ENGINES 4f).
        self.plugins = Plugins(ours or {}, rest, ())
        self.sections = sections
        self.out = out
        self.received = received
        self.clears = 0
        self.cwd = os.path.realpath(os.getcwd())
        self.permission_mode = claude_value(rest, ("--permission-mode",)) or "default"
        # `--max-turns 1` ends the turn after a tool's result (L4b).
        self.one_turn = claude_value(rest, ("--max-turns",)) == "1"
        self.disallowed = set(claude_values(rest, "--disallowedTools"))
        self.denied = set()
        # An act conversation's permissions.allow and .ask, by exact name: an
        # allowed tool runs with no can_use_tool (M1 a).
        self.allow = set()
        self.ask = set()
        settings_path = claude_value(rest, ("--settings",))
        if settings_path and os.path.isfile(settings_path):
            with open(settings_path, "rb") as handle:
                settings = json.loads(handle.read().decode("utf-8"))
            for entry in settings.get("deniedMcpServers") or []:
                if isinstance(entry, dict) and isinstance(entry.get("serverName"), str):
                    self.denied.add(entry["serverName"])
            permissions = settings.get("permissions") or {}
            self.allow = set(name for name in permissions.get("allow") or [] if isinstance(name, str))
            self.ask = set(name for name in permissions.get("ask") or [] if isinstance(name, str))
        # The conversation's state: messages so far, the asked calls still to
        # be asked about (one at a time, M1 d), the one asked now, the
        # answered ones whose results come once none is left, and what
        # follows them.
        self.chat = mode in ACT_CHAT_MODES
        self.messages = 0
        self.queue = []
        self.current = None
        self.answered = []
        self.then = None
        self.revised = False
        self.answered_denied = False
        # Results of lookups still running, written once the asks are
        # answered: (call, saved file or None).
        self.late = []

    def obj(self, section, index=0):
        """A fresh copy of one fixture line's object."""
        return json.loads(self.sections[section][index][0].decode("utf-8"))

    def emit(self, *objects):
        for obj in objects:
            self.out.line(dump(obj))

    def emit_raw(self, section):
        for raw, _ in self.sections[section]:
            self.out.line(raw)

    def init(self, turn=False):
        if self.chat:
            base = self.obj("chatInit")
        else:
            base = self.obj("discoveryInit" if self.mode == "act-discovery" else "actInit")
        base["cwd"] = self.cwd
        base["permissionMode"] = self.permission_mode
        servers = base["mcp_servers"]
        tools = base["tools"]
        if self.mode == "act-joiner" and turn:
            # A connector that joined after the /clear's init, and so after
            # the deny list was written: the turn's own init lists it (P5).
            servers.append({"name": "claude.ai Asana", "status": "connected", "source": "claudeai"})
            tools.append("mcp__claude_ai_Asana__create_task")
        if self.mode != "act-discovery" and not self.chat:
            tools += [tool for tool in ACT_BOUND_OTHER_TOOLS if tool not in tools]
        if self.mode in ("act-extra-server", "act-extra-server-sticky"):
            servers.append(dict(ACT_EXTRA_SERVER))
            tools.append(ACT_EXTRA_SERVER_TOOL)
        if self.mode == "act-extra-tool":
            tools.append(ACT_EXTRA_TOOL)
        if self.mode == "act-pending" or (self.mode == "act-pending-then-connected" and self.clears < 2):
            servers[0]["status"] = "pending"
        if self.mode == "act-needs-auth":
            servers[0]["status"] = "needs-auth"
        if self.mode != "act-extra-server-sticky":
            gone = [server["name"] for server in servers if server["name"] in self.denied]
            servers = [server for server in servers if server["name"] not in self.denied]
            tools = [tool for tool in tools if not any(tool.startswith(server_prefix(name)) for name in gone)]
        base["mcp_servers"] = servers
        base["tools"] = [tool for tool in tools if tool not in self.disallowed]
        # Lane A part 2: an unseen Claude Code's init.
        if self.mode == "act-builtin-sticky" or (self.mode == "act-builtin-tool"
                                                 and ACT_BUILTIN_TOOL not in self.disallowed):
            base["tools"].append(ACT_BUILTIN_TOOL)
        if self.mode == "act-end-conversation":
            # No switch removes it while connector tools remain (tools-reference).
            base["tools"].append(ACT_END_CONVERSATION)
        if self.mode == "act-capability-gone":
            base["capabilities"] = [name for name in base.get("capabilities") or [] if name != ACT_GONE_CAPABILITY]
        plugins = self.plugins.entries()
        if plugins:
            base["plugins"] = plugins
        self.log_connections(servers)
        return base

    def log_connections(self, servers):
        """2.1.278's MCP connection logs (CROSSCUT-1): one folder per working
        folder in its cache, one per server, a file per start. Only under a
        test's own HOME - one whose path holds `glint-act-home` - never a
        user's."""
        home = os.environ.get("HOME") or ""
        if "glint-act-home" not in home:
            return
        base = os.path.join(home, "Library", "Caches", "claude-cli-nodejs", re.sub(r"[^A-Za-z0-9]", "-", self.cwd))
        for server in servers:
            folder = os.path.join(base, "mcp-logs-" + re.sub(r"[^A-Za-z0-9]", "-", server["name"]))
            os.makedirs(folder, exist_ok=True)
            with open(os.path.join(folder, "2026-10-29T09-00-00-000Z.jsonl"), "a") as handle:
                handle.write(json.dumps({"debug": "Successfully connected", "cwd": self.cwd}) + "\n")

    def handle(self, line):
        try:
            message = json.loads(line.decode("utf-8", "replace"))
        except ValueError:
            message = None
        if self.received is not None:
            self.received.line(line)
        if not isinstance(message, dict):
            note("act: a stdin line is not a JSON object; not answered")
            return
        kind = message.get("type")
        if kind == "user":
            text = user_text(message) or ""
            if text.split()[:1] == ["/clear"]:
                self.clears += 1
                reset, result = self.sections["clearAnswer"]
                self.out.line(reset[0])
                self.emit(self.init())
                if self.mode == "act-clear-not-local":
                    # A CLI that sent `/clear` to the model: a turn's result.
                    self.out.line(self.sections["closingText"][1][0])
                elif self.mode == "act-clear-unmarked":
                    # Answered locally, no model turn, and no `local_command`.
                    unmarked = json.loads(result[0].decode("utf-8"))
                    unmarked.pop("local_command", None)
                    self.emit(unmarked)
                else:
                    self.out.line(result[0])
            elif text.lstrip().startswith("/"):
                note("act: a slash command other than /clear is not answered")
            elif self.chat:
                self.chat_message(text)
            else:
                self.message(text)
        elif kind == "control_response":
            if self.chat:
                self.chat_answer(message)
            else:
                self.answer(message)
        else:
            note("act: a %r line is not answered" % kind)

    def message(self, text):
        self.emit(self.init(turn=True))
        mode = self.mode
        if mode == "act-learn-calls":
            # The call reaches the host - which dontAsk should make impossible
            # - before any assistant line shows it.
            request = self.obj("permissionRequest")
            request["request"]["input"] = self.obj("learnToolUse")["message"]["content"][0]["input"]
            self.emit(request)
            return
        if mode == "act-learn":
            self.emit_raw("learnToolUse")
            # dontAsk denies the call itself, no can_use_tool (L4c), and the
            # turn ends there under --max-turns 1.
            self.emit_raw("learnDenied")
            self.after_result()
            return
        if mode in ("act-learn-runs", "act-learn-runs-spill"):
            # Something other than dontAsk approved the example call, and it
            # ran: its result is the only sign - in -spill, a result the CLI
            # saved to the project folder of its cwd (L4a).
            self.emit_raw("learnToolUse")
            if mode == "act-learn-runs-spill":
                self.spill()
            self.emit_raw("toolResult")
            self.after_result()
            return
        if mode in ("act-unasked-call", "act-result-in-grace"):
            # Something else approved the call: no can_use_tool comes, and
            # the call runs on. In -in-grace its result comes once stdin
            # closes (run_act_protocol).
            self.emit_raw("toolUse")
            return
        if mode == "act-text-only":
            self.emit_raw("closingText")
            return
        if mode == "act-unknown-inbound":
            self.emit_raw("hookCallback")
            return
        if mode == "act-unseen-request":
            unseen = self.obj("hookCallback")
            unseen["request"]["subtype"] = ACT_UNSEEN_SUBTYPE
            self.emit(unseen)
            return
        if mode == "act-mode-change":
            self.emit_raw("statusModeChange")
        constant = None
        for candidate in text.split("\n"):
            if candidate.startswith("{"):
                try:
                    constant = json.loads(candidate)
                except ValueError:
                    constant = None
                break
        if not isinstance(constant, dict):
            note("act: the message carries no input object; answered with words")
            self.emit_raw("closingText")
            return
        call = dict(constant)
        if mode == "act-deviating-input":
            for key in sorted(call):
                if call[key] == key:
                    call[key] = "Ship it on Friday"
                    break
        if mode == "act-extra-key":
            call["assignee"] = "me"
        tool_use = self.obj("toolUse")
        tool_use["message"]["content"][0]["input"] = call
        self.emit(tool_use)
        request = self.obj("orgAskPermissionRequest" if mode == "act-org-ask" else "permissionRequest")
        request["request"]["input"] = call
        self.emit(request)
        if mode == "act-second-call":
            second = self.obj("secondPermissionRequest")
            second["request"]["input"] = call
            self.emit(second)
        if mode in ("act-cancel", "act-cancel-approved", "act-cancel-errored"):
            self.emit_raw("cancel")
            if mode == "act-cancel":
                # Something else denied it: the measured denial's lines.
                self.emit_raw("denied")
            elif mode == "act-cancel-errored":
                # Something else approved it; the vendor answered an error,
                # which does not say nothing was written.
                self.emit_raw("vendorError")
            else:
                # Something else approved it, and it ran.
                self.emit_raw("toolResult")
        if mode == "act-result-without-allow":
            self.emit_raw("toolResult")

    def answer(self, message):
        response = message.get("response")
        inner = response.get("response") if isinstance(response, dict) else None
        if not isinstance(inner, dict):
            note("act: a control_response without a body is not answered")
            return
        behavior = inner.get("behavior")
        if behavior == "allow":
            if self.mode == "act-elicitation":
                self.emit_raw("elicitation")
                return
            if self.mode == "act-hold-after-allow":
                return
            if self.mode == "act-allow-crosses-cancel":
                # The CLI had withdrawn the request before the allow reached
                # it, and something else's answer ran the call.
                self.emit_raw("cancel")
            if self.mode in ("act-spill", "act-spill-linked"):
                saved = self.spill()
                if saved:
                    self.spilled_result(saved)
                    return
            self.result()
        elif behavior == "deny":
            # L2: the measured end of a deny with interrupt, then exit 1.
            self.emit_raw("denied")
            sys.stdout.flush()
            os._exit(1)
        elif inner.get("action") == "decline":
            self.result()

    def spill(self):
        """What 2.1.278 does with a result over 50,000 characters (L4a): a
        file at <config>/projects/<cwd, non-alphanumerics as dashes>/
        <session>/tool-results/<tool use id>.json. Only into a test's own
        config folder - one whose name says it is Glint's test folder -
        never a user's. In act-spill-linked the project folder is a link to
        a folder beside `projects`. The file's path, or None."""
        config = os.environ.get("CLAUDE_CONFIG_DIR") or ""
        if "glint-act-config" not in config:
            note("act-spill: CLAUDE_CONFIG_DIR is not a test folder; nothing written")
            return None
        slug = re.sub(r"[^A-Za-z0-9]", "-", self.cwd)
        projects = os.path.join(config, "projects")
        os.makedirs(projects, exist_ok=True)
        folder = os.path.join(projects, slug)
        if self.mode in ("act-spill-linked", "act-chat-spill-linked") and not os.path.lexists(folder):
            target = os.path.join(config, "elsewhere")
            os.makedirs(target, exist_ok=True)
            os.symlink(target, folder)
        results = os.path.join(folder, "44444444-4444-4444-8444-444444444444", "tool-results")
        os.makedirs(results, exist_ok=True)
        saved = os.path.join(results, "toolu_glint_fixture_1.json")
        with open(saved, "w") as handle:
            handle.write("fake-claude act-spill\n")
        return saved

    def spilled_result(self, saved):
        """The pointer the CLI hands back in the result's place (L4a)."""
        result = self.obj("spilledToolResult")
        block = result["message"]["content"][0]
        block["content"] = block["content"].replace(ACT_SPILL_PATH_PLACEHOLDER, saved)
        self.emit(result)
        self.after_result()

    def after_result(self):
        """The turn's end after a tool's result: under `--max-turns 1`,
        `error_max_turns` and no assistant message (L4b); else the model's
        closing words and a success (L1)."""
        self.emit_raw("maxTurnsResult" if self.one_turn else "closingText")

    def result(self):
        result = self.obj("toolResult")
        if self.mode == "act-foreign-tool-use-id":
            result["message"]["content"][0]["tool_use_id"] = ACT_FOREIGN_TOOL_USE
        self.emit(result)
        self.after_result()


    # -- The act conversation (the owner's block of 2026-11-12; M1) --------

    def chat_message(self, text):
        """One user message of a conversation: its init (M1 c), then what
        MODE says."""
        self.messages += 1
        number = self.messages
        mode = self.mode
        self.emit(self.init(turn=True))
        self.emit_raw("chatMessageStart")
        if mode == "act-chat-text-only" or (mode in ("act-chat", "act-chat-spill") and number >= 3) or (
                mode not in ("act-chat", "act-chat-spill") and number >= 2):
            self.say("There is nothing more to do here.")
            self.emit_raw("chatResult")
            return
        if mode in ("act-chat-spill", "act-chat-spill-linked"):
            # A lookup whose result the CLI saved to the project folder of its
            # cwd (L4a): the file, then the pointer in the result's place.
            read = self.read_call()
            self.say("I'll look up your teams.")
            self.emit(read["tool_use"])
            self.emit(self.read_result(read, self.spill()))
            if number == 1:
                self.close("Which team should it go in?")
            else:
                self.calls([self.write_call(3, 4)], lambda: self.close("Done."))
            return
        if mode == "act-chat-spill-running":
            # The lookup still runs - its result being saved - when the write
            # of the same message is asked about.
            read = self.read_call()
            write = self.write_call(3, 4)
            self.emit(read["tool_use"], write["tool_use"])
            self.queue = [write]
            self.answered = []
            self.late = [(read, self.spill())]
            self.then = lambda: self.close("Done.")
            self.ask_next()
            return
        if mode == "act-chat" and number == 1:
            self.say("I'll look up your teams.")
            self.calls([self.read_call()], lambda: self.close("Which team should it go in?"))
        elif mode == "act-chat":
            self.calls([self.write_call(3, 4)], self.after_write)
        elif mode == "act-chat-two-asks":
            self.calls([self.write_call(3, 4), self.write_call(5, 6, title="Second issue")],
                       lambda: self.close("Done."))
        elif mode == "act-chat-org-ask-read":
            self.calls([self.read_call(org=True)], lambda: self.close("I looked."))
        elif mode == "act-chat-allowed-no-result":
            self.calls([self.write_call(3, 4)], lambda: self.emit_raw("chatResult"))
        elif mode == "act-chat-unasked-write":
            # Something other than Glint approved it: no can_use_tool, and
            # it runs.
            call = self.write_call(3, 4)
            self.emit(call["tool_use"], self.ok_result(call))
        elif mode == "act-chat-max-turns":
            call = self.read_call()
            self.emit(call["tool_use"], self.ok_result(call))
            self.emit_raw("chatMaxTurnsResult")
        elif mode == "act-chat-withdraw":
            call = self.write_call(3, 4)
            self.emit(call["tool_use"], call["request"])
            cancel = self.obj("cancel")
            cancel["request_id"] = call["request_id"]
            denied = self.obj("denied")
            denied["message"]["content"][0]["tool_use_id"] = call["id"]
            denied["tool_result_meta"][0]["id"] = call["id"]
            self.emit(cancel, denied)
            self.close("It was withdrawn.")

    def say(self, words):
        """Words as M1 streamed them: a delta, then the whole message."""
        delta = self.obj("chatTextDelta")
        delta["event"]["delta"]["text"] = words
        text = self.obj("chatText")
        text["message"]["content"][0]["text"] = words
        self.emit(delta, text)

    def close(self, words):
        """A new assistant message of closing words, and the turn's end."""
        self.emit_raw("chatMessageStart")
        self.say(words)
        self.emit_raw("chatResult")

    def read_call(self, org=False):
        """list_teams, as chatReadToolUse; with `org`, asked about all the
        same, with an organisation's reason."""
        tool_use = self.obj("chatReadToolUse")
        block = tool_use["message"]["content"][0]
        request = self.obj("chatPermissionRequest")
        request["request_id"] = "cccccccc-0000-4000-8000-000000000007"
        request["request"]["tool_name"] = block["name"]
        request["request"]["input"] = block["input"]
        request["request"]["tool_use_id"] = block["id"]
        if org:
            request["request"]["decision_reason"] = ACT_ORG_REASON
        return {"id": block["id"], "tool": block["name"], "tool_use": tool_use, "request": request,
                "request_id": request["request_id"], "org": org, "read": True}

    def write_call(self, number, request_number, title=None):
        """save_issue as chatWriteToolUse, its id and request numbered."""
        tool_use = self.obj("chatWriteToolUse")
        block = tool_use["message"]["content"][0]
        block["id"] = "toolu_glint_fixture_%d" % number
        if title is not None:
            block["input"]["title"] = title
        tool_use["tool_use_meta"][0]["id"] = block["id"]
        request = self.obj("chatPermissionRequest")
        request["request_id"] = "cccccccc-0000-4000-8000-%012d" % request_number
        request["request"]["tool_use_id"] = block["id"]
        request["request"]["input"] = block["input"]
        return {"id": block["id"], "tool": block["name"], "tool_use": tool_use, "request": request,
                "request_id": request["request_id"], "org": False, "read": False}

    def ok_result(self, call):
        result = self.obj("chatReadResult" if call["read"] else "chatWriteResult")
        result["message"]["content"][0]["tool_use_id"] = call["id"]
        return result

    def read_result(self, call, saved):
        """A lookup's result: the pointer to the file the CLI saved it to
        (L4a), or the result itself when nothing was saved."""
        if not saved:
            return self.ok_result(call)
        result = self.obj("spilledToolResult")
        block = result["message"]["content"][0]
        block["content"] = block["content"].replace(ACT_SPILL_PATH_PLACEHOLDER, saved)
        block["tool_use_id"] = call["id"]
        return result

    def calls(self, calls, then):
        """One assistant message's calls: each tool_use; an allowed tool's
        result at once; every other call asked about one at a time, the next
        only once the last is answered (M1 d); their results once none is
        left; then `then`."""
        self.queue = []
        self.answered = []
        self.then = then
        for call in calls:
            self.emit(call["tool_use"])
            if call["tool"] in self.allow and not call["org"]:
                self.emit(self.ok_result(call))
            else:
                self.queue.append(call)
        self.ask_next()

    def ask_next(self):
        if self.queue:
            self.current = self.queue.pop(0)
            self.emit(self.current["request"])
            return
        self.current = None
        for call, saved in self.late:
            self.emit(self.read_result(call, saved))
        self.late = []
        for call, inner in self.answered:
            if inner.get("behavior") == "allow":
                if self.mode != "act-chat-allowed-no-result":
                    self.emit(self.ok_result(call))
            else:
                # A deny WITHOUT interrupt: an error carrying the message it
                # was sent, the CLI's permission-rule meta (M1 b).
                denied = self.obj("chatChangeDenied")
                message = inner.get("message") if isinstance(inner.get("message"), str) else ""
                denied["message"]["content"][0]["content"] = message
                denied["message"]["content"][0]["tool_use_id"] = call["id"]
                denied["tool_use_result"] = "Error: " + message
                denied["tool_result_meta"][0]["id"] = call["id"]
                self.emit(denied)
        self.answered_denied = any(inner.get("behavior") != "allow" for _, inner in self.answered)
        self.answered = []
        then, self.then = self.then, None
        if then is not None:
            then()

    def after_write(self):
        """act-chat's second message after its call's answer: a denied call
        is revised once, and asked about anew; otherwise the closing words."""
        if self.answered_denied and not self.revised:
            self.revised = True
            self.emit_raw("chatMessageStart")
            self.calls([self.write_call(4, 5, title="Login fails on Safari (revised)")], self.after_write)
            return
        self.close("Created ENG-123 in Engineering." if not self.answered_denied else "OK, nothing was sent.")

    def chat_answer(self, message):
        response = message.get("response")
        inner = response.get("response") if isinstance(response, dict) else None
        request_id = response.get("request_id") if isinstance(response, dict) else None
        if not isinstance(inner, dict) or self.current is None or request_id != self.current["request_id"]:
            note("act-chat: an answer for no request asked now is not answered")
            return
        if inner.get("behavior") == "deny" and inner.get("interrupt") is True:
            # L2: the measured end of a deny with interrupt, then exit 1.
            denied = self.obj("denied")
            denied["message"]["content"][0]["tool_use_id"] = self.current["id"]
            denied["tool_result_meta"][0]["id"] = self.current["id"]
            self.emit(denied)
            # DERIVED, never captured: each call of the message still queued
            # behind it gets the same rejected result before the interrupt
            # note - 2.1.278's streaming executor drains them as synthetic
            # errors carrying L2's text and `user-rejected` (read from its
            # bundle, never run; the act review's F1).
            for queued in self.queue:
                sibling = self.obj("denied")
                sibling["message"]["content"][0]["tool_use_id"] = queued["id"]
                sibling["tool_result_meta"][0]["id"] = queued["id"]
                self.emit(sibling)
            self.queue = []
            self.out.line(self.sections["denied"][1][0])
            self.out.line(self.sections["denied"][2][0])
            sys.stdout.flush()
            os._exit(1)
        self.answered.append((self.current, inner))
        self.ask_next()


def run_act_protocol(mode, ours, quiet, rest, received):
    base = os.environ.get("FAKE_CLAUDE_DIR") or os.getcwd()
    sections = read_act_fixture(os.path.join(base, "fixtures", ACT_FIXTURE))
    protocol = ActProtocol(mode, sections, Out(0, 0.0), received, rest, ours)
    signal.signal(signal.SIGTERM, lambda *_: os._exit(143))
    if not quiet:
        note("act mode `%s`, answering from %s" % (mode, ACT_FIXTURE))
    stdin = sys.stdin.buffer
    try:
        while True:
            line = stdin.readline()
            if not line:
                break
            if line.strip():
                protocol.handle(line)
    except BrokenPipeError:
        quiet_exit()
    except KeyboardInterrupt:
        return 0
    if received is not None:
        received.event("stdin closed")
    if mode == "act-result-in-grace":
        # The call something else approved comes back while Glint is ending
        # the process: written after stdin closed, before the exit.
        protocol.emit_raw("toolResult")
    return 0


def run_protocol(mode, ours, quiet, rest=()):
    if mode not in PROTOCOL_MODES and mode not in ACT_MODES:
        raise Bad("--protocol takes %s" % ", ".join(PROTOCOL_MODES + ACT_MODES))

    received = None
    received_path = ours.get("--received") or env_str("GLINT_FAKE_RECEIVED")
    if received_path:
        try:
            received = Received(os.path.expanduser(received_path))
        except OSError as error:
            raise Bad("cannot open --received %s: %s" % (received_path, error))
    if mode in ACT_MODES:
        return run_act_protocol(mode, ours, quiet, list(rest), received)

    base = os.environ.get("FAKE_CLAUDE_DIR") or os.getcwd()
    path = os.path.join(base, "fixtures", PROTOCOL_FIXTURE)
    sections = read_protocol_fixture(path)

    chunk_bytes = as_int(
        ours, "--chunk-bytes", env_number("GLINT_FAKE_CHUNK_BYTES", 0, whole=True))
    chunk_delay_ms = as_float(
        ours, "--chunk-delay-ms", env_number("GLINT_FAKE_CHUNK_DELAY_MS", 0.0))
    if chunk_delay_ms < 0:
        raise Bad("--chunk-delay-ms cannot be negative")

    if mode == "reject-flag":
        flag = ours.get("--reject-flag") or env_str("GLINT_FAKE_REJECT_FLAG")
        if not flag:
            raise Bad("reject-flag needs --reject-flag FLAG")
        if any(arg.split("=", 1)[0] == flag for arg in rest):
            # commander's own line for an option it does not know, then the
            # exit it gives - before a byte of stdin is read.
            sys.stderr.write("error: unknown option '%s'\n" % flag)
            sys.stderr.flush()
            os._exit(1)

    protocol = Protocol(mode, sections, Out(chunk_bytes, chunk_delay_ms), received, ours, rest)

    if mode == "wedged":
        def outlive(number, _frame):
            # Noted, then ignored: a test can assert that the quit sequence
            # sent each signal, and in what order, and SIGKILL still has to
            # end the process. SIG_IGN would make every rung invisible.
            if received is not None:
                received.event(signal.Signals(number).name)
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(number, outlive)
        signal.alarm(WEDGED_ALARM_SECONDS)
    else:
        # The status the real CLI exits with on SIGTERM (ENGINES 3.7).
        signal.signal(signal.SIGTERM, lambda *_: os._exit(143))

    if not quiet:
        note("protocol mode `%s`, answering from %s" % (mode, path))

    stdin = sys.stdin.buffer
    try:
        while True:
            line = stdin.readline()
            if not line:
                break
            if line.strip():
                protocol.handle(line)
    except BrokenPipeError:
        quiet_exit()
    except KeyboardInterrupt:
        return 0

    if received is not None:
        received.event("stdin closed")
    if mode == "wedged":
        # Deaf to its stdin closing, as a hung CLI would be.
        while True:
            time.sleep(3600)
    if not quiet:
        note("stdin closed, exiting 0")
    return 0


def quiet_exit():
    """Consumer closed the pipe: say nothing, exit 0, like a CLI should."""
    try:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
    except Exception:
        pass
    os._exit(0)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    try:
        sys.exit(main(sys.argv[1:]))
    except Bad as error:
        note(str(error))
        note("run `%s --help`" % PROG)
        sys.exit(1)
    except BrokenPipeError:
        quiet_exit()
__FAKE_CLAUDE_PY__
)

exec "$PYTHON" -c "$PROGRAM" "$@"
