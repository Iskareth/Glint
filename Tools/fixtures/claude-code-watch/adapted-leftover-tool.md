# Claude Code watch — Claude Code 2.1.278

**Glint would accept this Claude Code.**

**Glint adapted to this Claude Code.**

- Signed out (`CLAUDE_CONFIG_DIR` an empty folder): `claude auth status` answered `loggedIn: false` (exit 1).
- No model turn: every line written to Claude Code was one of Glint's local commands or control messages — `/clear` ×3, `/config thinking=false` ×1.

## Read mode (the read-only recipe, through `warm()`)

- Start-up check: the pre-flight `/clear`'s init passed G1.
- Built-in plugins: none listed once `--settings` turned the measured ones off. Learned, with 1 respawn.
- `/config thinking=false`: answered locally (`local_command`), so Glint sends it after every `/clear`.
- Leftover built-in tools: **learned** `EndConversation` into `--disallowedTools` (one respawn); add them to the recipe to save it.
- The init's `skills` 2, `agents` 2, `memory_paths` 0 (counts only).

## Act mode (`discover()` on the act recipe)

- Discovery: passed the act invariant; 4 account connector(s) listed, 3 bindable, 0 other server(s).
- Built-in plugins: none listed once `--settings` turned the measured ones off.

## Capabilities

- What the act recipe relies on (`ActRecipe.measuredCapabilities`): all present.
- Read mode's interrupt receipt (`interrupt_receipt_v1`): present.
- Added since 2.1.323 (allowed): none.
- Gone since 2.1.323: `ask_user_question_unanswered_v1`, `interrupt_requeue_taken_v1`, `interrupt_send_now_v1`, `lifecycle_wakeup_source_v1`, `mcp_call_check_permissions_v1`, `mcp_call_result_not_for_model_v1`, `mcp_read_resource_v1`, `mcp_tool_ui_meta_v1`, `request_marker_lists_v1`, `sdk_mcp_manifests`, `sdk_mcp_tools_list_changed`, `ui_pane_widget_v1`, `ui_surface_v1`, `voice_call_talk_line_v1`, `withdrawn_files_note_v2`.

## init keys Glint does not know (a warning, not a failure)

- None.

## Not checked here

- A model turn, `can_use_tool`, a connector, a hold, an allow or a deny on a real call: the watch never runs one. `Tools/spike-act.py`'s M1 probe covers those, on the owner's say (ENGINES §3.13).
