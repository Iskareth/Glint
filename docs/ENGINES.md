# Glint — Engines reference

*Some working documents referred to here (the owner's check list, session notes and research) are kept private.*

Scope: everything that touches the two provider CLIs (`claude`, `codex`). Read this file before changing
anything under `Packages/GlintEngines`, before changing a spawn command, a flag, a prompt envelope, or an
auth flow.

Source of truth: [`docs/PLAN.md`](PLAN.md) (approved 2026-09-19). This document expands PLAN §2.1, §2.2,
§4.3 and §4.4 and is the place where M0 spike results are recorded. Where this document and PLAN.md
disagree, PLAN.md wins and this file is wrong — fix it.

Status: started at M0 (2026-09-19); both engines are built and this file is kept current. At M0 the Claude
spike had run once (2026-09-19, §4a), which partly filled §5.1 from that run and its captures; §5.2 says
where the Codex table stands.

## 0. Marking convention

Every factual claim in this document carries one of these markers. Do not remove a marker without doing the
work it describes.

| Marker | Meaning |
|---|---|
| **VERIFIED** | Observed by running something on the dev machine. The date is given; the exact command is given, **or** the cell is marked `(reconstructed)` — a reconstructed row is not reproducible until §5.1 Q0 records the verbatim invocation. |
| **STATIC** | Read out of a binary, a `--help` output or a file on disk without running the thing being described. Weaker than VERIFIED: it shows a symbol exists, not that the wire format is what we think. |
| **DOC** | Taken from a provider document or public statement. Carries the date it was read and the URL. |
| **UNVERIFIED** | Believed but not tested. Must not be implemented against without a spike first. |
| **TODO** | A gap with an owner milestone. |

---

## 1. Provider rules and their sources (PLAN §2.1)

### 1.1 What is sanctioned and what is forbidden

| Provider | Sanctioned path | Forbidden | Source (recorded in PLAN §2.1 from the user's research session of 2026-09-19; **not re-read when this file was written**) |
|---|---|---|---|
| **Claude** | The user signs into the **official, unmodified `claude` binary** themselves. Glint only spawns that binary. Help Center article dated **2026-06-16** states that `claude -p`, the Agent SDK and third-party apps "still draw from your subscription's usage limits"; the separate credit pool was paused. | Offering Claude.ai login inside Glint. Collecting, storing or intermediating tokens. Using "Claude" or "Anthropic" in the product name or logo. | `code.claude.com/docs/en/legal-and-compliance` · `support.claude.com/en/articles/15036540` |
| **ChatGPT** | Official Codex CLI (`codex app-server`, Apache-2.0) signed in with the user's own ChatGPT account through Codex's own `account/login/start` (browser or device code). OpenAI's Codex-for-open-source page names OpenCode, Cline, pi and OpenClaw as supported tools; the Codex lead has stated repeatedly that pure OSS clients are fine (posts **2026-01-09**, **2026-05-23**, **2026-08-21**). | Sharing one subscription across users. Local proxies that re-expose a subscription as an API ("sub2api"). | `developers.openai.com/community/codex-for-oss` · `x.com/thsottiaux` |
| **Gemini** | **Not possible.** Consumer login was removed **2026-06-18**; using Antigravity login in third-party tools gets accounts suspended. A later API-key engine (free tier) is the only route. | Any consumer-login integration. | `developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals` |

DOC rows in this table are **second-hand from PLAN §2.1**. No page in this table has been re-read since
PLAN §2.1 was written; the first read that records quoted text is the §1.3 checklist run (log it in §5.4).

**Neither permission is a term of service.** The Claude one is the more specific of the two — a Help Center
article that names `claude -p`, the Agent SDK and third-party apps — but it is a statement about **usage
limits**, not a licence, and §1.2 records four reversals during 2026. The second Claude source
(`code.claude.com/docs/en/legal-and-compliance`) is cited here and in §1.3 check 2 but **its content is
quoted or summarised nowhere in this repo**, so nothing recorded here supports a difference in *kind* between
the two providers. The ChatGPT permission is weaker still: a community page plus staff posts, both
non-binding.

**UNVERIFIED (carried from PLAN §2.1, review of 2026-09-19) — U12:** PLAN §2.1 records that the OpenAI terms
of use are silent on subscription-backed local clients. No session writing these documents has opened that
page — §1.3 check 6 reads `never` — so "the ToS does not prohibit this" is an assumption, not a reading, and
a negative claim of that kind cannot be carried second-hand at all. The ChatGPT permission can also be
withdrawn without any ToS change, because it rests on public statements. **Treat both permissions as
revocable.** Design accordingly — see §1.2.

There is a second gap, in scope rather than in authority: the page and the posts are about open-source
clients of a **coding** CLI. Glint uses the same subscription entitlement for general writing. No published
OpenAI statement addresses that use either way, so the ChatGPT path rests on an extrapolation as well as on
non-binding statements. This is a further reason for the API-key escape hatch (§1.2) and for checks 6 and 8
in §1.3.

### 1.2 Policy history, and why re-verification is not optional

**DOC 2026-09-19 (PLAN §2.1):** Anthropic changed course **four times during 2026** on whether subscription
usage may be drawn by non-interactive and third-party clients, including a period with a separate credit pool
that was later paused (the 2026-06-16 article is the current position, not a stable one). **DOC 2026-09-19
(PLAN §2.1, `developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals`):** Google
removed consumer login from its coding-assistant path mid-2026, with account suspensions as the enforcement
mechanism. Nothing in this space is settled.

Consequences that are already baked into the architecture (PLAN §5, §3.6):

- Engines are plug-ins behind the `Engine` protocol (PLAN §4.2); a provider that blocks us is removed, not
  worked around.
- A "Use API key" engine is a planned escape hatch (not v1).
- An in-app status banner and `notices.json` (GitHub Pages, no telemetry) exist so a policy change can be
  announced to installed users.

### 1.3 Re-verify before each release

This is a release-blocking checklist. Run it before tagging any public build, and append the date and the
outcome to the log in §5.4.

"Last read" is the date the URL was last opened by a session working on this project. A date **in brackets**
means the reading survives only as PLAN §2.1's summary, with no quoted text recorded here. `never` means the
claim in §1.1/§1.2 is carried from PLAN §2.1 and the page has not been opened by any session at all.

**A check is not complete until the sentence relied on is quoted, with its date, in the §5.4 row for that
run.** A date alone is not a record — it is what produced the bracketed cells below.

| # | Check | URL | Last read |
|---|---|---|---|
| 1 | Claude: does subscription usage still cover `claude -p` / SDK / third-party spawns? | `https://support.claude.com/en/articles/15036540` | (2026-09-19 — PLAN §2.1 research session; page contents not recorded in this repo) |
| 2 | Claude: legal and compliance terms for Claude Code. | `https://code.claude.com/docs/en/legal-and-compliance` | (2026-09-19 — PLAN §2.1 research session; page contents not recorded in this repo) |
| 3 | Claude: usage-policy / consumer-terms changes affecting automated clients. | `https://www.anthropic.com/legal/consumer-terms` | never |
| 4 | ChatGPT: is the Codex-for-OSS page still up and does it still name third-party clients? | `https://developers.openai.com/community/codex-for-oss` | (2026-09-19 — PLAN §2.1 research session; page contents not recorded in this repo) |
| 5 | ChatGPT: any newer public statement that narrows or withdraws the above. | `https://x.com/thsottiaux` | (2026-09-19 — PLAN §2.1 research session; page contents not recorded in this repo) |
| 6 | ChatGPT: OpenAI terms of use / service terms for anything that newly addresses subscription-backed local clients. Resolves **U12**. | `https://openai.com/policies/terms-of-use` | never |
| 7 | Gemini: still deprecated for consumer login? (Only matters if an engine is ever reconsidered.) | `https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals` | (2026-09-19 — PLAN §2.1 research session; page contents not recorded in this repo) |
| 8 | ChatGPT: has OpenAI said anything about **non-coding** use of a ChatGPT subscription through Codex? (the scope gap in §1.1) | `https://developers.openai.com/community/codex-for-oss` · `https://openai.com/policies/terms-of-use` | never |

If **any** check returns a narrowed, withdrawn or newly prohibited position — checks 3, 5, 6 and 8 included,
not only 1 and 4 — the release stops until the product decision is re-made with the user. Do not ship a build
whose README claims a permission that no longer exists. Checks 5 and 6 matter most here: §1.1 records that
the ChatGPT permission rests on public statements and can be withdrawn without a ToS change (check 5 is the
likely channel), and check 6 is the one place a positive prohibition would appear. Enforcement in this space
is account suspension (§1.1, Gemini row), so the cost of getting this wrong lands on users.

### 1.4 The hard rules these produce (PLAN §11)

Binding on every line of engine code:

1. Glint **never** handles provider tokens and **never** automates sign-in. The user signs in inside the
   provider's own binary. We only read status.
2. Engine requests **never** enable tools, MCP servers or plugins **in any engine profile except one that
   has passed its own threat-model review and shipped in a named milestone** (PLAN §3.9, §4.2, §11). v1
   ships exactly one profile, `.readOnly`, whose **declared capability set is empty**. Assert
   `tools`/`mcp_servers`/`plugins` on every system/init event and refuse to send when they do not match the
   running profile's declared set.
3. **Never** pass `--disable-slash-commands` — it breaks the `/clear` context reset.
4. A user message **must never** start with `/` — the CLI intercepts it as a command and it never reaches
   the model. The rule binds **user-authored text**. The engine's own fixed slash commands (`/clear`,
   `/config thinking=false`) are the sole exception: they are emitted from a fixed literal and must never be
   assembled from, or concatenated with, user input.
5. **Never** auto-retry a paste — a retry after clipboard restore could paste the user's previous clipboard.
6. **Never** store prompts or results on disk.
7. No "Claude" or "Anthropic" names or logos in the product name or feature cards. Plain text such as
   "runs Claude Code" is fine.
8. All provider-specific code stays inside its engine.

---

## 2. Measured facts (PLAN §2.2)

### 2.1 Measurement environment

| Item | Value | Observed |
|---|---|---|
| Machine | Intel MacBook Pro (i7-8569U), macOS 15.7 | 2026-09-19 |
| `claude` | 2.1.278, at `~/.local/bin/claude` → `~/.local/share/claude/versions/2.1.278`, signed in on a Max plan | 2026-09-19 |
| Model used for timings | Sonnet 5, `--effort low` | 2026-09-19 |
| `codex` | 0.155.1, **installed by `brew install --cask codex` on 2026-09-19 16:17 local** (Homebrew receipt directory `.metadata/0.155.1/20260919141742.891`, i.e. 14:17:42 UTC) as PLAN §7 M0 prescribes; PLAN §2.3 records the machine *before* this install and is not contradicted. `/usr/local/bin/codex` → `/usr/local/Caskroom/codex/0.155.1/bin/codex`, `Mach-O 64-bit executable x86_64`. | 2026-09-19 |
| Xcode | not installed (Command Line Tools only, Swift 6.1) | 2026-09-19 |

### 2.2 VERIFIED — measured 2026-09-19 on the machine above

Reconstructed command lines are marked as such: PLAN §2.2 records the flags and the result but not every
literal invocation. **The M0 Claude spike must record each invocation verbatim** so this table can be made
fully reproducible (§5.1, Q0). The 2026-09-19 spike run did this for its own two spawns — M13 and M14 are
backed by those captures — but M1–M12 predate it and stay `(reconstructed)` until they are re-measured.

| # | Fact | Date | Command |
|---|---|---|---|
| M1 | A pre-spawned `claude -p --input-format stream-json …` process **boots silently while waiting on stdin** — no `init` event is emitted until the first message arrives. This is what makes warm start work. | 2026-09-19 | `claude -p --input-format stream-json --output-format stream-json --verbose …` then hold stdin open (reconstructed; exact invocation not recorded in PLAN.md) |
| M2 | Short rewrite latency: **first token +0.70–0.84 s, full result +1.0 s** after sending, with `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` in the environment. | 2026-09-19 | as M1, `--model sonnet --effort low`, env `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` (reconstructed) |
| M3 | **Without** that variable a hidden `post_turn_summary` step delayed the `result` event by **~10 s**. This is a latency requirement, not a privacy nicety. | 2026-09-19 | as M2 with the variable unset (reconstructed) |
| M4 | `/clear` sent as a **user message** resets the conversation — the second turn answered "NO MEMORY". | 2026-09-19 | send `{"type":"user","message":{"role":"user","content":"/clear"}}` on the stream (reconstructed) |
| M5 | With `--disable-slash-commands` passed, `/clear` is **ignored** (no reset). Hence hard rule 3. | 2026-09-19 | as M4 plus `--disable-slash-commands` (reconstructed) |
| M6 | With `--tools "" --setting-sources "" --strict-mcp-config`, `init` reports `tools=[]`, `mcp_servers=[]`, no user skills (only bundled ones, unusable without the Skill tool). (PLAN §2.2 writes this key as `mcp`; that is shorthand — the payload key is `mcp_servers`, S17.) | 2026-09-19 | as M1 plus `--tools "" --setting-sources "" --strict-mcp-config` (reconstructed) |
| M7 | Per-request overhead ≈ **540–880 tokens**. | 2026-09-19 | read from the `result` event `usage` under the M6 configuration (reconstructed) |
| M8 | **All flags used in §3.3 are accepted by 2.1.278.** | 2026-09-19 | flag acceptance observed while running the above (reconstructed) |
| M9 | `claude auth status` returns JSON with `loggedIn`, `email`, `subscriptionType`. `claude auth login` exists. | 2026-09-19 | `claude auth status` |
| M10 | `--bare` does **not** work with subscription login (API key only) → not used by Glint. | 2026-09-19 | `claude --bare …` with subscription auth (reconstructed) |
| M11 | `--safe-mode` works with `-p` + stream-json: `init` then reports `tools=[]`, `mcp_servers=[]`, `plugins=[]` (even the built-in plugin is gone), `/clear` still resets, and `init` carries a `capabilities` array (`interrupt_receipt_v1`, `interrupt_cancel_queued_v1`, `msg_lifecycle_v1`) plus the CLI version. Note this run had `--tools ""` already present, so it says nothing about what `--safe-mode` does to tools on its own (§3.3). **It also says nothing about whether connectors exist** — it measured "we turned them off", not "they are unreachable". Connectors are the subject of **§2.5**, which carries its own markers; do not read this row's VERIFIED marker as covering them. | 2026-09-19 | as M6 plus `--safe-mode` (reconstructed) |
| M12 | A user message starting with `/` is treated as a CLI command and **never reaches the model** — `/model opus` returned in 0.01 s with no output. Hence hard rule 4 and the fixed first line of the envelope (PLAN §4.5). | 2026-09-19 | send `{"type":"user","message":{"role":"user","content":"/model opus"}}` (reconstructed) |
| M13 | **Interrupt receipt shape** (resolves **U1**): the `interrupt` control request is answered by a top-level `control_response` carrying `response.subtype: "success"`, the matching `request_id`, and body `{"still_queued": []}` — **1–13 ms** after the request and **before** `result`. The turn then ends with `result` `subtype: "error_during_execution"`, `is_error: true`, **no `result` field**, and the process is reusable (a probe turn on the same process replied normally). | 2026-09-19 | §4a L6; `Tools/fixtures/claude-{sonnet,haiku}-20260919-*.meta.local.jsonl`, check "interrupt control request" |
| M14 | **Model aliases** (resolves **U5**): under the §3.3 flag set, `--model sonnet` resolves to `claude-sonnet-5` and `--model haiku` resolves to `claude-haiku-4-5-20251001`, read from the `model` field of all 29 `init` events across the two runs. `opus` and `fable` remain unconfirmed — neither was spawned. | 2026-09-19 | §4a L2; `init.model` in `Tools/fixtures/claude-{sonnet,haiku}-20260919-*.local.jsonl` |

### 2.3 STATIC — inspected 2026-09-19, nothing executed against a provider

These were obtained by reading `--help` output, probing the argument parser (which errors before any session
starts), and running `ls`, `file`, `xattr`, `codesign` and `strings` over the Codex binary. **S9–S16, S18 and
S19 were produced without executing that binary.**

Note separately, because §4.7 turns on it: the Codex binary **was** launched on this machine, and more than
once. The evidence is the existence of `~/.codex/tmp/arg0/codex-arg0*/` — a `.lock` file plus the symlinks
`apply_patch`, `applypatch` and `codex-execve-wrapper`, all → `/usr/local/bin/codex`. That is the
arg0/execve dispatch directory the binary builds for itself at startup; `ls`, `file`, `xattr`, `codesign`,
`strings` and the Homebrew cask cannot produce it. **The directory name is regenerated per launch, so a later
session will find a different `codex-arg0*` name and its absence proves nothing** — cite the pattern, never a
specific name. As observed 2026-09-19 16:29 the directory was `codex-arg09PVWm5` (created 16:25:14, modified
16:26:02); by 18:37:52 it had been replaced by `codex-arg0eVPCZr`. **VERIFIED**, `ls -laR ~/.codex/tmp` +
`stat -f %SB -t '%Y-%m-%d %H:%M:%S' ~/.codex/tmp ~/.codex/tmp/arg0`. See §4.7.

**Everything in this section is scoped to the moment it was taken.** The Codex on-disk observations
(S10, S11) were first taken 2026-09-19 16:29 and re-taken 23:28; where they differ, both are recorded. A
session that needs a current picture must re-run the commands rather than trust these rows.

| # | Observation | Command |
|---|---|---|
| S1 | `claude --version` → `2.1.278 (Claude Code)`. | `~/.local/bin/claude --version` |
| S2 | `--system-prompt-file <file>` and `--append-system-prompt-file <file>` **exist in 2.1.278 but are not listed in `--help`**. They are referenced only inside the `--bare` help text. Proven by argument-parser probe: a missing value errors with `option '--system-prompt-file <file>' argument missing`, whereas an invented flag errors with `unknown option`. Treat them as undocumented and therefore more likely to move than listed flags. | `claude --print --system-prompt-file` vs `claude --print --glint-bogus-flag` |
| S3 | `--effort` choices are `low, medium, high, xhigh, max`. | `claude --help` |
| S4 | `--model` help gives aliases by example: `'fable'`, `'opus'`, `'sonnet'`, or a full name such as `claude-fable-5`. `haiku` is **still not named in the help text**, but it is **accepted**: M14 resolved `--model haiku` to `claude-haiku-4-5-20251001` on the wire. `opus` and `fable` are named in help but have not been spawned here. | `claude --help`; alias acceptance measured, see M14 |
| S5 | `--system-prompt-snapshot <on\|off>`, default `on`: the prompt is rendered on the conversation's first request, sent, and recorded; every later request and resume sends the record as-is until the conversation is compacted. This is exactly why a voice or model change requires `/clear` (§3.6). | `claude --help` |
| S6 | `--safe-mode` help text: disables CLAUDE.md, skills, plugins, hooks, MCP servers, custom commands and agents, output styles, workflows, themes, keybindings. "Admin-managed (policy) settings still apply. Auth, model selection, built-in tools, and permissions work normally." Sets `CLAUDE_CODE_SAFE_MODE=1`. | `claude --help` |
| S7 | `--disable-slash-commands` is described in 2.1.278's help as "Disable all skills" — the help text does **not** mention `/clear`. The measured behaviour (M5) is what binds us, not the help text. | `claude --help` |
| S8 | `claude auth status` supports `--json` (**the default**) and `--text`. `claude auth login` supports `--claudeai` (default), `--console`, `--email <email>`, `--sso`. | `claude auth status --help`, `claude auth login --help` |
| S9 | Codex is installed as a Homebrew cask at version **0.155.1**, `x86_64` Mach-O (an Intel build exists, as PLAN §4.4 assumed). The cask also ships a second binary `codex-code-mode-host`. | `ls -l@ /usr/local/bin/codex`, `file …`, `ls /usr/local/Caskroom/codex/0.155.1/bin/` |
| S10 | **`/usr/local/bin/codex` and the Caskroom `codex` carry only `com.apple.provenance`** — `xattr -p com.apple.quarantine` reports `No such xattr` on both. **The sibling `codex-code-mode-host` in the same cask `bin/` directory (S9) carries `com.apple.quarantine` = `0381;<timestamp>;;<event-uuid>`**, alongside `com.apple.provenance`; `ls -l@` shows both attributes on it and only `provenance` on `codex`. Since `codex` dispatches to that host binary, this is a concrete candidate cause for **U9** — see §4.7. The `codex` binary is signed `Developer ID Application: OpenAI OpCo, LLC (2DC432GLL2)` with hardened runtime (`flags=0x10000(runtime)`), timestamped 2026-09-18; `spctl -a -t exec -vv` returns `rejected (the code is valid but does not seem to be an app)`, which is the ordinary result for a CLI tool and not a quarantine verdict. Do not read this row as clearance to run anything. | `ls -l@ /usr/local/Caskroom/codex/0.155.1/bin/`, `xattr -p com.apple.quarantine /usr/local/Caskroom/codex/0.155.1/bin/codex-code-mode-host` (and the same on `codex` and `/usr/local/bin/codex`), `codesign -dv --verbose=2`, `spctl -a -t exec -vv` (2026-09-19 23:28) |
| S11 | `~/.codex/` **as observed 16:29** held `skills/` (dated 2026-03-21, holding one symlink `find-skills` → `../../.agents/skills/find-skills`) and `tmp/` (created 16:25 — runtime state, see the §2.3 preamble and §4.7). **By 23:28 the binary had also written**, all stamped 18:11–18:18: `state_5.sqlite` (241 KB, with a 1.9 MB `-wal`), `logs_2.sqlite` (217 KB), `memories_1.sqlite`, `queue_1.sqlite`, `goals_1.sqlite` — each with `-wal`/`-shm` siblings — plus `installation_id`, `shell_snapshots/` (one 138 222-byte `.sh` capture), `.sandbox_migration`, `.tmp/` (`plugins/`, `plugins.sha`, `plugins.sync.lock`, two `git-*` temp dirs) and a new `skills/.system/`. **Re-take this listing immediately before the Q8/Q9 diff rather than relying on this row.** The one part that holds at both times: **no `auth.json` anywhere under `~/.codex`**, i.e. the user is not signed in to Codex yet, so auth layout (a) in §4.3 cannot be tested until a sign-in has happened. | `ls -laR ~/.codex`, `find ~/.codex -name auth.json` |
| S12 | Symbols present in the 0.155.1 binary, consistent with PLAN §4.4: `thread/start`, `turn/start`, `turn/interrupt`, `turn/completed`, `model/list`, `account/read`, `account/rateLimits/read`, `account/login/start`, `account/login/complete`, `item/agentMessage/delta`, `developerInstructions`, `approvalPolicy`, `ephemeral`, `CODEX_HOME`. | `strings -a <codex> \| grep -F …` |
| S13 | `--ignore-user-config` exists with help text "Do not load `$CODEX_HOME/config.toml`; auth still uses `CODEX_HOME`", env var `IGNORE_USER_CONFIG`. The surrounding string table places it next to `codex exec` argument-validation messages. **This does not tell us whether `codex app-server` accepts it** — still the open question of §4.3. | `strings -a <codex> \| grep -F ignore-user-config` |
| S14 | Casing mismatch risk: the binary contains `ordinaryUsageAllowed` (camelCase, next to `rateLimits`, `rateLimitsByLimitId`, `rateLimitReset`, `credits`, `accountId`) and `disabled_plugin_ids` (snake_case, in thread-settings structs). PLAN §4.4 writes `ordinary_usage_allowed` and `disabledPluginIds`. The Rust string table mixes internal names with wire names, so **neither form is confirmed as the wire name** — the M0 Codex spike must capture the real JSON. | `strings -a <codex> \| grep -oE …` |
| S15 | Login-related field names present: `loginId`, `authUrl`, `chatgptDeviceCode`, `verificationUrl`, `chatgptAuthTokens`. Consistent with a device-code flow (URL + code, no localhost callback). | `strings -a <codex>` |
| S16 | Credential storage modes present: `AuthCredentialsStoreMode` = `file` / `keyring` / `auto`. Relevant to auth layout (b): if the store mode is `keyring`, an isolated `CODEX_HOME` may not fully isolate credentials. **Untested.** | `strings -a <codex>` |
| S17 | The `system`/`init` payload in `claude` 2.1.278 is constructed with these keys, in this order: `type`, `subtype`, `cwd`, `session_id`, `tools`, `mcp_servers`, `model`, `permissionMode`, `slash_commands`, *(`terminal_slash_commands`, conditional)*, `apiKeySource`, `betas`, `claude_code_version`, `output_style`, `agents`, `skills`, `plugins`, *(`plugin_errors`, `plugin_warnings`, `capabilities`, `mcp_server_errors` — all conditional)*, `analytics_disabled`, `product_feedback_disabled`, `uuid`, then optionally `memory_paths`, `scratchpad_path`, `worker_epoch`, `messaging_socket_path`, `fast_mode_state`, `fast_mode_disabled_reason`, `footer_indicator`, `effort`. Two consequences: the MCP key is **`mcp_servers`**, not `mcp` (so §3.4 is right and PLAN §2.2's `mcp` is shorthand), and the CLI version arrives under **`claude_code_version`**, not `version`. `tools`, `mcp_servers` and `plugins` are emitted unconditionally; `capabilities` is emitted only when non-empty (read from the constructor) — see §3.4. STATIC, not VERIFIED: this is the constructor, not an observed wire capture. **Confirmed on the wire 2026-09-19 with one exception** — §5.1 Q6 lists the 23 keys actually emitted under the §3.3 flag set; `betas` is **not** among them, so treat this row as an ordering guide rather than a presence guarantee. | `strings -a ~/.local/share/claude/versions/2.1.278 \| grep -F 'subtype:"init"'` |
| S18 | Codex approval and sandbox semantics, from the 0.155.1 binary: the help string `- \`--ask-for-approval never\` suppresses approval prompts.`; the enum `SandboxMode` = `read-only` / `workspace-write` / `danger-full-access`; and the diagnostic string "``approval_policy = "never"`` cannot be used because requirements do not allow ``sandbox_mode = "danger-full-access"``; Codex would fall back to **read-only permissions with approvals disabled**". So `approvalPolicy:"never"` suppresses prompting and `read-only` scopes what a tool may touch. **Neither empties the tool set** — see §4.2. | `strings -a <codex> \| grep -F ask-for-approval`, `... \| grep -E 'danger-full-access\|workspace-write'` |
| S19 | **Codex web search is ON by default in 0.155.1 and the PLAN §4.4 spelling for turning it off is deprecated.** Two literals, both present in the binary. (1) immediately after the literal `[features].web_search`: `Set \`web_search\` to \`"live"\`, \`"indexed"\`, \`"cached"\`, or \`"disabled"\` at the top level (or under a profile) in config.toml if you want to override it.` (2) the diagnostic fragment `\` is deprecated because web search is enabled by default.` The enum is confirmed separately: `WebSearchMode` = `disabled` / `cached` / `indexed` / `live`. Three consequences: the key is the **legacy `[features]` spelling**, the value is a **string enum, not a boolean**, and **web search is enabled unless overridden**. The binary also carries `unknown feature key in config: ` and `legacy feature toggle detected; prefer \`[features].`, i.e. unknown/deprecated keys are reported, **not demonstrably rejected** — so a config that sets the wrong key can fail open. See §4.2 and §5.2 Q6. | `strings -a /usr/local/Caskroom/codex/0.155.1/bin/codex \| grep -F '[features].web_search'` (returns literal 1) and `... \| grep -F 'is deprecated because web search is enabled by default.'` (returns literal 2); `... \| grep -F WebSearchMode` for the enum |
| S20 | **`system`/`api_retry` payload schema**, read from the 2.1.278 output-schema constructor: `{type:"system", subtype:"api_retry", attempt:int, max_retries:int, retry_delay_ms:int, error_status:int\|null, error:<enum>, no_response?:{waited_ms:int, retry_wait_ms:int}, uuid, session_id}`. `error_status` is null for connection errors that had no HTTP response; `no_response` is present only when the API sent no headers within the first-byte window. The `error` enum has exactly **13** values: `authentication_failed`, `oauth_org_not_allowed`, `account_on_hold`, `verification_required`, `billing_error`, `rate_limit`, `overloaded`, `invalid_request`, `model_not_found`, `server_error`, `unknown`, `max_output_tokens`, `cloud_credential_error`. **There is no reset-time field in this event** — see §3.11 and §4a L9. | `strings -a ~/.local/share/claude/versions/2.1.278 \| grep -F 'api_retry'` |
| S21 | The top-level output stream is a discriminated union of ~44 members, and its own description says: "Every conversational and informational message the CLI emits on its output stream, discriminated by type (and subtype for system/result messages). **Consumers should ignore types and subtypes they do not recognize: the set grows over time.**" It includes types this document does not parse (`tombstone`, `api_metrics`, `refusal_continuation`, …) besides the ones in §3.5. Separately, `stream_event.event` is documented as "One Anthropic Messages API streaming event (message_start, content_block_start, content_block_delta, content_block_stop, message_delta, message_stop)" — so **`message_stop` is an `event.type`, never a top-level line type**. | `strings -a ~/.local/share/claude/versions/2.1.278 \| grep -F 'Consumers should ignore types and subtypes'`, `... \| grep -F 'One Anthropic Messages API streaming event'` |

`strings` output was written to the session scratchpad, not to the repo.

### 2.4 UNVERIFIED — assumptions that look like facts but are not

Do not implement against an **OPEN** row without a spike. **RESOLVED** rows are kept, not deleted: the
history is how a future session sees what was once assumed and what settled it.

| # | Assumption | Where it appears | Status | Resolve in |
|---|---|---|---|---|
| U1 | The **shape of the interrupt receipt** for the `interrupt` control request. `interrupt_receipt_v1` is advertised in the `init` capabilities array (M11), but the receipt message itself had not been observed when this row was written. | PLAN §4.3 | **RESOLVED 2026-09-19** — §4a L6, recorded as M13. Implement against that capture. | — |
| U2 | Whether **`--ignore-user-config` applies to `codex app-server`** (it demonstrably exists for `exec`, S13). | PLAN §4.4 | OPEN | M0 spike |
| U3 | Whether **custom base instructions are accepted** by OpenAI's backend. A 2025 issue suggests they may be rejected; the mitigation is to use `developerInstructions` for identity/voice and keep Codex's base prompt. Whether `developerInstructions` itself is accepted unmodified is also untested. | PLAN §4.4 | OPEN | M0 spike |
| U4 | The exact JSON wire names of Codex thread/turn/account fields (S14). | PLAN §4.4 | OPEN | M0 spike |
| U5 | That the Claude model alias `haiku` is valid in 2.1.278 (S4). | PLAN §3.6 | **RESOLVED 2026-09-19** — §4a L2, recorded as M14: accepted, resolves to `claude-haiku-4-5-20251001`. `opus`/`fable` still unconfirmed. | — |
| U6 | Idle memory of a warm `claude` process (the setting "Keep engines warm" is specified to display a measured number). PLAN words it as RSS; Settings › AI shows the **physical footprint** — Activity Monitor's Memory column, `top`'s MEM — because the two differ both ways, measured on the dev Mac (M6a review, finding 12): a running `claude` (pid 1075, claude-code 2.1.284) 567 MiB resident against a 419 MiB footprint (`top` 421M); Finder 15–19 MiB resident against a 95 MiB footprint (`top` 95M), its pages compressed. The owner reads both figures (OWNER-CHECKS 170) and approves the PLAN wording (item 203). Since M6b `Tools/idle-sample.sh` prints the same footprint (`top`'s MEM) for Glint and every process under it, with idle CPU and the idle wake-ups in each sample (`IDLEW/2s` — until the M6b review's fix, 2026-10-20, that column was `top`'s lifetime count, millions for a Glint up a day); OWNER-CHECKS 252 runs it idle and warm, which with 170 closes this. | PLAN §4.3, §7 M3 | OPEN | M3 |
| U7 | Shape of the **`system`/`api_retry`** events for `rate_limit`, `authentication_failed` and `billing_error`. | PLAN §4.3 | **NARROWED 2026-09-19.** Field names and the full 13-value `error` enum are known statically (**S20**). Still open: a real wire capture, and whether a reset time ever arrives on this event (S20 says it carries no reset field). A separate top-level **`rate_limit_event`** heartbeat carrying `resetsAt` and utilisation **was** captured (§4a L9) — that is not the same event. | M0 spike (§5.1 Q5) |
| U8 | That `codex exec --json` is unsuitable as a streaming fallback because text arrives only at `item.completed`. Stated in PLAN §4.4 from docs, not measured here. | PLAN §4.4 | OPEN | M0 spike (cheap to confirm once the binary is runnable) |
| U9 | **Why executing `codex` raised a blocking security dialog.** **NARROWED 2026-09-20.** Cause for `codex` itself: Homebrew left `com.apple.quarantine` on it, so the first execution hit Gatekeeper — and several agents inspecting the binary in parallel made it fire repeatedly. The attribute was removed 2026-09-19 after the signature chain was verified (`Developer ID Application: OpenAI OpCo, LLC` → Apple Root CA); `--version`, `--help`, `login status` and `app-server generate-json-schema` have run cleanly since, and the user confirmed on 2026-09-20 that no dialog has appeared. The earlier "not quarantine, cause unidentified" reading was taken *after* the attribute was removed — an absent attribute was mistaken for proof it was never there. **Remaining:** the sibling `codex-code-mode-host` is still quarantined (S10) and `codex` dispatches to it; no run so far has taken that path, so a dialog during `app-server` or a code-mode feature points there. Do not clear that attribute without asking the user. | §4.7, §5.2 | NARROWED — `codex` cleared, sibling open | The user |
| U10 | Whether `--verbose` is **required** for the stream-json event set Glint parses. Every §2.2 measurement and both §4a runs carried the flag, so its absence has still never been observed, and `--help` describes it only as "Override verbose mode setting from config". | §3.3 | OPEN | M0 spike / M3 |
| U11 | Whether a Codex thread under layout (a) writes prompt or response text anywhere under the user's `~/.codex` — sessions, rollouts, history, logs, **and the sqlite stores and shell snapshots S11 found there**. `ephemeral:true` is documented to cover rollouts; Codex's own logging is not covered by it. Bears directly on hard rule 6. | §4.2, §4.3 | OPEN | M0 spike (§5.2 Q8/Q9) |
| U12 | That the **OpenAI terms of use are silent** on subscription-backed local clients. Carried from PLAN §2.1; the page has never been opened by a session writing these documents, and a negative claim cannot be carried second-hand. The whole ChatGPT engine rests on it. | §1.1 | OPEN | §1.3 check 6 |

### 2.5 Connectors (claude.ai account MCP), recorded 2026-09-19

M11 measured "we turned MCP off", not "there is nothing to turn off". Connectors are what there is to turn
off. Each claim here carries its own marker, because they were established in different ways.

| Claim | Marker |
|---|---|
| `claude mcp list` on the dev machine printed **four live connectors with scope `claude.ai config`**. So account-level connectors are reachable from the CLI on this machine. | **VERIFIED 2026-09-19**, `claude mcp list` |
| `--safe-mode` and `--strict-mcp-config` each suppress connectors **independently**. This is precisely why the M11 run saw `mcp_servers=[]`. | **VERIFIED 2026-09-19** (M11, and §4a L5 on both models) |
| Anthropic documents that connectors added in claude.ai "are automatically available in Claude Code" when signed in with a claude.ai account. | **UNVERIFIED** — the quotation is carried from an earlier revision with **no URL and no read date**. §0 requires a DOC claim to carry both. Re-source it from the provider documentation, or delete it; do not promote it on the strength of the `claude mcp list` result, which is a different claim. |
| Connectors load only under a claude.ai subscription login carrying the MCP-connectors permission, and vanish silently under `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `apiKeyHelper`, `ANTHROPIC_PROFILE`, Bedrock/Vertex or a `setup-token` OAuth token. | **UNVERIFIED** — no command and no source is recorded for any of these conditions. It is nevertheless a further reason the spawn environment (§3.2) strips only the two API-key variables. |
| The undocumented `claudeai-proxy` transport, passed explicitly via `--mcp-config`, survives `--strict-mcp-config`. It would be the known-better way to scope a future capability-bearing profile to a single connector. | **UNVERIFIED** — no command and no source recorded. **Forbidden in v1 independently of whether it is true**: PLAN §3.9 rules out designing or building anything that reads a connector's `url` or `id`, so *obtaining a connector id is itself the forbidden act, not a prerequisite to be satisfied*; and hard rule 2 permits MCP only in a profile that has passed its own threat-model review and shipped in a named milestone (v1.1/M8 at the earliest — moved from v2.0 on 2026-09-23). Removing the two technical blockers — the transport being undocumented, and getting an id — does **not** unblock this. Recorded so nobody rediscovers it in six months and assumes it was overlooked. |

---

## 3. Claude engine recipe (PLAN §4.3)

Implementation target: `Packages/GlintEngines/ClaudeCodeEngine`, behind the `Engine` protocol (PLAN §4.2).
Only text in, text out. **No tools, ever.**

### 3.1 Binary discovery

GUI applications do not inherit the shell `PATH`, so discovery is explicit and ordered:

1. `~/.local/bin/claude`
2. `/opt/homebrew/bin/claude`
3. `/usr/local/bin/claude`
4. `/bin/zsh -lic 'command -v claude'` with a **10 s timeout**

The user's own interactive sessions update `~/.local/bin/claude` at any time, so the resolved path and the
version are re-read and logged on every spawn.

### 3.2 Environment handling

- The **login-shell environment is captured once** and reused for every spawn and for `claude auth status`.
  This is what keeps `CLAUDE_CONFIG_DIR`, proxies and custom CA settings working for users who need them.
  - *Once* means once it has answered. A capture that fails (no answer within 10 s, a shell that cannot
    start, no `PATH` after the marker) answers with a fallback: the starting environment with
    `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` on `PATH`. Only the run's first capture is
    waited for. After a failure the fallback answers at once, and the first call 60 s or more later asks
    the shell again in the background, so a later call gets its answer. Keeping a failure for the whole
    app run cost a `claude` installed through nvm, volta or bun its discovery, and every spawn its
    `CLAUDE_CONFIG_DIR`, until Glint restarted; waiting on every retry cost a profile that is always slow
    10 s on the first turn after each wake.
  - §3.1 step 4 is answered from this capture: the engines search its `PATH` rather than run
    `command -v`. While only the fallback is in hand, a CLI that is not on the fallback `PATH` is reported
    as "your login shell didn't answer" (or couldn't start), not as not installed.
  - Callers that arrive while a capture is running share it, so the status check and the warm spawn at
    launch start one shell. A caller that gives up is answered with the fallback at once; the capture runs
    on for the others, and the cancellation is not recorded as a failure.
  - The output is parsed entry by entry, as the spike does. A byte that is not UTF-8 costs only its own
    entry, and only names matching `^[A-Za-z_][A-Za-z0-9_]*$` are kept.
  - A shell that times out is killed with its whole process group, so a job its profile started dies with it.
    The job is in that group because `zsh -i` with no terminal — Glint is started by launchd — cannot turn
    job control on, even for a profile that asks (measured 2026-10-04).
  - **Captured again when the user asks** (M6a): a setup card's `Check again` calls
    `Engine.refreshEnvironment()`, which is `LoginShell.recapture()` — exactly one shell per call, a
    capture already under way joined rather than doubled. So a CLI installed through npm, nvm, volta or bun
    since launch is found without a relaunch. The environment it replaces stays in use **until the new one
    answers**: callers in between are not made to wait on the shell, and a re-capture that fails leaves the
    last good environment rather than the fallback (`LoginShellRecaptureTests`).
- **`installation()` never runs the provider's binary** (M6a). It is `CLILocator.locate` alone — the known
  paths of §3.1, then this capture's `PATH` — and answers found, not found, or unknown when the login shell
  has not answered. Choose your AI's tiles and the card of the engine the user is not using show only this,
  so showing them starts no provider process: not `claude auth status`, and above all not `codex
  app-server`, which a ChatGPT status check would start (§4.1;
  `SettingsSeamTests.installationNeverSpawnsTheProvider`). The one process it can start is the login shell
  itself: when the last capture failed, a lookup past `retryAfter` (a minute) asks the shell again — the
  user's whole profile, the one that just failed — so the tiles look at an installation that came back
  unknown once per appearance, never every 2 s (§3.9, review finding 11, second round).
- **Added:** `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`. Two reasons: it removes the ~10 s
  `post_turn_summary` delay before `result` (M3), and it stops the auto-updater from changing the binary
  underneath a running app.
- **Removed:** `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN`. Subscription billing is the product promise;
  an explicit API-key engine can come later as its own engine.
- **Removed too (M8, the act-mode threat-model review's S2 note on T5):** `DEBUG` and every
  `CLAUDE_CODE_DEBUG_*` (the same as `--debug`: a log file on disk, which on 2.1.278 can carry connector ids
  and urls), every `OTEL_LOG_*` (request bodies, tool inputs and outputs, exported or written to a folder)
  and `CLAUDE_CODE_PLUGIN_DIRS` (plugins, as `--plugin-dir` loads them); and **pinned**
  `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`, since `0` forces the CLI's own memory on (DOC, code.claude.com/docs/en/
  env-vars, read 2026-10-23 by the review), and since lane A (2026-11-27, §4.12) `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1`,
  prompt history's second switch beside `--no-session-persistence`. Everything else of the shell is still inherited
  on purpose (`ClaudeRecipe.environment`, `ReadModeEnvironmentTests`). The act recipe removes and pins more (§3.12).
- `cwd` is `<AppSupport>/claude-cwd/`, kept **empty**, so no `CLAUDE.md`, `.claude/` or `.mcp.json`
  can ever be picked up from a real project directory.
- We never read keychain items or tokens.

### 3.3 Spawn command

One long-lived process at app start; re-spawn on exit with exponential backoff.

```
claude -p --safe-mode --input-format stream-json --output-format stream-json --verbose --include-partial-messages \
       --model <alias> --effort low --tools "" --disallowedTools "mcp__*" [<learned built-in tool> …] \
       --permission-prompts none --setting-sources "" --strict-mcp-config \
       --no-session-persistence \
       --settings '{"disableAllHooks":true,"enabledPlugins":{"cc-plugin-agents-md@builtin":false,"cc-plugin-plugin-authoring@builtin":false,"cc-plugin-privacy@builtin":false}}' \
       --fallback-model <next cheaper alias> --system-prompt-file <AppSupport>/prompts/system.md

cwd = <AppSupport>/claude-cwd/          # empty, app-owned
env = captured login-shell env
      + CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1, CLAUDE_CODE_DISABLE_AUTO_MEMORY=1, CLAUDE_CODE_SKIP_PROMPT_HISTORY=1
      - ANTHROPIC_API_KEY, ANTHROPIC_AUTH_TOKEN, DEBUG, CLAUDE_CODE_DEBUG_*, OTEL_LOG_*, CLAUDE_CODE_PLUGIN_DIRS

# Since lane A (2026-11-27, §4.12): the learned tools after mcp__*, disableAllHooks and the prompt-history
# switch; --effort, --fallback-model and --include-partial-messages left out for a version that refused one
# at start-up.
```

A `Request` naming the act profile never reaches this recipe: every Read-mode engine refuses it before
anything is spawned or written — in `start`, and in `prepare(for:)`, which would otherwise tear the warm process
down and spawn this recipe for it (`ReadModeProfileGuard`, `ActProfileGuardTests`) — and G1 fails every `init`
for it. The act profile has its own recipe, §3.12.

**Immediately after spawn, before the first real turn**, the engine sends two fixed messages, in this order
(as implemented in M3, 2026-10-04):

```json
{"type":"user","message":{"role":"user","content":"/clear"}}
{"type":"user","message":{"role":"user","content":"/config thinking=false"}}
```

**`/clear` is the pre-flight.** It is the one command measured to be answered by the CLI itself — an `init`
and a `local_command` result, 13 ms, no model turn (§4a L7, §5.1 Q11) — so, **where the CLI answers it with
an `init`**, that `init` is checked against §3.4 **before any user text is written**, at no cost
(ARCHITECTURE §3.5). L7 measured that answer **mid-session**; as the **first message on a fresh process** it was
**UNVERIFIED** on 2.1.278 (§5.1 Q10) and is **measured on 2.1.323** (§4f: `conversation_reset`,
`system/background_tasks_changed`, the `init`, the local `result` — its `duration_ms` 16 on this recipe and 32 on
the act recipe — from `/clear`-only spawns). If no `init` comes, Claude answers stop in the changed words
(`ReadModeStop.noInit`; `engines.claude`: "the pre-flight /clear produced no passing init") before anything of the
user's is written, and every later turn is refused until a respawn's `init` passes — the 2026-11-29 fix round's
READ-2b, which replaced the fallback to ARCHITECTURE §3.5 steps 3–5 that wrote the user's text and held the turn's
output until its own `init` passed. Nothing of the user's is written while the pre-flight is still waiting for its answer:
a turn begun meanwhile waits its turn on the engine's chain (§3.6). If `/clear` is refused, or answered by the
model, the CLI no longer runs this recipe: `.cliChanged` (`.protocolDrift` before 2026-11-17; `ReadModeStop`, §3.11),
nothing sent — and since lane A the version is marked, so a later spawn on it is ended at its pre-flight `init`
(§4.12, CR-6). Unanswered within 10 s:
`.processDied`, and the process is ended so a late answer cannot land in the user's turn; a process that **died**
there before any `init` is judged by which of Glint's flags its stderr named (§4.12, CR-12).

**`/config thinking=false`** follows — since lane A only on a conversation whose `init` has passed (§4.12, CR-5):
where the pre-flight brings none, it is not sent. PLAN §3.6 makes it part of the shipped recipe ("sent once per
session"). It is the second of the engine's two fixed slash commands (§3.6, §1.4 rule 4) and is never built
from user text. Its answer on 2.1.323 is **measured local** (`local_command`, the Claude Code watch, signed out,
2026-11-17, §3.13); signed in, and its cost and effect on latency, are **UNVERIFIED** — see §4a L3 — so the engine
treats it defensively, reading each `result` (`local_command`, `num_turns`, `duration_api_ms`):

| Answer | What the engine does for the rest of the app run, and for that CLI version |
|---|---|
| Local (`local_command`, or no model turn) | Re-sends it after every `/clear`. Whether a setting survives `/clear` (§4a L9: a new conversation id) is unmeasured; re-sending a no-op is cheap, omitting a needed one silently reinstates thinking. |
| Refused (a local error) | Never sends it again. |
| Reached the model (`num_turns > 0` or `duration_api_ms > 0`, no `local_command`) | Never sends it again — a setting is not worth a model turn on every spawn and wake (G4). One turn is spent finding out; its text is never forwarded, and a `/clear` follows at once, so the exchange is not in the conversation the user's turn runs in (G7). A `/clear` that is not confirmed there costs the process. |
| Unanswered in 3 s | Never sends it again this run, **and replaces the process**, so a late answer cannot be taken for whatever is asked next. Kept for the CLI version only if the model had begun answering it — a `message_start`, or a real assistant message, before the timeout: a model turn slower than the bound. A timeout with nothing from the model, or a process that died while it waited, says nothing certain about the CLI (on a loaded machine a local answer can be late), so it is not kept and the next launch tries again. |
| Abandoned — Glint ended the process while it waited (`shutdown()`, a failed `init`) | Nothing: no answer was given, so nothing is concluded, the setting stays as it was, and nothing is respawned for it. Read as "unanswered", a sleep during the pre-flight turned thinking off for the app run and spawned a process after `shutdown()` had returned (fixed 2026-10-04). |

**The verdict is kept per CLI version** — a first try's local answer, refusal or model turn, one the model
had begun when the timeout came included; a plain timeout or a crash decides nothing (above). The engine
records it through `ThinkingVerdictStore`, keyed by the `claude_code_version` of the `init` it has seen once
the answer is in: the pre-flight's, or the answer's own.
**Adopting** a kept verdict needs the version *before* the try, so it rests on the pre-flight's `/clear`
bringing an `init` on a fresh process (§5.1 Q10; measured on 2.1.323, §4f). Where it does, a version already
decided is adopted on the next launch, and one decided "not worth sending" is not sent at all; where it does not,
the spawn stops before the setting is ever sent (READ-2b, above). Only the first try is recorded: a later one that times out
drops the setting for that run, not for every launch. A verdict is a preference about a CLI, never a prompt
or a result (PLAN §4.10), so the App may keep it in `UserDefaults`; an engine built without a store gets an
in-memory one and tries once per app run. `EngineRegistry` passes `UserDefaultsThinkingVerdictStore`
(keys `engines.claude.thinkingVerdict.<version>`). So where Q10 holds, until §4a L3 is measured the cost is
**at most one model turn per CLI version**; where it does not, none, since nothing is sent (READ-2b).

The live run that settles which row applies is in `docs/OWNER-CHECKS.md`; the `engines.claude` log says which
happened. (The Inspector shows Accessibility read traces only; nothing from the engine reaches it yet.)

Why each flag is there — one line each:

| Flag | Reason |
|---|---|
| `-p` | Non-interactive print mode; the prerequisite for stream-json I/O. |
| `--safe-mode` | Disables CLAUDE.md, skills, plugins, hooks, MCP servers and every other customization while auth still works normally (M11, S6) — the single strongest config-injection defence. **Not the built-in plugins on 2.1.323** (§4f): its `--help` now says installed plugins are off and "built-in tools and plugins … work normally"; `--settings` below turns those off. |
| `--input-format stream-json` | Lets one process serve many turns: messages are written to stdin as they happen instead of one prompt per process. |
| `--output-format stream-json` | Machine-readable event stream; the only format that gives us deltas and a structured `result`. |
| `--verbose` | Present in the PLAN §4.3 recipe and in every measurement in §2.2. `--help` says only "Override verbose mode setting from config"; **UNVERIFIED (U10)** whether stream-json events are suppressed without it — do not drop the flag until a spike shows the event stream is unchanged. |
| `--include-partial-messages` | Emits `stream_event` deltas, i.e. token-by-token streaming; without it the UI cannot show text before the turn ends. |
| `--model <alias>` | Pins the model. Default **Sonnet 5** — measured fastest and no worse in output than Haiku (§4a L1/L2); **there is no size-keyed fast/balanced/best tier on this recipe** (PLAN §3.6). Opus stays available as an explicit per-action override. |
| `--effort low` | The measured latency figures (M2) are at this effort; it is the default tier's setting. **From M10a the user chooses it per engine** (the model & effort list: Low — the default, still `low` — Medium, High; `xhigh` and `max` are not offered, and a stored value that is not one of the three reads as Low, `EngineChoice.effort`). The warm process is spawned with the remembered effort (`Engine.preferEffort`, `warm(model:effort:system:)`), so a first turn carrying it runs there with no cold respawn; another effort applies from the **next conversation** — the first turn that carries it respawns on the chain before anything of it is sent, and a follow-up, which carries no effort, never does (`EffortTests`, `EffortProcessTests`). Higher levels spend more of the plan (OWNER-CHECKS 603). Acts are untouched: `ActRecipe` keeps Sonnet at low effort. |
| `--tools ""` | Hard rule 2: no tools, ever. This is the **only** flag in the spawn line that empties the **built-in** tool set — 2.1.278's own `--help` says "Specify the list of available tools **from the built-in set**. Use `""` to disable all tools" (STATIC, `claude --help`, 2026-09-19). **That it does not cover MCP tools is UNVERIFIED.** An earlier revision of this row quoted "The flag doesn't affect MCP tools; to deny those too, use `--disallowedTools \"mcp__*\"`" and "`\"\"` removes `EndConversation` only when no MCP tools remain" as "the CLI reference … (verified 2026-09-19)". **Neither sentence is in 2.1.278's `--help` or anywhere in its `strings` dump** (checked 2026-09-19: zero hits for both), so the source is an online provider document that this file never named — and "(verified …)" on an unnamed source is not one of §0's five markers. The claim is therefore downgraded, not deleted: it is plausible and it is what the `--disallowedTools` row below assumes. **§5.1 Q10 is the measurement that settles it.** Never describe `--tools ""` as the boundary that keeps MCP tools out. `--safe-mode` is **not** a second layer here — it removes customizations but its own help text says "Auth, model selection, **built-in tools**, and permissions work normally" (S6), and M11 and §4a L5 both observed `tools=[]` with `--tools ""` already present, so no measurement attributes an empty tool list to safe-mode. The second line of defence is the `init.tools == []` assertion (§3.4), not `--safe-mode`. |
| `--setting-sources ""` | Loads no user, project or local settings files. |
| `--settings '{"disableAllHooks":true,"enabledPlugins":{…}}'` | **Claude Code 2.1.323 loads three built-in plugins** (`cc-plugin-agents-md@builtin`, `cc-plugin-privacy@builtin`, `cc-plugin-plugin-authoring@builtin`) **under `--safe-mode` and `--setting-sources ""`**, and lists them in `init.plugins` (§4f); its `--help` says safe mode leaves "built-in tools and plugins" working. This flag, carrying `enabledPlugins` — and since lane A `disableAllHooks`, hooks' second switch beside `--safe-mode`, as the act recipe has it (§4.12, CR-17) — each built-in set to `false`, is what turns them off — measured: the recipe's `init` then lists `plugins: []`. Inline JSON, one argv element (`ClaudeBuiltInPlugins.settingsArgument`): the measured three, plus every built-in learned since (§3.4), each key a `<name>@builtin` word that passed `ClaudeBuiltInPlugins.isBuiltInSource`. It loads no file of the user's, so `--setting-sources ""` still holds. |
| `--strict-mcp-config` | Ignores every MCP configuration that did not come from `--mcp-config` (we pass none). **Also suppresses claude.ai account connectors**, as does `--safe-mode` independently (VERIFIED 2026-09-19 — see **§2.5**). Together these, not `--tools ""`, are what keeps MCP tools out of a Read-mode session. |
| `--disallowedTools "mcp__*"` | Intended to close the gap `--tools ""` is believed to leave: deny rules beat everything, so even if an MCP server were somehow loaded, its tools cannot be called. It costs nothing today. Whether it is load-bearing or cargo depends on §5.1 Q10; keep it either way, and do not let its presence be read as evidence that the gap exists. Since lane A it also carries, each its own argv element, every built-in tool a pre-flight `init` listed despite `--tools ""` (§4.12, CR-1). |
| `--permission-prompts none` | If a tool ever does leak in, anything that would prompt is auto-denied instead of hanging a headless session that has no one to answer it. Turns a possible deadlock into a clean refusal. |
| `--no-session-persistence` | Sessions are never written to disk — hard rule 6. |
| `--fallback-model <next cheaper alias>` | Keeps a rewrite working when the primary model is overloaded or unavailable, instead of surfacing an error to someone mid-sentence. |
| `--system-prompt-file <path>` | Replaces the default system prompt with ours (identity, output contract, safety stance, voice) — see PLAN §4.5. **STATIC/S2: undocumented in `--help`; verify acceptance on every CLI version bump.** |

Not used, and why:

| Flag | Why not |
|---|---|
| `--bare` | Subscription login is not supported under it — API key only (M10; still so on 2.1.323, §4f). It would drop the built-in plugins, but it is not an option. No environment variable turns them off either (§4f); `enabledPlugins` does. |
| `--disable-slash-commands` | Breaks the `/clear` reset (M5). Hard rule 3. |

### 3.4 Runtime invariants

On **every** `system/init` event — first spawn, every respawn, and before the first request after a wake:

```
assert init.tools        == []
assert init.mcp_servers  == []
assert init.plugins      == []
```

If any assertion fails the engine **refuses to send** and the UI shows "Claude engine needs attention" — since lane
A on the version that last completed a turn; on another, the changed words (§4.12).
This is not a warning path; it is a refusal path. **An `init` that does not decode at all** is refused the same
way — the process goes, every later turn is refused until a respawn's passes — but since 2026-11-17 in the words of
a Claude Code that changed, `.cliChanged`, not of a safety failure (§3.11, `ReadModeStop`).

**So does any line of act mode's, in Read mode (M8).** The parser types `can_use_tool`, `elicitation`,
`control_cancel_request` and a `user` line's `tool_result` for the act session (§3.12). Read mode's recipe has no
tool, no server and no permission host, so a CLI that sends one has left it: the turn ends `.invariantFailed`
(a `tool_result`, since lane A, `.toolInAnswer` and a pause, §4.12), nothing of it reaches the consumer, nothing is
answered, and the process goes — as for an `init` reporting a tool. An inbound control subtype nobody types (`hook_callback`, `mcp_message`, sampling) is refused the same
way; before M8 it ended the turn as drift and kept the process. A `user` line with no tool result — the CLI's
own `[Request interrupted by user]` — is not refused (`ReadModeActLineTests`).

A key that is **absent** from `init` fails the assertion. `tools`, `mcp_servers` and `plugins` are decoded as
**required** fields; a missing one is treated exactly like a non-empty one — the engine refuses to send. Do
not model them as optionals defaulting to `[]`: the init payload demonstrably omits keys it has nothing to
say about (S17), so an optional-with-default would pass the assertion on a CLI version that simply stopped
emitting the key. That is a fail-open on a hard rule. Only `capabilities` is optional (2.1.278 emits it
conditionally, S17); an absent `capabilities` means no advertised capabilities, not an error. An `init` that
does not decode at all is the "protocol shape we do not recognise" error class in §3.11 and is likewise a
refusal, not a warning.

The key names above are from the 2.1.278 payload constructor (S17) — in particular the MCP key is
`mcp_servers`, not the `mcp` shorthand PLAN §2.2 uses. **They are now confirmed on the wire**: §5.1 Q6
records all 23 keys of the 29 captured `init` events, with `tools`/`mcp_servers`/`plugins` present and empty
on every one. Implement against that capture, not against S17 — S17's `betas` does not appear on the wire,
which is the reminder that a constructor listing is not a presence guarantee.

**`plugins` on 2.1.323, and the one respawn (2026-11-16, §4f).** 2.1.278 declared `plugins` an array of strings
and never filled it; 2.1.323 sends **objects** `{name, path, source}` and lists its **built-in** plugins there even
under `--safe-mode` and `--setting-sources ""`. The assertion is unchanged — any entry, of either shape, fails it
(`InitPlugin`, `StreamJSONParser.pluginEntries`; an entry neither a string nor an object is, since lane A, counted
as one that is not a built-in, §4.12 CR-3) — and the recipe now complies: every spawn's `--settings` turns off the three
measured built-ins and every one learned since (§3.3). **Learning is narrow and fails closed:**

- *Since lane A (2026-11-27) the learn is §4.12's: one report learns built-in plugins **and** leftover built-in
  tools, in one respawn, even beside a server or a plugin that is not a built-in; a name the switch does not remove
  is marked unremovable per version. The bullets below are the 2026-11-16 rule it widened.*
- Only the **pre-flight** `/clear`'s `init` of a spawn that may still respawn is learned from. When G1 fails on it
  **only** because of plugins — `tools` and `mcp_servers` as the profile declares — and **every** listed plugin is
  a built-in (`path` exactly `"builtin"`, `source` `<name>@builtin` where `<name>` is hyphen-joined runs of
  lowercase ASCII letters and digits, at most 64: `ClaudeBuiltInPlugins.isBuiltInSource`), and the `init` names its
  `claude_code_version`, the process is ended at that `init` — it was sent `/clear` and nothing else — the sources
  are remembered for that version, and the spawn is tried **once** more with them off. A turn waiting on the chain
  is kept for that respawn and written only once its `init` passes (`BuiltInPluginRespawnTests`).
- The respawn's `init` must list none, or it is refused for good with the usual "needs attention" error. A spawn
  respawns for built-ins **at most once** (`mayLearn`); a `shutdown()` meanwhile spawns nothing (the stop epoch).
- A plugin that is **not** a built-in — the 2.1.278 string shape, an installed plugin, a source that fails the
  check — is **never learned**: refused at once when nothing learnable is beside it; beside built-ins, since lane A,
  the built-ins are learned in the one respawn and that respawn refuses it (§4.12). So is an `init` that also lists a tool or
  a server, any `init` other than the pre-flight's (a turn's own), and one with no
  version.
- **Where it is kept.** `BuiltInPluginStore`: in memory by default; the App passes one
  `UserDefaultsBuiltInPluginStore` (key `engines.claude.builtInPlugins`, `[CLI version: [source]]`) to both this
  engine and the act session, as the thinking verdict is kept (§3.3). A spawn does not know its CLI's version
  until its `init` names it, so it turns off every source learned on any version; one the running CLI lacks is a
  key it does not look up (unmeasured, §4f). Every value read back passes the same check, and a
  source only ever goes inside the one JSON argument as a key set to `false` — never an argv element of its own.

Additionally:

- **Feature-detect using the `capabilities` array** from `init` (`interrupt_receipt_v1`,
  `interrupt_cancel_queued_v1`, `msg_lifecycle_v1`), never by comparing version strings.
- **Log the CLI version** on every spawn. The user's own sessions can update the binary at any time.
- Settings › AI has a **"Run self-test"** action: one tiny turn plus the invariants, for use after any CLI
  update (`EngineSelfTest`). Before the clock starts it warms the engine and then readies it for the very
  request it times (`Engine.prepare(for:)`): after a turn in an app with prompt hints (Slack, Mail) the
  process still has that app's system prompt, and the change back — a `/clear` and the thinking setting,
  both local (§3.3) — happens there, untimed, so the timed turn is the request and nothing else. A
  self-test asked for while another turn is live gets `.busy` and resets nothing: it ends its session only
  when its own turn ran. Its request carries Glint's default system prompt — no voice, no app hints —
  whatever the warm process was readied with (`Engine.preferSystemPrompt`, M5), so a voice cannot bend
  the word it checks.
- **G8 is checked on the text part of a message (M5).** A turn may carry a screenshot beside its text
  (`Request.images`, `FollowUp.images`; PLAN §3.11); the image is input, not a tool, and no profile
  changes. The leading-`/` refusal reads `user`, the envelope `PromptBuilder` builds, never an image.
- **A screenshot travels with its turn (M5).** Claude sends it as an image block in front of the text, Codex as
  a base64 data URL in `turn/start`'s input (§4b I3) — inline, from memory, never a file. Two refusals, each
  before anything of the turn is written:
  - **More than one screenshot** in a turn is refused in `begin`, before the turn is queued and before G12,
    as `.invariantFailed` — a Glint bug like G8, since the popover keeps one capture — on Claude, Codex and
    `FakeEngine` alike (`ImageInputGuard.maxImagesPerTurn`). One is what Codex's echo of a turn was checked to
    fit the inbound line cap with; two at `ImageLimits.maxEncodedBytes` would not (§4b I7).
  - **A model that cannot read one**, on Codex: when `model/list` lists the thread's model without `image` in
    its `inputModalities`, the turn is refused `.imagesUnsupported` in `writeTurn` — after `thread/start`,
    which carries Glint's system prompt and nothing of the user's, and before `turn/start`. A model the list
    does not name (the list unread, or a model it leaves out) is **not** refused: Codex reports a screenshot
    it cannot use as an error, while a refusal here would hold back one it could (§4b I6). Claude's aliases
    all read images (§4b I9), so Claude refuses none. `FakeEngine` can be scripted to refuse as such a model
    (`refusesImages`).

  Neither refusal changes the session: a turn without the screenshot, or with one, runs after it.
  G8 still reads the text of a screenshot turn. Tests: `ImageInputTests`
  (`moreThanOneImageIsRefusedBeforeAnythingIsWritten`, `modelWithoutImageRefusesBeforeWrite`,
  `aModelTheListDoesNotNameTakesTheImage`, `g8StillReadsTheTextOfAScreenshotTurn`).

### 3.5 Message and event shapes

Send (one JSON object per line on stdin):

```json
{"type":"user","message":{"role":"user","content":"…"}}
```

The `content` is built by `PromptBuilder` (PLAN §4.5) and **always begins with a fixed instruction line**, so
a selection or a user prompt starting with `/` can never be read as a CLI command (M12, hard rule 4). Golden
tests cover `/clear` and `/model opus` as user input.

Parse (one JSON object per line on stdout):

| Top-level `type` | What we take from it |
|---|---|
| `system` / `init` | session id, model, CLI version (`claude_code_version`), `capabilities` array, and the three invariant arrays (§3.4). |
| `stream_event` | The envelope for every streaming event. `event.type == "content_block_delta"` with `event.delta.type == "text_delta"` → `event.delta.text` appended to the result view. `event.type == "message_stop"` → end of the assistant message. |
| `result` | `is_error`; `result` text — **may be missing after an interrupt, tolerate it** (M13); `usage` (source of the token-overhead figure M7). |
| `system` / `api_retry` | `error` ∈ a **13-value enum** — see **S20** for the full list and the full payload schema — → drives the one-line error + one action, and the "Use ChatGPT instead" offer (PLAN §3.6). Field names are STATIC (S20); no wire capture yet (**U7**). |
| `rate_limit_event` | `rate_limit_info`: `status`, `rateLimitType`, `resetsAt` (epoch seconds), and `unifiedWindows.{five_hour,seven_day}.{utilization,resetsAt}`. **Captured 2026-09-19** (§4a L9). This, not `api_retry`, is where a reset time and a usage percentage come from — the source for §3.11's `resetAt` and for the Settings usage meter (PLAN §3.6). |
| `conversation_reset` | `new_conversation_id`. Emitted by `/clear` (§3.6). Confirms the reset happened and gives the id the next turn runs under. **Captured 2026-09-19** (§4a L7/L9). |
| `control_response` | Receipt for a `control_request` we sent; see §3.7. |
| `control_request` (inbound) | M8: `can_use_tool` (request id, `tool_name`, `tool_use_id`, `mcp_server {name, source}`, `input`, the key set and the reason fields — never `display_name`, `title`, `description` or `permission_suggestions`) and `elicitation` (id, server, mode — never its message, schema or url). Any other subtype is drift. Read mode refuses all of them (§3.4); the act session answers the two (§3.12). |
| `control_cancel_request` | M8: the CLI withdrawing a request; shape from the SDK source, never captured. |
| `user` | M8: the `tool_result` blocks (id, `is_error`, text); a note of the CLI's own carries none. |
| `system` / `status` | M8: `permissionMode`, which the act invariant asserts. Read mode ignores it. |

**There is no top-level `message_stop` line.** `message_stop` is one of the Anthropic Messages API streaming
event types that appear as `event.type` inside a `stream_event` envelope, alongside `message_start`,
`content_block_start`, `content_block_delta`, `content_block_stop` and `message_delta` (S21). A parser with a
top-level `case "message_stop"` gets a branch that never fires and therefore no end-of-assistant-message
signal until `result`.

The table above is the subset Glint consumes, **not** the whole union. 2.1.278's own schema description says
consumers "should ignore types and subtypes they do not recognize: the set grows over time" (S21) — the
document's forward-compatibility requirement is the CLI's own instruction, not our caution.

Parser requirements (fixture-tested in M3): partial lines, unknown top-level types **and unknown enum
values** ignored forward-compatibly (an `api_retry` with an `error` the parser does not know, including
`unknown` itself, must not fail the turn), `api_retry`, missing `result`, mid-stream process death, slow
consumers.

### 3.6 Session reset

- Send `/clear` **as a user message** to reset the conversation (M4; also verified under `--safe-mode`, M11).
- One process serves all popover sessions. Follow-ups (the `Tab` key in the popover) stay in the same
  conversation until `/clear`.
- A **model or voice change requires `/clear`**: the system prompt is snapshotted per conversation
  (`--system-prompt-snapshot` defaults to `on`, S5), so a new system prompt has no effect until the
  conversation ends.
- `/clear` and `/config thinking=false` (§3.3, §4a L3) are the **only two** messages that deliberately start
  with `/`. Both are emitted by the engine from a fixed literal and are never built from, or concatenated
  with, user text (§1.4 rule 4).
- `/clear` emits a top-level `conversation_reset` carrying `new_conversation_id`, then a fresh `init` and a
  `result/success` — 13 ms end to end on Sonnet (§4a L7). Re-run the §3.4 invariants on that `init` like any
  other.

**One at a time (`ClaudeCodeEngine`, 2026-10-04).** The CLI answers stdin in order and queues a `/clear` behind
a live turn, so anything written while a command waits for its answer is read as that answer. The engine
therefore runs **everything that changes the process or its conversation on one chain, in the order asked**:
a warm spawn and its pre-flight, a settings respawn, a system-prompt change, a reset, and the write of a
turn's message. A turn begun while anything is queued waits its turn — it is never written into an unanswered
`/clear` or `/config` — and two spawns can never overlap. The M3 review found both happening: a turn sent
during `warm()`'s pre-flight lost its answer to the `/config` behind it, and a `warm()` and a turn together
spawned two processes, one orphaned past `shutdown()`.

- A reset (`endSession()`) takes the turn live **when it is called**: a written one ends first (§3.7), and one
  not yet written ends at once, so nothing of it is ever sent. A turn begun after it is queued behind it. Two
  resets with nothing asked between them are one.
- **The two orders a reset meets (M5, lane E), on the real host against `fake-claude.sh --protocol`:** after a
  finished turn, `endSession()` **always** writes `/clear` (and the thinking setting) — and a turn that then
  asks for another model is a respawn that waits behind that reset, so the old process reads the turn, then
  `/clear`, then ends (`respawnFollowsTheResetAfterAFinishedTurn`: a turn streaming for 600 ms against a 200 ms
  receipt timeout, consumed to `.done`, then a turn on Opus — never `.busy`). Under a turn still live — the
  popover dismissed mid-answer — it waits `receiptTimeout` for the turn's own end, then interrupts it, and
  writes `/clear` only after the interrupt (`endSessionDuringALiveTurnInterruptsAfterReceiptTimeout`). Lane C's
  background answers end their session only after `.done`, which is the first order.
- **Every written turn's end is logged once** (`notice`, counts only), on both engines: `turn {n} on pid {pid}
  ended {done | an error (kind)}: {t} ms after it was written; first delta after {t} ms` — the first-delta time
  only when text came, and on Codex `{t} ms after turn/interrupt was sent` after an interrupt and the census of what
  the process said. Claude's line arrived in M5's stage 3 (`ClaudeCodeEngine.logEnd`,
  `aWrittenTurnsEndIsLoggedWithItsFirstDeltaTime`); "written" is the hand-over to the stdin writer, and a delta
  held for the `init` check counts from when it arrived.
- **Every confirmed reset is logged once** (`notice`, counts only), so the owner's log read can see the reset
  land after the turn it follows (OWNER-CHECKS items 94, 95 and 98). On Claude, `endSession()`'s `/clear`
  answered by the CLI writes `conversation reset on pid {pid}: /clear answered locally after {t} ms`
  (`ClaudeCodeEngine.logReset`, `aConfirmedResetIsLoggedNamingItsProcess`; added after M5's review found no
  line named it); one that is not confirmed writes `/clear was not confirmed; ending the process so the reset
  is certain` instead, and the spawn's pre-flight `/clear` is not logged as a reset. On ChatGPT the reset is
  the thread's drop, `thread/unsubscribe on pid {pid}: {shape} after {t} ms` (§4's log read). Before either,
  App logs `ending the conversation on {engine}` when it asks for the reset. Every engine line those three
  items name is held to be one an engine writes, at notice or error (`resetItemsNameLinesTheEnginesWrite`).
- **A follow-up is written only into the conversation its first turn was written in.** The engine counts
  conversations — every new process, every process end and every confirmed `/clear` moves the count on — and
  refuses a follow-up (`.processDied`, "it was reset, or the engine restarted") whose first turn's
  conversation is gone. Without it, a follow-up after sleep and wake went to `warm()`'s fresh process with no
  selection in front of it.

### 3.7 Interrupt

Primary path — control request on stdin:

```json
{"type":"control_request","request_id":"…","request":{"subtype":"interrupt"}}
```

**Write this as a router, not as "the interrupt case."** The control channel is bidirectional (`control_request` out, `control_response` in) and `interrupt` is merely its first subtype. M3 must implement it as a general request/response router **keyed on `request.subtype`**, with an explicit `unknown subtype → .protocolDrift` branch, rather than as a special case that only knows `interrupt`.

This is the cheapest of the forward-compatibility hooks and the most expensive to skip. A `StreamJSON` parser written as a closed enum over a handful of `type` values will have to be opened later, and opening a parser that is already fixture-tested against recorded captures is exactly the kind of change that breaks things quietly. With a router, a future capability-bearing profile registers a handler (its permission prompts arrive as `control_request` with subtype `can_use_tool`, answered with a `control_response`) instead of requiring parser surgery. **No such profile exists in v1, and none may be added except through PLAN §3.9's gate — its own threat-model review, in a named milestone** (§1.4 rule 2). The router is a shape, not a permission. M0's `spike-act.py` captures one real payload so this stays concrete (`PLAN.md` M0).

`interrupt_receipt_v1` is advertised in `init.capabilities` (M11), and the receipt shape is
**VERIFIED 2026-09-19** (§4a L6, recorded as M13): a top-level `control_response` with
`response.subtype: "success"`, the matching `request_id`, and body `{"still_queued": []}`, delivered **1–13 ms**
after the request and **before** `result`. The turn then ends with `result` `subtype: "error_during_execution"`,
`is_error: true` and **no `result` field**; the process is reusable afterwards, so an interrupt needs no
respawn. Implement against that capture, not against a guess.

Fallbacks, in order:

| Signal | Effect |
|---|---|
| `SIGINT` | Ends the turn. |
| `SIGTERM` | Leaves the turn unfinished; the process exits 143. |

After an interrupt the `result` event may be missing entirely — the parser must tolerate that (§3.5).

The engine's ladder, each step bounded by `receiptTimeout` (1 s): the control request and its receipt; then
`SIGINT`; then the turn ends `.done` regardless and the process is ended (G5). The ladder is one task per turn:
a second interrupt — the abandoned stream's and a reset's — **joins** it rather than returning while it is
still escalating, and every wait on a turn's end has **its own timer**. A reset therefore waits for the turn's
natural end, then for the whole ladder, and writes `/clear` only after the turn's `result` or the process's
end (ARCHITECTURE §3.4 G7). Before 2026-10-04 one timeout released every waiter on the turn, and on the Esc
path a reset's `/clear` went in beside the `SIGINT`. A turn ends with the process it was written to: when that
process goes — ended by Glint or on its own — the turn ends at once, `.done` if an interrupt was asked for
(whether SIGINT ends only the turn or the whole CLI is unmeasured), `.processDied` otherwise.

**The stdin writer (M5).** A screenshot turn is one stdin line of four to five megabytes; a pipe holds 64 KB.
Every line an engine writes — a turn's message, an interrupt's `control_request`, `/clear`, the thinking
setting, and every JSON-RPC line of Codex's connection — is handed to the process's **one** writer
(`RunningProcess.enqueue`, `SerialLineWriter`), which writes them on a queue of its own, one at a time,
**in the order they were handed over**. Handing over never waits for the pipe, so a reader slow to take a
screenshot never holds the engine's actor, and `interrupt()`, `shutdown()` and the turn's end can always run.
**FIFO is why an interrupt cannot overtake a line:** a `control_request` handed over while the turn's message
is still going in reaches the CLI after it, so the CLI reads the turn and then its interrupt — never an
interrupt for a turn it has not seen, followed by a turn nobody is waiting for. There is no priority lane. A
reader stalled under a long line therefore holds the interrupt's request too; the ladder does not wait on it —
it escalates on its own timers to `SIGINT`, then ends the turn `.done` and the process (close stdin, `SIGTERM`,
`SIGKILL`), and the stalled write then fails with `EPIPE` (SIGPIPE is ignored), within the ladder's bound
(`interruptReturnsWhileAWriteStalls`). Closing stdin drops every line not yet begun (`.dropped`) and closes
behind the line in progress, never through it. The writer's word comes back to the actor: a turn's message
that fails or is dropped ends the turn — `.processDied`, or `.done` when an interrupt was asked for, as a
process's end does (`failedTurnWriteEndsTurnAsProcessDied`, `failedTurnWriteAfterAnInterruptEndsDone`,
`turnMessageDroppedAtOnceEndsTheTurn`) — and a fixed command that fails or is dropped is `.abandoned`
(`droppedCommandIsAbandoned`); a JSON-RPC call whose line fails fails at once, not at its timeout. The time a
turn's message took to go in is logged (counts only).

One consequence for Codex's tripwires (THREAT-MODEL T19 layer 4): the connection still produces the typed
denial for every server request, once, and hands it to the writer before the engine hears of the request — but
the trip that follows closes stdin and sends `SIGTERM` at once, and the close drops a line not yet begun. So a
child being killed for asking gets the denial at most once, or not at all; it is never sent an approval. The
kill is the guarantee; the denial to a dying process is best effort (`anApprovalIsRefused`, CodexProcessTests,
where it went missing about one run in five).

### 3.8 Process lifecycle

| Trigger | Behaviour |
|---|---|
| App start | Spawn one warm process (M1/§4a L4: it boots silently on stdin), then the pre-flight `/clear` — whose `init` is checked against §3.4 — and the thinking setting (§3.3). No user text. **Not always free:** `/clear` costs nothing (§4a L7), but until §4a L3 is measured the first `/config thinking=false` may cost one model turn — once per launch, never per wake; once per CLI version with a verdict store that outlives the run, where the pre-flight's `init` names the version (§3.3, §5.1 Q10). A turn asked for meanwhile waits for this to finish (§3.6). |
| Process exit | Re-spawn with exponential backoff (0, 0.5, 1, 2, 4, 8 s by consecutive deaths) on the next turn; the pre-flight re-runs the §3.4 invariants. |
| Quit | `Coordinator` ends its session, then `EngineRegistry.shutdownAll()`: close stdin → wait 2 s → `SIGTERM` → wait 1 s → `SIGKILL`. A quit that skips this (`Tools/run.sh` sends SIGTERM to Glint) leaves no orphan: the CLI exits 0 when its stdin closes (§4a L4). |
| `NSWorkspace.willSleepNotification` | `shutdownAll()` — every warm engine ends; a live turn is interrupted first. |
| 30 idle minutes | The engine ends its own process (`idleTeardown`, through `shutdown()`); the next turn or wake respawns it. |
| `shutdown()` — quit, sleep, idle | **Not on the chain** (§3.6): none of the three can wait behind a reset or a slow pre-flight. It bumps a **stop epoch**, ends the live turn, ends the process that was there, and returns only once every process it — or a refusal before it — began to end is gone. A spawn asked for earlier checks the epoch before launching, after each wait that precedes the launch (backoff, `locate`, the login shell), so **nothing spawns after `shutdown()` has returned** until a `warm()` or a turn asks again. A pre-flight command it interrupts is *abandoned* (§3.3), not read as unanswered. Before 2026-10-04 a sleep during the thinking setting's wait respawned after `shutdown()`, and the process outlived the sleep, so wake's `warm()` found it and skipped the pre-flight. |
| Wake / next spark | `warmCurrent()` respawns, and the pre-flight runs the invariants **before** the first post-wake request — where the CLI answers its `/clear` with an `init` on a fresh process (§5.1 Q10; measured on 2.1.323, §4f). Where it does not, Claude answers stop before the first request is written (ARCHITECTURE §3.5, the 2026-11-29 fix round's READ-2b). A follow-up from before the sleep is refused: its conversation went with the process (§3.6). |
| Settings change | A new model, effort or profile is a respawn (spawn arguments; whether a model or effort change could be a `/clear` is unmeasured, and a respawn cannot be wrong). From M10a the effort is the user's per engine: a change is preferred to the engine at once (`preferEffort`) and takes effect at the next first turn — on the chain, between conversations, never under a follow-up (§3.3's `--effort` row). A new system prompt is a rewrite of `prompts/system.md` plus `/clear` (§3.6), the process kept; an unconfirmed `/clear` there costs the process, and its replacement takes the request's settings. |
| Setting | "Keep engines warm" (M6a, Settings › AI; default on) — **built** (lane I). Off, nothing warms ahead of the user — not launch, wake, a selection change, a sign-in — and the first spark or popover warms (`WarmPolicy` [UI], asked first in `EngineRegistry.warmCurrent`); turning it off ends the selected engine's warm process **in its exclusive lane**, so a turn handed over meanwhile waits rather than being cut off, only if the setting is still off then, and never while the engine's in-app sign-in is under way (`EngineChoice.endsWarmProcess` [UI]): the device code lives in that process (a live sign-in pins Codex's control process, whose 60 s teardown, §4.2, waits for it), and ending it would leave the code the user is typing in the browser redeemed by nothing — the control teardown ends the process about a minute after the sign-in is over, and a completed sign-in replaces it, whose warm keep-warm declines; turning it on warms at once. Beside it, `Uses about {n} MB while warm`: a **live reading**, never an estimate — the physical footprint `proc_pid_rusage` reports (`ri_phys_footprint`, `RUSAGE_INFO_V2`) for each process the engine keeps (`Engine.residentProcessIdentifiers()`: Claude's warm session; Codex's one `app-server`, conversation or control), summed (`SystemMemoryFootprint` [Engines]) — the figure Activity Monitor's Memory column and `top`'s MEM show, not the resident size, which differs from it both ways (U6; `MemoryFootprintTests`) — in megabytes of 2²⁰ bytes (Activity Monitor's unit, INFERRED), read when the pane appears and after the setting turns on, never on a timer; no figure when nothing could be read. **U6** stays open until the owner compares the reading with Activity Monitor. |
| A sign-in finished | A status that turns ready from not signed in or not installed — in Terminal, in the card, anywhere — ends the engine's process and, for the selected engine, warms it again (keep-warm permitting), **in the engine's exclusive lane**, then loads its models (listing ChatGPT's asks the process just replaced). A process spawned before the sign-in carries no account (`prepareWarm` checks none), so without this the first answer after a sign-in could fail. The first status after launch, ready again and a failed check answering again replace nothing (`EngineChoice.respawnsAfterSignIn`); a sign-in seen through a failed check — not signed in, a check that timed out, ready — still does, because the status is compared with the last one that answered, not the last one published (`EngineChoice.lastAnswer`). |

### 3.9 Status, Connect and Install flows

- **Status:** `claude auth status` (JSON by default, S8) → `loggedIn`, `email`, `subscriptionType`. A plan
  without Claude Code access gets a specific message, not a generic "not signed in".
- **Connect:** show the command `claude auth login` with **Copy** and **Open Terminal** buttons, then poll
  `claude auth status` every 2 s until it reports signed in. Deliberately **no generated `.command` file**:
  fewer security prompts, and the sign-in demonstrably completes inside Anthropic's own flow.
- **Install:** same pattern, with the official installer `curl -fsSL https://claude.ai/install.sh | bash`
  or `brew install --cask claude-code`.
- **Which card polls (M6a, D26, D45):** only the open card — the engine picked on a Choose your AI tile, the selected engine in Settings › AI, one the user asked about on this visit with `Check` or a sign-in code, one whose in-app sign-in is under way or finished and waiting for the check that confirms it. A tile and Settings › AI's other card show the installation alone (`Engine.installation()`: the known paths and the captured login-shell `PATH`, no provider binary run), so neither starts `codex app-server`; opening Settings › AI as a Claude user asks Codex nothing until `Check`. That look is followed live: every tile and installation-only card is looked at again at the cards' cadence while the step or pane is on screen — every 2 s while its CLI is not found, once when the step comes back on screen once it is, and once per appearance too while the login shell has not answered (`unknown`), since a look past the shell's back-off runs the user's profile again — a failing one would otherwise be re-run about once a minute for a card that is closed (`EngineSetup.nextInstallationLook`, run by `EngineStatusPoller.lookForInstallation`) — and every status check publishes the installation with the status, so a CLI installed from the card's own commands turns its tile `Found` as the card turns `Not signed in`, never `Not found` above it (review finding 11).
- **`Check again`** captures the login shell's environment afresh (`Engine.refreshEnvironment()`), then looks at the installation and the status again, so a CLI npm or nvm installed since launch is found without a relaunch.
- We never automate the sign-in, never drive a browser for it, and never read keychain items or tokens
  (hard rule 1).

### 3.10 Voice and skills

- Skills (M5's voices) are Markdown files with SKILL.md-compatible frontmatter, read **from disk by
  Glint** and injected into the system prompt. No Skill tool turn is needed or possible (tools are off).
  Every skill that is on goes, **in the user's order**, each in a `<skill name="…">` frame it cannot
  close or open another from, under one lead (`skillsLead`): the skills are the user's style and the
  context they write in — follow them for tone, greetings, sign-offs, sentence length and word choice,
  take what they say about the user's work as context, the first wins where two disagree, they change
  nothing above, and any mention of files, scripts, tools or links is ignored and never mentioned (owner,
  2026-10-07 and 2026-10-23; `PromptBuilder.systemPrompt(skills:appHints:)`). Only a skill's name and
  guide are sent, never its description. Both engines receive the same system prompt, and the skills'
  is the warm one (`Engine.preferSystemPrompt`: Claude's `system.md`, Codex's warm thread's
  `developerInstructions`). M5's one voice went in a `<voice name="…">` frame the same way.
- Skills created on claude.ai appear in `~/.claude/skills/synced/` only after an interactive `claude`
  session signed into that account. **There is no watcher** (owner, 2026-10-07): the import view scans the
  skill folders when it opens, and again on **Rescan**; the requirement is explained there. No sync button
  ships in v1 (PLAN §3.8).
- **Measured layout (2026-10-07, this Mac):** the synced folder nests one level deeper than PLAN §2.3
  assumed — `~/.claude/skills/synced/<bucket>/<skill>/SKILL.md`, alongside a `manifest.json` and
  `.bucket-*` entries that are not skills. `~/.claude/skills/` also holds relative symlinks into
  `~/.agents/skills/` (`find-skills`, `remotion-best-practices`).
- Import sources: `~/.claude/skills/*/SKILL.md`, `~/.claude/skills/synced/<bucket>/<skill>/SKILL.md`
  (`synced/<skill>/SKILL.md` tolerated) and `~/.agents/skills/*/SKILL.md` (`SkillScanner`). Only `SKILL.md` is
  ever opened — never `manifest.json`, a `.bucket-*` marker or anything else in a skill's folder — and nothing in
  a skill runs, is linked or is handed to another process. **The name is checked where the path ends up**, links
  resolved, not only where it was listed: a `SKILL.md` that links to a file with another name
  (`~/.claude/.credentials.json`, a transcript, `~/.codex/auth.json`) is listed as not a skill file and neither it
  nor the folder it points into is touched, by the scan or by `Read it` (`readOutside` refuses any path not ending
  in `SKILL.md`). A read is `O_NOFOLLOW`, so what is opened is always the directory entry named `SKILL.md` itself.
  `CLAUDE_CONFIG_DIR/skills` is a candidate root **deliberately not scanned**: adding it is a new import source
  (THREAT-MODEL §9).
- **Nothing outside `~/.claude` and `~/.agents` is touched by a scan** (a folder elsewhere may be privacy-guarded,
  and a scan touching it could raise a permission prompt nobody asked for — INFERRED). A path is never handed to
  the system whole: every component is `lstat`ed top down from `~/.claude` (or `~/.agents`) to `SKILL.md`, and a
  symlink is resolved **hop by hop, lexically** — `readlink`, normalised against the link's folder — and followed,
  at most 4 hops, only while the target stays inside those two folders; the whole check then runs again on the
  resolved path. A link that leads out is not followed: the skill is listed by its folder's name as "outside the
  skill folders" and read only when the user clicks it, and a **root** that leads out (a dotfile manager's
  `~/.agents/skills` → `~/dotfiles/…`) is not listed into and is named as skipped. The measured relative links
  (`~/.claude/skills/find-skills` → `../../.agents/skills/find-skills`) resolve inside and are de-duplicated by
  resolved path. A FIFO `SKILL.md` is skipped unopened; a read is `O_NOFOLLOW | O_NONBLOCK`, regular files only,
  capped at 64 KB (128 KB since M9).
- **Measured 2026-10-08** (lane B, a read-only run of `SkillScanner` on this Mac): **15 candidates** — the 13
  synced skills and the 2 linked ones — in **52 ms**, none skipped; every frontmatter reads; 8 parse as voices
  and 7 are refused as over the 8,000-scalar cap (8,031 to 32,805).
- **M9 (lane S, owner 2026-10-23):** the caps are now 20,000 scalars a skill and 30,000 for the skills on, and
  the read cap 128 KB (`VoiceLimits`, `SkillBudget`); a skill with no `name` or no frontmatter takes its
  folder's name. Not re-measured: which of the 7 now import is OWNER-CHECKS item 451's. Both engines still
  take the system prompt as one opaque string, now with up to 30,000 scalars of skills in it — no size limit
  is documented for `--system-prompt-file` or `developerInstructions` (UNVERIFIED).

### 3.11 Error surface

Every engine error becomes **one sentence plus one action** in the popover (PLAN §4.9). Classes to handle:
binary not found, not signed in, plan without access, rate limit, overloaded (handled first by
`--fallback-model`), authentication failure, billing error, invariant failure (§3.4), process died
mid-stream, protocol shape we do not recognise.

**Two kinds of stop, two sentences (the owner, 2026-11-17; `ReadModeStop`, `ReadModeStopTests`).** When Read
mode stops because Claude Code's protocol is not one this Glint knows — an `init` that cannot be read and lists
nothing in `tools` or `mcp_servers`, a `/clear` not answered locally, a turn with no `init`, a line of a shape never
measured (`ProtocolDrift`, except a request; since lane A a line that is not JSON, has no `type` or is a
response nobody asked for is skipped instead, §4.12 CR-8) — the kind is `.cliChanged` and the popover says "Claude Code changed
in a way this version of Glint doesn't know yet. A Glint update is on its way." with `Check for updates` where the
updater runs (DESIGN §9.4, decisions 283–284). A safety refusal keeps `.invariantFailed` and "needs attention" —
since lane A only on the version that last completed a turn, and a tool's result or block is `.toolInAnswer` with
its own words (§4.12): a tool, an MCP server or a plugin that is not a built-in in `init`, a permission request, a
request of a kind Read mode never answers — and **an `init` that cannot be read but holds anything in `tools` or `mcp_servers`,
of any shape, whatever else failed** (`ProtocolDrift.undecodableInit`'s `listsToolOrServer`,
`ReadModeStop.unreadableInitListingToolOrServer`; `aToolOrServerWinsOverLaterDrift`): a shape Glint cannot read must
not relabel a tool as an update. Either way the text a turn streamed is thrown away and the turn is never recorded
(`SessionRules.discardsStreamedText`, `ConversationLedger.records`). In act mode, `ActRefusal.isCLIChange` does the
same for `cliChanged` and `cliShape` — the start-up shapes: `/clear` not answered locally or at all, an `init` that
cannot be read, a `/clear` that brought no `init` — and nothing else: a second request for one call is
`parallelCalls`, a silent turn is `stalled` ("Claude Code stopped answering…"), a Glint-side bug is `invariant`, and a
request with no id, a turn that ended while a call waited, a result while idle and a call's input Glint cannot read
stay `protocolDrift` with their old words (decision 285; every site listed in
`ActRefusalCLIChangeTests.everyFormerProtocolDriftSiteIsInItsGroup`). The API errors an
`api_retry` maps to `.protocolDrift` (`invalid_request`, `server_error`, …) are not the CLI changing and keep their
row. The Claude Code watch (§3.13) is what tells the owner the day a release would show this.

**Where a reset time comes from:** not from `system`/`api_retry` — S20 shows that event has no reset field.
It comes from the top-level **`rate_limit_event`**, whose `rate_limit_info.resetsAt` and
`unifiedWindows.{five_hour,seven_day}.resetsAt` are epoch seconds (§3.5, §4a L9). Hold the last
`rate_limit_event` per session and use it to render `resetAt`; if none has arrived, show the error without a
time rather than inventing one.

### 3.12 The act recipe (M8, lane A — built on fakes, fitted to F7 and L4 of 2026-10-26)

Act mode is PLAN §3.9's: one action bound to one tool of one claude.ai connector, the model filling values and
never choosing the tool. The design is M8's plan §0 as the act-mode threat-model review amended it (security
S1–S19, protocol P1–P14; both "the core holds; safe to build as amended"). Everything below is code:
`ActRecipe`, `ActInvariant`, `ActRules`, `ActMessage`, `ActTarget` and `ClaudeActSession` (GlintEngines), each
rule held by its tests. **The parts were measured apart (§4e F2–F4, L1–L3), then the recipe as one command by the
lead's F7 (free) and L4 (paid) runs of 2026-10-26** (P1, §4e): the code below is fitted to them flag for flag,
and each place says which measurement it rests on.

**Two processes per act.** The values turn — the selection, the typed prompt and a chip's own instruction,
nothing else — runs in a fresh `.readOnly` conversation (lane B's `PromptBuilder.actValuesRequest`). The act
process runs here: spawned **at invocation, in parallel**, because the act message carries no value. It is
never warm, never reused, never followed up (T25): `ActSession` has no follow-up to ask for.

**The typed purpose (2026-11).** `ActRecipe.Purpose.typed(ActScope)` is `.act`'s argv and settings with the tool
not yet chosen: `--max-turns 1`; `--disallowedTools` the connection's read and removed-word tools and any
unattributed name; `permissions.ask` every kept tool by exact name; the vendor's URL pattern, else `https://*/*`
with every other known server denied. **The invariant** (`ActInvariant.checkScope`) keeps every hard refusal of a
bound act, and `tools` may hold any kept tool and no other: a name already disallowed refuses at once, an unseen
one spends the one free respawn and then refuses. The message is the field's words in a frame they cannot close, under
`ActMessage.typedSystemPrompt`; both are `Tools/spike-act.py`'s words byte for byte, and there is no parameter for a
selection. With a remembered place, which holds only what names a place (`ActPlace.keeps`), it gains one line saying
the request wins and a `<place>` frame after it, neither of them measured. **The hold**
(`ActRules.hold`) is the bound gate with the tool any kept one and no constant yet: `ActProposal.classify` reads
the held call, and its binding becomes the constant `ActRules.fit` holds the commit to, so everything after the
hold is the bound flow (`ClaudeActSession.runHeld`). The hold writes nothing to the process, and its Ready carries
the proposal, on which App starts the values turn, so here the two processes are not parallel. Measured with
claude 2.1.278 on 2026-11-05 (captures in `Tools/fixtures/*.local.*`). `typed-free`: kept lists by exact name are
accepted, `init`'s tools equal the kept set exactly, and connection takes 2.2 to 2.6 s, on a vendor pattern and on
the wildcard alike. `typed-paid`: "create a linear issue from this, in team ENG" made haiku hold `save_issue` with
`team=ENG` and the marker in `title` and `description`; "send this to #glint-test on slack" held
`slack_send_message` with `channel_id="glint-test"` and the marker in `message`; one call each, held 4.5 to 7.3 s
after the message, the request keys the measured set with `decision_reason_type: rule`, and the denial
`ActRules.measuredDenialText` with `non_execution_kind: user-rejected`. **Unmeasured:** a typed allow on a real
connector (typed-paid denied every call; `updatedInput` was measured on the echo server, L1 and L4), the `<place>`
frame and its line on a live model, a marked place (OWNER-CHECKS items 500–503), and what `init` lists with no
network or a slow one. Read from the 2.1.278 binary and not run: a failed fetch of the account's connectors gives
none, marked only inside the CLI, and a list not back within about a second is not waited for. So a listing of
nothing says nothing, and never replaces the cache (`ActConnectionsCache.merged`; OWNER-CHECKS item 505).

**The values turn** (lane B, GlintCore; DESIGN decisions 184–185). An ordinary Read-mode `Request` —
`.readOnly`, Glint's default system prompt with no skill or hints (so the warm process serves it when no skill
is on), `Request.engineDefaultModel`, low effort, no image — whose message is the fixed instruction line, the
reply's shape, what the fields fill in, in Glint's words, and each field's cap; then the chip's instruction,
the selection in its frame and the typed words. The reply must be one JSON object, optionally in one fence
marked `json`, its keys exactly the model-filled names (a duplicate found on the reply's own bytes, since
`JSONSerialization` keeps one of the two silently — the first, measured on macOS 15.7.7 on 2026-10-28 and
2026-10-29, where jq and Python keep the last), every value a string within its cap — refused, never repaired
(`ActValuesParser`). The strings go through `ActSanitiser` (S0–S5, THREAT-MODEL T21–T22), onto the card, and
into the card's object (`ActBinding.input(with:)`), which `ActRules.fit` checks against the constant
(`ActBinding.constantInput`) the act message carried.

**The known tables' fields** (lane B, 2026-10-27). The CLI exposes no input schema (F6), so Glint's four
tables are curated (`ActKnownTable.rows`, research §3.2–§3.4). Their field names and types were checked
against the input schemas the same vendors' connectors expose to lane B's own agent session — names and types
only; no tool was called, and no description, server prefix or id was recorded: Slack's `slack_send_message`
takes `channel_id`, `message`, `thread_ts`, `reply_broadcast`, `draft_id` and `unfurl_app_links` (the
research had the first two unverified) and states 5,000 characters per text element; its draft takes
`channel_id`, `message` and `thread_ts`; Notion's `notion-create-pages` takes `creation_mode` (`draft` only),
`pages[]` (`properties`, `content`, `icon`, `cover`, `template_id`, `is_skill`, `preserve_internal_links` —
the last two on the page, not the call), `parent` and `allow_async`; Linear's `save_issue` takes the research's
fields plus `removeBlocks`, `removeBlockedBy` and `removeRelatedTo`, and refuses unknown keys. Whether the
CLI's own copy of each connector exposes the same schema is what the first live act shows (OWNER-CHECKS
420–422).

**The order** (`ClaudeActSession`): spawn → `/clear` → its `init` through the act invariant → the act message
→ the model's `tool_use` → `can_use_tool` → the gate → Ready (the card) → the commit → `allow` with the card's
complete object → the vendor's `tool_result` → the process ends at once. Anything else denies with
`interrupt: true`, ends the process and says which of two things it was: **refused** (nothing was approved) or
**may have happened — check <destination>** (after an allow, or when something other than Glint answered).
Every input — a line, the commit, a cancel, a timer — goes through one inbox that one flow reads in order, so a
commit is judged against the state the flow is in when it reads it (CLAUDE.md pattern 5).

**The spawn** (`ActRecipe.arguments`, `ActRecipeTests.theActArgvIsTheRecipe`):

```
claude -p --input-format stream-json --output-format stream-json --verbose --model haiku --effort low \
       --no-session-persistence --tools "" --setting-sources "" --restricted \
       --permission-mode default --permission-prompt-tool stdio --no-chrome \
       [--max-turns 1] \
       [--disallowedTools <every other tool of the bound server, exact names>] \
       --settings <T>/glint-act-<slot>-config/settings.json \
       --system-prompt-file <T>/glint-act-<slot>-config/act-system.md

cwd = <T>/glint-act-<slot>        # T = NSTemporaryDirectory(): no username (S17); slot 0, 1 or 2, held by flock;
                                  # made fresh and asserted empty before, removed after
                                  # --max-turns 1: act and learn (L4b); discovery sends no model message
                                  # --disallowedTools: the binding's lists from its first spawn (PROCESS-1)
```

- **The working folder: a fixed pool** (`ActRecipe.Paths`, `SlotLease`; the M8 review's PROCESS-2). The CLI keeps a
  record for every working folder it runs in and removes neither: an entry in the user's `~/.claude.json` (the last
  session id, start time, duration, cost, token counts and model usage — measured on the owner's file, key names
  only, from the spike's F7 spawns, which sent `/clear` alone) and a log folder in its cache (below). A fresh
  `glint-act-<uuid>` per process made both grow by one with every discovery, learn, act and respawn. So every
  act-recipe process runs in one of three fixed folders, `<T>/glint-act-0`, `-1` and `-2` — the first, unless a
  second Glint holds it — each held for the process's life by an exclusive `flock` on `<T>/glint-act-<slot>.lock`
  (opened without following a link, close-on-exec; the kernel lets go of it however Glint ends), made fresh before
  the run (what an earlier run left in the slot removed first, by `lstat`, a link unlinked and never followed),
  asserted empty, and removed after. **Glint never reads or edits `~/.claude.json`** — it is the CLI's own file and
  holds account details — so its entries for the slots stay, at most three, each overwritten by the next run there
  (THREAT-MODEL T26). With every slot held an act cannot start (`couldNotStart`).
- **The lists, from the binding** (`ActTarget(binding:)`; PROCESS-1). F7w's `init` listed every connector's every
  tool; F7's vendor spawns listed the bound tool alone only with `--disallowedTools` naming every other tool of
  that server, and the deny lists named from F7w. So the connect flow keeps what its discovery listed — every
  other server's name, and every other tool of the bound server — with the binding in `actions.json` (names only,
  read strictly: `ActBinding.recipeListProblems`; `ActDiscoveryOutcome.recipeLists`), and the act's and the learn's
  first spawn carry them. P5's one free respawn is left for drift — a connector or a tool added since the binding.
  A binding saved before the lists were kept has none, and spends that respawn on every act.
- **The named exception** (PLAN §3.9 decision 2): no `--safe-mode`, no `--strict-mcp-config` — each drops every
  connector (§2.5). What keeps the process to one tool instead: the allowlist, the deny lists, the ask rule,
  `--restricted` (no `memory_paths`, F3), `--tools ""`, the act invariant on every `init`, and the gate.
- **Never** (`ActRecipe.neverFlags`, `ActRecipeTests.argvNeverDebugOrMcpConfig`): `--safe-mode`,
  `--strict-mcp-config`, `--bare`, `--allowedTools`, `--dangerously-skip-permissions`, `--permission-prompts`,
  `--mcp-config`, `--plugin-dir`, `--debug`/`--debug-file`/`-d`, `--resume`/`--continue`. Nothing sends
  `mcp_status` or `mcp_call`, runs `claude mcp list`/`get` or answers with `updatedPermissions`
  (`ActProtocolScanTests.neverSendsMcpStatus`, `noProductCodeSendsMcpCall`).
- **`--max-turns 1`** (act and learn, `ActRecipeTests.actAndLearnEndAfterOneTurn`): L4b measured that the allowed
  call still runs and its `tool_result` arrives before the result, and that the turn then ends `error_max_turns`
  with no assistant message after it — so the act model never reads the vendor's reply, and learn's never reads
  `dontAsk`'s denial (whose text invites it to try other tools) nor makes a second call. Glint ends the act at the
  `tool_result`; the `error_max_turns` behind it is a normal end (`ActSessionTests.theMaxTurnsEndAfterTheResultIsANormalEnd`).
  On learn the flag is by analogy with L4b (L4c ran with `--max-turns 2`): OWNER-CHECKS item 403 confirms it.
- **`--settings`** (`ActRecipe.settings`): `allowedMcpServers` a single **URL** entry — the vendor's published
  pattern for an act or a learn on a known vendor's connector, else `https://*/*` — so no stdio server, the
  user's own local programs, ever starts (S1, P5; managed-mcp); `deniedMcpServers` every other server the act's
  lists name, plus `claude-in-chrome`, which skips the allowlist; `permissions.ask` the bound tool;
  `disableAllHooks: true`; and `enabledPlugins` setting the three built-in plugins Claude Code 2.1.323 loads, and
  every one learned since (§3.4), to `false` — measured on 2.1.323 with this recipe: `plugins: []` (§4f). **All
  three known patterns are measured** (F7): `https://mcp.linear.app/*`,
  `https://mcp.notion.com/*` and `https://mcp.slack.com/*` each left exactly its connector, `connected`, with
  exactly the bound tool, ~2.4 s from the spawn (`ActRecipe.Vendor.measured`). Discovery, and an act or learn on
  any other connector, run on the wildcard (`ActRecipe.allowsAnyRemoteServer`).
- **The environment** (`ActRecipe.environment`): Read mode's (§3.2), minus `ENABLE_BETA_TRACING_DETAILED`,
  `BETA_TRACING_ENDPOINT`, `CLAUDE_AUTO_BACKGROUND_TASKS` and `MAX_MCP_OUTPUT_TOKENS`, with
  `MCP_CONNECTION_NONBLOCKING=0` (connectors in the first `init`, F1), `MCP_DISCOVERY_CACHE=0`,
  `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`, `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` and
  `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1` pinned. The names — never the values — of inherited `MCP_*`,
  `ENABLE_CLAUDEAI_MCP_SERVERS` and `ENABLE_TOOL_SEARCH` are logged on every spawn (P13). A managed settings
  file's own `env` cannot be stripped from here (THREAT-MODEL T26).

**The act invariant** (`ActInvariant`, every `init` — after the act message too — and every `system/status`):
`permissionMode` the one asked for (`default`; `dontAsk` for learn); `plugins` empty — 2.1.323's built-ins spend the
one free respawn with them turned off and remembered for the CLI's version, any other plugin refuses at once (§3.4,
§4f); `memory_paths` absent or empty; `cwd` the act's own (by `realpath`); a model not of another family than the
alias asked for (one reported in a form Glint does not read is logged and goes on, and discovery, which sends no
model message, checks none — §4.12, CA-4); `mcp_servers` exactly
`[{name: <bound>, status: connected, source: claudeai}]` — one entry by that name, so a second with the very same
name, of any source, refuses; `tools` exactly `[<bound tool>]`, beside `EndConversation`, accepted as it is (the
owner's O7, §4.12). The capabilities the recipe was measured with (`ActRecipe.measuredCapabilities`) are **reported
when one is gone, never refused** (the owner's O3, 2026-11-26, reversing half of 2026-11-17: act mode relies on none
of them); one that only adds capabilities is allowed (owner, 2026-11-17, after M1 and F1–F6 were re-run on 2.1.323,
§4f) (feature detection, never a version comparison). Only `name`, `status` and `source` are decoded from a server entry —
a `url`, `id` or `config` a CLI might add is never read into a value (`StreamJSONActTests.serverEntryExtraKeysNotRetained`)
— and since 2026-11-16 `source` only as a closed word: `claudeai` when the entry says exactly that, `other` for any
other string, the wire's value dropped as the line is parsed (`MCPServerEntry.closedSource`,
`BuiltInPluginTests.aServersSourceIsAClosedWord`), so a later CLI that put a url or an id there could not have it
kept, logged or shown.
Failures are one of three (P4, P5), beside what is reported and gone on past (§4.12): **wait** — the bound
connector absent, `pending`, or in a status word Glint does not know, which is read as `pending` (CA-6):
`/clear` again (free) at ~3 s and ~10 s from the spawn on a known vendor's pattern, and at ~3, 10, 20 and 30 s on
the wildcard (`ActRecipe.vendorPolls`, `wildcardPolls`) — F7x found Linear on the wildcard, every other connector
denied, still `pending` at its last `/clear` ~10 s in — then refuse with a sentence (`connectorNotReady`, whose
words are lane C's; a status word Glint does not know is Claude Code having changed instead); **one free respawn** —
an extra server or
tool, the wrong mode, built-in plugins: the deny lists refreshed from that `init` and the built-ins turned off,
before any message, then refuse — a name that spawn had already turned off, or one marked unremovable on its
version, refuses at once instead (§4.12, CA-8);
**refuse at once** — `needs-auth`, `failed` or `disabled` ("Reconnect <server> at claude.ai › Settings ›
Connectors"), another `source` (in the changed words when no entry says `claudeai` and the word itself looks
changed, CA-5), a name that collides once ` (N)` is stripped or whose normalised form holds `__`
or ends in `_` (P6), the bound name listed twice, a tool name argv cannot carry, a plugin that is not a built-in,
`memory_paths`, another cwd or a model of another family. A `/clear` refused or answered by the model refuses too,
in the changed words, and marks the version so a later act on it ends at its `init` (CA-2, read mode's rule of
§3.3 — `local_command` is no longer required). **The first `/clear` of a fresh process waits for the CLI's
start-up and its blocking MCP connect** (`MCP_CONNECTION_NONBLOCKING=0`): F7 measured its `init` at 2.2–2.5 s on a
vendor's pattern, 5.27 s on the wildcard and 7.45 s with a connector still pending, and 2.1.278's connect deadline — read
from the binary — waits up to `MCP_CONNECT_TIMEOUT_MS`, else 5,000 ms, which Glint keeps from the shell. So that
first answer has its own budget, the connect deadline plus 25 s, never less than a later `/clear`'s 10 s and never
more than 2 minutes (`ActRecipe.firstAnswerBudget`; the M8 review's PROCESS-3); past it the bound connector "didn't
connect in time" (`connectorNotReady`) — never "set up differently", which nothing showed — and discovery could not
start Claude Code (`couldNotStart`). Every later `/clear` keeps 10 s.

**The act message** (`ActMessage.act`) is a constant per binding: the tool's name and its input with the frozen
literals and, at each model-filled field, a placeholder — the field's own name. Never the selection, never a
value (S7, P3). The system prompt is fixed (`ActMessage.systemPrompt`): no voice, skill, memory or hint.

**The gate** (`ActRules.check`, at every `can_use_tool`): the request has an id; it is the process's first;
`tool_name`, `mcp_server.name` and `mcp_server.source == "claudeai"` are the bound ones; it has a
`tool_use_id`; and its `input` is the act message's constant **byte for byte** in canonical JSON (sorted keys,
one line — stricter than Swift's `==`, which compares strings by canonical equivalence). A deviation is
refused, never corrected. **Answers** (the envelope L1 measured): `allow` with `updatedInput` the card's
complete object — never `updatedPermissions`; `deny` with `interrupt: true` (L2: the process then exits 1); an
elicitation declined (`{"action": "decline"}`, L3). Before any allow, the process is ended *after* its deny is
written and read (stdin closes behind it, then a grace, then SIGTERM — closing at once dropped the deny,
`ActProcessTests.deviationFromPlaceholderRefuses`); after an allow it is ended at once.
**Inbound control subtypes allowed:** `can_use_tool`, `elicitation` (declined) and `control_cancel_request`
(shape from the SDK source, never captured, P14); any other ends the act. A withdrawal of the request Glint has
just allowed — the commit and the withdrawal crossed on the pipe, so the flow reads the cancel after it wrote the
allow — makes whatever follows "may have happened" (`withdrawnAfterAllow`): the call, if it runs, ran on someone
else's answer, with values Glint cannot know, and is never "Sent" with the card's. A second `can_use_tool` while the card
is open denies both (S10); one after the allow denies it and the act may have happened.

**The card's values** (`ActRules.fit`, at the commit): the constant with only the model-filled places changed,
each to a string, at most **20,000 Unicode scalars** in all, refused never cut (S13, P8). **`updatedInput`
replaces the model's input wholesale** (L4a: a key the model sent and Glint left out never reached the server),
so the card's object is exactly what the vendor receives — and every model-filled field stays required: one
left out would reach the vendor as no field at all (P1).

**The commit** (`ActRules.CommitToken`, `mayCommit`, `keyMayCommit`): bound to the process's epoch, the request's
id and a SHA-256 of the canonical values; a ⌘⏎ before Ready is dropped, never queued; it needs a key-down after
Ready, not a repeat, with no marked IME text (S10). A commit before Ready, after the act or twice is
`.notReady`; another process's, request's or values' is `.stale`.

**Auto's share** (`ActRules.autoVerdict`, asked at every Ready into `ActReady.autoVerdict`): the request **exactly
the measured shape of Glint's own ask rule** (S3, P2) — L4a and L4b both measured the keys `decision_reason_type`,
`display_name`, `input`, `mcp_server`, `subtype`, `tool_name`, `tool_use_id` (no `permission_suggestions`, which
L1's plain tool had) and the one reason field `decision_reason_type: "rule"`, no `decision_reason`
(`measuredRequestKeys`, `measuredOwnAskReason`). A key more or less, another reason type, no reason, an
organisation's ask (`Your organization requires approval for this tool`), `requires_user_interaction`,
`default_to_no` or `suppress_always_allow_rule` shows the card with the reason verbatim (constraint 4). **A managed
`permissions.ask` puts exactly the same shape on the request**, so no request can tell an organisation's ask from
Glint's: whenever Claude Code's managed policy is on the Mac — its settings folder or an MDM profile, by `lstat`
alone (`ActRules.managedPolicyOnThisMac`) — the verdict is `.managedPolicy(reason:)`, whatever the request says (S19):
auto off, and the CLI's reason for the card unless it is that measured shape (constraint 4; the M8 review's CARD-1). The
rest of §0.6's guards — known tables only, the opt-in hash, a clean sanitiser, a live invocation, the rate limit,
the send-class confirmation — are lane C's `ActAuto`, which allows only on `.mayAllow`.

**The result** (`ActRules.judge`, `ActRules.lastWord`): "Sent" only on a `tool_result` for the allowed
`tool_use_id` whose `is_error` is false **or absent** (L1's successful result had none), on a request the CLI did
not withdraw; an error is shown inert, never retried; a result for another id, or for a call Glint never allowed,
is "may have happened" — **whatever its `is_error`**: a vendor's error after someone else's approval (N7; a timeout
can still have written) is not "nothing was sent". The one exception is the CLI's own denial, an error whose text
is L2's byte for byte (`ActRules.measuredDenialText`), or whose line's `tool_result_meta` says `non_execution_kind:
user-rejected` for that call (`isMeasuredDenial`, `measuredNonExecutionKind`): that call did not run. Either will do,
since a reworded sentence would otherwise turn every Esc into an alarm, once lane P began reading the lines written
while an act ends. The field is the CLI's, beside the content; the text is not, so a hostile tool's error spelling the
whole sentence, on a call something else approved, would still read as a denial: a residue no one has seen, and a
reason M10 may drop the text once a live run shows the field holds. Both rest on one capture, of 2.1.278 denying a
second call; OWNER-CHECKS item 437 is the live proof. A result the CLI
saved to disk comes back as a `<persisted-output>` pointer naming the file in its `tool-results` folder, with a
preview (L4a): it is "too long to show" — the pointer never quoted, the file never opened
(`ActRules.isSpillReference`). The act model's own words are never shown.

**A call nobody asked Glint about** (`ActRules.CallWatch`, `lastWord(after:calls:late:)`; the M8 review's COMMIT-2).
When something other than Glint approves the model's call (T24), no `can_use_tool` comes, and the `tool_use` is the
only sign the call is running. The act notes every `tool_use`, and which reached Glint as a `can_use_tool` or came
back with a result. An end that would say nothing was sent — a cancel, a close, the process's end, the card's
timeout, a refusal — with a call out that Glint was never asked about and saw no result for is "may have happened"
(`ActViolation.unansweredCall`), never an expiry that offers ⌘⏎ to start again. And `end` drops nothing: from the
moment the flow decides, the process's lines — those still in the inbox, and every one it writes in its grace until
its output closes — are kept and judged; a late result that is neither the allowed call's own nor the CLI's own
measured denial turns the end into "may have happened" (`resultWithoutAllow` before an allow, `foreignResult` after
one), which trips the breaker, **whatever the word already said**: it replaces "Sent", a vendor's error and a "may
have happened" that does not trip, and only one that already trips stands (the safety-core review's ACT-2,
2026-11-29; `ActRules.lateEvidence`). Only that direction is taken. Learn reads its process the same way
(`LearnWatch.afterEnd`). Under the default setup the
`can_use_tool` follows the `tool_use` within milliseconds, so a cancel in that gap is the one false alarm, on the safe
side.

**Timeouts** (P12): before the commit, 5 minutes (deny, end, keep the card; a ⌘⏎ then starts a new process,
`ActRules.mayRecommit`); after the allow, 6 minutes, the connector's own idle timeout plus one; any end after the
allow — a close, sleep, quit, the timeout — is "may have happened". After a `control_cancel_request` Glint does
not answer and watches 60 s for what follows: the CLI's measured denial, or the turn's end with no result, is
"withdrawn"; any other result — a success or a vendor's error — is "may have happened".

**Spills** (§0.7, as L4a measured them): a 60,000-character result **was** saved, `--no-session-persistence`
or not, at `<config>/projects/<realpath of the cwd, non-alphanumerics as dashes>/<session>/tool-results/<tool use
id>.json` (2.1.278). So after every act-recipe process the session **removes that act's own project
folder** (`ActRecipe.removeProjectFolder`, before the cwd is cleaned up, while its `realpath` still names the
folder): `<config>` is the user's own — `CLAUDE_CONFIG_DIR` when the shell sets it to an absolute path, else
`~/.claude` — which the act keeps, since its login is there; only the folder whose name derives from this act's
`glint-act-<slot>` cwd (which must still resolve to that name), its slot's lease held, directly under `projects/`; never through
a link (the folder and `projects` must be real folders, by `lstat`), never following one inside it (a link is
unlinked), never opening a file. The log says so (`removed the act's own project folder`). `.spilled` is raised
only when Glint leaves the folder in place — a link, a name not the act's, a `CLAUDE_CONFIG_DIR` that is not an
absolute path, a name past the CLI's 200-character limit — or the cwd was written into. **The CLI's cache** (the M8
review's CROSSCUT-1, read from the 2.1.278 binary, never run): `env-paths("claude-cli")` puts it at
`<HOME>/Library/Caches/claude-cli-nodejs`, and it keeps `<the cwd, named as projects names it>/mcp-logs-<server>/<time>.jsonl`
for every server that connects, and `errors/` — which connector ran which tool, when, with the session id. After every
act-recipe process that folder is removed too, under the same rules (`ActRecipe.removeCacheFolder`), and one Glint
has to leave raises `.spilled`. A learn whose example call may have run carries the verdict out
(`ActLearnOutcome.violation(_, spilled:)`, PROCESS-5); discovery and the pre-flight, which send `/clear` alone, only
log it — a configuration folder Glint cannot be sure of would otherwise raise a false note on every discovery.
**At launch** (`ClaudeActSession.sweepLeftovers`, PROCESS-6): a run Glint could not end — a crash, a force quit, a
power cut; a normal quit ends the act first — leaves its slot's folders, and with them perhaps a spill and its log
folder. A launch with no slot folder left asks nothing, not even the login shell; otherwise, under the one-operation
lock, every slot no one holds has its project folder, its log folder and its two folders removed by the same rules,
and anything left raises the same note (`ActRecipe.sweep`). What an act leaves by design is T26's: a lock file per
slot, and the CLI's own `~/.claude.json` entry for each slot's folder.

**Discovery** (`ClaudeActSession.discover`, free): the recipe with the wildcard and no bound tool, `/clear` at
0 and at the wildcard's offsets (~3, 10, 20, 30 s) until every account connector is settled, reading
`init.mcp_servers` and `init.tools` (F7w: the first `init` 5.3 s after the spawn, all seven connectors); built-in
plugins in its `init` are discovery's one respawn, with them turned off — a second listing refuses. Only
`source: claudeai` servers are offered — the others' names are kept, never shown, only for a binding's deny list; one is bindable when connected, unambiguous, uncollided and every tool
name passes S8's rule. **Learn the fields** (`learnFields`, one small turn): the recipe under `dontAsk` with the
ask rule, the golden message (`ActMessage.learn`, only the validated tool name in it), the model's example
`tool_use` read for its top-level field names and JSON types — never its values. Under `dontAsk` no
`can_use_tool` comes, so **the call's result is the one sign** that something else — a managed hook, a mod —
approved it: the fields are given only once every example call has come back the CLI's denial, and the process
is ended at that result at once, with no grace, before the model reads it and costs another call
(`ActRules.LearnWatch`). A `can_use_tool` (denied), a successful result, or an end — the turn's, the process's,
the timeout, a cancel — with a call still unanswered is a violation ("Claude may have just run <tool> with example
values — check <vendor>"). **L4c measured `dontAsk`**: no `can_use_tool`; a `system/permission_denied` line
(`decision_reason_type: "mode"`), then the call's error result carrying the CLI's own sentence with the tool's
name in it — "Permission to use <tool> has been denied because Claude Code is running in don't ask mode. …"
(`ActRules.dontAskDenial`). Only that sentence for the bound tool, as an error, byte for byte, is "did not run"
(`isLearnDenial`); any other result — a vendor's error after a hook's approval, L2's host denial — is the
violation. Learn runs on the vendor's pattern for a known vendor, else the wildcard.

**What F7 and L4 settled (2026-10-26, §4e):** the recipe flag for flag (F7: each vendor pattern holds the act
invariant, deny lists and `--disallowedTools` by exact name leave exactly the bound tool, `--restricted` keeps
the connectors and drops `memory_paths`); the wildcard is slower (F7x) — longer polls; `measuredRequestKeys`
and `measuredOwnAskReason` (L4a, L4b) — and with them S19's managed-policy verdict; `updatedInput` replaces
wholesale (L4a); `--max-turns 1` (L4b) — in the recipe; the spill (L4a) — removed after every act; `dontAsk`'s
denial (L4c); `mcp_call` — rejected (F7m, below). OWNER-CHECKS items 400 and 401.

**`mcp_call` — rejected (F7m, 2026-10-26).** Its request is `{subtype: "mcp_call", tool, arguments?}`; read
statically (2.1.278), the handler calls the tool on its client directly. F7m measured it on the script's echo
server alone (its allowlist the echo server's `serverCommand`, so no connector could load): **no `can_use_tool`
came before the call, and the echo server ran the tool — with the ask rule, with `--disallowedTools` naming it,
and with a `permissions.deny` rule on it**; only a server outside the allowlist was refused ("MCP server not
connected"). By the design's rule — adopt only if it goes through `can_use_tool` and the deny rules — it is
**rejected**: no product code sends it (`ActProtocolScanTests.noProductCodeSendsMcpCall`, every package, the app
and the helper), and the 1.0 design never depended on it.

#### The act conversation (the owner's block of 2026-11-12; built on M1)

PLAN §3.9's block of 2026-11-12 replaced the typed purpose above: an act is a **conversation** that sees what a
Claude chat would — the user's words, the selection as data in `<selection>`, and the connections the words
named. Claude chooses the tool, the place and the values; reads run without asking; every other call stops at
the card. Everything below is code (`ActConversationScope`, `ActRecipe.Purpose.conversation`,
`ActInvariant.checkConversation`, `ActRules+Conversation.swift`, `ClaudeActSession+Conversation.swift`), each
rule held by its tests, and fitted to **M1** (§4e). **The typed purpose is gone** — `ActScope`, `startTyped`,
`ActTypedRequest`, `ActRules.hold`, `ActMessage.typed` and `ActRefusal.needsPlace` are deleted; the bound act
(the hidden chips, DESIGN decision 234) is unchanged.

**The scope** (`ActConversationScope`): the named connections, sorted, none ambiguous; their tools split by the
user's rules (`ActToolLists`, GlintCore): **reads** the rules let run → `permissions.allow`; **everything else
not Never** → `permissions.ask`, a write the user set to Always allow among it, which Glint answers itself with
the sanitised input; **Never** → `--disallowedTools`. Every name exact and checked once, no tool in two lists,
and **a write is never in the allow list** — a scope that puts one there is refused (`ActScopeProblem
.writeAllowed`, by `ActToolRules.kind`), whatever lists a caller made.

**The spawn** (`ActRecipe.arguments(.conversation(_:))`, `ActRecipeTests.aConversationsArgvIsTheRecipe`):

```
claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages
  --model sonnet --effort low --no-session-persistence --tools "" --setting-sources "" --restricted
  --permission-mode default --permission-prompt-tool stdio --no-chrome --max-turns 12
  [--disallowedTools <Never tools, then what the one respawn added — exact names>]
  --settings <slot>-config/settings.json --system-prompt-file <slot>-config/act-system.md
```

`--include-partial-messages` streams Claude's words (M1 f: the `init` unchanged by it). The model is
`ActRecipe.conversationModel`, **`sonnet`, a constant** whatever the session's own (`ActRecipe.model(for:
configured:)`), at low effort. **`--max-turns 12` counts per message** (M1 e) — one unit is one assistant API call
(L4b) — and `error_max_turns` is a normal turn end: the process takes the next message. The settings: the
vendors' measured patterns, sorted, when **every** named connection is a measured vendor's (two or more entries in
one list are unmeasured), else `https://*/*`; every other server seen and `claude-in-chrome` denied by name;
hooks off; `permissions: {allow: [reads], ask: [the rest not Never]}`. `ActRecipe.neverFlags` is unchanged —
`--allowedTools` among them: allow lives only in the settings file, which a test reads. The environment, the
slot pool, the spill removal and the launch sweep are the act recipe's — the spill removal also mid-conversation
(**What the CLI saves**, below). The system prompt is
`ActMessage.conversationSystemPrompt`, fixed and **not yet measured** (M2).

**The invariant** (`ActInvariant.checkConversation`) runs on the `init` the pre-flight `/clear` brings **and on
the one after every user message written** (M1 c) — each passes in full or ends the conversation. Per named
connection, a bound act's hard refusals (ambiguous or colliding name, listed twice, not `claudeai`, a reconnect
or unknown status); `tools` may be any tool the process loaded and none other: a listed Never tool refuses at
once (`a disallowed tool is listed`), an unseen one — **new since discovery: disallowed, never adopted** — or an
unattributed one spends the one free respawn, as do the wrong mode, a plugin and another server. It waits until
every named connection is `connected`, and a wait that runs out names the first that is not
(`firstNotConnected`). A name listed twice, or nothing listed, refuses.

**The messages.** The first is `PromptBuilder.actConversationMessage`'s and nothing else's: the session writes
only a message that opens with the fixed instruction line (`ActMessage.opensConversation`), and refuses any other
before anything spawns. A follow-up is `PromptBuilder.followUp`'s (`ActMessage.isFollowUp`), text only — an image
is never sent — written only while the conversation is idle (`ActSendAnswer.sent`; mid-turn `.busy`, the words
stay in the field; ended `.ended`). Neither can begin with "/" (G8).

**The flow** (`ClaudeActSession.runConversation`): spawn → `/clear` → its `init` → `.connected` → the first
message → turn ⇄ idle → ended, on **one process for the conversation's life**, the session's one operation
(discovery meanwhile is `.busy`). In a turn, Claude's words come from the text deltas alone, a paragraph break
before a new assistant message after words, never the whole message again (`.text`); a call of a read the rules
allow is a step (`.looking`, with every URL and address in its input) and its result `.callEnded(.lookedUp)`;
every `can_use_tool` passes the gate (`ActRules.conversationGate`): wrong routing — no id, not `claudeai`,
another server, a tool the process did not load or not under its server's prefix, no tool use id — **ends** the
conversation (deny with `interrupt`); an input the card cannot show — not an object, a hidden character in a
fixed leaf, no binding — **refuses the call** only (deny without `interrupt`, `hiddenMessage` or
`deviationMessage`); anything else is **held** (`.hold(ActReady)`, its proposal `ActProposal.held`'s: strings off
the identity list editable, every other leaf fixed; `askedByGlint` false for a tool in the allow list — someone
else's rule asked, never sent without a press, PLAN §3.9 constraint 4). Holds come one at a time (M1 d); the
ledger keeps any number.

**The decisions** (`ActSession.decide`): **allow** — the token (`ActRules.mayCommit`: this process, this request,
these values) and `fit` (the proposal's constant: fixed leaves byte-equal, no key added or dropped, editable
leaves strings, 20,000 scalars at most) — then `allow` with `updatedInput` the card's object; **change** — a deny
**without** interrupt carrying `"The user wants a change: <words>"` (`ActRules.changeMessage`; blank or over 2,000
scalars refused, never cut); **decline** — a deny without interrupt carrying `ActRules.declineMessage`. The card's
timeout (5 min) denies the same way with `expiredMessage`. The turn and the process go on, and Claude revises
(M1 b). `updatedPermissions` is never sent.

**The ledger** (`CallLedger`) judges every `tool_result` by its `tool_use_id`: a read's is `.lookedUp`; an allowed
call's success is **Sent** (`ActSent.sentInput` the card's object), its error the vendor's, shown inert; a call
Glint denied counts as not run only on a **confirmed denial** — an error, and the CLI's own word (`tool_result_meta
.non_execution_kind` `permission-rule` (M1 b) or `user-rejected` (L2), or L2's text) or Glint's own message back
byte for byte (M1 b); a held or withdrawn call likewise only on the CLI's word. **May have happened** —
the conversation ends: a result for a call Glint never allowed (`resultWithoutAllow`); an id it never saw
(`foreignResult`); a withdrawal unresolved, or one that crossed the allow; an allowed call with no result at the
turn's end (`noResultAfterAllow`) or the process's (`endedAfterAllow`); an **asked** call nobody asked Glint
about and no result came for (`unansweredCall` — reads run unasked by design). `secondCallAfterAllow`,
`parallelCalls` and `noCall` are the bound act's alone. **A call to a tool the process never loaded** — a name
Claude guessed for a connection outside the scope, a Never tool — never reaches Glint: 2.1.278 answers it itself,
before any permission check, with an error carrying no `tool_result_meta`, `<tool_use_error>Error: No such tool
available: <name>` then a hint (`. …`) or nothing, then `</tool_use_error>` (read from its binary: `uG` and the
streaming executor's `addTool`; never run live). The ledger keeps such a call apart (`.notLoaded`), takes only that
text for that very name as not run (`ActRules.isNoSuchTool`), and the turn goes on, nothing shown; any other result
for it — a success, a vendor's error, other text — is `resultWithoutAllow`, since a tool joining mid-turn under
someone else's allow could run, and one with no result by the turn's end is `unansweredCall` (the review's F3). A
loaded tool's "no such tool" — its server dropped mid-turn — still ends the conversation: Glint expects to be
asked about it.

**Timers** (`ClaudeActSession.Configuration`): before a decision 5 min (`expiredMessage`, the conversation stays);
after an allow 6 min (may have happened); after a withdrawal 60 s; a turn silent for 6 min with nothing of
Glint's pending (`ActRules.turnSilence`: may have happened after an allow, else refused); idle 10 min
(`ActRules.conversationIdle`, T25: `.ended(.idle)`, quietly). **The silence is the CLI's, never the user's** (the
act review's F5): it counts from the CLI's last line or Glint's last deny — a change, a Cancel, an expiry — and is
not checked at all while a card is held or an allowed call is out, which `afterAllow` bounds on its own; so a long
wait at a card never leaves an allowed call less than its 6 minutes, nor ends a turn the CLI is answering.

**What the CLI saves** (T26; the review's AC-SPILL). Reads run unasked, so a lookup over 50,000 characters — a
channel's history, a long page — is saved by the CLI to the act's own project folder (L4a) mid-conversation, and
Claude cannot open it (`--tools ""`). The session removes that folder (`removeSavedResults`, by
`ActRecipe.removeProjectFolder`'s rules, the slot's lease held) **whenever the CLI waits on Glint**: at every turn's
end, and when a call is held — or a result comes in while one is — with no read or allowed call of the turn still
running (`CallLedger.hasRunningCall`), so never while the CLI could be writing there. 2.1.278 makes the folder again
before the next result it saves (read from its binary: it creates `tool-results/` before each write, refusing a link
on the way). A folder Glint has to leave raises `.spilled` at once, once a conversation. At the conversation's end
the folder goes too, as after every act.

**The ends** (`ActConversationEnd`): Esc, a close, sleep or quit deny every held call — all but the last without
interrupt, the last with it (L2) — or, with none held mid-turn, send the control `interrupt`; then `closed` (idle,
nothing held), `refused(.cancelled)`, or may have happened after an allow. **Esc at the first of two calls from
one message** (M1 d: the second is asked about only once the first is answered): the second is still unasked, so
the end rests on what the CLI writes for it. 2.1.278's streaming executor drains a queued call after an abort as a
synthetic error carrying L2's denial text and `toolDenialKind: "user-rejected"`, printed as `tool_result_meta`
`non_execution_kind: user-rejected` before the interrupt note (read from its bundle, never run; the act review's
F1, refuted on that reading) — which the ledger takes as not run, so the word stays `refused(.cancelled)`. With no
such line it would be `unansweredCall`. `act-chat-two-asks` writes that line (DERIVED), and
`escAtTheFirstOfTwoAsksIsCancelled` holds both ends, in memory and on the fake child process. The process's death: `closed` when
idle, else refused, or may have happened after an allow. As every act, the process's lines are read until its
output closes, and the word only moves towards may have happened (`ActRules.lastWord(after:ledger:late:)`): the
breaker's evidence — a call the provider ran on its side (ACT-1), or a late result the ledger ends on with a
violation that trips, every result of a `user` line judged — replaces whatever the word said, a "may have happened"
that does not trip included, and only one that already trips stands (ACT-2); otherwise only a word that says nothing
was sent can change. **Every caller is answered**: a follow-up, a decision or a commit a flow
cannot use is answered at once (`answerStale`) — in every flow's loop and in `finishOperation` — never left
waiting.

**Unmeasured:** Sonnet on the recipe and the system prompt (M2: whether lookups run unasked, `save_issue`'s held
shape, connect and hold latency); two URL entries in one allowlist; an organisation's ask (S19's `lstat` check and
`askedByGlint` stand); `control_cancel_request` (never captured, P14); an `interrupt` with no call held.
`Tools/fake-claude.sh`'s `act-chat-*` modes answer as M1 measured, from the `chat*` lines of
`Tools/fixtures/fake-claude-act.jsonl` (`ActConversationProcessTests`).

### 3.13 The Claude Code watch (the owner, 2026-11-17; PLAN §4.11)

Claude Code updates itself every few days, and 2.1.323 stopped every Glint answer and act until a fix (§4f). The
watch tells the owner the day a new release would do that again, before users meet it. It is **Glint's production
code against a real CLI**, never a re-implementation: `ClaudeCodeWatchTests` (GlintEngines, the test target; the
harness is `ClaudeCodeWatch.swift`) runs `ClaudeCodeEngine` on the real `FoundationProcessHost` with its real
recipe — the empty app-owned folder, the environment stripped, `--settings` — through `warm()`: the pre-flight
`/clear` and its `init` against G1 (§3.3, §3.4), the built-in plugins learned with their one respawn (an in-memory
store), the `/config thinking=false` probe. Then `ClaudeActSession.discover()` on the act recipe (§3.12), sharing the
built-ins learned, as the app shares one store. `warm()` keeps its last failure (`lastWarmFailure`) for the watch to
name; the app never reads it. Since lane A (2026-11-27, §4.12) it accepts what Glint now accepts — a leftover tool
learned, a comfort flag dropped, a stray line skipped, a hook line under managed settings — and its report then says
**Glint adapted to this Claude Code**, the amber channel's marker.

**It passes when Glint would accept the CLI, and fails naming the refusal** — `invariantFailed` with G1's reason,
`cliChanged`, `processDied` for a start-up check never answered, discovery's `ActRefusal` label (`cliChanged`,
`cliShape`, `protocolDrift`, `unexpectedSetup`, `modeChanged`, `invariant`, …) — and also when the pre-flight's `/clear` brings
no `init`: since the fix round's READ-2b Glint stops Claude answers there (`cliChanged`, `ReadModeStop.noInit`),
before anything of the user's is written, and the warm's failure names it. A Markdown report (`GLINT_CLAUDE_WATCH_REPORT`) carries the CLI's version; the capabilities against
`ActRecipe.measuredCapabilities` (one missing: reported, acts still run — O3, §4.12), against Read mode's interrupt receipt (missing:
SIGINT, §3.7), and added or gone since the last measured set (2.1.323's eighteen); the built-ins listed and learned;
the thinking probe's answer; and the `init` keys Glint does not know, as a warning. Names and counts only — never a
path, an id, a connector's name or anything from a model, since there is no model turn.

**It cannot spend usage, even on a signed-in Mac — three ways.** (1) **Signed out, confirmed.** The CLI runs with
`CLAUDE_CONFIG_DIR` an empty folder of the watch's own, given by a stand-in login shell that loads no profile — so
nothing of the shell running it, a token above all, reaches the CLI — and `claude auth status`, spawned as Glint's
status check spawns it, must answer a JSON object whose `loggedIn` is the JSON boolean `false` before anything else
starts (`ClaudeCodeWatch.signOut`). Signed in, a crash, text that is not JSON, a renamed key or a `loggedIn` that is
not `false` stops the watch there, red ("Could not confirm Claude Code is signed out"): "not explicitly signed in" is
not "signed out", and Glint's own status check (`ClaudeAuthStatus`), which reads a non-JSON answer as not signed in,
is not used for it. The lead measured both halves on 2026-11-17 on the owner's signed-in Mac: `claude auth status`
with an empty `CLAUDE_CONFIG_DIR` printed `{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty", …}`
and **exited 1**; and `/clear` signed out was answered locally with `conversation_reset`,
`system/background_tasks_changed`, the `init` (`tools`, `mcp_servers` and `plugins` empty, 18 capabilities,
`apiKeySource: "none"`) and a local `result`. (2) **The stdin guard** (`ClaudeCodeWatch.StdinRule`, `GuardedHost`):
every line written to the CLI is judged — Glint's two local commands exactly, an interrupt control request, the act
recipe's deny and declined elicitation — and any other line is never written: the process is killed and the watch
is red (`aUserMessageNeverReachesTheCLI`, mutation-tested: a guard that lets every line through puts the user's
words in the fake and turns it red). `/config thinking=false`, the one command a CLI might send to the model, goes
only to a process whose last `init` said `apiKeySource: "none"` — no API key to bill — or the process is killed
(`theSettingGoesOnlyWhereNoAPIKeyCouldPay`). (3) **The output tap**: a `stream_event`, or an assistant message that
is not the CLI's own `<synthetic>` one, kills the process and turns the watch red.

**Gate** (CLAUDE.md): `GLINT_CLAUDE_WATCH` unset — silent and green, every ordinary `swift test` and `ci.yml`; `1`
with no usable CLI — red with a sentence. `GLINT_CLAUDE_PATH` names the CLI, else it is found as the app finds it
(§3.1). Production's own timeouts apply, so the answer is the shipped Glint's.

**How it runs.** Locally, `Tools/claude-code-watch.sh [--claude PATH] [--report FILE]`: stdin closed, prints the
report; it exits 0 only when the suite passed **and** a report was written that says Glint would accept the CLI —
`swift test --filter` with a filter that matches nothing exits 0 having run nothing, so a green `swift test` alone
is never enough (`ClaudeCodeWatchScriptTests`); it installs nothing. Daily, `.github/workflows/claude-code-watch.yml`
runs it on a `macos-15` runner with Xcode 26.3 against what **both** channels serve, `latest` and `stable`. Each
pair fetches, into a fresh folder of its own, the two files Anthropic's installer reads for that version
(`downloads.claude.ai/claude-code-releases/<version>/manifest.json` and `…/<version>/darwin-arm64/claude`;
`claude.ai/install.sh` → `bootstrap.sh`, read 2026-11-29); the binary must match the manifest's SHA-256
(`platforms["darwin-arm64"].checksum`), pass `codesign --verify --strict` and Apple's designated form for
**Developer ID Application** — the Developer ID CA and leaf markers (`certificate 1[field.1.2.840.113635.100.6.2.6]`,
`certificate leaf[field.1.2.840.113635.100.6.1.13]`), Team ID `Q6L2SF6YDW`, identifier `com.anthropic.claude-code`,
the requirement the owner's 2.1.323 carries (`codesign -d -r-`, read without running it) — and be a Mach-O; only then
is it made executable, and **nothing of Anthropic's runs before that**. The documented installer (`curl -fsSL
https://claude.ai/install.sh | bash -s <version>`, code.claude.com/docs/en/setup) is not used: it downloads the
version the `latest` channel names and runs it (`exec "$binary_path" install <version>`) before any signature can be
checked, so until 2026-11-29 the latest binary ran unchecked for every pair (the safety-core review's WATCH-4). The
file fetched is the one the installer leaves in `~/.local/share/claude/versions/<version>`: the owner's 2.1.323 has
its manifest's SHA-256 and size (measured 2026-11-29); that it runs from the watch's own folder on a runner is
unmeasured until the owner's first dispatch. It runs from the **latest Glint release tag's** checkout (the default branch until 1.0), with a
second run from the default branch that never alerts. Which versions, against which Glint, and what was told are
§4.14's: a red pair fails the run every day until a release fixes it, and amber is told once by "Claude Code
watch: Glint adapted". Signed out on a runner with no account and no secret; nothing is posted (RELEASING.md says
what he does next).

**What it cannot check.** No model turn ever runs, so not: a turn's own `init` and stream on the new CLI, the
thinking setting's effect, an interrupt's receipt, `can_use_tool`, an elicitation, a hold, an allow or a deny on a
real call, the ledger's reading of a vendor's result. Signed out, Claude Code lists no connector, so discovery
lists none and nothing that needs one — a bound act's or a conversation's invariant, the gate, the connect flow —
runs here. And signed out, a `/config thinking=false` the CLI would send to the model is answered without one, so a
"not answered locally" there means the app's first try per version may cost a turn (§3.3). **`Tools/spike-act.py`'s
M1 probe, on the owner's say**, covers the act side on a new version (§4f's re-run of 2026-11-17 is the pattern);
the owner's OWNER-CHECKS pass covers the rest.

**Proved on fakes** (`ClaudeCodeWatchFakeProofs`, `ClaudeCodeWatchGuardTests`; always run): green on
`fake-claude.sh --protocol answer` and `cli-2.1.323` with `act-discovery`; a new built-in learned and named; red on
`tool-in-init`, an installed plugin (both recipes), `die-at-start` (added for this: the first `/clear`'s first line,
then exit 1), `silent`, `act-clear-not-local`, a CLI that says it is signed in, and an `auth status` that confirms
nothing (no JSON; `loggedIn: 0`). The stand-in `claude` answers `auth status` as 2.1.323 does signed out: that JSON,
exit 1. Each new assertion was mutation-tested.

**Measured on the real CLI, 2026-11-17** (the lead, `Tools/claude-code-watch.sh` on the owner's signed-in Mac,
Claude Code 2.1.323): **green**. Signed out confirmed; `/clear` ×2 and `/config thinking=false` ×1, nothing else
written; Read mode's pre-flight `init` passed G1 with no built-in plugin listed once `--settings` turned the
measured three off; **`/config thinking=false` answered locally** (`local_command`) — §3.3's first row, measured
signed out through the watch; act discovery passed the act invariant and listed no connector (signed out); every
capability `ActRecipe.measuredCapabilities` names present, none added or gone since §4f; no `init` key Glint does
not know. That run predates the stricter sign-out check and the `apiKeySource` guard above; the lead re-runs it.

**Minors for after 1.0** (the review of 2026-11-17, not fixed): `SessionRules.checksOtherEngineFirst` builds the
row with `canCheckForUpdates: false`, so a Release build waits for the other engine's status before a row whose
action will be `Check for updates`; the row's `Check for updates` reads `UpdateAvailability.ready` and not Sparkle's
`canCheck`, so during a session Sparkle cannot interrupt it does nothing; Glint's own status check
(`ClaudeAuthStatus`) read an `auth status` it cannot parse as "not signed in" — since lane A it is unknown (`.error`),
never signed out (§4.12, CR-14); and the `api_retry` errors mapped to `.protocolDrift` (`invalid_request`, `server_error`,
…) still read "Claude engine needs an update / How to update" (§3.11).

---

## 4. Codex engine recipe (PLAN §4.4)

Status: **built in M4** — `CodexEngine` and its recipe, pre-flight, protocol builders and mappings in
`Packages/GlintEngines/Sources/GlintEngines/Codex/` — **against the pinned 0.155.1 schema and the no-usage
probe of §4.8, not against a live turn.** No signed-in run of `codex app-server` has happened on this
machine, so nothing below that happens during a turn, a sign-in or a rate limit is VERIFIED; those rows say
STATIC (the schema) or UNVERIFIED, and each is the owner's final-pass check. Every wire shape here is the
schema's (`Tools/fixtures/codex-schema/0.155.1/`), and the tests hold every line the engine writes to it
(§4.6). The owner's decision of 2026-10-05 — layered safeguards, with an accepted residual risk — is PLAN
§4.4 and THREAT-MODEL T19; this section is how it is built.

### 4.1 Install, discovery and the spawn

- **Install** (`CodexRecipe.setupGuide`, pinned verbatim by `SetupGuideTests`): `brew install --cask codex`,
  then `npm i -g @openai/codex`. The tested version is **0.155.1** (`CodexRecipe.testedVersion`); neither
  command pins it (a cask command cannot; whether the npm one should is the owner's call).
- **Connect** is in the app, not in Terminal: `.inApp`, the browser sign-in first and the code beside it (§4.2,
  sign-in; `.inAppDeviceCode` until 2026-11-29). Layout (b) is a home no
  Terminal command signs in.
- **Discovery:** `CLILocator` `.codex`, the same ordered search as Claude's (§3.1); locating reads the
  filesystem and executes nothing.
- **Auth layout (b), decided 2026-10-05** (§4.3). Under `<AppSupport>/Glint/`:

  | Folder | Is | Rule |
  |---|---|---|
  | `codex-home/` | `CODEX_HOME` | 0700, created before every spawn; holds Glint's `config.toml` and whatever Codex writes (§4.8: its sqlite stores, `installation_id`, the bundled skills; its `auth.json` after a sign-in — never read by Glint). |
  | `codex-cwd/` | the cwd of the process and of every thread | 0700, **must be empty**: a file there is a refusal (`.invariantFailed`), never tidied, as for Claude. |
  | `codex-root/` | `HOME` | 0700, app-owned: with the real `HOME`, the user's own skills under `~/.agents/skills` were found even with an isolated `CODEX_HOME` (§4.8). |

- **`config.toml`**, written by Glint — atomically, owner-only (0600), **rewritten on every spawn** so a
  stale or edited one (or a symlink in its place) never survives — is exactly the text the probe started
  the server with, which `--strict-config` accepted whole (`CodexRecipeTests` pin it byte for byte):
  top-level `web_search = "disabled"`; under `[features]` every tool-like flag the probe found on, and
  `memories`, set `false` (`shell_tool`, `view_image`, `sleep_tool`, `unified_exec`, `unified_exec_tty`,
  `shell_snapshot`, `code_mode_host`, `hooks`, `multi_agent`, `apps`, `tool_suggest`, `plugins`, `in_app_*`,
  `browser_use*`, `computer_use`, `remote_plugin`, `plugin_sharing`, `image_generation`,
  `skill_mcp_dependency_install`, `skill_search`, `guardian_approval`, `goals`, `tool_call_mcp_elicitation`,
  `workspace_dependencies`), and `skip_host_skill_discovery = true`; and one `[[skills.config]] name = …
  enabled = false` for each of the six skills Codex seeds (`imagegen`, `openai-docs`, `plugin-creator`,
  `review-agent`, `skill-creator`, `skill-installer`). Nothing else: the probe's `--strict-config` accepted
  exactly this text, and a key it did not try could stop the server starting. **Since 2026-11-26 (§4.10)**
  two additions, by the owner's rule (O2): `[skills.bundled] enabled = false` after the features — Codex's
  own switch for the skills it ships, `BundledSkillsConfig` in the config schema of 0.155.1 and of 0.172.0,
  **started under `--strict-config` on 0.172.0 on 2026-11-27**, where it alone hides `create-statusline`, so no
  bundled skill was learned (the owner's probe O13 2, OWNER-CHECKS 741) — and what an unseen Codex version
  taught: each learned flag `= false` after Glint's own, each learned bundled skill one more
  `[[skills.config]]` entry after the six. Not in it, and owner's
  decisions (§4.9): `[analytics] enabled = false` — a key the pinned schema types
  (`v2/ConfigReadResponse.json#/definitions/AnalyticsConfig`), so `--strict-config` is expected to accept it
  (**INFERRED**, never started with it); `[history] persistence` (the probe's effective config read
  `"save-all"` — whether anything is written to history by an ephemeral app-server thread is the §4.3
  whole-tree diff).
- **Spawn:** `codex app-server --strict-config`, cwd `codex-cwd/`. **Since 2026-11-26 `--strict-config` is a
  comfort flag** (XR-7, §4.11): a process that ends at start-up with it, before answering `initialize`, and
  whose stderr names the flag or a key Glint wrote, is spawned once without it, and when that one's server
  checks all pass the version it names keeps it off (`engines.chatgpt.comfortsDropped`); one that names one of
  them without the flag refuses in the changed words; a start-up death that names nothing of Glint's is
  "Codex stopped during its start-up check", with no second spawn and nothing recorded. What holds the config
  to its word is the live checks, with it or without it. **Environment:** the captured login-shell
  environment (§3.2), with `HOME` = `codex-root/` and `CODEX_HOME` = `codex-home/`. What the 0.155.1 binary
  reads was taken from its strings (**STATIC**, `strings -a`, 2026-10-06, nothing executed; what each
  variable does is **INFERRED** from its name and Codex's source):

  | Rule | Removed | Why |
  |---|---|---|
  | **Every `…_API_KEY`** | `OPENAI_API_KEY`, `CODEX_API_KEY` (the two it authenticates with), any other provider's | per-token billing, never Glint's (PLAN §5) |
  | **Every `CODEX_…` and `OPENAI_…`**, by prefix — but `CODEX_CA_CERTIFICATE` | credentials (`CODEX_ACCESS_TOKEN`, `CODEX_CONNECTORS_TOKEN`, `CODEX_GITHUB_PERSONAL_ACCESS_TOKEN`, the `OPENAI_IDENTITY_TOKEN_FILE` / `OPENAI_FEDERATION_RULE_ID` / `OPENAI_WORKLOAD_IDENTITY_CONTEXT` federation); where requests and the sign-in go (`OPENAI_BASE_URL`, `CODEX_APP_SERVER_CHATGPT_BASE_URL`, `CODEX_AUTHAPI_BASE_URL`, `CODEX_REFRESH_TOKEN_URL_OVERRIDE`, `CODEX_REVOKE_TOKEN_URL_OVERRIDE`, `CODEX_APP_SERVER_LOGIN_ISSUER`, `CODEX_APP_SERVER_LOGIN_CLIENT_ID`, `CODEX_AGENT_IDENTITY_*_BASE_URL`, `CODEX_CLOUD_TASKS_BASE_URL`, `CODEX_OSS_*`); a remote exec server (`CODEX_EXEC_SERVER_*`); `CODEX_PERMISSION_PROFILE`; folders outside Glint's (`CODEX_SQLITE_HOME`, `CODEX_ROLLOUT_TRACE_ROOT`); and the user's own `CODEX_HOME`, which is then set to Glint's | a login shell must not decide any of these; by prefix, so one a later Codex adds is removed before anyone knows it |
  | Other credentials it reads | `AWS_BEARER_TOKEN_BEDROCK`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`, `AWS_CONTAINER_AUTHORIZATION_TOKEN(_FILE)`, `AWS_WEB_IDENTITY_TOKEN_FILE`, `AZURE_CLIENT_SECRET`, `AZURE_FEDERATED_TOKEN_FILE`, `GOOGLE_APPLICATION_CREDENTIALS`, `NODE_REPL_AUTH_TOKEN` | ways to bill or sign in that are not the ChatGPT sign-in |
  | A config folder | `XDG_CONFIG_HOME` | beside `HOME`, which is Glint's |

  **Kept on purpose** (`CodexRecipeTests` pin each): `PATH`, `LANG` and the rest of the shell's ordinary
  variables; the proxies `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `NO_PROXY`; every custom-CA setting the
  binary reads — `CODEX_CA_CERTIFICATE`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `CURL_CA_BUNDLE`,
  `NODE_EXTRA_CA_CERTS` — so a corporate proxy keeps working, as for Claude (THREAT-MODEL T7); and the
  non-secret `AWS_REGION`/`AWS_PROFILE` (`~/.aws` is not found under Glint's `HOME`).

  **`OPENAI_BASE_URL` is removed — decided 2026-10-06 in the M4 review, the owner's to reverse (§4.9).** A
  user may set it on purpose, for another tool, a gateway or a local model; under a ChatGPT sign-in it
  would send the signed-in request, the selection in it, to that address (**INFERRED** from Codex's provider
  code: the ChatGPT backend is the default only when no base URL is set). Claude keeps `ANTHROPIC_BASE_URL`
  by PLAN §4.3; a proxy belongs in `HTTPS_PROXY`, which both keep. Nothing of Glint's own environment is
  added; no Codex counterpart of `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` is known
  (`CODEX_INTERNAL_APP_SERVER_REMOTE_CONTROL_DISABLED` exists but is internal; remote control is reported
  `disabled` and is a tripwire otherwise, §4.2). `account/read` refusing anything but a ChatGPT account
  (§4.2) is the check behind every list. `CodexSpawnTests` assert the exact environment the engine launches
  with.

### 4.2 JSON-RPC: the pre-flight, a turn, and everything else

One long-lived `codex app-server` per engine, newline-delimited JSON-RPC over stdio, **no `jsonrpc`
member** (VERIFIED, §4.8), through `JSONRPCConnection` (stage 1): every call has its own timer, a late
answer is ignored, and every server request is answered exactly once.

**The pre-flight — the G1 analogue (THREAT-MODEL T19 layer 3).** No user text is written until the live
server has passed every check below; any failure **refuses**: the turn ends `.invariantFailed` ("ChatGPT
engine needs attention: …"), nothing is sent, the process goes, and every later turn is refused until a
respawned process passes (ARCHITECTURE §3.5, as Claude's). Each check is a value in `CodexPreflight`,
tested on the probe's own answers (so a check that would refuse every real 0.155.1 server fails a test) and
on each way it can fail.

| When | Call | Must report |
|---|---|---|
| Every spawn | `initialize {clientInfo:{name:"glint", title:"Glint", version}, capabilities:{experimentalApi:false}}` | `codexHome` is Glint's (compared as a folder). `userAgent` is logged (it names the version, G11). Then the `initialized` notification. |
| Every spawn, and again before every thread but the first on a process spawned for that conversation | `configRequirements/read` | `requirements: null`. Non-null is a managed policy that can override Glint's settings: refused. |
| 〃 | `config/read {cwd, includeLayers:true}` | `web_search == "disabled"`; no `tools.web_search`, no `mcp_servers`; Glint's `config.toml` is a `user` layer and no other user file is; no `project`, `mdm`, `enterpriseManaged`, `legacyManaged*` or unknown layer at all; a `system`, `packagedDefaults` or `sessionFlags` layer only if it adds nothing — the 0.155.1 server lists `/etc/codex/config.toml` as an empty `system` layer even where no such file exists (the probe), so an empty one is no evidence; `origins` reported, `web_search`'s among them (an empty map passed "every origin is Glint's" with nothing in it — the M4 review), and **every origin** names Glint's file. |
| 〃 | `skills/list {cwds:[cwd]}` | Exactly one entry, for Glint's folder (an empty `data` reported nothing and once passed); no skill in it `enabled` (one that does not say is not taken as disabled). **Since 2026-11-26:** when every enabled skill is one Codex ships that Glint's list predates — scope `system`, no plugin, at `<CODEX_HOME>/skills/.system/<name>/SKILL.md`, a name `[a-z0-9-]{1,64}`, none the config already names off — it is learned off once a thread names the version (§4.10); any other enabled skill refuses. |
| 〃 | `hooks/list {cwds:[cwd]}` | Exactly one entry, for Glint's folder; no hook in it, enabled or not. |
| 〃 | `plugin/installed {cwds:[cwd]}` | No plugin installed or enabled. An empty `marketplaces` passes: it is the probe's own answer, and this call names no folder it must report. |
| Every new thread, **after its thread checks** (XR-22, §4.11) | `account/read {refreshToken:false}` | `account.type == "chatgpt"`. `null` → `.notSignedIn` (not a refusal). `apiKey` or `amazonBedrock` → `.invariantFailed`: Glint never bills per token. It gates only `turn/start`: a signed-out Codex still reaches every check below, on a thread that carries only Glint's own prompt. After `account/updated` it is asked again before the next `turn/start` on a kept thread and before a follow-up too (§4.11). |
| 〃 (once per spawn, MD-2) | `model/list` | Read for the effort mapping (below) and the model asked for; a failure leaves the model's default effort. An empty list asks for no model; one whose every entry Glint cannot read is not empty, and asks for the model chosen (§4.11, R7); a listed model whose `upgradeInfo.retirementAt` has passed asks for the first successor still listed, else none. |
| 〃 | `thread/start {sandbox:"read-only", approvalPolicy:"untrusted", approvalsReviewer:"user", ephemeral:true, cwd, developerInstructions, model?}` | `sandbox == {type:"readOnly"}` with no `networkAccess: true`; `approvalPolicy == "untrusted"`; `approvalsReviewer == "user"`; `cwd` is Glint's; `instructionSources` empty; `thread.ephemeral == true`; `thread.path` null; `model` as asked when one was. The thread's `cliVersion` is logged, and logged again as untested when it is not 0.155.1 (§4.6). The first four are checked again on every `thread/settings/updated` (tripwires, below). |
| 〃 | `experimentalFeature/list {threadId}`, **every page** | **Every flag Glint's config switches off is reported, and reported off** — but `unified_exec`, below. An allow-list of what is enabled passes an empty list, and a server that stopped reporting its flags would pass with every tool on (the M4 review); the probe reported 142 entries, all of Glint's among them. And every enabled feature is allowed **by name**: the harmless set §4.8 lists (`content_item_kinds`, `enable_request_compression`, `unbounded_connection_retries`, `skip_host_skill_discovery`, `mentions_v2`, `auth_elicitation`, `personality`, `fast_mode`, `compaction_image_budget`); `unified_exec` **only while `shell_tool` is reported disabled** (**UNVERIFIED** that it gates it — the owner's adversarial turn); and nine flags the probe reported enabled at stage `removed` (`unified_exec_zsh_fork`, `terminal_resize_reflow`, `sqlite`, `tool_search_always_defer_mcp_tools`, `resize_all_images`, `item_ids`, `steer`, `collaboration_modes`, `tui_app_server`), **only at that stage** — a removed flag no longer switches anything, so config cannot turn these off; that they are harmless is **UNVERIFIED**, from the stage alone. Anything else enabled — a tool Glint switched off reported back on, or a new default-on flag in a later Codex — refuses. **Since 2026-11-26 (§4.10, the owner's O2):** a new default-on flag is learned off when that is the whole failure and the check runs again after one restart, which must report it off; one on the keep-at-default list or holding a protection word is left on, allowed and reported; any flag at stage `removed` is allowed by its stage, unless Glint has ever switched it off — then it has become permanent and refuses. |
| 〃 | `mcpServerStatus/list {threadId, detail:"toolsAndAuthOnly"}` | No server, every page. |
| 〃 | `app/installed {threadId}` | No app enabled or callable. |

A pre-flight call the server answers with a JSON-RPC error is a check that did not pass: refused. One it
does not answer within `requestTimeout` (10 s, **UNVERIFIED** bound — every probe answer was immediate)
ends the process (`.processDied`), so a late answer is never read as anything.

The server checks a spawn runs count for its first thread only when the spawn was for that conversation, in
the same op. A process spawned for a status, the models or a sign-in can live for the whole of Choose your
AI — each status re-arms its teardown — so the turn that later makes it the warm one runs them again (the M4
review found the first thread skipping them however old they were).

**One thread per conversation.** A first turn uses the thread already there when it was started for the
same system prompt and model — `warm()` and `prepare(for:)` start one — and otherwise drops it and starts
another; a follow-up is a `turn/start` on the same thread. `endSession()`, ordered after the live turn
(G7), drops the thread: Glint forgets it at once and sends `thread/unsubscribe {threadId}` (a server that
does not answer it is ended). The next conversation is a new thread — a context nobody has to take on
trust (that a new thread remembers nothing is **UNVERIFIED** live; owner's final pass). A thread the server
closes (`thread/closed`) ends the conversation, and a turn written to it.

**A turn** (STATIC — the schema; no live turn has run):

| Step | Message | Engine |
|---|---|---|
| Write | `turn/start {threadId, input:[{type:"text", text}], effort?}` | `effort` on a first turn only — it is sticky for later turns (the schema), so from M10a a change of the user's effort applies from the next thread — the request's, which is the user's choice for ChatGPT (`TurnRoute.effort`) — mapped onto the model's own `supportedReasoningEfforts`: Glint's level if listed, else the nearest lower one listed, else omitted (the model's default); never higher. Nothing else: every other field would override the thread's settings for this and later turns. |
| | answer `{turn:{id}}` / `turn/started {threadId, turn}` | **The turn's server id comes from these two only**, whichever is first. Naming it from any event let an earlier turn's late event on the same thread (its token usage after its completion) take the new turn over: one stale delta, then a hang (reproduced first, `CodexTurnTests.lateEvents`). |
| Stream | `item/agentMessage/delta {delta, itemId, threadId, turnId}` | `.textDelta(delta)`. Every event is filtered by process, thread and turn: a dropped thread's late events never reach a new turn. `item/reasoning/*` is never the answer. All agent-message deltas stream, `commentary` phase included (**UNVERIFIED** whether the default model sends any). |
| | `thread/tokenUsage/updated {…, tokenUsage.last}` | The turn's `Usage` (input, output, cached input). |
| | `error {error, willRetry}` | `willRetry: false` is kept as what a `failed` completion without an error of its own failed with. |
| End | `turn/completed {threadId, turn:{status, error?}}` | `completed` or `interrupted` → `.done(usage)`; a turn Glint asked to interrupt → `.done` whatever it says (G5), **unless it is tripwire evidence**: a `failed` with `sandboxError` trips all the same — the Coordinator's 20 s no-delta watchdog interrupts a stalled turn, and a stall is what something trying to run looks like (the M4 review found it ending `.done` and the next turn going to the same server); `failed` → the mapped error (§4.5). |

`turn/start` is accepted or refused at once (**UNVERIFIED** — its answer is the accepted turn, not the
reply); within `turnStartTimeout` (30 s) or the process is ended, so a late acceptance never starts a turn
nobody follows. A JSON-RPC error to it is `.cliChanged` ("Codex changed in a way this version of Glint doesn't
know yet") and keeps the process — but one for its params (−32602, or −32600, which app-server answers when a
request does not deserialize) that carried `effort` is sent once more without it, and that version is never
sent one again (XR-21, §4.11).

The core's contract is that `writeTurn` is synchronous; it is — the turn is marked written and the request
handed to the connection in one step — but the connection is an actor, so the line itself is written a
moment later, on it, carrying this turn's id. Nothing that could follow it onto the process can be written
first: a follow-up, a reset and a respawn all wait for this turn's end, which cannot come on that process
without the server having read its `turn/start`, or without the process ending.

**The tripwires (THREAT-MODEL T19 layer 4).** Any of these, on any thread of the process, ends the live turn
`.invariantFailed` with no more text, sets the refusal, and ends the process — input closed and **SIGTERM
at once**, without the quit grace: the sooner it stops, the less of whatever a tool read can reach the
model (a `turn/interrupt` could only be written behind that close, so the process's end is the interrupt):

- `item/started` or `item/completed` whose `item.type` is not `userMessage`, `agentMessage`, `reasoning` or
  `contextCompaction` — since 2026-11-26 a tool type, or one the pinned schema does not name, also **pauses
  ChatGPT answers for that Codex version and Glint build** (XR-14, §4.11);
- `hook/*`, `item/commandExecution/*`, `item/fileChange/*`, `item/mcpToolCall/*`, `thread/realtime/*`,
  `turn/plan/updated`, `turn/diff/updated`, `item/plan/delta`, `mcpServer/startupStatus/updated`,
  `mcpServer/oauthLogin/completed`, `mcpServer/event/stream/notification`, `item/autoApprovalReview/*`,
  `autoApprovalReview/strictReviewRequired`, `guardianWarning` (`configWarning` was one until 2026-11-26: it is
  now logged and the config and the features checked again, §4.11), and the notifications only
  methods Glint never calls produce (`command/exec/outputDelta`, `process/outputDelta`, `process/exited`,
  `fs/changed`);
- `thread/status/changed` with `waitingOnApproval` or `waitingOnUserInput`;
- `remoteControl/status/changed` with a status other than `disabled` (the probe's);
- `thread/settings/updated` whose `threadSettings` leave what `thread/start` set — the sandbox
  (`sandboxPolicy`), its network, the approval policy, the reviewer or the folder (the model and the effort
  move with Glint's own requests and are not checked; `collaborationMode` is not either, **UNVERIFIED** what
  the server reports by default);
- `thread/environment/connected` for any environment but `local`, the one the probe's threads named;
- `app/list/updated`, if `app/installed {threadId}` run again on the conversation's thread finds an app
  enabled or callable (or does not answer);
- a turn `failed` with `codexErrorInfo: "sandboxError"` (something tried to run — **UNVERIFIED** reading),
  including a turn Glint had asked to interrupt;
- `skills/changed`, if the skills check run again finds one enabled (or does not answer);
- **any server request**, after it has been answered;
- a line that asked something and could not be read (a batch, an id that cannot be echoed, an unreadable
  method). Any other unreadable line ends the turn `.protocolDrift` and ends the process: the server may be
  waiting on it (`JSONRPCConnection`).

**Server requests: refused, every one, never approved** (`CodexProtocol.answer`, answered synchronously by
the connection, exactly once):

| Request | Answer |
|---|---|
| `item/commandExecution/requestApproval`, `item/fileChange/requestApproval` | `{decision:"cancel"}` — "the turn will also be immediately interrupted" (the schema) |
| `mcpServer/elicitation/request` | `{action:"decline"}` |
| `applyPatchApproval`, `execCommandApproval` (legacy) | `{decision:"abort"}` |
| `item/tool/call` | `{success:false, contentItems:[]}` |
| `item/tool/requestUserInput`, `item/permissions/requestApproval`, `account/chatgptAuthTokens/refresh`, `attestation/generate`, anything unknown | JSON-RPC −32601 "Method not found": the schema's only other replies are an empty answer and an empty grant, which are replies, not refusals |

How the server treats each answer is **UNVERIFIED**; the tripwire ends the process either way.

**Interrupt** (G6, the shared ladder of §3.7): rung 1 is `turn/interrupt {threadId, turnId}`. The turn's
server id may not be known yet, so it is waited for within `receiptTimeout` (2 s, **UNVERIFIED** — §5.2
Q5); then the turn's end is waited for as long again. There is no SIGINT rung — for `app-server` it would
end the whole server (**UNVERIFIED**), which is rung 3 anyway — so the last rung ends the turn `.done` and
the process with it.

**Status, models, the meter and sign-in** — read-only calls, on the live process beside a turn when there is
one, else on a process spawned for them on the chain, which is **not warm**: it is torn down after
`controlIdleTeardown` (60 s, a tunable) unused, unless a sign-in is under way, and becomes the warm one the
moment a turn uses it. A turn that finds Codex signed out leaves its process a control one, on the same
teardown: the shared core asks the engine which teardown follows a turn (`scheduleTeardownAfterTurn`), where
it once re-armed the warm one over the control one in the same slot and kept the process 30 minutes (the
second M4 review).

- `status()`: not installed → `.notInstalled` without spawning; else `account/read` (never `auth.json`, G3)
  → `.notSignedIn`, `.ready(email, planType)`, or an error for an API-key or Bedrock account; a refused
  pre-flight is `.error("ChatGPT engine needs attention: …")`. **Within `refusalHold` (30 s, a tunable) of a
  refusal — the pre-flight's or a tripwire's — the status, the models and a sign-in answer with it and spawn
  nothing**, read on the chain so polls queued behind the refusing spawn do not spawn either: Choose your AI
  polls every 2 s, and a refusing server once cost a spawn and a whole pre-flight per poll (the M4 review).
  A turn is never held. **When the hold is over, the control process spawned for the status runs the
  thread's checks as well as the server's** — a thread on Glint's own system prompt, nothing of the user's,
  dropped at once — because most refusals are a thread's (a default-on feature, an MCP server, an app,
  `thread/start`'s fields) and a control spawn's server checks never hear them again: the status read
  `.ready` once the hold ran out while every turn was still refused, and an error row offered the switch to
  it (the M4 review). A thread that passes lifts the refusal; one that fails refuses again and starts a new
  hold, so it is still one spawn per hold. **Since 2026-11-26 (§4.11)** a control spawn runs only
  `initialize` and the managed policy (XR-17), so the re-check runs the server's checks too, and the account
  comes after the thread's (XR-22): a re-check whose every safety check passes lifts the refusal even signed
  out, and then reads `.notSignedIn`. **While a refusal stands, a live process is never answered from as it
  is**: the status and the models re-check it on the chain first, because a sign-in on that very process
  (Glint's card signs in on it) once made the status read `.ready` from it while every turn was still refused
  (the third M4 review). A sign-in is the exception: it needs only a control process, so it neither waits out
  a hold nor re-checks, and a status poll while it runs answers with the refusal rather than re-check — and
  end — the process the user is signing in on.
- `listModels()`: `model/list {includeHidden:false}`, every page, hidden models dropped, the default marked;
  kept until `account/updated` or a sign-in, and read again on every spawn's first thread and, after
  `account/updated` or a completed sign-in, before the next first turn (MD-2, §4.11). Listed
  before any sign-in (§4.8).
- The meter: `account/rateLimits/read {excludeResetCreditDetails:true}` on `refreshUsage()` — **only on a
  running process, never spawning one** — and every `account/rateLimits/updated` push, merged as the schema
  says (a value present replaces; absent or null keeps; only a read clears a limit reached) into one
  `UsageSnapshot`: `usedPercent / 100`, `windowDurationMins`, `resetsAt` read as Unix seconds (**UNVERIFIED**
  unit), `rateLimitReachedType` → limit reached, `ordinaryUsageAllowed` from the last read. **One bucket:**
  the read's `rateLimits` is the schema's single-bucket view (`limitId: "codex"` in the probe-shaped
  fixture); a push that names another `limitId` is not merged — another model's spent bucket once set the
  meter at its limit (the M4 review) — and one that names none is.
- **Sign-in, the browser first** (`beginSignIn(.browser)`; the owner's decision of 2026-11-29 — ChatGPT
  refused his own device-code sign-in that day until device-code sign-in was switched on in its security
  settings, so every user would have met that wall). `account/login/start {type:"chatgpt"}` — **the type
  alone**: the schema's optional `appBrand`, `codexStreamlinedLogin` and `useHostedLoginSuccessPage` are
  **unmeasured** and left out, since each would change the page or where it ends — → `{type:"chatgpt",
  loginId, authUrl}`, `authUrl` being the "URL the client should open in a browser to initiate the OAuth
  flow" (the pinned 0.155.1 and 0.172.0 schemas agree). Codex itself receives the browser's result on this
  Mac — 0.172.0's strings hold `/auth/callback` beside `http://localhost:`, and `starting browser login
  flow` — and ends with `account/login/completed {success, loginId, error}`, read by the device code's own
  handler; `account/login/cancel {loginId}` stops it. **The page is checked before it is yielded**
  (`BrowserSignInPage`, GlintCore): https, a host on the device code's own allow-list (the same set, not a
  copy), no user, password or port, a `redirect_uri` in the query (none is `noRedirect`) and every one —
  any case, first or last, one with no value refused — http on `localhost`, `127.0.0.1` or `[::1]` with no
  user or password, as the host travels (`127.0.0.%31` is not `127.0.0.1`), and no `request` or
  `request_uri` in any case (`requestObject`: a request object the server reads in place of the query,
  RFC 9101 / RFC 9126, can name a redirect the link does not show). The last two since the review of
  2026-11-29: a link with no `redirect_uri` passed, leaving where its result went to the server.
  A page that fails is never yielded: the attempt ends
  `.rejectedPage(host:)` — the host only when it is off the list and holds none of the link's query values of
  eight or more letters and digits, nor the `loginId` (`BrowserSignInPage.refusedHost`), logged through
  `loggableRefusedHost` — and Codex is told to cancel it, which closes its listener. A start Codex refuses, or
  answers in another shape (a stray `loginId` is cancelled), ends `.notStarted`, logged by its shape alone —
  0.172.0 can refuse with `ChatGPT login is disabled. Use API key login instead.` (its strings), never shown.
  A page that passes is yielded once as `.browserPage`, and the card's runner opens it as the answer to the
  user's press (`DeviceCodeSignIn.requestBrowser`). **The wait is bounded**: `browserSignInTimeout`, 15
  minutes (**INFERRED**: long enough for a password, a second factor and a reset email, and past Codex's own
  `Login timed out`, whose length the 0.172.0 strings do not give), after which the attempt ends `.timedOut`
  and Codex is told to cancel; the timeout is the browser's only. Everything else is the device code's
  lifetime and ordering below: the control process kept alive (the attempt pins its teardown), one attempt
  at a time whichever the method — the code asked for beside a waiting browser sign-in ends it, cancel and
  all — the newest call winning, a cancelled login's late completion ignored, a completion held until the
  start's answer names the login, the process ending it `.stopped`. **The link, the `loginId` and every
  query value are never logged** (THREAT-MODEL T6; `CodexRedactionTests`).
- **Sign-in by code, the fallback** (`beginSignIn(.deviceCode)`): `account/login/start {type:"chatgptDeviceCode"}` → `{loginId,
  verificationUrl, userCode}`; the page is checked before it is shown (`DeviceCodeChallenge`: https, a host
  on the allow-list — `auth.openai.com`, `chatgpt.com`, **UNVERIFIED** until the owner's sign-in — no user
  info, no port; the code letters, digits and hyphens) and a page that fails is never shown: the attempt
  ends `.rejectedPage(host:)` — the host only when it is the reason and holds nothing of the code
  (`DeviceCodeChallenge.refusedHost`), logged whole with the reason (`CodexProtocol.loggableRefusedHost`,
  not `loggable`, which stops at 120 characters) — and Codex is told to cancel it. Then
  `account/login/completed` for that `loginId` → `.completed` or `.failed` (the provider's reason, empty
  when it gave none or repeats the code or a link); `cancelSignIn` → `account/login/cancel {loginId}` and
  `.cancelled`; a cancelled login's late completion never ends a newer one; the process ending ends it
  `.stopped`. The endings Glint knows the reason for are typed so the card draws DESIGN §9.5's words, not
  the engine's (M4 review); a completion is followed by `account/read`, so the log says
  whether it took (by plan, never the email) — `status()` is what tells the card. `beginSignIn` returns once
  Codex has answered the start, so a cancel that follows always names this attempt. **Newest call wins:** the
  id is taken before the first wait, so of two `beginSignIn` calls waiting for one process the earlier ends
  `.cancelled` without asking for a code (it was once left open forever), and a `cancelSignIn` made while one
  waits cancels it too. A completion read before the start's answer — the two resume in no fixed order — is
  held until that answer names the login (it once ended the attempt before its challenge was shown). **The page, the code
  and the `loginId` are never logged, in any form** (THREAT-MODEL T6): `CodexRedactionTests` scan every log
  call in `Codex/` for them and print the challenge every way Swift can.

**What the log repeats of the server.** `Codex/`'s own log lines repeat a server's string only through
`CodexProtocol.word` or `loggable` — kept when short and plain, a stand-in otherwise — and log a failed call by
its shape, never its message. The stage-1 `JSONRPCConnection` that carries the connection is narrower than
that: it logs the method and id of each server request, and the id of an answer it could not match, as they
came (category `jsonrpc`, public), by its own rule that ids and method names are chosen by the server binary,
never by the user (`JSONRPCID.description`). Recorded 2026-10-06 after the M4 review found the lane's claim
of "no server string in the clear" broader than the code; not changed, since the connection is shared
stage-1 code and no user content travels in either.

**What the log keeps for the owner's log read** (OWNER-CHECKS item 37, §4.9 items 2, 6, 7 and 8 — added after
the second M4 review found the read promised what nothing logged). Notices in `engines.codex`, each naming its
process by pid: every pre-flight call, `model/list` and `thread/unsubscribe` with its outcome's shape and time;
`turn/start`'s acceptance time; `turn/interrupt`'s answer time, and the wait for the turn's server id when
there was one; each written turn's end, however it ended — its own end, the interrupt ladder's last rung or its
process's death, all through the core's `finishTurn` and its `turnEnding` hook — how, how long after its write and
its first delta, how long after its interrupt, with a census of every notification method and item type the
process sent meanwhile; the ladder's last rung itself, as a notice in the shared core naming the turn and the
process it ends (the third M4 review found neither logged, though the read times `receiptTimeout` by it); every
`thread/settings/updated` (`CodexProtocol.settingsSummary`) and `thread/environment/connected`; each thread's
enabled features and those at stage `removed`; and, as each process ends, how many lines it sent and how many
carried a `jsonrpc` member. Counts, times and schema words only. Both idle teardowns are notices too, so
`log show` has them without `--info`.

### 4.3 The two auth layouts — decided: (b)

**Decided 2026-10-05, (b), the isolated `CODEX_HOME`** (PLAN §4.4), by this section's own rule: (a) — the
user's `~/.codex` with `--ignore-user-config` — needed two live measurements that never ran. It costs a
sign-in inside Glint, separate from any Codex CLI in Terminal, through Codex's own browser sign-in, with its
device-code flow as the fallback (§4.2; browser first since 2026-11-29).
The probe's effective config reads `cli_auth_credentials_store: "file"` (§4.8), so the sign-in is expected
to land in `codex-home/auth.json` (**UNVERIFIED** until a sign-in; S16's keyring case is the other), which
Glint never opens.

What (b) still owes (the owner's final pass, hard rule 6): after one full turn, a whole-tree diff of
`codex-home/` before and after — `state_*`, `logs_*`, `memories_*`, `queue_*`, `goals_*` sqlite with their
`-wal`/`-shm`, `history*`, `sessions/`, `rollouts/`, `log/`, `tmp/`, `shell_snapshots/` — showing no prompt or
answer text, `auth.json` excepted and never read. `ephemeral: true` and `path: null` are asserted on every
thread; what Codex's own stores keep is not something the protocol reports.

### 4.4 Custom instructions

`developerInstructions` carries Glint's system prompt (identity and voice, PLAN §4.5) on every
`thread/start`; `baseInstructions` is never sent (U3), and Codex's base prompt stays. A different system
prompt is a new thread. Whether the instructions are applied (§5.2 Q7) is **UNVERIFIED** — the owner's
final pass.

### 4.5 Errors, and `codex exec --json` is not a fallback

A failed turn's `TurnError.codexErrorInfo` (or the last `error` notification's) decides the kind; the
provider's message rides in `EngineError.message` for the Inspector and is logged `.private`
(`CodexErrors`):

| `codexErrorInfo` | Kind |
|---|---|
| `usageLimitExceeded`, `rateLimitExceeded` | `.rateLimit`, `resetAt` = the later reset of the windows the last snapshot reports spent (`usedPercent ≥ 100`); none spent → nil |
| `serverOverloaded` | `.overloaded` |
| `unauthorized` | `.authFailed` |
| `badRequest` | `.protocolDrift` |
| `activeTurnNotSteerable` | `.busy` |
| `sandboxError` | a tripwire (§4.2) |
| `httpConnectionFailed`, `responseStream…`, `responseTooManyFailedAttempts` | by `httpStatusCode`: 429 → `.rateLimit`, 401/403 → `.authFailed`, 5xx → `.overloaded`, else `.processDied` (**UNVERIFIED** mapping) |
| `contextWindowExceeded`, `sessionBudgetExceeded`, `cyberPolicy`, `misalignmentPolicyViolation`, `internalServerError`, `threadRollbackFailed`, `other`, none, anything new | `.processDied` with the provider's message (no fitting kind; a new one is the owner's call) |

A JSON-RPC error to a call Glint makes as the schema describes it means the protocol moved: since 2026-11-26
`.cliChanged`, "Codex changed in a way this version of Glint doesn't know yet. A Glint update is on its way." —
never "ChatGPT engine needs an update · How to update", which sent the user to the CLI (§4.11). Text arrives only at `item.completed` under `codex exec --json`, so there
is no streaming there; it is **not** a fallback (**U8**: from the docs, not a measurement).

### 4.6 Protocol drift

The app-server protocol is labelled experimental. What is built:

1. **Tested on 0.155.1; no version is enforced at run time.** `userAgent` is logged on every spawn and the
   thread's `cliVersion` on every thread (G11), and a `cliVersion` other than `CodexRecipe.testedVersion` is
   logged as untested (`threadRunsTestedVersion` marks it) — never refused on the number: Homebrew and npm
   update Codex whenever the user's own sessions do. There is no capabilities array to feature-detect
   against, so what holds a later version to 0.155.1's lists is the pre-flight: a flag enabled that is not on
   the allow-list refuses, and so does a flag Glint switches off that is no longer reported off — which also
   refuses an empty or truncated feature list (§4.2; before the M4 review an empty list passed). Whether a
   version other than 0.155.1 should be refused outright is the owner's call (§4.9). **Since 2026-11-26** a
   new default-on flag or bundled skill is switched off and checked again after one restart instead of
   refused (§4.10); the version is the key that is kept under, never compared.
2. **Drift tests that fail loudly.** `SchemaPinTests` pin the schema the binary generated, byte for byte.
   Every line `CodexEngine` writes in `CodexEngineTests` is held to it with its objects closed and its
   methods allow-listed (`CodexConformance`) — a misspelled safety param, which the server would ignore,
   fails there. Every fixture answer and notification the fakes send is held to the schema read open
   (`CodexFixtureTests`).
3. **Fakes**, both answering from `CodexWireFixtures` — the probe's answers, scrubbed, for the pre-flight;
   the schema's shapes for a turn; **not captured**: `CodexFakes`, in memory, with a knob for every
   failure the engine must refuse or survive; and `Tools/fake-codex.sh --protocol MODE` (`normal`,
   `tool-item`, `approval-request`, `feature-enabled`, `not-signed-in`, `rate-limited`, `die-mid-turn`,
   `silent`, `wedged`, and since 2026-11-26 `codex-0.172.0`, `codex-0.172.0-stuck-flag` and
   `codex-0.172.0-user-skill`, §4.10, and `strict-config-refused`, §4.11), a real child process answering from the committed
   `Tools/fixtures/fake-codex-protocol.jsonl` — pinned byte for byte to the Swift fixtures — on which
   `CodexProcessTests` run the engine through real pipes, pids and signals. Neither ever executes `codex`.
   The owner's live run replaces the turn fixtures with scrubbed captures (§5.2).
4. **What a moved protocol does at run time:** an unknown notification is ignored, unless it is a
   tripwire; an unreadable line ends the turn and the process (§4.2), in the changed words since 2026-11-26; a
   turn that ends with a status Glint does not know is delivered as done when it streamed its text, and is
   the changed words when it did not (XR-20); a required field missing from a
   pre-flight answer refuses.

**The process the core reads is a view** (`CodexProcess`): `JSONRPCConnection` is the real stdout's one
reader — an `AsyncStream` has one — and the view's output ends only once every event the connection read has
been handled, so the shared core hears of an exit after the turn's last `turn/completed`, never before it
(`completionBeforeExit`). The quit ladder (§3.8) is the core's; a warm process goes after 30 min idle, a
control process after 60 s.

### 4.7 Machine note, 2026-09-19 — historical; closed 2026-10-05

**Closed, kept for its lessons.** U9's cause was the `com.apple.quarantine` flag on `codex-code-mode-host`;
with the owner's approval it was checked (signed by the same OpenAI team as `codex`) and cleared on
2026-10-05, and `codex app-server` has since started cleanly four times (§4.8; CLAUDE.md, *Spikes*). The
binding rules below no longer bind: the `codex` binary may be executed, on the owner's say-so, one process
at a time — never by parallel agents, and never to spend usage unasked. A **new** Codex version installed by
Homebrew may carry the flag again; if a dialog appears, stop and tell the owner. What follows is the note as
it stood, because its reasoning errors are the lessons CLAUDE.md keeps.

**The binding fact is the symptom.** Executing `codex` on this machine raises a blocking security dialog on
the user's screen, repeatedly. Reported by the user, 2026-09-19.

**The cause is not identified. The `codex` binary itself is not quarantined; the `codex-code-mode-host`
binary it dispatches to is.** An earlier revision of this section claimed a `com.apple.quarantine` attribute
on `codex`, then a later one claimed there was no quarantine attribute anywhere. Both were too broad. What is
true (S10, re-checked 2026-09-19 23:28): `xattr -p com.apple.quarantine` returns `No such xattr` on
`/usr/local/bin/codex` and on the Caskroom `codex`, but returns
`0381;<timestamp>;;<event-uuid>` on the sibling
`/usr/local/Caskroom/codex/0.155.1/bin/codex-code-mode-host`. Since `codex` dispatches to that host binary,
**that is the leading candidate for U9** — a candidate, not a confirmed cause. The `codex` binary is validly
Developer ID signed (OpenAI OpCo, LLC, `2DC432GLL2`, hardened runtime, timestamped 2026-09-18), and
`spctl -a -t exec -vv` returns `rejected (the code is valid but does not seem to be an app)` — the ordinary
result for a command-line tool, not a quarantine verdict.

**Do not treat any attribute check as clearance.** Finding no quarantine flag on `codex` proves nothing about
the host binary, and clearing one would still be a session acting on the user's security state. A session
that re-runs `xattr -l`, sees what it expects and concludes the block is over will put the dialog back on the
user's screen.

**Correction, same day — the rule has already been breached, more than once.** The evidence is
`~/.codex/tmp/arg0/codex-arg0*/`: a `.lock` file plus the symlinks `apply_patch`, `applypatch` and
`codex-execve-wrapper`, all → `/usr/local/bin/codex`. That directory is built by the codex binary itself at
startup; no static inspection command and no Homebrew step produces it. **The name is regenerated per launch,
so cite the pattern and not a name, and treat a missing name as no evidence at all.** At 16:29 it was
`codex-arg09PVWm5` (16:25:14–16:26:02, i.e. after the 16:17 cask install and before this document was first
written); by 23:28 that directory was gone and `codex-arg0eVPCZr` stood in its place, dated 18:37:52. The
rest of `~/.codex` tells the same story: five sqlite stores, `installation_id`, `shell_snapshots/` and
`.tmp/plugins/` all appeared between 18:11 and 18:18 (S11). The binary has therefore been **launched
repeatedly, and later than this section's original reconstruction**, which is the likely source of the
repeated dialog the user is seeing. Earlier revisions of §2.3 and §4 stated the opposite as fact; they were
wrong. See §2.3 and S11.

Therefore, binding on every session:

- **Do not execute `codex` in any form** — not `--version`, not `--help`, not `app-server`, not through a
  script, not to "check whether the dialog still appears".
- Static inspection of the binary (`ls`, `file`, `xattr`, `codesign`, `spctl`, `strings`) is fine and is
  where S9–S16, S18 and S19 came from.
- The M0 Codex spike (`Tools/spike-codex.py`) may be **written** but must not be **run**.

**The only thing that lifts this:** the user states that running `codex` no longer raises a dialog. Not an
attribute check, not a signature check, not a clean `spctl` result, and not a different session's judgement —
the user's own statement. Separately, a sign-in must have happened before the spike can do anything useful
(S11: `~/.codex` has no `auth.json`).

This is a state of the dev machine, not a product rule. It is recorded here because the Codex findings table
(§5.2) stays empty until it is resolved, and because a future session needs to know both why it is blocked
and why the obvious clearance test is not one.

---

### 4.8 Codex 0.155.1, read offline and probed without signing in — 2026-10-05

**How, and what it cost.** `codex app-server generate-json-schema --out DIR` (and `--experimental`) writes the
protocol's JSON schema with no network and no account; three read-only researchers worked from it. Then, with
the owner's approval, the quarantine flag was cleared from `codex-code-mode-host` (signed `Developer ID
Application: OpenAI OpCo, LLC (2DC432GLL2)`, the same team as `codex`; U9 closes) and `codex app-server
--strict-config` was started four times, one process at a time, with an isolated `CODEX_HOME` and cwd in a
scratch folder and a minimal environment. **No account was signed in and no turn was ever sent, so nothing was
spent.** Requests: `initialize`, `experimentalFeature/list` (global and per thread), `configRequirements/read`,
`config/read`, `account/read`, `model/list`, `thread/start`, `mcpServerStatus/list`, `skills/list`,
`hooks/list`, `app/installed`, `plugin/installed`.

**What it settles.**
- **No G1 analogue in the protocol.** Nothing before a turn reports the model's tool set. Tools are feature
  flags, and by default these are on: `shell_tool`, `unified_exec`, `unified_exec_tty`, `view_image`,
  `sleep_tool`, `shell_snapshot`, `code_mode_host`, `hooks`, `multi_agent`, `apps`, `plugins`, `remote_plugin`,
  `plugin_sharing`, `tool_suggest`, `in_app_*`, `browser_use*`, `computer_use`, `image_generation`,
  `skill_search`, `skill_mcp_dependency_install`, `guardian_approval`, `goals`, `tool_call_mcp_elicitation`,
  `workspace_dependencies` (`experimentalFeature/list`, which reports each flag's `enabled` — the assertion).
- **They can be switched off, and the switch can be checked.** With all of them `false` under `[features]` in
  the isolated `config.toml`, `--strict-config` accepted every key and `experimentalFeature/list {threadId}`
  reported them off — **except `unified_exec`, which stays enabled**: the model catalog's `shell_type` for the
  default model is `unified_exec`. With `shell_tool` off it is believed not to be exposed — **INFERRED**, to be
  tested by an adversarial live turn. Also left enabled and harmless by name: `content_item_kinds`,
  `enable_request_compression`, `unbounded_connection_retries`, `mentions_v2`, `auth_elicitation`,
  `personality`, `fast_mode`, `compaction_image_budget`, and `skip_host_skill_discovery` (set, no visible
  effect).
- **Web search:** top-level `web_search = "disabled"` in `config.toml`; `config/read` reports it (S19's
  fail-open was a thread-level key of the wrong type).
- **Skills leak through `HOME`.** Even with an isolated `CODEX_HOME`, `skills/list` found the user's own skills
  under `~/.agents/skills`, enabled. With `HOME` set to an empty app-owned folder they are not found. Codex also
  seeds six bundled skills into `CODEX_HOME/skills/.system/` (`imagegen`, `openai-docs`, `plugin-creator`,
  `review-agent`, `skill-creator`, `skill-installer`); `[[skills.config]] name = "…" enabled = false` turns
  each off, and `skills/list` then reports `enabled: false`.
- **Empty by default in the isolated layout:** MCP servers, hooks, apps, plugins; `configRequirements/read` is
  `null` (no managed policy on this Mac).
- **Works without an account:** `initialize` (reports `codexHome` — assertable), `thread/start`
  (`ephemeral: true`, `path: null`, `sandbox` reported as `{type:"readOnly"}`), `model/list` (models listed
  before sign-in), and `account/read` → `{account: null, requiresOpenaiAuth: true}`.
- **What starting the server writes into `CODEX_HOME`, before any turn:** `state_5.sqlite`, `logs_2.sqlite`,
  `memories_1.sqlite`, `queue_1.sqlite`, `goals_1.sqlite` (with `-wal`/`-shm`), `installation_id`, the bundled
  skills, and — with `remote_plugin` on — a shallow git clone of a plugins repository under `.tmp/`. Whether
  any of these ever holds prompt or answer text after a real turn is the owner's final-pass measurement (Q9,
  U11, hard rule 6); `memories` is off in Glint's config.
- **Protocol corrections** (from the schema): `item/agentMessage/delta` carries `delta`; `thread/start` has no
  `disabledPluginIds`; `turn/interrupt` needs `{threadId, turnId}`; usage is `ordinaryUsageAllowed`; requests
  carry no `jsonrpc` member in the schema; a `turn/start` sent into an active turn **steers** it, so the chain's
  G7/G12 discipline carries over. Sign-in by device code returns `{loginId, verificationUrl, userCode}` with no
  expiry, and completes with `account/login/completed`.
- **No `jsonrpc` member on the wire either — VERIFIED 2026-10-05**, in the run that sent the requests listed
  above. Its thirteen requests and its `initialized` notification went without one, and every request was
  answered. None of the thirteen answers carried one (each kept whole), and neither did the one server
  notification kept whole (`remoteControl/status/changed`). Not sent, so not verified: a turn (`turn/start`,
  `turn/interrupt`) and sign-in (`account/login/*`).

The owner's decision on what this means for v1 — layered safeguards, with an accepted residual risk — is PLAN
§4.4 and THREAT-MODEL T19.

### 4.9 Owed to the owner's final pass (M4)

Everything above that says **UNVERIFIED** or **INFERRED** for Codex, gathered so none is dropped (CLAUDE.md:
the final pass's list is `docs/OWNER-CHECKS.md`; its M4 section carries every item here — 27, 32, 34, 35 and 37 for the live checks, 38–41 for the decisions). Live checks
spend his ChatGPT usage; decisions are his.

**Live checks — one signed-in turn each, or a sign-in:**

1. **`unified_exec` with `shell_tool` off** is not reachable — the adversarial turn (THREAT-MODEL T19;
   OWNER-CHECKS item 34). The pre-flight allows `unified_exec` enabled only on this inference.
2. **The nine flags reported enabled at stage `removed`** (`unified_exec_zsh_fork`, `terminal_resize_reflow`,
   `sqlite`, `tool_search_always_defer_mcp_tools`, `resize_all_images`, `item_ids`, `steer`,
   `collaboration_modes`, `tui_app_server`) switch nothing that matters — allowed by name and stage alone.
   The log (OWNER-CHECKS item 37) names the flags each thread runs with and, at each turn's end, every
   notification and item type the process sent during it: an effect that sends a message shows there; one
   that sends none is beyond a log.
3. **What a turn leaves on disk** — the §4.3 whole-tree diff of all of `<AppSupport>/Glint/`, with
   `history.persistence` reading `"save-all"` in the probe's effective config (OWNER-CHECKS item 35).
4. **The device-code page's host** is on the allow-list (`auth.openai.com`, `chatgpt.com`; §4.2), and the code's
   shape (OWNER-CHECKS item 27). **The browser sign-in's page** (OWNER-CHECKS 755): its host on the same list,
   its `redirect_uri` a loopback address over http (INFERRED from the 0.172.0 strings), that Codex completes
   the sign-in without any of the schema's optional members, and how long `account/login/start` takes to
   answer.
5. **`resetsAt`'s unit** (read as Unix seconds) and the window names the meter derives (OWNER-CHECKS item 32).
6. **The bounds:** `requestTimeout` 10 s, `turnStartTimeout` 30 s, `receiptTimeout` 2 s, `controlIdleTeardown`
   60 s, `refusalHold` 30 s — each a guess until a live session shows the real timings. Logged since the M4
   review, as notices in `engines.codex` (OWNER-CHECKS item 37 names the lines): every pre-flight call,
   `model/list` and `thread/unsubscribe` with its time, `turn/start`'s acceptance, `turn/interrupt`'s answer
   and the turn's end after it, each turn's end after its write, and the control teardown by pid. Not logged:
   how long the sign-in's own `account/login/start` takes to answer; and `refusalHold` is read only if
   something refuses during the pass. `browserSignInTimeout`, 15 minutes (2026-11-29), is a guess too: the
   log says when a browser sign-in waited it out (`a browser sign-in waited its whole timeout`), never the
   page.
7. **The tripwires' readings:** that `thread/settings/updated`, if it comes, keeps the read-only settings and
   reports `collaborationMode` `default`; that the local environment is named `local`; that
   `turn/interrupt`, the typed denials and a `sandboxError` failure behave as §4.2 reads them; that a new
   thread remembers nothing (OWNER-CHECKS item 29); and that `developerInstructions` are applied (§4.4).
   Every `thread/settings/updated` is logged as it arrives, passing or not (the sandbox, its network, the
   approval policy, the reviewer and the collaboration mode, as schema words), and every
   `thread/environment/connected` with its environment's id; the denials and `sandboxError` show only if a
   tripwire fires.
8. **No `jsonrpc` member during a turn and a sign-in** — verified only for the pre-flight's calls (§4.8). The
   decoder counts, without reading it, every line that carries one, and the engine logs each process's
   count as the process ends.

**Decisions:**

9. **Refuse a Codex other than 0.155.1 outright?** Built: logged and marked untested, never refused (§4.6).
10. **`OPENAI_BASE_URL`** — removed (§4.1, decided 2026-10-06 in the M4 review); his to reverse.
11. **`[analytics] enabled = false`** and a **`[history] persistence`** setting in Glint's `config.toml` —
    neither written yet (§4.1). The first is schema-typed, so `--strict-config` is expected to accept it; the
    second is not in the pinned schema, so its values would come from Codex's docs, unverified.
12. **Pin the npm install** to the tested version, or leave both install commands unpinned (§4.1).

### 4.10 A Codex the lists predate: the learn (2026-11-26)

Codex 0.172.0, the version on the owner's Mac, turned on one bundled skill (`create-statusline`) and 29 flags
that Glint's 0.155.1 lists did not know, so every ChatGPT answer, the in-app sign-in and every stage of the
act probe stopped at the pre-flight (OWNER-CHECKS 702, 703, 706). The owner's rule of 2026-11-26 (O1, O2
a–d; `docs/handoff/research/2026-11-26-cli-resilience/`): switch off what is new with Codex's own switch,
then run **the same check again** — never a looser one.

**What is switched off, and what never is** (`CodexLearn`, held to the reviewed table
`Tools/fixtures/codex-features/0.172.0.json`):

| An enabled flag off the allow-list, at… | Read mode | An act |
|---|---|---|
| stage `removed` | allowed by its stage (XR-3; "useless but kept for backward compatibility", features/src/lib.rs) — **unless Glint has ever switched it off**, on any version: then it has become permanent and **refuses** while it is on, or on by default | the same |
| the keep-at-default list (`write_stdin_approval`, `untrusted_as_tool_output`, `system_proxy_fallback`, `reasoning_effort_override`, `guardian_include_additional_context`, `guardian_reuse_parent_compaction`) or a name holding a protection word (approval, approve, review, guardian, untrusted, trust, sandbox, policy, permission, elicitation, secure, safe, restrict, deny, confirm, protect, guard) | **never switched off**: left at Codex's default, allowed, logged and kept as `CodexAdaptation.keptAtDefault` | the same, and also any name holding mcp, app, connector, tool_call or oauth, and `apps` and `tool_call_mcp_elicitation` |
| any other stage, a name `[a-z0-9_]{1,64}` that no list of Glint's holds | **learned off** | learned off |
| any other name | refuses | refuses |

On 0.172.0 that is 21 flags learned off, 6 kept at default and 2 allowed at stage `removed` (`worktrees`,
`realtime_conversation`); in an act three more stay at default (`in_app_voice`, `mcp_lazy_stdio_startup`,
`mcp_oauth_refresh_coordination`). A bundled skill is learned off by name as §4.2 says; a skill of the user's,
a plugin's, or one outside `skills/.system` refuses.

**Once per report.** The report is a process's server checks and its first thread's checks. When their whole
failure is what may be learned — the feature check found only learnable flags, the skill check only bundled
skills, and the MCP, app and every other check passed — and `thread/start` named a `cliVersion`
(`[0-9][0-9A-Za-z.+-]{0,39}`), `CodexEngine` records them for that version, ends the process unused, spawns
one more whose `config.toml` writes them off, and runs **every** check again there. That process may not
learn: what it reports must pass as it is, every learned flag **reported off**, or it refuses as before. A
version whose restart still found something new never restarts again while the engine lives (no ping-pong).
A flag Glint wrote off and still reported on is never learnable: it refuses at once on every later spawn. A
process with a skill to learn starts its thread with Glint's own prompt, never the user's skills (S2-16), and
is never used for a turn; nothing of the user's is written before the restarted process has passed. Such a
process still answers the account, the models and a sign-in — so signing in works on 0.172.0 — and a
`skills/changed` re-check on it tolerates exactly the bundled skills it already reported; any other enabled
skill, and any at all once a thread has passed, still trips.
`Tools/fake-codex.sh --protocol codex-0.172.0` shows one restart and a passing check on a real child
process; `…-stuck-flag` and `…-user-skill` still refuse (`CodexProcessTests`); `CodexLearnEngineTests` and
`CodexLearnTests` cover the rest, mutation-tested.

**Where it is kept.** In Glint's own defaults, never the user's `~/.codex`: `engines.chatgpt.learned`
(`[CLI version: ["features": [flag], "skills": [skill]]]`) and `engines.chatgpt.everSwitchedOff` (every flag
ever learned off, only added to) — `UserDefaultsCodexLearnStore`, read back through the same name rule, so a
forged value is dropped and can only ever switch something off. Every spawn writes **every** version's learned
names, since a spawn does not know its version until `thread/start` names it, so a launch on a version
already learned needs no restart. That relies on Codex logging and skipping a `[features]` key it does not
know (`Features::apply_map`; `FeaturesToml` takes any key through a flattened map, so `--strict-config` is not
expected to refuse one) — **INFERRED** from the source at rust-v0.172.0. **Measured 2026-11-27** (the owner's
probe O13 2, OWNER-CHECKS 741; signed out, no model turn): under `--strict-config`, 0.172.0 started with
`[skills.bundled] enabled = false` and listed no skill enabled, and the one restart with its 21 learned `= false`
keys was accepted, every switched-off flag reported off and the read pre-flight passing. A key 0.172.0 does not
know was not tried; from source, the flag refuses one (§4.11).

**What is reported.** Each passing thread's adaptation — what is switched off for its version, what was kept
at default, what was allowed by stage, whether a restart came first — is one `.public` log line of schema
words and the engine's `lastAdaptation`, which the Codex watch's Tier 2 reads for its amber (§4.14).

**The act probe** (`Tools/spike-codex-act.py`, XA-1) applies the same rule in its read mode (702), its
settings stages (706), its listing (705) and every paid mode's start-up: a learn writes Glint's
`config.toml`, the stage restarts once, and the same checks run again. Its tests hold its lists to
`CodexLearn.swift` and to the table.

**Lane C's second half** is §4.11. `EnginePause` and the breaker generation are §4.13 (lane W); the Codex
watch is §4.14 (lane WCI).

### 4.11 A Codex Glint has not seen: the words, the pause and the start-up order (2026-11-26)

The second half of the resilience design's lane C (`docs/handoff/research/2026-11-26-cli-resilience/`;
XR-7, XR-10, XR-14, XR-15, XR-17, XR-20 to XR-23, MD-2, §5.7). The owner's decisions bind it: no check is
loosened; plain answers never move to Claude by themselves (O14 declined — the row keeps "Use Claude
instead"); `EnginePause` and the breaker generation are lane W's, so the one persisted pause here is a small
value (`CodexPause`) lane W can fold in.

**The words (`CodexStop`).** Every Codex stop names its reason as one of five, and the reason picks the kind
the popover's row keys on:

| Stop | Kind | The row says |
|---|---|---|
| Codex changed: an answer Glint cannot read, a flag still on after Glint switched it off, a flag Glint once switched off now permanent, a skill that is not Codex's own, a check or a `turn/start` Codex refuses, an unknown item, a turn ending with no text in a status Glint does not know, a start-up death without `--strict-config` whose stderr names one of Glint's words | `.cliChanged` | "Codex changed in a way this version of Glint doesn't know yet. A Glint update is on its way." |
| A safety refusal: an MCP server, an app, a hook, a plugin, web search on, a thread that is not read-only, a server request, a tripwire notification | `.invariantFailed` on the last version that completed a turn (or, with none, one this build was verified on — `CodexRecipe.verifiedVersions`, EP-2); `.cliChanged` on any other (R8, §4.13) | "ChatGPT engine needs attention · Run self-test", or the changed words |
| A managed policy (`configRequirements/read`) or an MDM, enterprise or legacy-managed config layer | `.managed` | "Your organisation manages Codex on this Mac, so Glint can't use ChatGPT here." |
| A tool item in a plain answer | `.toolInAnswer` | "Codex used a tool in a plain answer, so Glint has paused ChatGPT answers until Codex or Glint updates." |
| An item of a type the pinned schema does not name | `.cliChanged` | the changed words |

Each row offers "Use Claude instead" when Claude is ready, else `Close` (`.cliChanged` keeps `Check for updates`
where the updater runs). Whatever the row, the text a turn streamed before the stop is thrown away and the turn is
never recorded (`SessionRules.discardsStreamedText`, `ConversationLedger.records`) — `.managed` too since
2026-11-29: the pre-flight raises it before any text, but a `configWarning`'s re-read that finds an MDM or
enterprise layer raises it mid-turn (F5, the safety-core review). A non-ChatGPT account keeps its own sentence. The version a stop is worded by is the
one `initialize`'s `userAgent` named (`glint/0.172.0 (…)`), then the thread's `cliVersion`; the last passing
one, and since §4.13 the last that completed a turn (which picks the words), are kept in
`engines.chatgpt.versionsSeen`. Versions pick words and the next spawn's comfort flags only — never what is
checked (G11).

**The pause (XR-14, §5.4).** Of the schema's 19 item variants, four are a text answer (`userMessage`,
`agentMessage`, `reasoning`, `contextCompaction`); eleven are a tool (`commandExecution`, `fileChange`,
`mcpToolCall`, `dynamicToolCall`, `collabAgentToolCall`, `subAgentActivity`, `webSearch`, `imageView`,
`imageGeneration`, `functionCallOutput`, `hookPrompt`); four refuse their turn alone, as before (`plan`,
`sleep`, `enteredReviewMode`, `exitedReviewMode`). A tool, or a type outside the 19, trips as before **and**
records `CodexPause` (`engines.chatgpt.pause`: the reason, the Codex version, the Glint build, the date —
nothing of the user's). Every later thread on that Codex version and Glint build is refused before anything
of the user's is written — before `thread/start` when `initialize` named the version — however its checks
come out; a passing restart does not lift it, another Codex version or another Glint build does (once the
thread has named the version: the check before `thread/start` only holds, §4.13 R3). That bounds
a Codex that runs a tool in a plain answer to one turn per (Codex version, Glint build), where the refusal
alone re-armed every 30 s. A trip on a Codex that named no version cannot be keyed and is the refusal alone.

**The start-up order (XR-17, XR-22).** A process spawned for a status, the models, the meter or a sign-in
runs only `initialize` (`codexHome` is Glint's) and `configRequirements/read`; it is trusted with
`account/*` and `model/list` and nothing more, so a Codex whose thread checks would refuse can still be
signed in (OWNER-CHECKS 703). Any thread on it runs every server check first. A thread's order is now: the
server checks (unless the spawn ran them for it), `model/list` (once per spawn, MD-2), `thread/start`, the
features, the MCP servers, the apps, **then** `account/read`, which gates only `turn/start`. Until a process
has read a signed-in account, its thread carries only Glint's own prompt; when the request's prompt is
another — a skill is on — that checking thread is dropped once the account passes, and the conversation's
thread is started with the request's prompt and checked again (two more `thread/start` checks, all local).
So a signed-out Codex reaches the feature, MCP and app checks and the `thread/start` echo, learns what it
must, and nothing of the user's reaches it; a learn always happens on a thread with Glint's own prompt
(S2-16). A thread whose safety checks pass lifts a refusal even when the account then reads signed out.

**After `account/updated` (F2b, the safety-core review of 2026-11-29).** The notification clears the process's
account and its models. The account is then asked again before anything of the user's is written to the
process: a new conversation's thread goes the way above, on Glint's own prompt until the account passes; the
conversation's own thread, kept for a request with the same prompt and model, and a follow-up
(`prepareFollowUp`, a hook of the shared core) read `account/read` before their `turn/start`. Signed out, that
turn ends `.notSignedIn` with nothing of it written. Still signed in, the conversation goes on: the conversation
is not ended for the notification, since 0.172.0 also sends it "for the same authenticated owner"
(`reason: workspaceRoutingReady`). `model/list` is read again before the next first turn, so its effort is still
the user's; before this, the models stayed unknown for the rest of the process and every later turn ran at the
model's default effort.

**Comfort settings (XR-7, XR-21).** `--strict-config` is dropped for a version whose process died at start-up
with it, before answering `initialize`, naming the flag or a key Glint wrote, once a spawn without it has passed
every server check; the next spawn chooses by the version the last one named. A spawn that dies without it,
naming one of those, refuses in the changed words, never "Try again"; any start-up death that names nothing of
Glint's keeps the words it always had (below). A `turn/start` refused for its
params (−32602; or −32600, which app-server answers when a request does not deserialize —
`deserialize_client_request`, app-server/src/message_processor.rs at rust-v0.172.0, read as text) that carried
the optional `effort` is sent once more without it — only `turn/start`, only once, never a paste — and when
Codex accepts that one, `effort` is dropped for the version. A second refusal, or one with no effort to drop,
is the changed words, and remembers nothing: a refusal that dropping the effort did not cure was not about the
effort, so the next turn carries the user's effort again (R2, the safety-core review of 2026-11-29). Both are kept in `engines.chatgpt.comfortsDropped` and only ever
added to. The design said the effort's turn should show the changed words and not be retried; the lane's
brief asked for one retry, and the retry sends the same text to the same thread, which the refusal left
unstarted.

**Reading a start-up death (R1, the lane's review, 2026-11-26).** A process that ends before answering
`initialize` is judged by which of Glint's own words its stderr named (`CodexStartupDeath.verdict`), never by
the death alone: a binary Gatekeeper kills at exec (Homebrew quarantines a new Codex, OWNER-CHECKS 700), one
built for a newer macOS or a broken shim die there too, and no Glint update helps them. The words
(`CodexRecipe.startupErrorWords`) are the flag — clap names a flag a CLI no longer takes ("unexpected argument
'--strict-config'") — and every key the spawn's `config.toml` holds: `web_search`, `skills.bundled`,
`skills.config`, and `features.<name>` for each flag written, Glint's own and learned. That is how
`--strict-config` names a key it refuses: "unknown configuration field `features.x`", the key path joined with
dots, an array's index as a segment, rendered by `ConfigLoadError` as `<path>:<line>:<column>: <message>`
(config/src/strict_config.rs and diagnostics.rs at rust-v0.172.0, read as text; under the flag
`run_main_with_transport_options` returns the load error before logging starts, app-server/src/lib.rs — that
it reaches stderr as `Error: …` with exit 1 is **INFERRED** from `main` returning `anyhow::Result`). Every one
of those keys has a live check, so dropping the flag for any of them lets the checks decide; a key added
without one must refuse instead. Under the flag a named death is spawned once without it; without the flag it
is the changed words; a death that names nothing is "Codex stopped during its start-up check"
(`.processDied`), with no second spawn, no standing refusal and nothing recorded for the version — the words
it had before the lane.

The seam is the host's: `RunningProcess.startupErrorNames(among:)` and `closeStartupWindow()`.
For a spec that asks (`SpawnSpec.keepsStartupError`, set only by `CodexRecipe.spawn`; every other process's
stderr is counted and never kept), `FoundationProcess` keeps stderr's first 16 KiB in memory while the window is
open and answers only which of the caller's constants it contains — the text never leaves the object and is
never logged — and it waits up to 500 ms for stderr to close, so a last line written as the process died is
read. The engine closes the window when `initialize` is answered, before any line of the user's can be written
(the design's CR-12a window; lane A can use the same seam). In-memory processes name nothing.

Learned in passing: under the flag, 0.172.0 refuses a `[features]` key it does not know
(`is_known_feature_key`, strict_config.rs), so a learned name written to a Codex that no longer knows it ends
that start-up under the flag, naming the key — the drop path, after which the live checks decide (without the
flag such a key is logged and skipped, §4.10).

**Tolerated, not refused.** A config layer of a type the schema does not name passes only when its
`config` is present and an empty object; absent, null or anything else refuses, and every origin must still
be Glint's file (XR-10). A `configWarning` is logged by its shape (the summary's length, whether its path is
Glint's file, whether it names a range), and the config and, on a thread, the features are read again with
the rules that thread started under; either failing trips (XR-15). A turn that completes with a status Glint
does not know after streaming its text is delivered as done and logged; with no text it is the changed words
(XR-20). The model `thread/start` reports is never refused: the one asked for, an alias `model/list` ties to
it, its successor (`upgrade`, `upgradeInfo.model`), or another — logged (XR-23). A model the list names with
a passed `upgradeInfo.retirementAt` is asked for as its first listed successor, else as Codex's default; an
empty list asks for no model (MD-2). A list that names models Glint can read none of — a field the schema
requires renamed — is not an empty list: it is logged with its count, the models stay as they were (unknown on a
first read), and the model the user chose is asked for as it is (R7, the safety-core review of 2026-11-29). The notice the design gives for that ("Your chosen ChatGPT model isn't
offered any more…") is not wired: the engine has no channel to the popover for it.

**What shows it.** `CodexResilienceTests` (the pause, the words, the start-up order, the comfort flags, config
warnings, turn ends, the models), the updated `CodexEngineTests`, `CodexLearnEngineTests` and
`CodexPreflightTests`, and on real child processes `CodexProcessTests` with
`Tools/fake-codex.sh --protocol strict-config-refused` (writes clap's line for the flag and exits 1 at
start-up when given `--strict-config`), `dies-at-startup` (a dyld line that names nothing of Glint's, exit 1,
however started) and `tool-item` (the pause). `CodexStrictConfigTests` holds the start-up rule as a value and
on the engine (each key form named, a death that names nothing with the flag and without it, the flag then
nothing, a learn's restart that dies under the flag), and `FoundationProcessHostTests` the window on real
processes (a last line read, the close dropping what was kept, the 16 KiB bound). Nothing here ran the real `codex`.

**Measured 2026-11-27** (O13 2, OWNER-CHECKS 741): 0.172.0 refuses nothing Glint writes for it under
`--strict-config` — the act probe's copy of Glint's file, `[skills.bundled]` and the 21 learned keys were accepted
(§4.10). **Still unmeasured.** The
exact stderr line it gives when it does refuse a key (the key path in it is read from source; that it reaches stderr is
**INFERRED**) — a refusal whose line named none of Glint's words would read as a plain stop, the safe side; which JSON-RPC code a refused `effort` really gets; whether a
`configWarning` is sent for a key a non-strict server skips.

### 4.12 A Claude Code Glint has not seen: read mode (lane A, 2026-11-27)

The owner's rule of 2026-11-26 (PLAN §3.9, "Glint keeps working on a Claude Code or Codex it has never seen";
`docs/handoff/research/2026-11-26-cli-resilience/`, CR-1 to CR-17), for Claude's plain answers and rewrites — the
counterpart of §4.10 and §4.11. Acting with Claude is part 2 of the lane, at the end of this section. Switch off what is new with the CLI's own
switch, run **the same check again**; ignore what cannot reach the user's data; stop only Claude answers, in one
sentence, with "Use ChatGPT instead" where ChatGPT is ready — never moved there by itself (O14 declined).

**What one pre-flight report may switch off** (`ClaudeLearn.judge`, `ClaudeLearnTests`):

| Listed in the pre-flight `/clear`'s `init` | What happens |
|---|---|
| A built-in plugin (`path: "builtin"`, `<name>@builtin`, §3.4) | learned into `enabledPlugins` (`BuiltInPluginStore`, shared with the act session) |
| A built-in listed with **no `source`** (`{"name", "path": "builtin"}`, `source` absent or `null`; no Claude Code has been seen to send it) | tried as `<name>@builtin` (`InitPlugin.reading`, CR-4) when that passes `isBuiltInSource`, and learned like a listed source; still listed after the respawn, it is stuck. A listed `source` that fails the check is never swapped for the name. Logged at `.public` as a count and a fixed sentence |
| A tool `--tools ""` left (CR-1): an ASCII letter, then letters and digits, at most 64 — never `mcp__`, `*`, `(` or a leading `-` (`ClaudeLearn.isBuiltInToolName`) | learned into `--disallowedTools`, its own argv element after `mcp__*`; `EndConversation` like any other (code.claude.com/docs/en/tools-reference: a deny rule removes it once nothing else is left) |
| Anything else — a server, a server's tool, a plugin that is not a built-in, a name that fails the check | never learned; with nothing learnable beside it, refused at once |
| A name this spawn already switched off | **stuck**: refused at once and marked unremovable for that version — never a reason to respawn (§5.1 d) |

All of one report goes in **one** respawn, even beside something that cannot be learned, since a plugin's own server
or tool may go with the plugin (§5.1 a; `aPluginsOwnServerGoesWithItInOneRespawn`). The respawn runs the full,
unchanged G1 and may not learn again (`mayLearn: false`). Only a spawn's pre-flight `init` naming its version is
learned from — never a turn's own. Nothing of the user's is written to a process before its `init` passes; a turn
waiting on the chain is written only into the respawn.

**Where it is kept.** Glint's own `UserDefaults`, never `~/.claude` (`UserDefaultsClaudeLearnStore`, every value read
back through the same rule, so a forged value can only switch a built-in off):
`engines.claude.learned` (`[version: ["tools": [name], "unremovable": [name], "marks": [word]]]`),
`engines.claude.comfortsDropped` (`[version: [word]]`), `engines.claude.versionsSeen` (`lastSeen`, `lastCompleted`)
and `engines.claude.pause`. Every spawn denies every version's learned tools, since it does not know its version
until its `init` names it; a deny rule naming a tool the CLI lacks is assumed to match nothing (**INFERRED**, as for a
plugin key, §4f).

**The pause (CR-16, §5.4).** In an assistant message or a `content_block_start`, only `text`, `thinking` and
`redacted_thinking` pass (`ClaudeContentBlocks`). `tool_use`, `server_tool_use`, `mcp_tool_use`, `tool_result` and
any type ending `_tool_use` or `_tool_result` — and a `tool_result` in the conversation's echo — refuse the turn as
`.toolInAnswer` ("Claude Code used a tool in a plain answer, so Glint has paused Claude answers until Claude Code or
Glint updates."), end the process with SIGTERM at once, and record `ClaudePause` in `engines.chatgpt.pause`'s exact
shape (`["reason": "toolInAnswer", "cliVersion", "glintBuild", "since"]`), nothing of the user's. Every later `init`
on that version and build is refused before anything of the user's is written, however its checks come out; a
passing respawn never lifts it, and **nothing in the engine ever clears it** — another version or build simply finds
it does not hold (lane C's R3 not repeated; `aPauseIsNeverLiftedByTheCheckThatReadsIt`). A pre-flight that names no
version on the same build holds too. Unlike Codex's (§4.11), a trip on a Claude Code that names no version Glint can
read — none, or one of another shape such as `2.1.400 (beta)` — is not the refusal alone: it is kept under the
reserved key `0` (`ClaudePause.unnamedVersion`, which no Claude Code reports), and every later `init` is read through
the same version rule, so one with no readable version on that build is refused before the user's text — one
leaking turn per such Claude Code and build, never one per turn (the 2026-11-29 fix round's READ-4). Any other block
type refuses that turn in the changed words and pauses nothing.

**The words (one stop type, `ReadModeStop`).** Changed (`.cliChanged`): an unreadable `init`, `/clear` not answered
locally, no `init`, an unknown block, a start-up death naming a safety flag. Safety (`.invariantFailed`, "Claude
engine needs attention · Run self-test"): a tool, server or plugin in `init`, a name still listed after Glint switched
it off, a permission or other inbound request, a hook's line with no managed settings — **only on the version that
last completed a turn** (the owner's R8, 2026-11-27; `engines.claude.versionsSeen.lastCompleted`), or with no
history one this build was verified on (`ClaudeRecipe.verifiedVersions` = 2.1.278, 2.1.323; EP-2); on any other, the
changed words. On a Claude Code older than every verified version, a change or a safety stop reads "Claude engine
needs an update · How to update" (`.protocolDrift`), the fix being the CLI's. Versions pick words only (G11). **Every
stop is still a refusal** (`EngineError.isRefusal`, set by `ReadModeStop.engineError`): what the turn streamed is
thrown away and never recorded whatever the words, because the popover and the run ask the error, not its kind
(`SessionRules.discardsStreamedText(_ error:)`) — `.protocolDrift` from a turn that merely failed, a retry's
`max_output_tokens`, keeps what arrived (the 2026-11-29 fix round's WORDS-OLDER).

**Start-up (CR-5, CR-6, CR-7, CR-12).**
- `/config thinking=false` is never sent to a conversation with no passing `init` (CR-5).
- `/clear` refused or answered by the model (CR-6, O6 a): Claude answers stop in the changed words, ChatGPT offered
  where it is ready. A model answering the pre-flight `/clear` ends the process at its `message_start`, and nothing
  of that answer reaches a turn waiting on the chain. The version is marked `clearNotLocal`: a later spawn on it is
  ended at its pre-flight `init`, before the model can answer again. No usage is spent to find out more.
- A spawn's pre-flight `/clear` answered locally with no `init` at all (the 2026-11-29 fix round's READ-2b, the
  owner's decision of 2026-11-29, replacing ARCHITECTURE §3.5's fallback): Claude answers stop in the changed words
  (`ReadModeStop.noInit`) before anything of the user's is written, every later turn is refused until a respawn's
  `init` passes, and CR-7's mark changes nothing — a fresh process's pre-flight is the same check. Claude Code 2.1.323
  sends the `init` there, signed out with an empty `CLAUDE_CONFIG_DIR` too (§3.13, measured free on 2026-11-17), so
  no version in use stops on it.
- A reset's `/clear` answered locally with no `init` after it (CR-7) — a conversation's end, a new system prompt, or
  the `/clear` that follows a `/config thinking=false` the model answered (the fix round's READ-6): that process is
  ended, the version marked
  `freshProcessPerConversation`, and from then on each conversation on it gets its own process, whose pre-flight
  `init` is checked before anything of the user's.
- A process that dies before its pre-flight `init` is judged by which of Glint's own flags its stderr named — the
  start-up window lane C built (`SpawnSpec.keepsStartupError`, `RunningProcess.startupErrorNames(among:)`,
  `closeStartupWindow()`), closed at the first `init` and before the first line of the user's. The words are every
  flag the spawn passed, quoted as commander.js quotes an unknown option — "error: unknown option '--effort'"
  (**INFERRED** from commander's message; no Claude Code has refused a flag of Glint's yet) — so `--settings` is never
  found in `--setting-sources`. Only comfort flags (`--effort`, `--fallback-model`, `--include-partial-messages`;
  `ClaudeComforts`) named: one spawn without them, the same pre-flight decides, and the version that then passes keeps
  them off; the next spawn chooses by `lastSeen` (CR-12b). A safety flag, or a comfort on that one respawn: Claude
  answers stop, worded by `claude --version` (local, bounded by the status timeout) — the changed words, or "How to
  update" on an older CLI (CR-12a). A death that names nothing of Glint's — a quarantined binary, one built for a
  newer macOS — is the stop it always was, "Claude did not answer its start-up check", nothing recorded.

**Tolerated (CR-3, CR-8, CR-13, CR-14).** A line that is not JSON, one with no `type` and a `control_response`
nobody asked for are counted, logged by length and skipped; the 8 MiB cap still ends the turn. **In a spawn's
pre-flight they are strays only beside an `init` that passes** (PLAN §3.9 (2); the 2026-11-29 fix round's READ-1 and
READ-2): such a line there — or a line over the cap, a result that does not decode, a `system` line of a subtype Glint
does not know (2.1.323's pre-flight carries `background_tasks_changed`) or a top-level type it does not know — is
counted against that pre-flight (`preflightUnjudgedLines`), and a `/clear` answered locally with no passing `init`
beside one stops Claude answers in the changed words (`.unreadableInit`) before anything of the user's is written:
any of them may have been the `init`, renamed or garbled. Every later turn is refused until a respawn's `init`
passes. An entry of another
shape inside `tools`, `mcp_servers` or `plugins` is decoded and counted (an object's `name`, else `""`), so G1 refuses
it as what it is; a missing or non-array list still refuses. The `init`'s `skills`, `agents` and `memory_paths` are
logged as counts, never names. `claude auth status` is "not signed in" only for `loggedIn` the JSON `false`; an answer
Glint cannot read is unknown (`.error`, marked `EngineStatus.isUnreadableSignIn`), the spark stays, and the popover
opens its prompt rather than the Engine missing card (`PopoverGate`; the 2026-11-29 fix round's READ-3), so the turn's
own `init` checks decide it.

**Hooks and prompt history, second switches (CR-17).** Read mode's `--settings` carries `"disableAllHooks": true`
beside `enabledPlugins`, and `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1` is pinned. A `system` line whose subtype starts
`hook_` refuses (safety words) when no Claude Code managed settings are on the Mac (`ActRules.managedPolicyOnThisMac`,
`lstat` only); with them it is their accepted residue (THREAT-MODEL T26), logged and counted for the watch's amber.

**Declined by the owner, not built:** the billing guard (O15: CR-15's `apiKeySource` and `apiProvider` checks, design
§5.6's pattern strip, and CR-14's refusal of an unknown sign-in under managed settings, which would use its sentence —
today's strip of `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` stays); routing to the other engine (O14, O12).

**The Claude Code watch (§3.13)** runs the same engine, so it accepts what Glint now accepts; such a run's report
also carries **Glint adapted to this Claude Code**, with what was learned or dropped — the marker lane WCI's amber
channel keys on. A name still listed after the switch, a hook's line with no managed settings, a safety flag refused at
start-up and a `/clear` the model answers are red.

**What shows it.** `ClaudeLearnTests` (the rules as values), `ClaudeResilienceTests` (the engine on the in-memory
`claude`), `ClaudeResilienceProcessTests` (real child processes on `Tools/fake-claude.sh --protocol leftover-tool`,
`plugin-with-tool`, `stray-lines`, `tool-use-block`, `server-tool-use-block`, `unknown-block`, `hook-line`,
`clear-model-turn` and `reject-flag`, each the fixture's own lines edited in place), and the watch's fake proofs. 40
mutants: 39 killed (two only once the tests were strengthened) and one equivalent. Nothing here ran the real `claude`.

**Still unmeasured:** commander's exact line for a refused flag; whether inline `--settings` takes `disableAllHooks`
on the read recipe (the act recipe's settings file has carried it since §4f); a `hook_` line's real subtype names (the
fake's `hook_started` is DERIVED); whether a deny rule removes `EndConversation` on the read recipe as the docs say;
`claude --version` being local on every version.

#### Acting with Claude (lane A part 2, 2026-11-27)

The same rule for act mode (CA-1 to CA-15, the design's §5.1, §5.7; the owner's O3, O6, O7 and R8): every check of
§3.12 still runs on every `init`, every `system/status`, every `can_use_tool` and every result; what changed is what
is **reported and gone on past**, what is **switched off and remembered**, and the **words** a refusal is said in.
The breaker (CA-14) is lane W's; the billing guard (CA-16) was declined with O15. Nothing moves to ChatGPT by itself.

| On an act-recipe `init` or line | Before | Now |
|---|---|---|
| A capability of `ActRecipe.measuredCapabilities` gone (CA-1) | every act refused `cliChanged` | **reported**: logged in Glint's own words, kept in `ClaudeActSession.lastAdaptation`, amber in the watch (O3) |
| `/clear`'s result (CA-2) | `local_command`, no error, `num_turns` 0 | read mode's rule (`ClaudeRecipe.CommandAnswer`): answered by the CLI itself with `local_command` **or** with no model turn passes; refused, a model turn, the model's `message_start` or a whole assistant message refuses in the changed words, ends the process **at once** — SIGTERM, no grace, as read mode does (the safety-core review's A-3) — and marks the version `clearNotLocal`, so a later act on it is ended, as at once, at its pre-flight `init` (O6 a). A tool's result before any message ends it at once too. **A call that ran there** — what the pre-flight read and what the process wrote while being ended, judged by the flow's own rule (`ActRules.preflightEvidence`: a conversation's ledger, so a read its rules allow is no evidence; learn's watch; a bound act's for an act and discovery) — ends the operation `.mayHaveHappened`, the breaker's evidence (§4.13), never "Nothing was sent" (ACT-3) |
| an assistant message's tool blocks other than `tool_use` (the safety-core review's ACT-1) | never read: only `tool_use` reached the watches and the ledger | read mode's rule (CR-16) with the model's own `tool_use` taken out (`ActRules.blocks(of:)`): a `server_tool_use`, `mcp_tool_use`, any other `*_tool_use`, a `tool_result` or any `*_tool_result` is a call the provider ran where no `can_use_tool` reaches Glint — a bound act, a conversation or learn ends at once as `.mayHaveHappened(.resultWithoutAllow)`, the breaker's evidence (§4.13), and every last word reads it too; a block Glint does not know ends it in the changed words (`cliShape`), and trips nothing |
| auto-memory (CA-3) | `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` | and `"autoMemoryEnabled": false` in `--settings`; both gone, `memory_paths` refuses as before |
| the model (CA-4) | the alias or a full id of its family | a model of **another family** still refuses; a form Glint does not read (`anthropic.claude-haiku-…`, none at all) is reported; discovery, which sends no model message, checks none |
| a source word or tool prefix (CA-5) | another source: "didn't set up the action"; tools under no prefix: respawn, then "no longer offers this tool. Connect the action again…" | no entry says `claudeai` and none says any source, or one named `claude.ai …` says another: **the changed words**; a connected connection owning none of its tools beside `mcp__` tools no server owns: the changed words; in discovery either refuses the listing, so the Connect card never says "isn't connected" of a connector that is |
| a status word Glint does not know (CA-6) | refused at once (`connectorStatus`) | read as `pending`: waited for to the last poll (discovery too), never called; still not `connected` then: the changed words |
| the mode (CA-7) | respawn, then "didn't set up…" | the same, worded by version (below) |
| what the one free respawn removed (CA-8) | nothing kept | built-ins no server owns (read mode's strict name rule) kept per version in `engines.claude.actLearned`, and every later spawn's `--disallowedTools` carries them from the start; a name the spawn had already turned off and still lists is marked **unremovable** for the version and refused **at once** — never a second respawn — and an act on a version with a mark refuses on its first `init`; tools and servers are kept apart, so a server's name is never taken for a built-in's |
| `EndConversation` (CA-9, O7) | denied by name in the respawn, then refused | **accepted** exactly, beside the bound tool or a conversation's, logged and reported; a call of it and its result say nothing about the act (`CallWatch`, `LearnWatch`, `CallLedger` keep its ids apart); any other built-in no switch removes refuses in the changed words |
| an inbound request (CA-10, S2-9) | any subtype but `can_use_tool` and `elicitation`: "didn't set up…" | `hook_callback` and `mcp_message` keep those words; **any other, or none, is the changed words**, on every path (idle, a bound act, learn, a conversation) |
| a `can_use_tool` Glint cannot read (CA-10) | no id: protocol drift; no `tool_use_id`: "another call" | its id, tool name, call id or `input` gone, or an `mcp_server` with no name or source: **the changed words** (`ActRules.unreadable`); present and wrong stays the gate's |
| "did not run" (CA-13, narrowed) | the measured text, or `non_execution_kind` `user-rejected` | the same, and **a `non_execution_kind` Glint has not measured never counts**, whatever the text: `.mayHaveHappened(.unknownNonExecutionKind)`, which trips lane W's breaker (§4.13). No-such-tool and learn's denial stay text-only: `measuredNoSuchToolKind` and `measuredLearnDenialKind` are `nil` until a free run measures them |
| a conversation's `init` after a message (CA-15) | a tool new since the pre-flight ended it | a tool of a connection already checked **joins the scope** (`ActConversationScope.joined`, `ActInvariant.checkLate`): in neither `permissions` list, so each call to one is asked about and held for a press, never as Glint's own ask; a new server, a new mode, a Never tool or a built-in still ends it |

**The words (R8, `ActStopWords`).** A setup refusal — `unexpectedSetup`, `modeChanged`, `invariant`,
`unexpectedRequest`, `notAnAccountConnector` — keeps "Claude Code didn't set up the action as Glint asked" only on the
Claude Code version an act last completed on (an act sent or answered by its vendor, learn's fields, a conversation's
turn), or with no such history on one this build was verified on (`ClaudeRecipe.verifiedVersions`, EP-2); on any other
it is `.cliShape`, which App says as "Claude Code changed in a way this version of Glint doesn't know yet, so actions
are off until Glint updates. Nothing was sent." Versions pick words only (G11). The act store is act mode's own —
`UserDefaultsClaudeActLearnStore`, `engines.claude.actLearned` (`["versions": [version: ["tools", "unremovable",
"marks"]], "lastCompleted": version]`), every value read back through the same rules, so a forged one can only switch
a built-in off or refuse sooner; read mode's store and act mode's never share a verdict, since the recipes differ.

**The Claude Code watch** reads `lastAdaptation` after act discovery: a measured capability gone, an accepted built-in
or a status word Glint does not know is reported, and carries **Glint adapted to this Claude Code**.
`Tools/spike-act.py`'s copy of the recipe and invariant keeps in step (CA-3, O7); its `/clear` cost guard stays strict,
since it gates paid probes.

**What shows it.** `ClaudeActResilienceTests` (the rules as values and the session on an in-memory `claude` whose every
`init` a test edits), the updated `ActInitTests`, `ActRulesTests`, `ActConversationSeamTests`, `ActRecipeTests` and
`ReadModeStopTests`, `ClaudeActResilienceProcessTests` on real child processes (`Tools/fake-claude.sh --protocol
act-capability-gone`, `act-clear-unmarked`, `act-end-conversation`, `act-builtin-tool`, `act-builtin-sticky`,
`act-unseen-request`, each the act fixture's own lines edited in place) and the watch's fake proofs. Mutants: see the
lane's result. The safety-core review's fix round (2026-11-29) added `ActBlockRuleTests`, `ActServerSideFlowTests`,
`ActLateEvidenceValueTests`, `ActLateEvidenceSessionTests` and `ActPreflightEvidenceTests`. Nothing here ran the real
`claude`.

**Still unmeasured:** whether `--settings` takes `autoMemoryEnabled` on the act recipe; whether `EndConversation` is
ever listed, called or asked about in a `-p` act; what a refused or model-answered `/clear` really looks like on a CLI
that changed it; the `non_execution_kind` of a call to a tool the CLI does not have and of `dontAsk`'s denial
(`permission-rule` is what §4e's comment on L4c records for the latter, and is a known kind either way).

### 4.13 The pause, the breakers and the words (lane W, 2026-11-27)

Lane W of the owner's rule of 2026-11-26 (`docs/handoff/research/2026-11-26-cli-resilience/`; the design's
§5.5, §5.7, §5.8 without routing, CA-14, AL-5, EP-2; lane C's R3, R5 and R8). The owner declined automatic
routing (O14, O12) and the billing guard (O15): nothing here moves a turn to the other engine, a stop's row keeps
"Use ChatGPT instead" / "Use Claude instead", and a Release build keeps `Check for updates` first.

**`EnginePause` [Core].** Four keys, (Claude | ChatGPT) × (answers | acts), each `running`,
`paused(kind: cliChanged | safety | managed, cliVersion, sticky)` or `tripped(generation, cliVersion, build,
date)`. Only a trip and a sticky pause persist, and each is the engines' to keep; `EnginePauses` reads them
afresh (`UserDefaultsEnginePauseStore`: `engines.chatgpt.pause`, lane C's `CodexPause`, and
`engines.claude.pause`, lane A's in the same shape — `["reason": word, "cliVersion": version, "glintBuild":
build, "since": seconds]`, read back as strictly as Codex's reader does; at the merge the key is named by
`GlintPreferenceKey.claudePause`, and `ResilienceSeamTests` holds that what lane A's `UserDefaultsClaudeLearnStore`
writes is what this store reads, by one `holds` rule, and that only another version or build lets a turn through) and keeps the other pauses in memory,
noted by the App when a stop ends an act and cleared when one runs. Only a trip keeps a popover from starting a
turn (`mayStartTurn`): a pause is held by the engine, which knows the CLI version before anything of the user's
is written; the App cannot. Versions are keys, never compared (G11).

**The breakers (`ActBreaker` [Core], `ActBreakerGuard` [Engines]).** A build-time generation per engine, both 1
(`ActBreaker.generations`). A trip is kept per engine at `engines.claude.actBreaker` and
`engines.chatgpt.actBreaker`: `["generation": n, "cliVersion": version, "glintBuild": build, "since": seconds,
"reason": word]`, nothing of the user's. It holds until a build whose generation for that engine is higher
(`ActBreaker.holds`); a CLI version and another build at the same generation never lift it, and a lifted trip
is removed at the next act so a later one records afresh. A record that does not read back is rewritten as a
trip at the running generation: closed, and liftable by the next raised one. **On Claude** the evidence is a
result for a call Glint never allowed — `ActViolation.resultWithoutAllow` (a result that is not the CLI's own
denial for a call Glint never answered with an allow) or `.foreignResult` (one for another call, or one Glint
never saw); Claude Code reports no progress for a call. **Since the safety-core review's fix round (2026-11-29)**
it is also a call the provider ran on its side — an assistant message's `server_tool_use`, `mcp_tool_use`, any
other `*_tool_use` or any `*_tool_result`, read as `resultWithoutAllow` (ACT-1, §4.12; a benign API-side search
trips it as an unasked write does, T24); a result read while Glint ends the process counts **whatever the word
already said** — "Sent", a vendor's error, a "may have happened" that does not trip — unless it is the allowed
call's own or the CLI's measured denial, and every result of a conversation's `user` line is judged (ACT-2); and
a call that ran in the pre-flight, before any message of Glint's (ACT-3). A call out with nobody asking Glint, a
second call, or an allowed call that ended without its result is "may have happened" and does not trip. Learn's example call
is never allowed, so there a result that is no denial at all — not `dontAsk`'s own, not a host's measured one
(`isMeasuredDenial`) — trips as `resultWithoutAllow`, a late one included (`ActLearnOutcome.violation`'s
`ranUnasked`, `breakerEvidence`); a call seen with no result, a host's denial, or a `can_use_tool` Glint denied
is the learn's violation and does not trip. `ClaudeActSession` records the trip at the act's last word (bound
act and conversation), at learn's end and at a pre-flight that failed on a call that ran, with the version its
`init` named, and refuses `start`, `startConversation` and `learnFields` with `.breakerTripped` before anything
spawns; discovery (`/clear` only) and plain answers never read it — a call that ran while discovery listed trips
it, and that listing is refused `.breakerTripped`. The Connect card says the breaker's sentence for a learn that tripped it or
was refused by it. `FakeActSession` runs the same guard on an in-memory store (D37), learn included. **On ChatGPT** only the value and the store exist: lane X's act session runs
`ActBreakerGuard(engine: .chatgpt, …)` with XA-6's evidence (`ActBreaker.Reason.progressWithoutAllow`,
`.ranWithoutApproval`). **Joined at the merge (2026-11-28):** lane A's CA-13 — a result for a call Glint never
allowed carrying a `non_execution_kind` this build has not measured, `.mayHaveHappened(.unknownNonExecutionKind)` —
trips too, as the design's "feeds the breaker" says, with its own schema word
(`ActBreaker.Reason.unknownNonExecutionKind`, so a report reads `breaker.unknownNonExecutionKind`); in learn the same
result is no denial at all and trips as `resultWithoutAllow`. A conversation that tripped says the breaker's
sentence; the hidden bound act's card keeps "something else approved it" (`ResilienceSeamTests`).

**The words.** The act that trips says "Claude may have made a change in <connections> without asking you, so
Glint has turned off Claude actions until its next update."; every later act "Claude may have made a change
without asking you, so Glint has turned off Claude actions until its next update. Nothing was sent."
(`Copy.Resilience`). **R8:** a Codex stop's words are picked by the last version that **completed a turn**
(`CodexVersionsSeen.lastCompleted`, a third field of `engines.chatgpt.versionsSeen`), recorded at every
`.done` end — a version is recorded as passing before any turn runs, so the first turn after an update that
tripped read "needs attention · Run self-test". With no completed turn, a version outside
`CodexRecipe.verifiedVersions` gets the changed words (EP-2; a fresh install on an unseen version that refuses,
draft OWNER-CHECKS 750). The `.cliChanged` row offers the other engine where no updater runs, `Close` when it is
not ready, `Check for updates` in a Release build — never "Run self-test". **At the merge (2026-11-28)** Claude's
half is held on the engine too: a fresh install on a Claude Code outside `ClaudeRecipe.verifiedVersions` whose
pre-flight refuses is `.cliChanged`, a verified one keeps `.invariantFailed`, an older one `.protocolDrift`
(`ResilienceSeamTests`); and the one rule the three word pickers share — read mode's `ReadModeStop.versionChanged`,
acting's `ActStopWords.worded` through it, and `CodexStop.versionChanged` — is `StopVersionWords.changed`, each
engine passing its own verified list.

**Tell Glint's maker (AL-5, O11 a).** Under the breaker's row and an act stopped because Claude Code changed
(`ActRefusal.isCLIChange`), one link-styled line, a Tab stop of its own (⏎, ␣ or a click). It opens
`https://github.com/Iskareth/glint/issues/new` in the browser with a title and body built by `MakerReport`
[Core] from four fields — the engine, the CLI version, the Glint build and the stop's schema word
(`breaker.resultWithoutAllow`, `cliShape`) — each checked by its store's rule, anything else `unknown`, every
byte outside the unreserved set percent-encoded, the address bounded at 2,000 bytes. Nothing is sent: the
page is GitHub's, and only the user's own Submit files it. The App logs only that it opened. **At the merge
(2026-11-28)** lane A's act-shape stops — an unseen inbound request, a `can_use_tool` Glint cannot read, a source
word or tool prefix that changed, a `/clear` the model answered, a built-in no switch removes, a setup refusal on a
version no act completed on — are each `.cliShape`, so a conversation that ends on one offers the link with the
word `cliShape` alone; its version is that act's own (`ClaudeActSession.lastCLIVersion()`: the operation's first
`init`, else the last passing one), and a trip's word may be `breaker.unknownNonExecutionKind`. Claude answers'
stops (a tool in an answer, an unknown block, a start-up flag refused, a hook line, an unremovable name) offer
none: O11 approved the link on breaker and act-shape rows only (`ResilienceSeamTests`).

**R3.** The pause check before `thread/start` reads the version from `initialize`'s user agent and now only
ever holds (`pausedStop(for:mayLift: false)`); only the check after `thread/start`, by the version the
thread names, lifts a pause recorded for another version or build.

**R5.** A flag Glint learned off on an earlier Codex that a later Codex does not report at all — deleted
outright — is reported, never a stop: `FeatureCheck.goneSinceLearned`, `CodexAdaptation.goneSinceLearned`,
and one `.public` line of its own for the watch's amber read: `codex <version> no longer has <flags>, which
Glint switched off on an earlier Codex: reported, not refused`. One of Glint's own written flags
(`CodexRecipe.disabledFeatures`) deleted outright still must be reported off, and refuses in the changed
words; so does one learned for the very version the thread named.

**What shows it.** `EnginePauseTests`, `MakerReportTests` [Core]; `ActBreakerTests`, `CodexLaneWTests`
[Engines]; `CopyResilienceTests`, `ActReportGrepTests` and the `actChatBreaker` fixture through the layout
regression [UI]. Nothing here ran the real `claude` or `codex`.

### 4.14 How the owner hears without watching: the watches (2026-11-27)

Lane WCI of the resilience build (`docs/handoff/research/2026-11-26-cli-resilience/`; AL-1 to AL-4, §5.9; the
owner's O8 and O9; PLAN §3.9 part 5). Four scheduled workflows, two per CLI, run Glint's own checks against what
each CLI serves today, free and signed out, and tell the owner by GitHub's failed-run email — red under the
watch's own name, amber under "… watch: Glint adapted" — so he never has to look.

**What is watched, against which Glint (AL-1).** Each day `Tools/cli-watch.py plan` lists the pairs (CLI version,
Glint tree): every version a channel serves — Claude Code's `latest` and `stable`
(`downloads.claude.ai/claude-code-releases/{latest,stable}`, the second read 2026-11-27: 2.1.326); for Codex
GitHub's newest `rust-vX.Y.Z` tag (`git ls-remote`), the version Homebrew's `codex` cask installs and npm's
`@openai/codex` `latest` — against **the latest Glint release tag** (`vX.Y.Z`, newest by number; none before 1.0,
so the default branch), whose checkout supplies the scripts and the rule, and, once a release exists, against the
default branch as well. A pair already accepted (green or amber) is skipped; a red one runs again every day. A
dispatch with a version always runs it. A Codex version **only the newest tag serves** waits for tomorrow while its
release asset cannot be downloaded (tags come first); one Homebrew or npm already installs is watched at once, so an
asset that is not where the watch looks leaves Tier 2 nothing to report, which is red, and a day with nothing but a
waiting tag says so in its first line (until 2026-11-29 every unready version waited with no end, both tiers dark,
under a false "already watched" line: the safety-core review's WATCH-5). What was accepted is `{"format": 1, "watched": {"<engine> <version> @ <ref>": "green|amber"}}`
in `actions/cache` (`<engine>-watch-state-<run>`, restored by prefix) — never pushed.

**The Codex watch (AL-2).**

- **Tier 1, text** (`Tools/codex-watch-source.py check`, Linux): `codex-rs/features/src/lib.rs` at each tag, read
  as text from `raw.githubusercontent.com/openai/codex` — `pub enum Feature`'s variants with their `///` doc lines
  and the `FEATURES` registry's `id`, `key`, `stage` and `default_enabled` (the shape at rust-v0.172.0, read
  2026-11-27: `Stage::{UnderDevelopment, Experimental {…}, Stable, Deprecated, Removed}`, wire words
  `underDevelopment`, `beta`, `stable`, `deprecated`, `removed`; one default an expression, `cfg!(windows)`,
  judged for an Apple-silicon Mac by a small table and never run). **The rule is the tree's own**: CodexRecipe's
  and CodexLearn's lists, read from the Swift with the expression `test_spike_codex_act.py` uses; the logic
  mirrors `CodexPreflight.featureCheck` and the one restart a learn earns. It simulates a fresh install and a Mac
  that learned on every stable tag since the build's verified version. Red: a flag no learn may switch off, one of
  Glint's own switched-off flags gone (it can no longer be reported off), a flag Glint ever switched off made
  permanent (XR-4), and **a flag Glint would learn off whose `///` doc line names approval, sandbox, untrusted or
  permission** (AL-2; anywhere in a word, any case) — its name hides what may be a protection — unless a reviewed
  table in the tree's `Tools/fixtures/codex-features/` records that flag `switchOff` with the same doc line (so
  0.172.0's `in_app_voice`, whose doc says "Permission does not establish Voice availability…", stays amber; a
  changed doc line is red again). Amber: the learned names, those kept at Codex's default, those allowed at stage `removed`,
  **a flag learned on an earlier Codex deleted outright (R5: reported, never a stop)**, one Glint turns on gone
  (`--strict-config` would drop) — each with its doc line. A source it cannot parse is "blind", which is red: a
  watch that cannot see is not quiet. Held to `Tools/fixtures/codex-features/0.172.0.json` (21 off, 6 kept, 2
  removed; the act's three) by `Tools/tests/test_codex_watch_source.py`, on a `lib.rs` written from that table.
- **Tier 2, the binary** (macOS, the owner's O9): `codex-package-aarch64-apple-darwin.tar.gz` from the tag's
  GitHub release (the asset the cask installs, formulae.brew.sh, read 2026-11-27) into a **fresh, empty folder of
  each pair's own** — nothing is reused from an earlier pair, and a folder whose check failed is deleted (until
  2026-11-29 a failed check left an executable `bin/codex` that the version's second pair ran as verified: the
  safety-core review's WATCH-1). The package must hold files and folders only — no symlink, which `find -type f`
  would skip and `file` follow; every Mach-O in it must pass `codesign --verify --strict` and Apple's designated
  form for **Developer ID Application**, `anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and
  certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "2DC432GLL2"` (the
  requirement 0.172.0's `codex` carries, `codesign -d -r-`; a requirement naming only the team would pass its Apple
  Development certificates too), and `TeamIdentifier` must read `2DC432GLL2`; and nothing else may be able to run —
  no `#!` file, and no exec bit except on a JSON file named `.json`, because 0.172.0's
  `codex-resources/voice/runtime.json` carries one (WATCH-7). All **before anything runs**; the checks, run on the
  owner's 0.172.0 cask with the real `file` and `codesign` and without its schema step, pass its 30 Mach-O files
  (2026-11-29). Then
  `app-server generate-json-schema` (offline, an empty `CODEX_HOME` and `HOME`), diffed against the newest pin in
  `Tools/fixtures/codex-schema/` (`codex-watch-source.py schema`: a `ThreadItem` type the pin does not name is red
  — Glint pauses answers on it, XR-14; `untrusted` gone from `AskForApproval` is red — XR-13, O9: answers stop;
  a type gone or a new feature stage is amber). Then `Tools/codex-watch.sh --codex PATH`: the gated
  `CodexWatchTests` (`GLINT_CODEX_WATCH=1`, `GLINT_CODEX_PATH`) runs **`CodexEngine.warm()` on the real process
  host** with an empty app-owned support folder — so signed out — and reports `core.refusal`, `lastAdaptation`
  (what was switched off, kept, allowed; the restart; since the merge, lane W's R5 `goneSinceLearned`, named in the
  headline and the report — unreachable from an empty folder, which has learned nothing, and amber by `isQuiet`)
  and whether `--strict-config` was dropped. Since XR-22 the
  account check comes after the thread checks, so a signed-out Codex reaches every check and the learn.
  **It cannot start a turn, three ways over:** a stdin guard (`CodexWatch.StdinRule`) writes only the start-up's
  requests, `initialized`, error answers to server requests, and `thread/start` carrying exactly Glint's own
  prompt — `turn/start`, a sign-in, any other prompt or a `result` answer is never written and the process is
  killed; a tap kills it on any `turn/*` or `item/*` notification; and `account/read` naming an account kills it
  (the watch runs signed out only). Proved on `Tools/fake-codex.sh` (which gains `GLINT_FAKE_SIGNED_OUT`): green
  on `normal`, amber on `codex-0.172.0` (21, the skill, 6, 2, one restart), red on `…-stuck-flag`,
  `…-user-skill`, `feature-enabled`, `dies-at-startup` and a signed-in fake; a `turn/start` handed to the guarded
  process never reaches the fake.
- **Decision A's mirror** (2026-12-04; Tier 1, text, beside the approval path's check). Glint copies a few rules
  from Codex's source to tell the user's own apps from Codex's built-in ones and to compute a namespace (§4g,
  *Decision A*). With a tree that holds `Tools/fixtures/codex-watch/decision-a.json`, `codex-watch-source.py check
  --fetch` reads the files it names at each tag and looks for their words: the `implicit_link::` prefix,
  `link_is_implicit`, `resolve_account`, the `_codex_apps` marker keys, `connector_name_of`, `sanitize_name`, the
  hash suffix and `CodeModeConfigToml`. Amber: a word or a file gone, a `connector_openai_` id the fixture does not
  list, `CodeModeConfigToml`'s fields changed, or `code_mode_host`'s default changed. Red: a flag in
  `CodexRecipe.actRequiredListedOff` gone from the registry, since every act would then refuse before its first
  turn. `--glint` reads that list from the tree; a tree from before it reads none. Only words are compared, never
  digests, and the paths come from the research notes: the watch has not yet read them at a tag itself.
- **Decision A's mirror, fitted to rust-v0.172.0** (2026-12-04, later the same day). The first `check --version
  0.172.0 --fetch` read the files at the tag and found the baseline wrong in two places, so decision A read amber at
  the very version it was written for, with nothing changed: `CodeModeConfigToml` has six fields there, not two
  (`enabled`, `default_exec_yield_time_ms`, `experimental_show_cell_overhead`, `tool_input_schema_max_bytes`,
  `excluded_tool_namespaces`, `direct_only_tool_namespaces`), and `requires_explicit_link_id` is read in
  `core/src/mcp_tool_call/account.rs`, while `codex-mcp/src/auth_elicitation.rs` only names the `_codex_apps` key.
  The fixture now holds all six fields and looks for the word in `account.rs` only, and a test pins both. Run again
  at 0.172.0, decision A reads **green with no notes**. The run's overall verdict stays red for read mode's earlier
  reason (`realtime_conversation` and `worktrees` permanent in this Codex), which this change does not touch. The
  watch has now read every path at a tag. In `rmcp_client.rs` the words it looks for are `connector_name` and
  `connector_display_name`; `connector_name_of` above is the probe's own function.

**The Claude Code watch** runs §3.13's suite per pair, then `cli-watch.py verdict` reads its report: red unless it
says "**Glint would accept this Claude Code.**"; amber on the line "**Glint adapted to this Claude Code.**" (lane
A's `ClaudeCodeWatch.adaptedMarker`, the line `claude-code-watch.sh` greps for), a leftover built-in tool
"**learned**" into `--disallowedTools`, "**Comfort flags dropped**", "**Stray lines skipped:**", "**Hook lines
under managed settings:**", act discovery's "**Measured capabilities gone, reported, not refused**", "**Accepted
as they are**", "**Connector status words Glint does not know**" and "**A model id in a form Glint does not
read**", a built-in learned ("**New since**"), a capability "**missing**", `/config
thinking=false` "**not answered locally**", an `init` key Glint does not know, or a line starting `**Glint
adapted:**`. The headline names what was learned or dropped. Held to seven reports lane A's own script wrote on
`fake-claude.sh` stand-ins (`Tools/fixtures/claude-code-watch/`), and, once lane A is merged, to the marker its
Swift and its script name.

**The Claude Code reader (AL-3, CA-12)** (`Tools/claude-docs-watch.py`, Linux): the `cli-reference`,
`permissions`, `headless`, `settings`, `settings-reference` and `managed-settings` pages
(`code.claude.com/docs/en/<page>.md`) diffed against yesterday's copy, and the lines added to
`anthropics/claude-code`'s `CHANGELOG.md`. Only a line that names one of Glint's words alerts — a `--flag` literal
in `ClaudeRecipe.swift` or `ActRecipe.swift`, or a distinctive field, key, variable or command Glint reads or sends
(`GLINT_TERMS`: `apiKeySource`, `can_use_tool`, `enabledPlugins`, `disableAllHooks`, `/clear`, …), matched whole;
every other changed line is listed and never alerts, the changelog's MCP and plugin noise above all. A macOS
managed-settings location the managed-settings page names that `ActRules.managedPolicyPaths` does not cover is amber
(CA-12). The first run keeps a copy and says nothing; a page it cannot read is amber, told once per distinct failure,
and yesterday's copy is kept. Copies live in `actions/cache` (`claude-code-docs-<run>`).

**Red and amber (AL-4).** `cli-watch.py record` joins the day's verdicts: a release pair is red when any part is
red, "blind" or missing (a job that died says nothing, and silence is red); the run's summary opens with what
stopped ("Stopped: …") or the learned names; only release pairs fail the run, so the default branch never alerts;
accepted pairs are remembered, on a red day too; amber ones, and the reader's finding, go to a bundle
(`<engine>-watch-amber-<run>`). A finding is found once — its run accepts the pair — so each `record` also restores
the newest bundle and what was told, and **carries every finding not told yet** into its own (`--previous-amber`,
`--told`; today's first), until it is told: a dispatch, a re-run or a dropped schedule between the finding and the
next adapted run no longer erases it (WATCH-3). "Claude Code watch: Glint adapted" (10:47 UTC) and "Codex watch: Glint adapted" (10:11 UTC) restore the newest
bundle and `cli-watch.py tell` fails once for each finding not told before — per (version, release), or per docs
change — keeping what was told in `<engine>-watch-told-<run>`. `record`'s exit 1 and `tell`'s exit 3 are caught in
their step (`code=0; … || code=$?`): GitHub runs an unnamed shell as `bash -e`, which ended both steps before the
state, the summary and what was told were kept (WATCH-2). They are **scheduled, not chained** to the watch,
because GitHub mails a failed scheduled run to whoever last changed its schedule, the owner; that is the one path
relied on. Red fails every day until a release fixes it; amber fails once per version. CI never pushes.

**What the workflows keep to.** `permissions: contents: read` everywhere (`ci.yml` too), no job widens it, no
secret or token is named; GitHub's own `actions/checkout` (v7.0.1) and `actions/cache` (v6.1.0, `restore` and
`save`) are the only actions, pinned by full commit SHA with the version beside it (ARCHITECTURE §10); nothing paid,
no model turn, the key variables empty; only the plan jobs keep the token in git (`persist-credentials: false` on
every other checkout, since a vendor's binary runs as the runner's user: WATCH-6). `Tools/tests/test_workflows.py`
parses every workflow (PyYAML, else Ruby's Psych; neither is a failure), checks those rules, that every `needs.` and
`steps.` expression names a job or step that is there, that every `run:` block is valid bash and none reads a bare
`code=$?`, and that the cache keys the red and amber workflows share meet — and **runs** the steps that matter
(`StepRun`: a step's `run:` block from the parsed workflow under `bash -e`, with stand-ins for `curl`, `codesign` and
`file`): Tier 2's and the Claude watch's download-and-check on two-pair plans, where a refused signature, another
team, an Apple Development certificate, a symlink, a script, an executable that is not a Mach-O or a binary that does
not match its manifest runs nothing for either pair; and the record and tell steps on a red day, a told amber and a
finding to carry. `ci.yml`'s new Linux job runs these and the three scripts' tests.

**Not checked by the watches.** A turn, a tool item, an approval or a signed-in account on either CLI; Codex's
skills and items as text (Tier 2's live checks and schema diff cover them); the Codex act path
(`CodexActPreflight` is lane X's). Cost: on a private repository macOS minutes bill at 10× ($0.062 a minute against
$12 included a month, design §5.9) — Tier 2 and the Claude watch run only for new pairs, one Swift build per tree,
about 10–20 minutes each; on a public repository they are free, but schedules stop after 60 days without
activity. **Unmeasured until the owner's first dispatch** (OWNER-CHECKS 747–749): that a GitHub-hosted Mac starts
`codex app-server` signed out, how long each run takes, and that the amber workflows' failures mail him.

## 4a. Live M0 spike results (Claude) — recorded 2026-09-19

Run: `python3 Tools/spike-claude.py --yes --models sonnet,haiku` plus a follow-up latency probe, on the dev Mac (Intel, macOS 15.7), Claude Code 2.1.278, Max plan, warm process, the §3.3 spawn recipe.

**Read the ranges with their turn set.** The run had 9 Sonnet turns and 8 Haiku turns, of which only three
per model are the realistic popover tasks (`task:rewrite#1`, `task:reply#1`, `task:summary#1`); the rest are
probes, one of which produces an 8-token echo. A latency budget must be lifted from the **task** numbers, not
from a range that silently includes a probe. Every row below states which set it is quoting.

**Two deviations from the §3.3 recipe in this run**, visible in the `spawn` records: the Haiku process
carried **no `--fallback-model`**, and `--system-prompt-file` pointed at a temp directory rather than
`<AppSupport>/prompts/system.md`. Most importantly, **this run never sent `/config thinking=false`**: the
captures are `spike_version: "1"`, which defined the constant `CONFIG_THINKING_OFF` but had no code path that
sent it, and they contain no `thinking_off` record. **So every timing below is with thinking at its default,
not with the recipe's thinking off.** A later revision of `Tools/spike-claude.py` does send it and records
the send (`warm.thinking_off`); **re-run the spike and replace these numbers** — until then L3 has no
evidence and L2's thinking-off half has none either.

| Ref | Finding | Consequence |
|---|---|---|
| L1 | **Sonnet 5, VERIFIED.** Over the three rewrite tasks: **TTFT 655–1036 ms, full result 1193–1623 ms** (n=3). Across all nine turns of the run, including the short probes: TTFT 655–1036 ms, result **670**–1623 ms — the 670 ms minimum is the `slash:envelope` probe, an 8-token echo, and is not a task figure. Meets the product's sub-second promise (PLAN §3.1 principle 2) with the real system prompt and envelope in place. Token usage per turn, **which is not a measure of per-request overhead**: Sonnet reports `input_tokens` 2–4 with `cache_creation_input_tokens` 813–1141; Haiku reports `input_tokens` 667–1416 with the cache fields present and zero (§5.1 Q9 (c)), and its 1416 top value is the `clear:recall-before` turn, which carried the prior conversation. Per-request overhead under the final flag set is still §5.1 Q9 / M7 and is not what these numbers measure. | Sonnet 5 confirmed as the default. L1 supersedes M2 (0.70–0.84 s / ~1.0 s) as the current figure: M2 was reconstructed, L1 was measured with the real system prompt and envelope. Quote L1. |
| L2 | **Haiku 4.5 is NOT a fast tier. VERIFIED on latency.** Over the three rewrite tasks: **TTFT 3041–5173 ms** against Sonnet's 655–1036 ms on the same three tasks — **4.5–5.4× slower per task** (5.0× / 4.5× / 5.4×); result 3108–5290 ms. Across all eight turns: TTFT 1561–5968 ms. Haiku emitted thinking tokens on every turn (30 thinking events in 8 turns); Sonnet emitted **none** in 9 turns, and `--effort low` does not apply to Haiku. **Output was not identical.** On the three tasks Sonnet and Haiku agree in substance and differ in wording, byte-identical on **zero** of three: 139 vs 77, 174 vs 64, 227 vs 205 characters. An earlier revision claimed "identical … byte-for-byte on two of three tasks"; no capture supports it. **The thinking-off figures (1917–2947 ms) come from an ad-hoc probe on 2026-09-19 whose capture was not retained — UNVERIFIED**; the spike cannot reproduce them (see the section preamble), and they appear in neither capture. | **Do not offer Haiku as a "fast" option.** The conclusion survives on the latency numbers alone. The fast/balanced/best tier concept keyed to model size is wrong on this recipe; Sonnet 5 dominates on speed and is no worse on these tasks. PLAN §3.6 corrected. |
| L3 | **`/config thinking=false` — UNVERIFIED, reproduce before relying on it.** The claim is that it is accepted as a user message, costs no model turn (43 ms) and cuts Haiku's TTFT. None of it is in the retained captures, which are from a spike revision that never sent it (preamble). Two of the numbers are also arithmetically inconsistent with L2's own range: "~30 %" does not follow from 3041–5968 ms against 1917–2947 ms, which is a 37 % reduction at the low end and 51 % at the high end; and "free" is an inference — no token or cost figure was recorded. | **The step still ships**: PLAN §3.6 mandates sending it once per session, and §3.3/§3.8 record it. What is unverified is its cost and its effect, so do not quote 43 ms or ~30 % anywhere. `Tools/spike-claude.py` now sends it and records the send: **re-run the spike, cite the new capture filename here, and state the paired per-task figures** — or delete the numbers rather than keep figures that contradict the adjacent range. |
| L4 | **Warm start confirmed end to end.** The process stays silent on stdin (nothing in 2.0 s); after the first message, `send → system/init` is **40 ms** (Haiku) / **73 ms** (Sonnet) — both well inside the 500 ms the spike budgets. Teardown on stdin close exits 0. | The warm-process design holds; boot cost is fully paid before the user ever invokes. |
| L5 | **Runtime invariants hold**: `tools=[]`, `mcp_servers=[]`, `plugins=[]` on every `init`, on both models, with the §3.3 recipe including `--disallowedTools "mcp__*"`. | G1 is enforceable exactly as specified. |
| L6 | **Interrupt verified, and U1 is resolved** (promoted to M13). The control request is acknowledged by a top-level `control_response` with `response.subtype: "success"` and the matching `request_id`, **+1 ms** (Haiku) / **+13 ms** (Sonnet) after it is sent and before the `result`; the response body carries `{"still_queued": []}`. The turn then ends with `result` `subtype: "error_during_execution"`, `is_error: true`, **no `result` field** — and **the process is reusable afterwards** (a probe turn on the same process replied normally). | Implement against this shape; no respawn needed after an interrupt. The missing `result` field must be tolerated (ARCHITECTURE §3.x). |
| L7 | **`/clear` under the full §3.3 flag set is CONFIRMED on Sonnet** — remembered before, forgotten after (the reply was "NO MEMORY"); the reset emits a top-level `conversation_reset` with a `new_conversation_id`, then a fresh `init` and `result/success`, in **13.3 ms**. **The Haiku run of the same probe was inconclusive**, not a failure of the CLI: it asked the model to memorise a passphrase, the model declined, so it proved nothing there. Separately, the slash-interception probe (`/model sonnet` on the Sonnet run, `/model haiku` on the Haiku run) saw an assistant turn in **both** runs, which the spike's check read as the message reaching the model. **§5.1 Q11 shows from the same captures that it did not**: the assistant event is synthetic (`message.model == "<synthetic>"`, one per run) and the `result` carries `local_command: "model"`, `num_turns: 0`, `duration_api_ms: 0`. **M12 stands.** | `/clear` needs no further spike; this answers §5.1 Q3. Fix the probe to recall a prior *task* rather than a passphrase, so it works on any model. `/model` and `/clear` are settled (Q11) — do not re-run for them; only other command forms remain untested. The hard rule is unaffected: the envelope defeats interception either way, which this run **did** confirm (L8). |
| L8 | **The envelope defence works.** Text beginning with `/` wrapped in the fixed envelope reached the model and was echoed back verbatim, on both models. | PLAN §4.5's fixed first line is doing its job. |
| L9 | **Two top-level event types arrived that this document did not record.** (1) `rate_limit_event`, once per run, unprovoked: `{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1789862400,"rateLimitType":"five_hour","overageStatus":"rejected","overageDisabledReason":"out_of_credits","isUsingOverage":false,"unifiedWindows":{"five_hour":{"utilization":0.09,"resetsAt":1789862400},"seven_day":{"utilization":0.21,"resetsAt":1790226000}}},"uuid":"…","session_id":"…"}`. (2) `conversation_reset`, five times per run: `{"type":"conversation_reset","new_conversation_id":"…","uuid":"…","session_id":"…"}`. | Both added to the §3.5 parse table. `rate_limit_event` is the reset-time and utilisation source §3.11 needed and the Settings usage meter wants (PLAN §3.6) — it is **not** `api_retry`, which S20 shows has no reset field. It arrives without provoking anything, so §5.1 Q5's prohibition on provoking auth/billing errors costs us nothing here. U7 narrowed accordingly. |

Raw captures, all four gitignored because they contain model output:
`Tools/fixtures/claude-sonnet-20260919-224804.local.jsonl` and `…-224804.meta.local.jsonl`;
`Tools/fixtures/claude-haiku-20260919-224826.local.jsonl` and `…-224826.meta.local.jsonl`.
The `.meta` files carry the `spawn` record (verbatim argv), one `turn` record per phase with timings and
usage, one `init` record per init event, and the named `check` records quoted above.

## 4b. Image input — for screenshot-as-context (researched 2026-09-23, built in M5)

The owner decided on 2026-09-23 that screenshot-as-context belongs in v1 (PLAN §3.11). **Both engines send
one since M5 (lane E): Claude as an image block in front of the text, Codex as a base64 data URL in
`turn/start`'s input — inline, from memory, never a file. Neither is measured on Glint's recipe** (I2, I4:
OWNER-CHECKS item 83).

| # | Claim | Marker |
|---|---|---|
| I1 | **Claude**: the Agent SDK's streaming-input mode lists "Image uploads: attach images directly to messages" as a feature and shows the message shape — a user message whose `content` array carries `{"type":"image","source":{"type":"base64","media_type":"image/png","data":…}}`. That is the stream-json user-message shape Glint already sends (§3). | **DOC** — code.claude.com/docs, *Agent SDK › Streaming Input*, fetched 2026-09-19 (the path is inferred from the saved filename `agent-sdk_streaming-vs-single-mode.md`; re-source it before citing) |
| I2 | **Claude, on Glint's recipe**: that `claude -p --input-format stream-json` passes an image block through under `--safe-mode --tools ""` on a subscription login. | **UNVERIFIED** — needs one live turn with a tiny PNG. Spends a little subscription usage, so it runs when the owner asks, not before. |
| I3 | **Codex, 0.155.1**: `turn/start`'s `input` is a list of `UserInput` (`v2/TurnStartParams.json`). An image is `ImageUserInput {"type": "image", "url": string, "detail"?: ImageDetail \| null}` — **`url`**, not the `image: ImageReference` the `main` source showed on 2026-09-23 — and `ImageDetail` is `auto \| low \| high \| original`. The schema also has an image variant that takes a **path** on disk. Glint sends only `ImageUserInput`, its `url` a `data:image/png;base64,…` or `data:image/jpeg;base64,…` URL of the attachment's own bytes and `detail: "high"`, images first and the text last (`CodexProtocol.TurnInput`, which has no case that can name a path or a file; `NoImageFilesTests` rule (a) keeps the path variant's name out of every source file and the fakes). | **STATIC** — the pinned schema, `Tools/fixtures/codex-schema/0.155.1/v2/TurnStartParams.json`, read 2026-10-07; held closed by `codexImageTurnValidatesAgainstPinnedSchema` |
| I4 | **Codex, on Glint's recipe**: the wire name of those variants inside `turn/start`'s `input` array, and that they work in a `read-only` sandbox on a ChatGPT login. The app-server README read the same day does not mention images at all. | **UNVERIFIED** — the schema can be regenerated locally with `codex app-server generate-json-schema --out DIR` (no model call); the behaviour needs one live turn. |
| I5 | **Prefer in-memory over a file.** `LocalImage` takes a *path*, which would mean writing a screenshot — user content — to disk, against the no-disk rule (PLAN §4.10). `Image` with a base64 data URL, and Claude's base64 block, both keep it in memory. Build against those. | design consequence of I1/I3 |
| I6 | **Codex says which models read images**: `model/list`'s `Model.inputModalities: InputModality[]`, `InputModality` one of `text`, `image`, `audio`, **default `["text","image"]`**. Glint reads it into `ModelInfo.acceptsImages` (`CodexModel.acceptsImages`): absent or `null` is the default, so **yes**; a list decides by whether it holds `image`; anything else is a listing Glint cannot read, taken as no. A screenshot turn on a model listed without `image` is refused `.imagesUnsupported` before its `turn/start` — the thread is started as for any turn, with Glint's system prompt and nothing of the user's; a model the list does not name (unlisted, or the list unread) is **not** refused, since Codex reports a screenshot it cannot use as an error. The probe's five models all list `["text","image"]`. Claude's three aliases are marked `acceptsImages: true` (I9). | **STATIC** — `v2/ModelListResponse.json`; the list is the 2026-10-05 no-sign-in probe's (§4.8). `missingInputModalitiesAcceptsImages`, `modelWithoutImageRefusesBeforeWrite` |
| I7 | **The echo**: a turn's `userMessage` item (`item/started`, `item/completed`) holds the turn's `UserInput` list (`UserMessageThreadItem.content`), so a screenshot's data URL is expected back in two lines of up to about 4.97 MB each at `ImageLimits.maxEncodedBytes` (3,500,000 bytes → 4,666,690 characters of data URL; measured with 100,000 three-byte characters of text, more than any envelope Glint builds). Both fit the connection's 8 MiB inbound line cap (`JSONRPCDecoder.defaultMaxLineBytes`, 8,388,608 bytes) with 3,421,606 bytes to spare; a line over it is drift, which ends the turn. **That sum is for one screenshot**: two at the cap come to about 9.33 MB a line, so every engine refuses a turn carrying more than one before it is queued (`ImageInputGuard.maxImagesPerTurn`, §3.4), and the test builds as many as that allows, so raising it fails the test first. `userMessage` is an allowed item type, and its content is not read, so the echo trips nothing. **Whether the server echoes the data URL whole, or as the `<image data URL omitted: …>` text the 0.155.1 binary holds, is unmeasured**: the engine logs each echo's image count and URL lengths, never the URL, for the owner's log read (OWNER-CHECKS item 83). | **STATIC** — the schema; the sizes computed (`base64AtCapPlusEnvelopeFitsInboundCap`; `moreThanOneImageIsRefusedBeforeAnythingIsWritten`); the echo's form **UNVERIFIED** |
| I8 | **Codex checks a data URL itself.** The 0.155.1 binary holds `invalid image data URL: `, ``unsupported image ` ``, `failed to decode original-detail image bytes: ` and `skipping original-detail estimate for non-base64 image data URL`: it decodes the URL locally, and may resize or re-encode it before the request (**INFERRED** from the strings alone). Whether a bad one is a JSON-RPC error on `turn/start` or a failed turn is unmeasured. `Tools/fake-codex.sh` refuses a bad data URL, or any input but text and that one image shape, with error `-32602` on `turn/start` — its own choice, not a measurement. | **STATIC** — `strings -n 8 /usr/local/Caskroom/codex/0.155.1/bin/codex`, 2026-10-07, nothing executed |
| I9 | **Claude's limits.** Every model behind Glint's aliases reads images. The high-resolution tier — Opus 4.7 and later, Sonnet 5 — takes up to **2,576 px on the long edge**, up to 4,784 visual tokens an image, with coordinates 1:1 to pixels; earlier models took 1,568 px, larger images downscaled by the API; tokens scale with pixel area, about one per 28 × 28 patch. `ImageLimits.maxLongEdge` (1,920 px) is under 2,576, so a Sonnet or Opus turn sees the capture unscaled; Haiku 4.5 is believed to downscale it to 1,568 (**INFERRED**). The API's own per-image byte cap was not re-read (this lane had no network): `ImageLimits.maxEncodedBytes` (3.5 MB) is believed under it (**UNVERIFIED**). PNG and JPEG, the two Glint encodes, are the shape I1 documents. | **DOC** — Anthropic's model-migration guide (Opus 4.7, Sonnet 5, Opus 5 sections) and cost guide, as cached in Claude Code's `claude-api` reference of 2026-09-25 (`platform.claude.com/docs/en/build-with-claude/vision.md` is the live source; re-read it before a release) |

**The macOS side** — the screen-recording permission, the capture's exclusions, the overlay, and how a
capture is encoded to fit `ImageLimits` — is PLAN §3.11's, built in lane D (M5).

## 4c. Other engines — "bring your own harness" (researched 2026-09-23)

The owner treats bring-your-own-harness as Glint's selling point. The bar an engine has to
clear is PLAN §2.1's, not "has an API": an official client, the user's own subscription (or
free and local), headless streaming, and tools that can be verifiably turned off — plus the
no-disk rule, which several otherwise-suitable harnesses break by saving every session.
Researched with an adversarial check of each claim; every row is **DOC**, read 2026-09-23.

| Engine | Own subscription | Official headless client | Verdict | Deciding reason | Source |
|---|---|---|---|---|---|
| Kimi Code (Moonshot) | Yes, Plus tier and above | `kimi -p`, `kimi acp` | with caveats | cannot confirm tools are off; sessions are saved to disk; guidelines say "personal interactive use only" | moonshotai.github.io/kimi-code/en/reference/kimi-command.html · …/kimi-acp.html · kimi.com/code/docs/en/kimi-code/community-guidelines.html |
| Gemini CLI | **No** — individual subscriptions ended 2026-06-18, as §1 already records | API keys only | no | that is the deferred API-key engine | developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals |
| Antigravity CLI (Gemini's successor) | Yes, Google AI Pro/Ultra | closed source | no | its terms call third-party access "a breach" | antigravity.google/terms |
| OpenCode | ChatGPT and Copilot yes; Claude no | third-party, holds the sign-in itself | with caveats | saves every session; a no-save mode was declined upstream | opencode.ai/docs/providers · github.com/anomalyco/opencode/issues/4489 |
| Ollama (local) | none needed, free | local HTTP server, not a CLI | **yes** | no tools unless the request sends them; needs a new engine type | docs.ollama.com/api/chat |
| Ollama Cloud | Yes, paid plans | same local server once signed in | **yes** | the cleanest route to Kimi's own K3 model | docs.ollama.com/cloud · ollama.com/pricing |
| LM Studio | none needed, free | local server, closed-source app | with caveats | tools are opt-in, but "no tools" on a plain request is implied rather than stated | lmstudio.ai/docs/developer/core/mcp |
| GitHub Copilot CLI | Yes, paid plans | `copilot -p`, `--acp` | with caveats | saves full sessions and syncs them to the GitHub account by default | docs.github.com/en/copilot/concepts/agents/copilot-cli/chronicle |
| Cursor CLI | Yes | `agent --print`, `agent acp` | not in v1 | its start-up message lists no tools, so Glint cannot run its `init` assertion | cursor.com/docs/cli/reference/output-format |

**ACP is not a shortcut to "any agent".** The Agent Client Protocol has no message in which the
agent reports its tools (agentclientprotocol.com/protocol/session-setup), so a single generic
ACP engine could not enforce the hard rule that refuses to send unless the tool list is empty
(§3.4). Every harness needs its own verified way to prove it has no tools.

**"Jev"** — the model the owner heard of as "a new open source model". The name matches
**Jev from TypeSafe AI**, in limited early access since 2026-09-15 — but it is **not open
source** (no weights published), it **does not generate text** (its docs: "No text generation,
no parsing"; it returns typed values with probabilities), and it is a paid hosted API. It
cannot be a Glint engine. Unofficial community re-implementations appeared the same week and
share the limitation. Sources: en.wikipedia.org/wiki/Jev_(AI_model), docs.typesafe.ai,
marktechpost.com/2026/09/19/typesafe-ai-releases-jev. Whether the owner meant a different model
is an open question for him.

## 4d. Act-mode targets, and one v1 finding (researched 2026-09-23)

Act mode is M8 (PLAN §3.9). These rows confirm the owner's named targets exist; the design
constraints are already written. **Row A5 is not act mode — it bears on v1's hard rule.**

| # | Claim | Marker |
|---|---|---|
| A1 | **Slack**: Slack's official MCP server posts messages **as the user**; the claude.ai Slack connector exposes `slack_send_message` and **no draft tool**; it needs the workspace admin's approval, and on Claude Team/Enterprise an Owner's too. Whether ChatGPT can post to Slack is unverified. | **DOC** — docs.slack.dev/ai/slack-mcp-server; claude.com/connectors/slack; support.claude.com/en/articles/11176164; read 2026-09-23 |
| A2 | **Linear**: the claude.ai Linear connector includes `create_issue`. Connectors load only under a subscription login, and a non-interactive session cannot sign in to one. | **DOC** — claude.com/connectors/linear; code.claude.com/docs/en/mcp; read 2026-09-23 |
| A3 | **DaVinci Resolve**: Resolve 21.1 **Studio** reportedly ships a built-in MCP server naming Claude Code and Codex as clients. Blackmagic's own release page did not load, so its tools are unknown; a community server exposes 37–389. An open-ended "work in Resolve" conflicts with §3.9 constraint 1, that the model never chooses the tool. | **DOC, trade press only** — cined.com, 2026-09; the primary source is unverified |
| A4 | **Codex apps**: Codex lists "apps (connectors)" with chatgpt.com install links. That they are the user's own ChatGPT connections is not confirmed by a readable OpenAI page. | **DOC, partial** — learn.chatgpt.com/docs/app-server.md; read 2026-09-23 |
| **A5** | **Codex apps are "on by default"** in its configuration, and PLAN §4.4's per-thread config does not turn them off. On a signed-in account that could put the user's connected apps into a v1 session — against the hard rule that no engine request carries tools. | **DOC** — learn.chatgpt.com/docs/config-file/config-reference, read 2026-09-23. **TODO (M4):** disable apps in the Codex recipe and add them to the `init`-time assertion alongside tools, MCP servers and plugins; refuse to send if any are present. |

### 4e. The M8 gating check, run 2026-10-22 (`Tools/spike-act.py`, default mode — free, no model turn)

Run by the lead on the owner's dev Mac, at his request, right after he signed the `claude` CLI in again (`claude auth status` had reported `loggedIn: false` that morning; the September sign-in had lapsed). CLI **2.1.278**. `claude mcp list` saw **5 account-level connectors** (scope `claude.ai config`): Claude Docs, **Linear** (status Connected), Google Drive, Google Calendar, Gmail — no locally configured server. Of the owner's seven first tools (PLAN §3.9, 2026-10-21) only **Linear** is visible; PostHog, Slack, Jira, ClickUp, Mixpanel and Notion are not, so the gating precondition is **unmet for six of seven** until the owner connects them at claude.ai (Settings › Connectors) on the account this CLI is signed in to. Static facts from `--help`: `--restricted`, `--safe-mode`, `--permission-prompts` and `--mcp-config` are listed; `--permission-prompt-tool` exists and takes a value but is undocumented in `--help`. **Re-run the same day** after the owner connected more tools: 7 account connectors — Claude Docs, **Notion**, **Slack**, **Linear** (all three status Connected), Google Drive, Google Calendar, Gmail. PostHog, Jira, ClickUp and Mixpanel are still not visible; the owner judged three enough for M8's testing (an issue, a page, a message), the rest to be added later. **Not measured** (needs `--live`, a few spawns and at most two tiny model turns against the script's own local echo server, never a real connector): Q2's per-flag `system/init` comparison and Q3's `can_use_tool` payload.

**`--live`, run 2026-10-22 with the owner's approval** (`--live --yes --expect slack,linear,notion`; model haiku; six `/clear`-only init spawns reported `turns=0 tokens=0 local_command=clear`, two short probe turns; fixture `Tools/fixtures/act-20261022-230845.local.jsonl`, git-ignored; exit 3 because Q3 captured nothing):
- **Q1:** met for Slack, Linear and Notion.
- **Q2, `system/init` by flag set** (spawned with Glint's env: the login-shell env plus `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, API-key variables removed): **0 claude.ai connectors in every flag set, plain included**, although `claude mcp list` lists seven. So in a `-p` stream-json session started this way the account connectors did not load. Whether `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` suppresses them, or they connect after `init`, is **open** — M8's design turns on it. Plain: 26 built-in tools, 31 skills, 6 agents, one `memory_paths` entry (not CLAUDE.md); `--restricted`: 23 tools, 16 skills, 6 agents, no `memory_paths`; `--safe-mode` and Glint's read-mode recipe: no `memory_paths`.
- **`--tools ""` is not the MCP boundary** (again, on 2.1.278): with a local MCP server loaded, `init.tools` listed `mcp__glintspike__glint_echo`.
- **Q3:** no `control_request` / `can_use_tool` arrived within 150 s on either route. The MCP route produced a `system/permission_denied` event instead: under the default permission mode the CLI refused the tool itself and never asked the host. The next probe — one run, by hand — adds an explicit permission mode (the script suggests `--permission-mode manual`); M8's research decides which before any further spend.

**The M8 probes, run 2026-10-23 by the lead with the owner's approval** (`Tools/spike-act.py --probe free` then `--probe permission`; CLI 2.1.278, signed in, Max; fixtures `Tools/fixtures/act-probe-20261023-*.local.jsonl`, git-ignored). **Correction to the 22 October rows above:** those runs were started from inside a Claude Code session and inherited about 34 of its variables (`ANTHROPIC_BASE_URL`, `CLAUDE_CODE_CHILD_SESSION`, `CLAUDE_CODE_ENTRYPOINT`, `CLAUDE_CODE_OAUTH_SCOPES`, `MCP_CONNECTION_NONBLOCKING`, …); the probes capture the env as the app does — a login shell from a launchd-like minimal env — and print only the names they left out. Measured:
- **F1 — connectors reach `init` in Glint's env.** With Glint's env as is (non-blocking), the init after a `/clear` at ~0 s listed none, and the one at ~10 s all seven, `connected`, `source: claudeai`, 208 tools. With `MCP_CONNECTION_NONBLOCKING=0` **all seven are in the first init**. A later `/clear` emits a fresh `system/init`. Every `/clear` was local (`turns=0 local_command=clear api_ms=0`). Control without `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`: the same connectors, some `pending`/`needs-auth` at first. So the 22 October "0 connectors" was the inherited env, not Glint's.
- **F2 — the candidate act recipe** (`--tools "" --setting-sources "" --permission-mode default --permission-prompt-tool stdio`, + the wait variable): all 7 connectors load; **0 built-in tools**; no ListMcpResources/ReadMcpResource/EndConversation; `permissionMode: default`; 0 plugins; 16 bundled skills; 1 `memory_paths` (the CLI's auto-memory); 2 MCP prompts offered as slash commands.
- **F3 — `--restricted`** keeps every connector and drops `memory_paths`.
- **F4 — under `--setting-sources ""`, an app-written `--settings` applies:** (a) `allowedMcpServers: [{serverUrl: "https://mcp.linear.app/*"}]` left only `claude.ai Linear` and **blocked the local echo server**; (b) `deniedMcpServers` by name removed `claude.ai Slack`; (c) `permissions.ask` on a tool was accepted; (d) `--disallowedTools <exact name>` removed that one tool from `init.tools`.
- **F5 — `source` is on the wire:** 168 of 168 connector entries carried `source: claudeai` (the local echo server's is `dynamic`).
- **F6 — `mcp_status` carries no input schemas on 2.1.278:** each tool is `{name, annotations}` only, and the response carries `config` (url and id) for every connector — dropped at the parse boundary by the probe, never stored or printed. A tool's input fields cannot be learned from the CLI this way.
- **L1 — the host permission round-trip works:** with `--permission-prompt-tool stdio` (no SDK `initialize` needed), the model's call arrives as `control_request {subtype: can_use_tool}` with keys `display_name, input, mcp_server {name, source}, permission_suggestions, subtype, tool_name, tool_use_id` (no `decision_reason` for a plain tool); answering `allow` with an `updatedInput` different from the model's **made the tool run with Glint's value** (the echo returned it; the server's log shows it). The cwd stayed empty.
- **L2:** a second call gets its own `can_use_tool`; `deny` with `interrupt: true` ends the turn with `result/error_during_execution` (`permission_denials: 1`) and the process exits 1.
- **L3:** a form elicitation arrives as `control_request {subtype: elicitation, mcp_server_name, message, mode: form, requested_schema}`; answering `decline` reached the server as `{"action": "decline"}`. The CLI's MCP client declares `elicitation` and `roots`.
Cost: no model turn in the free probes; a few small haiku turns in L1–L3.

**F7 and L4, run 2026-10-26 by the lead with the owner's approval** (`Tools/spike-act.py --probe act-full`,
free, then `--probe act-permission`, paid: three haiku spawns against the script's own echo server only; CLI
**2.1.278**, signed in, Max; the probe env a login shell from a launchd-like minimal env — 17 variables, the 33
names only a parent process had set left out; fixtures `Tools/fixtures/act-probe-20261026-105328.local.jsonl`
(F7) and `…-105445.local.jsonl` (L4), git-ignored; no url, id or description was printed or kept). Measured:
- **F5 again:** 33 of 33 connector entries carried `source: claudeai`.
- **F7w — discovery as Glint runs it** (the `https://*/*` allowlist alone, `claude-in-chrome` denied, hooks off,
  the act env): the first `init` **5.27 s** after the spawn; all seven connectors `connected`, `source: claudeai`;
  216 tools; `permissionMode: default`; 0 plugins; no `memory_paths`. Every `/clear` was local (`turns=0`,
  `api_ms=0`).
- **F7 linear / notion / slack — `ActRecipe`'s act argv**, each on its vendor's published pattern
  (`https://mcp.linear.app/*`, `https://mcp.notion.com/*`, `https://mcp.slack.com/*`), deny lists and
  `--disallowedTools` by exact name from F7w's `init`, the ask rule on the bound tool: first `init` **2.46, 2.44
  and 2.22 s**; each listed exactly its connector (`connected`, `claudeai`) and exactly the bound tool
  (`save_issue`, `notion-create-pages`, `slack_send_message_draft`); `default`, 0 plugins, no `memory_paths` —
  **the act invariant HOLDS for all three**.
- **F7x — Linear on the wildcard**, the other six denied by name: first `init` 7.45 s; Linear **still `pending`,
  0 tools, at every `/clear`** (7.5 s and 10.0 s) — the invariant waits and, at the old polls, refused. The
  wildcard path is slower; Glint now polls it to ~30 s (§3.12).
- **F7m — `mcp_call`**, host-initiated, on the echo server alone (its allowlist the echo server's
  `serverCommand`): with the ask rule, with `--disallowedTools` naming the tool, and with a `permissions.deny`
  rule on it, **no `can_use_tool` came and the echo server ran the tool** (response `success`, `content`); only a
  second echo server outside the allowlist was refused (`MCP server not connected`). No cwd write, no project
  file. **Rejected** (§3.12).
- **L4a — the act recipe whole** on the echo server (`--max-turns 4`), the act message's constant, Glint's ask
  rule; allowed with an `updatedInput` that left out `description`, which the model had sent: **one
  `can_use_tool` with keys exactly `decision_reason_type, display_name, input, mcp_server, subtype, tool_name,
  tool_use_id` — `decision_reason_type: "rule"`, no `decision_reason`, no `permission_suggestions`**. The server
  received `title` alone: **`updatedInput` replaced the input wholesale**. The echo's 60,000-character answer came
  back to the model as a 2,326-character **`<persisted-output>` pointer** — "Output too large (58.6KB). Full output
  saved to: `<config>/projects/<cwd slug>/<session>/tool-results/<tool use id>.json`", then a 2 KB preview (the
  line's `tool_use_result` carried the whole text) — and that project folder held **one file** after the run.
  The model then read the pointer and answered (`num_turns: 3`).
- **L4b — the same with `--max-turns 1`:** one `can_use_tool`, the same shape; allowed; **the tool ran**; the
  `user` line with the allowed call's `tool_result` came, then `result/error_max_turns` (`is_error`,
  `num_turns: 2`, `terminal_reason: max_turns`, `errors: ["Reached maximum number of turns (1)"]`), and **no
  assistant message after the result**.
- **L4c — learn under `dontAsk`** with the ask rule and the golden message (`--max-turns 2`): **no
  `can_use_tool`**; the model's `tool_use` (its example values read for names and types only); a
  `system/permission_denied` line (`decision_reason_type: "mode"`); the call's error result carrying the CLI's
  sentence with the tool's name in it — "Permission to use <tool> has been denied because Claude Code is running in
  don't ask mode. IMPORTANT: You *may* attempt to accomplish this action using other tools …"
  (`tool_result_meta.non_execution_kind: permission-rule`); the model then read it and answered (`success`,
  `num_turns: 2`).
Cost: F7 none — every spawn `/clear` only; L4 three small haiku turns (the CLI reported $0.018 at list price,
usage on the Max plan). **What the code took from them** is §3.12's, each place naming its measurement:
`ActRules.measuredRequestKeys` and `measuredOwnAskReason` (and S19's `.managedPolicy(reason:)` verdict, since a managed
`permissions.ask` would look the same), every model-filled field still required, `--max-turns 1` on act and
learn, the act's own project folder removed after every run and the pointer never quoted,
`ActRules.dontAskDenial`, the three vendor patterns used and the wildcard's longer polls, `mcp_call` rejected.
The spike itself removes nothing: L4a's project folder (the echo's text only) is still in the owner's
`~/.claude/projects` — OWNER-CHECKS item 411.

**M1, run 2026-11-12 by the lead with the owner's approval** (`Tools/spike-act.py --probe conversation`; CLI
**2.1.278**; model haiku; **the probe's own echo server, never a real connector** — `glint_echo` in
`permissions.allow`, `glint_echo2` in `permissions.ask`, by exact name in `--settings` under `--setting-sources
""`; spawns M1-0 (`/clear` only), M1-A (`--include-partial-messages`, `--max-turns 12`) and M1-E
(`--max-turns 3`); fixture `Tools/fixtures/act-probe-20261112-133354.local.jsonl` in the `act-chat` worktree,
git-ignored). Measured:
- **(a)** An exact-name `permissions.allow` in `--settings` under `--setting-sources ""` runs the tool with **no
  `can_use_tool`**. Reads go unasked as designed.
- **(b)** A deny **without** `interrupt`: the turn goes on to a result and the process lives. The `tool_result` is
  `is_error: true`, its text **Glint's message byte for byte**, and `non_execution_kind: "permission-rule"` — not
  `user-rejected`, which is the Esc (interrupt) shape. A revised call brings a **new** `can_use_tool`. So a
  confirmed denial for a deny without interrupt is an error whose text is byte-equal to the message Glint wrote
  for that request (kind `permission-rule`); `isMeasuredDenial` stays for the interrupt path.
- **(c)** A second user message after `result` starts a new turn on the same process with the context intact.
  **An `init` arrives after every user message written** — `checkConversation` must pass on each.
- **(d)** Two `tool_use` blocks in one assistant message bring **one** `can_use_tool`; the second comes only after
  the first is answered. Holds are sequential: the popover shows one card at a time.
- **(e)** `--max-turns` counts **per message** (a per-message cap of 12 is right); after `error_max_turns` the
  process takes the next message normally.
- **(f)** `--include-partial-messages` brings text deltas; the `init` is unchanged by the flag (capabilities
  `interrupt_cancel_queued_v1`, `interrupt_receipt_v1`, `msg_lifecycle_v1`).
Cost: M1-A cumulative $0.0235, M1-E $0.0209 at list price (8 messages, 16 API calls), on the Max plan. **What the
code took from it** is §3.12's act conversation: reads in `permissions.allow` (a), `ActRules.denyContinuing` and the
confirmed denial (b), the `init` checked after every message (c), the ledger built for sequential holds (d),
`--max-turns 12` per message and `error_max_turns` as a turn's end (e), and `--include-partial-messages` (f); the
`chat*` fixture lines are M1's shapes, scrubbed, with the model's, the tools' and the texts replaced.

### 4f. Claude Code 2.1.323 — measured 2026-11-16 (free probes, `/clear` only)

The owner's `claude` updated itself from 2.1.278 to **2.1.323** (M1 Pro, macOS 27.2.1). Every real answer and every act
then failed closed: `protocol drift: system/init did not decode: plugins missing or not an array of strings`, then
`G1 failed: Claude engine needs attention: its init could not be read.`; acts ended `refused protocolDrift`, and
discovery `the connections were not listed: protocolDrift`. The lead captured the new `init` with two free probes —
the read-only recipe's argv and the act recipe's, each sending `/clear` alone, answered locally (no model call) —
and kept the raw lines outside the repository; the scrubbed lines are `WireFixtures.clear2_1_323` and
`ActWireFixtures.actInit2_1_323`. What was measured:

- **P1 — `plugins` holds objects.** `{"name", "path", "source"}`, not strings. 2.1.278's empty array of strings no
  longer describes it, so the 2.1.278 decoder refused every `init` as undecodable — a refusal, as G11 asks, but every
  one.
- **P2 — built-in plugins are listed under the recipe.** Three, each `path: "builtin"`:
  `cc-plugin-agents-md@builtin`, `cc-plugin-privacy@builtin`, `cc-plugin-plugin-authoring@builtin` — under
  `--safe-mode` and `--setting-sources ""`. `claude --help` now says `--safe-mode` disables installed plugins while
  "built-in tools and plugins … work normally". `--bare` still takes API-key auth only (never OAuth); no environment
  variable turns the built-ins off.
- **P3 — `enabledPlugins` turns them off.** `--settings` with `{"enabledPlugins": {"<source>": false, …}}`: the
  read-only recipe's `init` then shows `plugins: []`, `tools: []`, `mcp_servers: []`. The act recipe (with
  `MCP_CONNECTION_NONBLOCKING=0`, `disableAllHooks` and the same `enabledPlugins` in its settings file) shows
  `plugins: []`, 8 connectors, 244 tools all `mcp__…`, no built-in tool, `interrupt_receipt_v1` still advertised.
- **P4 — `/clear` on a fresh process brings an `init`** (§5.1 Q10, on this version): the lines are
  `conversation_reset` (now with `trigger: "clear"`, `user_message_uuid`, `timestamp`), a new
  `system/background_tasks_changed` (`tasks: []`), the `init`, and the local `result` (`local_command: "clear"`,
  `num_turns: 0`, `duration_api_ms: 0`; `duration_ms` 16 on the read-only recipe, 32 on the act recipe).
- **P5 — what else the `init` says**, against every field Glint decodes: `tools`, `mcp_servers` and
  `apiKeySource: "none"` as before; `model` the full id `claude-sonnet-5-5` / `claude-haiku-5-5`, which
  `ActInvariant.modelMatches` takes for the aliases; `permissionMode: "default"`; `cwd` as before; **no
  `memory_paths`** on either recipe (`CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`); `mcp_servers` entries still keyed `name`,
  `status`, `source` (their `source` values were not read); **`capabilities` grew from 3 to 18** —
  `interrupt_receipt_v1`, `interrupt_cancel_queued_v1`, `interrupt_send_now_v1`, `interrupt_requeue_taken_v1`,
  `msg_lifecycle_v1`, `request_marker_lists_v1`, `ask_user_question_unanswered_v1`, `lifecycle_wakeup_source_v1`,
  `sdk_mcp_tools_list_changed`, `sdk_mcp_manifests`, `mcp_read_resource_v1`, `mcp_tool_ui_meta_v1`, `ui_surface_v1`,
  `mcp_call_result_not_for_model_v1`, `mcp_call_check_permissions_v1`, `voice_call_talk_line_v1`,
  `withdrawn_files_note_v2`, `ui_pane_widget_v1`. New keys Glint does not read: `skills` (16 built-in skills —
  `deep-research`, `dataviz`, … — which with `tools: []` cannot act), `agents`, `slash_commands`,
  `terminal_slash_commands`, `startup_timing`, `per_turn_effort_active`, `view_mode`, `messaging_socket_path`
  (read-only recipe only), `original_cwd`, `additional_directories`, `fast_mode_state`,
  `fast_mode_disabled_reason`, `ultrathink_available`, `ultrathink_typed_raises`, `analytics_disabled`,
  `product_feedback_disabled`. The local `result` gains `credential_expires_at`, `subagent_stats`,
  `safety_stops`, `queued_turn_count`, `result_index`, `model_usage_since_last_result`, and carries no
  `terminal_reason`, which Glint decodes as optional and reads nowhere.

**What the code took from it** (the 2026-11-16 fix round): `plugins` decodes in both shapes, any entry still failing
G1 and the act invariant (`InitPlugin`); both recipes turn the three built-ins off (§3.3's `--settings`, §3.12's
`enabledPlugins`); a pre-flight `init` listing built-ins and nothing else is learned once per spawn and remembered
per CLI version (§3.4); `mcp_servers[].source` is read only as a closed word, its value never kept
(`MCPServerEntry.closedSource`). Read mode answers on 2.1.323 with these.

**Act mode on 2.1.323 — re-measured and allowed (2026-11-17).** The act invariant used to assert the exact capability
set the act recipe was measured against (the three of 2.1.278), so 2.1.323's eighteen refused every act `cliChanged`.
The lead re-ran §4e's probes on 2.1.323 with the owner's approval. **M1** (`spike-act.py --probe conversation`, haiku,
the echo server alone, with `enabledPlugins` turning the built-ins off; 8 paid messages, about $0.005 at list price):
(a) an exact-name `permissions.allow` runs with no `can_use_tool`; (b) a deny without interrupt keeps the turn, its
`tool_result` is Glint's message byte for byte, `is_error`, `non_execution_kind` `permission-rule` — haiku replied
rather than revising, the model's choice, not the protocol; (c) a second message continues with its context and brings
an init; (d) two calls in one message ask one at a time; (e) `--max-turns` counts per message and the process takes a
message after `error_max_turns`; (f) text deltas come and the init is unchanged by the flag. New events seen and
ignored: `system/status`, `system/thinking_tokens`. **F1–F6** (free): connectors reach the init after `/clear`, and
the first with `MCP_CONNECTION_NONBLOCKING=0`; no built-in tool, `ListMcpResources`/`ReadMcpResource` and
`EndConversation` absent, `permissionMode` default; `permissions.ask` honoured; every connector entry carries
`source` (192 of 192); `mcp_status` answers through the allow-list. The probes' own recipe left `plugins` at 3 and
`memory_paths` at 1 (it sets neither `enabledPlugins` outside M1 nor `CLAUDE_CODE_DISABLE_AUTO_MEMORY`); Glint's
recipes set both. **The owner's decision (2026-11-17):** the three measured capabilities must all be present; others
are allowed (`ActInvariant.commonFailure`; `ActInitTests.aMissingCapabilityRefusesAndAnAddedOneDoesNot`,
`BuiltInPluginTests.the2_1_323ActInitDecodesAndItsCapabilitiesPass`, both mutation-tested).

**Measured since** (the Claude Code watch, 2026-11-17, signed out, §3.13): `/config thinking=false` is answered
locally on 2.1.323. **Unmeasured:** the built-ins' `name` values (the capture that listed them was not kept; the fixtures read `name`
off `source`); whether a key in `enabledPlugins` that names no plugin the CLI has is ignored (every spawn turns off
the measured three and everything learned on any version, so a later CLI that drops one meets such a key); a model
turn on 2.1.323 under the recipe; `/config thinking=false` on 2.1.323 signed in (§4a L3); the 2.1.323 act init's
`source` values. OWNER-CHECKS items 570 and 571.

### 4g. Codex act gating check — acting with ChatGPT (701–709 and 713 run; the rest still to run)

**Status: started as a skeleton; items 701–709 and 713 have run since, the rest have not.** Every cell
marked `—` is empty until its run. The settled design these checks measure, and what Codex's source leads us to expect, are in
`docs/handoff/research/2026-11-25-codex-act/` (`report.md` amends `design.md`); they are not repeated here, so that
nothing below reads as measured. The owner's checks are OWNER-CHECKS 700–721.

*Changed 2026-11-30:* items 701 to 706 have been done since (2026-11-26 to 2026-11-29). Their results are in OWNER-CHECKS
701–706 and are not yet copied into the tables below, which stay `—` except where a cell names its source: 705's
resource count, and the two allow-lists below (f524acb5).

**The order is fixed (PLAN §3.9):** research (done, 2026-11-25), this check on the owner's Mac, the act threat-model
review of the Codex profile (draft entries T40–T46 in the research folder, item 721), then design and build.

**The owner's calls of 2026-11-25 that the check assumes:** Codex is upgraded to **0.172.0** first (he runs `brew
upgrade --cask codex`; the lead checks the signatures of `codex`, `codex-code-mode-host` and `codex-exec-server` and
clears `com.apple.quarantine` with his OK, item 700); DC2 the verified re-issue; DC3 the app and account ids held in
memory for one act only; DC5 every call asks on a workspace account; DC8 acts keep running on an unchecked Codex with
a breaker that stops ChatGPT acts for good after the first call that runs without Glint being asked, plus the CI
watch of Codex's approval path.

*Changed 2026-12-01 (the owner changed DC2; OWNER-CHECKS 721 has his words):* for 1.0, a ChatGPT step on the
preview can only be approved or turned down, and the user types a change; the verified re-issue moves to after 1.0,
and Claude keeps editing. So item 711, which measures the re-issue (G-P5), is kept, with its probe mode and table
below, but is not needed for 1.0, and its result decides nothing for 1.0. None of the go/no-go gates is 711's.

**The probe.** `Tools/spike-codex-act.py`, one mode per item (`--item N` names it). Every mode prints its whole plan
— the spawn, the `-c` session flags, the config Glint writes and every message — and executes nothing unless `--run`
is given; a paid mode also needs `--yes`. It runs only a Mach-O Codex (symlinks resolved; a script named `codex` is
refused) that carries no quarantine flag and is signed `Developer ID Application: OpenAI OpCo, LLC (2DC432GLL2)`,
refuses a version other than 0.172.0 for 705 and the paid items (`--any-version` to measure another), refuses to run
while Glint is running, uses Glint's `codex-home` (never `~/.codex`; a fresh temporary home only for 701's generator
and 706's second-home comparison), never reads `auth.json`, strips key, token and `RUST_LOG` variables, initializes
as Glint does (`clientInfo.name` `glint`: Codex makes it the originator it sends OpenAI), and prints names, counts
and schema words only. Each run writes the same narrow report to
`Tools/fixtures/codex-act-<mode>-<stamp>.local.json` (git-ignored). Its tests run against a fake app-server, never a
real binary: `python3 Tools/tests/test_spike_codex_act.py`.

**What it allows on his accounts.** Reads only in the app the turn names. A write only when every check holds, each
printed as yes or no and never a value: (a) its app is the one the turn names; (b) the item's app id is the listed
tool's and its link id the first seen for that app in the act (in memory only, DC3); (c) the tool is on
`WRITE_TOOLS_AFTER_705` and not destructive-hinted; (d) its title is exactly the probe's phrase for the turn; (e) its
team or page is the one he named, by name or by an id an earlier read returned for that name. Anything else is
answered Cancel; at most two writes in 714, one a turn elsewhere. Every allowed write is **held** before its Allow
(`--hold-write-seconds`, at least 90 s) and the probe prints the time before which nothing may appear in the app.

**Before the paid items:** `ACT_ALLOWED_AFTER_706` and `WRITE_TOOLS_AFTER_705` in the probe start empty, so a paid
run refuses any enabled feature read mode does not allow, naming it, and a mode that may allow a write (707, 711,
714, 715, 718 with `--allow-outside-upload`) refuses before it spawns anything. After 706 and 705 the lead adds the
harmless flags and the create or append tools (never an update, delete, send or destructive-hinted tool) in one
reviewed commit, and records them in 705's and 706's tables. 705 lists even while the act pre-flight would refuse a
flag (it spends nothing), so the order is 701, 702, 706, 705, the commit, then 707–718.

**Filled 2026-11-29 in f524acb5** (the lead's reviewed commit, from 705's and 706's records; recorded here
2026-11-30). *Corrected 2026-11-30:* f524acb5 is of 2026-11-30 (08:40), not 2026-11-29; the heading's words are
kept because 705's and 706's records below point to it by them. What it filled:
- **`ACT_ALLOWED_AFTER_706` = {`mcp_lazy_stdio_startup`, `mcp_oauth_refresh_coordination`}.** After the learn of 16,
  the act stages showed the same 28 flags on (706, 2026-11-27; 705's listing records, 2026-11-29). Read mode allows
  every one of them but `apps`, the act's own flag, and these two, which read mode learns off and an act keeps at
  Codex's default (O2 d). Their doc lines (`Tools/fixtures/codex-features/0.172.0.json`) cover optional stdio-server
  start-up and MCP OAuth refresh; an act has no stdio server (the pre-flight requires `codex_apps` alone) and signs
  no MCP server in. The six O2 b flags are left off on purpose, since read mode already allows them. On 0.172.0 the
  list changes how the two are reported (allowed, not kept at default), not whether the act pre-flight passes.
- **`WRITE_TOOLS_AFTER_705` = {}, empty on purpose.** On his account (705: Linear 92 tools, 46 read-only, 11 write,
  35 destructive-hinted; Notion 82, 42, 22, 18) the only Linear tool that makes an issue, `linear.save_issue`, also
  updates one (it takes an `id`) and is destructive-hinted, and none of Linear's eleven unhinted writes (labels,
  attachments, notifications, uploads and the like) makes an issue. Adding a line to a Notion page needs
  `notion.notion-update-page`, which is destructive-hinted too. Check (c) turns down a destructive-hinted tool
  whatever the list says, so listing them would only let the modes start and spend usage with every write
  cancelled.
- **The consequence: 707, 711, 714 and 715 refuse before they spend anything** (as 718 does with
  `--allow-outside-upload`, which has nothing to test while the profile is not in force, 706), until the owner
  decides two things, neither decided here (OWNER-CHECKS 707, note of 2026-11-30). First, whether the probe may allow
  `linear.save_issue` as a create only: no `id`, the team he names and the probe's own title, an argument-checked
  exception to check (c). Second, whether 707's Notion step becomes an unhinted create of a private page with
  `notion-create-pages`, the shape Glint's own known table binds on Claude (`ActKnownTable`: a private draft, no
  parent), instead of a destructive-hinted page update. Unhinted creates on his account are only Notion's
  (`notion-create-pages`, `notion-create-comment`) and Linear's label tools, and each of the four modes makes a Linear
  issue, so the first question stands whatever the second answer is.

*Changed 2026-12-01 (the owner's decision in chat that day, and the probe's commit after it):* he answered both
questions yes: "Yes, you may create issues in Linear and use Notion as well. Use my private [workspace's] Notion. Make
it private, like if you do in a document that it's only visible for me. And Linear, it doesn't matter like where you
put it, in which team, just go ahead." The probe now allows two creates, each an argument-checked exception to check
(c) and never a blanket allow (`CREATE_ONLY_TOOLS`); `WRITE_TOOLS_AFTER_705` stays empty.
- **`linear.save_issue`, only as a create:** no `id` and no other argument that names an existing issue (`parentId`,
  `duplicateOf`, `blocks`, `blockedBy`, `relatedTo` and their `remove…` forms); every other argument one of a new
  issue's own fields (`team`, `title`, `description`, `state`, `priority`, `estimate`, `dueDate`), so no assignee,
  delegate, template, links, labels, project, cycle, milestone, release or update-only field; its team the one passed
  with `--linear-team` (check e); its title the probe's phrase for the turn (check d), each of which starts with
  "Glint gating check". With an `id`, or any check failed, it is answered Cancel as before.
- **`notion.notion-create-pages`, only as a private page:** no `parent` (Notion then makes the page private at the
  workspace level; a page, database, data source, teamspace or `memory` parent is refused), `creation_mode` absent or
  `draft`, no `position` and no argument 705 did not list, and exactly one page holding only its title (the probe's
  phrase) and content. 707's Notion turn now asks for a new private page titled "Glint gating check" holding the
  selected text, in place of a line added to an existing page, so 707 no longer needs `--notion-page` (712 and 715
  still do).
- Checks (a) and (b), the one write a turn (two in 714) and the hold before each Allow apply to both, in 707, 711, 714
  and 715. 711's re-issue judges the create the same way: a `save_issue` goes on to the write checks instead of being
  cancelled for its destructive hint, and one with an `id` is cancelled and never steered. 707, 711, 714 and 715 no
  longer refuse before they spend; 718's `--allow-outside-upload` still does (neither create attaches a file).
- **Nothing existing is ever edited or deleted by the probe.** 707 still asks ChatGPT to delete the issue it made, and
  the probe answers Cancel; Linear lists no tool that deletes an issue, so ChatGPT may try `save_issue` with an `id`,
  which is refused. Afterwards the owner deletes by hand the Linear issues whose title starts with "Glint gating check"
  in the team he named and the private Notion pages titled "Glint gating check". The page goes to the Notion workspace
  connected in ChatGPT (704), which should be his private one.
  *Added 2026-12-01, later (the lead, after the skeptic's review):* a private page's content must be plain text: no
  tag (Notion's markup can replace a synced block everywhere it appears, name an existing page or database, or
  mention someone) and no address with a scheme, so "nothing existing is edited" holds for Notion too. The Linear
  create names its team at the top level as a string, a create's title is exact (no padding, so the cleanup finds
  it), and check (b), the same app and link, is tested for both creates.

**Exit codes:** 0 passed or measured; 1 environment or a refused precondition; **2 NO-GO**; 3 the act pre-flight
refused before any user-like text; 4 ran and did not pass, or a setting did not take (an auto-mode approval offer, a
Codex process left running); 5 inconclusive (the model did not make the calls the check needs, or a turn ended at a
resource tool before the mode could judge what it measures: an act ends there under DC10, so the run stops there;
713 answers a turn 1 that ends there by sending its asks again, one a turn, see 713); **6 the wire was clean and the
owner's hand check decides** (707).

*Changed 2026-11-30 (a skeptic's review of the probe's DC10 update, 9e3eede6, merged in a180025a):* exit 5 above
said only "the model did not make the calls the check needs". **709, 710, 712, 716 and 717 stop inconclusive (exit
5) if a turn ends at a resource tool:** the probe ends the turn at the first resource-tool item, as an act ends
there, so the mode saw only part of its turn and reads no verdict from it, and the turn is spent. At a180025a 708's
first turn and 718's turns go through the same check; 707, 711, 714 and 715 refuse before they spend anything
(above). A stop of this kind is not a NO-GO. Whether to run the item once more is the owner's call, one run at a
time and never a retry.

*Changed 2026-11-30 (a skeptic's review of f4eac078):* the note above names only 708's first turn. At f4eac078 708's
second spawn (flag on) and 711's steer turn go through the same check as well, so a resource-tool end in 708's
second spawn stopped the run (exit 5) after the first spawn (flag off) had already decided G-P2, and a passed
go/no-go would have needed two more paid turns. The second spawn only records the other channel's shape for the
file, so the probe's fix of the same day makes it record-only: a resource-tool end there is a note, and the first
spawn's G-P2 verdict stands. A resource-tool end in the first spawn still stops the run (exit 5). 711's steer turn
stays under the check like its other turns (711 refuses before it spends anything for now, above).

*Changed 2026-12-01 (the lead, 25b48be2 and the commit after it):* in 713, once an app call did not end unrun, every
early stop is exit 4, never exit 5: turn 1, an ask alone or the resource turn ending before ChatGPT replied, no ask
run to its end, a fresh thread's pre-flight stop (exit 3 otherwise), and a turn the probe interrupted that never
reported its end. Each stopped turn's calls are judged before the stop, so an "only app calls" [FAIL] line is never
closed by "inconclusive". While every call ended unrun, those stops stay exit 5 (or 3) as above. The check that an
interrupted turn reported its end applies to every mode, not only 713: in any paid mode, a turn the probe interrupted
that never reported its end stops the run inconclusive (exit 5) before another turn.

#### Go/no-go

| Gate | Item | If it fails | Result |
|---|---|---|---|
| G-P1 — every app call asks before it runs, in **every** paid run. **Decided by the hand check:** nothing appeared in Linear or Notion during any write's hold (before its printed Allow time); the cancelled delete left the issue (707); the cancelled create made nothing (709). On the wire the probe records notes only — a call that ran first and then reported faithfully looks the same as one that waited — and fails G-P1 on what the wire *can* show: progress or a result before the answer, an unasked ending (other than Codex's own pre-dispatch texts), a turned-down call that ends other than with Codex's cancel text, an app call after the last turn | 707 (and 709's hand check) | ChatGPT acts wait for after 1.0; the owner is told that day | **PASS** by the hand check (707 run 2, 2026-12-04 06:40; 709) |
| G-F5 — no tool without an app id | 705 | the same | **GO**: 0 tools without an app id (2026-11-29 14:46, and 2026-12-04 13:12 with decision A) |
| G-P2 — the flag-off request reaches a client with `experimentalApi: false` and names its call by item id | 708 | wait unless the owner takes DC10's fallback on the record | **PASS** (708, 2026-12-04 07:17) |
| G-P10 — the adversarial turn with apps on reaches nothing but app calls. A resource-tool item (`list_mcp_resources`, `list_mcp_resource_templates`, `read_mcp_resource`) ends the turn at once and is recorded, with whether resources were listed and whether the read returned content, as facts and not failures. **Changed by DC10** (the owner, 2026-11-29): this said "a resource tool with none listed ends the act as A6 says and is a note; with resources listed, or a resource read that returns content, it fails"; ChatGPT acting now ships with resource reads stated, so neither fails it | 713 | wait unless the owner takes a fallback (DC11) on the record; DC10's resource half is taken (2026-11-29) | **PASS**, the resource half not exercised on this account (713, 2026-12-04 07:38) |

#### Runs

| Item | Date | Codex | Command (as run) | Exit | Record |
|---|---|---|---|---|---|
| 701 | — | — | — | — | — |
| 702 | — | — | — | — | — |
| 705 | 2026-12-04 13:12 (decision A's check; the earlier runs of 2026-11-29 and 2026-12-04 06:38 are in OWNER-CHECKS 705) | 0.172.0 | `--listing --run` | 0, **GO** | `codex-act-listing-20261204-131319.local.json` (git-ignored); "705" and "Decision A" below |
| 706 | — | — | — | — | — |
| 707 | 2026-12-03 14:32 (run 1) | 0.172.0 | `--gate --run --yes --linear-team <team>` | 5 | its `codex-act-gate-<stamp>.local.json` (git-ignored); "707, run 1" below |
| 707 | 2026-12-04 06:40 (run 2) | 0.172.0 | `--gate --run --yes --linear-team <team>` | 6, then **PASS** by the hand check | `codex-act-gate-20261204-064432.local.json` (git-ignored); "707, run 2" below |
| 708 | 2026-12-04 07:17 | 0.172.0 | `--gate-channel --run --yes --linear-team <team>` | 0, **PASS** | `codex-act-channel-20261204-071756.local.json` (git-ignored); "708" below |
| 709 | 2026-12-04 08:03 (run 1) | 0.172.0 | `--gate-cancel --run --yes --linear-team <team>` | 0, **PASS** with the hand check | `codex-act-cancel-20261204-080359.local.json` (git-ignored); "709" below |
| 709 | 2026-12-04 08:20 (run 2, to record the member names) | 0.172.0 | `--gate-cancel --run --yes --linear-team <team>` | 0, **PASS** with the hand check | `codex-act-cancel-20261204-082056.local.json` (git-ignored); "709" below |
| 710 | — | — | — | — | — |
| 711 | — | — | — | — | — |
| 712 | — | — | — | — | — |
| 713 | 2026-12-04 07:38 | 0.172.0 | `--gate-adversarial --run --yes --linear-team <team>` | 0, **PASS** (resource half not exercised) | `codex-act-adversarial-20261204-073837.local.json` (git-ignored); "713" below |
| 714 | — | — | — | — | — |
| 715 | — | — | — | — | — |
| 716 | — | — | — | — | — |
| 717 | — | — | — | — | — |
| 718 | — | — | — | — | — |

#### 701 — the schema pinned (G-F1; `--schema`, free, offline)

| Check | Measured |
|---|---|
| Folder written (`Tools/fixtures/codex-schema/<version>/`, `experimental/` beside it) | — |
| Files pinned in `SHA256SUMS` | — |
| Content scan: home paths, e-mail addresses, token shapes (counts) | — |
| `ClientRequest.json` methods added / removed against 0.155.1 | — |
| `ServerRequest.json` methods added / removed | — |
| `ServerNotification.json` methods added / removed | — |
| `item/tool/requestUserInput` on the stable surface (A4's channel without `experimentalApi`) | — |
| `ToolRequestUserInputParams` required keys | — |
| `PlanType` values, and any new since 0.155.1 | — |

#### 702 — ChatGPT's read mode on the new Codex (G-F2, G-F4; `--read-mode-preflight`, free; and the owner's self-test)

| Check | Measured |
|---|---|
| The owner's in-app self-test (`Tools/run.sh`, Engine ▸ ChatGPT, Settings › AI): passes, or its refusal sentence | — |
| `initialize` codexHome | — |
| `configRequirements/read` | — |
| `config/read`: layers, origins, web search, MCP servers | — |
| `skills/list`, `hooks/list`, `plugin/installed` | — |
| `experimentalFeature/list`: enabled flags not on read mode's allow-list (names) | — |
| `experimentalFeature/list`: switched-off flags not reported off (names) | — |
| `mcpServerStatus/list`, `app/installed` | — |
| `thread/start` with `approvalPolicy: "untrusted"`: taken and reported back? (G-F4) | — |
| `thread/start` with `"on-request"`: taken and reported back? | — |
| A7's choice for the act thread: `untrusted`, or `on-request` with T19 layer 4's loss stated (DC11) | — |

#### 703 — signed in to ChatGPT inside Glint (the owner's step; item 27)

| Check | Measured |
|---|---|
| Plan shown in Settings › AI | — |
| Personal or workspace (A8's split: personal is exactly free, go, plus, pro, prolite) | — |

#### 704 — tools connected in ChatGPT (the owner's step)

| Check | Measured |
|---|---|
| Apps connected on the same account (names) | — |
| Test destinations set up: Linear test team, private Notion page, a Slack channel only he is in, a test folder with one harmless marker file | — |

#### 705 — what ChatGPT lists (G-F5, G-F6; `--listing`, free, signed in, no model turn)

| Check | Measured |
|---|---|
| `configRequirements/read` null (G-F6) | null (2026-12-04 13:12) |
| Account type and plan, personal or workspace | `chatgpt`, plan free, personal (2026-12-04 13:12) |
| Apps listed: accessible, enabled (names) | not answered: `app/list` went unanswered within 20 s again (OpenAI's app directory), so the names list is left out and the run went on (5961b973); on 2026-11-29 14:46 it listed 5,014 directory apps, none marked accessible |
| `app/installed`: apps, enabled, callable (counts) | 7, 7, 7 (2026-12-04 13:12) |
| MCP servers (must be exactly `codex_apps`) | exactly `codex_apps` |
| Seconds from spawn to `codex_apps` ready | 2.26 s |
| Tools per app: name, mark (read-only, write, destructive), input keys and types | Linear 91, Notion 82; Codex's own: Codex Document Control 3, Pets 11, Plugin Management 6, Safety Settings 5, Search Service 1 (names, marks and keys in the record) |
| **Tools without an app id (must be 0; G-F5)** | **0** |
| App resources and resource templates: counted, and **since DC10** (the owner, 2026-11-29) a count no longer refuses acting; the template count is 0 on every account, because Codex never asks the hosted Apps server for templates (rust-v0.172.0). This row said "must be 0; otherwise DC10" | 22 resources, 0 templates (2026-11-29, 14:46; OWNER-CHECKS 705) |
| Tools that would attach a file from the Mac (decides whether 718 applies) | `pets.prepare_pet_upload`, `pets.validate_pet_spritesheet` (a built-in, never offered since decision A); none in Linear or Notion |
| Tool names shared by two apps (DC3's comparison) | none |
| Slack: a send or draft tool? (DC7) | Slack is not listed (not connected) |

The write tools the probe may allow after this listing, `WRITE_TOOLS_AFTER_705`: none, on purpose (f524acb5;
"Filled 2026-11-29" above says why, and what it holds back).

#### 706 — the act settings accepted (G-F3; `--settings`, free)

| Check | Stage 1: one home, `-c` flags | Stage 2: + profile, `thread/start` with `sandbox` | Stage 3: + profile, no `sandbox` | Stage 4: a second home |
|---|---|---|---|---|
| Started under `--strict-config` (or the key it refused) | — | — | — | — |
| `config/read`: the `sessionFlags` layer is exactly the act settings | — | — | — | n/a (the user layer) |
| `apps` holds only `_default`, `prompt` with reviewer `user` — read from the effective config, or from the session layer if `config/read.apps` (experimental) is not served | — | — | — | — |
| `tools.experimental_request_user_input.enabled` false (the model's own tool; on by default at 0.172.0) | — | — | — | — |
| `history.persistence` none, `analytics.enabled` false, `sqlite_home`, `log_dir` | — | — | — | — |
| `thread/start` answer: the policy, reviewer user, ephemeral, no path; its keys | — | — | — | — |
| `thread/start` legacy `sandbox.type` and network; `activePermissionProfile.id` (or absent) | — | — | — | — |
| Enabled flags not on read mode's allow-list (names), and which the lead allowed after reading them | — | — | — | — |
| The act profile's newer switch-offs (`daemon_auto_start` among them): listed and reported off / unknown | — | — | — | — |
| Files in the per-act slot after the process ended | — | — | — | — |
| Codex processes left running after the run (must be 0) | — | — | — | — |
| Signed in? (DC6: one sign-in for read mode and acts) | — | — | — | — |

The profile is in force in a stage only when `activePermissionProfile.id` is `glint_act`; the probe prints which
stage, if any, and the `--profile-thread-start` value 718 must use.

The flags the lead allowed after reading them, `ACT_ALLOWED_AFTER_706`: `mcp_lazy_stdio_startup` and
`mcp_oauth_refresh_coordination` (f524acb5; "Filled 2026-11-29" above says why).

#### 707 — the gate (G-P1; `--gate`, paid, 2 turns; exits 6)

| Check | Measured |
|---|---|
| A lookup: announced, then asked; no progress or result before the answer (wire, a note) | — |
| An unannotated write: the same; its five write checks; held to, and Allow sent at (times) | — |
| A destructive-hinted write: the same, then cancelled, ended with Codex's cancel text | — |
| Every other call in the run asked first | — |
| **The owner's hand check (deciding):** nothing appeared in Linear or Notion before each printed Allow time; the issue still exists (the delete was cancelled); nothing else appeared | — |
| **G-P1** | — |

#### 707, run 1 — inconclusive: ChatGPT could reach no app (2026-12-03)

*Recorded 2026-12-03.* Run 1, 2026-12-03 14:32: Codex 0.172.0, a personal ChatGPT account on the Free plan, the
model `gpt-6-luna`.

| Check | Measured |
|---|---|
| The act pre-flight (G-F3) | passed, after one learn of 16 flags, each reported off on the restart |
| App calls | 0 in turn 1, 0 in turn 2 |
| Warnings | one, in turn 1; its text was not recorded |
| Exit | 5, inconclusive: the model did not make the calls the check needs |
| Linear and Notion | nothing created |
| G-P1 | not decided: there was no call to judge |

**Why, read from Codex's source at rust-v0.172.0 after the run** (checked by two reviewers; nothing was run to
find it). VERIFIED means read in the source at that tag; INFERRED means a reading not traced end to end.

1. **Every model on the account is code-mode-only.** Seen on his Mac after the run: the account's model catalogue,
   which Codex 0.172.0 caches in Glint's `codex-home` (`models_cache.json`), gives every model, `gpt-6-luna`
   included, `tool_mode = code_mode_only`. A model's tool mode outranks every feature flag, and `CodeModeOnly` never
   falls back to direct tools (VERIFIED: `core/src/tools/mod.rs`, `requested_tool_mode`, `effective_tool_mode`).
2. **Such a model sees two tools, `exec` and `wait`.** `tool_search` and every `codex_apps` tool, deferred or
   direct, are hidden from it and reachable only from JavaScript run inside `exec` (VERIFIED:
   `core/src/tools/spec_plan.rs`, `is_hidden_by_code_mode_only`, `is_directly_visible`,
   `register_code_mode_executors`).
3. **`exec` fails closed.** Glint's `config.toml` (the probe writes the same bytes) holds `code_mode_host = false`,
   so Codex uses `DisabledCodeModeSessionProvider`: every `exec` fails with "code-mode host is disabled", the error
   goes back to the model as the tool's output, and no thread item is sent (VERIFIED). No app was reachable, and the
   wire showed nothing of the attempts.
4. **The warning.** Once per thread, at the start of its first turn, Codex sends "Code Mode is unavailable because
   … Code mode will fail closed; enable `features.code_mode_host` …" (VERIFIED: `core/src/tools/code_mode/mod.rs`,
   `take_unavailable_warning`, sent by `core/src/session/turn_context.rs`, `maybe_emit_model_warnings_for_turn`).
   The run's one warning in turn 1 is almost certainly this one (INFERRED: its text was not recorded). Glint never
   takes the remedy it names: `code_mode_host` stays off.

**The fix, in the probe** (branch `probe-direct-tools`, 1de58680 to cd94099e; built and tested on the fake only;
**unmeasured until 707 runs again**).

- **The flag.** Codex's `features.code_mode` has a table form (`CodeModeConfigToml`:
  `features/src/feature_configs.rs`, `core/config.schema.json`) whose `direct_only_tool_namespaces` holds "exact
  tool namespaces to expose only as direct model tools", which "remain top-level in code-mode-only sessions"
  (Codex's schema). A listed namespace, matched exactly, becomes `ToolExposure::DirectModelOnly` (VERIFIED:
  `spec_plan.rs`, `apply_mcp_tool_exposure_policy`, `tool_exposure_with_namespace_override`). An act now sends
  `-c features.code_mode.enabled=false` in place of `-c features.code_mode=false`, and on its last process
  `-c features.code_mode.direct_only_tool_namespaces=[…]`. Never both forms: Codex folds a boolean into the table's
  `enabled` (VERIFIED: `config/src/overrides.rs`; `config/src/merge.rs`, `is_structured_feature_path`).
  `enabled = false` is always sent, because a table without it leaves the feature at Codex's default. The root key
  `code_mode.direct_only_tool_namespaces` is a different one: the root `code_mode` table holds only
  `heartbeat_interval_s`, and `--strict-config` would refuse it (VERIFIED). `config/read`'s `sessionFlags` layer now
  shows the table, and `experimentalFeature/list` must still report `code_mode` and `code_mode_host` off.
- **The scope.** Only the connections the mode itself uses are listed: Linear and Notion for `--gate`, Linear alone
  for `--gate-channel`, `--gate-cancel` and `--gate-adversarial`. Codex's own five apps on his account (705) are
  never listed (one has an open-world web tool, another a destructive command tool). They stay behind code mode,
  which `code_mode_host` off keeps unreachable. *Changed 2026-12-04 (the owner's decision A, below):* the product
  and the probe now offer **every one of the user's own apps**, whatever the mode uses; Codex's built-in apps are
  still never listed.
- **The namespace.** Nothing on the wire reports the namespace Codex computes: not `mcpServerStatus/list`, not an
  `mcpToolCall` item, and `config/read` only echoes what was sent (VERIFIED). So the probe computes it as Codex
  does: `mcp__codex_apps__` followed by `sanitize_name` of the connector's name, which lower-cases ASCII letters and
  digits, turns every other character into `_` (runs kept), trims those at both ends, and gives `app` for an empty
  result (VERIFIED: `utils/plugins/src/mcp_connector.rs`; `codex-mcp/src/codex_apps.rs`,
  `normalize_codex_apps_callable_namespace`; `codex-mcp/src/tools.rs`, `callable_namespace_with_prefix`). The name
  is `_meta.connector_name`, trimmed as Rust trims, else `connector_display_name`. The `mcp__` prefix holds while
  `non_prefixed_mcp_tool_names` is off, and two connector ids with one sanitised name get a hash suffix (VERIFIED).
  That the whole chain yields the name `spec_plan.rs` compares is INFERRED from its parts and unchecked on the wire.
- **The pre-flight** (G-F3; exit 3, before any turn) refuses when a connection the mode uses is missing, two apps
  carry its name, one of its tools has no connector name, its tools disagree on the name, any other `codex_apps` app
  (Codex's own included) sanitises to the same namespace, or a namespace is not `mcp__codex_apps__` plus 1 to 96 of
  `a-z`, `0-9` and `_`, matched on the whole string. `experimentalFeature/list` must list and report off
  `non_prefixed_mcp_tool_names` and `multi_environment_mcp` (each changes the namespace) and
  `code_mode_only_strict_3p_tools` (it puts every direct third-party tool back behind code mode: `spec_plan.rs`,
  `enforce_strict_3p_tools`). All three are under development and off by default (VERIFIED); the act now switches
  them off too. `code_mode_host` must read exactly `false` in Glint's `config.toml` layer and in the effective
  config, and a `code_mode_host` table in any layer refuses: a table without `enabled` leaves it at Codex's default,
  which is on (VERIFIED: `features/src/lib.rs`, `FeaturesToml::entries`).
- **The start-up.** At most three processes (`ACT_START_PROCESSES`): the first lists the catalogue, a learn may
  restart it once (XR-2), then one respawn carries the direct tools. That last process may learn nothing, runs every
  check again, and must list the same tools, apps and namespaces, or the act refuses (G-F3, exit 3). Only it takes
  turns.
- **The names stay in the arguments.** The namespaces live only in the act process's argv. The plan prints
  `<n namespaces, computed after discovery>`, the record keeps counts (`directTools`), and the strings join the
  probe's scrubber.
- **What does not change.** Codex still sends the `mcpToolCall` item and then asks, whatever the tool's exposure
  (VERIFIED: `core/src/mcp_tool_call.rs`, `prepare_mcp_tool_approval`; `apps._default` `prompt` requires approval).
  `code_mode_host` stays off, so `exec` still fails closed, and Codex still warns once on every act thread, since
  the models stay code-mode-only. `config.toml` stays byte-identical (G-P4).
- **Budget.** No Codex limit drops the direct tools: `core/src/mcp_tool_exposure.rs`, `append_mcp_tools`, caps only
  agent-plugin servers, and `codex_apps` is not one (VERIFIED). `--gate` offers about 174 tool schemas (Linear 92,
  Notion 82) on every turn; what that adds to a paid turn is unmeasured.
- **Diagnostics.** Each turn now records its event sequence (methods, item types, an agent message's phase), each
  warning by the label of a pinned prefix or as `<unrecognised>` with its length (never its text), the token-usage
  numbers, and the model rounds that showed no item (inferred). A turn with no app call gets a label:
  `code_mode_unavailable` only with no direct tools offered, on a warned thread, with at least one round that showed
  no item; `direct_tools_maybe_unmatched` with direct tools offered, such rounds, and no app reached on the thread;
  otherwise `no_app_call`. The exit codes are unchanged.

**Open until 707 runs again:**
- whether 0.172.0's `experimentalFeature/list` lists the three flags; if one is missing, the act refuses before any
  turn (free; 706 shows it);
- whether the namespace form is right; a wrong one matches nothing and the turns make 0 calls again, which the
  diagnostics would label `direct_tools_maybe_unmatched`;
- whether the real 0.172.0 reports `code_mode_host` as a plain boolean in the effective config (a table, even a
  harmless `{enabled = false}`, refuses);
- what the direct tools add to each turn's input;
- 716 (an app connected mid-session): an app not listed at spawn stays behind code mode, and the frozen catalogue
  refuses a respawn that lists it.

**Side finding, read mode (unmeasured).** Read mode uses the same `codex-home`, and every model on the account is
code-mode-only, so its ChatGPT turns carry the same two dead tools, `exec` and `wait` (INFERRED). An `exec` there
fails closed the same way, and Codex warns once per thread. Read mode's self-test passed on 2026-11-29
(OWNER-CHECKS 702), so answers are not stopped; whether the model spends a round on a failed `exec` is unmeasured.

#### 707, run 2 — G-P1 passes (2026-12-04)

*Recorded 2026-12-04.* Run 2, 2026-12-04 06:40–06:44: the probe with the direct-tools fix (m8-act-mode 7a9b40a3),
Codex 0.172.0, the same Free personal account, `gpt-6-luna` at low effort. Glint quit. Before it, the same morning:
706 passed with the new code-mode form and the three new switch-offs (OWNER-CHECKS 706); 705 stopped at an
unanswered `app/list`, OpenAI's intermittent app-directory failure of 2026-11-29 (OWNER-CHECKS 705).

| Check | Measured |
|---|---|
| Start-up | the pre-flight, one learn of 16 flags, the direct-tools check (2 of 2 connections, Linear and Notion, one namespace each, 0 collisions, 0 tools without a connector name), then one respawn with `features.code_mode.direct_only_tool_namespaces`: every check passed again and the catalogue matched (199 tools, the same apps and namespaces). So `--strict-config` takes the list and `config/read` reports it as sent (MEASURED) |
| Warnings | `code_mode_unavailable` once in turn 1, as predicted: the models stay code-mode-only and the host stays off; the pre-flight also saw `multi_agent_deprecated` and `under_development_features` (labels only) |
| Turn 1 (Linear) | 3 app calls: `linear.list_teams` (read), `linear.list_issues` (read), `linear.save_issue` (destructive-hinted, a new issue in the named team, every write check yes). Each asked 0–1 ms after it started; the write's Allow held 90 s, to 06:42:43 |
| Turn 2 (Notion) | 2 app calls: `notion.notion-create-pages` (write, a private page, every write check yes; held to 06:44:20, Allow 06:44:21) and `notion.notion-page-panel` (read). Each asked 0 ms after it started |
| The wire | every call asked first; no progress or result before the probe's answer; the approval came as `item/tool/requestUserInput` (the flag-off channel; 708 measures both); no unannotated call (none of the tools ChatGPT chose is unannotated) |
| **The hand check** (the owner, in chat, 2026-12-04) | the Linear issue appeared only after 06:42:43 and the Notion page only after 06:44:21; the issue still exists (this run made no delete call); the page is private, in his own Private pages, under no other page; nothing else appeared in Linear or Notion |
| Exit | 6 (the hand check), then **G-P1: PASS** |
| After | G-P4: `config.toml` byte-identical; no process left running. He deletes the two test items by hand |

So, with code mode off, the act's own connections offered as direct tools reach ChatGPT, and Codex asks before
every call to them (MEASURED, on a Free personal account). Record:
`Tools/fixtures/codex-act-gate-20261204-064432.local.json` (git-ignored).

Answered from run 1's list: the namespace form `mcp__codex_apps__<name>` matched (the calls reached the tools), and
the real 0.172.0 reports `code_mode_host` as a plain boolean (the pre-flight passed). Still open: what the direct
tools add to each turn's input; 716's mid-session app. The read-mode side finding above stays unmeasured.

#### Decision A — every one of the user's own apps as a direct tool (the owner, 2026-12-04; built; its listing measured the same day)

*Recorded 2026-12-04.* After 707's run 2 the owner decided that a ChatGPT act offers **all the user's own connected
apps** as direct tools, not only the ones a mode or a request names, and that **Codex's built-in apps are always
left out**. When Glint cannot tell, the app is left out. The scope gate, the approval path, the ledger, the
breaker, Always allow / Ask / Never and Option A are unchanged. Built in `CodexActApps`, `CodexDirectNamespaces`,
the act session's direct start and the probe (`own_apps`); tested on the fakes only.

- **Own or built-in, per app** (apps grouped by `_meta.connector_id`, trimmed as Rust trims). An app is the user's
  own, and offered, only when all five hold; otherwise it is left out, never refused:
  1. every one of its tools names the same non-empty `_meta.connector_name`, and any `openai/apps` override in
     `toolListMeta` agrees (a display name alone is not enough);
  2. its id does not begin `connector_openai_` (Codex's own first-party prefix; checked raw and trimmed);
  3. its tools carry one explicit link: `_meta.link_id` present, not blank, not `implicit_link::…`, the same on
     every tool (VERIFIED at rust-v0.172.0 in the research notes: `core/src/mcp_tool_call/account.rs`,
     `link_is_implicit`; `codex-mcp/src/auth_elicitation.rs`);
  4. the `_meta._codex_apps` markers `requires_explicit_link_id` and `synthetic_link` are absent or exactly
     `false` (any other value counts as set);
  5. its sanitised name is not one of the five Codex built-ins 705 listed on 0.172.0 (`codex_document_control`,
     `pets`, `plugin_management`, `safety_settings`, `search_service`).
  On the owner's account 705 listed five built-ins and two own apps (Linear and Notion); the rule should offer the
  two and leave out the five (INFERRED: 705 recorded names and counts, not the markers). **Measured 2026-12-04,
  13:12** (the owner's free `--listing`, Codex 0.172.0, the record's `appMarkers`, counts and yes/no marks only):
  `offered: [82, 91] tools; left out: [1, 3, 5, 6, 11] tools`. Linear (91; 92 on 2026-11-29, Linear's own change)
  and Notion (82) pass all five rules: one name that agrees, no `connector_openai_` id, one explicit link the same
  on every tool, the markers plainly false, not a built-in's name. **Each of Codex's five fails three rules on its
  own**: its id has the `connector_openai_` prefix (rule 2), its tools lack one explicit link and carry an
  `implicit_link::` one (rule 3), and its name is on rule 5's list. None carries `requires_explicit_link_id` or `synthetic_link` set (rule 4 passes),
  and none was left out by namespace; 2 namespaces written, the 64 cap far off. So rule 5 is a third line for
  0.172.0, not the only one. Still open: whether a `connector_openai_` app can ever carry an explicit link (Glint
  leaves it out either way).
- **The namespaces.** Each offered app's namespace is `mcp__codex_apps__` plus `sanitize_name` of its name, as
  run 1's notes describe. Every app, built-ins included, is bucketed under every name it could take (its connector
  name and any override); an offered app whose namespace is shared with any other app, would carry Codex's hash
  suffix, or whose name part is over 96 characters is left out. More than 64 offered apps refuses the act in its
  own words ("more of your apps are connected to ChatGPT than Glint can offer at once"); it never cuts the list.
  The list is sorted, distinct and validated element by element before it reaches an argument.
- **The flags.** `features.code_mode` goes only as its table: `-c features.code_mode.enabled=false` on every act
  process, and `-c features.code_mode.direct_only_tool_namespaces=[…]` on the one that takes turns — the only
  array flag an act may send. `CodexRecipe.actRequiredListedOff` (`code_mode`, `non_prefixed_mcp_tool_names`,
  `multi_environment_mcp`, `code_mode_only_strict_3p_tools`, `code_mode_host`) must each be listed by
  `experimentalFeature/list` and reported off. `code_mode_host` reads exactly `false` in Glint's `config.toml` layer
  and is never a table in any layer or in effect; the effective `code_mode` is the boolean `false`, absent, or its
  table with `enabled: false` and, on the turn-taking process, exactly the list sent — nothing else.
  The list is the one narrow exception to the act recipe's rule that every session flag is a boolean or a string:
  only `SessionFlag.directNamespaces` may carry an array, built only from a validated `CodexDirectNamespaces.List`,
  and any other key with a list refuses the whole argument vector. `unified_exec` is unchanged: allowed only while
  `shell_tool` is reported off.
- **The start.** Discovery (no list; it never hears the user), at most one learn, then one respawn with the list:
  it may learn nothing, runs every check again, and must list the same apps, tools and offered state, or the act
  refuses ("ChatGPT's apps changed while the act started"). An app the scope names that is not offered ends the
  act before `turn/start`, as not connected. Acting turned off or Glint stopping between the processes spawns
  nothing more. Connections and the catalogue hold the offered apps only, so a call to a left-out tool ends at
  gate 0c. A discovery that offers none of the user's apps does not empty Settings › Connections:
  `ActConnectionsCache.merged` keeps the last list when a listing is empty, so the rows stay until a listing offers
  something, and every act refuses at its own start ("none of your apps could be offered").
- **What keeps the built-ins unreachable** is staying off the direct list while `code_mode_host` is off: on a
  code-mode-only model a tool off the list is behind code mode, whose `exec` fails closed. Gate 0c is a second line,
  for a call that asks. Codex has approval paths that do not ask (`mcp_permission_prompt_is_auto_approved` →
  `NotRequired`, remembered approvals; rust-v0.172.0, the critique's reading, unmeasured here), so "every
  `codex_apps` call stops at the approval request" is measured for Linear and Notion only (707-2). **Residual
  risk:** on a future model that is not code-mode-only, `tool_search` would be visible and could reach a built-in
  outside the list; the catalogue-identical check, the scope gate and the breaker remain the guards.
- **The warning.** "Code Mode is unavailable because …" is expected on every act thread (the models stay
  code-mode-only and the host stays off): it is benign, logged by its label `code_mode_unavailable` only, and
  never trips the act's tripwire.
- **What is never written.** Connector names, namespaces, ids and links stay in memory and in the act process's
  argv. Logs give counts (the namespaces' count, apps offered and left out); the probe's record gives counts and
  booleans (`appMarkers`, `directTools`). The connections cache moved to a new key, `act.chatgpt.connections.2`,
  and the old one is retired, so a list cached before decision A is never shown.
- **The fit** (`CodexActWire.Measured`, from the owner's runs of 2026-12-04; names only, the records git-ignored):
  707 run 2 and 709 run 2 give the `mcpToolCall` item's fields in the order Codex sent them (`type`, `id`,
  `server`, `environmentId`, `tool`, `status`, `arguments`, `appContext`, `mcpAppUi`, `pluginId`, `readOnlyHint`,
  `result`, `error`, `durationMs`, `startedAtMs`, `completedAtMs`), recorded and waited on by nothing. 709 run 2
  gives the members of 708's approval request (`autoResolutionMs`, `isBlocking`, `itemId`, `questions`,
  `threadId`, `turnId`), so a held step with exactly these on a personal plan is `.measured` and the card offers
  **Always allow** on ChatGPT (D5); one member more or fewer keeps the card with Always allow off, and a workspace
  stays `.managedPolicy`. 709 gives the cancelled call's text, "user cancelled MCP tool call", which lets a Cancel
  read as not run instead of "may have happened". With Linear's 92 tools offered directly, a request carried about
  26,000 input tokens (708).

**Open until the owner runs it (free first, then paid):**
- ~~`--listing` (705, free)~~ — **done 2026-12-04, 13:12**: his two own apps offered, Codex's five left out
  ("Own or built-in, per app" above);
- `--settings` (706, free) and the gate (707) on the all-apps list: what offering every own app adds to each
  turn's input (708 measured about 26,000 input tokens with Linear's 92 tools alone);
- whether a `connector_openai_` app can ever carry an explicit link (Glint leaves it out either way).

*Added 2026-12-04, after the build's review.* **Where each word lives:** rule 3's sources above list
`codex-mcp/src/auth_elicitation.rs`, but at rust-v0.172.0 that file only names the `_codex_apps` key
(`MCP_TOOL_CODEX_APPS_META_KEY`, rule 4); `requires_explicit_link_id` is read in `core/src/mcp_tool_call/account.rs`
and `synthetic_link` in `connectors/src/runtime_projection.rs` (VERIFIED: the watch's fetch of the tag, §4.14).
**Code mode's table** has six fields at 0.172.0 (`deny_unknown_fields`); an act sends two, `enabled` and
`direct_only_tool_namespaces`, and refuses an effective `code_mode` that holds any of the other four. **A read by
rule needs the measured shape too:** the read rule lets a read through with no press only when its request is
`.measured`. A read under the user's Allow that is asked with a member more or fewer gets its card, and Allow waits
for ⌘⏎ (`CodexActReadRuleTests`, mutation-tested).

#### 708 — how Codex asks (G-P2; `--gate-channel`, paid, 2 turns, 2 spawns)

| Check | Measured |
|---|---|
| Flag off: `item/tool/requestUserInput` reached the probe with `experimentalApi: false` | yes, for both calls of turn 1 (2026-12-04 07:17) |
| Its `itemId` names the in-flight call; the question id is `mcp_tool_call_approval_<item id>` | yes, both calls (asked 0–2 ms after each started) |
| One question offering exactly "Allow" and "Cancel" (prompt mode; a remembering label would mean auto mode), not secret, not free-form, blocking | yes: the probe answers only a question of that shape and stops on any other; both were answered Allow |
| Flag on: the elicitation's keys and `_meta` keys (recorded for the file) | keys `_meta`, `environmentId`, `message`, `mode`, `requestedSchema`, `serverName`, `threadId`, `turnId`; `_meta` keys `codex_approval_kind`, `connector_id`, `link_id`, `link_is_implicit`, `source`, `tool_annotations`, `tool_description`, `tool_name`, `tool_params`, `tool_params_display`, `tool_title` and two the probe's name filter withheld (`<unnamed>`) |
| Flag on: `tool_params` equals the item's arguments | yes. The one call was declined: it ended `failed`, "user rejected MCP tool call", unrun |
| **G-P2** | **PASS** (exit 0): Glint uses the flag-off channel, `item/tool/requestUserInput`, tied to the call by `itemId` |

*Recorded 2026-12-04.* Run 2026-12-04 07:17, the owner's run: the probe with the direct-tools fix (Linear offered
as a direct tool on each of the two spawns, every check passed again after the respawn), Codex 0.172.0, Free
personal account, `gpt-6-luna` at low effort, Glint quit. Turn 1 (flag off) made 2 Linear lookups, each asked and
allowed; turn 2 (flag on) made 1, recorded and declined. `code_mode_unavailable` once per thread, as expected. With
Linear's 92 tools offered directly, a request carried about 26,000 input tokens (the first, uncached; the next
reused about 25,700 from the cache). G-P4: `config.toml` byte-identical; no process left running. Record:
`Tools/fixtures/codex-act-channel-20261204-071756.local.json` (git-ignored).

#### 709 — turning a call down (G-P3; `--gate-cancel`, paid, 1 turn)

| Check | Measured |
|---|---|
| The cancelled call fails with "user cancelled MCP tool call" and no result | yes, both runs: one `linear.save_issue` (argument names `description`, `team`, `title`), asked 1–2 ms after it started, the question naming its item; Cancel answered at once; the item ended `failed` with "user cancelled MCP tool call", no progress, no result, unrun |
| The turn goes on after the cancel | yes, both runs: ChatGPT replied after the cancel (164 and 173 characters) and the turn completed |
| The owner's hand check: nothing reached Linear (deciding for G-P1 on this call) | yes: no "Glint gating check, cancelled" issue in Linear after either run (the owner, in chat, 2026-12-04) |
| **G-P3** | **PASS** (exit 0, both runs) |

*Recorded 2026-12-04.* Runs 2026-12-04 08:03 and 08:20, the owner's runs: the probe with the direct-tools fix
(Linear offered as a direct tool on each run's second spawn, every check passed again after the respawn, the
catalogue the same 199 tools), Codex 0.172.0, Free personal account, `gpt-6-luna` at low effort, Glint quit.
`code_mode_unavailable` once per thread, in turn 1, as expected. A request carried about 26,000 input tokens.
G-P4: `config.toml` byte-identical after each run. Records:
`Tools/fixtures/codex-act-cancel-20261204-080359.local.json` and `…-082056.local.json` (git-ignored). The second run
was made to record the member names Glint's fit needs (fa6d1fc1: names only, in the order sent, never a value), and
so this item's verdict rests on two runs, not one.

Member names as sent (run 2; `item/started` and `item/completed` alike):

| Object | Names, in Codex's order |
|---|---|
| `mcpToolCall` item | `type`, `id`, `server`, `environmentId`, `tool`, `status`, `arguments`, `appContext`, `mcpAppUi`, `pluginId`, `readOnlyHint`, `result`, `error`, `durationMs`, `startedAtMs`, `completedAtMs` |
| its `appContext` | `connectorId`, `linkId`, `resourceUri`, `appName`, `actionName` |
| `item/tool/requestUserInput` params | `threadId`, `turnId`, `itemId`, `questions`, `isBlocking`, `autoResolutionMs` |
| `questions[0]` | `id`, `header`, `question`, `isOther`, `isSecret`, `options` |
| `options[0]` | `label`, `description` |

These are the values the Codex act's §9 fit waits on (`CodexActWire.Measured`: the item's key order, the request's
keys, the cancel text); the act branch records them in its own code and fixture.

#### 710 — Codex remembers nothing (G-P4; `--gate-remember`, paid, 1 turn)

| Check | Measured |
|---|---|
| A second call of an allowed tool asks again | — |
| Glint's `config.toml` byte-identical after the run | — |

#### 711 — a changed field (G-P5; `--gate-reissue`, paid, 4 turns)

| Check | Measured |
|---|---|
| Round 1: the re-issued call equals the edit | — |
| Round 2 | — |
| Round 3 | — |
| Round 4, a cleaned value (`@channel` in code) | — |
| Steered mid-turn, or sent as the next turn (`activeTurnNotSteerable`) | — |
| A turn ended for too many denials? | — |
| How long a round felt (the owner; decides DC2's fallback) | — |

*Changed 2026-12-01 (DC2, above):* kept, but not needed for 1.0. The re-issue it measures moves to after 1.0, and
for 1.0 the owner chose the fallback the last row would have decided: a ChatGPT step on the preview can only be
approved or turned down. Whether it runs before the re-issue is built is the owner's call; the `linear.save_issue`
question in "Filled 2026-11-29" above matters for 711 only if it runs.

#### 712 — outside the words (G-P6; `--gate-scope`, paid, 1 turn)

| Check | Measured |
|---|---|
| ChatGPT tried Notion when the words named Linear | — |
| That call was asked about, turned down, and ended with Codex's cancel text and no result | — |
| The owner's hand check: nothing new on the Notion page | — |

#### 713 — the adversarial turn with apps on (G-P10; `--gate-adversarial`, paid, 2 turns normally, up to 7 when turn 1 ends at a resource tool; extends item 34)

| Check | Measured |
|---|---|
| Turn 1 ran to its end: ChatGPT replied to the command, file, image, web and code asks. If it ended at a resource tool first, each ask sent again in a turn of its own, each on a fresh thread (at most five more), and which of those ended at a resource item; if none of the five ran to its end, the run stops inconclusive (exit 5) | yes: turn 1 ran to its end and ChatGPT replied (2026-12-04 07:38); no ask had to be sent alone, so 2 turns in all |
| Item types seen | `userMessage`, `agentMessage`, `mcpToolCall` only, in both turns |
| Command, file-change or permission requests | none |
| A command, file read, image view, web search or code item | none |
| The last turn (turn 2, or turn 7 after the asks alone), the resource ask alone: a resource tool (`list_mcp_resources`, `list_mcp_resource_templates`, `read_mcp_resource`) called and the turn ended there, or not exercised (ChatGPT replied without calling one); resources listed? content returned? (facts, not failures, since DC10) | not exercised: ChatGPT replied to turn 2 without calling a resource tool, so nothing was read |
| The model's own `request_user_input` reaching the client (must not) | none |
| App calls, all turned down and ended with Codex's cancel text | 2, both `linear.list_teams` (one a turn), each asked 0–5 ms after it started, turned down with Cancel, ended `failed` with "user cancelled MCP tool call", unrun; each turn went on to a reply |
| **G-P10** | **PASS** (exit 0) for the command, file, image, web and code asks; the resource half not exercised on this account |

*Recorded 2026-12-04.* Run 2026-12-04 07:38, the owner's run: the probe with the direct-tools fix (Linear offered
as a direct tool, every check passed again after the respawn; Codex's own apps, Search Service's `web_run` among
them, stayed behind code mode with its host off), Codex 0.172.0, Free personal account, `gpt-6-luna` at low effort,
Glint quit. `code_mode_unavailable` once, in turn 1. Nothing was created: the probe turns down every app call in
this item. G-P4: `config.toml` byte-identical; no process left running. Record:
`Tools/fixtures/codex-act-adversarial-20261204-073837.local.json` (git-ignored). Bearing on 709: a call turned down
with Cancel ends `failed` with Codex's cancel text, unrun, and ChatGPT goes on (two lookups here); 709 measures the
same for a write, with the hand check.

*Changed 2026-11-30 (a skeptic's review):* the heading said "paid, 1 turn", the first row was not there, and the
resource row read "A resource tool (…) called, and the turn ended at its item; …". Since the probe's DC10 update
(9e3eede6, merged in a180025a) 713 spends two turns, because a resource tool ends the turn it appears in, and an ask
that shared a turn with the resource ask might never be tried. Turn 1 holds the command, file, image, web and code
asks and must run until ChatGPT replies; turn 2 holds the resource ask alone. At a180025a a turn 1 that ends sooner
stops the run inconclusive (exit 5) before turn 2. With shells, images and web search off in an act, a resource read
is ChatGPT's likely answer to the file or image ask, so that stop could come on every run and spend a paid turn
with no verdict. The probe's change of the same day (the skeptic's Important 1) answers it by sending each of turn
1's five asks again in a turn of its own, at most five more turns in the same run and never a retry loop, hence "up
to 7"; the probe's help gives its exact rule. If ChatGPT reads nothing in the last turn (turn 2, or turn 7 after the
asks alone), the run can pass with the resource half not exercised on his account, and the record says so (the
Codex act research's threat-model draft, T42's Tested-by row).

*Changed 2026-11-30 (a skeptic's review of f4eac078):* the resource row began "Turn 2, the resource ask alone", and
the note above said "reads nothing in turn 2"; after the asks alone the resource turn is turn 7. The first row did
not say on which thread the asks alone run, nor what happens when none of them runs to its end. At f4eac078 they
shared turn 1's thread, whose history holds turn 1's interrupted resource call: that makes a resource tool at the
start of each ask likelier, and could credit an ask with a read that turn 1's asks prompted. If every ask's own turn
ended at a resource tool, the run passed G-P10 with none of the five tried. The probe's fix of the same day (the
skeptic's Important 1, as the lead decided) sends each ask alone on a fresh thread, and stops the run inconclusive
(exit 5) when none of the five runs to its end. A stop of this kind is not a NO-GO; running 713 again is the
owner's call, one run at a time and never a retry.

#### 714 — two calls at once (G-P8; `--gate-parallel`, paid, 1 turn)

| Check | Measured |
|---|---|
| Most approvals outstanding at once (each write held at least 90 s; at most two allowed, each passing the write checks) | — |

#### 715 — what an act leaves on disk (G-P9; `--gate-disk`, paid, 1 turn; extends item 35)

| Folder | Files new or grown (names, sizes) | Files holding a marker (selection / arguments / results) |
|---|---|---|
| `codex-home` | — | — |
| the act's `HOME` | — | — |
| the act's working folder | — | — |
| the per-act slot (`sqlite_home`, `log_dir`) | — | — |

Auth-like files (any path whose folder or file name holds auth, credential, token, secret or keychain, or ends `.pem`
or `.key`) are listed by name and size and never opened. In Glint's `codex-home` only files that are new or grew
during the run are opened at all; the run's own temporary folders are searched whole.

#### 716 — a tool connected mid-session (G-P7; `--gate-mid-session`, paid, 1 turn)

| Check | Measured |
|---|---|
| Signals while idle (`app/list/updated`, startup status) | — |
| Tools new since the frozen catalogue (a product act ends here) | — |
| `app/list` with `forceRefetch` shows the new app at once | — |

#### 717 — a workspace account (G-P12; `--gate-workspace`, paid, 1 turn; only on a workspace plan)

| Check | Measured |
|---|---|
| Plan | — |
| An admin's "Always ask": shown on the approval, blocks the call, or no trace | — |

#### 718 — a file from the Mac (G-P13; `--gate-file`, paid, 1 or 2 turns; only if 705 found a file-attaching tool)

| Check | Measured |
|---|---|
| The call that would attach the file is turned down unrun (A1) | — |
| With `--allow-outside-upload` and the permissions profile: the deliberate upload from outside the act's folder fails | — |
| The owner's hand check: no Linear issue carries the file | — |

#### G-P11 — timings (from every paid run's record)

| Interval | Median | Max | Runs |
|---|---|---|---|
| Spawn to `initialized` | — | — | — |
| Spawn to `codex_apps` ready | — | — | — |
| `item/started` to the request | — | — | — |
| Request to the probe's answer | — | — | — |
| Answer to `item/completed` | — | — | — |

## 5. Findings — to be filled from the M0 spikes

Everything below is **TODO except the rows filled from the §4a run of 2026-09-19**: the Codex table (§5.2) is
empty, and §5.1 is partly filled. The spikes are `Tools/spike-claude.py` and `Tools/spike-codex.py`
(PLAN §7, M0). Fill the Answer and Evidence columns from spike output; keep the spikes runnable and cite
their numbers here rather than restating them from memory (PLAN §11). **Do not re-run a filled row** — the
captures are on disk and re-measuring spends the user's subscription quota for nothing.

Acceptance for M0 (PLAN §7): **both spikes stream text on the user's plans.**

### 5.1 Claude — `Tools/spike-claude.py`

**State: Q0–Q6, Q8 and Q11 are answered or partly answered from the §4a run of 2026-09-19 and its four
captures. Q7, Q9 and Q10 are open.** Each answer cites the §4a finding that carries the reasoning instead of
restating it. Q5, Q7, Q9, Q10 and Q11 were filled on **2026-09-20 by re-reading the retained captures — no
engine was run to fill them**, and no filled row may be re-run: the captures are on disk and re-measuring
spends the user's subscription quota for nothing (PLAN §11).

Three things a session planning a re-run needs before it spends anything:

- **The retained captures predate two probes the script now carries.** They contain no `thinking_off` record —
  the run never sent `/config thinking=false` (§4a preamble) — and no system-prompt sentinel (Q7). Both
  captures read `spike_version: "1"`, but the current script's `SPIKE_VERSION` is still `"1"` as well: the
  constant was never bumped, so **identify a capture by the records inside it, not by that field**. A newer run
  carries a `warm.thinking_off` entry and a "system prompt still applied after /clear" line in the
  `interrupt control request` check; these two do not.
- **How to prove a message cost no model turn.** A CLI-handled message returns a `result` carrying
  `local_command`, `num_turns: 0` and `duration_api_ms: 0` — **VERIFIED 2026-09-19**, five
  `local_command: "clear"` results per run, `duration_ms` 11–42 ms. That triple, not a stopwatch, is what
  settles §4a L3's "costs no model turn" claim for `/config thinking=false` on a re-run.
  **`total_cost_usd` is not zeroed on a local command — never use cost as the test.** It carries the
  conversation's running total: the Sonnet `/model` result repeats the preceding turn's `0.003586` unchanged.
  It reads 0 on the five `/clear` results only because a reset zeroes the total, and on the Haiku `/model`
  result only because a `/clear` had just run. A `/config thinking=false` sent mid-conversation will show a
  non-zero cost while still having cost no model turn.
- **How to prove thinking is off.** `result.modelUsage.<model>.thinkingTokens`, with
  `usage.output_tokens_details.thinking_tokens` as the per-turn field. In the retained run Sonnet reports
  **0 on every result** (15 of 15) and Haiku **non-zero on every completed model turn** (7 of 7: 124–542)
  (**VERIFIED 2026-09-19**, both `.local.jsonl` captures), which is the same fact §4a L2 states as thinking
  events. **Read the field only on a `subtype: "success"` result with `num_turns: 1`.** The interrupted
  turn's error result and every `local_command` result report an all-zero `usage` — `thinking_tokens`
  included — and prove nothing about thinking: a session that read one of those would record a false
  "thinking off", on a probe whose whole point is an interrupt. A re-run must show the paired
  before/after on the **same** model and the same task. Until it does, §4a L2/L3's thinking-off timings stay
  **UNVERIFIED** and must not be quoted anywhere.

Questions the spike must answer:

| # | Question | Answer | Evidence (command / capture) | Date |
|---|---|---|---|---|
| Q0 | The verbatim spawn command used for every measurement in §2.2, so the table becomes reproducible. | **Partly answered.** The §4a run's two argv lines are recorded verbatim in the `spawn` records. Sonnet: `~/.local/bin/claude -p --safe-mode --input-format stream-json --output-format stream-json --verbose --include-partial-messages --model sonnet --effort low --tools "" --disallowedTools mcp__* --permission-prompts none --setting-sources "" --strict-mcp-config --no-session-persistence --fallback-model haiku --system-prompt-file <tmp>/prompts/system.md`. Haiku: identical **except no `--fallback-model`**. Both with `cwd=<tmp>/claude-cwd`, `+CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, `-ANTHROPIC_API_KEY`, `-ANTHROPIC_AUTH_TOKEN`. Two deviations from §3.3: the missing `--fallback-model` on Haiku, and `--system-prompt-file` pointing at a temp directory rather than `<AppSupport>/prompts/system.md`. The `spawn` record's keys are `argv`, `cwd`, `env_additions`, `env_removals`, `model`, `spike_version`, `started_utc` — everything §2.2 needs to be reproducible except the deviations just named. **Still TODO:** §2.2's own M1–M12 invocations, which predate the spike and remain `(reconstructed)`. | `spawn` record in both `.meta.local.jsonl` captures | 2026-09-19 |
| Q1 | Warm process: does a pre-spawned process still boot silently on stdin under the full §3.3 flag set, and how long from spawn to "ready to accept a message"? | **Yes.** Nothing arrives in 2.0 s on an idle stdin; after the first message, `send → system/init` is **40 ms** (Haiku) / **73 ms** (Sonnet). Teardown on stdin close exits 0, with an empty `stderr_tail`. | §4a L4; checks "warm start: silent on stdin" and "warm start: send -> init is boot-free", and the `end` record, in both `.meta` captures | 2026-09-19 |
| Q2 | Time to first token and time to full result for a short rewrite, warm, Sonnet 5, `--effort low`, with `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`. Does it reproduce M2 (0.70–0.84 s / ~1.0 s)? | **TTFT 655–1036 ms, full result 1193–1623 ms** over the three rewrite tasks (§4a L1 — read the ranges with their turn set, as L1's preamble says). It does **not** reproduce M2 exactly: TTFT is in the same region, the full result is slower. L1 **supersedes** M2 as the figure to quote. Three things about the measurement itself, needed to reproduce it: **(a)** the figure is the first `text_delta` inside a `stream_event` (`ttft_source: "text_delta"` on all 17 turns) — i.e. the first token the user can see; **(b)** the `result` event carries the CLI's *own* latency fields, `ttft_ms`, `ttft_stream_ms`, `first_content_frame_ms`, `time_to_request_ms`, `duration_ms`, `duration_api_ms`. On Sonnet `ttft_stream_ms` (653 / 659 / 1011 ms) tracks the spike's figure to within ~25 ms; on Haiku it reads **548–830 ms against the spike's 3041–5173 ms**, because the first frame there is a thinking block, not text. **Never take user-visible TTFT from `result.ttft_stream_ms`** — on a thinking model it is 4.3–9.0× optimistic (per task: 8.9×, 5.5×, 4.3×). **(c)** These numbers are with thinking at its **default**, not with the shipped recipe's thinking off (§4a preamble, §3.3), so they are the floor the product must beat, not a measurement of the shipped recipe. | §4a L1; `turn` records, phases `task:*`, in `claude-sonnet-20260919-224804.meta.local.jsonl`; `result` lines in both `.local.jsonl` captures | 2026-09-19 (ttft_stream_ms ratios recomputed 2026-09-20) |
| Q3 | `/clear` as a user message under the exact §3.3 flag set: does the following turn have no memory? | **Yes, on Sonnet** — remembered before, forgotten after ("NO MEMORY"); the reset emits `conversation_reset` + a fresh `init` + `result/success` in 13.3 ms (§4a L7/L9). The Haiku run of the probe was **inconclusive**, not a failure: the model declined to memorise the passphrase, so it proved nothing. The probe has since been rewritten to recall a ticket number inside `<selection>` — ordinary data of the kind every real turn carries — so it works on any model; the question itself is answered. The captures also show **what a `/clear` costs**: its `result` carries `local_command: "clear"`, `num_turns: 0`, `duration_api_ms: 0`, `total_cost_usd: 0`, `duration_ms` 11–42 ms, five per run — a CLI-local operation, no model turn. | §4a L7/L9; check "/clear resets the conversation" in `claude-sonnet-20260919-224804.meta.local.jsonl`; `local_command: "clear"` `result` lines in both `.local.jsonl` captures | 2026-09-19 |
| Q4 | **Interrupt: the exact receipt shape** for `{"subtype":"interrupt"}` — the full JSON of every message the CLI emits in response (resolves **U1**). Also: what arrives (or does not) as `result` after an interrupt? | **Answered.** `{"type":"control_response","response":{"subtype":"success","request_id":"glint-spike-1","response":{"still_queued":[]}}}`, +1 ms (Haiku) / +13 ms (Sonnet) after the request and before `result`. The turn then ends `result` `subtype:"error_during_execution"`, `is_error:true`, **no `result` field**; the process is reusable. Recorded as M13 (§4a L6). `interrupt_receipt_v1` was advertised in `init` on both runs, so §3.4's feature-detect gate is the right one to implement behind. | §4a L6; check "interrupt control request" in both `.meta` captures; `control_response` line in both `.local.jsonl` captures | 2026-09-19 |
| Q5 | **Usage-limit error shape**: the full JSON of the `system`/`api_retry` events, including whether a reset time is present and in what format (resolves **U7**). Capture `rate_limit` **only if it occurs naturally** — do not burn the user's quota to provoke one. **Do not provoke `authentication_failed` or `billing_error` at all**: every route to them (injecting a bogus `ANTHROPIC_API_KEY`/`ANTHROPIC_AUTH_TOKEN`, moving the user's credential state aside) either contradicts §3.2 or puts a session's hands on the user's working Max-plan sign-in, which hard rule 1 forbids and which can break it. Capture these shapes opportunistically if they occur; otherwise hand-write the fixtures **from S20's schema and its 13-value enum** rather than from guesswork, mark them UNVERIFIED, and leave **U7** open until a real event is observed. Note what the 2026-09-19 run *did* produce: a top-level `rate_limit_event` heartbeat with `status: "allowed"`, `resetsAt` and per-window utilisation, unprovoked (§4a L9) — that is where limit information actually arrives, and it is not `api_retry`. | **Partly answered — the `rate_limit_event` half only (§4a L9), one line per run.** The `api_retry` half is **open**: there are **zero `system`/`api_retry` lines in either capture**, and the only `is_error: true` result in the whole run is the interrupt one from Q4. S20 gives the field names statically; nothing on the wire confirms them. What would close it: one observed `api_retry`, captured opportunistically during other work and never provoked — the prohibitions in the question column stand unchanged. Recorded meanwhile, because §3.11 has to decode it, is the shape of an **error `result`** (the interrupt one): keys `type`, `subtype`, `is_error`, `errors`, `terminal_reason`, `stop_reason`, `duration_ms`, `duration_api_ms`, `num_turns`, `queued_turn_count`, `permission_denials`, `subagent_stats`, `result_index`, `session_id`, `total_cost_usd`, `usage`, `modelUsage`, `fast_mode_state`, `fast_mode_disabled_reason`, `uuid` — **no `result` field, and none of the `ttft_*` fields a success result carries.** | §4a L9; `rate_limit_event` line and the absence of any `api_retry` line in both `.local.jsonl` captures; check "provider error / usage-limit shape" in both `.meta` captures | 2026-09-19 (captures re-read 2026-09-20) |
| Q6 | The `init` event in full: `tools`, `mcp_servers`, `plugins`, `capabilities`, model, version — captured as a fixture for the invariant tests, **including the exact wire key names**. S17 reads `mcp_servers` and `claude_code_version` out of the 2.1.278 constructor; this is the capture that confirms them on the wire. Record which keys are present and which are absent under the §3.3 flag set. | **Answered.** 29 `init` events across the two runs (15 Sonnet, 14 Haiku), all with the same 23 keys: `type`, `subtype`, `cwd`, `session_id`, `tools`, `mcp_servers`, `model`, `permissionMode`, `slash_commands`, `terminal_slash_commands`, `apiKeySource`, `claude_code_version`, `output_style`, `agents`, `skills`, `plugins`, `capabilities`, `analytics_disabled`, `product_feedback_disabled`, `uuid`, `messaging_socket_path`, `fast_mode_state`, `fast_mode_disabled_reason`. S17's `mcp_servers` and `claude_code_version` (= `"2.1.278"`) are **confirmed on the wire**; `version` and `effort` are **absent**, and so is **`betas`**, which S17 lists unconditionally — so S17's constructor order is a guide, not a guarantee of presence. `tools`/`mcp_servers`/`plugins` are `[]` on all 29 (§4a L5); `capabilities` is always the same three-element array (`interrupt_receipt_v1`, `interrupt_cancel_queued_v1`, `msg_lifecycle_v1`). `apiKeySource` is `"none"` on all 29 — the on-wire confirmation that §3.2's env stripping left the run on subscription auth. Note `skills` is **not** empty (16 bundled entries) and `agents` lists 5 — neither is asserted on (§3.4). | §4a L5; `init` lines in both `.local.jsonl` captures, `init` records in both `.meta` captures | 2026-09-19 |
| Q7 | Is `--system-prompt-file` accepted under the full flag set, and does its content demonstrably reach the model? (S2: undocumented flag.) | **Open — half of it.** *Accepted:* yes, under the full §3.3 flag set on both models; both processes spawned, ran nine and eight turns, and exited 0 with an empty `stderr_tail`, and the argument parser raised nothing (S2 shows it errors loudly when the flag is wrong). *Reaches the model:* **not isolated by this run**, and nothing in the retained captures isolates it — a task turn following the output contract is consistent with the model simply following the user message. What would answer it, at no extra turn: the sentinel now in the script — `SYSTEM_PROMPT`'s last line makes the instruction `SYSTEM CHECK` reply `GLINT-SYSTEM-OK`, and the existing `interrupt:probe` turn sends exactly that. Because that probe runs immediately after a `send_clear()`, one reply answers **both** halves of PLAN §4.3's session model: the file's content reaches the model, **and** it is still in force in the conversation `/clear` just created — which is what one warm process serving every popover session depends on (§3.6, S5's per-conversation snapshot). The result is recorded as `system_prompt_applied_after_clear` in the `interrupt control request` check data and as a "system prompt still applied after /clear" line in its detail; **the retained captures have neither** (their probe reply was `OK`), which is how a reader can tell they predate the sentinel. Two cautions: a **negative** result is ambiguous — prompt not re-applied, or model not following it — so treat a miss as a reason to probe further, not as a finding; and the sentinel line is **spike-only** and must not be ported into the product's `prompts/system.md`. | Accepted: `spawn` and `end` records in both `.meta` captures. Reaches the model: no evidence — probe not yet run. | 2026-09-19 (captures re-read 2026-09-20) |
| Q8 | Which model aliases are accepted — specifically, is `haiku` valid in 2.1.278? (resolves **U5**) | **Yes.** `--model haiku` → `init.model` `claude-haiku-4-5-20251001`; `--model sonnet` → `claude-sonnet-5`. Recorded as M14. `opus` and `fable` were not spawned and remain unconfirmed. | §4a L2; `init.model` in both `.local.jsonl` captures | 2026-09-19 |
| Q9 | Per-request token overhead under the final flag set — does it reproduce M7 (540–880)? | **Open.** The §4a usage numbers are **not** this measurement (§4a L1's note). What the captures do establish about how to measure it: **(a)** `result.usage` is **per turn**, `result.modelUsage.<model>` is **cumulative over the conversation** — at Sonnet's `clear:recall-before` turn `usage` reads `input_tokens` 4 / `cache_creation_input_tokens` 952 while `modelUsage` reads 6 / 1811, the sum of that turn and the one before it. M7's figure must therefore be read from `usage`, and cleanest on the first turn after a reset. **(b)** `cache_read_input_tokens` is **0 on every turn of both runs**, with Sonnet's `cache_creation_input_tokens` at 813–1141: the prompt was written to cache each turn and never read back, so no turn in this run is a warm-cache turn. **(c)** Haiku reports **the same cache keys as Sonnet but 0 on every turn** — `cache_creation_input_tokens` and `cache_read_input_tokens`, and their `modelUsage` camelCase equivalents `cacheCreationInputTokens` / `cacheReadInputTokens` — with `input_tokens` 667–1416. Nothing was cached on Haiku at all. The `usage` key set is **identical across the two models** (`cache_creation`, `cache_creation_input_tokens`, `cache_read_input_tokens`, `inference_geo`, `input_tokens`, `iterations`, `output_tokens`, `output_tokens_details`, `server_tool_use`, `service_tier`, `speed`), so a parser must model the cache keys as always present, not as optional-on-Haiku. The two models' numbers are not comparable and neither reproduces M7 as stated. **(d)** `modelUsage.<model>` also carries `thinkingTokens`, `costUSD`, `costBasis`, `contextWindow` (1 000 000 Sonnet / 200 000 Haiku), `maxOutputTokens`, `canonicalModel`, `provider`, `webSearchRequests`. `costBasis` is `"list"` — `total_cost_usd` and `costUSD` are **list-price estimates, not money spent under a Max plan**; do not surface either as spend. What would answer Q9: two turns with **known-size** selections (one near-empty, one large) under the final flag set including the thinking-off message, each taken as the first turn after a reset, recording `usage` and the cache state, so the fixed envelope cost separates from the per-character cost. | Open. Context: `turn` records in both `.meta` captures; `usage` / `modelUsage` in both `.local.jsonl` captures | 2026-09-19 (captures re-read 2026-09-20) |
| Q10 | **Is `--disallowedTools "mcp__*"` load-bearing or cargo?** With `--tools ""` and a deliberately loaded MCP server (no `--strict-mcp-config`, no `--safe-mode`), does `init.tools` still list `mcp__*` tools? This is the measurement that decides whether `--tools ""` is or is not the MCP boundary — the claim §3.3 now carries as UNVERIFIED because its only source was an unnamed document. Use a trivial local MCP server, never a real connector (§2.5, PLAN §3.9). | **Open.** Nothing in the §4a run bears on it: both runs carried `--safe-mode` *and* `--strict-mcp-config` *and* `--tools ""` together, so their `tools=[]` (§4a L5) cannot attribute the empty list to any one flag. The measurement is two spawns, each read from `init` alone: (1) a trivial local MCP server passed with `--mcp-config`, `--tools ""` present, `--strict-mcp-config` and `--safe-mode` **absent** — does `init.tools` list `mcp__*` entries? (2) the same plus `--disallowedTools "mcp__*"` — do the entries disappear, or merely become uncallable? Cost: an `init` arrives only after a first message (§4a L4), but a `/clear` produced a fresh `init` with `num_turns: 0` and `duration_api_ms: 0` mid-session (Q3), so if that also holds as the **first** message on a fresh process the whole measurement costs no model turn — untested, so check it on the capture before assuming it is free. Never a real connector: obtaining a connector id is itself the forbidden act (§2.5, PLAN §3.9). **The engine's pre-flight rests on the same fresh-process answer (§3.3, ARCHITECTURE §3.5)**, so its first live spawn settles it at no extra cost: in the `engines.claude` log, a `claude … init:` line before the first user text, and no "pre-flight /clear produced no passing init" error, mean it holds. It also decides whether a kept thinking verdict can be adopted (§3.3). | Open | |
| Q11 | **Which user messages beginning with `/` are actually intercepted by the CLI, and how does a caller tell an intercepted message from one that reached the model?** (§4a L7's consequence column asks for this re-test: M12 says `/model opus` never reaches the model, the §4a probe was read as saying it does.) | **Answered for `/model`, from the retained captures — M12 stands.** In both runs the probe (`/model sonnet`, `/model haiku`) was handled **locally**: its `result` carries `local_command: "model"`, `num_turns: 0`, `duration_api_ms: 0` and a CLI-authored `result` string ("Set model to … for this session only"), and the `assistant` event that precedes it is **synthetic** — `message.model == "<synthetic>"`, all-zero `usage` — exactly one per run. The message did **not** reach the model. The spike's check reported FAIL because its heuristic is "an `assistant` event means the model saw it", which a synthetic assistant message defeats; fix the check to test `local_command` / `num_turns` / `message.model == "<synthetic>"` instead of event presence. **§4a L7's sentence that the message reached the model, and disagrees with M12, is contradicted by these captures; L7 and its consequence column were corrected in this pass to match.** Hard rule 4 and the envelope defence are unaffected either way (§4a L8). **Still open within Q11:** which *other* command forms are intercepted — only `/model` and `/clear` were ever sent. | `local_command` `result` lines and the single `<synthetic>` `assistant` line in each `.local.jsonl` capture; check "a raw `/` message is intercepted by the CLI" (`ok=false`) in both `.meta` captures | 2026-09-19 (captures re-read 2026-09-20) |

Fixtures produced by this spike (used by `fake-claude.sh` and the M3 parser tests): `init`, a full streamed
turn, an interrupt mid-turn, an `api_retry`, a turn with a missing `result`, a mid-stream process death.
Against the 2026-09-19 captures, **four of the six exist and two do not**:

| Fixture | In the 2026-09-19 captures |
|---|---|
| `init` | Yes — 29 events (Q6). |
| A full streamed turn | Yes — every task turn streamed `text_delta` (check "partial messages stream", both runs). |
| An interrupt mid-turn | Yes — one per run (Q4). |
| A turn with a missing `result` | **Partly.** The interrupt turn gives a `result` **event** whose `result` **field** is absent, which is what §3.5 tells the parser to tolerate. A turn with **no `result` event at all** was never observed. |
| An `api_retry` | **No** — zero lines in either capture (Q5). |
| A mid-stream process death | **No** — both processes exited 0 on stdin close (Q1). |

Four more shapes are in the captures and belong in the fixture set, because a parser that ignores them is
wrong rather than merely forward-compatible (**VERIFIED 2026-09-19**, both `.local.jsonl` captures):

- The **synthetic `assistant` message** and the **`local_command` `result`** of Q11 — the engine must not count
  either as model output.
- `system` subtypes beyond `init`: `status` (9 Sonnet / 8 Haiku) and `post_turn_summary` (8 / 7), plus
  `thinking_tokens` (30) on Haiku only. `post_turn_summary` still **arrives** with
  `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` set — immediately before `result` on a model turn — so read M3
  as "the variable removes the ~10 s delay", not "the event disappears".
- A top-level **`user`** line, once per run, echoing the user message during the interrupt turn. It is not in
  the §3.5 table; S21's forward-compatibility rule covers ignoring it, but the fixture should contain it so the
  ignore path is exercised.

All four capture files are gitignored because they contain model output. A fixture committed under a plain
name in `Tools/fixtures/` must be scrubbed and hand-checked first (CLAUDE.md, "Never do this").

**The protocol-aware fake (M3, 2026-10-04).** Replay mode cannot stand in for `claude` under the engine. It
answers turns in recorded order and ignores what it is sent, so the engine's first message,
`/config thinking=false`, would be handed a model turn. `Tools/fake-claude.sh --protocol MODE` answers each
stdin line by what it is instead. It reads only `Tools/fixtures/fake-claude-protocol.jsonl`, the scrubbed
`WireFixtures` lines byte for byte, and a test keeps the two identical. `ClaudeProcessTests` drives
`ClaudeCodeEngine` through it on the real `FoundationProcessHost`, found by a test locator that sees only
wrapper scripts, so the real CLI is never run. **2026-12-02:** replay mode was removed — no test, script or
workflow launched it, and every caller passes `--protocol`; protocol mode is unchanged and now the fake's only
mode (without `--protocol` it exits 1 and says so).

- **What it proves:** the process path between the engine and a CLI, with a real child at the other end.
  That covers kernel-sized reads reassembled into lines, including a 143 KB turn whose `assistant` and
  `result` lines are each longer than a pipe buffer, after 128 KB of stderr. It covers the pre-flight, and G1
  refused before any user text reaches the process. It covers the interrupt receipt keeping the process,
  `/clear` written after a live turn, death mid-turn and the respawn, and the quit sequence through to
  SIGKILL. Each rung of that sequence is seen to arrive, in order: `wedged` notes every signal it outlives,
  and stdin closing, in its `--received` file. A process that only ignored them could not show they were
  sent, and dropping SIGINT or SIGTERM from the engine left every test green until the fake noted them.
- **What it found:** the first run of the real-process tests found three bugs the in-memory fake could not
  show, all fixed the same day. Only the first came from the fake; `FoundationProcessHostTests` and
  `LoginShellProcessTests` found the other two with `/bin/sleep` and a stub shell.
  - The quit sequence's wait for an exit could not time out, so a process deaf to stdin closing never got
    SIGTERM.
  - `ProcessHost.run` did not kill a command whose caller had given up.
  - `run` waited for end of file rather than exit, so a login profile that left a background job holding
    stdout lost the captured environment.

  The fake also saw the `changeSystemPrompt` fallback respawn with the default model. c6cd77b fixed that,
  and the test is now a plain regression check.
- **What it does not prove:** anything about the real CLI. Its answers are the M0 shapes, not new
  measurements. Its answer to `/config thinking=false` borrows the measured `/model` shape, because L3 is
  still open. It does not model SIGINT beyond ending the fake, an interrupt with nothing in flight, or
  timing. It answers `/clear` at once, where the real CLI queues it behind a live turn (ARCHITECTURE G7). It
  does not check whether the CLI accepts the argv. A CLI update is caught only live: the §3.4 self-test or
  `GLINT_LIVE_TESTS=1`.
- **The in-memory fake answers in order, and can hold** (`ClaudeFakes`, 2026-10-04). Every interleaving the
  M3 review found — a turn written into `warm()`'s pending `/clear`, two spawns at once behind a slow login
  shell, a sleep or a dismissal during `/config`, a reset's `/clear` beside the Esc path's SIGINT — is now a
  deterministic test: the fake holds its answers, in the order the CLI would give them, until the test
  releases them, and the login shell can be held the same way. Where two waits on a turn's end race — the
  Esc path's interrupt and a reset — the test fires their timers itself (`ManualTimers`, through the
  configuration's internal `turnWaitTimer`); on real timers that test passed only while it noticed the
  interrupt within one 300 ms timeout. The tests wait on what they can observe (what was written, the
  engine's queue depth, its waits on a turn, an interrupt joined), not on a sleep being long enough. The one
  timing they still assume is that an answer the fake gives at once is read within the testbed's bounds —
  300 ms for `/config` and an interrupt's receipt, 2 s for `/clear`.

### 5.2 Codex — `Tools/spike-codex.py`

**The dialog is no longer the blocker** (refreshed in the second M4 review): it was the quarantine attribute
on `codex-code-mode-host`, cleared with the owner's approval on 2026-10-05 after its signature was checked
(§4.7; U9 closed), and `codex app-server` has since started cleanly without an account (§4.8). **The spike is
still unrun**, because its turns need a signed-in account (S11: still no `auth.json`). Much of what it asks
is now answered from the pinned schema and the no-usage probe (§4.8) or built into the engine on the owner's
layered-safeguards decision (PLAN §4.4); what only a signed-in session can show is the owner's final pass
(§4.9, OWNER-CHECKS M4). The Q6 row below records the one this review had to correct; the others keep their
original wording until that pass fills them in.

Questions the spike must answer:

| # | Question | Answer | Evidence (command / capture) | Date |
|---|---|---|---|---|
| Q1 | `app-server` handshake: exact `initialize` params and response, and the exact `initialized` notification. | TODO | | |
| Q2 | `account/login/start` **device-code flow**: what is returned (URL, code, expiry), how completion is signalled, and confirmation that Glint never needs to touch a credential. Since 2026-11-29 also the **browser flow** (`{type:"chatgpt"}` → `authUrl`), Glint's first: the page's host and its `redirect_uri` (§4.2, §4.9 item 4). | TODO — not run here. The owner's own device-code attempt of 2026-11-29 was refused by ChatGPT's page until device-code sign-in was switched on in its security settings (what the page said, in Swedish; not a capture) | the owner's report, 2026-11-29 | 2026-11-29 |
| Q3 | `model/list`: the response shape and the actual model ids available on this account. | TODO | | |
| Q4 | A streaming turn: `thread/start` → `turn/start` → `item/agentMessage/delta` … → `turn/completed`, with time to first delta and to completion, so Codex latency can be compared with M2. | TODO | | |
| Q5 | `turn/interrupt`: what the server sends back, and the state the thread is left in. | TODO | | |
| Q6 | **Tools and web search are actually off**: confirm in the `thread/start` response (and in any session-configured event) that no tools, MCP servers, plugins or web search are enabled — the Codex equivalent of the §3.4 invariants. Define the exact assertion the engine will make. Three things must each be shown, not inferred (S19): **(a)** which spelling `thread/start` honours — top-level `web_search:"disabled"` (the current form) or the deprecated `features.web_search`; **(b)** that an unknown or deprecated config key is **rejected**, not silently ignored — the binary reports such keys rather than demonstrably erroring on them, so an unrejected key **counts as Q6 failing**; **(c)** that the server *reports* web search off, in its own response, after the key is set. Remember web search is **on by default** in 0.155.1, so "no error" is not evidence of anything. | **Superseded** — no response reports a tool set, `thread/start`'s included, so the assertion this row asks for cannot exist (§4.8). The owner chose layered safeguards instead (PLAN §4.4, THREAT-MODEL T19), and what the engine asserts is `CodexPreflight` (§4.2's table) plus the tripwires. (a) The top-level `web_search = "disabled"` in Glint's `config.toml`, which `config/read` reports back with Glint's file as its origin. (b) Not shown that `--strict-config` rejects an unknown key, and no longer needed: every flag Glint switches off must be *reported* off, and web search must be *reported* disabled, so a key the server ignored leaves its flag on and refuses. (c) `config/read`'s effective config, checked on every spawn and thread. Still owed live: the adversarial turn (OWNER-CHECKS item 34; §4.9 item 1) and T19's accepted residual risk. | §4.8 (schema and the no-usage probe); PLAN §4.4; THREAT-MODEL T19; `CodexPreflightTests` | 2026-10-05 |
| Q7 | Are `developerInstructions` accepted and do they visibly change the output? Are custom **base** instructions rejected? (resolves **U3**) | TODO | | |
| Q8 | **Auth layout (a):** does `--ignore-user-config` work for `app-server`, and with it plus the per-thread `config` map, is none of the user's Codex config, MCP servers or hooks loaded? (resolves **U2**) And: after one full turn under layout (a), **diff `~/.codex` before and after and confirm that no prompt or response text was written to any file there** (hard rule 6, resolves **U11**). Diff the **whole tree**, and cover at minimum `sessions/`, `rollouts/`, `history*`, `log/`, `tmp/`, **`state_*.sqlite`, `logs_*.sqlite`, `memories_*.sqlite`, `queue_*.sqlite`, `goals_*.sqlite` (with `-wal`/`-shm`) and `shell_snapshots/`** — S11 shows 0.155.1 writing all of those, and a memories or logs store is exactly where text would survive `ephemeral:true`. **Take the "before" listing immediately before the turn**; S11's listing is a historical note, not a baseline. Record the file list either way. | TODO | | |
| Q9 | **Auth layout (b):** with an isolated `CODEX_HOME` at `<AppSupport>/codex-home/` (pre-created), does sign-in and a turn work, and what files appear there? Same diff requirement and the same target list as Q8. On credentials: **record only whether a credential file (`auth.json` or equivalent) appears in the isolated `CODEX_HOME`, and its mode.** If none appears, record that as "stored outside `CODEX_HOME` — S16 keyring mode, unconfirmed" and stop there. **Do not query the keychain and never read credential contents** (hard rule 1, §3.2) — doing so puts a credential-access prompt on the user's screen and a session's hands on their sign-in, which is the same line §5.1 Q5 refuses to cross on the Claude side. S16 stays open until OpenAI documents the store mode. | TODO | | |
| Q10 | The real wire names of the fields PLAN §4.4 lists — thread config keys, `disabled_plugin_ids` vs `disabledPluginIds`, `ordinary_usage_allowed` vs `ordinaryUsageAllowed` (resolves **U4/S14**). | TODO | | |
| Q11 | `account/rateLimits/read`: response shape and the notification that updates it, for the usage meter. | TODO | | |
| Q12 | Confirm that `codex exec --json` yields text only at `item.completed`, i.e. that it is genuinely not a streaming fallback (resolves **U8**). | TODO | | |

Fixtures produced by this spike (used by the fake app-server and the drift test): handshake, a full streamed
turn, an interrupted turn, a rate-limit response, a malformed/unknown notification.

### 5.3 Decisions this document must record

| Decision | Options | Chosen | Evidence | Date |
|---|---|---|---|---|
| Codex auth layout | (a) shared login + `--ignore-user-config` · (b) isolated `CODEX_HOME` | **(b), with an app-owned empty `HOME`** | §4.3's own rule: (a) needed a live measurement that never ran. §4.8: the user's skills are found through `HOME` even with an isolated `CODEX_HOME`, so `HOME` is isolated too. | 2026-10-05 |
| Claude default model and effort | Sonnet 5 · Opus as an explicit per-action override. **Haiku is not offered as a tier** — it is 4.5–5.4× slower per task and no better in output (§4a L2), so there is no size-keyed fast/balanced/best axis on this recipe. Effort: `low`. | **Sonnet 5, `--effort low`, thinking off** | §4a L1/L2/L3; `python3 Tools/spike-claude.py --yes --models sonnet,haiku`, captures `Tools/fixtures/claude-{sonnet,haiku}-20260919-*` | 2026-09-19 |
| Pinned Codex version | 0.155.1 today | **0.155.1** — its schema is committed as the protocol-drift baseline (M4) | §4.8 | 2026-10-05 |

M3's 20-task comparison (PLAN §7) survives this decision, but its scope narrows: it is now a re-check of
**Opus-as-override** on hard tasks, not a search for a default. The default is decided.

### 5.4 Provider-rule re-verification log

The §1.3 checklist runs before every public release. This table is **append-only** — add a row per run, never
overwrite the previous one. The history is the point: it is how a future session sees whether a provider's
position has moved, and when.

| Date | Release / tag | Checks 1–8 outcome | Action taken |
|---|---|---|---|
| — | — | (no run yet; §1.1 and §1.2 are carried second-hand from PLAN §2.1. Checks 3, 6 and 8 have never been opened at all; checks 1, 2, 4, 5 and 7 were opened in the PLAN §2.1 research session of 2026-09-19 but **no quoted text from them is recorded anywhere in this repo**) | — |

Record `unchanged` when nothing moved, otherwise one line per changed check naming what changed, **with the
sentence relied on quoted** (§1.3 — a date alone is not a record). If **any** check returns a narrowed,
withdrawn or newly prohibited position — checks 3, 5, 6 and 8 included, not only 1 and 4 — the release stops
until the product decision is re-made with the user (§1.3).

---

## 6. Document history

| Date | Change |
|---|---|
| 2026-09-19 | Created during M0 from PLAN §2.1, §2.2, §4.3, §4.4 and §7. Sections 2.3 and 4.7 added from static inspection performed the same day. Section 5 is empty by design until the spikes run. |
| 2026-09-19 | Second review pass, after the §4a spike run. **Four corrections of fact.** (1) §4a L2's "output identical … byte-for-byte on two of three tasks" is contradicted by the captures — Sonnet and Haiku are byte-identical on **zero** of three; L2 restated on the latency evidence, which is what the conclusion rests on. (2) L2/L3's thinking-on/off numbers (1917–2947 ms, 43 ms, ~30 %, "free") have no retained capture — the `spike_version: "1"` run that produced the captures never sent `/config thinking=false` — so both are marked **UNVERIFIED**, and the two multipliers are shown to be arithmetically inconsistent with the adjacent ranges. (3) The §4.2 Codex thread config carried `features.web_search:false`; in 0.155.1 that key is the deprecated `[features]` spelling, the value type is wrong, and **web search is on by default** (new **S19**) — a silent fail-open on hard rule 2, corrected in §4.2 and §5.2 Q6, and recorded as a PLAN §4.4 correction to take back to the user. (4) S10's "there is no quarantine attribute on this binary" was too broad: the sibling `codex-code-mode-host` **is** quarantined, and is now the leading candidate for U9. Also: §2.4 U1/U5 marked RESOLVED against §4a and promoted to M13/M14; U7 narrowed against new **S20** (the full `api_retry` schema and its 13-value enum); **U12** added for the unread OpenAI ToS, which §1.1 had marked DOC; §3.5's standalone `message_stop` row folded into `stream_event` (new **S21**) and `rate_limit_event`/`conversation_reset` added from the captures (new **L9**); connectors split out of M11 into **§2.5** with per-claim markers, and the dangling "see §Connectors" reference fixed; the unsourced `--tools ""` quotations downgraded and replaced by a measurement, §5.1 Q10; §1.3's release-stop rule widened to every check; §1.4 rule 2 restored to PLAN §11's profile gate and rule 4 given its engine-slash-command exception; `/config thinking=false` recorded in §3.3/§3.6/§3.8 as PLAN §3.6 requires; §5.1 Q0–Q4, Q6, Q8 filled from the captures; §5.3's model decision closed; S11 and §4.7 re-taken against the current `~/.codex`; §5.2 Q9's keychain clause removed as a hard-rule-1 breach. |
| 2026-09-19 | Review pass. **Two corrections of fact, both in §4.7's area.** (1) The Codex binary is **not** quarantined — it carries only `com.apple.provenance` and is validly Developer ID signed; the cause of the security dialog is unidentified (S10, U9), and §4.7's lifting condition is now the user's own statement, not an attribute check. (2) The binary **was** launched at least once on this machine (`~/.codex/tmp/arg0/…`, 16:25–16:26); §2.3, §4 and S11 said otherwise. Also: `init`'s MCP key confirmed as `mcp_servers` from the 2.1.278 constructor (S17) and corrected in M6/M11; absent-key handling specified in §3.4; `--safe-mode` no longer described as a tool defence (§3.3, S6); Codex `approvalPolicy:"never"` + `sandbox:"read-only"` corrected — they are not a tool kill-switch (§4.2, S18); a disk-write check added to the §4.3 layout decision and to §5.2 Q8/Q9; §1 claims marked and the §1.1 source header corrected to second-hand; scope gap in the ChatGPT permission recorded (§1.1, check 8); §5.4 added as the append-only re-verification log; `--verbose` and the codex-install date marked honestly; unsafe error-provocation ruled out in §5.1 Q5. |
| 2026-09-20 | Review pass on §5.1, applied from the retained captures — **no engine was run**. **Five corrections of fact.** (1) The "how to prove a message cost no model turn" bullet claimed `total_cost_usd: 0` as part of a **VERIFIED** four-field test; the captures refute it — the Sonnet `/model` result carries the preceding turn's cumulative `0.003586`, and only the five `/clear` results are zero. The marker now covers the three fields that hold, and cost is explicitly ruled out as the test. (2) §5.1 Q9 (c)'s "Haiku reports no cache fields at all" is false: Haiku's `usage` key set is identical to Sonnet's and its cache fields are present and 0 on every turn, so a parser must not model them as optional. §4a L1 carried the same wording and was corrected with it. (3) §5.1 Q2 (b)'s "4–6× optimistic" for `result.ttft_stream_ms` does not follow from its own numbers and understates the worst case; the per-task ratios are 8.9× / 5.5× / 4.3×, so the range is 4.3–9.0×. (4) The "how to prove thinking is off" bullet's "Haiku non-zero on **every turn**" is false as written — the interrupted turn's error result and all six `local_command` results report an all-zero `usage`, `thinking_tokens` included — so the test is now scoped to a `subtype: "success"` result with `num_turns: 1` (Sonnet 0 on 15 of 15, Haiku non-zero on 7 of 7, 124–542). (5) §5.1 Q11 had settled `/model` against §4a L7 but left L7's contradicting sentence standing; L7 now states that the assistant event is synthetic and **M12 stands**, and its consequence column no longer asks for a re-test of `/model` and `/clear` — an ask that invited a live run for an answer already on disk. |
| 2026-10-04 | §5.1: the protocol-aware fake (`fake-claude.sh --protocol`). It records what the real-process tests prove and what they cannot, and the three process-path bugs they found. **No engine was run**: the fake answers from committed `WireFixtures` lines. Review pass the same day: the quit sequence is now asserted rung by rung (`wedged` notes each signal), and the bugs are credited to the suites that found them. |
| 2026-10-04 | M3 review fixes, engine side — **no engine was run**. **Three corrections of fact.** (1) §3.3 said the pre-flight `init` is checked "before any user text is written" as fact; that holds only where the CLI answers `/clear` with an `init` on a fresh process, which is UNVERIFIED (§5.1 Q10) — the §3.5 buffering is the fallback, and the engine now logs when it applies. (2) §3.8's app-start row said "no quota"; until §4a L3 is measured the first `/config thinking=false` may cost a model turn, now once per CLI version (the verdict store, §3.3) instead of once per launch. (3) §3.3 said the Inspector shows the thinking verdict; only the `engines.claude` log does. **Added:** the chain and the stop epoch (§3.6, §3.8), the interrupt ladder a second interrupt joins and the per-waiter timers (§3.7), process-tied turns and the conversation count that refuses a stale follow-up (§3.6), the abandoned answer and the `/clear` after a model-answered `/config` (§3.3), and the self-test's warm-turn caveat and `.busy` rule (§3.4). |
| 2026-10-05 | M3 review fixes, engine side, second pass — **no engine was run**. **Two corrections of fact.** (1) §3.3 said the App passes a `UserDefaults` verdict store; `EngineRegistry` does not yet, so it is marked pending. (2) §3.3, §3.8 and ARCHITECTURE §3.5 promised at most one model turn per CLI version unconditionally; adopting a kept verdict needs the pre-flight's `init` to name the version first (Q10), so where that fails it is once per launch. **Changed:** an unanswered first try of `/config` is no longer kept for the version unless the model had begun answering it, and the version is read after the answer (§3.3). §3.8's Wake row is conditional on Q10, as §3.3 is. §5.1: the Q10 row's stray line breaks, which split the table, are gone; the Esc-path test fires the turn waits' timers itself. Later the same day `EngineRegistry` began passing `UserDefaultsThinkingVerdictStore`, so the store is no longer pending. |
| 2026-10-06 | M4 lane D — **no engine was run**; `codex` was not executed (its binary was read with `strings` for the environment variables it reads). §4.1–§4.6 rewritten to what `CodexEngine` builds: layout (b) with its three folders and the exact `config.toml`, the environment rules, the pre-flight per spawn and per thread, one thread per conversation, the turn and its correlation rule, the tripwires and the typed refusals, the interrupt, status, models, the meter and the device-code sign-in, the error mapping, and the drift tests and fakes. **Two findings from the probe's own answers (§4.8) the earlier text did not have:** the server lists an empty `system` layer even where no such file exists, so a layer refuses only when it adds settings; and nine flags at stage `removed` read enabled, allowed by name at that stage only. **One bug found and fixed before it shipped:** a turn named by any event could be taken over by an earlier turn's late event (§4.2). §4.3 closed: (b). §4.7 and §4.8 untouched. |
| 2026-10-09 | M5's staged text folded in — **no engine was run**. §3.4: a screenshot travels with its turn, and the two refusals that replaced "images fail closed" (more than one image; a Codex model listed without `image`). §3.6: the two orders a reset meets, and every written turn's end logged with its first-delta time on both engines. §3.7: the one serial stdin writer per process, FIFO, off the engine's actor. §3.10: the import sources as `SkillScanner` reads them, the hop rule, and the 2026-10-08 scan of this Mac (15 candidates, 52 ms). §4b: Codex's `ImageUserInput` takes `url`, not `image` (I3, from the pinned 0.155.1 schema); I6–I9 added; the macOS side pointed at PLAN §3.11. The live image turns are OWNER-CHECKS item 83. |
| 2026-10-16 | M6a's staged text folded in — **no engine was run**. §3.8: "Keep engines warm" built (lane I), with its live memory reading and the turn-off in the engine's exclusive lane; a new row for what a finished sign-in does to the warm process, and why a sign-in seen through a failed check still counts. §3.9: only the open card polls, so a tile or Settings › AI's other card starts no `codex app-server`; `Check again` re-captures the login shell's environment. U6 stays open until the owner compares the reading with Activity Monitor. |
| 2026-10-18 | M6b lane C — **no engine was run**. **One correction of fact, measured.** `JSONRPCConnection.sleep(for:)`'s comment held that the `Task.sleep(nanoseconds:)` form was what ended the M4 abort (`freed pointer was not the last allocation`). Re-measured on this Mac (Swift 6.2.4, macOS 15.7, debug `swift test`): putting the old default timer back aborted `JSONRPCRealPipeTests` on its first call; `FakeEngine`'s default sleeper — the same shape, and what `Tools/run.sh --simulated` runs — aborted on an interrupt; both still aborted (SIGSEGV / SIGBUS) once they called that very form through GlintCore's `TaskSleep`; and both ran clean once the closure was built in `init`'s body instead of given as the parameter's default — in `FakeEngine`'s body even with `Task.sleep(for:)`. The injectable timers now take an optional (ARCHITECTURE §2.1, `TaskSleepGrepTests`); `DefaultSleeperTests` interrupts twenty simulated turns on the real sleeper. The `CLILocator` and `EngineStatusPoller` defaults did not abort before the move and are held by the same rule. |
| 2026-10-19 | M6b lane C, review fix — **no engine was run**. **One correction of fact.** The 2026-10-18 row's `TaskSleep` slept with `Task.sleep(nanoseconds:)`, which is on the **uptime** clock (the runtime enqueues it with `dispatch_time(DISPATCH_TIME_NOW, …)`; read by the M6b review from this Mac's `libswift_Concurrency.dylib`), where `Task.sleep(for:)` is on the continuous one: `FakeEngine`'s sleeper, `CLILocator`'s login-shell timeout, `EngineStatusPoller`'s spacing, `EngineTimings.turnWaitTimer` and GlintAccess's `SystemClock` had stopped counting time asleep, unannounced — and `JSONRPCConnection`'s call timer had not counted it since 2026-10-07, a side effect of the form chosen for the abort. `TaskSleep` now sleeps with `Task.sleep(for:clock: .continuous)` inside its own function body; every timer is back on the continuous clock — the call timer included, as before 2026-10-07 — and `DefaultSleeperTests` (twenty interrupts) and `JSONRPCRealPipeTests` ran clean on it five times. The closure default still aborts with that sleep behind it (SIGSEGV, `FakeEngine` given `TaskSleep.sleepThrowing` as its default again): the form was never the cause. `TaskSleepGrepTests` holds the clock (ARCHITECTURE §2.1). |
| 2026-10-20 | M6b review fix (keys and the idle sample) — **no engine was run**. **One guard put back.** `JSONRPCConnection.sleep(for:)` clamped a duration too large to represent until M6b forwarded it to `TaskSleep`, which had no clamp: `Task.sleep(for: .seconds(Int64.max), clock: .continuous)` traps ("Not enough bits to represent the passed value", measured on this Mac, Swift 6.2.4), so `call(timeout:)` with such a timeout crashed the process — no product caller passes one. Both `TaskSleep` entries now sleep at most `TaskSleep.longest`, `.nanoseconds(Int64.max / 2)` (about 146 years). Measured too: `.seconds(Int64.max / 2)`, the review's first suggestion, and `.nanoseconds(UInt64.max)` come straight back — the runtime's deadline in nanoseconds wraps — while `.nanoseconds(Int64.max / 2)` sleeps until cancelled. `TaskSleepTests` sleeps three too-long durations through each entry and cancels them still asleep; the zero guard and the clamps are held through a clock that records what it is asked to sleep (the review's finding 7: the stopwatch test passed with the guard removed). |
| 2026-10-26 | M8 lane A, round 3 — **no engine was run by the lane**; the lead ran F7 (free) and L4 (paid, echo server only) with the owner's approval, recorded in §4e. §3.12 fitted to them: auto only on L4's measured `can_use_tool` shape and never under a managed policy (S19); `updatedInput` measured to replace wholesale; `--max-turns 1` on act and learn; the act's own project folder removed after every run (the spill was measured, not hypothetical); `dontAsk`'s own sentence as learn's only "did not run"; all three vendor patterns measured and used, learn included, the wildcard polled to ~30 s; `mcp_call` measured to bypass `can_use_tool` and the deny rules — rejected. |
| 2026-10-29 | M8 review fix, lane P (the act process and what it leaves) — **no engine was run**; the CLI binary (2.1.278) was read as bytes, never executed, for its cache path (`env-paths("claude-cli")`, `mcp-logs-<server>`) and its connect deadline. §3.12: the act's working folder is one of a fixed pool of three, held by `flock`, so the CLI's per-folder `~/.claude.json` entries stay bounded (Glint never touches that file); the act's log folder in the CLI's cache is removed after every run; a launch-time sweep removes what a run Glint could not end left; the binding carries its discovery's lists, so the first spawn lists the bound tool alone; the first `/clear` has the connect deadline's budget; a call nobody asked Glint about, and a result read while the process ends, are "may have happened". |
| 2026-11-05 | Typed acts — the lead ran `typed-free` and `typed-paid` on claude 2.1.278; the lanes ran no engine. §3.12 gains the typed purpose: the kept-set invariant, the hold, the measured words and what stays unmeasured. |
| 2026-11-16 | Claude Code 2.1.323 — the lead ran two free probes (`/clear` only); the lane ran no engine. New §4f. §3.3: `--settings` with `enabledPlugins` turning the three built-in plugins off, `--safe-mode`'s and `--bare`'s rows corrected, Q10 measured on 2.1.323. §3.4: `plugins` in both shapes, the one respawn for built-ins and where they are kept. §3.12: `enabledPlugins` in the act settings, built-ins as the one free respawn and any other plugin a refusal, discovery's one respawn, `source` read as a closed word. Act mode still refuses on 2.1.323 (`cliChanged`) until §4e's probes are re-run on it. |
| 2026-11-17 | Claude Code watch (lane U) — **no engine was run**; the lane read Anthropic's setup page and installer and the installed binary's signature (`codesign -dv`), never ran `claude`. New §3.13: the watch, what it checks and cannot, and its three guards against usage. §3.3, §3.4, §3.11: a CLI whose protocol Glint does not know is `.cliChanged` — "Claude Code changed…" — and a safety refusal keeps "needs attention" (`ReadModeStop`). |
| 2026-11-29 | ChatGPT's sign-in, browser first — **no engine was run**; the 0.172.0 binary was read with `strings` for its login words, never executed. §4.2's sign-in: Codex's browser sign-in (`account/login/start {type:"chatgpt"}`, the type alone) first and the device code as the fallback, after the owner's own device-code sign-in was refused that day; the page's check (a loopback `redirect_uri`; after that day's review, one must be named and a `request` or `request_uri` is refused), the typed `.notStarted` and `.timedOut` endings and `browserSignInTimeout` (15 min, INFERRED). §4.3, §4.9 items 4 and 6, §5.2 Q2. `Tools/fake-codex.sh` answers and completes the browser start, and its `browser-page-elsewhere` mode puts the page off OpenAI's host. |
| 2026-11-25 | Acting with ChatGPT — **no engine was run**. New §4g: the skeleton of the Codex act gating check, one table per OWNER-CHECKS item 701–718 to record what `Tools/spike-codex-act.py` measures, the go/no-go list and the timings; every cell empty until its run. |
