# Claude Code watch reports, as lane A's watch writes them

Seven reports `Tools/claude-code-watch.sh --report` wrote on 2026-11-27 from lane A's tree (`resilience-claude` at
01b5bfe; the first five were written at 147a3ec too, byte for byte the same), so that `Tools/tests/test_cli_watch.py`
holds `cli-watch.py verdict` to the words lane A's `ClaudeCodeWatch.report` really prints, not to a copy of them
typed by hand. Each ran against a `claude` stand-in: a few lines of shell that answer `auth status` signed out, as
the watch's `WatchFake` does, and otherwise exec lane A's `Tools/fake-claude.sh --protocol MODE --quiet` — the
read mode on a `--safe-mode` spawn, the act mode on the act recipe's. Nothing ran the real `claude`, and nothing
here comes from a model or a user.

| File | Read mode | Act mode | What Glint did | Verdict |
|---|---|---|---|---|
| `accepted-2.1.323.md` | `cli-2.1.323` | `act-discovery` | nothing to adapt | green |
| `adapted-leftover-tool.md` | `leftover-tool` | `act-discovery` | learned `EndConversation` into `--disallowedTools` | amber |
| `adapted-comfort-flag.md` | `reject-flag --reject-flag --effort` | `act-discovery` | dropped the comfort flag `--effort` (`noEffort`) | amber |
| `adapted-stray-lines.md` | `stray-lines` | `act-discovery` | skipped 6 stray lines | amber |
| `adapted-new-builtin.md` | `cli-2.1.323 --builtin-plugins <the measured three>,cc-plugin-new-thing@builtin` | `act-discovery` | learned a new built-in plugin off | amber |
| `adapted-act-capability-gone.md` | `answer` | `act-capability-gone` | discovery went on without `msg_lifecycle_v1` (O3) | amber |
| `adapted-act-end-conversation.md` | `answer` | `act-end-conversation` | discovery accepted `EndConversation` (O7) | amber |

After lane A and lane WCI merge, write them again from the merged tree the same way and compare: a difference
means `claude_verdict` must follow the new words (the merge's seam, `lane-wci-result.md`). **Done at the merge
(2026-11-28)**: all seven written again from m8-act-mode after lanes A, W and WCI and their seams, against the
same stand-ins over the merged `Tools/fake-claude.sh`; each came out byte for byte the same as the file here, so
`claude_verdict` needed no change. `test_every_marker_glints_tree_prints_is_read_as_amber` now requires the
marker from `ClaudeCodeWatch.swift` and from `claude-code-watch.sh`, with no fallback.
