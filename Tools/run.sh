#!/bin/sh
#  Tools/run.sh — generate, build, and actually restart Glint.
#
#  Why this exists. Glint is an `LSUIElement` app: no Dock icon, its only
#  presence is the menu-bar item. `open Glint.app` on an app that is ALREADY
#  RUNNING does not relaunch it — it activates the running process and exits 0.
#  So the obvious build-and-open one-liner rebuilds the bundle, launches
#  nothing, and leaves you looking at whatever was running before, with no
#  error and no clue. That cost a whole testing round on 2026-09-20: the
#  process under test had been alive for five hours and predated every fix
#  being looked for.
#
#  Quitting first is therefore not a nicety, it is the whole point of this
#  script.
#
#  Usage:  Tools/run.sh [--no-build] [--simulated]
#
#  --simulated  launches with `-simulatedEngines YES`: both engine slots replay
#               the M0 captures (FakeEngine), so UI work spends no subscription
#               usage. The menu bar says so while it is on.
set -eu

BUILD=1
LAUNCH_ARGS=""
for arg in "$@"; do
    case "$arg" in
        --no-build) BUILD=0 ;;
        --simulated) LAUNCH_ARGS="-simulatedEngines YES" ;;
        *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

cd "$(dirname "$0")/.."
SCHEME=Glint

if [ "$BUILD" = 1 ]; then
    printf 'generating project…\n'
    xcodegen generate >/dev/null
    printf 'building…\n'
    xcodebuild build -scheme "$SCHEME" -destination 'platform=macOS' -quiet
fi

APP="$(xcodebuild -scheme "$SCHEME" -destination 'platform=macOS' -showBuildSettings 2>/dev/null \
    | awk -F' = ' '/ BUILT_PRODUCTS_DIR/{print $2}' | head -1)/$SCHEME.app"

if [ ! -d "$APP" ]; then
    printf 'no built app at %s\n' "$APP" >&2
    exit 1
fi

# SIGTERM rather than an Apple Event: `osascript -e 'quit app "Glint"'` would
# ask for Automation permission the first time, and a permission dialog raised
# by a build script is exactly the kind of interruption this project tries not
# to inflict. The cost is that `applicationWillTerminate` may not run, so the
# accessibility attributes Glint sets on other apps (AXEnhancedUserInterface on
# Chromium, PLAN §4.6 step 2) are not undone here — the next launch re-applies
# them, and quitting from the menu bar is the graceful path when that matters.
RUNNING="$(pgrep -f "$SCHEME.app/Contents/MacOS/$SCHEME" || true)"
if [ -n "$RUNNING" ]; then
    printf 'stopping the running instance (pid %s)…\n' "$(echo "$RUNNING" | tr '\n' ' ')"
    pkill -f "$SCHEME.app/Contents/MacOS/$SCHEME" || true
    # Wait for it to actually go: `open` on a process that is still alive is
    # the very failure this script exists to prevent.
    i=0
    while pgrep -f "$SCHEME.app/Contents/MacOS/$SCHEME" >/dev/null 2>&1; do
        i=$((i + 1))
        if [ "$i" -gt 50 ]; then
            printf 'it did not stop; quit it from the menu bar and re-run\n' >&2
            exit 1
        fi
        sleep 0.1
    done
fi

# Launch Services can still list the old process for a moment after it has
# gone, and `open` then fails with -600 (measured on an M1 Pro, macOS 27,
# 2026-11-16: the kill finished faster than Launch Services noticed). So a
# failed launch is tried again, a few times, half a second apart. This is a
# launch, not a paste: nothing runs twice, because each attempt either starts
# the one app or fails.
launch() {
    if [ -n "$LAUNCH_ARGS" ]; then
        # Word-split on purpose: two arguments, `-simulatedEngines` and `YES`.
        # shellcheck disable=SC2086
        open "$APP" --args $LAUNCH_ARGS
    else
        open "$APP"
    fi
}
tries=0
until launch; do
    tries=$((tries + 1))
    if [ "$tries" -ge 4 ]; then
        printf 'it would not launch; run Tools/run.sh again\n' >&2
        exit 1
    fi
    sleep 0.5
done
if [ -n "$LAUNCH_ARGS" ]; then
    printf 'simulated mode: answers are replayed recordings\n'
fi

# Report what is actually running, with its start time, so "did my change land?"
# is answerable at a glance rather than by guesswork.
i=0
while [ "$i" -lt 50 ]; do
    NEW="$(pgrep -f "$SCHEME.app/Contents/MacOS/$SCHEME" | head -1 || true)"
    [ -n "$NEW" ] && break
    i=$((i + 1))
    sleep 0.1
done

if [ -n "${NEW:-}" ]; then
    printf 'running: pid %s, started %s\n' "$NEW" "$(ps -o lstart= -p "$NEW" | sed 's/^ *//')"
    printf 'binary built %s\n' "$(stat -f '%Sm' "$APP/Contents/MacOS/$SCHEME")"
    printf 'no Dock icon — look for the spark in the menu bar\n'
else
    printf 'it did not start; check Console for a crash\n' >&2
    exit 1
fi
