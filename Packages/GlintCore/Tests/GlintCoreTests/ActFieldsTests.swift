//  ActFieldsTests.swift — which tools may be bound, which of their fields a
//  model may fill, and the known tables (M8 design §0.3; research §3.1–§3.4;
//  the act-mode threat-model review's S4, S5, S18).
//
//  Every rule here is a safety rule: a field the model may fill is a field an
//  injected selection may fill, and a tool bound is a verb the user hands
//  over. Each test names the review finding it holds, and each was run red
//  against the seam's stubs before the rules were written.

import Foundation
import Testing
@testable import GlintCore

private func path(_ key: String) -> ActFieldPath { ActFieldPath(key: key) }

private let notionTitle = ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")])
private let notionContent = ActFieldPath([.key("pages"), .index(0), .key("content")])

private func modelFilled(_ key: String) -> ActField {
    ActField(path: path(key), fieldClass: .modelFilled, kind: .string)
}

private func frozen(_ key: String, _ value: JSONValue, kind: ActFieldKind = .string) -> ActField {
    ActField(path: path(key), fieldClass: .frozen(value), kind: kind)
}

private func absent(_ key: String, kind: ActFieldKind = .string) -> ActField {
    ActField(path: path(key), fieldClass: .absent, kind: kind)
}

/// Binds a learned tool of a made-up connector.
private func bindLearned(_ fields: [ActField], tool: String = "create_task", label: String = "Inbox",
                         mode: ActMode = .manual) -> ActFieldsVerdict
{
    ActFields.bind(engine: .claude, serverName: "claude.ai ClickUp", toolName: "mcp__claude_ai_ClickUp__\(tool)",
                   knownTable: nil, fields: fields, label: label, mode: mode)
}

private func bindTable(_ table: ActKnownTable, _ fields: [ActField], label: String = "ENG",
                       mode: ActMode = .manual) -> ActFieldsVerdict
{
    ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName, knownTable: table,
                   fields: fields, label: label, mode: mode)
}

private func problems(_ verdict: ActFieldsVerdict) -> [ActFieldsProblem] {
    if case let .refused(found) = verdict { return found }
    return []
}

private func binding(_ verdict: ActFieldsVerdict) -> ActBinding? {
    if case let .bindable(binding) = verdict { return binding }
    return nil
}

// MARK: - The known tables (research §3.2–§3.4)

@Suite("The known tables")
struct ActKnownTableRowsTests {
    /// Linear's `save_issue` in create mode: `title` and `description` from
    /// the selection, `team` the user's literal, `project`, `labels` and
    /// `state` optional literals, and `id` — which would turn create into
    /// update — never sent, with every other person, relation and release
    /// field (research §3.2).
    @Test func linearIsCreateModeWithATeam() {
        let rows = ActKnownTable.linearSaveIssueCreate.rows
        #expect(rows.filter { $0.rule == .modelFilled }.map(\.path) == [path("title"), path("description")])
        #expect(rows.first { $0.path == path("team") }?.rule == .userFrozen(required: true))
        for optional in ["project", "labels", "state"] {
            #expect(rows.first { $0.path == path(optional) }?.rule == .userFrozen(required: false), "\(optional)")
        }
        #expect(rows.first { $0.path == path("labels") }?.kind == .array)
        for never in ["id", "assignee", "delegate", "parentId", "cycle", "milestone", "links", "template", "patch",
                      "blocks", "blockedBy", "relatedTo", "duplicateOf", "removeBlocks", "removeBlockedBy",
                      "removeRelatedTo", "addLabels", "removeLabels", "addReleases", "removeReleases",
                      "setReleases", "priority", "estimate", "dueDate", "slaBreachesAt", "slaType"]
        {
            #expect(rows.first { $0.path == path(never) }?.rule == .absent, "\(never)")
        }
    }

