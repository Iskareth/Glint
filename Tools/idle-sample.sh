#!/bin/bash
#  Tools/idle-sample.sh — what Glint costs while nothing happens: CPU, idle
#  wake-ups and memory, for Glint and every process under it.
#
#  PLAN §7 M6b asks for idle CPU ≈ 0 % and the warm engines' memory
#  documented (ENGINES U6, OWNER-CHECKS 170). This samples a running process
#  tree with `top` and says whether it was idle. It is a measuring tool only:
#  it NEVER launches, quits or signals anything — no `open`, no `kill`, no
#  `osascript` — and it reads nothing but `ps` and `top` (and `footprint`,
#  only when asked for with --footprint).
#
#  Usage:  Tools/idle-sample.sh [--pid N | --match PATTERN] [--samples N]
#                               [--interval SECONDS] [--footprint]
#
#    (no target)      Glint, found by its bundle path: a process whose command
#                     line runs `…/Glint.app/Contents/MacOS/Glint`. Start it
#                     yourself first (Tools/run.sh, or the DMG's copy).
#    --pid N          that process instead.
#    --match PATTERN  every process whose full command line matches PATTERN
#                     (`pgrep -f`, an extended regular expression).
#    --samples N      samples kept, a whole number from 1, default 10. `top`
#                     takes one more and the first is dropped: its %CPU has no
#                     interval behind it, and its wake-up count is the baseline.
#    --interval S     whole seconds between samples, from 1, default 2 —
#                     `top -s` takes whole seconds and nothing else.
#    --footprint      also run `footprint --noCategories` on each process — it
#                     inspects the process's memory, so it is opt-in.
#
#  The tree is every descendant of each matched process — the warm `claude`,
#  `codex app-server` and anything they started — read once from `ps` at the
#  start. A process that starts later is not in it; one that ends drops out
#  of the samples it missed.
#
#  Columns, from `top -stats pid,command,cpu,idlew,mem`:
#    CPU    %CPU, mean and peak over the kept samples, per process.
#    IDLEW/Ns  idle wake-ups **per sample** — how many times the process woke
#           a CPU from idle in each sample's N seconds (`--interval`) — mean
#           and peak over the kept samples. `top` counts them from the
#           process's start: in its default mode the column is that lifetime
#           total (measured on macOS 15.7, 2026-10-20 — a stand-in up for
#           17 hours read 86 447 and rising), so this is each sample's count
#           less the one before, the dropped first sample the baseline.
#           (`top -c d` counts per sample too, but turns MEM into a
#           difference as well: it read 0B.) On a Mac whose CPUs are never
#           idle it reads near 0 whatever the process does — there is no
#           idle to wake from — so read it on an otherwise quiet Mac.
#    MEM    the physical footprint at the last sample: the same figure as
#           Activity Monitor's Memory column and Settings › AI's "Uses about
#           … MB while warm" (`MemoryFootprint.swift`).
#
#  The verdict is "≈ 0 % idle" when the whole tree's %CPU averages at most
#  0.5 % and no single sample of it passes 2 % — Activity Monitor shows a
#  tenth of a percent, so this is "nothing a user could see", not "zero".
#
#  Exit: 0 idle, 1 not idle, 2 nothing matched (or the process is gone),
#  3 `top` failed, 64 a usage error. A failure never takes 1, the not-idle
#  code: `--interval 0.5` once ended there silently, `top -s` refusing it.
set -eu

SAMPLES=10
INTERVAL=2
TARGET_PID=""
MATCH=""
FOOTPRINT=0
MEAN_LIMIT=0.5
PEAK_LIMIT=2.0

usage() {
    sed -n '/^#  Usage:/,/^#  The tree/p' "$0" | sed 's/^# \{0,2\}//' | sed '$d' >&2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --pid) [ $# -ge 2 ] || { usage; exit 64; }; TARGET_PID="$2"; shift 2 ;;
        --match) [ $# -ge 2 ] || { usage; exit 64; }; MATCH="$2"; shift 2 ;;
        --samples) [ $# -ge 2 ] || { usage; exit 64; }; SAMPLES="$2"; shift 2 ;;
        --interval) [ $# -ge 2 ] || { usage; exit 64; }; INTERVAL="$2"; shift 2 ;;
        --footprint) FOOTPRINT=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'unknown option: %s\n' "$1" >&2; usage; exit 64 ;;
    esac
