# Security policy

Glint is a macOS menu-bar app that reads the text you select through the Accessibility API, sends it
with your prompt to the Claude Code CLI or the Codex CLI that you installed and signed in to yourself,
and writes the answer back into the app you were in. It holds the Accessibility grant, it starts those
CLIs as child processes, and it updates itself — so a flaw in Glint can matter well beyond Glint.

Glint never handles your provider credentials, gives the model no tools when it answers or rewrites,
and writes no prompt, answer or screenshot to disk except
a conversation you explicitly pin and a memory you explicitly save, which goes into a folder you chose.
Act mode, which works in the services you connected, is the one exception to "no tools", in a profile
of its own: lookups run, and every other call stops at a preview until you press ⌘⏎ or have set that
tool to Always allow. The full threat model — the assets, the attackers, every threat with its
mitigation and the tests that hold it, and what Glint deliberately does **not** defend against — is
[`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md).

## Supported versions

Glint is in development and not released yet.

| Version | Supported |
|---|---|
| `main`, before 1.0 | Yes — reports welcome; fixes land on `main` |
| 1.0.x | Yes, once released (not yet) |
| Older commits and the private beta's builds | No — check against the latest `main` |

Until 1.0, fixes land on `main`. From 1.0, they ship as a new 1.0.x release through Glint's own update
check, and land on `main` first. There are no backports to older releases.

## Reporting a vulnerability

**Report privately, through GitHub Security Advisories**: the repository's **Security** tab →
**Advisories** → **Report a vulnerability**, or directly at
`https://github.com/Iskareth/glint/security/advisories/new`. That opens a private thread between you
and the maintainer and, if needed, a private fork to develop the fix in.

If the **Security** tab shows no "Report a vulnerability" button, private reporting is not switched on
for the repository. Then open an issue that says only that you have a security report and asks for a
private channel — **no technical details** — and it will be switched on.

Please do **not** open a public issue, pull request or discussion about a suspected vulnerability; the
content-free request above is the one exception. There is **no security email address and no PGP
key** — do not trust any address that claims to be one. GitHub Security Advisories is the only private
channel.

A useful report includes:

- your macOS version, your Mac (Apple silicon or Intel) and the Glint version (Settings › About)
- the CLI and its version, if one is involved (`claude --version`, `codex --version`)
- exact steps to reproduce, including the app you selected in (Gmail in Chrome, Slack, Mail, …)
- what you expected, what happened, and what an attacker gains
- a proof of concept if you have one — with dummy data, never real credentials or someone else's
  messages

## Scope

**In scope** — the Glint app, its releases and everything in this repository, in particular:

- **The update channel**: the update feed (the Sparkle appcast) and the signature every update must
  carry; the signed announcements file and its signature; the disk image and its notarization. Any way
  to make Glint install, download or show something the project did not sign, to install without the
  user's agreement, or to make an update or announcement request carry anything about the user or
  their Mac beyond the IP address, the time, and the versions of Glint and of the updater built into it
  (Sparkle, whose version its own requests — the feed and the update — name).
- **The Accessibility grant**: the secure-input, secure-field and excluded-app guards, and any read
  that happens without them; any read or write Glint makes that the user did not invoke; a per-app
  profile or setting that widens a guard instead of narrowing it; the accessibility attributes Glint
  sets on Chromium and Electron apps — set on an app whose profile does not call for it, set while
  Settings › Advanced's preparation switch is off, or not unset when it should be (that it stays set
  after a crash is a known limitation, threat model §8 item 6).
- **The clipboard**: the snapshot and its restore, the transient markers, a paste landing in the wrong
  window or pasting the user's previous clipboard, a stale clipboard taken as a selection, and anything
  that sends the clipboard to an engine.
- **The engines' spawn**: the arguments, the working folder and the environment, including variables
  inherited from the login shell; any way to make an answer (not an act) run with tools, MCP servers,
  plugins, web search or the user's own configuration; any way for a selection, a skill, a memory, an
  action template, a window title or a replayed turn to reach the CLI as a command, or to escape its framing
  and make Glint open a link, fetch a URL, touch the filesystem or run anything from an answer, or
  apply an answer without a key press.
- **Act mode**: any call other than a lookup that runs without ⌘⏎ or the user's Always allow for that
  tool; more than three writes going unread in one message under Always allow; a write that differs
  from its preview; a call to a connection the user's words did not name; markup or a link the
  sanitiser should have removed reaching a write; a connector's address or id stored, logged or shown;
  a memory reaching an act turn; a call Glint was never asked about reported as anything but "may have
  happened".