    /// Notion's `notion-create-pages` as a private draft: `creation_mode`
    /// fixed to `draft`, no `parent`, one page whose title and content come
    /// from the selection (research §3.3).
    @Test func notionIsOnePrivateDraft() {
        let rows = ActKnownTable.notionCreatePagesDraft.rows
        #expect(rows.first { $0.path == path("creation_mode") }?.rule == .fixed("draft"))
        #expect(rows.filter { $0.rule == .modelFilled }.map(\.path) == [notionTitle, notionContent])
        #expect(rows.first { $0.path == path("parent") }?.rule == .absent)
        #expect(rows.first { $0.path == path("allow_async") }?.rule == .absent)
        for pageField in ["icon", "cover", "template_id", "is_skill", "preserve_internal_links"] {
            #expect(rows.first { $0.path == ActFieldPath([.key("pages"), .index(0), .key(pageField)]) }?.rule
                == .absent, "\(pageField)")
        }
        #expect(!rows.contains { if case .userFrozen = $0.rule { true } else { false } })
    }

    /// Slack: the channel is the user's literal, the message from the
    /// selection; never a thread's broadcast or another draft's id (§3.4).
    @Test func slackIsAChannelAndAMessage() {
        for table in [ActKnownTable.slackSendMessageDraft, .slackSendMessage] {
            let rows = table.rows
            #expect(rows.first { $0.path == path("channel_id") }?.rule == .userFrozen(required: true), "\(table)")
            #expect(rows.filter { $0.rule == .modelFilled }.map(\.path) == [path("message")], "\(table)")
        }
        let send = ActKnownTable.slackSendMessage.rows
        for never in ["thread_ts", "reply_broadcast", "draft_id", "unfurl_app_links"] {
            #expect(send.first { $0.path == path(never) }?.rule == .absent, "\(never)")
        }
        #expect(ActKnownTable.slackSendMessageDraft.rows.first { $0.path == path("thread_ts") }?.rule
            == .userFrozen(required: false))
    }

    /// Every model-filled row is a string (F2), off the identity deny-list
    /// (F3, the second guard), and its name is its table's alone, so the
    /// values turn's keys name one field each.
    @Test func everyModelFilledRowIsAStringOffTheDenyList() {
        for table in ActKnownTable.allCases {
            let filled = table.rows.filter { $0.rule == .modelFilled }
            #expect(!filled.isEmpty, "\(table)")
            for row in filled {
                #expect(row.kind == .string, "\(table) \(row.path)")
                #expect(!ActFields.isOnIdentityDenyList(row.path), "\(table) \(row.path)")
                #expect(ActFields.mayBeModelFilled(row.path, kind: .string, knownTable: table), "\(row.path)")
            }
            let names = filled.compactMap(\.path.placeholder)
            #expect(Set(names).count == filled.count, "\(table)")
            #expect(Set(table.rows.map(\.path)).count == table.rows.count, "\(table): a row listed twice")
        }
    }

    /// Only a row the table marks model-filled may be filled — not the
    /// team, the channel, the id, nor a field the table does not name (F1).
    @Test func onlyTheTablesModelFilledRowsMayBeFilled() {
        let linear = ActKnownTable.linearSaveIssueCreate
        #expect(ActFields.mayBeModelFilled(path("title"), kind: .string, knownTable: linear))
        // `template`, `slaType` and `dueDate` are rows off the identity
        // deny-list: only the table's own rule keeps them out.
        for key in ["team", "id", "assignee", "project", "priority", "summary", "body", "template", "cycle",
                    "milestone", "slaType", "dueDate"]
        {
            #expect(!ActFields.mayBeModelFilled(path(key), kind: .string, knownTable: linear), "\(key)")
        }
        let rows = [ActKnownTable.Row(path: path("notes"), kind: .string, rule: .userFrozen(required: false)),
                    ActKnownTable.Row(path: path("summary"), kind: .string, rule: .absent)]
        for key in ["notes", "summary"] {
            #expect(!ActFields.mayBeModelFilled(path(key), kind: .string, rows: rows, contentNames: []), "\(key)")
        }
        #expect(!ActFields.mayBeModelFilled(path("title"), kind: .number, knownTable: linear))
        #expect(!ActFields.mayBeModelFilled(path("channel_id"), kind: .string, knownTable: .slackSendMessage))
        #expect(!ActFields.mayBeModelFilled(path("title"), kind: .string, knownTable: .notionCreatePagesDraft))
    }

    /// Only Slack's send reaches people the moment it runs; the draft, the
    /// issue and the private page do not (§0.6's send-class confirmation).
    @Test func onlySlackSendIsSendClass() {
        #expect(ActKnownTable.allCases.filter(\.sendsAtOnce) == [.slackSendMessage])
    }
}

// MARK: - A learned tool's fields (S4)