done

# A whole number above 0: digits only, read in base 10 — the shell's
# arithmetic would take 08 for octal and refuse it — and at most six of them.
is_count() { case "$1" in ''|*[!0-9]*|???????*) return 1 ;; esac; [ "$((10#$1))" -gt 0 ]; }
if ! is_count "$SAMPLES"; then
    printf -- '--samples takes a whole number from 1 to 999999, such as 10 (not %s)\n' "$SAMPLES" >&2
    exit 64
fi
if ! is_count "$INTERVAL"; then
    printf -- '--interval takes whole seconds, 1 to 999999, such as 2 (not %s): top samples in whole seconds\n' \
        "$INTERVAL" >&2
    exit 64
fi
SAMPLES=$((10#$SAMPLES))
INTERVAL=$((10#$INTERVAL))
case "$TARGET_PID" in *[!0-9]*) printf -- '--pid takes a process id\n' >&2; exit 64 ;; esac
if [ -n "$TARGET_PID" ] && [ -n "$MATCH" ]; then
    printf -- '--pid and --match are each a target; give one\n' >&2
    exit 64
fi

roots=""
if [ -n "$TARGET_PID" ]; then
    if ps -p "$TARGET_PID" >/dev/null 2>&1; then roots="$TARGET_PID"; fi
    described="pid $TARGET_PID"
elif [ -n "$MATCH" ]; then
    # This script's own command line holds the pattern too; `pgrep` leaves
    # out itself and its ancestors by default, so it is never sampled.
    roots="$(pgrep -f -- "$MATCH" || true)"
    described="processes matching '$MATCH'"
else
    roots="$(pgrep -f -- '/Glint\.app/Contents/MacOS/Glint( |$)' || true)"
    described="Glint (…/Glint.app/Contents/MacOS/Glint)"
fi
if [ -z "$roots" ]; then
    printf 'nothing to sample: no running %s\n' "$described" >&2
    exit 2
fi

# Every descendant of every root, from one `ps` read.
tree="$(ps -Ao pid=,ppid= | awk -v roots="$(printf '%s ' $roots)" '
    { parent[$1] = $2; pids[NR] = $1 }
    END {
        n = split(roots, r, " ")
        for (i = 1; i <= n; i++) keep[r[i]] = 1
        changed = 1
        while (changed) {
            changed = 0
            for (j in pids) {
                p = pids[j]
                if (!(p in keep) && (parent[p] in keep)) { keep[p] = 1; changed = 1 }
            }
        }
        for (p in keep) print p
    }' | sort -n)"
count="$(printf '%s\n' "$tree" | grep -c .)"

top_args=""
for p in $tree; do top_args="$top_args -pid $p"; done

printf 'sampling %s: %s process(es), %s sample(s) %s s apart, the first of %s dropped…\n' \
    "$described" "$count" "$SAMPLES" "$INTERVAL" "$((SAMPLES + 1))"
# The executable only, never the arguments: an engine's command line is
# Glint's own flags today, but a report is no place to find out otherwise.
ps -o pid=,ppid=,comm= -p "$(printf '%s\n' $tree | paste -sd, -)" | sed 's/^/  /'

# `top`'s status is checked here: under `set -e` a failed assignment would
# end the script with top's own status, 1 — the not-idle code.
# shellcheck disable=SC2086
if ! raw="$(top -l "$((SAMPLES + 1))" -s "$INTERVAL" $top_args -stats pid,command,cpu,idlew,mem 2>&1)"; then
    printf 'top failed: %s\n' "$(printf '%s\n' "$raw" | head -n 1)" >&2
    exit 3
fi

verdict=0
printf '%s\n' "$raw" | awk -v keep_from=2 -v interval="$INTERVAL" -v mean_limit="$MEAN_LIMIT" \
    -v peak_limit="$PEAK_LIMIT" '
    function bytes(text,    unit, n) {
        sub(/[+-]$/, "", text)
        unit = substr(text, length(text))
        n = substr(text, 1, length(text) - 1) + 0
        if (unit == "B") return n
        if (unit == "K") return n * 1024
        if (unit == "M") return n * 1024 * 1024
        if (unit == "G") return n * 1024 * 1024 * 1024
        return text + 0
    }
    /^PID[ \t]+COMMAND/ { sample++; inTable = 1; next }
    /^Processes:/ { inTable = 0; next }
    # The wake-up count is the lifetime total, "+" after it when it grew
    # (`+ 0` reads past that): the dropped sample is only the baseline.
    inTable && NF >= 5 && $1 ~ /^[0-9]+$/ && sample < keep_from { lastWakes[$1] = $(NF - 1) + 0; next }
    inTable && NF >= 5 && $1 ~ /^[0-9]+$/ {
        pid = $1
        mem = $NF; wakes = $(NF - 1) + 0; cpu = $(NF - 2) + 0
        name = $2
        for (i = 3; i <= NF - 3; i++) name = name " " $i
        command[pid] = name
        seen[pid]++
        cpuSum[pid] += cpu; if (cpu > cpuPeak[pid]) cpuPeak[pid] = cpu
        # The wake-ups in this sample: the count less the one before. A
        # process missing from the sample before has no baseline, and no
        # figure here.
        if (pid in lastWakes) {
            idlew = wakes - lastWakes[pid]
            wakeSeen[pid]++
            wakeSum[pid] += idlew; if (idlew > wakePeak[pid]) wakePeak[pid] = idlew
            wakeTotal[sample] += idlew; wakeSamples[sample] = 1
        }
        lastWakes[pid] = wakes
        lastMem[pid] = mem
        total[sample] += cpu
        samples[sample] = 1
    }
    END {
        kept = 0
        for (s in samples) kept++
        if (kept == 0) { print "top returned no samples for these processes"; exit 2 }
        unit = "IDLEW/" interval "s"
        printf "\n%-8s %-22s %8s %8s %13s %13s %10s\n", "PID", "COMMAND", "CPU mean", "CPU peak",
            unit " mean", unit " peak", "MEM"
        memTotal = 0
        for (pid in seen) {
            if (wakeSeen[pid] > 0) {
                wakeMean = sprintf("%.1f", wakeSum[pid] / wakeSeen[pid]); wakeMost = sprintf("%d", wakePeak[pid])
            } else {
                wakeMean = "-"; wakeMost = "-"
            }
            printf "%-8s %-22s %7.2f%% %7.1f%% %13s %13s %10s\n", pid, substr(command[pid], 1, 22),
                cpuSum[pid] / seen[pid], cpuPeak[pid], wakeMean, wakeMost, lastMem[pid]
            memTotal += bytes(lastMem[pid])
        }
        sum = 0; peak = 0
        for (s in samples) { sum += total[s]; if (total[s] > peak) peak = total[s] }
        mean = sum / kept
        wakeKept = 0; wakeAll = 0
        for (s in wakeSamples) { wakeKept++; wakeAll += wakeTotal[s] }
        wakeLine = wakeKept > 0 ? sprintf("%.1f idle wake-ups per %s s", wakeAll / wakeKept, interval) \
            : "no idle wake-up count"
        printf "\ntree: %.2f%% CPU mean, %.1f%% peak over %d sample(s); %s; %.1f MB physical footprint\n",
            mean, peak, kept, wakeLine, memTotal / 1024 / 1024
        if (mean <= mean_limit && peak <= peak_limit) {
            printf "verdict: ≈ 0 %% idle (mean ≤ %s %%, no sample over %s %%)\n", mean_limit, peak_limit
            exit 0
        }
        printf "verdict: NOT idle (mean %.2f %%, peak %.1f %%; ≈ 0 %% means mean ≤ %s %% and peak ≤ %s %%)\n",
            mean, peak, mean_limit, peak_limit
        exit 1
    }' || verdict=$?

if [ "$FOOTPRINT" = 1 ]; then
    printf '\nfootprint (opt-in):\n'
    for p in $tree; do
        footprint --noCategories --pid "$p" 2>&1 | sed 's/^/  /' || true
    done
fi
exit "$verdict"
