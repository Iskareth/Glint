# Contributing to Glint

Thank you for looking. Glint reads what people select in their other apps and writes answers back into
them, so a small change can reach someone's email. This file is how changes are made here: the
toolchain, the commands, the test suites that need a person, and the rules every change keeps.

**Security issues do not go here.** Report them privately, as [`SECURITY.md`](SECURITY.md) describes —
never in a public issue or pull request.

## Before you start

- **[`docs/PLAN.md`](docs/PLAN.md) is the source of truth** — what Glint is, how it is built and what
  was decided, with the evidence. Read it before proposing anything structural. It changes only with the
  maintainer's agreement, in a commit of its own that records the measurement or source behind the
  change; code that drifted from it is fixed, not written into it.
- The other documents answer narrower questions: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (the
  modules, the engine contract, the pipelines), [`docs/DESIGN.md`](docs/DESIGN.md) (every visual token
  and every string), [`docs/ENGINES.md`](docs/ENGINES.md) (the CLI invocations and the protocols),
  [`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md) and [`docs/APP-COMPAT.md`](docs/APP-COMPAT.md) (how
  each app behaves). [`CLAUDE.md`](CLAUDE.md) is the same material condensed for AI coding sessions,
  and binds them as this file binds you.
- **Open an issue first** for anything larger than a fix. The most useful issues are measurements: how
  an app behaves under Accessibility (measured as APP-COMPAT §7 describes), a change in a provider
  CLI, or a claim in the plan that looks wrong.
- **Glint is pre-1.0.** Until 1.0, issues and measurements are the most useful contributions; larger
  pull requests may wait until then.

## Toolchain

- **Xcode 26.3** (Swift 6.2 and the macOS 26.2 SDK), selected with `xcode-select` — the version the
  maintainer's Mac and CI use. Do not point `xcode-select` at a Command Line Tools-only toolchain: it
  ships Swift 6.1.
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.46 or later.** `project.yml` is the project;
  `Glint.xcodeproj` is generated and git-ignored. Run `xcodegen generate` after cloning and after adding
  or removing any file under `App/` or `Practice/`.
- Nothing else. Xcode resolves the few external packages at their pinned versions (ARCHITECTURE §10
  lists each). There is no formatter or linter: SwiftFormat and SwiftLint were never wired in, and
  their configs and CI's lint job were removed on 2026-12-02. The no-`!`/`try!`/`as!` rule below is
  held by a test, `PracticeGrepTests.theHelperKeepsTheShippingRulesWithTheApp`.

## Build and test

| Task | Command |
|---|---|
| Unit tests of one package | `swift test < /dev/null`, run inside `Packages/GlintCore`, `GlintEngines`, `GlintAccess` or `GlintUI` — **close stdin** as shown: with an inherited one it can stall |
| Build one package | `swift build` |
| Generate the Xcode project | `xcodegen generate` |
| Build the app | `xcodebuild build -scheme Glint -destination 'platform=macOS' -quiet` — it also builds and embeds `Glint Practice.app`, the practice email of onboarding's Try it |
| **Run the app** | `Tools/run.sh` — generates, builds, **quits the running Glint**, relaunches it and prints its pid and start time |
| Run it at no cost | `Tools/run.sh --simulated` — both AIs replay recorded answers, so UI work spends no subscription usage |
| Render the UI to PNGs | `(cd Packages/GlintUI && swift run GlintUIDemo --render "$(mktemp -d)" < /dev/null)` — `swift run` works only inside `Packages/GlintUI` |
| Re-render the app icon | `(cd Packages/GlintUI && swift run GlintUIDemo --render-app-icon ../../App/Assets.xcassets/AppIcon.appiconset < /dev/null)` after any change to the mark; commit what it writes, or `AppIconSpecTests` fails |
| Measure Glint's idle cost | `Tools/idle-sample.sh` — samples a running Glint with `top`; it never starts, stops or signals anything |

**Never launch Glint with a bare `open Glint.app`.** Glint is a menu-bar app, and `open` on one that is
already running only activates the old process and exits 0: you rebuild, see no change, and get no
error to explain it. `Tools/run.sh` quits it first.

A run before you open a pull request: `swift test < /dev/null` in all four packages, then
`xcodegen generate && xcodebuild build -scheme Glint -destination 'platform=macOS' -quiet`. A few
checks of private working files are skipped in this repository: it is exported from the maintainer's
working tree by `Tools/public-export.py`, which leaves those files out and sweeps the rest for personal
details and secrets. CI is not public yet; from 1.0 it will run the same steps on every push, on macOS 15
with Xcode 26.3, with signing off.

## Signing your own builds

macOS ties the Accessibility grant to the app's code signature. An ad-hoc signature changes on every
build, so macOS would forget the grant every time — which is why `project.yml` signs with an **Apple
Development** identity from the first build. It names the maintainer's team (`DEVELOPMENT_TEAM`, once
per target). To run your own builds, add your Apple ID (a free one will do) in Xcode › Settings ›
Accounts, put your own team ID in those lines of your local `project.yml` — so `Tools/run.sh` signs with
it too — and leave that change out of your commits. Signing with another team has not been tried in
this repository; if it does not work for you, say so in an issue. A build with signing off, as CI makes
one (`CODE_SIGNING_ALLOWED=NO`), is a compile check, not a build to run: macOS would forget its grant at
every rebuild. If the grant ever goes stale, `tccutil reset Accessibility com.iskareth.glint` clears it.

Release builds — Developer ID, notarization, the update feed — are the maintainer's, made on his own
machine from a private checklist. Pull requests never change signing or release settings.

## The opt-in test suites

Some tests need a person's Mac, a permission, or the screen. Each is gated by a variable and off in an
ordinary `swift test`:

| Gate | What it runs | How |
|---|---|---|
| `GLINT_AX_TESTS=1` | Accessibility tests against `GlintTestBed`, a small app with a text view, a text field, a secure field and a web view | `Tools/ax-tests.sh`. The grant belongs to the terminal or IDE that runs it. The bed takes focus while the tests run |
| `GLINT_KEY_PANEL_TESTS=1` | GlintUI's tests that make an off-screen panel key — which can take your typing | `Tools/key-panel-tests.sh`: it builds, then waits for two minutes with no keyboard or mouse input. Exit 3 means input arrived or the screen locked; run it again on an untouched Mac. CI runs these |
| `GLINT_CAPTURE_TESTS=1` | Two real screen captures over the test bed's window | `Tools/capture-tests.sh`. Needs the Screen & System Audio Recording grant for your terminal; the bed comes to the front. Never in CI |
| `GLINT_LIVE_TESTS=1` | Reserved for live engine smoke tests, which would spend real subscription usage. None exists yet: the live checks are a person's, by hand. CI keeps the gate empty | — |

**A gate that is asked for and cannot be honoured is a failure, not a skip.** With `GLINT_AX_TESTS`
unset, the AX tests are silent; with it set on a Mac with no grant, no window server or no test bed,
they fail with a sentence saying why. A suite that skips when asked to run becomes decoration nobody
notices is dead.

## The rules every change keeps

These are Glint's promises to its users, so they are not open to a code review's judgement. The plan
(§5, §11) and the threat model give the reasons.

- **No tools in an answer.** A read-mode request — an answer or a rewrite — never enables tools, MCP
  servers, plugins, web search or write access. Glint asserts on every `init` that `tools`,
  `mcp_servers` and `plugins` are empty and refuses to send otherwise; Codex's features are asserted
  off before every session. Never weaken or skip those checks, and never pass `--disable-slash-commands`
  (it breaks the `/clear` reset).
- **Act mode is the one exception, in a profile of its own.** It works only with the connections the
  user's words name; no call other than a lookup runs without ⌘⏎ or the user's Always allow for that
  tool, and no memory goes into an act turn (PLAN §3.9, THREAT-MODEL T20–T29 and T37–T39). ChatGPT's
  resource reads, which Codex runs without asking, are the stated exception: the act ends at once
  (PLAN §3.9).
- **The CLIs start isolated.** An empty, app-owned working folder, user configuration off, and
  `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` removed from the environment. Never let an engine
  inherit a working folder — this repository's included, which holds a `CLAUDE.md`.
- **No message leads with a slash.** A user message that begins with `/` is a CLI command the model
  never sees. The envelope always opens with a fixed instruction line, before any selection or prompt,
  and the PromptBuilder goldens cover `/clear` and `/model opus` typed and selected.
- **No credentials.** Glint never reads, stores or forwards a token, a keychain item or `auth.json`,
  and never automates a sign-in; sign-in state comes from `claude auth status` and Codex's
  `account/read` only.
- **No passive clipboard reads.** The passive read is Accessibility only and never touches the
  pasteboard. Menu Copy and ⌘C run only on an explicit invocation — the spark's click or the shortcut —
  after the secure-input, secure-field and excluded-app checks. The pasteboard is read only to snapshot
  it before a paste, to verify Glint's own write, and — on that explicit Copy — to take the selection,
  accepted only when the copy is seen to change it. What the user had on the clipboard is never sent.
- **Never auto-retry a paste**, and count an Accessibility write as done only when it reads back.
- **No content on disk.** No prompt, selection, answer or screenshot is written anywhere — no cache,
  no temporary file, no log — except a conversation the user explicitly pinned or a memory saved with ⏎
  on its card into the folder they chose. Both CLIs run with their session persistence off. Logging
  goes through `os.Logger` with every piece of content interpolated `.private`.
- **Results are inert.** Plain text in a text view: no Markdown links, no HTML, no code run, nothing
  applied without a key press.
- **No closure as a default argument for a timer, a sleeper or a fetcher.** That shape aborted debug
  builds when its sleep was cancelled; take an optional and build the real value in the initialiser's
  body (ARCHITECTURE §2.1, held by `TaskSleepGrepTests`).

## How code is written here

- Swift 6 language mode with complete strict concurrency; deployment target macOS 14. Paths for macOS
  26 go behind `#available`.
- **No force unwraps, no `try!`, no `as!` in product code.** Prefer `guard let … else { return }` with
  a logged reason.
- Every boundary with the operating system is a protocol — `AXClient`, `Pasteboard`, `EventPoster`,
  `Clock`, `ProcessHost` — so a test can fake it. Concrete implementations stay thin.
- **Rules live in a package, as tested values.** `App/` has no test target, so a rule written there is
  a rule nothing checks: put it in GlintCore, GlintAccess, GlintEngines or GlintUI as a value, and keep
  the app's side to running it, held by a test that reads the app's source if it must.
- GlintCore, GlintEngines and GlintAccess stay free of AppKit UI, so `swift test` covers them headless.
  All provider-specific code stays inside its engine.
- **Every new assertion is proven able to fail.** Write the test red first, then break the code it
  guards on purpose and watch it go red again, then put the code back. A test that passes for the wrong
  reason is the commonest bug this project has found.
- Anything read before an `await` may be stale after it. Reproduce an interleaving in a test before you
  fix one.

## Fixtures, captures and spikes

- **Never commit real content** — no real email, message, document, name, account email, session id or
  home path. Live captures are written `<name>.local.<ext>`, which `.gitignore` keeps out; only scrubbed,
  hand-checked fixtures get a plain name in `Tools/fixtures/`. Review the diff of every new fixture.
- The engine spikes (`Tools/spike-claude.py`, `Tools/spike-codex.py`) and any live engine run **spend
  the runner's real subscription usage**. Run them only on purpose, one at a time, never in a loop or a
  retry wrapper; `spike-claude.py --dry-run` and `--no-live` spend nothing. `Tools/fake-claude.sh` and
  `Tools/fake-codex.sh` stand in for the CLIs at no cost.

## Commits and pull requests

- Small commits, each green. The subject is imperative, under 72 characters, with a module prefix where
  one fits — `ui:`, `engines:`, `access:`, `core:`, `app:`, `tools:`, `docs:`. The body says why, not
  what.
- A commit made with an AI assistant ends with a `Co-Authored-By:` trailer naming the model.
- Update the docs your change touches in the same pull request: a measured number replaces an estimate,
  and is never invented.
- Pull requests are reviewed against the rules above and the plan. Contributions are accepted under the
  project's MIT licence ([`LICENSE`](LICENSE)).

## Proposing a dependency

Glint keeps its external packages to a minimum on purpose; ARCHITECTURE §10 lists each, with its pin,
the revision it resolved to and its licence. Before you add one, open an issue saying what it does
that the system frameworks cannot, its licence and its maintenance. Once agreed, and before any code
uses it, a dependency gets all four of these in the same pull request — CI fails without each:

- an **exact** pin: `exactVersion` in `project.yml`;
- a row in ARCHITECTURE §10's dependency table with that version, its SPDX licence expression and
  the 40-hex revision Xcode resolved it to (the generated project's `Package.resolved`), the only
  revision on the line that names its `owner/repo`. `Tools/sbom.sh`'s pin check, which CI runs before
  the tests, fails when that revision is missing or differs;
- its SPDX expression in `licence_of` in `Tools/sbom.sh`, which refuses a package it knows no licence
  for;
- its notice in Settings › About: a `ThirdPartyNotice` in GlintUI's `ThirdPartyNotices` carrying the
  licence's whole text at the pinned version, added to `ThirdPartyNotices.all`.
  `ThirdPartyNoticesTests` holds that list to `project.yml`, and its
  `everyNoticeNamesItsSPDXExpression` names every package, so it changes too.

Nothing is downloaded or installed outside that path, and a prebuilt binary is an exception the
maintainer decides on the record.
