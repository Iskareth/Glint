#!/bin/sh
#  Tools/key-panel-tests.sh — run GlintUI's key-panel tests, which an ordinary
#  `swift test` skips.
#
#  Why they are opt-in. They make an off-screen, transparent, non-activating
#  panel key and post real key events to it (PanelKeyDispatchTests.swift). A
#  non-activating panel made key takes keyboard focus while another app stays
#  frontmost — that is how Glint's own popover works — so for the minute they
#  run, typing elsewhere may land in an invisible test panel; and with someone
#  typing, the panel was measured never becoming key, so every test failed.
#
#  So by default this builds first, then waits until nobody has touched the
#  keyboard or mouse for IDLE seconds (default 120), then runs. --now skips the
#  wait. Don't type while it runs.
#
#  A run someone typed or clicked through says nothing about the code: the
#  panels never become key, every key-panel test fails, and the main-actor
#  tests queued behind them hit their time limits (2026-10-07). Neither does
#  a run on a locked screen, which makes no window key at all — the same 35
#  failures, measured the same day after hours of idle input. So the wait
#  also waits for an unlocked screen, and afterwards the script asks whether
#  any input arrived or the screen locked during the run; if either did, it
#  says so and exits 3 — run it again — whatever the tests reported.
#
#  Usage:  Tools/key-panel-tests.sh [--now] [--idle SECONDS]
set -eu

cd "$(dirname "$0")/.."
WAIT=1
IDLE=120
while [ $# -gt 0 ]; do
    case "$1" in
        --now) WAIT=0 ;;
        --idle) shift; IDLE="$1" ;;
        *) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
    shift
done

# Seconds since the last keyboard or mouse event, from the HID system.
idle_seconds() {
    ioreg -c IOHIDSystem -r -d 1 | awk '/"HIDIdleTime"/ { print int($NF / 1000000000); exit }'
}

# Whether the login session's screen is locked (the window server's own flag).
screen_locked() {
    ioreg -n Root -d 1 -a | grep -A 1 CGSSessionScreenIsLocked | grep -q '<true/>'
}

# Build before waiting, so the window that must stay untouched is the run
# alone, not the build as well.
cd Packages/GlintUI
swift build --build-tests < /dev/null

if [ "$WAIT" = 1 ]; then
    printf 'waiting for %s s with no keyboard or mouse input, on an unlocked screen…\n' "$IDLE"
    while [ "$(idle_seconds)" -lt "$IDLE" ] || screen_locked; do
        sleep 10
    done
fi

if screen_locked; then
    printf 'the screen is locked, so no panel can become key — unlock it first\n' >&2
    exit 3
fi
printf 'running the key-panel tests — do not type for about a minute\n'
started=$(date +%s)
status=0
GLINT_KEY_PANEL_TESTS=1 swift test --skip-build < /dev/null || status=$?
elapsed=$(( $(date +%s) - started ))

# Input during the run: the HID idle time is shorter than the run itself.
if [ "$(idle_seconds)" -lt "$elapsed" ]; then
    printf '\nthe keyboard or mouse was used during the run (%s s): these results are not about the code — run it again\n' "$elapsed" >&2
    exit 3
fi
if screen_locked; then
    printf '\nthe screen is locked, so no panel could become key: these results are not about the code — run it again unlocked\n' >&2
    exit 3
fi
exit "$status"
