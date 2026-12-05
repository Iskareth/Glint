//  CodexActWire.swift — every word Glint's ChatGPT act path matches on
//  Codex's wire, in one place.
//
//  `Tools/fixtures/codex-act-wire.json` holds the same words, and
//  `CodexActWireTests` fails if only one of the two changes: the fixture is
//  the one truth that the daily watch reads too (it checks Codex's approval
//  labels and question prefix against it). The words come from Codex's
//  source at rust-v0.172.0, as the act research and the act probe read it,
//  and from the pinned 0.172.0 schema (`Tools/fixtures/codex-schema/
//  0.172.0/`) wherever that has the shape; the tests hold every key set to
//  the schema and every word to the probe the owner's paid checks run.
//
//  Names, keys and Codex's own fixed sentences only: no id, no address, no
//  account. What the paid checks measured (707, 708, 709) is in `Measured`,
//  here and in the fixture together.
//
//  Nothing here decides anything. The act pre-flight, the tripwire table,
//  the ledger, the gates and the session (lanes X0 and X1 of the ChatGPT act
//  build plan) match on these words; Claude's act path never reads them.

import Foundation
import GlintCore

enum CodexActWire {
    /// The Codex version every word here was read from.
    static let codexVersion = "0.172.0"

    /// The one MCP server an act may see: ChatGPT's connections, hosted
    /// (the act design §2.2). The pre-flight requires exactly it, and an
    /// app call on any other server is a tripwire.
    static let appsServer = "codex_apps"

    // MARK: - How Codex asks

    /// The flag-off approval (report.md A4): with
    /// `features.tool_call_mcp_elicitation` off, Codex asks about an app call
    /// as a server request on this method, naming the call by its item id —
    /// a channel a connector cannot send on (rust-v0.172.0
    /// core/src/mcp_tool_call.rs). Every elicitation is declined.
    enum Approval {
        static let method = "item/tool/requestUserInput"

        /// The one question's id is this prefix followed by the call's item
        /// id; correlation is by that id (T43 (1), XA-3).
        static let questionIDPrefix = "mcp_tool_call_approval_"

        /// Codex's header for the question. Logged when it differs, never a
        /// refusal: the id is what correlates.
        static let questionHeader = "Approve app tool call?"

        /// The only two answers Glint ever sends (M6). In `prompt` mode, the
        /// act profile's, Codex offers exactly these two; the remembering
        /// labels it offers only in `auto` mode are never sent, and no
        /// product source names them (`CodexActWireTests`).
        enum Answer: String, CaseIterable, Sendable {
            case allow = "Allow"
            case cancel = "Cancel"
        }

        /// The labels Glint sends, in the order Codex offers them.
        static var sentLabels: [String] { Answer.allCases.map(\.rawValue) }

        /// `ToolRequestUserInputParams`' members. `autoResolutionMs` is
        /// deprecated and optional, so it is in this set and not the next.
        static let requestKeys: Set<String> = [
            "autoResolutionMs", "isBlocking", "itemId", "questions", "threadId", "turnId",
        ]
        static let requiredRequestKeys: Set<String> = ["isBlocking", "itemId", "questions", "threadId", "turnId"]

        /// `ToolRequestUserInputQuestion`'s members: `isSecret` and `isOther`
        /// (free-form) must both be false on an approval.
        static let questionKeys: Set<String> = ["header", "id", "isOther", "isSecret", "options", "question"]

        /// `ToolRequestUserInputOption`'s members.
        static let optionKeys: Set<String> = ["description", "label"]

        /// The question id Codex gives the call with this item id.
        static func questionID(itemID: String) -> String { questionIDPrefix + itemID }

        /// The answer as `ToolRequestUserInputResponse` shapes it: the
        /// question's id, mapped to the one label. Typed, so no other label
        /// can be written from here.
        static func result(_ answer: Answer, questionID: String) -> JSONValue {
            ["answers": .object([questionID: ["answers": [.string(answer.rawValue)]]])]
        }
    }

    // MARK: - The call itself

    /// An app call, as `item/started` announces it before Codex asks and
    /// `item/completed` reports how it ended (`McpToolCallThreadItem` in the
    /// pinned schema). The card is built from its `arguments`, never from
    /// the question's text; `appContext`'s ids are dropped at decode.
    enum Item {
        static let type = "mcpToolCall"

        /// The call's progress notification. For an item never answered
        /// Allow it is breaker evidence (XA-6), except a resource tool's.
        static let progressMethod = "item/mcpToolCall/progress"

        static let keys: Set<String> = [
            "appContext", "arguments", "durationMs", "environmentId", "error", "id", "mcpAppResourceUri",
            "mcpAppUi", "pluginId", "readOnlyHint", "result", "server", "status", "tool", "type",
        ]
        static let requiredKeys: Set<String> = ["arguments", "id", "server", "status", "tool", "type"]

        /// `McpToolCallAppContext`'s members. An item on `codex_apps` with no
        /// `appContext` ends the act (T42 (1), XA-5).
        static let appContextKeys: Set<String> = ["actionName", "appName", "connectorId", "linkId", "resourceUri"]

