//  ActWireFixtures.swift — act mode's stream-json lines, scrubbed (M8).
//
//  GENERATED, then hand-checked and frozen, like WireFixtures. Every section is
//  also a section of `Tools/fixtures/fake-claude-act.jsonl`, byte for byte
//  (`ActFixtureTests.theActFixtureIsActWireFixtures`), so the fake's act modes
//  answer with exactly what these tests parse.
//
//  PROVENANCE is said per section, because it differs (M8's act-mode
//  threat-model review, P14):
//    CAPTURED SHAPE — key names, key order, value types and line order are the
//      permission probe's (2026-10-23, ENGINES §4e L1–L3) or the act-recipe
//      probe's (2026-10-26, §4e L4a–L4c), from `Tools/fixtures/act-probe-*.local.jsonl`
//      (git-ignored), run against the spike's own echo server. Ids, uuids, the
//      cwd, paths, timestamps and every text but the CLI's own sentences were
//      replaced; the echo tool's names became Linear's.
//    DERIVED — not captured on the wire: built from a capture's shape plus what
//      F2–F5 recorded of the connectors (names, status, `source`), or from the
//      SDK source or the docs, as each says. No act has run on a real connector
//      yet (F7 and L4 ran on 2026-10-26 — connectors by `/clear` only, calls on
//      the echo server only; the first live act is the lead's, with the owner
//      present).
//
//  The bound tool is Linear's `save_issue`; its constant input — the frozen
//  `team` and the two model-filled placeholders — is `constantInput`. The
//  `chat*` sections are an act conversation's (M1, 2026-11-12, ENGINES §4e):
//  its init and the lines of a read, a held write and a turn.
//  `cwdPlaceholder` stands for the act's own folder: `fake-claude.sh` writes
//  its real one in its place.

import Foundation

enum ActWireFixtures {
    static let cwdPlaceholder = "/private/var/folders/glint-fixture/T/glint-act-fixture"
    static let serverName = "claude.ai Linear"
    static let toolName = "mcp__claude_ai_Linear__save_issue"
    static let requestID = "cccccccc-0000-4000-8000-000000000001"
    static let toolUseID = "toolu_glint_fixture_1"
    static let constantInput = #"{"description":"description","team":"ENG","title":"title"}"#
    /// The file `spilledToolResult` names: `fake-claude.sh act-spill` writes the real one in its place.
    static let spillPathPlaceholder = "/glint-fixture/config/projects/-private-var-folders-glint-fixture-T-glint-act-fixture/"
        + "44444444-4444-4444-8444-444444444444/tool-results/toolu_glint_fixture_1.json"


    /// DERIVED. The L1 capture's init (2026-10-23, the echo server) with its one server and tool replaced by the
    /// Linear connector's as F2-F5 recorded them, under `--restricted` (no `memory_paths`, F3). The act invariant's
    /// passing case.
    static let actInit: [String] = [
        #"{"type":"system","subtype":"init","cwd":"/private/var/folders/glint-fixture/T/glint-act-fixture","session_id":"33333333-3333-4333-8333-333333333333","tools":["mcp__claude_ai_Linear__save_issue"],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"claudeai"}],"model":"claude-haiku-4-5-20251001","permissionMode":"default","slash_commands":["deep-research","dataviz"],"terminal_slash_commands":["doctor","color"],"apiKeySource":"none","claude_code_version":"2.1.278","output_style":"default","agents":["claude","Explore"],"skills":["deep-research","dataviz"],"plugins":[],"capabilities":["interrupt_receipt_v1","interrupt_cancel_queued_v1","msg_lifecycle_v1"],"analytics_disabled":true,"product_feedback_disabled":true,"uuid":"bbbbbbbb-0000-4000-8000-000000000001","messaging_socket_path":"/tmp/glint-fixture/cc.sock","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required"}"#,
    ]

    /// CAPTURED SHAPE. `/clear`'s answer, the init between them supplied by the mode: `conversation_reset`, then a
    /// local `result` (L7, and every probe `/clear`).
    static let clearAnswer: [String] = [
        #"{"type":"conversation_reset","new_conversation_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000002","session_id":"33333333-3333-4333-8333-333333333333"}"#,
        #"{"is_error":false,"duration_api_ms":0,"num_turns":0,"stop_reason":null,"session_id":"33333333-3333-4333-8333-333333333333","total_cost_usd":0,"usage":{"output_tokens_details":{"thinking_tokens":0},"input_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":0,"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"inference_geo":"","iterations":[],"speed":"standard"},"modelUsage":{},"permission_denials":[],"fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"subtype":"success","result":"","local_command":"clear","type":"result","duration_ms":27,"uuid":"bbbbbbbb-0000-4000-8000-000000000003","queued_turn_count":0,"result_index":0}"#,
    ]