- **Screenshots**: a capture the user did not draw; a capture that holds Glint's own windows or an
  excluded app such as a password manager; an image written to disk in any form.
- **Pinned conversations and what Glint keeps**: the pinned folder's permissions and its exclusion
  from Time Machine, a Forget that leaves a copy behind, a conversation written without being pinned,
  any prompt, selection or answer written anywhere but a pinned conversation or a saved memory, and
  content in a log in the clear.
- **Memories**: a note written without ⌘S and ⏎ on its card, or anywhere but the `Glint` folder
  inside the folder the user chose — through a link, over a file Glint did not create, or into Glint's
  own or a CLI's configuration folder; a note read from elsewhere in that folder, or used without
  being one Glint saved or the user chose to Use; a memory sent outside its frame, in a turn other
  than a first one, after Forget or with memory off; a Forget that leaves the note in place without
  saying so; a note that comes alive in Obsidian — an image or embed that loads, a link Glint did not
  write; a download of an iCloud placeholder Glint started; and a note's title or words in a log in
  the clear. A note can be edited by a sync service or a collaborator, so this is **not** covered by
  the "already runs as your macOS user" exclusion below.
- **Skills and action templates**: any path by which an imported skill or an `actions.json` template
  reaches the system prompt without an explicit, per-file action by the user — the import scan reading
  anything but a `SKILL.md`, following a link out of `~/.claude` or `~/.agents`, or a preview showing
  the file as anything but inert text. A skill can arrive over the network, synced from claude.ai or
  shared by someone else, so this is **not** covered by the "already runs as your macOS user"
  exclusion below.
- **Conversation state** from one selection reaching the next request, through a session reset that
  silently does not happen.
- **Credentials**: any path where Glint reads, stores, forwards or logs a provider token, a password,
  or a sign-in code, link or login id (the ChatGPT sign-in code passes through Glint's window by
  design and must never be logged, captured or traced).
- **Fixtures and captures** in the repository or a release that hold real content or identifiers —
  an account email, session ids, home paths, machine names, installed skills or connectors.
- **The build and release path**: dependency pinning, CI, signing and the software bill of materials.

**Out of scope:**

- vulnerabilities in the `claude` or `codex` CLIs, or in Anthropic's or OpenAI's services — report
  those to the vendor through its own disclosure channel
- acting with ChatGPT reading from a connected app on its own through Codex's resource tools, a
  stated residue (PLAN §3.9); an act that Glint does not end at once when this happens is in scope
- an attacker who already runs code as your macOS user, or has root, or physical access — threat model
  §8 item 1. This does **not** cover content that reached your Mac over the network, such as a synced
  or shared skill, or a memory note a sync service brought back (above)
- the other limitations in threat model §8, among them that Glint is not sandboxed (Accessibility
  control and the App Sandbox exclude each other), that it does not verify the code signature of the
  CLIs it starts, that it trusts the environment of your login shell, and that an answer can carry
  characters the popover does not show
- prompt injection that only changes the **wording** of an answer. Making the model write something
  wrong or manipulative is expected, and is why answers are never applied on their own; it **is** in
  scope when it escapes containment, as above
- the quality, accuracy or safety of what a model writes
- Gatekeeper warnings on a build that did not come from the project's releases — a beta build signed
  for development, or one you built yourself
- exhausting your own subscription's usage, and reports from automated scanners with no demonstrated
  impact

## What to expect

Glint is maintained by one person; these are intentions, not a contractual SLA.

| Stage | Target |
|---|---|
| Acknowledgement of your report | within 7 days |
| First assessment (severity, in scope or not, plan) | within 14 days |
| A fix, or a documented mitigation — on `main` before 1.0, in a release after | as fast as severity allows |
| Public advisory and disclosure | coordinated with you; 90 days by default, sooner once a fix ships |

If you have not heard back within 14 days, comment on the advisory thread to bump it.

There is **no bug bounty**. Reporters are credited in the advisory and in [`CHANGELOG.md`](CHANGELOG.md)
unless you ask to stay anonymous. Good-faith research reported through the channel above — no data
taken beyond what a proof of concept needs, no other people's data touched, no disruption of anyone
else's machine — will not be pursued or reported by this project.
