#!/usr/bin/env bash
#
# ax-tests.sh — the opt-in Accessibility tests of PLAN §7 (M2) and §8.
#
# They drive the real strategy chain against `GlintTestBed`, a second process
# with an NSTextView, an NSTextField, an NSSecureTextField and a WKWebView
# `contenteditable`. Everything else in the suite runs against fakes, which
# answer whatever their fixture says; these are the only tests that cross a
# process boundary, and that boundary is where every bug that reached the owner
# in M1 lived.
#
#   Tools/ax-tests.sh
#
# **They need the Accessibility grant, and it belongs to the program that runs
# them** — your terminal or IDE, never Glint and never the test bundle. Grant it
# in System Settings › Privacy & Security › Accessibility. Without it the tests
# skip with a sentence saying so rather than failing, because a machine that
# cannot run them has not failed anything.
#
# Never run in CI: a runner has no window server, no grant and no session
# (.github/workflows/ci.yml pins GLINT_AX_TESTS to empty).

set -euo pipefail
cd "$(dirname "$0")/.."

echo "building GlintTestBed…"
xcodegen generate >/dev/null
xcodebuild build -scheme GlintTestBed -destination 'platform=macOS' -quiet

BED="$(xcodebuild -scheme GlintTestBed -destination 'platform=macOS' \
        -showBuildSettings 2>/dev/null \
        | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/GlintTestBed.app"

if [ ! -d "$BED" ]; then
  echo "could not find GlintTestBed.app after building it" >&2
  exit 1
fi
echo "bed: $BED"

# A bed left over from an interrupted run would hear this run's commands — the
# channel is a broadcast and only the *addressed* bed obeys, but a stray still
# steals focus, which every read depends on. Cleared before and after.
cleanup() { pkill -f 'GlintTestBed.app/Contents/MacOS/GlintTestBed' >/dev/null 2>&1 || true; }
cleanup
trap cleanup EXIT

# The bed comes to the front and takes keyboard focus while these run — that is
# the point of it, and it means the machine is not usable for the few seconds
# they take. The tests are serialized for the same reason: there is only one
# frontmost app.
echo "running the AX tests — GlintTestBed will take focus…"
cd Packages/GlintAccess
set +e
GLINT_AX_TESTS=1 GLINT_TESTBED_PATH="$BED" swift test --filter "Real|TestBed" "$@" 2>&1 | tee /tmp/glint-ax-tests.log
STATUS=${PIPESTATUS[0]}
set -e

# The one failure that is not a bug in Glint, answered where it happens rather
# than five times in the test output. Naming the app to grant is the whole
# difficulty: it is whatever launched these tests, which is never obvious.
if grep -q "not trusted for Accessibility" /tmp/glint-ax-tests.log; then
  # **Walk up to the hosting app, not the parent.** The parent is `zsh`, and
  # "grant zsh" is advice nobody can follow — TCC attributes the grant to the
  # responsible process, which for a shell is the terminal or IDE that owns it.
  # So climb the tree to the first ancestor living inside a `.app`.
  #
  # `|| true` throughout, and that is not belt-and-braces: this script runs
  # under `set -o pipefail`, so a `grep` that finds nothing fails the pipeline
  # and `set -e` kills the script *before* it prints the one message the reader
  # needs. Failing to explain a failure is the worst place for it.
  APP=""
  CURSOR="${PPID:-$$}"
  for _ in 1 2 3 4 5 6 7 8; do
    [ "$CURSOR" -gt 1 ] 2>/dev/null || break
    CANDIDATE="$(ps -o comm= -p "$CURSOR" 2>/dev/null || true)"
    case "$CANDIDATE" in
      *.app/*)
        APP="$(printf '%s' "$CANDIDATE" | sed -E 's|.*/([^/]+)\.app/.*|\1|')"
        break
        ;;
    esac
    CURSOR="$(ps -o ppid= -p "$CURSOR" 2>/dev/null | tr -d ' ' || true)"
    [ -n "$CURSOR" ] || break
  done
  OWNER="$(ps -o comm= -p "${PPID:-$$}" 2>/dev/null | sed 's|.*/||' || true)"
  cat <<NOTE

  ────────────────────────────────────────────────────────────────────
  These tests need the Accessibility grant, and it belongs to the app
  that ran them — ${APP:-"the terminal or IDE you are in (parent: ${OWNER:-unknown})"} —
  never to Glint and never to the test bundle.

    1. Open System Settings › Privacy & Security › Accessibility
       (or run: open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    2. Add and enable ${APP:-that app} (the + button; it lives in
       /Applications or /System/Applications).
    3. Quit and reopen it — the grant is read at launch.
    4. Run Tools/ax-tests.sh again.

  Everything else already passed: theTestBedAnswersOnEverySurface proves
  the fixture selects text correctly on all four surfaces without any
  grant at all, so a failure after granting is Glint's, not the bed's.
  ────────────────────────────────────────────────────────────────────

NOTE
fi
exit "$STATUS"
