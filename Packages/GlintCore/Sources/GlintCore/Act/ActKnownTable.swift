//  ActKnownTable.swift — the tools Glint ships a field table for (M8 design
//  §0.3, research §3.2–§3.4).
//
//  A known table is a curated, tested list of one tool's fields and their
//  classes. "Known tables win" (§0.3): a tool that has one is bound by it,
//  never by learning, and only a known-table binding may ever run in auto
//  (§0.6). Four in 1.0:
//
//    - Linear `save_issue`, create mode (`id` absent);
//    - Notion `notion-create-pages`, a private draft (`creation_mode: draft`,
//      no `parent`);
//    - Slack `slack_send_message_draft`;
//    - Slack `slack_send_message`, which posts as the user at once.
//
//  The names are facts (F7 listed the first three tools on the owner's
//  connectors, ENGINES §4e; the fourth is the Slack connector's documented
//  send). The rows are research §3.2–§3.4's, checked field by field on
//  2026-10-27 against the input schemas these four connectors expose (lane
//  B read the names and types alone; nothing was called): Slack's field
//  names, unverified in the research, are `channel_id` and `message`; Notion's
//  skill and link flags sit on the page; Linear has three `remove…` relation
//  fields more. The CLI exposes no schema (F6), so a drift after that shows
//  as the vendor's own error, inert and never retried. A row the table marks
//  absent is never sent; it is listed so the card can say "Not set: …" and so
//  a binding that tries to send it is refused by name. Anything the table
//  does not name is never sent either (F1).

import Foundation

public enum ActKnownTable: String, Sendable, Equatable, CaseIterable {
    // The raw values are the ids `actions.json` stores: never renamed.
    case linearSaveIssueCreate = "linear.save_issue.create"
    case notionCreatePagesDraft = "notion.notion-create-pages.draft"
    case slackSendMessageDraft = "slack.slack_send_message_draft"
    case slackSendMessage = "slack.slack_send_message"

    /// The claude.ai connector's display name, as `init` and `can_use_tool`
    /// report it (GlintEngines' `ActRecipe.Vendor.serverName`).
    public var serverName: String {
        switch self {
        case .linearSaveIssueCreate: "claude.ai Linear"
        case .notionCreatePagesDraft: "claude.ai Notion"
        case .slackSendMessageDraft, .slackSendMessage: "claude.ai Slack"
        }
    }

    /// The tool's own name, after its server's prefix.
    public var toolPart: String {
        switch self {
        case .linearSaveIssueCreate: "save_issue"
        case .notionCreatePagesDraft: "notion-create-pages"
        case .slackSendMessageDraft: "slack_send_message_draft"
        case .slackSendMessage: "slack_send_message"
        }
    }

    /// The full `tool_name`: `mcp__<normalised server>__<tool>` (the CLI's
    /// naming, GlintEngines' `ActNames.prefix(of:)`).
    public var toolName: String {
        switch self {
        case .linearSaveIssueCreate: "mcp__claude_ai_Linear__save_issue"
        case .notionCreatePagesDraft: "mcp__claude_ai_Notion__notion-create-pages"
        case .slackSendMessageDraft: "mcp__claude_ai_Slack__slack_send_message_draft"
        case .slackSendMessage: "mcp__claude_ai_Slack__slack_send_message"
        }
    }

    /// Whether the tool reaches people the moment it runs — a send, not a
    /// draft — so auto on it needs the second binding-time confirmation,
    /// "Sends without review to <label> as you" (§0.6). Confirmed against the
    /// tables: only the send posts to people; the draft lands in the user's
    /// own Slack drafts, and the issue and the page are made as objects —
    /// whatever their workspace's own rules then notify (residue sentence 2).
    public var sendsAtOnce: Bool {
        switch self {
        case .slackSendMessage: true
        case .linearSaveIssueCreate, .notionCreatePagesDraft, .slackSendMessageDraft: false
        }
    }

    /// The table for a discovered tool, by its server's display name and its
    /// full tool name — both exactly.
    public init?(serverName: String, toolName: String) {
        guard let table = Self.allCases.first(where: { $0.serverName == serverName && $0.toolName == toolName })
        else { return nil }
        self = table
    }

    /// The table: every field of the tool Glint names, with the class it must
    /// or may have (research §3.2–§3.4, F1–F5), in the order a binding made
    /// from it lists them.
    public var rows: [Row] {
        switch self {
        case .linearSaveIssueCreate: Self.linearRows
        case .notionCreatePagesDraft: Self.notionRows
        case .slackSendMessageDraft: Self.slackDraftRows
        case .slackSendMessage: Self.slackSendRows
        }
    }

    /// What the values turn is told the fields are for: the destination in
    /// plain words, never the user's label or a frozen value.
    var purpose: String {
        switch self {
        case .linearSaveIssueCreate: "a new Linear issue"
        case .notionCreatePagesDraft: "a new private Notion page"
        case .slackSendMessageDraft: "a Slack message draft"
        case .slackSendMessage: "a Slack message"
        }
    }