@Suite("A learned tool's fields")
struct ActLearnedFieldTests {
    /// S4: a learned tool's field may be model-filled only if it is
    /// top-level, a string, and named from the content allowlist.
    @Test func learnedToolModelFillsOnlyContentNames() {
        for name in ["title", "name", "summary", "description", "body", "content", "text", "message", "comment",
                     "note", "markdown_description"]
        {
            #expect(ActFields.mayBeModelFilled(path(name), kind: .string, knownTable: nil), "\(name)")
        }
        for name in ["subject", "details", "list_id", "assignee", "channel", "url", "priority", "due_date",
                     "custom_fields", "parent", "tags", "label", "query", "operation", "tool", "command"]
        {
            #expect(!ActFields.mayBeModelFilled(path(name), kind: .string, knownTable: nil), "\(name)")
        }
    }

    /// S4's own list: an enum or a boolean that came back from the example as
    /// a string, and a destination written as plain text, are never
    /// model-filled.
    @Test func enumOrBoolLookingStringNeverModelFilled() {
        for name in ["creation_mode", "scope", "status", "public", "draft", "silent", "attendees", "invitees",
                     "reviewers", "target", "audience", "from", "sender", "as_user", "visibility", "state"]
        {
            #expect(!ActFields.mayBeModelFilled(path(name), kind: .string, knownTable: nil), "\(name)")
        }
    }

    /// The allowlist matches without case or separators — and only the name
    /// itself, never one that merely contains it.
    @Test func theAllowlistIgnoresCaseAndSeparators() {
        for name in ["Title", "TITLE", "markdownDescription", "Markdown-Description", "markdown.description"] {
            #expect(ActFields.mayBeModelFilled(path(name), kind: .string, knownTable: nil), "\(name)")
        }
        for name in ["title_url", "subtitle", "text_color", "message_id", "body_html", "contents", "notes2"] {
            #expect(!ActFields.mayBeModelFilled(path(name), kind: .string, knownTable: nil), "\(name)")
        }
    }

    /// Only a top-level field: `page.title` is not `title`.
    @Test func nestedFieldNeverModelFilledForLearnedTool() {
        #expect(!ActFields.mayBeModelFilled(ActFieldPath([.key("page"), .key("title")]), kind: .string,
                                            knownTable: nil))
        #expect(!ActFields.mayBeModelFilled(ActFieldPath([.key("items"), .index(0)]), kind: .string, knownTable: nil))
        #expect(!ActFields.mayBeModelFilled(ActFieldPath([]), kind: .string, knownTable: nil))
    }

    /// F2: a number, a boolean, an object, an array or a null is never
    /// model-filled, whatever its name.
    @Test func onlyStringsAreModelFilled() {
        for kind in ActFieldKind.allCases where kind != .string {
            #expect(!ActFields.mayBeModelFilled(path("title"), kind: kind, knownTable: nil), "\(kind)")
        }
    }

    /// F3 holds even where an allowlist or a table would let a field in: an
    /// identity field named by mistake is still never model-filled.
    @Test func theIdentityDenyListOverridesAnAllowlistOrATable() {
        let names: Set<String> = ["title", "channelid", "assignee"]
        #expect(ActFields.mayBeModelFilled(path("title"), kind: .string, rows: nil, contentNames: names))
        #expect(!ActFields.mayBeModelFilled(path("channel_id"), kind: .string, rows: nil, contentNames: names))
        #expect(!ActFields.mayBeModelFilled(path("assignee"), kind: .string, rows: nil, contentNames: names))
        let rows = [ActKnownTable.Row(path: path("message"), kind: .string, rule: .modelFilled),
                    ActKnownTable.Row(path: path("recipient"), kind: .string, rule: .modelFilled),
                    ActKnownTable.Row(path: ActFieldPath([.key("thread"), .key("text")]), kind: .string,
                                      rule: .modelFilled)]
        #expect(ActFields.mayBeModelFilled(path("message"), kind: .string, rows: rows, contentNames: []))
        #expect(!ActFields.mayBeModelFilled(path("recipient"), kind: .string, rows: rows, contentNames: []))
        #expect(!ActFields.mayBeModelFilled(ActFieldPath([.key("thread"), .key("text")]), kind: .string, rows: rows,
                                            contentNames: []))
    }

    /// F3, kept as a second guard behind the allowlist (research §3.1 and the
    /// review's widening): matched on the whole name and on each of its
    /// words, so `reply_broadcast` and `createAsUser` are caught as surely as
    /// `broadcast` and `user`.
    @Test func theIdentityDenyListIsASecondGuard() {
        for name in ["createAsUser", "displayIconUrl", "notify_all", "reply_broadcast", "user_confirmed",
                     "links_to", "group_assignees", "channel_id", "parentId", "teamKey", "recipient", "cc", "to",
                     "owner", "workspace", "visibility", "share_with", "permissions", "cover", "creation_mode",
                     "attendees", "as_user", "sender", "target", "audience", "from", "reporter", "issueIds",
                     "calendar", "folder", "database", "queue", "cycle", "milestone", "board", "repo", "calendar_name",
                     "folder_name", "repo_name"]
        {
            #expect(ActFields.isOnIdentityDenyList(path(name)), "\(name)")
        }
        for name in ["title", "name", "summary", "description", "body", "content", "text", "message", "comment",
                     "note", "markdown_description"]
        {
            #expect(!ActFields.isOnIdentityDenyList(path(name)), "\(name)")
        }
    }
}