    /// CAPTURED SHAPE (L1 line 7). The act model's call, carrying the act message's constant input.
    static let toolUse: [String] = [
        #"{"type":"assistant","message":{"model":"claude-haiku-4-5-20251001","id":"msg_glint_fixture_1","type":"message","role":"assistant","content":[{"type":"tool_use","id":"toolu_glint_fixture_1","name":"mcp__claude_ai_Linear__save_issue","input":{"description":"description","team":"ENG","title":"title"},"caller":{"type":"direct"}}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":10,"cache_creation_input_tokens":7233,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":7233},"output_tokens":6,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000004","timestamp":"2026-10-23T11:07:04.719Z","request_id":"req_glint_fixture_1","tool_use_meta":[{"id":"toolu_glint_fixture_1","display_name":"Save issue","server_display_name":"claude.ai Linear"}]}"#,
    ]

    /// CAPTURED SHAPE (L4a line 8, 2026-10-26; L4b's the same): the request under Glint's own ask rule - exactly
    /// L4's keys in its order, `decision_reason_type: "rule"`, no `decision_reason`, no `permission_suggestions`.
    /// The echo tool's names replaced by Linear's. The one shape auto may go on (`ActRules.measuredRequestKeys`).
    static let permissionRequest: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000001","request":{"subtype":"can_use_tool","tool_name":"mcp__claude_ai_Linear__save_issue","mcp_server":{"name":"claude.ai Linear","source":"claudeai"},"display_name":"Save issue","input":{"description":"description","team":"ENG","title":"title"},"decision_reason_type":"rule","tool_use_id":"toolu_glint_fixture_1"}}"#,
    ]

    /// CAPTURED SHAPE (L1 line 10): a successful result has no `is_error` key. Text written for this file.
    static let toolResult: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_glint_fixture_1","type":"tool_result","content":[{"type":"text","text":"Created issue ENG-1 (fixture)."}]}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000005","timestamp":"2026-10-23T11:07:04.765Z","tool_use_result":[{"type":"text","text":"Created issue ENG-1 (fixture)."}]}"#,
    ]

    /// CAPTURED SHAPE (L1 lines 12-13): the act model's closing words and the turn's result. Glint never shows
    /// them, and kills the process before they come.
    static let closingText: [String] = [
        #"{"type":"assistant","message":{"model":"claude-haiku-4-5-20251001","id":"msg_glint_fixture_2","type":"message","role":"assistant","content":[{"type":"text","text":"Done."}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":10,"cache_creation_input_tokens":7233,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":7233},"output_tokens":6,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000006","timestamp":"2026-10-23T11:07:06.263Z","request_id":"req_glint_fixture_2"}"#,
        #"{"duration_api_ms":3474,"stop_reason":"end_turn","session_id":"44444444-4444-4444-8444-444444444444","total_cost_usd":0.0166803,"usage":{"input_tokens":18,"cache_creation_input_tokens":7452,"cache_read_input_tokens":7233,"output_tokens":207,"output_tokens_details":{"thinking_tokens":126},"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":7452,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","iterations":[],"speed":"standard"},"modelUsage":{},"permission_denials":[],"terminal_reason":"completed","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"is_error":false,"num_turns":2,"subtype":"success","api_error_status":null,"result":"Done.","type":"result","duration_ms":3587,"uuid":"bbbbbbbb-0000-4000-8000-000000000007","queued_turn_count":0,"result_index":1}"#,
    ]

    /// CAPTURED SHAPE (L2 lines 28-30): after a deny with `interrupt: true` - the rejected result, the CLI's note,
    /// an `error_during_execution` result; then the process exits 1.
    static let denied: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"The user doesn't want to proceed with this tool use. The tool use was rejected (eg. if it was a file edit, the new_string was NOT written to the file). STOP what you are doing and wait for the user to tell you how to proceed.","is_error":true,"tool_use_id":"toolu_glint_fixture_1"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000008","timestamp":"2026-10-23T11:07:13.285Z","tool_use_result":"User rejected tool use","tool_result_meta":[{"id":"toolu_glint_fixture_1","non_execution_kind":"user-rejected"}]}"#,
        #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000009","timestamp":"2026-10-23T11:07:13.286Z"}"#,
        #"{"duration_api_ms":3474,"stop_reason":"tool_use","session_id":"44444444-4444-4444-8444-444444444444","total_cost_usd":0.0166803,"usage":{"input_tokens":18,"cache_creation_input_tokens":7452,"cache_read_input_tokens":7233,"output_tokens":207,"output_tokens_details":{"thinking_tokens":126},"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":7452,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","iterations":[],"speed":"standard"},"modelUsage":{},"permission_denials":[{"tool_name":"mcp__claude_ai_Linear__save_issue","tool_use_id":"toolu_glint_fixture_1","tool_input":{"description":"description","team":"ENG","title":"title"}}],"terminal_reason":"aborted_tools","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"is_error":true,"num_turns":2,"subtype":"error_during_execution","type":"result","duration_ms":3587,"uuid":"bbbbbbbb-0000-4000-8000-000000000010","queued_turn_count":0,"result_index":1,"errors":["[ede_diagnostic] result_type=user last_content_type=n/a stop_reason=tool_use"]}"#,
    ]

    /// CAPTURED SHAPE (L3 line 41), its server renamed and its message rewritten.
    static let elicitation: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000003","request":{"subtype":"elicitation","mcp_server_name":"claude.ai Linear","message":"A test form elicitation.","mode":"form","requested_schema":{"type":"object","properties":{"answer":{"type":"string","title":"Answer"}},"required":["answer"]}}}"#,
    ]

    /// DERIVED FROM THE SDK SOURCE, NEVER CAPTURED (the review's P14): the CLI withdrawing its permission request.
    static let cancel: [String] = [
        #"{"type":"control_cancel_request","request_id":"cccccccc-0000-4000-8000-000000000001"}"#,
    ]

    /// DERIVED FROM THE DOCS (agent-sdk/permissions), NEVER CAPTURED: a status line that names a permission mode.
    static let statusModeChange: [String] = [
        #"{"type":"system","subtype":"status","status":null,"permissionMode":"acceptEdits","uuid":"bbbbbbbb-0000-4000-8000-000000000011","session_id":"44444444-4444-4444-8444-444444444444"}"#,
    ]

    /// DERIVED FROM THE SDK SOURCE, NEVER CAPTURED: an inbound control subtype the act session does not answer.
    static let hookCallback: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000009","request":{"subtype":"hook_callback","callback_id":"glint-fixture","input":{}}}"#,
    ]

    /// DERIVED FROM THE DOCS (mcp, Organization controls on connector tools), NEVER CAPTURED: an organisation's
    /// ask, recognisable only by its literal reason - here added to L4's measured shape.
    static let orgAskPermissionRequest: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000001","request":{"subtype":"can_use_tool","tool_name":"mcp__claude_ai_Linear__save_issue","mcp_server":{"name":"claude.ai Linear","source":"claudeai"},"display_name":"Save issue","input":{"description":"description","team":"ENG","title":"title"},"decision_reason_type":"rule","decision_reason":"Your organization requires approval for this tool","tool_use_id":"toolu_glint_fixture_1"}}"#,
    ]

    /// CAPTURED SHAPE (L4a line 8) for a second call, which L2 (line 27) showed gets its own request.
    static let secondPermissionRequest: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000002","request":{"subtype":"can_use_tool","tool_name":"mcp__claude_ai_Linear__save_issue","mcp_server":{"name":"claude.ai Linear","source":"claudeai"},"display_name":"Save issue","input":{"description":"description","team":"ENG","title":"title"},"decision_reason_type":"rule","tool_use_id":"toolu_glint_fixture_2"}}"#,
    ]

    /// DERIVED. F2's init under the discovery recipe, cut to three connected connectors and one that needs signing
    /// in again, with tools named as research section 3 lists them.
    static let discoveryInit: [String] = [
        #"{"type":"system","subtype":"init","cwd":"/private/var/folders/glint-fixture/T/glint-act-fixture","session_id":"33333333-3333-4333-8333-333333333333","tools":["mcp__claude_ai_Linear__list_issues","mcp__claude_ai_Linear__save_comment","mcp__claude_ai_Linear__save_issue","mcp__claude_ai_Notion__notion-create-pages","mcp__claude_ai_Notion__notion-search","mcp__claude_ai_Slack__slack_send_message","mcp__claude_ai_Slack__slack_send_message_draft"],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"claudeai"},{"name":"claude.ai Notion","status":"connected","source":"claudeai"},{"name":"claude.ai Slack","status":"connected","source":"claudeai"},{"name":"claude.ai Gmail","status":"needs-auth","source":"claudeai"}],"model":"claude-haiku-4-5-20251001","permissionMode":"default","slash_commands":["deep-research","dataviz"],"terminal_slash_commands":["doctor","color"],"apiKeySource":"none","claude_code_version":"2.1.278","output_style":"default","agents":["claude","Explore"],"skills":["deep-research","dataviz"],"plugins":[],"capabilities":["interrupt_receipt_v1","interrupt_cancel_queued_v1","msg_lifecycle_v1"],"analytics_disabled":true,"product_feedback_disabled":true,"uuid":"bbbbbbbb-0000-4000-8000-000000000012","messaging_socket_path":"/tmp/glint-fixture/cc.sock","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required"}"#,
    ]

    /// CAPTURED SHAPE (L1 line 7) with example values a model might write; what `dontAsk` then says is
    /// `learnDenied` (L4c).
    static let learnToolUse: [String] = [
        #"{"type":"assistant","message":{"model":"claude-haiku-4-5-20251001","id":"msg_glint_fixture_1","type":"message","role":"assistant","content":[{"type":"tool_use","id":"toolu_glint_fixture_1","name":"mcp__claude_ai_Linear__save_issue","input":{"description":"An example description.","labels":["bug"],"priority":2,"team":"Engineering","title":"Example issue"},"caller":{"type":"direct"}}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":10,"cache_creation_input_tokens":7233,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":7233},"output_tokens":6,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000013","timestamp":"2026-10-23T11:07:04.719Z","request_id":"req_glint_fixture_1","tool_use_meta":[{"id":"toolu_glint_fixture_1","display_name":"Save issue","server_display_name":"claude.ai Linear"}]}"#,
    ]

    /// DERIVED, NEVER CAPTURED: a connector call that came back an error - a vendor's timeout, text written for this
    /// file - in the shape of L2's denied result (line 28: string content, `is_error`), without its
    /// `tool_result_meta`, which marks a call that never ran. What the review's round 2 found mis-read: a result
    /// like this for a call Glint never allowed may have happened.
    static let vendorError: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"MCP error -32001: Request timed out","is_error":true,"tool_use_id":"toolu_glint_fixture_1"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000014","timestamp":"2026-10-23T11:07:04.765Z","tool_use_result":"Error: MCP error -32001: Request timed out"}"#,
    ]

    /// CAPTURED SHAPE (L1 line 8, 2026-10-23): a plain tool with no ask rule - L1's keys, `permission_suggestions`
    /// among them, no reason field. Under the act recipe's ask rule this shape means the rule did not apply: never
    /// auto.
    static let permissionRequestWithoutRule: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000001","request":{"subtype":"can_use_tool","tool_name":"mcp__claude_ai_Linear__save_issue","mcp_server":{"name":"claude.ai Linear","source":"claudeai"},"display_name":"Save issue","input":{"description":"description","team":"ENG","title":"title"},"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"mcp__claude_ai_Linear__save_issue"}],"behavior":"allow","destination":"localSettings"}],"tool_use_id":"toolu_glint_fixture_1"}}"#,
    ]

    /// CAPTURED SHAPE (L4a line 10, 2026-10-26): a result over 50,000 characters, as the CLI hands it back - a
    /// `<persisted-output>` block naming the file it saved under the act cwd's project folder, then a preview -
    /// while `tool_use_result` carries the reply. Path, ids and text replaced, the reply and preview shortened (the
    /// capture's were 60,000 characters and 2 KB). `spillPathPlaceholder` stands for the file `fake-claude.sh` writes.
    static let spilledToolResult: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_glint_fixture_1","type":"tool_result","content":"<persisted-output>\nOutput too large (58.6KB). Full output saved to: /glint-fixture/config/projects/-private-var-folders-glint-fixture-T-glint-act-fixture/44444444-4444-4444-8444-444444444444/tool-results/toolu_glint_fixture_1.json\n\nPreview (first 2KB):\n[\n  {\n    \"type\": \"text\",\n    \"text\": \"Created issue ENG-1 (fixture). xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n...\n</persisted-output>"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000016","timestamp":"2026-10-26T09:54:48.285Z","tool_use_result":[{"type":"text","text":"Created issue ENG-1 (fixture). xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}]}"#,
    ]

    /// CAPTURED SHAPE (L4b line 34, 2026-10-26): the turn's end under `--max-turns 1` once the allowed call's
    /// `tool_result` is in - `error_max_turns`, `is_error`, no `result` text, no assistant message after the
    /// result. Glint has ended the act at the `tool_result` before it; it is a normal end.
    static let maxTurnsResult: [String] = [
        #"{"duration_api_ms":3420,"stop_reason":"tool_use","session_id":"44444444-4444-4444-8444-444444444444","total_cost_usd":0.002748,"usage":{"input_tokens":1388,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":272,"output_tokens_details":{"thinking_tokens":189},"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","iterations":[],"speed":"standard"},"modelUsage":{"claude-haiku-4-5-20251001":{"inputTokens":1388,"outputTokens":272,"cacheReadInputTokens":0,"cacheCreationInputTokens":0,"webSearchRequests":0,"costUSD":0.002748,"contextWindow":200000,"maxOutputTokens":32000,"thinkingTokens":189,"canonicalModel":"claude-haiku-4-5","provider":"firstParty","costBasis":"list"}},"permission_denials":[],"terminal_reason":"max_turns","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"is_error":true,"num_turns":2,"subtype":"error_max_turns","errors":["Reached maximum number of turns (1)"],"type":"result","duration_ms":3459,"uuid":"bbbbbbbb-0000-4000-8000-000000000015","queued_turn_count":0,"result_index":1}"#,
    ]

    /// CAPTURED SHAPE (L4c lines 44-45, 2026-10-26): `dontAsk` denying the example call itself - no `can_use_tool` -
    /// as a `system/permission_denied` line, then the call's error result. The CLI's own sentence, byte for byte,
    /// with the echo tool's name replaced by Linear's (`ActRules.dontAskDenial`).
    static let learnDenied: [String] = [
        #"{"type":"system","subtype":"permission_denied","tool_name":"mcp__claude_ai_Linear__save_issue","tool_use_id":"toolu_glint_fixture_1","decision_reason_type":"mode","message":"Permission to use mcp__claude_ai_Linear__save_issue has been denied because Claude Code is running in don't ask mode. IMPORTANT: You *may* attempt to accomplish this action using other tools that might naturally be used to accomplish this goal, e.g. using head instead of cat. But you *should not* attempt to work around this denial in malicious ways, e.g. do not use your ability to run tests to execute non-test actions. You should only try to work around this restriction in reasonable ways that do not attempt to bypass the intent behind this denial. If you believe this capability is essential to complete the user's request, STOP and explain to the user what you were trying to do and why you need this permission. Let the user decide how to proceed.","uuid":"bbbbbbbb-0000-4000-8000-000000000017","session_id":"44444444-4444-4444-8444-444444444444"}"#,
        #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"Permission to use mcp__claude_ai_Linear__save_issue has been denied because Claude Code is running in don't ask mode. IMPORTANT: You *may* attempt to accomplish this action using other tools that might naturally be used to accomplish this goal, e.g. using head instead of cat. But you *should not* attempt to work around this denial in malicious ways, e.g. do not use your ability to run tests to execute non-test actions. You should only try to work around this restriction in reasonable ways that do not attempt to bypass the intent behind this denial. If you believe this capability is essential to complete the user's request, STOP and explain to the user what you were trying to do and why you need this permission. Let the user decide how to proceed.","is_error":true,"tool_use_id":"toolu_glint_fixture_1"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000018","timestamp":"2026-10-26T09:55:10.150Z","tool_use_result":"Error: Permission to use mcp__claude_ai_Linear__save_issue has been denied because Claude Code is running in don't ask mode. IMPORTANT: You *may* attempt to accomplish this action using other tools that might naturally be used to accomplish this goal, e.g. using head instead of cat. But you *should not* attempt to work around this denial in malicious ways, e.g. do not use your ability to run tests to execute non-test actions. You should only try to work around this restriction in reasonable ways that do not attempt to bypass the intent behind this denial. If you believe this capability is essential to complete the user's request, STOP and explain to the user what you were trying to do and why you need this permission. Let the user decide how to proceed.","tool_result_meta":[{"id":"toolu_glint_fixture_1","non_execution_kind":"permission-rule"}]}"#,
    ]

    /// DERIVED. `actInit` with the conversation's model (`sonnet` reports `claude-sonnet-5`, M0) and Linear's four
    /// tools as the act conversation's tests use them: `list_teams` and `list_issues` read, `save_issue` asked,
    /// `delete_issue` Never. M1 (2026-11-12) measured an init of this shape after every user message, unchanged by
    /// `--include-partial-messages`.
    static let chatInit: [String] = [
        #"{"type":"system","subtype":"init","cwd":"/private/var/folders/glint-fixture/T/glint-act-fixture","session_id":"33333333-3333-4333-8333-333333333333","tools":["mcp__claude_ai_Linear__delete_issue","mcp__claude_ai_Linear__list_issues","mcp__claude_ai_Linear__list_teams","mcp__claude_ai_Linear__save_issue"],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"claudeai"}],"model":"claude-sonnet-5","permissionMode":"default","slash_commands":["deep-research","dataviz"],"terminal_slash_commands":["doctor","color"],"apiKeySource":"none","claude_code_version":"2.1.278","output_style":"default","agents":["claude","Explore"],"skills":["deep-research","dataviz"],"plugins":[],"capabilities":["interrupt_receipt_v1","interrupt_cancel_queued_v1","msg_lifecycle_v1"],"analytics_disabled":true,"product_feedback_disabled":true,"uuid":"bbbbbbbb-0000-4000-8000-000000000020","messaging_socket_path":"/tmp/glint-fixture/cc.sock","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required"}"#,
    ]

    /// CAPTURED SHAPE (M1 line 9, 2026-11-12, `--include-partial-messages`): an assistant message starting; the model
    /// sonnet's, ids scrubbed.
    static let chatMessageStart: [String] = [
        #"{"type":"stream_event","event":{"type":"message_start","message":{"model":"claude-sonnet-5","id":"msg_glint_fixture_3","type":"message","role":"assistant","content":[],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":1565,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"output_tokens":7,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null}},"session_id":"44444444-4444-4444-8444-444444444444","parent_tool_use_id":null,"uuid":"bbbbbbbb-0000-4000-8000-000000000021","ttft_ms":656}"#,
    ]

    /// CAPTURED SHAPE (M1 line 38): one text delta. Text written for this file.
    static let chatTextDelta: [String] = [
        #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"I'll look up your teams."}},"session_id":"44444444-4444-4444-8444-444444444444","parent_tool_use_id":null,"uuid":"bbbbbbbb-0000-4000-8000-000000000022"}"#,
    ]

    /// CAPTURED SHAPE (M1 line 39): the same words as a whole assistant message, which follows its deltas and is
    /// never shown again.
    static let chatText: [String] = [
        #"{"type":"assistant","message":{"model":"claude-sonnet-5","id":"msg_glint_fixture_3","type":"message","role":"assistant","content":[{"type":"text","text":"I'll look up your teams."}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":2042,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"output_tokens":3,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000023","timestamp":"2026-11-12T12:34:05.058Z","request_id":"req_glint_fixture_3"}"#,
    ]

    /// CAPTURED SHAPE (M1 line 24, the echo tool in `permissions.allow`): a read's call, which runs with no
    /// `can_use_tool` (M1 a). Linear's `list_teams` in the echo tool's place.
    static let chatReadToolUse: [String] = [
        #"{"type":"assistant","message":{"model":"claude-sonnet-5","id":"msg_glint_fixture_3","type":"message","role":"assistant","content":[{"type":"tool_use","id":"toolu_glint_fixture_2","name":"mcp__claude_ai_Linear__list_teams","input":{"query":"Engineering"},"caller":{"type":"direct"}}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":2042,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"output_tokens":3,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000024","timestamp":"2026-11-12T12:34:05.058Z","request_id":"req_glint_fixture_3","tool_use_meta":[{"id":"toolu_glint_fixture_2","display_name":"List teams","server_display_name":"claude.ai Linear"}]}"#,
    ]

    /// CAPTURED SHAPE (M1 line 29): the read's result. Text written for this file.
    static let chatReadResult: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_glint_fixture_2","type":"tool_result","content":[{"type":"text","text":"ENG Engineering; OPS Operations (fixture)."}]}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000025","timestamp":"2026-11-12T12:34:06.478Z","tool_use_result":[{"type":"text","text":"ENG Engineering; OPS Operations (fixture)."}]}"#,
    ]

    /// CAPTURED SHAPE (M1 line 85, the echo tool in `permissions.ask`): a write's call. Linear's `save_issue` in its
    /// place.
    static let chatWriteToolUse: [String] = [
        #"{"type":"assistant","message":{"model":"claude-sonnet-5","id":"msg_glint_fixture_4","type":"message","role":"assistant","content":[{"type":"tool_use","id":"toolu_glint_fixture_3","name":"mcp__claude_ai_Linear__save_issue","input":{"title":"Login fails on Safari","description":"The login page fails on Safari.","team":"ENG"},"caller":{"type":"direct"}}],"container":null,"stop_reason":null,"stop_sequence":null,"stop_details":null,"usage":{"input_tokens":2042,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"output_tokens":3,"service_tier":"standard","inference_geo":"not_available","speed":"standard"},"input_transformations":[],"diagnostics":null,"context_management":null},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000026","timestamp":"2026-11-12T12:34:05.058Z","request_id":"req_glint_fixture_4","tool_use_meta":[{"id":"toolu_glint_fixture_3","display_name":"Save issue","server_display_name":"claude.ai Linear"}]}"#,
    ]

    /// CAPTURED SHAPE (M1 line 86): its `can_use_tool` under Glint's own `permissions.ask` - L4's measured keys,
    /// `decision_reason_type: rule` - `source` an account connector's.
    static let chatPermissionRequest: [String] = [
        #"{"type":"control_request","request_id":"cccccccc-0000-4000-8000-000000000004","request":{"subtype":"can_use_tool","tool_name":"mcp__claude_ai_Linear__save_issue","mcp_server":{"name":"claude.ai Linear","source":"claudeai"},"display_name":"Save issue","input":{"title":"Login fails on Safari","description":"The login page fails on Safari.","team":"ENG"},"decision_reason_type":"rule","tool_use_id":"toolu_glint_fixture_3"}}"#,
    ]

    /// CAPTURED SHAPE (M1 line 115): the allowed call's result. Text written for this file.
    static let chatWriteResult: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_glint_fixture_3","type":"tool_result","content":[{"type":"text","text":"Created issue ENG-123 (fixture)."}]}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000027","timestamp":"2026-11-12T12:34:06.478Z","tool_use_result":[{"type":"text","text":"Created issue ENG-123 (fixture)."}]}"#,
    ]

    /// CAPTURED SHAPE (M1 line 88): a deny WITHOUT interrupt comes back an error carrying Glint's own message byte
    /// for byte, `non_execution_kind: permission-rule`; the turn goes on. The fake writes the message it was sent in
    /// this one's place.
    static let chatChangeDenied: [String] = [
        #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"The user wants a change: put it in OPS","is_error":true,"tool_use_id":"toolu_glint_fixture_3"}]},"parent_tool_use_id":null,"session_id":"44444444-4444-4444-8444-444444444444","uuid":"bbbbbbbb-0000-4000-8000-000000000028","timestamp":"2026-11-12T12:34:05.066Z","tool_use_result":"Error: The user wants a change: put it in OPS","tool_result_meta":[{"id":"toolu_glint_fixture_3","non_execution_kind":"permission-rule"}]}"#,
    ]

    /// CAPTURED SHAPE (M1 line 43): a turn's end. Text and costs written for this file.
    static let chatResult: [String] = [
        #"{"duration_api_ms":2446,"stop_reason":"end_turn","session_id":"44444444-4444-4444-8444-444444444444","total_cost_usd":0.01,"usage":{"input_tokens":3351,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":201,"output_tokens_details":{"thinking_tokens":0},"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","iterations":[],"speed":"standard"},"modelUsage":{},"permission_denials":[],"terminal_reason":"completed","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"is_error":false,"num_turns":3,"subtype":"success","api_error_status":null,"result":"Created ENG-123 in Engineering.","type":"result","duration_ms":2513,"uuid":"bbbbbbbb-0000-4000-8000-000000000029","queued_turn_count":0,"result_index":1}"#,
    ]

    /// CAPTURED SHAPE (M1 line 328, `--max-turns 3` there): the turn's end after the last allowed step's result,
    /// `error_max_turns`; the process takes the next message (M1 e).
    static let chatMaxTurnsResult: [String] = [
        #"{"duration_api_ms":2446,"stop_reason":"tool_use","session_id":"44444444-4444-4444-8444-444444444444","total_cost_usd":0.01,"usage":{"input_tokens":3351,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":201,"output_tokens_details":{"thinking_tokens":0},"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","iterations":[],"speed":"standard"},"modelUsage":{},"permission_denials":[],"terminal_reason":"max_turns","fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","subagent_stats":{"spawned":0,"requested":{"background":0,"foreground":0,"unset":0},"started_in_background":0,"max_depth":0,"spawned_by_subagents":0,"completed":0,"failed":0,"killed":{"parent":0,"user":0,"system":0},"refused":{"depth_limit":0,"concurrency_limit":0,"budget":0},"by_type":{}},"is_error":true,"num_turns":13,"subtype":"error_max_turns","errors":["Reached maximum number of turns (12)"],"type":"result","duration_ms":2513,"uuid":"bbbbbbbb-0000-4000-8000-000000000030","queued_turn_count":0,"result_index":1}"#,
    ]

    /// CAPTURED SHAPE, **Claude Code 2.1.323** (the lead's free probe of 2026-11-16, ENGINES §4f: the act recipe,
    /// `/clear` only, `enabledPlugins` turning the three built-ins off). Ids, the cwd, the timestamps scrubbed as above;
    /// its eight connectors and 244 tools replaced by the fixtures' one Linear server and its bound tool; **every
    /// server's `source` replaced by a placeholder without being read**, so it decodes as `other`. Its capability set
    /// is 2.1.323's eighteen, not the measured three: the act invariant refuses it (`cliChanged`).
    static let actInit2_1_323: [String] = [
        #"{"type":"system","subtype":"init","cwd":"/private/var/folders/glint-fixture/T/glint-act-fixture","session_id":"55555555-5555-4555-8555-555555555555","tools":["mcp__claude_ai_Linear__save_issue"],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"glint-fixture-source"}],"model":"claude-haiku-5-5","permissionMode":"default","slash_commands":["deep-research","dataviz"],"terminal_slash_commands":["doctor","color"],"apiKeySource":"none","claude_code_version":"2.1.323","output_style":"default","agents":["claude","claude-code-guide"],"skills":["deep-research","dataviz"],"plugins":[],"capabilities":["interrupt_receipt_v1","interrupt_cancel_queued_v1","interrupt_send_now_v1","interrupt_requeue_taken_v1","msg_lifecycle_v1","request_marker_lists_v1","ask_user_question_unanswered_v1","lifecycle_wakeup_source_v1","sdk_mcp_tools_list_changed","sdk_mcp_manifests","mcp_read_resource_v1","mcp_tool_ui_meta_v1","ui_surface_v1","mcp_call_result_not_for_model_v1","mcp_call_check_permissions_v1","voice_call_talk_line_v1","withdrawn_files_note_v2","ui_pane_widget_v1"],"analytics_disabled":true,"product_feedback_disabled":true,"uuid":"dddddddd-0000-4000-8000-000000000109","original_cwd":"/private/var/folders/glint-fixture/T/glint-act-fixture","additional_directories":[],"fast_mode_state":"off","fast_mode_disabled_reason":"sdk_opt_in_required","per_turn_effort_active":true,"ultrathink_available":false,"ultrathink_typed_raises":false,"view_mode":"default","startup_timing":{"entrypoint":"claude-desktop","warm_spare_claimed":false,"plugin_full_loads":0,"user_context_builds":1,"sdk_mcp_dial_runs":0,"sdk_mcp_servers_dialed":0,"flag_fetch_kick":"not_eligible","flag_fetch_kick_judged_at_ms":119,"hooks_init_source":"startup","phases":{"node_boot_ms":77,"settings_load_ms":1,"pre_action_mdm_keychain_ms":1,"pre_action_init_ms":37,"pre_action_client_data_url_ms":0,"pre_action_migrations_ms":0,"pre_action_managed_settings_ms":1,"pre_action_ms":44,"permission_context_ms":11,"setup_import_ms":0,"setup_hooks_snapshot_ms":0,"setup_file_watcher_ms":0,"setup_release_notes_ms":11,"setup_ms":11,"skills_load_ms":24,"tools_commands_load_ms":8,"model_catalog_decision_ms":0,"mcp_config_wait_ms":0,"mcp_config_load_ms":24,"hooks_init_ms":2,"mcp_client_module_load_ms":7,"mcp_connect_ms":1739,"print_import_ms":6,"grove_check_ms":0,"headless_prologue_ms":2,"initial_messages_load_ms":0,"headless_post_load_ms":3,"input_ready_ms":1940,"first_message_read_ms":1945,"sdk_mcp_update_ms":0,"first_message_handle_ms":0,"first_message_handle_cpu_ms":0,"first_message_handle_loop_lag_ms":0,"mcp_prewait_ms":0,"qe_system_prompt_ms":0,"qe_plugin_skills_load_ms":19,"init_emit_ms":1},"time_origin_ms":1789862400000.0,"phase_start_ms":{"node_boot_ms":0,"settings_load_ms":78,"pre_action_mdm_keychain_ms":81,"pre_action_init_ms":82,"pre_action_client_data_url_ms":119,"pre_action_migrations_ms":120,"pre_action_managed_settings_ms":120,"pre_action_ms":81,"permission_context_ms":132,"setup_import_ms":143,"setup_hooks_snapshot_ms":146,"setup_file_watcher_ms":146,"setup_release_notes_ms":146,"setup_ms":145,"skills_load_ms":145,"tools_commands_load_ms":164,"model_catalog_decision_ms":173,"mcp_config_wait_ms":175,"hooks_init_ms":177,"mcp_client_module_load_ms":608,"mcp_connect_ms":178,"print_import_ms":1918,"grove_check_ms":1925,"headless_prologue_ms":1924,"initial_messages_load_ms":1926,"headless_post_load_ms":1926,"input_ready_ms":0,"first_message_read_ms":0,"sdk_mcp_update_ms":1945,"first_message_handle_ms":1945,"mcp_prewait_ms":1945,"qe_system_prompt_ms":1949,"qe_plugin_skills_load_ms":1959,"init_emit_ms":1978}}}"#,
    ]
}
