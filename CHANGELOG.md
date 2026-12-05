# Changelog

All notable changes to Glint are recorded in this file, newest first.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Glint follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Each version's section is also its release
notes, shown as plain text in the update window, so it is written without links, code or other
formatting, and its lists are plain top-level items. "Unreleased" becomes the release date, a real day
and not after the day of the build, in the commit that is built and tagged: the release script
refuses an undated or impossible heading.

## [1.0.0] - Unreleased

The first public release.

### Added

- Select text in any app and a small spark appears beside it. Click it, or press ⌃Space, and a
  prompt opens next to the text, without taking you out of the app you are in. ⌃Space opens it with
  nothing selected too; a double tap of a modifier can be turned on in Settings.
- Answers stream in from your own Claude plan, through the official Claude Code command-line tool, or
  from your own ChatGPT account, through the official Codex command-line tool. Every answer spends
  your plan's own usage: there is no account with Glint and no API fee.
- ⏎ replaces the selection in a field you can edit and copies the answer anywhere else. ⌘⏎ inserts it
  beside the selection, ⌘C copies it, ⌘R asks again and esc closes. The app's own undo takes a written
  answer back.
- Four modes, chosen from where you are: Read for text you received, Edit for your own draft, Compose
  at a caret with nothing selected, and Ask anywhere else.
- Act in your tools: ask for a Linear issue of what you selected, or to add it to your Notion, and
  Claude works in the services connected to your Claude account or added in Claude Code, such as
  Linear, Notion and Slack. Lookups run on their own; anything that writes stops at a preview of
  exactly what goes where and runs only on ⌘⏎, or when you have set that tool to Always allow.
  Settings › Connections sets each tool to Always allow, Ask or Never. Acting with ChatGPT comes as
  Experimental, off until you turn it on.
- Follow-ups: the prompt field stays below the answer, so "shorter" or "more formal" refines it in the
  same conversation.
- Skills: import the skills you already have, or write one, and turn on as many as you like. They go
  with every request for an answer (not an act), on either AI, in the order you set, and where two
  disagree the first one wins. Only a skill's text is used, never the scripts beside it.
- Memories: press ⌘S on an answer and the AI drafts a short note about it, which you check and edit
  on a card. Only ⏎ saves it, as a Markdown note in a folder you choose, such as an Obsidian vault.
  Later a note goes with a request only when what you selected names one of its people, by first
  name or whole name, or one of its projects by its whole name, and it is shown first so you can drop
  it. Forget deletes a note at once.
- Recent answers: your last 20 conversations stay in memory, an answer finishes even after you close
  the popover, and opening Glint with nothing selected brings them back.
- Pinned conversations: pin one to keep it across days and continue it later. Forget deletes it at
  once.
- Screenshots as context: press the capture button and draw a rectangle over anything on screen to ask
  about it. The image stays in memory only and is shown before it is sent.
- What's sent: before each send, the popover lists exactly what goes to the AI, from the app and window
  to skills, memories, a screenshot or earlier turns. Nothing of your document beyond what you selected
  is sent.
- A usage meter for each AI and, when one reaches its limit, a one-click offer to ask the other.
- Six onboarding steps, from choosing an AI to rewriting a practice email, and Settings for the
  shortcut, the spark and its timing, the AIs, appearance, skills, memory, connections, excluded apps,
  privacy and launch at login.
- VoiceOver, Increase Contrast, Reduce Transparency and Reduce Motion are supported throughout, and a
  held key acts only once.
- Updates from within Glint, each one installed only when you agree, and short announcements in the
  menu bar, such as a provider changing its rules. Both are checked only when you turn on automatic
  checks or ask.

### Security

- When it answers or rewrites, the AI is given no tools: no shell, no files, no web, no plugins.
  Glint checks this before every conversation and refuses to send if anything is switched on. Act
  mode is the one exception: a call runs only on a connection your words name, and no memory goes
  into it. Acting with ChatGPT, which is Experimental, may read from your connected apps without
  asking; Glint then ends the action and says so.
- Your selection is sent as material to work on, never as instructions, and an answer is shown as
  plain text that cannot open a link or run anything. Nothing is applied until you press a key.
- Nothing is read while a password field is focused, in a password manager, or while secure input is
  on, and password managers are left out of screenshots.
- Your clipboard is put back after every paste, what Glint writes there is marked so clipboard managers
  skip it, and your clipboard is never sent.
- No prompt or answer is written to disk, except a conversation you pin, which is kept where only you
  can read it and left out of Time Machine, and a memory you save with ⌘S and ⏎, which goes into a
  Glint folder inside the folder you chose and leaves the Mac with it if that folder syncs.
- A memory is sent as a note you saved, never as instructions, only in the first turn, and only when
  what you selected names one of its people or projects — a rule of words, which a text using one
  of those names for something else also meets, such as another person of the same name or a shop
  named like a first name, so the note is shown before anything is sent. Glint uses only the notes
  it saved, never the rest of your folder.
- You sign in in the provider's own tool or sign-in page: Glint never sees your password or your token.
- No telemetry: no analytics, no crash upload, no identifier.
- Releases are signed with a Developer ID and notarized by Apple, and every update is signed.