// MARK: - Which tools may be bound (S5, S18)

@Suite("Which tools may be bound")
struct ActBindableToolTests {
    private func mayBind(_ server: String, _ tool: String) -> Bool {
        ActFields.toolMayBeBound(serverName: server, toolName: "\(ActFields.toolPrefix(of: server))\(tool)")
    }

    /// Whether `tool`'s own name passes the first-word rule — so a refusal of
    /// it is the deny words' alone (the full M8 review's BINDINGS-2).
    private func startsWithACreateVerb(_ tool: String) -> Bool {
        ActFields.words(of: tool).first.map(ActFields.createVerbs.contains) ?? false
    }

    /// S5: Notion's agent tools hand the verb to another model — named here
    /// with a create verb first, so the deny words are the only reason.
    @Test func agentDispatchRefused() {
        for tool in ["create-agent-session", "post-message-to-session", "add-enabled-skills", "create_spawn",
                     "create_dispatch", "post_via_proxy", "add_forward_rule", "create_run", "create_exec_job",
                     "comment_and_invoke", "create_call"]
        {
            #expect(startsWithACreateVerb(tool), "\(tool)")
            #expect(!mayBind("claude.ai Notion", tool), "\(tool)")
        }
    }

    /// S5's examples from the owner's own connectors, each a create-sounding
    /// name with a reach beyond its verb — a create verb first, so the deny
    /// word is what refuses it.
    @Test func calendarStatusUpdateAttachmentMergeRefused() {
        for (server, tool) in [("claude.ai Notion", "create_calendar_event"), ("claude.ai Linear", "add_merge_request"),
                               ("claude.ai Linear", "create_submission_review"),
                               ("claude.ai Linear", "create_status_update"), ("claude.ai Linear", "create_attachment"),
                               ("claude.ai Slack", "create_conversation"), ("claude.ai Jira", "createJiraIssueWebhook")]
        {
            #expect(startsWithACreateVerb(tool), "\(tool)")
            #expect(!mayBind(server, tool), "\(tool)")
        }
    }

    /// BINDINGS-2: every deny word holds on its own. The review's list (§0.3,
    /// S5) and Glint's widening are written out here — never read from
    /// `ActFields.denyWords`, which would test the list against itself — and
    /// each word is tried after a create verb, the one rule such a name
    /// passes, as a word, glued in camel case and between two words, on a
    /// neutral server. A word dropped turns this red; the list itself is
    /// pinned too, since a word another one covers (`email` holds `mail`)
    /// refuses the same names without it.
    @Test func everyDenyWordRefusesACreateVerbName() {
        let review = [
            "agent", "session", "spawn", "skill", "run", "exec", "call", "invoke", "forward", "proxy", "dispatch",
            "merge", "deploy", "release", "publish", "launch", "rollout", "flag", "approve", "review", "submit",
            "invite", "member", "user", "group", "role", "access", "grant", "revoke", "calendar", "event", "email",
            "mail", "notify", "status_update", "attachment", "upload", "file", "import", "export", "sync", "webhook",
            "url", "fetch", "restore", "duplicate", "archive", "remove", "trash", "convert", "transfer", "close",
            "cancel", "payment", "delete", "move", "share", "permission", "bulk", "schedule",
        ]
        let widening = [
            "production", "update", "edit", "upsert", "replace", "overwrite", "modify", "conversation", "channel",
            "workspace", "organization", "team", "invoice", "refund", "charge", "purchase", "billing", "subscribe",
            "password", "token", "secret", "credential",
        ]
        #expect(mayBind("claude.ai Tracker", "create_note"), "the server and the verb refuse nothing here")
        for word in review + widening {
            let camel = word.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
            for tool in ["create_\(word)", "create\(camel)", "add_\(word)_note"] {
                #expect(startsWithACreateVerb(tool), "\(tool)")
                #expect(!mayBind("claude.ai Tracker", tool), "\(tool)")
            }
        }
        #expect(ActFields.denyWords == review + widening)
    }