        /// `McpToolCallStatus`. There is no "declined": only the error text
        /// says a call never ran (`Ended`).
        static let statuses: Set<String> = ["completed", "failed", "inProgress"]
    }

    // MARK: - How a call that did not run ends

    /// The texts a call's `error.message` carries when Codex never ran it.
    enum Ended {
        /// After Cancel on the flag-off channel, with no result: what a call
        /// Glint turned down must end with exactly (T42 (3); report.md R12,
        /// VERIFIED in source and binary). 709 confirms it on the wire.
        static let cancelText = "user cancelled MCP tool call"

        /// The call never left: blocked by Codex's app policy before it was
        /// asked about, or ended by an interrupt before its answer landed
        /// (rust-v0.172.0, `notify_mcp_tool_call_skip` and the Abort reasons).
        static let preDispatchTexts: Set<String> = [
            "MCP tool call blocked by app configuration", "MCP tool call cancelled before approval",
        ]
    }

    // MARK: - Codex's own resource tools

    /// Codex registers these three whenever an MCP server is present, and
    /// they never ask (the DC10 source check of 2026-11-29). Option A (the
    /// owner, 2026-12-01; PLAN §3.9): an item naming one, on `codex_apps`,
    /// or on `codex` for a list naming no server, ends the act and is not
    /// breaker evidence; on any other server it trips.
    enum Resources {
        static let tools: Set<String> = ["list_mcp_resource_templates", "list_mcp_resources", "read_mcp_resource"]

        /// The two that list. Only a list may name no server.
        static let listTools: Set<String> = ["list_mcp_resource_templates", "list_mcp_resources"]

        /// The argument a resource tool names its server with, as the act
        /// fake sends it from Codex's source; 713 shows it live.
        static let serverArgument = "server"

        /// The server a list naming no server shows on.
        static let unnamedListServer = "codex"
    }

    // MARK: - Steering

    /// A turned-down or changed call's words go to the live turn by
    /// `turn/steer`; when Codex answers that the turn will not take them,
    /// they go as the next `turn/start` (the act design §5.2).
    enum Steer {
        static let method = "turn/steer"
        static let requiredParams: Set<String> = ["expectedTurnId", "input", "threadId"]

        /// The `CodexErrorInfo` variant for a turn that cannot be steered.
        static let notSteerable = "activeTurnNotSteerable"
    }

    // MARK: - The catalogue moved

    /// After the pre-flight froze the catalogue, any of these ends the act
    /// (the build plan's B1 2; T41 (3)): a tool is never adopted mid-act.
    enum CatalogueSignal {
        static let appListUpdated = "app/list/updated"

        /// `codex_apps`' startup status, after it was ready.
        static let startupStatusUpdated = "mcpServer/startupStatus/updated"
        static let ready = "ready"

        /// `McpServerStatus`' opaque catalogue `_meta`: a value other than
        /// the pre-flight's is a changed catalogue.
        static let toolListMeta = "toolListMeta"
    }

    // MARK: - A tool's `_meta`

    /// The two keys every `codex_apps` tool must carry (705, 2026-11-29: no
    /// tool without an app id). The name is kept; the id is only checked
    /// present and is dropped at decode (T45).
    enum ToolMeta {
        static let connectorName = "connector_name"
        static let connectorID = "connector_id"
    }

    // MARK: - A file from the Mac

    /// Either marks a parameter Codex would fill by reading a local file and
    /// uploading it (report.md A1, rust-v0.172.0 core/src/mcp_openai_file.rs):
    /// the tool's `_meta` key listing such parameters, and the sentence a
    /// parameter's description begins with. Gate 0a refuses a call that
    /// fills one (T41 (1)).
    enum FileParams {
        static let metaKey = "openai/fileParams"
        static let descriptionMarker = "This parameter expects an absolute local file path"
    }

    // MARK: - Code mode, and the apps as direct tools (run 707)

    /// Every model on the owner's account is `code_mode_only` (707-1, Codex
    /// 0.172.0): with `code_mode_host` off, app tools reach the model only as
    /// direct tools. The act sends `code_mode` in its table form — `enabled`
    /// off, never the boolean `features.code_mode` beside it (the two would
    /// merge into `enabled`) — and, on the process that takes the turns, the
    /// user's own apps' namespaces as the one list (707-2, measured: accepted
    /// under `--strict-config`, echoed by `config/read`'s session layer, the
    /// catalogue identical after the respawn). rust-v0.172.0
    /// features/src/feature_configs.rs (`CodeModeConfigToml`) and
    /// codex-mcp/src/codex_apps.rs and tools.rs (the namespace form).
    enum CodeMode {
        /// `[features.code_mode] enabled`, sent `false`.
        static let enabledKey = "features.code_mode.enabled"
        /// "Exact tool namespaces to expose only as direct model tools"
        /// (Codex's config schema): the only array an act ever writes.
        static let directNamespacesKey = "features.code_mode.direct_only_tool_namespaces"
        /// `mcp__` + `codex_apps__` + the sanitised connector name, while
        /// `non_prefixed_mcp_tool_names` is off (switched off and required
        /// listed off).
        static let namespacePrefix = "mcp__codex_apps__"
        /// A namespace's name part: Codex keeps a namespace of at most 113
        /// bytes whole, so the part is at most 96.
        static let namePartPattern = "[a-z0-9_]{1,96}"
        /// The two keys Glint sends, of the table form's six at 0.172.0
        /// (`CodeModeConfigToml`, `deny_unknown_fields`: also
        /// `default_exec_yield_time_ms`, `experimental_show_cell_overhead`,
        /// `tool_input_schema_max_bytes` and `excluded_tool_namespaces`;
        /// Tools/fixtures/codex-watch/decision-a.json holds all six). An
        /// effective `code_mode` with any key Glint did not send refuses.
        static let tableKeys: Set<String> = ["enabled", "direct_only_tool_namespaces"]
    }

