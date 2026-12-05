# Claude Code watch — Claude Code 2.1.323

**Glint would accept this Claude Code.**

**Glint adapted to this Claude Code.**

- Signed out (`CLAUDE_CONFIG_DIR` an empty folder): `claude auth status` answered `loggedIn: false` (exit 1).
- No model turn: every line written to Claude Code was one of Glint's local commands or control messages — `/clear` ×3, `/config thinking=false` ×1.

## Read mode (the read-only recipe, through `warm()`)

- Start-up check: the pre-flight `/clear`'s init passed G1.
- Built-in plugins: listed `cc-plugin-new-thing@builtin` before a respawn turned them off. **New since 2.1.323:** `cc-plugin-new-thing@builtin` — Glint learns them on each launch (one respawn); add them to `ClaudeBuiltInPlugins.measured` to save it. Learned, with 1 respawn.
- `/config thinking=false`: answered locally (`local_command`), so Glint sends it after every `/clear`.
- Leftover built-in tools: none listed.
- The init's `skills` 2, `agents` 2, `memory_paths` 0 (counts only).

## Act mode (`discover()` on the act recipe)

- Discovery: passed the act invariant; 4 account connector(s) listed, 3 bindable, 0 other server(s).
- Built-in plugins: none listed once `--settings` turned the measured ones off. **New since 2.1.323:** `cc-plugin-new-thing@builtin` — Glint learns them on each launch (one respawn); add them to `ClaudeBuiltInPlugins.measured` to save it.

## Capabilities

- What the act recipe relies on (`ActRecipe.measuredCapabilities`): all present.
- Read mode's interrupt receipt (`interrupt_receipt_v1`): present.
- Added since 2.1.323 (allowed): none.
- Gone since 2.1.323: none.

## init keys Glint does not know (a warning, not a failure)

- None.

## Not checked here

- A model turn, `can_use_tool`, a connector, a hold, an allow or a deny on a real call: the watch never runs one. `Tools/spike-act.py`'s M1 probe covers those, on the owner's say (ENGINES §3.13).