    /// Linear `save_issue`, create mode (research §3.2): the title and the
    /// description from the selection, the team the user's literal; project,
    /// labels and state optional literals; and `id` — which would make it an
    /// update of whatever issue it names — never, with every person,
    /// relation, release and planning field.
    private static let linearRows: [Row] = [
        Row(path: ActFieldPath(key: "title"), kind: .string, rule: .modelFilled),
        Row(path: ActFieldPath(key: "description"), kind: .string, rule: .modelFilled),
        Row(path: ActFieldPath(key: "team"), kind: .string, rule: .userFrozen(required: true)),
        Row(path: ActFieldPath(key: "project"), kind: .string, rule: .userFrozen(required: false)),
        Row(path: ActFieldPath(key: "labels"), kind: .array, rule: .userFrozen(required: false)),
        Row(path: ActFieldPath(key: "state"), kind: .string, rule: .userFrozen(required: false)),
    ] + absent([
        ("id", .string), ("assignee", .string), ("delegate", .string), ("parentId", .string), ("cycle", .string),
        ("milestone", .string), ("links", .array), ("template", .string), ("patch", .array), ("blocks", .array),
        ("blockedBy", .array), ("relatedTo", .array), ("duplicateOf", .string), ("removeBlocks", .array),
        ("removeBlockedBy", .array), ("removeRelatedTo", .array), ("addLabels", .array), ("removeLabels", .array),
        ("addReleases", .array), ("removeReleases", .array), ("setReleases", .array),
        ("priority", .number), ("estimate", .number), ("dueDate", .string), ("slaBreachesAt", .string),
        ("slaType", .string),
    ])

    /// Notion `notion-create-pages` as a private draft (research §3.3):
    /// `creation_mode` always `draft`, which cannot be combined with a
    /// `parent`; exactly one page, its title and content from the selection;
    /// no icon or cover (both accept external URLs), no template, no skill.
    private static let notionRows: [Row] = [
        Row(path: ActFieldPath(key: "creation_mode"), kind: .string, rule: .fixed("draft")),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")]), kind: .string,
            rule: .modelFilled),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("content")]), kind: .string, rule: .modelFilled),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("icon")]), kind: .string, rule: .absent),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("cover")]), kind: .string, rule: .absent),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("template_id")]), kind: .string, rule: .absent),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("is_skill")]), kind: .boolean, rule: .absent),
        Row(path: ActFieldPath([.key("pages"), .index(0), .key("preserve_internal_links")]), kind: .boolean,
            rule: .absent),
    ] + absent([("parent", .object), ("allow_async", .boolean)])

    /// Slack `slack_send_message_draft` (research §3.4): the channel the
    /// user's literal, the message from the selection; a thread only as the
    /// user's own literal.
    private static let slackDraftRows: [Row] = [
        Row(path: ActFieldPath(key: "channel_id"), kind: .string, rule: .userFrozen(required: true)),
        Row(path: ActFieldPath(key: "message"), kind: .string, rule: .modelFilled),
        Row(path: ActFieldPath(key: "thread_ts"), kind: .string, rule: .userFrozen(required: false)),
    ]

    /// Slack `slack_send_message`, which posts as the user at once (research
    /// §3.4, decision D7): never into a thread, never broadcast to the
    /// channel from one, never another draft's id (it would delete it),
    /// never an unfurl flag.
    private static let slackSendRows: [Row] = [
        Row(path: ActFieldPath(key: "channel_id"), kind: .string, rule: .userFrozen(required: true)),
        Row(path: ActFieldPath(key: "message"), kind: .string, rule: .modelFilled),
    ] + absent([("thread_ts", .string), ("reply_broadcast", .boolean), ("draft_id", .string),
                ("unfurl_app_links", .boolean)])

    private static func absent(_ fields: [(String, ActFieldKind)]) -> [Row] {
        fields.map { Row(path: ActFieldPath(key: $0.0), kind: $0.1, rule: .absent) }
    }

    /// One field of a known table. A binding made from the table has one
    /// `ActField` per row the user did not leave unset, its class decided by
    /// the row's rule.
    public struct Row: Sendable, Equatable {
        public enum Rule: Sendable, Equatable {
            /// Always model-filled: Linear's `title` and `description`, Slack's
            /// `message`, Notion's page title and `content`.
            case modelFilled
            /// A literal the user sets at binding time and the card shows
            /// read-only — Linear's `team`, Slack's `channel_id`. One not
            /// `required` may be left unset, and is then absent (Linear's
            /// `project`, `labels`, `state`).
            case userFrozen(required: Bool)
            /// Always exactly this literal: Notion's `creation_mode: "draft"`.
            case fixed(JSONValue)
            /// Never sent: Linear's `id` (it would turn create into update),
            /// `assignee`; Notion's `parent`, `icon`; Slack's `thread_ts`.
            case absent
        }

        public let path: ActFieldPath
        public let kind: ActFieldKind
        public let rule: Rule

        public init(path: ActFieldPath, kind: ActFieldKind, rule: Rule) {
            self.path = path
            self.kind = kind
            self.rule = rule
        }
    }
}
