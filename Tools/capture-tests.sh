#!/usr/bin/env bash
#
# capture-tests.sh — the opt-in screenshot pixel test of M5 (PLAN §3.11 c6,
# THREAT-MODEL T18).
#
# It shows `GlintTestBed`'s capture bed — 300 × 200 points of solid magenta
# with a secure field — and takes two real screenshots over it through the
# same capturer Glint uses: with the bed's bundle id among the exclusions the
# image must hold no magenta; without, it must be mostly magenta. Everything
# else in the suite runs against fakes; this is the one test that proves the
# content filter really leaves an excluded app out of the pixels.
#
#   Tools/capture-tests.sh
#
# **It needs the Screen & System Audio Recording permission, and it belongs to
# the program that runs it** — your terminal or IDE, never Glint and never the
# test bundle. Grant it in System Settings › Privacy & Security › Screen &
# System Audio Recording, then quit and reopen that program. Asked for and not
# granted, the tests fail with a sentence saying so (GLINT_CAPTURE_TESTS=1 is
# a request, and a request not honoured is a failure, never a skip).
#
# Never run in CI, and never by an agent: a runner has no window server and no
# grant (.github/workflows/ci.yml pins GLINT_CAPTURE_TESTS to empty), and the
# bed comes to the front while it runs. The screenshots are held in memory
# only; nothing is written to disk.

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

# A bed left over from an interrupted run would hear this run's commands and
# could cover the capture bed. Cleared before and after.
cleanup() { pkill -f 'GlintTestBed.app/Contents/MacOS/GlintTestBed' >/dev/null 2>&1 || true; }
cleanup
trap cleanup EXIT

echo "running the capture tests — GlintTestBed will come to the front…"
cd Packages/GlintAccess
set +e
GLINT_CAPTURE_TESTS=1 GLINT_TESTBED_PATH="$BED" swift test --filter "CaptureLiveTests" "$@" < /dev/null
STATUS=$?
set -e
exit "$STATUS"
