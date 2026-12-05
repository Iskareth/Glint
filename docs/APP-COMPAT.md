# App compatibility matrix

*Some working documents referred to here (the owner's check list, session notes and research) are kept private.*

> Status: created 2026-09-19 for milestone M0 and kept current. A result cell reads `not tested` until a run fills it; §8, the live run log, comes first.
> **First live run: 2026-09-19, `watch`, dev Mac (Intel, macOS 15.7.7), Chrome with `AXEnhancedUserInterface` set.** Gmail reads correctly in both the reading pane and the compose box. Details and the two bugs that run exposed are in §8.

## 8. Live run log

### 2026-10-14 — M6a: Glint Practice, Try it's sample email (built; no live run yet)

Lane O added `Glint Practice.app` (`com.iskareth.glint.practice`), the app Try it's guided rewrite happens in: one window, a plain-text `NSTextView` with undo, an installed Edit menu, `LSUIElement`. It has **no profile row** and needs none — the native default (paste, then read-back) is TextEdit's path, and TextEdit, an `NSTextView` app, reads, replaces, inserts, undoes and restores the clipboard (batch 2, 2026-09-24). So `MatrixParityTests` is unchanged and §3 has no row for it: it is Glint's own test surface, not an app users bring. What is unmeasured: that an agent app's main-menu key equivalents dispatch while it is active, so ⌘V, ⌘Z and Edit ▸ Copy work in it (INFERRED; OWNER-CHECKS item 151), and the whole Try it path on both engines (item 177).

### 2026-11-23 — M10a: the surrounding read is gone (D1)

The owner chose D1 on 2026-11-18: no document text beyond the selection. `SelectionReader.surroundings` and its range read (`kAXStringForRangeParameterizedAttribute`) are deleted, so §3's `Surroundings by range` column is **retired** — nothing is attached in any app. The trusted caret stays: it also keeps an explicit read off menu-Copy and ⌘C at a bare caret in TextEdit and Notes, which the `Collapsed caret` column still records (OWNER-CHECKS 63). `NoSurroundingsTests` holds that no read asks an app for a string by range.

### 2026-10-08 — M5: surroundings by range, and the trusted caret (built; no live run yet)

Lane A2 built the surrounding read (`SelectionReader.surroundings`) and the trusted caret (`AppProfiles.trustedCaretApps`: TextEdit, Notes) against fakes only. Two facts it relies on are **unmeasured**: that TextEdit's and Notes' bare caret answers `AXSelectedText = ""` over `{location, 0}` (an `NSTextView` does; the owner's OWNER-CHECKS item 63 confirms it per app), and whether Chrome's `AXSelectedTextRange` in Gmail's compose box reads back as the selection (Gmail reads through `AXSelectedText`, §3 — so it is not a marker-chain selection there, and Edit may get `+ context`; OWNER-CHECKS item 62 records which). Q5 (Electron's off-by-one) is now guarded rather than assumed away: a range that does not read back attaches nothing. A marker-based surrounding read — the route that would give Gmail `+ context` at a caret — is v1.x work.

### 2026-09-19 — first run (Gmail in Chrome)

**Result: the primary target reads.** 17 selections captured across the Gmail reading pane and compose box, 8–235 characters, every one via `AXSelectedText` with bounds from `AXBoundsForTextMarkerRange`. Role correctly separated read-only (`AXGroup`) from editable (`AXTextArea`). No `U+FFFC` substitutions and no lost newlines in any sample; two samples carried non-ASCII characters and survived intact. Per-call cost 0.2–2.3 ms, with one 17.3 ms and one 33.3 ms on first touch of an app — comfortably inside the budget for a spark that must feel instant.

One anomaly to watch: a single sample fell back to `element frame` for bounds while still reading the text. Intermittent, cause unknown, non-fatal (the spark would be placed less precisely for that one selection). Re-check when the matrix is filled for the remaining apps; if it recurs, the anchor chain (§4.6 step 7) needs a documented retry.

**Two bugs in the spike itself, both fixed (commits 8901d75 and the follow-up).** Recording them because both would have survived into the app:

1. **Stale frontmost application.** The first run reported the launching terminal for all 82 samples while the operator was selecting in Chrome, and read nothing anywhere. `NSWorkspace.shared.frontmostApplication` is refreshed by workspace notifications delivered on a run loop, and the watch loop waited with a bare `usleep`, so the value froze at launch. Fixed by resolving the front app through the accessibility API and by pumping the run loop while waiting. The same stale value sat inside the **paste safety guard**, the check that stops text landing in the wrong application — a guard reading frozen state is worse than no guard.
2. **Single-route front-app lookup degraded silently.** The first fix asked the system-wide element for `AXFocusedApplication`, which on macOS 15.7.7 **returned nothing at all** — `doctor` printed "could not be determined". Because the paste guard compares that answer to the target pid, a nil answer would have refused every paste. Fixed by trying `AXFocusedApplication`, then `AXFocusedUIElement` → owning pid, then `NSWorkspace`, and by making `doctor` name the route that answered. Same lesson as the read-strategy chain: one route is never enough, and a chain must say which link carried it.

### 2026-09-20 — Slack

**Slack reads, and it reports bounds. That contradicts §4's hypothesis and PLAN §2.3.** Eight samples across channel messages: 3–198 characters via `AXSelectedText`, 9–24 characters via `text markers`, and **`AXBoundsForTextMarkerRange` answered every time** — including for the samples the fallback chain had to reach text markers for. Roles separated correctly: `AXGroup` and `AXRow` read-only for messages, `AXTextArea` editable for the composer. Cost 0.1–0.5 ms steady, 6.8–14 ms on first touch of the app.

Corrections to carry into PLAN §2.3 and §4 of this file (a plan edit needs the user, per CLAUDE.md):

| Hypothesis | Verdict |
|---|---|
| "Slack refuses selection bounds → anchor from the mouse point" | **FALSE on Slack 2026-09 / macOS 15.7.7.** Bounds resolved on every read. The mouse-point fallback stays in the chain, but it is a fallback, not Slack's normal path — and §4.6 step 4's gesture-only spark is not needed here. |
| "Electron flattens text: `U+FFFC` for emoji and mention chips" | **TRUE.** Two samples carried 8 `U+FFFC` each (17 chars/8, 24 chars/8), matching their non-ASCII counts. The selection Glint sends must therefore be cleaned of object replacement characters, or the model receives placeholder glyphs where names and emoji were. |
| "Electron flattens line breaks" | **FALSE** (tested 2026-09-20). Two multi-line samples came back with `newlines=1` intact — a 50-character selection and a 58-character one, the latter also carrying 8 `U+FFFC`. So Slack mangles emoji and mention chips but **preserves structure**. Only the object-replacement cleanup is needed; no line reconstruction. |
| "`AXManualAccessibility` must be set on Electron apps first" | **Not needed in this run** — it was never sent, and Slack's tree was readable anyway. Most likely Chromium enabled its tree on detecting an accessibility client. Keep the preparation step (it is cheap and Electron versions differ) but it is not a precondition here. |

Also observed: the **Claude desktop app** exposes no focused element at all (role `(none)`, bounds fell back to `window centre`). Worth a row of its own later.

### 2026-09-20 — Slack composer, Notes, and the first write tests

**The insertion pipeline works.** In a throwaway TextEdit document, `replace` (setting `kAXSelectedTextAttribute`) and `paste` (pasteboard + synthetic ⌘V + restore) both succeeded, verified by read-back, and **the pre-test clipboard sentinel was intact afterwards**. That exercises the whole §4.7 chain end to end — snapshot, transient write, post to the source pid, receipt-based restore, verify — and it is the first evidence that Glint can give text back to an app without eating what the user had copied.

**Slack composer reads** (`AXTextArea`, editable, `AXSelectedText`, 23 chars, bounds from text markers), so both halves of the Slack use case work: acting on someone else's message and editing your own draft.

**Notes reads** (`AXTextArea`, editable, `AXSelectedText`, 32 chars) and is the first app to answer with **`AXBoundsForRange`** rather than text markers — the native path, as expected for AppKit.

**New risk — AX latency is not uniform, and one call hit the timeout.** Notes answered in **183.1 ms** and **304.5 ms** on first touch, against 0.1–0.8 ms steady state in every app and 6.8–21 ms for a first touch elsewhere. The per-element messaging timeout is 0.3 s, so the 304.5 ms sample **is the timeout**, and its row degraded to `role (none)` with bounds falling back to `window centre`. Consequences to settle in M2, before the selection pipeline is written:

- A first touch of a cold app can cost a third of a second. The spark cannot wait on the read and still honour "visible in under 100 ms" (PLAN §3.1 principle 2, DESIGN §2 test 2).
- Either the spark appears on the gesture and the read completes behind it (§4.6 step 4's gesture-only path, currently reserved for Chromium), or the spark is allowed to appear late in the cold case and the principle is restated honestly. **This is a plan-level decision and needs the user.**
- The 0.3 s per-element timeout is doing real work rather than being theoretical, which also validates never setting it system-wide.

**Still to run:** Apple Mail, Safari, and Replace/Insert/Undo in the apps that are not TextEdit — in particular a paste into Slack, where the profile must strip a trailing newline or the message sends itself.
### 2026-09-26 — the M2 sign-off pass: VS Code, a password field, Undo, the clipboard

The owner, through the app, on the build with the paste notice and the review's fixes. The
observations are the owner's ("works perfectly"); no export was taken for this pass.

- **VS Code — the owner's report:** Enter pasted and the paste notice appeared; hovering it
  showed the explanation; typing dismissed it; ⌘⏎ worked as described (refused).
- **VS Code — what the capture shows, which does not settle ⌘⏎.** Two writes, 23 s apart, both
  reached the paste and ended "cannot be checked: its profile records that the value is not the
  field"; **no refusal line**, although a refusal logs at the same level. The lines did not name
  the action (they do now). And **VS Code's accessibility had changed** in the same process
  (pid 9032): on 2026-09-24 eleven passive reads of its editor returned nothing; on 2026-09-26
  two returned the 10-character selection through `AXSelectedText`. That is what VS Code's
  screen-reader mode is documented to do, and with a real range the empty-range refusal does not
  apply — so a ⌘⏎ would paste. Open: whether the mode was switched on, and what ⌘⏎ did.
- **Password field — in Chrome.** Six reads (three hotkey, three passive) refused `secureInput`
  before anything was read: no strategy tried, no element fetched. M2's "nothing is read from
  password fields", observed on a real page as well as in `GlintTestBed`.
- **Undo:** one ⌘Z after Replace and after Insert brought back exactly the original text in
  Gmail's compose box, the Slack composer, Notes and TextEdit.
- **Clipboard:** a word copied before the pass was still on the clipboard after it — across VS
  Code, the password field and eight Undo writes.
- **Messages:** works, by the owner's earlier use; nothing captured.
- **Arc and Brave:** deferred to the end of v1 by the owner. Both have an app bundle in
  `/Applications` on this Mac (seen 2026-09-24), so they can be run then without installing.
- **Not yet:** the IME dead-key check (§7 step 9) and `Tools/ax-tests.sh` with the new
  composition test.

### 2026-09-24 — IME composition: what apps report (research, no live run yet)

A read-only pass over Apple's documentation and SDK headers, WebKit's and Chromium's source, and
small probes of an off-screen `NSTextView` in a process of their own (compiled locally, clipboard
redirected to a private pasteboard, nothing downloaded or installed). Each claim was checked by a
second agent against its source. Evidence levels as in §2.

- **Native text views (TextEdit, Notes) — MEASURED in-process.** `AXTextInputMarkedRange` is the
  marked range while composing (`{6,2}`), and `{document length, 0}` otherwise — not
  `{NSNotFound, 0}` as `NSTextInputClient` documents. While composing, `AXSelectedText` is the
  uncommitted substring ("日本" of 日本語) and `AXValue` includes it. `paste:` commits the mark
  and inserts after it; an `AXSelectedTextRange` write outside the mark commits it too.
- **Editing `NSTextField` — MEASURED in-process.** The focused element is the field's cell, which
  does not carry `AXTextInputMarkedRange`: a composition there is invisible to Glint.
- **WebKit (Safari) — SOURCE.** Both attributes are answered on the focused text control during a
  composition and are nil otherwise (added in WebKit 266133@main, 2023).
- **Chromium and Electron (Chrome, Slack, VS Code) — SOURCE.** No marked-text attribute at all on
  the Mac. A ⌘V during a composition is replaced by a placeholder key event and most likely never
  pastes; Glint's read-back would then report it as unconfirmed rather than applied.
- **What Glint does now** (`e7745b0`): where the focused element reports a composition, the read
  answers "nothing selected" before any text is read — no spark over the user's typing, no
  half-typed word sent to a model, no ⌘C posted into the input method. The Inspector records it.
- **Open** — only a live input method answers these: whether Kotoeri or Pinyin commit, swallow
  or pass a ⌘V; whether Glint's panel taking key commits a composition in the source app; what
  the selection is during Japanese clause conversion. §7 step 9 measures the first two with a
  Swedish dead key, which needs no input source installed.

### 2026-09-24 — matrix batch 2: TextEdit, Safari, the Claude app, VS Code

The owner, through the app, with `log stream` and an Inspector export (`glint-traces-03.json`,
44 traces, structure only).

- **TextEdit — Insert through the app works**: AX-set read-back `predicted` for Replace
  (24 → 139) and Insert (24 → 164, the answer and a space added, nothing removed). The fix
  recorded in the next entry below ("Insert through the app", commit `892db14`), confirmed.
- **Safari — both work in a site's search box** (`AXComboBox`), read by `AXSelectedText`
  with selection bounds. A text field (`AXTextField`) was **read and not written**: one gesture
  read of 20 characters and one empty read, no apply after either. Replace `predicted`
  (11 → 139). Insert was verified by the **count fallback, not the prediction** (11 → 150,
  `oneMoreCopy`): the field came out one character shorter than predicted. Most likely the page
  handled the leading space itself; unexplained. One gesture read on a read-only page
  (`AXWebArea`) found nothing on either strategy — one sample, so not yet a finding.
- **The Claude app now works** — reads by `AXSelectedText` from an `AXTextArea`, Replace
  (11 → 139) and Insert (11 → 151) both `predicted`. It read nothing on 2026-09-23 while it
  resolved as native; the Electron profile (`0b9a321`) is what changed. The two reads that led
  to writes reported no selection rectangle (anchor: the pointer); a later read reported a wide
  one, which lost to the pointer (`mouseUpPointInsideAWideRect`).
- **VS Code's editor has no spark, and ⌘⏎ replaced the selection.** The editor answers
  accessibility through a hidden text area whose `AXValue` is empty and whose
  `AXSelectedTextRange` is 0+0, whatever is selected. *Why* is inferred, not measured: VS Code
  is documented to fill that area in its screen-reader mode, which was never turned on here. So the passive read finds nothing (no spark, by the §4.6 rule that the
  passive read is AX-only), while the hotkey reads the selection through menu Copy and the
  popover opened at the right place. Replace pasted correctly but cannot be checked: the value
  was empty before and after (0 → 0), so it ended at "couldn't confirm". **Insert collapsed
  0+0 to 0+0, read it back as landed, and the ⌘V replaced the real selection** — a correct
  guard fed a range that described nothing. A refusal is built (`bfb2f0c`): an empty range can
  no longer stand for a selection that has text. **It has not been seen live yet.**
- **Messages left no trace** — no read in the export and no write in the capture. Tested before
  the Inspector was cleared, or never reached a read; to redo. Its bundle ID is
  `com.apple.MobileSMS`, not the `com.apple.messages` §3 carried.
- **Not in this pass:** Undo, and the clipboard check.

### 2026-09-24 — Insert through the app: Gmail, Slack, Notes

Two `log stream` captures by the owner (category `access.insert`; positions and lengths only).

- **First capture — Insert refused in Gmail and Slack, worked in Notes.** Every refusal read
  "the caret did not move where it was put". Chromium accepts an `AXSelectedTextRange` write
  and applies it a moment later, and Glint read it back once, immediately. Now polled for up to
  150 ms (commit `76072a7`). Insert also gained the separating space the owner asked for
  (`11065bf`, PLAN §4.7).
- **Second capture — Insert lands in all three.** Value lengths 139 → 279 in Gmail's compose
  box and the Slack composer and 388 → 528 in Notes: each exactly the 139-character answer plus
  one space, nothing removed — so the text went in *beside* the selection, not over it. **No
  caret refusal anywhere.**
- **But five of eight writes were reported as unconfirmed, and the lengths say all five
  landed.** The stand-in engine replays one recorded answer, so after a few rounds every field
  already held copies of it, and the read-back asked "is there one more copy than before?".
  Replacing a draft that already held the answer (Gmail 274 → 139; Notes 528 → 388, a replace
  of two copies with one), replacing the answer with itself (139 → 139, Gmail and Slack) and
  inserting after *part* of an earlier copy, which splits it (Gmail 139 → 279), all leave the
  count where it was. The popover then offered a Paste button that would have pasted a second
  copy. The attribution is **inferred from lengths and the fixed answer**; the captures carry
  no text and did not record which key was pressed. The read-back line now records both the
  action and the verdict.
- **Fixed by predicting the whole field** (`ReadBack`): the value before, the range written
  over and the payload say exactly what the field should read, compared with spacing forgiven.
  Counting stays as the fallback where a range cannot be trusted. The prediction also catches
  the opposite error, which counting made silently: **an Insert that replaced the selection
  adds a copy of the answer, so it had counted as success**. It is now reported, at error
  level, and never verified.
- **Found in passing: ⌘⏎ in TextEdit replaced the selection.** TextEdit writes by AX set, and
  the caret collapse existed on the paste path only. The §3 row's Insert `works` was measured
  by the spike, which collapses first — not by the app. Fixed; retest through the app.
- **Third capture, on the fixed build — six writes, six `predicted` on the first read.** Replace
  and Insert in each of Gmail's compose box, Notes and the Slack composer, on text the owner had
  just typed rather than the stand-in's sentence: Gmail 16 → 139 (replace) and 16 → 156
  (insert), Notes 388 → 484 and 388 → 528, Slack 10 → 139 and 10 → 150. Every Insert grew the
  field by exactly the answer and one space with the typed text still counted in, so none wrote
  over the selection — the case identical answers had made unobservable. No `replacedSelection`,
  no unconfirmed result, no caret refusal. The owner: "it works perfectly". **Not in this
  capture:** TextEdit (an AX-set write logs its own read-back line, and none appeared), Undo,
  and the clipboard, which batch 1b observed intact and this pass did not re-check.

### 2026-09-23 — matrix batch 1b: the editable surfaces

The owner's second pass, on the editable surfaces batch 1 had missed. Export
`glint-traces2.json` (structure only); the observations are the owner's.

- **Replace works in all three** — Gmail's compose box, the Slack composer and Notes — and
  **the clipboard survived every time**. That is the core loop working against the two
  headline targets, and two of M2's four acceptance clauses observed rather than asserted.
- **Insert was refused** (`caretUnavailable`, "Glint can't insert beside your selection
  here", offering Copy) in Gmail's compose box and the Slack composer. That is the M2 guard
  doing its job — without a caret at the selection's end a paste *replaces* — but it means
  ⌘⏎ never works in the two apps that matter most. **Which of its three causes fired is not
  recorded**: no selected-text range, a rejected caret move, or a caret that had not landed
  where it was put by the time it was read back. The Inspector traces reads, not
  insertions; `log stream` names the cause. Whether Insert also refused in **Notes** — where
  it worked on 2026-09-20, before the M2 guard added a read-back — is not yet known.
- **Anchors in both composers came from the pointer** (`noSelectionRectUsesPointer`): no
  selection rectangle answered in either.
- **The Claude desktop app read nothing** — two reads, no focused element. Its bundle
  carries `Electron Framework.framework` and it resolved as native, so it was never sent
  `AXManualAccessibility`. Added to the profile table as Electron with a §3 row (commit
  `0b9a321`); retest.
- Pre-apply re-reads show the bundle id where an app name belongs — cosmetic.

### 2026-09-23 — matrix batch 1, through the app (Gmail in Chrome, Slack, Notes)

The first matrix run against Glint itself rather than the spike, by the owner, with the
Inspector open; the export (`glint-traces.json`, structure only) is the source for every
number here. Four reads, all passive, all inside the 80 ms budget.

| App | Surface | Role | Editable | Strategy | Chars | Bounds | Took |
|---|---|---|---|---|---|---|---|
| Gmail in Chrome | reading pane | `AXGroup` | no | `AXSelectedText` | 248 | mouse-up point | 7 ms |
| Slack | message | `AXGroup` | no | text markers | 93 | mouse-up point | 11 ms |
| Slack | message | `AXGroup` | no | `AXSelectedText` | 13 | selection bounds | 8 ms |
| Notes | note | `AXTextArea` | yes | `AXSelectedText` | 10 | selection bounds | 2 ms |

- **Every read agrees with M0's spike** on role, editability and strategy: the app reads what
  the spike read, in 2–11 ms warm.
- **The two `mouse-up point` rows are the M1 fix working, not a failure.** Both are long
  selections spanning several lines, and a rectangle over several lines has the text
  column's right edge as its own, so the pointer is the better anchor. The single-line
  Slack read and the Notes read kept their exact rectangles. The export could not say this:
  it recorded which source won and not why. It now records `anchorRule` as well.
- **`strategiesTried` was empty on every row** — declared and never written. Fixed; it now
  lists each attempt in order.
- **No reads from the editable surfaces of Gmail or Slack** (the compose box, the composer)
  are in the export. Whether the owner tested them, and what Replace, Insert, Undo and the
  clipboard did, comes from the owner's observations, which the Inspector does not yet
  record — it traces reads, not insertions.
- **Apple Mail: not tested — the owner does not use it.**

### 2026-09-23 — `GlintTestBed`, the first reads through the real pipeline

The first run of `Tools/ax-tests.sh` with the Accessibility grant in place, on the
owner's machine. **Five of six passed on the first attempt**, and the sixth failed on
an expectation, not on a read. Every number below is from that run.

- **`NSTextView`** — read through `AXSelectedText`, editable, with bounds from
  `AXBoundsForRange`. The happy path works end to end through the real
  `SystemAXClient`, not a fake.
- **`NSTextField`** — read and classified editable.
- **`WKWebView` `contenteditable`** — read, and **through `AXSelectedText`, not text
  markers**. WebKit serves a focused contenteditable's selection through the plain
  attribute, so the text-marker path (§4.6 step 3) is not what Safari-class web areas
  exercise when focus is inside them. That path stays unmeasured by the bed; the Gmail
  rows, which read a reading pane that does *not* hold focus, are its evidence.
- **`NSSecureTextField` — refused by `.secureInput`, not `.secureField`.** Focusing a
  native secure field turns on Secure Event Input for the whole system, so
  `GuardRail.beforeAnyRead` refuses before any accessibility call reaches the app and
  the subrole check never runs. **Nothing was read**: the refused selection was empty
  and the password appeared nowhere in the outcome. This is the stronger of the two
  guards firing, and it changes what the subrole guard is for — it is the backstop for
  password inputs that do *not* raise secure input, which a native one always does. A
  web `<input type=password>` is the open question: whether Chrome and Safari raise
  secure input for one is not yet measured, and until it is, the subrole guard is the
  only thing standing between a web password field and a read.
- **The bed was not mistaken for Glint's own window** — the live counterpart of the
  `ownPID` fix.
- Each test, including its bed launch, took 0.8–2.1 s.

> Source of truth for the design it records: [`PLAN.md`](PLAN.md) §2.3 (platform behaviour), §4.6 (selection pipeline), §4.7 (insertion pipeline), §8 (manual matrix).

## 1. Why this document exists

Glint reads a selection out of another application and writes text back into it. macOS has no single API that does this. What actually works depends on how each application is built. The list below is **what we expect**, carried over from `PLAN.md` §2.3 and not yet confirmed on this machine — each bullet names the quirk in §6 that must confirm or falsify it:

- a **native AppKit** text view answers `kAXSelectedTextAttribute` directly and usually accepts a value written back to it (Q8);
- a **Chromium** browser builds its full accessibility tree only after a client asks for it, and exposes web content through text markers rather than plain selected-text attributes (Q1, Q7);
- an **Electron** app is Chromium plus its own quirks (flattened text, chips replaced by `U+FFFC`, missing bounds) (Q4, Q6);
- a **WebKit** view (Safari, some embedded views) uses the text-marker attributes as well, but needs no preparation (Q7).

The result is that support is **empirical, not theoretical**. A strategy that works in Apple Mail can fail silently in Slack; an API can report success and change nothing (§2.3). Therefore:

1. No app is claimed to be supported until a spike run has produced its row here.
2. Every claim in this file is the output of a command someone ran, with the app and OS versions recorded next to it.
3. `AppProfiles` in `Packages/GlintAccess` (M2) is generated from this table. If a cell here is wrong, the app misbehaves for every user.
4. The matrix is re-run at every milestone (`PLAN.md` §8) because CLI, browser and Electron updates change behaviour under us.

This file is written for a contributor or an AI session who has never touched the project: section 7 is a runbook you can follow without reading the rest of the plan.

## 2. How to read the matrix

Result cells use a fixed vocabulary, so the table can be diffed and turned into code. Do not invent new values; if none fits, use the closest one and add a note in §5.

| Column | Meaning | Allowed values |
|---|---|---|
| App | The application, and the site when the site is what matters (Gmail in Chrome). | free text |
| Kind | How the app renders text. Pre-filled with the *expectation*; the first probe confirms or corrects it. | `native AppKit`, `Chromium`, `Electron`, `WebKit` |
| AX prep | What must be set on the app element before anything is readable (§4.6 step 2). | `none`, `AXManualAccessibility`, `AXEnhancedUserInterface (+Ns)`, `not tested` |
| Spark | Does the spark appear on the drag / double-click gesture, without the user invoking anything (§4.6 steps 1 and 4)? | `yes`, `gesture-only`, `no`, `not tested` |
| Read strategy | The first strategy in the chain (§4.6 step 3) that returned non-empty text. The spike runs the **passive** part of the chain only; `menu Copy` and `⌘C` are the explicit-invocation strategies and are not implemented in it (§7), so those two values can only ever be filled by hand. | `AXSelectedText`, `text markers`, `menu Copy`, `⌘C`, `none`, `not tested` |
| Bounds source | Where the spark anchor came from (§4.6 step 7). | `AXBoundsForRange`, `AXBoundsForTextMarkerRange`, `element frame`, `mouse point`, `window centre`, `not tested` |
| Editable detection | The signal that correctly classified Edit vs Read mode (§4.6 step 6). Recorded per surface — see the note on `unreliable` below. | `settable`, `role`, `web hints`, `unreliable`, `not tested` |
| Replace | The strategy that replaced the selection, verified by read-back. | `paste`, `menu Paste`, `ax-set`, `none`, `not tested` |
| Insert | Insert-below / at-caret (§4.7). | `paste`, `menu Paste`, `ax-set`, `none`, `not tested` |
| Undo | Does a single ⌘Z in the app restore the previous text, pressed by hand after Replace? | `yes`, `partial`, `no`, `not tested` |
| Clipboard | Was the pre-test clipboard sentinel intact after the write, every run? | `yes`, `no`, `raced`, `not tested` |
| Status | Overall verdict for the app. | `not tested`, `works`, `works with caveat`, `gesture-only`, `blocked`, `unsupported` |

Status values in detail:

| Status | Means |
|---|---|
| `works` | Spark, read, bounds, replace, insert, undo and clipboard restore all verified on both test surfaces. |
| `works with caveat` | Usable, with a documented limitation (see the note in §5, e.g. no bounds, no insert). |
| `gesture-only` | Passive reads fail; the spark is shown on the gesture alone and text is read on explicit invocation (§4.6 step 4). |
| `blocked` | Something prevents use for now (secure input, missing permission, a bug with an open upstream issue). |
| `unsupported` | No strategy works; the app goes on the excluded list. |

Three columns need a word more:

- **Spark.** `yes` means the passive chain (§4.6 step 3, no explicit invocation) returns text right after the gesture, so the spark can be shown immediately. `gesture-only` means the spark is shown on the gesture alone and the text is read only when the user clicks it or presses the hotkey (§4.6 step 4) — the app is usable, but the spark cannot know yet whether there is anything to read. `no` means no spark at all (excluded app, secure input, or the profile has it switched off); the hotkey path may still work. The per-app spark policy is a setting (`PLAN.md` §3.2) and a profile flag (§4.6 step 4), so this column and the `gesture-only` **Status** value are not the same statement: a row can be `Spark: gesture-only` and `Status: works`.
- **Bounds source.** `mouse point` and `window centre` are the two fallbacks at the end of the chain in §4.6 step 7, used when no AX source answers: `mouse point` on the gesture path, `window centre` when the popover was opened by the hotkey and no mouse-up point was recorded. The spike does not record mouse-up points (§7); it prints `none` when no AX source answers, and you write the fallback that applies to the invocation path you are recording.
- **Editable detection.** `unreliable` means *no editable signal answered*: `AXUIElementIsAttributeSettable(kAXSelectedTextAttribute)` was false, the role was not one of the editable roles, and there was no editable ancestor or web hint. On surface R that is the expected and **correct** result — the surface is read-only, and the absence of every signal is what classifies it as Read mode. It is a finding only on surface E, where it means the app hides its editability and the mode would be misclassified.

Where the read-only and the editable surface of an app behave differently, write both in the cell as `read: X / edit: Y`. That keeps one row per app. **Editable detection always takes that split form** (`read: unreliable / edit: settable`): the two surfaces answer differently by design, so a single value there hides which surface it came from and would be read as a defect in M2, when `AppProfiles` is generated from this table (§1).

## 3. The matrix

Priority order is the one fixed in `PLAN.md` §8 and §10: Gmail in a Chromium browser and Slack first, the rest after.

| App | Bundle ID | Kind | AX prep | Spark | Read strategy | Bounds source | Editable detection | Replace | Insert | Undo | Clipboard | Status | Surroundings by range (retired, M10a) | Collapsed caret |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Gmail in Chrome — reading pane | `com.google.chrome` | Chromium | `AXEnhancedUserInterface` | **yes** (passive read answered with text, `glint-traces.json`) | `AXSelectedText` | `AXBoundsForTextMarkerRange` | `role` (`AXGroup` → read-only) | not tested | not tested | not tested | not tested | **reads** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Gmail in Chrome — compose box | `com.google.chrome` | Chromium | `AXEnhancedUserInterface` | **yes** (passive read answered with text, `glint-traces2.json`) | `AXSelectedText` | `AXBoundsForTextMarkerRange` | `role` (`AXTextArea` → editable) | **works** | **works** (2026-09-24) | **works** (2026-09-26) | **intact** | **replace and insert work** (2026-09-24) | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Gmail in Arc | `company.thebrowser.browser` | Chromium | `AXEnhancedUserInterface` | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | **deferred to the end of v1** (owner, 2026-09-26) — inherits Chrome, unmeasured | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Gmail in Brave | `com.brave.browser` | Chromium | `AXEnhancedUserInterface` | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | **deferred to the end of v1** (owner, 2026-09-26) — inherits Chrome, unmeasured | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Gmail in Edge | `com.microsoft.edgemac` | Chromium | `AXEnhancedUserInterface` | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | **inherits Chrome — assumption, unmeasured** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Slack — message in a channel | `com.tinyspeck.slackmacgap` | Electron | none needed in this run | **yes** (passive read answered with text, `glint-traces.json`) | `AXSelectedText`, else `text markers` | `AXBoundsForTextMarkerRange` | `role` (`AXGroup`/`AXRow` → read-only) | not tested | not tested | not tested | not tested | **reads, with bounds** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Slack — composer | `com.tinyspeck.slackmacgap` | Electron | none needed in this run | **yes** (passive read answered with text, `glint-traces2.json`) | `AXSelectedText` | `AXBoundsForTextMarkerRange` | `role` (`AXTextArea` → editable) | **works** | **works** (2026-09-24) | **works** (2026-09-26) | **intact** | **replace and insert work** (2026-09-24) | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Notes | `com.apple.notes` | native AppKit | none | **yes** (passive read answered with text, `glint-traces.json`) | `AXSelectedText` | `AXBoundsForRange` | `role` (`AXTextArea` → editable) | **works** | **works** (2026-09-24) | **works** (2026-09-26) | **intact** | **reads, with bounds — but see the latency note** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| TextEdit | `com.apple.textedit` | native AppKit | none | **yes** (passive read answered with text, `glint-traces-03.json`) | `AXSelectedText` | `AXBoundsForRange` | `role` (`AXTextArea` → editable) | **works** | **works** (through the app, 2026-09-24) | **works** (2026-09-26) | **intact** | **read and write both work** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Apple Mail | `com.apple.mail` | native AppKit | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | **not tested — the owner does not use Apple Mail** | not tested | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Safari | `com.apple.safari` | WebKit | none | **yes** (editable fields, `glint-traces-03.json`) | `AXSelectedText` | selection bounds | `role` (`AXComboBox`/`AXTextField` → editable) | **works** | **works** in the search box (by count; one character short of the prediction); text field not written | not tested | not tested | **replace and insert work** (2026-09-24) | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Notion | `notion.id` | Electron | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| VS Code | `com.microsoft.vscode` | Electron | `AXManualAccessibility` | **no** on 2026-09-24 (its text area answered nothing); **yes** on 2026-09-26 in the same process — its accessibility state changed, most likely screen-reader mode (unconfirmed) | menu Copy (hotkey only) | selection bounds | `role` (`AXTextArea` → editable) | lands; cannot be verified — ends in the paste notice (seen 2026-09-26) | replaced the selection (2026-09-24); refusal built in `bfb2f0c`; 2026-09-26: owner saw it work, capture shows no refusal — **open** | not tested | **intact** (2026-09-26) | **Replace works, with the paste notice; Insert open; spark depends on VS Code's accessibility state** (2026-09-26) | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Claude (desktop) | `com.anthropic.claudefordesktop` | Electron | `AXManualAccessibility` (from 2026-09-23) | **yes** | `AXSelectedText` | pointer (no selection rectangle) | `role` (`AXTextArea` → editable) | **works** | **works** | not tested | not tested | **replace and insert work** (2026-09-24) | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Messages | `com.apple.mobilesms` | native AppKit | not tested | not tested | not tested | not tested | not tested | **works** (owner report, no capture) | **works** (owner report, no capture) | not tested | not tested | **works — owner report, 2026-09-26; no capture or export** | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Pages | `com.apple.iwork.pages` | native AppKit | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |
| Word | `com.microsoft.word` | native AppKit | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | not tested | TODO (M5, OWNER-CHECKS item 62) | TODO (M5, OWNER-CHECKS item 63) |

Notes on the table itself:

- The `Kind` column is the expectation taken from `PLAN.md` §2.3/§4.6, not a measurement. The `front` probe (§7) prints the evidence; correct the cell if it disagrees.
- The `Spark` cell is filled **from M2 onward**, when the app exists and actually shows a spark. In M0 there is no spark to observe: the evidence is the `watch` output (§7) — whether a selection in that app produces a readable selection without explicit invocation — and the honest M0 value is `not tested` unless a `watch` run is recorded in the app's §5 note.
- The `row` command (§7) prints eleven cells and does **not** include `Spark`; it was written before this column existed. Insert the `Spark` cell by hand, after `AX prep`, before pasting the row into this table. Its first cell carries the **application's** own name (`Google Chrome`), not the label used here (`Gmail in Chrome`) — edit it in the same pass (§7 step 12).
- Arc, Brave and Edge are Chromium and are expected to inherit the Chrome row. Append one row each, directly under Gmail in Chrome, as soon as Chrome is characterised — inheritance is an assumption until a run says otherwise.
- M0 accepts the table filled for the first seven rows (`PLAN.md` §7, M0). Messages, Pages, Word and TextEdit may stay `not tested` until M2.
- **The `Bundle ID` column is load-bearing, not decoration.** It was added on 2026-09-21 so that §1 rule 3 — "`AppProfiles` … is generated from this table" — could be checked rather than asserted. `MatrixParityTests` reads this file from disk and fails when a row's `Kind` disagrees with the family the code resolves, when the code classifies a bundle ID that has no row here and is not declared in `AppProfiles.inheritedWithoutMeasurement`, or when a profile carries app-specific insertion behaviour without a row to justify it. Before it existed the two had drifted both ways: the code classified Figma and Spotify, which Glint has never opened, and this table carried Messages, Pages and Word, which had no profile at all.
- **The two columns M5 added** — `Surroundings by range` (does the text around a selection or caret attach, DESIGN.md decision 89; **retired in M10a**: the owner chose D1 on 2026-11-18 — no document text beyond the selection is read or sent — so the column records nothing any more, its cells are kept as history, and OWNER-CHECKS item 62 is superseded) and `Collapsed caret` (at a bare caret, does the explicit read skip menu-Copy and ⌘C, decision 90) — are filled by the owner's checks, OWNER-CHECKS items 62 and 63. Expected, to confirm or correct: Notes and TextEdit — both sides attach in Edit and in Compose, and a caret posts no ⌘C; Gmail compose, Slack composer — Edit attaches only if the range reads back (Slack: Q5), Compose never; Apple Mail — Edit as Notes if the range reads back, Compose never, a caret still runs Edit ▸ Copy and ⌘C. `MatrixParityTests` reads only the first three cells of a row, so the new columns change nothing it checks.
- **The Inspector is how these cells get filled from M2 onward.** Settings › Advanced → `Open Inspector` records every read — including the refusals, which are silent on screen by design (`PLAN.md` §4.6 step 5) and were otherwise visible only in a `log stream` capture. It shows the front app, the role and subrole, whether the element was editable, which strategy answered, how much was selected, the bounds source and the anchor, and how long the read took against the 80 ms budget — and, since M5, whether a trusted caret skipped menu-Copy and ⌘C (`Trusted caret`: skipped, not trusted, or not asked — `ReadTrace.trustedCaret`, DESIGN.md decision 90), which before was only the `access.read` log line. `Export…` writes the lot as JSON: since M5 an object, `{"actions": […], "reads": […]}` — `reads` is the array an export held before, and `actions` the lines the window's `Actions` section shows (`actions.json`'s source, when it was read, each problem by JSON path, and what a run found since), which name paths, keys and counts and never a value of the file's (`TraceRing.exported(actionsReport:)`, `Copy.Actions.reportLines`). What it writes is structure only — there is no field on a trace that can hold selected text or a window title, which is what makes an export safe to attach to an issue (`Inspection.swift`, and the tests that assert it end to end).
- A row that reads `not tested` when the app has actually been exercised is worse than an empty table, because §1 rule 3 makes this file the source `AppProfiles` is written from. Two duplicate rows — a second Notes and a second TextEdit, both all-`not tested` — were removed on 2026-09-21; they contradicted the measured rows above them, and a reader going top-down would have taken the later one.
- TextEdit is not in the manual matrix of `PLAN.md` §8, but `PLAN.md` §4.7 puts it in the AX-set allow-list ("Mail.app/Notes/TextEdit: AX set allowed"). Since `AppProfiles` is generated from this table (§1), that allow-list entry would otherwise ship unverified, so the app gets a row — to be filled at the latest in M2, when the allow-list is written.
- Gmail is tested **in a Chromium browser**, which is the primary target. Gmail in Safari is a separate case and belongs in the Safari row's note, not in the Gmail row.

## 4. Test surfaces

Each app is tested on two surfaces so Read mode and Edit mode are both covered. Use exactly these; if an app needs a different surface, record which one you used.

| App | R — read-only surface | E — editable surface |
|---|---|---|
| Gmail in Chrome | A received message in the reading pane | The compose box of a new draft addressed to yourself |
| Slack | A message in **a DM to yourself, never a shared channel**, containing a line break and an @mention | The message composer of that same self-DM |
| Apple Mail | A received message in the reading pane | The body of a new draft addressed to yourself |
| Notes | A note in a locked-scrolled position, not in edit focus | The body of a scratch note |
| Safari | A paragraph on a plain article page | A `contenteditable` field or a `<textarea>` on a test page |
| Notion | A paragraph in a read-only shared page | A paragraph block in a scratch page |
| VS Code | A selection in a file opened read-only | A selection in a scratch file |
| Messages | A received message in the transcript | The message input field |
| Pages | A paragraph in a document with editing off | A paragraph in a scratch document |
| Word | A paragraph in a protected/read-only document | A paragraph in a scratch document |
| TextEdit | A paragraph in a document opened with Format ▸ Prevent Editing (or a locked file) | A paragraph in a scratch document |

Never use real, confidential or personal content. Drafts addressed to yourself, scratch files and throwaway notes only — the spikes print selection lengths and text prefixes to the terminal. In Slack the surface is a DM to yourself for a second reason: a paste into the composer can **send** (Q11), and a sent message in a shared channel is visible to other people and cannot be taken back.

## 5. Per-app notes

One short block per app, added when the row is filled. Keep it factual and dated. Template:

```
### <App> — tested <YYYY-MM-DD>
Versions: <app version> · macOS <version/build> · <browser/Electron version if relevant>
Surfaces: R = <what was selected>, E = <what was selected>
Findings: <what failed, what the workaround was, anything the row cannot express>
Fixtures: Tools/fixtures/<file>.json
Quirks observed: Q1 confirmed, Q4 not reproduced, …
```

(No blocks yet — nothing has been tested.)

## 6. Known quirks to confirm

Every statement below is a **hypothesis** carried over from `PLAN.md` §2.3 and §4.7. They are written so a run can falsify them. All are **UNCONFIRMED** on this machine. Do not treat any of them as fact in code or docs until the status changes here, with a date and the observed output.

| ID | Testable statement | Confirm with | Falsified if | Status |
|---|---|---|---|---|
| Q1 | Chromium browsers **ignore `AXManualAccessibility`**. Selected text in web content is unreadable until a client sets `AXEnhancedUserInterface = true` on the *application* element, and the tree needs roughly **2 s** after that before reads succeed. | With the selection already made in Chrome: `read --delay 3` with no prep (expect empty) → `prepare --mode manual --app "Google Chrome"` → `read --delay 3` (expect still empty) → `prepare --mode enhanced --app "Google Chrome"` → then the delay ladder, run back to back from the terminal: `read --app "Google Chrome" --delay 0`, then `--delay 0.5`, `1`, `2`, `3`. The `--app` is not optional on the ladder: without it the terminal is the frontmost app at the short rungs and the spike refuses the read for that reason alone (§7 step 3), which is a false negative, not a Chromium result. Record the shortest delay that works. | Reads succeed with no prep, or with `manual`, or reliably at a delay under 0.5 s. | UNCONFIRMED |
| Q2 | Leaving `AXEnhancedUserInterface` on has **side effects on window managers** (Rectangle turns it off before resizing), so Glint must be able to unset it and must say so where it is turned off: Settings › Advanced's preparation switch, whose line reads "Some window managers behave better with it off" (M6a, D11). | `prepare --mode enhanced --app "<name>"`, then move/resize windows with the user's window manager and observe; `prepare --mode none --app "<name>"` and record the read-back. An unreadable read-back does not fail this check (Q12): where the attribute answers nothing, confirm the clear **behaviourally** instead — a `read --app "<name>"` that returned text before the clear and returns none after it. An already-built tree may survive until the app quits, so record that outcome as a finding rather than as a failed clear. | Window management behaves identically with the flag on, and the flag can be cleared cleanly. | UNCONFIRMED |
| Q3 | **Electron** apps expose nothing over AX until `AXManualAccessibility = true` is set on the app element (supported since Electron 23), and this is the *only* preparation they need. | In Slack/Notion/VS Code: `read --delay 3` before prep (expect empty) → `prepare --mode manual --app "<name>"` → `read --delay 3`. The evidence for the preparation is the read that now returns text, **not** the attribute: its read-back is expected to answer nothing (Q12), and a `prepare` read-back of `attributeUnsupported` is therefore not a failed prep. | Reads work without prep, or still fail after `manual` prep. | UNCONFIRMED |
| Q4 | Electron apps **flatten text**: line breaks are lost, and inline chips (mentions, emoji, custom elements) are returned as `U+FFFC` OBJECT REPLACEMENT CHARACTER. | In Slack, select a message with a line break and an @mention, then `read --codepoints`; compare the newline count and `U+FFFC` count with what is on screen. | Newlines survive and the mention comes back as its text. | UNCONFIRMED |
| Q5 | Electron's **`AXSelectedTextRange` is off by one**, so a range-based read or a caret move computed from it lands one character wrong. | `editable` prints the range; `read --range` fetches `kAXStringForRangeParameterizedAttribute` for that exact range and diffs it against the selected text. | The substring for the reported range matches the selection exactly. | UNCONFIRMED |
| Q6 | **Slack refuses selection bounds** — no AX bounds source answers — so the spark must be anchored at the mouse-up point (§4.6 step 7). | `bounds` in Slack on surface R and E; record which sources error or return a zero/oversized rect. | Any AX bounds source returns a rect that matches the selection on screen. | UNCONFIRMED |
| Q7 | **Web areas** (Chromium *and* WebKit) expose the selection through `AXSelectedTextMarkerRange` + `AXStringForTextMarkerRange` + `AXBoundsForTextMarkerRange`, **not** through `AXSelectedText`. | `read --verbose` and `bounds` in Safari and in Chrome; check that `AXSelectedText` is empty/absent while the marker chain returns the text and a usable rect. | `AXSelectedText` alone returns the full selection in both browsers. | UNCONFIRMED |
| Q8 | Setting **`kAXSelectedTextAttribute` can report success and change nothing** (named suspects: Google Docs, VS Code, Pages), so a write counts as successful only after a read-back match. | `axset --text "<sentinel>"`, which prints the API result *and* the read-back separately. Google Docs has no row in §3 and no surface in §4, so the suspicion against it stays untested until one exists; of the three named suspects only VS Code is in the M0 set (Pages may stay `not tested` until M2, §3). | The API result and the read-back agree in every app tested. | UNCONFIRMED |
| Q9 | **`AXObserver` selection-changed notifications are unreliable**, which is why detection is event-based (§4.6 step 1). | Not measurable with this spike: `watch` polls, and `--observer` prints a warning and is ignored — an `AXObserver` needs a run loop in an app bundle. The comparison (AX notifications vs mouse-up/key-up events, ~20 selections) is made by `SelectionObserver` in M2. Until then `watch` output only shows which selections the polling path sees at all. | Notifications arrive for every selection change, in every tested app. | UNCONFIRMED — deferred to M2 |
| Q10 | Some Electron apps **read the pasteboard lazily**, so a fixed-delay clipboard restore can race the paste and the app ends up pasting the *previous* clipboard contents. Receipt-based restore (§4.7) is required. | `paste --restore receipt` and, separately, `paste --restore fixed=100ms`, each with a clipboard sentinel; record whether the sentinel text ever appears in the app. | The sentinel never lands in the app even with the shortest fixed delay. | UNCONFIRMED |
| Q11 | Text pasted into the **Slack composer that ends in a newline sends the message**, so the inserter must strip trailing newlines before writing (`PLAN.md` §4.7, Slack profile). | On surface E of the **self-DM** (§4): `paste --text $'GLINT-PASTE\n'`. The spike passes `--text` through verbatim, so `$'…'` (zsh/bash) is what produces a real trailing newline; `"…\n"` would write a literal backslash-n. | The newline stays in the composer as a line break and nothing is sent. | UNCONFIRMED |
| Q12 | The preparation attributes **cannot be verified by reading them back** on the two app classes that need them: `AXManualAccessibility` is write-only in Electron (the set succeeds, the read returns `attributeUnsupported`), and Chromium is not obliged to implement the `AXEnhancedUserInterface` getter, so a read there may answer nothing either. This is why the `AX prep` cell is stated with `row --prepared …` (§7) instead of being inferred from a read. | In Slack: `prepare --mode manual --app "Slack" --wait 1`, then `probe --app "Slack"` — record what the `preparation already set on this app` section reports. In Chrome: `prepare --mode enhanced --app "Google Chrome" --wait 2`, then `probe --app "Google Chrome"`. | Both attributes read back the value that was just written, in the app class that needs them. | UNCONFIRMED |
| Q13 | **IME composition.** While an input method holds uncommitted (marked) text, `AXSelectedText` returns part of it, so a read would take half-typed text as the user's selection. Native text views and WebKit report the composition as `AXTextInputMarkedRange` (length above zero — with nothing marked `NSTextView` answers `{document length, 0}`); Chromium and Electron report nothing, and an editing `NSTextField` answers on a cell that does not carry it. A ⌘V mid-composition: `NSTextView` commits the mark and pastes after it; Chromium most likely swallows it (Glint's read-back then reports it unconfirmed). | §7 step 9, and `aRealCompositionIsVisibleToAccessibility` (`Tools/ax-tests.sh`) | The guard reads a composition where the app reports none, or misses one it reports | **RESEARCHED 2026-09-24** — docs, SDK headers, WebKit and Chromium source, and in-process probes of `NSTextView` (§8). No live input method yet; the reader's guard is built on these facts. |
| Q14 | **A drag that pans — a map, a canvas — makes a spark appear on release, though nothing was selected.** Reported by the owner on 2026-10-04 ("I was on a map, clicked and dragged to move across it, then the Glint icon appeared on release"); which app or site is not yet known. A drag over 4 pt is a selection gesture to the observer (PLAN §4.6 step 1), so the passive read runs, and three paths end in a spark: **(a)** on a heavy page the read exceeds its 80 ms budget, and the spark shows on the gesture alone **by design** (§4.6 step 4, `SparkDecision`'s `.budgetExceeded` arm); **(b)** the app's profile is `gestureOnlySpark`, so no read is taken at all; **(c)** the read returns a **stale selection** — text still selected elsewhere in the page, e.g. an address in a side panel. | Repeat the pan with the Inspector open (Settings › Advanced › `Open Inspector`): its newest row names the strategy, the character count and whether the budget ran out — `budget exceeded` is (a), no read is (b), a non-zero count is (c). | Every pan, in every app tried, shows no spark. | **UNCONFIRMED** — open bug. If (a): a budget-exceeded drag needs a second signal before it may show a spark (a selection change since mouse-down, or the read finishing late with text). If (c): the read must be of a selection the gesture made, not one already there. |

When a quirk is confirmed or falsified, change `UNCONFIRMED` to `CONFIRMED <date>` or `FALSIFIED <date>`, and paste the one line of evidence into the app's note in §5. If a confirmed quirk changes a default in `PLAN.md` §4.6/§4.7, say so explicitly in the note — the plan is updated by the implementing session, not by this file. Q1 and Q2 also feed the decision in §8, which is where the Chromium outcome is written down.

## 7. Running the matrix against the app (M2 onward)

**Use this for M2. §7a below is the M0 spike**, which is still the right tool for
probing an app without the app running, or for measuring one attribute at a time — but
it cannot answer the `Spark` column, because only Glint decides whether a spark appears
(`SparkDecision.decide` [Access]). From M2 the matrix is a record of what *the app*
does, so the app is what runs it.

### Before you start

1. **Glint must have Accessibility.** System Settings › Privacy & Security ›
   Accessibility. The grant belongs to the signed `Glint.app`, and it survives rebuilds
   because the bundle is signed with a stable identity (PLAN §4.11) — but not an
   identity change.
2. **Run the current build**: `Tools/run.sh`. Never `open Glint.app`; it activates the
   running instance instead of relaunching, which has already cost this project a full
   round of testing against a five-hour-old process.
3. **Open the Inspector**: the menu bar's `Open Glint` → Settings › Advanced → `Open Inspector`. Leave it on a second
   display if you have one, or beside the app under test. It records every read,
   including the ones that refuse — and a refusal is silent on screen by design
   (PLAN §4.6 step 5), so this window is the only place one is visible.
4. **Put a clipboard sentinel in place**: copy the literal string `GLINT-SENTINEL-1`
   from anywhere. Every `Clipboard` cell is "is the sentinel still there, unchanged".

### Per app, per surface

Each app is tested on two surfaces, **R** (read-only) and **E** (editable); §4 fixes
which ones. For each:

| Step | What to do | Fills |
|---|---|---|
| 1 | Select the test text with the mouse and let the pointer rest. | — |
| 2 | **Did a spark appear?** Note it before touching anything else. | `Spark` |
| 3 | Read the newest row in the Inspector. It gives the role, the subrole, whether the element was editable, which strategy answered, how many UTF-16 units were selected, the bounds source and the anchor — and the read's cost against the 80 ms budget. | `Read strategy`, `Bounds source`, `Editable detection`, `Kind` |
| 4 | Click the spark (or double-tap ⌥) and send any prompt. The engine is faked until M3, so this costs nothing. | — |
| 5 | On the **E** surface press **⏎**. Did the text change to the answer? Then **⌘Z** — did the app undo it in one step? | `Replace`, `Undo` |
| 6 | Select again, press **⌘⏎**. Did the answer land *beside* the selection rather than over it? A refusal here with "Glint can't insert beside your selection here" is a **result, not a failure**: the app reports no usable `AXSelectedTextRange` — none at all, or an empty one while text is selected (VS Code's editor). Gmail compose and the Slack composer were once expected to refuse; both insert (2026-09-24). Record it. | `Insert` |
| 7 | Check the clipboard still holds `GLINT-SENTINEL-1`. | `Clipboard` |
| 8 | On the **R** surface, only steps 1–4 apply; `Replace`/`Insert`/`Undo` are `n/a`. | — |
| 9 | **IME composition** (§6 Q13), on the **E** surface. No input source is needed: on the Swedish layout the **´** and **¨** keys are dead keys, and pressing one leaves an uncommitted, underlined mark in the field. Put the caret in the field, press **´** — an underlined ´ appears and waits — and double-tap ⌥ **straight away**: ⌥ alone does not end the mark, but any other key (an arrow, a letter) commits it and the test is gone. The Inspector's newest row should read **Input method composing: yes**, and the popover opens with nothing selected. Send a prompt and press ⏎ (Compose inserts at the caret): note what became of the ´. | §6 Q13 |

### When something does not happen

The Inspector's row is the first place to look, and it distinguishes the cases that
look identical from outside:

- **No spark, and no row at all** — the gesture never reached Glint. The spark is
  paused, or Accessibility is not granted, or the app suppresses the mouse-up.
- **No spark, and a row saying `refused`** — a guard fired. The refusal names which:
  `secureInput`, `secureField`, `excludedApp`, `ownWindow`, `notTrusted`.
- **No spark, and a row with 0 units selected** — the read answered in budget and found
  nothing. This is correct behaviour (PLAN §4.6 step 4) and usually means the app does
  not expose the selection through the strategies we allow passively.
- **A spark, and a row saying the budget was exceeded** — the app is slow on first
  touch, which is expected (Notes measured 183 ms and 304 ms). The read happens again
  on click.

Export the session with `Export…` when a row surprises you and attach it to the note in
§5. The export is structure only — there is no field on a trace that can hold selected
text or a window title — so it is safe to paste anywhere.

### Filling the table

Write the result into §3 **as you go**, not afterwards from memory. `MatrixParityTests`
(GlintAccess) reads this file and fails when a row's `Kind` disagrees with the family
the code resolves, so a corrected `Kind` cell here is a failing test until
`AppProfiles` agrees with it — which is the point: §1 rule 3 says the profiles come
from this table.

## 7a. How to test an app with the M0 spike

`Tools/spike-ax.swift` is the standalone M0 spike. It is not part of the app target and is run straight from the Command Line Tools toolchain, as a script or compiled:

```
swift Tools/spike-ax.swift <command> [flags]                        # ~1 s slower to start
mkdir -p Tools/build && swiftc -O -o Tools/build/spike-ax Tools/spike-ax.swift
Tools/build/spike-ax <command> [flags]
```

The command names below are the contract this document expects. If the spike gains, renames or drops a command, update this section in the same commit so the runbook stays runnable. Three things about the table are worth knowing before you read it:

- `front`, `read`, `bounds` and `editable` are **aliases of one `probe` command**. Each prints the same one-shot report on the current selection; they are listed separately because each one fills a different column. Running all four in a row only repeats the same output.
- The spike acts on the **frontmost** application unless `--app "<name>"` or `--pid N` is given, and it refuses to read when the frontmost app is the terminal running it (Terminal and iTerm are on the exclusion list; exit code 3). That refusal compares the terminal against the **resolved target**, so a read naming another app with `--app`/`--pid` is not refused while the terminal stays in front. Every command therefore takes `--delay S`: type the command, press Return, switch to the app and make the selection while the countdown runs. `paste` defaults to `--delay 3`; everything else defaults to 0.
- `paste` and `insert` are the exception: they always act on whatever is **frontmost when the countdown ends** and ignore `--app`/`--pid`, because the ⌘V is posted to that process and a keystroke sent to a background app routes nowhere useful. The spike re-checks the front application after its setup and refuses (exit 3, nothing typed) if it changed. Adding `--app "Slack"` to a paste therefore buys nothing and, if Slack is not in front, produces a refusal rather than a targeted paste.

### Before you start

The Accessibility grant belongs to the process that runs the spike, and a script has no bundle identity of its own: macOS attributes the trust to the responsible process, which here is **the terminal application** — Terminal.app or iTerm. Grant it once in **System Settings › Privacy & Security › Accessibility**, then run `doctor`; it prints both `AXIsProcessTrusted()` and the host app it is asking about. If `doctor` says "not trusted" while the toggle looks on, reset the entry with `tccutil reset Accessibility <terminal bundle id>` (`com.apple.Terminal`, `com.googlecode.iterm2`) and grant it again. From M1 on the same grant belongs to the signed Glint bundle instead, and an identity change resets it (`PLAN.md` §2.3, §4.11).

The spike never raises the system permission dialog; it only tells you what to click.

| Command | Does | Fills |
|---|---|---|
| `doctor` | Prints `AXIsProcessTrusted()`, the host application it is asking about, secure-input state and macOS version. Run it first, and again whenever the grant may have moved: the grant belongs to whatever process runs the spike — the terminal app for this script, the signed Glint bundle from M1 on, where an identity change resets it. | prerequisite |
| `front` | Prints the front app's name, bundle id, pid and the evidence for its kind (AX role of the web area, presence of an Electron/Chromium framework in the bundle). | Kind |
| `prepare --mode none\|manual\|enhanced [--wait S] [--app "<name>"]` | Sets `AXManualAccessibility` (`manual`) or `AXEnhancedUserInterface` (`enhanced`) on the app element, or clears both (`none`), and prints the API result, the elapsed time and **the attribute read back** after `--wait S` seconds. The read-back is expected to answer nothing on the two app classes that need preparation — `AXManualAccessibility` is expected to be write-only in Electron, and Chromium need not implement the `AXEnhancedUserInterface` getter — so `attributeUnsupported` there is not by itself a failed preparation. That expectation is a hypothesis, not a result: it is Q12, and it is UNCONFIRMED like the rest of §6. | AX prep |
| `read [--delay S] [--verbose] [--codepoints] [--range] [--full]` | Runs the passive strategy chain (§4.6 step 3) and prints which strategy returned text, the length, the first 80 characters and a stats line with the newline, `U+FFFC` and non-ASCII counts (always, no flag needed). `--verbose` additionally lists every attribute name on the focused element and on the web area, which is the per-attribute evidence for Q7. `--codepoints` adds a codepoint dump of the selection (Q4). `--range` fetches `kAXStringForRangeParameterizedAttribute` for the reported `AXSelectedTextRange` (UTF-16 offsets) and diffs it against the selected text (Q5). `--full` prints the whole selection instead of the first 80 characters. Runs the **passive** chain only: menu-Copy and ⌘C (§4.6 step 3, explicit invocation only) are not implemented in this spike — no command sends either — so those two `Read strategy` values can only be filled by hand. | Read strategy |
| `bounds` | Tries every AX bounds source in order and prints each rect or the error, then the chosen source. When none answers it prints `none` and says that the app would fall back to the mouse-up point; the spike does not itself record mouse-up points, so write `mouse point` or `window centre` into the cell according to the invocation path (§2). | Bounds source |
| `editable` | Prints `AXUIElementIsAttributeSettable(kAXSelectedTextAttribute)`, role, subrole, editable-ancestor/web hints, and the mode it would classify. | Editable detection |
| `snapshot [--out PATH] [--with-text]` | Dumps the focused element and its ancestor chain as JSON, for the strategy-chain unit tests in M2. The default path is `Tools/fixtures/<app>.local.json` (git-ignored) and the text is redacted unless `--with-text` is passed. Use `--out Tools/fixtures/<app>-<R\|E>.json` for a fixture you intend to commit, and read it before committing. | evidence |
| `axset --text "<s>"` | Attempts `kAXSelectedTextAttribute` and prints the API result and the read-back separately. Primary name: `replace`. | Replace |
| `paste --text "<s>" [--restore receipt\|fixed=Nms] [--delay S]` | Runs the full insertion pipeline: pasteboard snapshot, transient types, ⌘V posted to the source pid, restore, read-back. Prints whether the read-back matched and whether the clipboard sentinel survived. Menu-Paste is a profile alternative in `PLAN.md` §4.7 but is not implemented here; if you test it by hand, fill the cell by hand. | Replace, Clipboard |
| `insert --text "<s>" [--below]` | `paste --insert`: caret move to the selection end, then paste; `--below` prefixes a newline. | Insert |
| `watch [--interval S]` | Polls the frontmost app and prints a line whenever the selection changes (app, role, editable, strategy, chars, bounds source, text); Ctrl-C prints a summary. This is the M0 evidence for the **Spark** column: it shows whether a selection in that app is readable without explicit invocation. `--observer` is accepted but ignored (the spike polls; see Q9). | Spark, Q9 |
| `row [--surface R\|E] [--prepared none\|manual\|enhanced] [--delay S] [--app "<name>"]` | Runs the probe once (`front`, `read`, `bounds`, `editable`) over the current selection and prints a ready-made Markdown row. It does **not** change preparation: run `prepare` first, then record the preparation **you** set with `--prepared` — without it the cell comes from a read of the app element, which Chromium and Electron are not obliged to answer (Q12), and the spike then marks the cell as not evidence. `--prepared enhanced` prints `AXEnhancedUserInterface (+?s)`; replace `+?s` with the shortest delay from the step 6 ladder. `--app` must name a **running** application (bundle id, exact name, or a substring of the name) and it also selects the app the probe reads, so it is not a free-text label: the matrix labels of §3 that are not application names ("Gmail in Chrome", "Apple Mail", "VS Code") match nothing and exit 4. Run it with the target app frontmost and no `--app`, and edit the first cell to the matrix label by hand. The printed row has eleven cells and no `Spark` cell (§3). | the matrix row |

### Order to run

Per app, once for surface **R** and once for surface **E** (§4):

1. `doctor` — stop if Accessibility is not granted (see **Before you start**) or if secure input is on.
2. Put a clipboard sentinel in place: copy the literal string `GLINT-SENTINEL-1` from anywhere. Every later check of the Clipboard column is "is the sentinel still on the clipboard, unchanged".
3. Bring the app to the front and select the test text. Every command below is run with `--delay 3` from the terminal: press Return, switch back to the app and leave the selection alone while the countdown runs. The spike refuses to read when the terminal is frontmost. `--delay` is the countdown for **switching apps**, not a post-preparation wait: when you need to read an app while the terminal stays in front — the delay ladder of step 6 is the case that needs it — name the app with `--app`/`--pid` instead, and use `prepare --wait S` for the attribute read-back.
4. `front` — confirm the expected kind.
5. `read` **with no preparation**. Record the result even (especially) when it is empty: this is what decides whether the app needs preparation at all, and it is the evidence for Q1/Q3.
6. Only when step 5 read nothing (Chromium and Electron; a native AppKit app that already answered needs no preparation and its `AX prep` cell is `none`) — `prepare --mode <the app's expected mode> --app "<name>"`, then the delay ladder, with the selection still in place in the app: `read --app "<name>" --delay 0`, then `--delay 0.5`, `1`, `2`, `3`, until one succeeds. `<name>` is the application's own name or bundle id (`Google Chrome`, `Slack`, `Code`), never the matrix label of §3. Keep `--app` on every rung and stay in the terminal while you run them: without it the terminal is the frontmost app at the short rungs and the spike refuses the read for that reason alone, which measures the guard rather than the tree build. The `0.5` rung is not optional either: Q1 is falsified by reads that work reliably under 0.5 s, so a ladder that skips it cannot answer the question it exists for. Run the rungs back to back right after `prepare` — the rung is a wait *inside* the read command, so typing time between them is added to what the app has actually had. Record the mode and the shortest working delay as `AXEnhancedUserInterface (+2s)`.
7. `bounds`, then `editable`, then `snapshot`.
8. Surface E only — `axset --text "GLINT-AXSET"`: record the API result *and* the read-back (Q8). Undo by hand.
9. Surface E only — `paste --text "GLINT-PASTE"`: record the read-back, then check the clipboard sentinel. **If the paste fails, do not run it again automatically** — investigate first; a retry after the restore would paste the sentinel, and in real use the user's previous clipboard (`PLAN.md` §11). In Slack this step writes into a message composer: keep to the self-DM of §4, and run the trailing-newline variant of Q11 (`--text $'GLINT-PASTE\n'`) only there, because it is expected to **send** the message.
10. Surface E only — press **⌘Z by hand** in the app and record whether one press restores the original text. Undo is a human observation; the spike does not press it.
11. Surface E only — `insert --below --text "GLINT-INSERT"`, then undo by hand.
12. `row --surface <R|E> --prepared <none|manual|enhanced> --delay 3`, with the target app frontmost and no `--app`: the first cell then carries the application's own name. `--prepared` states the preparation **you** set in step 6; without it the cell comes from a read that Chromium and Electron do not answer (Q12) and the spike marks it as not evidence. Then edit the first cell to the matrix label of §3 (`Google Chrome` → `Gmail in Chrome`) and insert the `Spark` cell by hand after `AX prep` (the printed row has eleven cells, §3), in the same edit, before pasting the row into §3 in place of the app's `not tested` row.
13. Fill the write-side cells (Replace, Insert, Undo, Clipboard, Status) by hand from steps 8–11 — `row` only covers the read side — and the `Spark` cell from a `watch` run, or leave it `not tested` until M2.
14. Add the §5 note with versions, surfaces and findings, and update any quirk in §6 that this run confirmed or falsified.
15. Only if you prepared the app in step 6 — `prepare --mode none --app "<name>"`: clear both preparation attributes and record the read-back (Q2). Never end a session with a browser left prepared: `AXEnhancedUserInterface` has side effects on window managers (Q2) and `PLAN.md` §4.6 step 2 requires the app to be able to unset it. For an Electron app the read-back is expected to answer nothing (Q12), so verify behaviourally instead: re-run `read --app "<name>" --delay 0` and record whether it still returns text. An already-built tree may survive until the app quits — that is a finding for the §5 note, not a failed clear. If the spike reports that an attribute was **already true before** your run, another accessibility client set it: record that in the §5 note, because clearing it affects that client until the app restarts.

### What to record

- **Versions**, always: app version, macOS version and build, browser or Electron version where it applies. A row without versions cannot be re-checked later.
- **The exact selection used** (which surface, how long, whether it contained line breaks, chips, or non-ASCII/IME text).
- **Negative results.** "Reads empty without preparation" is the finding that shapes the pipeline; do not leave those cells blank.
- **Shortest working delay**, not just "it worked".
- **Clipboard sentinel state** after every write.
- **Fixture path** for the `snapshot` output.

### Rules while testing

- Never test in a password field, and stop if `doctor` reports secure input on — no spark and no read is the correct behaviour there (§4.6 step 5).
- Menu-Copy and ⌘C are **explicit-invocation** strategies (§4.6 step 3) and are not implemented in this spike at all — no command sends either, and the only synthetic event it posts is the ⌘V of `paste`. If a command ever does a passive ⌘C, that is a bug in the spike, not a result. When you test those two strategies by hand, do it only on an explicit invocation and re-copy the clipboard sentinel afterwards.
- Never run `paste` a second time automatically after a failure (see step 9).
- Never leave a browser prepared after a session: finish with step 15 (`prepare --mode none --app "<name>"`). `AXEnhancedUserInterface` stays on until something clears it, and it affects the user's window manager (Q2).
- In **Slack**, test only in a DM to yourself. A paste whose text ends in a newline sends the message (Q11), and a sent message in a shared channel is visible to other people and cannot be taken back. This is the one quirk in this file with a side effect on someone else.
- Nothing from these runs is stored: no prompts, no results, no selections on disk. `snapshot` fixtures are AX structure and must be reviewed for content before they are committed.
- Re-run the whole matrix at each milestone (`PLAN.md` §8). Browser, Electron and macOS updates silently change these answers.

## 8. Decisions this file must produce

M0 is not accepted on measurements alone. `PLAN.md` §7 (M0) requires **a written decision** on the Chromium spark strategy, and §10 lists it as the last open decision, "decided by the M0 measurements". This section is where that decision is written. One entry, filled in when the Chrome row of §3 is complete.

### D1 — Chromium spark strategy

**Question.** Does Glint keep `AXEnhancedUserInterface = true` on a Chromium browser for as long as it is running, so the spark can behave as it does everywhere else, or is the gesture-only spark (`PLAN.md` §4.6 step 4) the default for Chromium browsers, with the text read only on explicit invocation?

**Inputs** (all from the runs in §7, none of them opinions):

| Input | Where it comes from |
|---|---|
| The shortest delay after `prepare --mode enhanced` at which reads succeed, and whether they succeed *reliably* | Q1, step 6 ladder (`0 / 0.5 / 1 / 2 / 3`, every rung run with `--app "Google Chrome"`) |
| Whether reads stay reliable after a tab switch, in a new window, and after a browser restart — i.e. whether the flag has to be re-set and the tree re-built | repeat step 5–6 after each of those three events, recorded in the Chrome note in §5 |
| What leaving the flag on does to the user's window manager | Q2 |
| Whether the **passive** read fails without preparation, i.e. whether the gesture-only path is needed at all | step 5 on surface R with no preparation, plus a `watch` run |
| Whether the explicit chain (menu-Copy, then ⌘C) produces a usable read on click — the read that option B depends on | **by hand**: with the selection in place, use Edit ▸ Copy in the app, then ⌘C, and check what lands on the clipboard each time; re-copy the sentinel afterwards. The spike implements neither strategy (§2, §7), so there is no command for this input |

**Options**, as `PLAN.md` states them:

| Option | What it means | Cost |
|---|---|---|
| A — enhanced AX permanently | Set `AXEnhancedUserInterface = true` when a Chromium browser becomes frontmost, unset it on quit, when the app is excluded, or when Settings › Advanced's preparation switch is off (§4.6 step 2). Spark behaves as elsewhere. | The window-manager side effects (Q2) are stated on Settings › Advanced's preparation switch, which turns the attribute off for every app at once, and the ~2 s tree build gates the first read. |
| B — gesture-only spark by default | Show the spark on the drag / double-click gesture alone and read the text on click or hotkey (§4.6 step 4); enhanced AX stays off, or becomes an opt-in per-app toggle. | The spark can appear where there is nothing to read; the popover falls back to Ask mode with a one-line notice. |

Option B rests entirely on the explicit read chain (menu-Copy, then ⌘C) returning the selection on click, and that chain **is not implemented in the M0 spike**. Unless the by-hand check in the inputs table above is actually run and recorded, choosing B means choosing an option whose read path has never been exercised on this machine — say so in the Evidence line if that is where you land.

**Decision.**

```
Decided: <YYYY-MM-DD>
Chosen: A | B
Evidence: <one line — the shortest working delay, the reliability result, the Q2 observation,
          and for B the result of the by-hand explicit-chain check (or "untested")>
```

(Undecided as of 2026-09-19 — no measurements exist yet.)

The implementing session mirrors the outcome into `PLAN.md` §10 and the Chromium profile in `Packages/GlintAccess`; this file is not the plan and does not edit it.
