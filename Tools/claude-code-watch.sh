#!/bin/sh
#  Tools/claude-code-watch.sh — would this Glint accept the installed Claude
#  Code? Glint's own start-up checks against it, free and signed out
#  (docs/ENGINES.md 3.13; PLAN 4.11, "Claude Code watch").
#
#  Runs the gated suite ClaudeCodeWatchTests (Packages/GlintEngines) with
#  GLINT_CLAUDE_WATCH=1 against the claude Glint would find, or the one
#  --claude names: ClaudeCodeEngine's warm-up and pre-flight, the built-in
#  plugin learning, the /config thinking=false probe, and act discovery.
#  Prints the report and exits non-zero when Glint would refuse that CLI, or
#  when the watch could not run.
#
#  Free. The CLI runs with CLAUDE_CONFIG_DIR an empty folder of its own, and
#  Glint's own `claude auth status` must say "not signed in" before anything
#  else starts; only /clear, /config thinking=false and the recipes' control
#  messages can reach its stdin - any other line is never written and the
#  process is killed - and a model turn starting kills it too. Nothing is
#  installed, and no usage is spent.
#
#  Since lane A (2026-11-27) the watch accepts what Glint accepts on a
#  Claude Code it has not seen, because it runs the same engine: a leftover
#  built-in tool learned into --disallowedTools, a comfort flag dropped after
#  a start-up death that named it, a stray stdout line skipped, a hook line
#  under managed settings. Such a run is still accepted (exit 0), and its
#  report also carries the line `**Glint adapted to this Claude Code.**` -
#  the "Glint adapted" channel's marker (lane WCI) - with what was learned.
#  A name the switch could not remove, a hook line with no managed settings,
#  a safety flag refused at start-up and a /clear the model answers are red.
#
#  Exit status: 0 Glint would accept it (adapted or not); 1 it would refuse
#  it (the report says why), the suite failed, or no report says it would
#  accept it — a filter that matches no test exits 0 having run nothing, so a
#  green `swift test` alone is never taken for an accepted CLI; 2 a usage
#  error.
#
#  SWIFT names the swift to run (default `swift`): the script's own tests
#  put a stand-in there (`ClaudeCodeWatchScriptTests`).
set -eu

usage() {
    cat <<'EOF'
Usage: Tools/claude-code-watch.sh [--claude PATH] [--report FILE]

Runs Glint's own start-up checks against a Claude Code CLI - no model turn,
signed out, no usage - and prints whether this Glint would accept it.

  --claude PATH   The claude binary to check (an absolute path). Without it,
                  the one Glint would find: ~/.local/bin/claude, Homebrew's,
                  /usr/local/bin, then your login shell's PATH.
  --report FILE   Keep the Markdown report here too.
  -h, --help      This text.

Exit status: 0 accepted, 1 refused or the run failed, 2 usage.
EOF
}

CLAUDE=""
KEEP=""
while [ $# -gt 0 ]; do
    case "$1" in
        --claude) [ $# -ge 2 ] || { usage >&2; exit 2; }; shift; CLAUDE="$1" ;;
        --report) [ $# -ge 2 ] || { usage >&2; exit 2; }; shift; KEEP="$1" ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'unknown option: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done
if [ -n "$CLAUDE" ]; then
    case "$CLAUDE" in
        /*) ;;
        *) printf -- '--claude needs an absolute path, got %s\n' "$CLAUDE" >&2; exit 2 ;;
    esac
fi

cd "$(dirname "$0")/../Packages/GlintEngines"
SCRATCH="$(mktemp -d -t glint-claude-watch)"
REPORT="$SCRATCH/report.md"
trap 'rm -rf "$SCRATCH"' EXIT

ACCEPTED='**Glint would accept this Claude Code.**'
ADAPTED='**Glint adapted to this Claude Code.**'
status=0
# Stdin closed: an inherited one can stall `swift test` (CLAUDE.md). The API
# key variables are emptied for the run as well, though the recipe strips
# them anyway.
env GLINT_CLAUDE_WATCH=1 GLINT_CLAUDE_PATH="$CLAUDE" GLINT_CLAUDE_WATCH_REPORT="$REPORT" \
    ANTHROPIC_API_KEY= ANTHROPIC_AUTH_TOKEN= GLINT_LIVE_TESTS= \
    "${SWIFT:-swift}" test --filter 'ClaudeCodeWatchTests/theInstalledClaudeCodeIsOneGlintAccepts' < /dev/null \
    || status=$?

printf '\n'
if [ ! -s "$REPORT" ]; then
    printf 'No report was written: the watch did not run Claude Code (see the test output above).\n' >&2
    exit 1
fi
cat "$REPORT"
if [ -n "$KEEP" ]; then cp "$REPORT" "$KEEP"; fi
if [ "$status" -ne 0 ]; then
    printf '\nThe watch is red: see above.\n' >&2
    exit 1
fi
if ! grep -qF -- "$ACCEPTED" "$REPORT"; then
    printf '\nThe report does not say Glint would accept this Claude Code: red.\n' >&2
    exit 1
fi
if grep -qF -- "$ADAPTED" "$REPORT"; then
    printf '\nGlint adapted to this Claude Code: accepted, with what it switched off above.\n'
fi