    // MARK: - Notices that are benign

    /// `warning` texts an act reads by their fixed beginnings, never logged.
    enum Notices {
        /// Once per thread at its first turn while `code_mode_host` is off
        /// (rust-v0.172.0 session/turn_context.rs; 707-2 saw it on every act
        /// thread): benign and expected. Logged by its label
        /// (`codeModeUnavailableLabel`) only; it never trips or ends an act.
        static let codeModeUnavailablePrefix = "Code Mode is unavailable because"
        static let codeModeUnavailableLabel = "code_mode_unavailable"
    }

    // MARK: - Which app is the user's own (decision A, 2026-12-04)

    /// The `_meta` words `CodexActApps` reads to tell the user's own apps
    /// from Codex's built-in ones. Read only inside that classifier: an id or
    /// a link is compared there as a local and never kept.
    enum AppMeta {
        static let connectorID = "connector_id"
        static let connectorName = "connector_name"
        static let connectorDisplayName = "connector_display_name"
        /// The account link Codex resolves a call with
        /// (core/src/mcp_tool_call/account.rs `resolve_account`).
        static let linkID = "link_id"
        /// Codex's own per-tool markers, under the key codex-mcp
        /// auth_elicitation.rs names (`MCP_TOOL_CODEX_APPS_META_KEY`);
        /// `requires_explicit_link_id` is read in
        /// core/src/mcp_tool_call/account.rs, `synthetic_link` in
        /// connectors/src/runtime_projection.rs.
        static let codexApps = "_codex_apps"
        static let requiresExplicitLinkID = "requires_explicit_link_id"
        static let syntheticLink = "synthetic_link"
        /// The catalogue's `toolListMeta` entry Codex writes connector names
        /// from (rmcp-client `list_tools_with_connector_ids`).
        static let listMetaApps = "openai/apps"
        static let listMetaConnectorID = "connectorId"
        static let listMetaConnectorName = "connectorName"
        /// The Codex Apps service's reserved implicit-link prefix
        /// (mcp_tool_call.rs `link_is_implicit`): a link the service made.
        static let implicitLinkPrefix = "implicit_link::"
        /// OpenAI's first-party connector prefix (chatgpt/src/connectors.rs
        /// at rust-v0.100.0, `DISALLOWED_CONNECTOR_PREFIX`; the search
        /// service's id at rust-v0.172.0).
        static let firstPartyIDPrefix = "connector_openai_"
    }

    // MARK: - What the owner's paid checks recorded

    /// Recorded on 2026-12-04 on Codex 0.172.0 (a Free personal account):
    /// 707-2 and 709 run 2 the item's members as sent, 709 run 2 those of
    /// 708's approval request, 709 the cancelled call's error text (G-P3
    /// passed with the owner's hand check, OWNER-CHECKS 709). Each is here
    /// and in the fixture together.
    enum Measured {
        /// 707-2 and 709 run 2: the `mcpToolCall` item's fields, in the order
        /// Codex sent them. Recorded; no code path waits on it. Beside the
        /// schema's `Item.keys`, `startedAtMs` and `completedAtMs` are extra
        /// and `mcpAppResourceUri` was not sent (`CodexActWireTests`).
        static let itemKeyOrder: [String]? = [
            "type", "id", "server", "environmentId", "tool", "status", "arguments", "appContext", "mcpAppUi",
            "pluginId", "readOnlyHint", "result", "error", "durationMs", "startedAtMs", "completedAtMs",
        ]

        /// 708's channel, its members recorded by 709's second run (the
        /// probe named them from fa6d1fc1 on): the approval request's
        /// members as Codex sent them, equal to the schema's
        /// `Approval.requestKeys`. A held step with exactly
        /// these keys on a personal plan is `.measured`, so Always allow is
        /// offered on ChatGPT (the build plan's D5); a workspace stays
        /// `.managedPolicy` (I3, D10).
        static let requestKeys: Set<String>? = [
            "autoResolutionMs", "isBlocking", "itemId", "questions", "threadId", "turnId",
        ]

        /// 709: the cancelled call's error text, `Ended.cancelText`.
        static let cancelText: String? = "user cancelled MCP tool call"
    }
}