    /// A learned tool must start with a create or draft verb — as a word, so
    /// `address_update` and `postpone_task` are not `add` and `post`.
    @Test func onlyCreateAndDraftVerbsMayBeLearned() {
        for tool in ["create_issue", "createJiraIssue", "add_comment", "comment_on_task", "annotate_page",
                     "post_note", "draft_reply", "Create-Task"]
        {
            #expect(mayBind("claude.ai Tracker", tool), "\(tool)")
        }
        for tool in ["save_issue", "update_issue", "send_message", "address_update", "postpone_task", "createWebHook",
                     "addition_note", "get_issue", "list_issues", "search", "createissue_or_update",
                     "create_or_edit_page", "delete_page", "move_card", "share_doc", "bulk_create", "schedule_post"]
        {
            #expect(!mayBind("claude.ai Tracker", tool), "\(tool)")
        }
    }

    /// The name rule reads the tool's own name — the full name minus its
    /// server's prefix — so a server named like a deny word does not poison
    /// its tools. Read strictly (S5): a vendor's own word in front of the
    /// verb is the tool's first word, so `notion-create-comment` and
    /// `clickup_create_task` are not create verbs and are not learned
    /// (OWNER-CHECKS asks whether to relax that).
    @Test func nameRuleUsesToolPartOnly() {
        #expect(mayBind("claude.ai Agent Run", "create_issue"))
        #expect(!mayBind("claude.ai Notion", "notion-create-comment"))
        #expect(!mayBind("claude.ai ClickUp", "clickup_create_task"))
        #expect(!mayBind("claude.ai Slack", "slack_create_conversation"))
        #expect(!mayBind("claude.ai Slack", "create_conversation"))
        #expect(!mayBind("claude.ai Slack", "create_channel"))
        // A tool under another server's prefix is not this server's.
        #expect(!ActFields.toolMayBeBound(serverName: "claude.ai Linear",
                                          toolName: "mcp__claude_ai_Notion__create_issue"))
    }

    /// Known tables win: Slack's send has no create verb and is bindable by
    /// its table alone.
    @Test func knownTablesWin() {
        for table in ActKnownTable.allCases {
            #expect(ActFields.toolMayBeBound(serverName: table.serverName, toolName: table.toolName), "\(table)")
        }
    }

    /// S18 and P6: an ambiguous server or a tool name argv could not carry
    /// safely is never bound.
    @Test func hostileOrAmbiguousNamesAreNeverBound() {
        #expect(!mayBind("claude.ai Tracker (2)", "create_issue"))
        #expect(!mayBind("claude.ai Tracker_", "create_issue"))
        #expect(!mayBind("claude.ai  Tracker", "create_issue"))
        #expect(!mayBind("", "create_issue"))
        #expect(!ActFields.toolMayBeBound(serverName: "claude.ai Tracker",
                                          toolName: "mcp__claude_ai_Tracker__create issue"))
        #expect(!ActFields.toolMayBeBound(serverName: "claude.ai Tracker",
                                          toolName: "mcp__claude_ai_Tracker__create_issue;rm"))
        #expect(!ActFields.toolMayBeBound(serverName: "claude.ai Tracker", toolName: "create_issue"))
        #expect(!ActFields.toolMayBeBound(serverName: "claude.ai Tracker",
                                          toolName: "mcp__claude_ai_Tracker__" + String(repeating: "a", count: 65)))
    }

    /// GlintCore's derivation of a server's prefix is the CLI's (lane A's
    /// `ActNames` holds the same rule; GlintEngines' tests compare the two).
    @Test func thePrefixIsTheCLIs() {
        #expect(ActFields.toolPrefix(of: "claude.ai Linear") == "mcp__claude_ai_Linear__")
        #expect(ActFields.toolPrefix(of: "claude.ai Google Drive") == "mcp__claude_ai_Google_Drive__")
        #expect(ActFields.toolPrefix(of: "Café-1") == "mcp__Caf_-1__")
    }
}

// MARK: - Binding (bind)

