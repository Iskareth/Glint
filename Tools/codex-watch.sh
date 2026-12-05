#!/bin/sh
#  Tools/codex-watch.sh — would this Glint accept this Codex? Glint's own
#  start-up checks against it, signed out, with no turn (the Codex watch's
#  Tier 2: PLAN 3.9 part 5, the owner's O9; docs/ENGINES.md 4.14).
#
#  Runs the gated suite CodexWatchTests (Packages/GlintEngines) with
#  GLINT_CODEX_WATCH=1 against the codex --codex names: CodexEngine's warm-up
#  on the real process host — the server checks, model/list, thread/start
#  with Glint's own prompt, the feature, MCP and app checks, a learn and its
#  one restart, then account/read, where a signed-out Codex stops. Prints the
#  report and exits non-zero when Glint would refuse that Codex, or when the
#  watch could not run.
#
#  Free. CODEX_HOME is an empty folder of the watch's own, so Codex is signed
#  out, and account/read must say so; a guard lets only the start-up's
#  requests reach Codex's stdin (thread/start only with Glint's own prompt) -
#  turn/start, a sign-in or any other line is never written and the process
#  is killed - and a turn beginning kills it too. Nothing is installed, and no
#  usage is spent.
#
#  It never searches for codex: it runs the binary it is given, which in CI is
#  OpenAI's signed release, its Developer ID team checked first
#  (.github/workflows/codex-watch.yml). Agents run it against
#  Tools/fake-codex.sh stand-ins only.
#
#  Exit status: 0 Glint would accept it (adapted or not: the report and the
#  verdict say which); 1 it would refuse it, the suite failed, or no report
#  says it would accept it - a filter that matches no test exits 0 having run
#  nothing; 2 a usage error.
#
#  SWIFT names the swift to run (default `swift`): the script's own tests put
#  a stand-in there (`CodexWatchScriptTests`).
set -eu

usage() {
    cat <<'USAGE'
Usage: Tools/codex-watch.sh --codex PATH [--report FILE] [--verdict FILE]

Runs Glint's own start-up checks against a Codex binary - signed out, no
turn, no usage - and prints whether this Glint would accept it.

  --codex PATH    The codex binary to check (an absolute path). Required:
                  the watch never looks for one.
  --report FILE   Keep the Markdown report here too.
  --verdict FILE  Keep the verdict as JSON here (green, amber or red, with
                  what Glint adapted: Tools/cli-watch.py reads it).
  -h, --help      This text.

Exit status: 0 accepted, 1 refused or the run failed, 2 usage.
USAGE
}

CODEX=""
KEEP=""
VERDICT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --codex) [ $# -ge 2 ] || { usage >&2; exit 2; }; shift; CODEX="$1" ;;
        --report) [ $# -ge 2 ] || { usage >&2; exit 2; }; shift; KEEP="$1" ;;
        --verdict) [ $# -ge 2 ] || { usage >&2; exit 2; }; shift; VERDICT="$1" ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'unknown option: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done
case "$CODEX" in
    /*) ;;
    "") printf -- '--codex is required: the watch runs only the binary it is given\n\n' >&2; usage >&2; exit 2 ;;
    *) printf -- '--codex needs an absolute path, got %s\n' "$CODEX" >&2; exit 2 ;;
esac

cd "$(dirname "$0")/../Packages/GlintEngines"
SCRATCH="$(mktemp -d -t glint-codex-watch)"
REPORT="$SCRATCH/report.md"
JSON="$SCRATCH/verdict.json"
trap 'rm -rf "$SCRATCH"' EXIT

ACCEPTED='**Glint would accept this Codex'
status=0
# Stdin closed: an inherited one can stall `swift test` (CLAUDE.md). The key
# variables are emptied for the run as well, though the recipe strips every
# OPENAI_*, CODEX_* and *_API_KEY anyway.
env GLINT_CODEX_WATCH=1 GLINT_CODEX_PATH="$CODEX" GLINT_CODEX_WATCH_REPORT="$REPORT" \
    GLINT_CODEX_WATCH_VERDICT="$JSON" OPENAI_API_KEY= CODEX_API_KEY= CODEX_HOME= GLINT_LIVE_TESTS= \
    "${SWIFT:-swift}" test --filter 'CodexWatchTests/theInstalledCodexIsOneGlintAccepts' < /dev/null \
    || status=$?

printf '\n'
if [ ! -s "$REPORT" ]; then
    printf 'No report was written: the watch did not run Codex (see the test output above).\n' >&2
    exit 1
fi
cat "$REPORT"
if [ -n "$KEEP" ]; then cp "$REPORT" "$KEEP"; fi
if [ -n "$VERDICT" ] && [ -s "$JSON" ]; then cp "$JSON" "$VERDICT"; fi
if [ "$status" -ne 0 ]; then
    printf '\nThe watch is red: see above.\n' >&2
    exit 1
fi
if ! grep -qF -- "$ACCEPTED" "$REPORT"; then
    printf '\nThe report does not say Glint would accept this Codex: red.\n' >&2
    exit 1
fi
