<p align="center">
  <img src="docs/media/icon.png" width="96" height="96" alt="Glint's app icon: a silver ring with a bright four-pointed spark, on a black rounded square.">
</p>

<h1 align="center">Glint</h1>

<p align="center"><strong>Your AI, in every app.</strong></p>

<p align="center">
Bring your Claude or ChatGPT into every app on your Mac, wired into all your connected tools and ready
to act the moment you ask.
</p>

Glint is an open-source menu-bar app for macOS. Select text anywhere, or nothing at all, press
Control-Space (⌃Space) and type a prompt. Your own AI replies right where you are, or makes the change
in your connected tools once you approve it, and Return (⏎) puts a reply back into your text.

> **Status: in active development. 1.0 is not released yet, and there is no download.** Most of the
> app is built and merged; Act mode is being finished, and a whole-app security review and a final
> hands-on pass come before release ([roadmap](#status-and-roadmap)). Watch the repository's releases
> to hear when 1.0 ships, or [build it from source](#build-from-source) today.

Built by Isak Carlsson, a product manager, directing AI coding agents with a written plan, a threat
model and adversarial reviews: [how it was built](#how-it-was-built).

<p align="center">
  <img src="docs/media/hero.gif" width="960" alt="Animated illustration. In a team chat, a thread about CSV exports is selected and Glint's glass popover opens beside it. 'Make a dev ticket from this' is typed. Claude looks in the tracker and shows a preview card titled 'Create a ticket?' with the title 'Export the dashboard as CSV' and the buttons Cancel, Always allow and Approve. Always allow is clicked, and the new ticket PRD-142 appears in the tracker's list.">
</p>

<p align="center"><em>From Glint's upcoming website: an animation of the design, not a screen recording. A
chat thread becomes a dev ticket: Claude shows a preview, and the ticket lands in the tracker after
Always allow.</em></p>

<p align="center">
  <img src="docs/media/app-preview-card.png" width="380" alt="Glint's popover in dark mode. The user typed 'add this to linear as an issue'. Claude replies that the Reporting project in the Product team fits best and shows a card, 'Needs your OK: Create a Linear issue?', with a locked team field, an editable title and description, and Cancel, Always allow and Approve buttons.">
</p>

<p align="center"><em>The same step in the app itself: Act mode's preview, rendered from Glint's own
SwiftUI code with made-up data. Lookups run on their own; nothing changes in the tool until you press
Approve (⌘⏎) or choose Always allow.</em></p>

## Why it's different

- **Your own AI, no middleman.** Glint starts the official, unmodified command-line tool (CLI) of
  Claude Code or Codex on your Mac, signed in with the Claude or ChatGPT plan you already have. It
  never holds a password, a token or an API key, runs no server of its own and calls no paid API.
- **Where you already are.** It works in the apps you use (mail, team chat, notes, browsers) through
  macOS Accessibility. It opens at your selection and the app you are in stays in front, so there is
  nothing to copy across and no window to switch to.
- **It acts in your tools, and asks first.** Ask for a ticket, a doc page or a message, and the AI
  uses the connections on your account: Linear, Notion, Slack and others. Lookups run on their own;
  every change waits at a preview of exactly what goes where, unless you have set that tool to Always
  allow.
- **Private by design.** Prompts and replies are never written to disk unless you pin a conversation
  or save a memory. Screenshots are held in memory only. No telemetry, no account with this project.
- **Native and open.** A Swift app for macOS 14 and later, MIT-licensed, with two pinned
  dependencies: Sparkle for updates and KeyboardShortcuts for the hotkey.

## What it does

1. **Select text.** A small spark fades in at the end of the selection. It never takes focus from the
   app you are in, never dims the screen and never moves your cursor, and it is gone after three
   seconds unless you reach for it.
2. **Click the spark, or press ⌃Space.** A Spotlight-style glass field opens at the text. Type what
   you want: "make this friendlier", "what does this mean?", "make a Linear issue of this".
3. **The reply streams in.** Read it first: nothing is applied until you press a key.
4. **Press ⏎.** In a field you can edit, ⏎ replaces the selection; on text you cannot edit, it copies
   the reply. ⌘⏎ inserts it beside the selection instead, ⌘C copies it and esc closes. The field stays
   below the reply, so "shorter" or "more formal" refines it in the same conversation. Glint writes
   through the app itself (a paste, in most apps), so the app's own ⌘Z undoes it, and your clipboard
   is put back afterwards.

⌃Space also works with nothing selected, as Spotlight's ⌘Space does: with the caret in a text field
Glint drafts at the caret, and anywhere else it opens at the pointer and simply replies. macOS also uses
⌃Space to switch input sources, and VS Code, JetBrains IDEs and Xcode use it for code completion; setup
says so, and a double tap of a modifier or any other shortcut can open Glint instead.

### Act in your tools (being finished for 1.0)

Ask "make a Linear issue of this" or "add this to my Notion", and Claude works with the connections
already on your Claude account. It can look things up, pick the team or project that fits, and ask you
a short question in the popover when it needs one.

- **Lookups run on their own.** A lookup that would open a web address asks first, by default.
- **Every change stops at a preview**: what will be written, and where. You can edit it, and it runs
  only when you press ⌘⏎ or once you have set that tool to Always allow.
- **The limits are yours.** Settings › Connections sets each tool to Always allow, Ask or Never.
- **Acting with ChatGPT** comes in 1.0 as Experimental, off until you turn it on. Its preview is
  approve or turn down: you type a change to have ChatGPT redo a step.

### Screenshots as context

Press the capture button in the popover, or a shortcut you set for it, and draw a box over anything on
screen (a chart, an error dialog, a mixer panel) to ask about it. You see the image before it is sent
and can remove it. It is held in memory only, never written to disk, and Glint's own windows and
password managers are left out of it.

<p align="center">
  <img src="docs/media/screenshot-ask.gif" width="960" alt="Animated illustration. A growth dashboard is in front with nothing selected. Control-Space opens Glint's 'Ask anything' field. The camera button is clicked and a box is drawn around a chart of weekly sign-ups. The screenshot appears above the field, 'What does this mean?' is sent, and the reply says sign-ups fell about a fifth in week 34, almost all on mobile, starting the week a new sign-up form shipped.">
</p>

<p align="center"><em>From Glint's upcoming website: an animation of the design, not a screen recording.
With nothing selected, ⌃Space opens Glint, a box is drawn around a chart, and the AI explains the
screenshot.</em></p>

### Skills, memory and conversations

- **Your skills.** A skill is a Markdown file that says how you write and what you work on: the
  `SKILL.md` you may already keep in `~/.claude/skills` or `~/.agents/skills`. Import yours, or write
  one in Settings › Skills, and turn on as many as you like. They go with every prompt you send for a
  reply (not in Act mode), on either AI, in the order you set, and the first wins where two disagree.
  Glint uses only a skill's text, never the scripts its folder may hold. A skill may be up to 20,000
  characters, and the skills you turn on 30,000 together; Glint refuses more and never shortens one.
- **Memory.** Press ⌘S on a reply and the AI drafts a short note about it: a title, a few sentences,
  and `[[links]]` to the people, projects and topics in it. ⏎ on that card saves it as a Markdown note
  in a `Glint` folder inside a folder you choose, such as an Obsidian vault; nothing is saved without
  that ⏎. Later, a note goes along only when your text names one of its people or projects. It is a
  rule of words, not of meaning, so a memory icon in the field shows the note before anything is sent,
  and ⌫ in its list drops it. Memory is off until you choose a folder in Settings › Memory, where you
  can also forget a note.
- **Recent and pinned conversations.** Your last 20 conversations stay in memory, so a misclick never
  loses a reply, and a reply keeps streaming when you close the popover. Pin a conversation to keep it
  across days and continue it later.
- **Both AIs.** Pick one in the menu bar's Engine menu; when one reaches its usage limit, Glint offers
  the other for that prompt.

Which apps work is measured app by app, not assumed. The spark, Replace and Insert have been checked by
hand in Gmail in Chrome, Slack, Notes, TextEdit, Safari and the Claude app, and ⌘Z undid Glint's write
in Gmail, Slack, Notes and TextEdit. VS Code's editor offers no selection to read by default, so it
gets no spark there. The full matrix is in [`docs/APP-COMPAT.md`](docs/APP-COMPAT.md).

## How it works

<p align="center">
  <img src="docs/media/how-it-works.svg" width="800" alt="Diagram with two rows. Ask: you select text in any app and click the spark or press Control-Space. Glint reads the selection through macOS Accessibility, never the clipboard passively, and the official claude CLI or codex app-server replies on your own plan, with no tokens held by Glint. The reply streams into the popover as plain text, and Return writes it back into the app, where Command-Z undoes it. Act: your prompt and the selection go to your AI, which picks a tool from the connections on your account, such as Linear, Notion or Slack. Lookups run, and every write waits at a preview for Command-Return or Always allow before the change lands in the tool.">
</p>

<p align="center"><em>Replies are text only, with tools off, on your own Claude or ChatGPT plan. In Act
mode, every change waits at a preview until you approve it.</em></p>

Glint is one app target and four Swift packages: `GlintAccess` reads and writes text through macOS
Accessibility, `GlintEngines` runs the two CLIs as child processes, `GlintUI` draws the spark, the
popover and Settings, and `GlintCore` holds the models, the prompt builder and the rules they share.
The model itself is your provider's: Glint starts the official CLI on your Mac and streams its output.

- **The official CLIs, unmodified.** Glint starts the `claude` CLI in its stream-json mode, or
  `codex app-server`, writes the prompt to it and reads the reply as it streams. It never talks to a
  provider itself.
- **No tokens.** You sign in inside the provider's own tool or sign-in page. Glint never reads, stores
  or passes on a password, a token or a key, and it removes `ANTHROPIC_API_KEY` and
  `ANTHROPIC_AUTH_TOKEN` from what it hands the CLI, so Claude replies on your subscription only; a
  Codex signed in with an API key is refused for the same reason. ChatGPT runs with a Codex home of its
  own inside Glint's folder, so your own Codex setup is neither used nor changed.
- **No tools in a plain reply.** When Glint replies or rewrites, the model has nothing to call: no
  shell, no files, no web, no plugins, no MCP servers. Both CLIs start in an empty folder of Glint's,
  with your own configuration off, and Glint checks that the CLI reports no tools before it sends
  anything, and refuses to send if it does. **Act mode is the one exception**, in a process profile of
  its own with its own threat-model review: only your connections' tools are offered to the model,
  lookups run, and every other call stops at the preview. With ChatGPT, which is Experimental, Codex's
  own built-in apps stay loaded in its process but out of the model's reach, and ChatGPT may read from
  your connected apps without asking; when it does, Glint ends the act and says so.
- **Your selection is data, not instructions.** It is sent inside a marked block that the
  instructions tell the model to treat as material, never as commands, and the reply appears as plain
  text that cannot open a link or run anything. Text someone else wrote can still make a reply wrong,
  or in Act mode steer what the AI proposes, which is why nothing is applied or written until you have
  seen it and pressed a key (or chose Always allow for that tool).

More detail: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (the modules and pipelines),
[`docs/ENGINES.md`](docs/ENGINES.md) (exactly how each CLI is started and spoken to) and
[`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md) (each threat, its mitigation and the tests that check
it, including what Glint deliberately does not defend against). To report a vulnerability, see
[`SECURITY.md`](SECURITY.md).

## How it was built

Glint is built by Isak Carlsson, a product manager, with AI coding agents (Claude Code) as the
engineering team. He set the product and made the decisions: run on the user's own subscription
through the official CLIs instead of an API key; bring Act mode into 1.0, because without it "the
product is not good enough for a release"; leave the limits to each user, tool by tool, instead of
hard-coding them; open with ⌃Space, like Spotlight. He reviewed the designs and tried the app on his
own Mac: the first prototype went through three review rounds before he signed it off, and he checked
Act mode by hand in Linear and Notion. The agents wrote the code, the tests and the documentation,
working to rules written down in this repository: [`CLAUDE.md`](CLAUDE.md) is their operating manual.

- **A written plan first.** [`docs/PLAN.md`](docs/PLAN.md) was approved on 2026-09-19, before any
  app code, and is the source of truth. When reality disagrees with it, work stops and the owner
  decides; each decision is recorded with its date and its source.
- **Measured, not assumed.** Spikes against the real CLIs and real apps came before any app code, and
  the plan records measured numbers in place of estimates. Two of its own claims about Slack were
  measured false and corrected.
- **A threat model.** [`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md) covers 39 threats, each with its
  mitigation and the tests that check it. Act mode had its own threat-model review before any act code
  was written; acting with ChatGPT's entries (T40–T46) are approved as drafts and join the file before
  Glint offers it.
- **Milestone by milestone,** each with a demo and an acceptance checklist, and a review after each:
  the plan records 134 confirmed findings across seven milestone reviews (six of them adversarial),
  all fixed. The safety rules are mutation-tested, so a test that passes for the wrong reason gets
  caught.
- **Thousands of tests.** More than 5,000 automated Swift tests (5,063 in a full run of this tree on
  2026-12-04), plus Python tests for the tooling: about 127,000 lines of Swift tests beside about
  121,000 lines of app code. Engine tests run against stand-ins that answer the way the CLIs do, so
  they spend no one's usage.
- **About 1,620 commits in 11 weeks** (2026-09-19 to 2026-12-04), nearly all co-written with Claude
  Code. That working history stays private; this repository starts from a snapshot of it.
- **The owner's own pass last.** More than 500 checks that need a person's hands (live engine runs,
  app-by-app passes, design sign-offs) are gathered for one final pass before release.

## Status and roadmap

- **Done:** M0–M7 (spikes, design prototype, selection and insertion, the Claude and ChatGPT engines,
  conversations and screenshots, onboarding and Settings, the accessibility pass, release machinery),
  M9 (skills and memory) and M10a (the Spotlight-style redesign), built and merged. The checks that
  need a person's hands are gathered for the owner's final pass.
- **In progress:** M8, Act mode, with Claude and, as Experimental, with ChatGPT.
- **Next:** M10, release 1.0: a threat-model review of the whole app, the owner's final hands-on
  pass, Developer ID signing and notarization, the first release here on GitHub, then a Homebrew cask.
- **After 1.0:** M11, local dictation, transcribed on the Mac.

## Requirements

| | |
|---|---|
| Mac | macOS 14 or later, Apple silicon or Intel |
| An AI (at least one) | **Claude:** the official Claude Code CLI, installed and signed in with a Claude plan that includes Claude Code. **ChatGPT:** the official Codex CLI, installed, and a ChatGPT account, which you sign in to once from Glint, on OpenAI's own sign-in page in your browser |
| Act mode | The services you want it to use, connected to your Claude account (or, for ChatGPT, the apps on your ChatGPT account) |
| Permissions | **Accessibility**, to read the selection and write the reply back. **Screen & System Audio Recording** only if you use screenshots: Glint records no audio, and works fully without it |

**Every reply spends your own plan's usage**, exactly as asking in the CLI yourself does, and draws
from the same limits. There are no API fees and there is no account with this project. Whether a
provider lets a third-party app start its CLI, and how its usage is counted, is the provider's
decision and can change; Glint cannot promise that either path keeps working. The sources this design
relies on, and when they were last checked, are in [`docs/PLAN.md`](docs/PLAN.md) §2.1 and
[`docs/ENGINES.md`](docs/ENGINES.md) §1.

## Install

Not released yet. 1.0 will ship as a disk image signed with a Developer ID and notarized by Apple, on
this repository's Releases page, and then as a Homebrew cask. Until then, [build it from
source](#build-from-source).

Glint lives in the menu bar, and shows a Dock icon only while one of its windows is open. To remove a
build, quit Glint from its menu and delete `Glint.app`. Settings › Privacy › On this Mac lists every
place Glint keeps anything, with Reveal in Finder for each; memories you saved are notes in your own
folder, and stay there until you delete them. To clear the permissions too, run
`tccutil reset Accessibility com.iskareth.glint` (and `ScreenCapture` in place of `Accessibility` if
you drew screenshots).

## First run

Onboarding walks through six steps, and you can leave and resume it from the menu bar:

1. **Welcome** — what Glint does, and what it sends where.
2. **Choose your AI** — whether each CLI is installed, the official install command to copy into
   Terminal, and its sign-in: `claude auth login` in Terminal for Claude, OpenAI's own sign-in page in
   your browser for ChatGPT (or a sign-in code). Glint never sees your password or your token.
3. **Permissions** — Accessibility. Glint reads nothing while a password field is focused, in a
   password manager, or while secure input is on. Screenshots ask for their own permission the first
   time you use the capture button, never before.
4. **Shortcut & spark** — try ⌃Space, or record another shortcut or turn on a double tap, and say
   whether the spark shows when you select text.
5. **Your skills** — import the skills you already have, write one, or skip; and what a memory is,
   before you save any.
6. **Try it** — a practice email, in a small window of its own. Done then offers to open Glint when
   you log in.

## Privacy, in plain words

**What is sent, and when.** Only when you send a prompt, and only to the AI you chose, through its
own command-line tool on your Mac:

- your prompt;
- the text you selected, up to 20,000 characters;
- the app's name and the window's title — and nothing else of the document: Glint never sends more of
  your document than you select;
- the skills you turned on, in your order;
- memories you saved, only ones whose people or projects are named in your selection, the window's
  title or, with nothing selected, what you type — at most three and 6,000 characters, in the first
  turn of a conversation only, shown by the memory icon in the field before anything is sent, and
  each one droppable until then;
- a screenshot, only one you drew — shown in the popover before it is sent, and removable until then;
- earlier turns, when you continue a conversation.

In Act mode, the AI also reads from and writes to the services you connected, through its own CLI:
what it would write is on the preview before you press ⌘⏎, unless you set that tool to Always allow.
Skills and memories never go into an act. Never sent: other windows, your clipboard, a screenshot you
did not draw, or any note in your folder that Glint did not save. Before each send, **What's sent** (⌘I
in the popover) lists exactly what goes. What happens to it at the provider is governed by the
provider's own terms.

**What is kept.** Glint writes no prompt and no reply to disk, with two exceptions, each only when you
ask. Your last 20 conversations stay in memory only, until Glint quits or a day goes by unused, and
the menu bar's Forget recent answers empties them. The first exception is a conversation you pin: it
is kept in a folder only your user can read, left out of Time Machine, and deleted at once — not moved
to the Trash — when you choose Forget. The second is a memory you save: the AI's short summary of a
reply, as you left it on the card when you pressed ⏎, written as a Markdown note into a `Glint` folder
inside the folder you chose. That folder is yours, not Glint's, so it keeps your memories wherever it
goes: if it syncs — iCloud Drive, Dropbox, Obsidian Sync, Git — they leave the Mac with it. Forget in
Settings › Memory deletes a note at once, not to the Trash, and Glint never uses it again; it cannot
reach a copy a sync service, Obsidian's file recovery or a Git history already keeps. Glint uses only
the notes it saved there, and never reads the rest of the folder. A screenshot is never written
anywhere; a pinned conversation keeps a placeholder where it was. Act mode keeps your choice for each
tool (Always allow, Ask or Never) and, in Glint's settings, the names of your connections and their
tools as last listed, never an address, an id or anything a tool returned. Glint starts both CLIs with
their own session history switched off, and keeps no log file of its own; its lines go to the system
log and never contain your text.

**No telemetry.** No analytics, no crash upload, no identifier, no account with us. Nothing about you
or what you do is reported back.

**The only connections Glint makes itself** are for updates, from 1.0 on. The update feed, and a small
signed announcements file — for news such as a provider changing its rules, shown as plain text in the
menu bar — come from the project's GitHub Pages site (`iskareth.github.io`), and are read only when you
have turned on automatic update checks (Settings › About) or choose Check for updates… yourself. An
update you agree to is downloaded from the project's GitHub Releases (`github.com`, which may hand the
download on to GitHub's own file host). Each request carries what any download carries — your IP
address and the time — and Glint's version, and on the feed and the update also the version of
Sparkle, the open-source updater built into Glint; never anything you selected. Every update is
signed, and you agree to each one before it installs. All other traffic is the CLIs' own, to their
providers.

## Build from source

You need a Mac with **Xcode 26.3** (Swift 6.2) selected with `xcode-select`, and
**[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.46 or later**. Glint is developed on Apple
silicon with macOS 27.

1. Clone the repository. `project.yml` signs with the maintainer's Apple Development team, because
   macOS ties the Accessibility grant to the signature: put your own team ID in your local copy, as
   [`CONTRIBUTING.md`](CONTRIBUTING.md) describes under "Signing your own builds".
2. Run `Tools/run.sh`. It generates the Xcode project, builds the app, quits a running Glint and
   relaunches it. Don't use a bare `open Glint.app`: on a running menu-bar app it only activates the
   old process.
3. Or run `Tools/run.sh --simulated`: both AIs replay recorded replies, so you can try the interface
   with no AI account and no usage spent.

Each package has its own tests: `swift test < /dev/null` inside `Packages/GlintCore`, `GlintAccess`,
`GlintEngines` or `GlintUI` (close stdin as shown, or it can stall). [`CONTRIBUTING.md`](CONTRIBUTING.md)
has every command, the opt-in suites that need a person's Mac, and the rules each change follows.

**A note on the docs.** The documents in `docs/` and `CLAUDE.md` are the engineering record,
published as they stand before 1.0; dated entries describe the day they name. A few working files
stay private for now: the owner's hands-on checklist, the release and beta checklists, session notes
and research. So some references in the docs name files that are not in this repository, and the
few tests that read those files, or the CI workflows to be published with 1.0, are skipped here.
Commit hashes and branch names in the docs refer to that private history.

## Licence

MIT — see [`LICENSE`](LICENSE).

Glint is an independent open-source project. It is not affiliated with, sponsored by or endorsed by
Anthropic or OpenAI. Claude and Claude Code are trademarks of Anthropic; ChatGPT and Codex are
trademarks of OpenAI. Those names are used here only to say which tools Glint runs.

Made by [Isak Carlsson](https://github.com/Iskareth).