@Suite("Binding a tool")
struct ActBindTests {
    /// A Linear binding: the table's every row, in its order, the unset
    /// optional literals absent.
    @Test func aLinearBindingIsMadeFromItsTable() throws {
        let verdict = bindTable(.linearSaveIssueCreate, [frozen("team", "ENG"), modelFilled("title"),
                                                          modelFilled("description")], label: "  ENG triage ")
        let made = try #require(binding(verdict), "\(problems(verdict))")
        #expect(made.fields.map(\.path) == ActKnownTable.linearSaveIssueCreate.rows.map(\.path))
        #expect(made.modelFilledPaths == [path("title"), path("description")])
        #expect(made.fields.first { $0.path == path("team") }?.frozenValue == "ENG")
        #expect(made.fields.first { $0.path == path("project") }?.fieldClass == .absent)
        #expect(made.label == "ENG triage")
        #expect(made.knownTable == .linearSaveIssueCreate && made.engine == .claude && made.mode == .manual)
    }

    /// A Notion binding needs nothing from the user but its label: the fixed
    /// `draft` and both model-filled fields come from the table.
    @Test func aNotionBindingNeedsOnlyItsModelFilledFields() throws {
        let verdict = bindTable(.notionCreatePagesDraft, [
            ActField(path: notionTitle, fieldClass: .modelFilled, kind: .string),
            ActField(path: notionContent, fieldClass: .modelFilled, kind: .string),
        ], label: "My drafts")
        let made = try #require(binding(verdict), "\(problems(verdict))")
        #expect(made.fields.first { $0.path == path("creation_mode") }?.frozenValue == "draft")
    }

    @Test func aRequiredLiteralLeftUnsetIsMissing() {
        #expect(problems(bindTable(.linearSaveIssueCreate, [modelFilled("title"), modelFilled("description")]))
            == [.missingField(path("team"))])
        #expect(problems(bindTable(.slackSendMessage, [modelFilled("message")]))
            == [.missingField(path("channel_id"))])
    }

    /// A table's model-filled row is filled, always.
    @Test func aModelFilledRowLeftOutIsMissing() {
        #expect(problems(bindTable(.linearSaveIssueCreate, [frozen("team", "ENG"), modelFilled("title")]))
            == [.missingField(path("description"))])
        #expect(problems(bindTable(.linearSaveIssueCreate, [frozen("team", "ENG"), modelFilled("title"),
                                                            absent("description")]))
            == [.missingField(path("description"))])
    }

    /// F5: `id` would turn Linear's create into an update of whatever issue
    /// it names; on any binding it is never sent.
    @Test func anUpsertIDIsRefused() {
        let base = [frozen("team", "ENG"), modelFilled("title"), modelFilled("description")]
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("id", "ENG-1")])) == [.upsertID])
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [modelFilled("id")])) == [.upsertID])
        #expect(problems(bindLearned([modelFilled("name"), frozen("id", "x")])) == [.upsertID])
        #expect(problems(bindLearned([modelFilled("name"), frozen("ID", "x")])) == [.upsertID])
        #expect(binding(bindLearned([modelFilled("name"), absent("id")])) != nil)
    }

    /// F1: nothing outside the table is sent; a table's fixed value and a
    /// literal's kind are the table's.
    @Test func aFieldTheTableDoesNotAllowIsRefused() {
        let base = [frozen("team", "ENG"), modelFilled("title"), modelFilled("description")]
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("priority2", 1, kind: .number)]))
            == [.fieldNotAllowed(path("priority2"))])
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("assignee", "me")]))
            == [.fieldNotAllowed(path("assignee"))])
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("labels", "bug")]))
            == [.fieldNotAllowed(path("labels"))])
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("labels", "bug", kind: .array)]))
            == [.fieldNotAllowed(path("labels"))])
        #expect(problems(bindTable(.linearSaveIssueCreate,
                                   [frozen("team", "ENG"), frozen("title", "Fixed"), modelFilled("description")]))
            == [.fieldNotAllowed(path("title"))])
        let notion = [ActField(path: notionTitle, fieldClass: .modelFilled, kind: .string),
                      ActField(path: notionContent, fieldClass: .modelFilled, kind: .string)]
        #expect(problems(bindTable(.notionCreatePagesDraft, notion + [frozen("creation_mode", "public")]))
            == [.fieldNotAllowed(path("creation_mode"))])
        #expect(problems(bindTable(.notionCreatePagesDraft, notion + [frozen("parent", ["page_id": "x"],
                                                                             kind: .object)]))
            == [.fieldNotAllowed(path("parent"))])
    }

    /// The team as a literal, model-filled: never (F1, F3).
    @Test func aLiteralRowIsNeverModelFilled() {
        #expect(problems(bindTable(.linearSaveIssueCreate, [modelFilled("team"), modelFilled("title"),
                                                            modelFilled("description")]))
            .contains(.notModelFillable(path("team"))))
        #expect(problems(bindTable(.slackSendMessage, [modelFilled("channel_id"), modelFilled("message")]))
            .contains(.notModelFillable(path("channel_id"))))
    }

    /// A literal that hides characters is refused, at any depth: it would
    /// send the destination text nobody can read on the card.
    @Test func aLiteralHidingCharactersIsRefused() {
        let base = [modelFilled("title"), modelFilled("description")]
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("team", "E\u{200B}NG")]))
            == [.hiddenCharacters(path("team"))])
        #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("team", "ENG"),
                                                                   frozen("labels", ["bug", "\u{E0041}"],
                                                                          kind: .array)]))
            == [.hiddenCharacters(path("labels"))])
        #expect(problems(bindLearned([modelFilled("name"), frozen("list", ["k\u{202E}": "v"], kind: .object)]))
            == [.hiddenCharacters(path("list"))])
    }

    /// The full M8 review's BINDINGS-4: a literal is held to the rule the
    /// sanitiser strips model text by, not only `InvisibleCharacters`' set —
    /// every default-ignorable scalar but the joiners and a working
    /// variation selector — so the card's `ENG` is never the vendor's `ENG`
    /// and a mark. In a value, an array or an object's key, from the binding
    /// screen or the file alike (both go through `bind`).
    @Test func aLiteralHidingADefaultIgnorableIsRefused() {
        let base = [modelFilled("title"), modelFilled("description")]
        for hidden in ["\u{200E}", "\u{200F}", "\u{00AD}", "\u{2061}", "\u{180E}", "\u{206A}", "\u{1D173}\u{1D174}",
                       "\u{3164}", "\u{FFA0}", "\u{034F}", "\u{115F}"]
        {
            let shown = hidden.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
            #expect(problems(bindTable(.linearSaveIssueCreate, base + [frozen("team", .string("ENG\(hidden)"))]))
                == [.hiddenCharacters(path("team"))], "\(shown)")
            #expect(problems(bindTable(.slackSendMessageDraft, [frozen("channel_id", .string("C0123\(hidden)")),
                                                                modelFilled("message")]))
                == [.hiddenCharacters(path("channel_id"))], "\(shown)")
            #expect(problems(bindLearned([modelFilled("name"),
                                          frozen("list", .object(["k\(hidden)": "v"]), kind: .object)]))
                == [.hiddenCharacters(path("list"))], "\(shown)")
            #expect(ActFields.hidesCharacters(in: "ENG\(hidden)"), "\(shown)")
        }
        // What scripts and emoji need stays bindable: a joiner in an emoji
        // sequence, a non-joiner in Persian, a selector after an emoji.
        for kept in ["👨\u{200D}👩\u{200D}👧", "می\u{200C}خواهم", "❤\u{FE0F}", "ENG"] {
            #expect(binding(bindTable(.linearSaveIssueCreate, base + [frozen("team", .string(kept))])) != nil,
                    "\(kept)")
            #expect(!ActFields.hidesCharacters(in: kept), "\(kept)")
        }
    }

    /// §0.3, §0.6: a learned tool is manual only.
    @Test func learnedToolNeverAuto() {
        #expect(problems(bindLearned([modelFilled("name")], mode: .auto)) == [.autoNotAllowed])
        #expect(binding(bindTable(.linearSaveIssueCreate, [frozen("team", "ENG"), modelFilled("title"),
                                                           modelFilled("description")], mode: .auto))?.mode == .auto)
    }

    /// Known tables win: a tool that has one is bound by it, never learned.
    @Test func aToolWithATableIsBoundByIt() {
        let table = ActKnownTable.linearSaveIssueCreate
        #expect(ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName,
                               knownTable: nil, fields: [modelFilled("title")], label: "ENG",
                               mode: .manual) == .refused([.tableMismatch]))
        #expect(ActFields.bind(engine: .claude, serverName: "claude.ai Notion", toolName: table.toolName,
                               knownTable: table, fields: [modelFilled("title")], label: "ENG",
                               mode: .manual) == .refused([.tableMismatch]))
    }

    /// D1: act runs on Claude only in 1.0.
    @Test func onlyClaudeActs() {
        let table = ActKnownTable.slackSendMessageDraft
        #expect(problems(ActFields.bind(engine: .chatgpt, serverName: table.serverName, toolName: table.toolName,
                                        knownTable: table, fields: [frozen("channel_id", "C1"),
                                                                    modelFilled("message")],
                                        label: "#team", mode: .manual)) == [.engineNotSupported])
    }

    @Test func aToolThatMayNotBeBoundIsRefused() {
        #expect(problems(bindLearned([modelFilled("name")], tool: "delete_task")) == [.toolNotBindable])
        #expect(problems(bindLearned([modelFilled("name")], tool: "create task")) == [.toolNotBindable])
    }

    /// A learned tool's field is one top-level key the CLI's own rule allows
    /// (S8), listed once.
    @Test func aLearnedFieldIsOneKeyListedOnce() {
        #expect(problems(bindLearned([modelFilled("name"), frozen("list id", "1")]))
            == [.badFieldName(path("list id"))])
        #expect(problems(bindLearned([modelFilled("name"), ActField(path: ActFieldPath([.key("a"), .key("b")]),
                                                                    fieldClass: .frozen("x"), kind: .string)]))
            == [.badFieldName(ActFieldPath([.key("a"), .key("b")]))])
        #expect(problems(bindLearned([modelFilled("name"), ActField(path: ActFieldPath([.index(0)]),
                                                                    fieldClass: .absent, kind: .string)]))
            == [.badFieldName(ActFieldPath([.index(0)]))])
        #expect(problems(bindLearned([modelFilled("name"), absent(String(repeating: "a", count: 65))]))
            == [.badFieldName(path(String(repeating: "a", count: 65)))])
        #expect(problems(bindLearned([modelFilled("name"), frozen("list_id", "1"), frozen("list_id", "2")]))
            == [.fieldListedTwice(path("list_id"))])
    }

    /// The user's own classes on a learned tool, where the rules allow them.
    @Test func aLearnedBindingKeepsTheUsersClasses() throws {
        let fields = [modelFilled("name"), modelFilled("markdown_description"), frozen("list_id", "901"),
                      frozen("notify_all", false, kind: .boolean), absent("assignees", kind: .array)]
        let made = try #require(binding(bindLearned(fields)))
        #expect(made.fields == fields)
        #expect(made.knownTable == nil)
        #expect(made.modelFilledPaths == [path("name"), path("markdown_description")])
    }

    @Test func aLearnedFieldTheRulesForbidIsRefused() {
        #expect(problems(bindLearned([modelFilled("name"), modelFilled("assignee")]))
            == [.notModelFillable(path("assignee"))])
        #expect(problems(bindLearned([ActField(path: path("title"), fieldClass: .modelFilled, kind: .number)]))
            == [.notAString(path("title"))])
    }

    /// The label is the user's name for the destination: one visible line of
    /// at most 60 characters.
    @Test func theLabelIsOneVisibleLine() {
        let fields = [modelFilled("name")]
        // A control (BEL, DEL) and an invisible operator are each caught by
        // their own clause; ZWSP and a bidi override by both.
        for label in ["", "   ", "two\nlines", "tab\there", String(repeating: "x", count: 61), "E\u{200B}NG",
                      "\u{202E}gnE", "EN\u{07}G", "EN\u{7F}G", "E\u{2063}NG", "E\u{AD}NG"]
        {
            #expect(problems(bindLearned(fields, label: label)) == [.badLabel], "\(label.debugDescription)")
        }
        #expect(binding(bindLearned(fields, label: String(repeating: "x", count: 60))) != nil)
        #expect(binding(bindLearned(fields, label: "#design-team ✨"))?.label == "#design-team ✨")
    }

    /// Every reason at once, never just the first.
    @Test func everyProblemIsListed() {
        let verdict = ActFields.bind(engine: .chatgpt, serverName: "claude.ai ClickUp",
                                     toolName: "mcp__claude_ai_ClickUp__create_task", knownTable: nil,
                                     fields: [modelFilled("assignee")], label: "", mode: .auto)
        let found = problems(verdict)
        for problem in [ActFieldsProblem.engineNotSupported, .notModelFillable(path("assignee")), .badLabel,
                        .autoNotAllowed]
        {
            #expect(found.contains(problem), "\(problem)")
        }
    }
}
