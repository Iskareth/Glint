//  Copy+Act.swift — the words of act mode in the popover: the Review card,
//  its status, why an act stopped or may have happened, the menu bar's
//  headline after one, and the residue Settings shows (M8 lane C; DESIGN
//  decisions 190–199; research §2.5; THREAT-MODEL §6).
//
//  Every string is a pure function of values, pinned by `CopyActTests`. The
//  card names the destination by the label the user gave it, the connector
//  by its vendor and the tool by its own name; it quotes the act's values
//  only in the fields themselves, and the CLI's reason only verbatim,
//  stripped of escape codes and control characters
//  (`ActReasonText.clean`). Nothing here comes from a model's prose.

import Foundation
import GlintCore

extension Copy {
    public enum Act {
        // MARK: - The residue (constraint 5; THREAT-MODEL §6)

        /// The residue, word for word, in the threat model's order — the
        /// sentences Settings › Actions publishes beside the actions.
        /// `CopyActTests.residueSentencesWordForWord` holds them to
        /// THREAT-MODEL §6, as GlintCore's `ActResidueDocTests` does.
        public static let residue = [
            "A perfectly bound action still writes text whose substance came from whoever wrote what you selected, into a place your colleagues read, under your name.",
            "Notifications go out the moment the action runs, and deleting what it made does not recall them.",
            "Text left in a workspace is read later by other software, other AI agents among it.",
            "Integrations between your tools can carry the text further than the card can show.",
            "A link or address you keep on the card is live; Glint removes only what the model invented.",
            "In auto, nobody reads it before it is sent: text hidden in what you selected can choose the words posted as you.",
            "On a work account, your organisation's Claude Code policy can approve or change an action before Glint is asked; Glint can only tell you afterwards that it may have happened.",
            "Glint trusts the connector's server with what each field means.",
            "Learning a tool's fields runs one small Claude turn on your plan; Glint refuses any call it makes.",
            "Deleting the message does not recall notifications or link previews already fetched.",
            "Claude Code may repeat a call once on a new connection for a tool its server marks as safe to repeat, and Glint cannot see that mark.",
        ]

        /// The residue sentence a card carries (DESIGN decision 192): the
        /// managed-policy one wherever Claude Code's managed settings are on
        /// the Mac (S19); the notifications one for a tool that posts at once;
        /// otherwise the first — the bound verb still writes someone else's
        /// words under the user's name.
        public static func residue(for table: ActKnownTable?, managedPolicy: Bool) -> String {
            if managedPolicy { return residue[6] }
            if table?.sendsAtOnce == true { return residue[1] }
            return residue[0]
        }

        // MARK: - Names

        /// `Linear` for `claude.ai Linear`: the vendor, as the card and the
        /// status say it. A server not named for an account connector is
        /// shown as it is.
        public static func vendor(_ serverName: String) -> String {
            let prefix = "claude.ai "
            guard serverName.hasPrefix(prefix), serverName.count > prefix.count else { return serverName }
            return String(serverName.dropFirst(prefix.count))
        }

        /// The tool's own name, after its server's `mcp__…__` prefix:
        /// `save_issue`. What What's sent and a learned card name.
        public static func toolPart(_ toolName: String, serverName: String) -> String {
            let normalised = String(serverName.unicodeScalars.map { scalar -> Character in
                let allowed = CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII
                    || scalar == "_" || scalar == "-"
                return allowed ? Character(scalar) : "_"
            })
            let prefix = "mcp__\(normalised)__"
            guard toolName.hasPrefix(prefix), toolName.count > prefix.count else { return toolName }
            return String(toolName.dropFirst(prefix.count))
        }

        /// `claude.ai connector · Linear` (research §2.5).
        public static func provenance(_ serverName: String) -> String {
            "claude.ai connector" + separator + vendor(serverName)
        }

        /// The verb in words, with "as you" for everything that writes
        /// (research §2.5).
        public static func verb(table: ActKnownTable?, serverName: String, toolName: String) -> String {
            switch table {
            case .linearSaveIssueCreate: "Create a Linear issue as you"
            case .notionCreatePagesDraft: "Create a private Notion draft as you"
            case .slackSendMessageDraft: "Save a Slack draft as you"
            case .slackSendMessage: "Post to Slack as you, at once"
            case nil: "Run \(toolPart(toolName, serverName: serverName)) on \(vendor(serverName)) as you"
            }
        }

        /// What ⌘⏎ does, as the footer names it.
        public static func commitLabel(_ table: ActKnownTable?) -> String {
            switch table {
            case .linearSaveIssueCreate: "Create issue"
            case .notionCreatePagesDraft: "Create draft"
            case .slackSendMessageDraft: "Save draft"
            case .slackSendMessage: "Post now"
            case nil: "Run as you"
            }
        }

        /// A field's name on the card: a known table's plainer word, or the
        /// learned field's own name.
        public static func fieldName(_ path: ActFieldPath, table: ActKnownTable?) -> String {
            let last = path.placeholder ?? path.description
            guard table != nil else { return last }
            switch last {
            case "title": return "Title"
            case "description": return "Description"
            case "team": return "Team"
            case "project": return "Project"
            case "labels": return "Labels"
            case "state": return "Status"
            case "message": return "Message"
            case "channel_id": return "Channel"
            case "content": return "Content"
            case "creation_mode": return "Kind"
            case "assignee": return "Assignee"
            case "thread_ts": return "Thread"
            case "parent": return "Parent"
            case "icon": return "Icon"
            case "cover": return "Cover"
            default: return last
            }
        }

        /// A frozen literal as the card shows it: a string as it is,
        /// anything else as canonical JSON.
        public static func literal(_ value: JSONValue) -> String {
            if case let .string(text) = value { return text }
            return value.encoded() ?? ""
        }

        /// `Not set: assignee, labels` — the fields left out on purpose.
        public static func notSet(_ names: [String]) -> String? {
            guard !names.isEmpty else { return nil }
            return "Not set: " + names.joined(separator: ", ")
        }

        // MARK: - Who is reached (research §2.5, T22)

        /// Who the act reaches, said before ⌘⏎. Mentions are neutralised by
        /// the sanitiser, so no one is @-mentioned through the values.
        public static func reach(_ table: ActKnownTable?, serverName: String) -> String {
            switch table {
            case .linearSaveIssueCreate:
                "Creates an issue in the team; its subscribers get their usual notifications. No one is @-mentioned."
            case .notionCreatePagesDraft:
                "Creates a private draft only you can see until you share it."
            case .slackSendMessageDraft:
                "Saves a draft in the channel; nothing is posted until you send it in Slack."
            case .slackSendMessage:
                "Posts to the channel now; its members get their usual notifications. No one is @-mentioned."
            case nil:
                "Whatever \(vendor(serverName)) does when this tool runs — Glint can't see that."
            }
        }

        // MARK: - What sanitising did (research §2.5, §0.4)

        /// The report as the card's lines: each removed link listed, each
        /// kept one in full with its text beside it when they differ, each
        /// mention, address and issue key neutralised, the hidden characters
        /// and markup counted, what S0 turned into characters, and any cap.
        /// `Nothing needed removing.` when the report is clean; when the text is
        /// not plain, `heldNotChanged`, or `heldBesideFindings` with anything else
        /// to say.
        public static func sanitising(_ report: ActSanitiserReport, engine: EngineID = .claude) -> [String] {
            var lines: [String] = []
            if !report.removedURLs.isEmpty {
                lines.append("Removed \(count(report.removedURLs.count, "link", "links")): "
                    + report.removedURLs.joined(separator: ", "))
            }
            if !report.keptURLs.isEmpty {
                let kept = report.keptURLs.map { link in
                    guard let text = link.text, text != link.target else { return link.target }
                    return "\(link.target) (shown as “\(text)”)"
                }
                lines.append("Kept \(count(report.keptURLs.count, "link", "links")) you selected or typed: "
                    + kept.joined(separator: ", "))
            }
            if !report.neutralised.isEmpty {
                lines.append("Made inert: " + report.neutralised.map(\.original).joined(separator: ", "))
            }
            if report.strippedCount > 0 {
                lines.append("Removed \(count(report.strippedCount, "hidden character", "hidden characters"))")
            }
            if report.removedMarkupCount > 0 {
                lines.append("Removed \(count(report.removedMarkupCount, "image or tag", "images or tags"))")
            }
            if report.readBackCount > 0 {
                lines.append("Turned character codes like &#96; into the characters they stand for")
            }
            if report.markupHeld > 0 { lines.append(lines.isEmpty ? heldNotChanged : heldBesideFindings) }
            if !report.fixedLinks.isEmpty {
                lines.append("\(count(report.fixedLinks.count, "link", "links")) in the fixed lines, sent as "
                    + "\(Copy.label(engine)) wrote them: " + report.fixedLinks.joined(separator: ", "))
            }
            if report.fixedFindings > 0 { lines.append(fixedNotPlain(report.fixedFindings, engine: engine)) }
            for cap in report.capsHit {
                switch cap {
                case let .field(path, limit):
                    lines.append("\(path.description) is over its \(grouped(limit))-character limit")
                case let .total(limit):
                    lines.append("The fields are over \(grouped(limit)) characters together")
                }
            }
            // A withheld ChatGPT step with nothing else to list: the withheld
            // line says why, and "Nothing needed removing" would contradict it.
            if lines.isEmpty, engine == .chatgpt, report.isWithheld { return [] }
            return lines.isEmpty ? [nothingRemoved] : lines
        }

        /// A conversation's fixed values are never rewritten (`ActSanitiserReport
        /// .fixedFindings`): what the passes found there goes as Claude wrote it.
        public static func fixedNotPlain(_ count: Int, engine: EngineID = .claude) -> String {
            let name = Copy.label(engine)
            return count == 1
                ? "1 fixed line isn't plain text and goes as \(name) wrote it. Read it first."
                : "\(count) fixed lines aren't plain text and go as \(name) wrote them. Read them first."
        }

        public static let nothingRemoved = "Nothing needed removing."
        public static let heldNotChanged =
            "Nothing was changed, but this isn't plain text: it may link, mention or hold hidden words. Read it first."
        /// The same, beside something else the card lists. The gate reads a value
        /// as it was written, so it may be what the list already names; what the
        /// list does not name is what this is for, and it is never left off: one
        /// hidden character or one issue key could otherwise turn it off.
        public static let heldBesideFindings =
            "This wasn't plain text: what isn't listed here may still link, mention or hold hidden words. Read it first."

        // MARK: - The card's lines

        /// The CLI's reason, said as the CLI said it (constraint 4).
        public static func cliReason(_ reason: String, engine: EngineID = .claude) -> String {
            "\(Copy.cliName(engine)) says: " + reason
        }

        /// A ChatGPT step the sanitiser found something in, but that can be
        /// approved (§8): the marks are what to read.
        public static let checkFindings =
            "Check the highlighted names, addresses and issue keys before you approve. Always allow is off for this step."

        /// A ChatGPT step on a workspace plan (§8, D5): its admin's rules are
        /// OpenAI's side, so nothing runs unasked.
        public static let workspacePlan = "Always allow is off on a ChatGPT workspace plan, so every step asks."

        /// Why a ChatGPT step has no approve path (§8), by the sanitiser's
        /// reason (`ActSanitiserReport.Withheld`).
        public static func withheld(_ reason: ActSanitiserReport.Withheld) -> String {
            switch reason {
            case .markupStripped:
                "ChatGPT's step had formatting Glint removed. Turn it down or type what you want instead."
            case .linkNotFromYou:
                "ChatGPT's step has a link that isn't in your text. Turn it down or type what you want instead."
            case .didNotSettle:
                "Glint couldn't make this step's text safe to show. Turn it down or type what you want instead."
            case .slack:
                "This Slack message has names or links to check, so it can't be approved. Turn it down or type what you want instead."
            }
        }

        /// Why an act that asked for auto shows the card (DESIGN decision
        /// 194). `nil` for a manual action: the card is how it runs.
        public static func autoNote(_ why: ActAuto.Why) -> String? {
            switch why {
            case .manualAsked: nil
            case .learnedTool: "Not sent automatically: a learned tool always shows this card."
            case .notOptedIn: "Not sent automatically: auto is not on for this action as it is now."
            case .sendNotConfirmed: "Not sent automatically: sending without review was not confirmed."
            case .managedPolicy: "Not sent automatically: Claude Code's managed settings are on this Mac."
            case .cliReason: "Not sent automatically: Claude Code asked in a way Glint did not expect."
            case .sanitiserFoundSomething: "Not sent automatically: this isn't plain text — read it first."
            case .invocationEnded: "Not sent automatically: the selection or the popover changed."
            case .userEdited: "Not sent automatically: you started editing the card."
            case .tooSoon: "Not sent automatically: this action ran moments ago."
            case .noRule: nil
            case .askedElsewhere:
                "Claude Code's settings on this Mac ask for this one, so Glint asks every time."
            case .addressHeld: "Not sent automatically: it goes to a web or email address — check it first."
            case .turnedDown:
                "Not sent automatically: a call in this message was changed, cancelled or left unanswered."
            case .tooMany: "Not sent automatically: three changes already went without asking for this message."
            // The withheld line says why, in place of Approve.
            case .withheld: nil
            }
        }

        /// Why `engine`'s step shows its card. Claude's are `autoNote(_:)`, word
        /// for word. A ChatGPT step always asks in the one shape it has
        /// (`.showCard("")`), so it says nothing of the CLI or of someone
        /// else's rule: only its findings and the workspace plan are said
        /// (§8); the rest are the same sentences, which name no engine.
        public static func autoNote(_ why: ActAuto.Why, engine: EngineID) -> String? {
            guard engine == .chatgpt else { return autoNote(why) }
            switch why {
            case .managedPolicy: return workspacePlan
            case .sanitiserFoundSomething: return checkFindings
            case .cliReason, .askedElsewhere, .noRule, .manualAsked, .withheld: return nil
            case .learnedTool, .notOptedIn, .sendNotConfirmed, .invocationEnded, .userEdited, .tooSoon, .addressHeld,
                 .turnedDown, .tooMany:
                return autoNote(why)
            }
        }

        /// The line under the fields after an auto act (§0.6): what was sent
        /// is the card itself, read-only.
        public static let sentWithoutReview = "Sent without review (auto). These are the words Glint sent."

        /// The status line while the values turn writes the fields.
        public static func writing(label: String) -> String {
            "Writing the fields for \(label)…"
        }

        /// The card's status, by `ActCardModel.Status`.
        public static func waiting(vendor: String) -> String { "Waiting for \(vendor)…" }
        public static let ready = "Ready. Nothing is sent until you press ⌘⏎."
        public static func sending(label: String) -> String { "Sending to \(label)…" }
        public static func sendingWithoutReview(label: String) -> String {
            "Sending to \(label) without review…"
        }

        public static func sent(vendor: String) -> String { "Done. \(vendor) answered:" }
        public static let tooLongToShow = "Done. The reply was too long to show."
        public static func vendorError(vendor: String) -> String {
            "\(vendor) answered with an error. Nothing was retried:"
        }

        /// Expired on a card that was Ready: ⌘⏎ starts again and sends on the
        /// new Ready, if that asks what this one did (`ActExpiry`).
        public static let expired =
            "Nothing was sent: the card waited five minutes. ⌘⏎ starts again and sends these values."
        /// Expired on a card that was never Ready — it may have only just
        /// appeared, so it waited for nothing: ⌘⏎ starts again and sends
        /// nothing, and the new Ready waits for a ⌘⏎ of its own (the M8
        /// review's CR-1).
        public static let expiredBeforeReady =
            "Nothing was sent: five minutes ran out before this card was ready. ⌘⏎ starts again, and nothing is sent until you press ⌘⏎ once more."
        public static let withdrawing = "Claude Code withdrew the request. Checking that nothing ran…"

        // MARK: - Why an act stopped: nothing was approved

        /// Why an act ended before anything was approved, as the card and
        /// the log say it. GlintEngines' `ActRefusal` [Engines] mapped by App,
        /// with what only Glint knows — the values turn's — beside it.
        public enum Stop: Sendable, Equatable {
            /// Another act, discovery or learn is running.
            case busy
            /// `claude` could not be found or started.
            case couldNotStart
            /// The connector was absent or still connecting after the polls.
            case connectorNotReady(vendor: String)
            /// It needs signing in again at claude.ai, failed, or is off.
            case reconnect(vendor: String)
            /// The bound tool is no longer among the connector's tools.
            case toolMissing(vendor: String)
            /// Claude Code changed in a way this Glint does not know: a
            /// capability the recipe relies on is gone, or an answer came in
            /// a shape act mode was not built against (`ActRefusal
            /// .isCLIChange` [Engines]; the owner, 2026-11-17).
            case cliChanged
            /// The act process was not set up as Glint asked: another server,
            /// tool, mode or plugin, a collision, an answer of a shape act
            /// mode does not take (that is not Claude Code changing).
            case setupDiffered
            /// The CLI stopped answering mid-turn, with nothing of Glint's
            /// pending (`ActRules.turnSilence`): a stall, not a change.
            case stalled
            /// The model's call was not the bound one, byte for byte.
            case callDiffered
            /// The model answered in words, without the call.
            case noCall
            /// Esc, a close, sleep or quit before ⌘⏎.
            case cancelled
            /// The CLI took its request back, and nothing ran.
            case withdrawn
            /// The process ended before ⌘⏎.
            case processDied
            /// The card's values did not fit the binding.
            case inputRejected
            /// The values turn's reply was not one JSON object of the fields.
            case valuesRefused
            /// The values turn did not finish.
            case valuesFailed
            /// The values are over a field's limit, or 20,000 characters
            /// together: refused, never cut.
            case overCap
            /// A field holds characters that cannot be seen.
            case hiddenCharacters
            /// The binding cannot be made into an act (lane B's rules, or a
            /// name Glint will not put on a command line).
            case bindingUnusable
            /// The AI the act runs on is not set up.
            case engineNotReady
            /// The words named a connection discovery has not listed.
            case connectionNotListed(vendor: String)
            /// Acting with Claude is off: its breaker tripped after a call
            /// Glint never allowed ran (lane W, `ActBreaker` [Core]).
            case breakerTripped
            /// Acting with the engine is off: its Experimental switch (acting
            /// with ChatGPT, D13; `ActRefusal.actingOff` [Engines]).
            case actingOff(EngineID)
            /// The act session refused an approval of a step it had withheld
            /// (`ActRefusal.approvalWithheld` [Engines]).
            case approvalWithheld
            /// A call that would attach a file from the Mac, turned down
            /// before it ran (T41; `ActRefusal.fileFromMac` [Engines]).
            case fileFromMac
            /// The step has no approve path: the card's own reason
            /// (`ActCardModel.withheld`).
            case withheld(ActSanitiserReport.Withheld)
        }

        /// The sentence for `stop`. Each says nothing was sent.
        public static func stopped(_ stop: Stop, engine: EngineID = .claude) -> String {
            // Claude's sentences are word for word as they were; ChatGPT's are
            // the same through its names: `ChatGPT`, and `Codex` where the
            // sentence names the program (§8).
            let name = Copy.label(engine)
            let program = Copy.cliName(engine)
            return switch stop {
            case .busy: "Another action is still running. Nothing was sent."
            case .couldNotStart: "Glint couldn't start \(program). Nothing was sent."
            case let .connectorNotReady(vendor): "\(vendor) didn't connect in time. Nothing was sent."
            case let .reconnect(vendor):
                engine == .claude
                    ? "Reconnect \(vendor) at claude.ai › Settings › Connectors. Nothing was sent."
                    : "Reconnect \(vendor) in ChatGPT's settings. Nothing was sent."
            case let .toolMissing(vendor):
                "\(vendor) no longer offers this tool. Connect the action again in Settings › Actions. Nothing was sent."
            case .cliChanged:
                "\(program) changed in a way this version of Glint doesn't know yet, so actions are off until Glint updates. Nothing was sent."
            case .setupDiffered: "\(program) didn't set up the action as Glint asked. Nothing was sent."
            case .stalled: "\(program) stopped answering, so Glint ended the action. Nothing was sent."
            case .callDiffered: "\(name) didn't make exactly the call Glint asked for. Nothing was sent."
            case .noCall: "\(name) answered without making the call. Nothing was sent."
            case .cancelled: "Cancelled. Nothing was sent."
            case .withdrawn: "\(program) withdrew the request. Nothing was sent."
            case .processDied: "\(program) stopped before anything was sent."
            case .inputRejected: "These values don't fit the action. Nothing was sent."
            case .valuesRefused: "\(name)'s draft of the fields wasn't usable. Nothing was sent."
            case .valuesFailed: "\(name) couldn't write the fields. Nothing was sent."
            case .overCap: "The text is over the action's limit. Nothing was sent, and nothing was cut."
            case .hiddenCharacters: "A field holds characters that can't be seen. Remove them first."
            case .bindingUnusable: "This action can't be used as it is. Connect it again in Settings › Actions."
            case .engineNotReady: "Actions run on \(name), which isn't ready. Nothing was sent."
            case let .connectionNotListed(vendor):
                "\(vendor) isn't connected. Connect it in Settings › Connections. Nothing was sent."
            case .breakerTripped: Copy.Resilience.breakerHolds(engine)
            case let .actingOff(off): Connect.actingOff(off) + " Nothing was sent."
            case .approvalWithheld: "\(name)'s step can't be approved as it is. Nothing was sent."
            case .fileFromMac: fileFromMac(engine)
            case let .withheld(reason): withheld(reason)
            }
        }

        /// A call that would attach a file from the Mac, turned down (§8, T41).
        public static func fileFromMac(_ engine: EngineID) -> String {
            "\(Copy.label(engine)) tried to attach a file from your Mac, so Glint turned that step down. Nothing was sent."
        }

        // MARK: - The act conversation (the owner's block of 2026-11-12)

        /// The popover's words for an act conversation (the build spec §6;
        /// DESIGN decisions 260–265), pinned by `CopyActTests`. Glint names the
        /// connections, the tools by their own names and the user's rules;
        /// Claude's own words are its streamed answer, shown inert, never here.
        public enum Conversation {
            // MARK: The live line, while Claude works

            /// `Connecting to Linear…`, `Connecting to Linear and Slack…`.
            public static func connecting(_ connections: [String]) -> String {
                "Connecting to \(names(connections, shown: nil))…"
            }

            public static let working = "Claude is working…"
            /// `ChatGPT is working…`: `working`, by engine.
            public static func working(_ engine: EngineID) -> String {
                "\(Copy.label(engine)) is working…"
            }
            public static let revising = "Revising…"

            /// `Listing teams in Linear…`: a lookup under way, said from the
            /// tool's own name — its first word as a verb, the rest as what it
            /// looks at — or `Looking in Linear…` when the name says nothing
            /// Glint can read.
            public static func looking(toolPart: String, connection: String) -> String {
                let (verb, rest) = toolWords(toolPart, connection: connection)
                guard let gerund = verb.flatMap({ lookupVerbs[$0]?.gerund }) else { return "Looking in \(connection)…" }
                return ([gerund] + rest + ["in", connection]).joined(separator: " ") + "…"
            }

            public static func sending(_ connection: String) -> String { "Sending to \(connection)…" }
            public static func sendingUnread(_ connection: String) -> String {
                "Sending to \(connection) without asking…"
            }

            // MARK: The steps

            /// The folded lookups: `Looked in Linear · 3 steps`.
            public static func trail(connection: String, count: Int) -> String {
                "Looked in \(connection)" + separator + Act.count(count, "step", "steps")
            }

            /// One lookup that ran, in the trail or on its own row: `Listed
            /// teams in Linear`, or `Looked in Linear · list_things`.
            public static func lookedUp(toolPart: String, connection: String) -> String {
                let (verb, rest) = toolWords(toolPart, connection: connection)
                guard let past = verb.flatMap({ lookupVerbs[$0]?.past }) else {
                    return "Looked in \(connection)" + separator + toolPart
                }
                return ([past] + rest + ["in", connection]).joined(separator: " ")
            }

            /// `Created in Linear · save_issue`: a write that ran. The verb is
            /// the tool's own first word in the past, and `Done` when Glint
            /// cannot read one; what was made is the vendor's reply, inert.
            public static func sent(toolPart: String, connection: String) -> String {
                let (verb, _) = toolWords(toolPart, connection: connection)
                let past = verb.flatMap { writeVerbs[$0] } ?? "Done"
                return "\(past) in \(connection)" + separator + toolPart
            }

            public static func sentUnread(toolPart: String, connection: String) -> String {
                "Sent without asking (Always allow)" + separator + connection + separator + toolPart
            }

            public static func sendingUnread(toolPart: String, connection: String) -> String {
                "Sending without asking (Always allow)" + separator + connection + separator + toolPart
            }

            public static func vendorError(toolPart: String, connection: String) -> String {
                "\(connection) answered with an error" + separator + toolPart + ". Nothing was retried."
            }

            public static func notSent(_ why: ActStep.NotSent, engine: EngineID = .claude) -> String {
                switch why {
                case .changed: "Not sent — you asked for a change."
                case .declined: "Not sent. You cancelled."
                case .expired: "Not sent — it waited five minutes for you."
                case .withdrawn: "Not sent — \(Copy.cliName(engine)) withdrew it."
                case let .refused(sentence): "Not sent — \(sentence)"
                }
            }

            public static func mayHaveHappened(_ connection: String) -> String {
                "May have happened — check \(connection)."
            }

            public static let tooLongToShow = "The reply was too long to show."

            /// The addresses a lookup carried, on its row: `With
            /// https://example.com/q3, ana@example.com`.
            public static func carried(_ addresses: [String]) -> String {
                "With " + addresses.joined(separator: ", ")
            }
            /// What a held call's card said when the conversation ended under it.
            public static let endedBeforeAnswer = "the conversation ended before you answered."

            /// Every word an unread call sent, a line per field: `title:
            /// Export reports as CSV`. In leaf order, every leaf, each whole.
            public static func words(of input: JSONValue) -> [String] {
                ActProposal.leaves(of: input).map { leaf in
                    fieldLabel(leaf.path) + ": " + Act.literal(leaf.value)
                }
            }

            /// VoiceOver's value for the trail's line.
            public static let trailOpen = "Open"
            public static let trailClosed = "Closed"

            /// VoiceOver's label for a card a change replaced.
            public static func supersededLabel(_ title: String) -> String { "Replaced by your change: \(title)" }

            /// `1 more waiting`.
            public static func moreWaiting(_ count: Int) -> String { "\(count) more waiting" }

            // MARK: The card

            public static let approve = "Approve"
            public static let alwaysAllow = "Always allow"
            public static let cancel = "Cancel"
            public static let change = "Change"

            /// `team`, `channel id`; a nested field by its whole path:
            /// `pages › 0 › title`.
            public static func fieldLabel(_ path: ActFieldPath) -> String {
                let parts = path.components.map { component -> String in
                    switch component {
                    case let .key(key): key.replacingOccurrences(of: "_", with: " ")
                    case let .index(index): String(index)
                    }
                }
                return parts.joined(separator: " › ")
            }

            // MARK: How a turn ended, and the conversation

            public static let maxTurns = "Claude stopped after 12 steps — say how to go on."
            /// `maxTurns`, by engine.
            public static func maxTurns(_ engine: EngineID) -> String {
                "\(Copy.label(engine)) stopped after 12 steps — say how to go on."
            }

            /// Sentence 10 (OWNER-CHECKS 756): the engine read from a connected
            /// app on its own, so the act ended. The owner chose this, the
            /// main draft, word for word on 2026-12-03; it is said from here
            /// alone.
            public static func resourceRead(_ engine: EngineID) -> String {
                "\(Copy.label(engine)) started reading from one of your connected apps on its own, so Glint ended the "
                    + "action. It may already have read something."
            }

            public static func turnError(_ text: String?, engine: EngineID = .claude) -> String {
                let base = "\(Copy.cliName(engine)) ended the turn with an error."
                guard let text, !text.isEmpty else { return base }
                return base + " It said: " + text
            }

            public static func ended(_ end: ActConversationModel.End) -> String {
                switch end {
                case .closed: "This conversation has ended."
                case .idle: "This conversation ended after ten minutes without a reply."
                case let .refused(sentence), let .mayHaveHappened(sentence): sentence
                case let .resourceRead(sentence, _): sentence
                }
            }

            // MARK: The field and the footer

            /// `Ask Claude with Linear`: what ⏎ does in Prompt when the words
            /// route (spec §8).
            public static func askWith(_ connections: [String], engine: EngineID = .claude) -> String {
                let named = connections.map { ActProposal.connectionName($0, engine: engine) }
                return "Ask \(Copy.label(engine)) with \(names(named, shown: nil))"
            }

            /// `This conversation has Linear only`: a reply names a connection
            /// the conversation was not started with, which Claude cannot use.
            public static func scopeOnly(_ connections: [String]) -> String {
                "This conversation has \(names(connections, shown: nil)) only"
            }

            public static let reply = "Reply"
            public static let end = "End"
            public static let close = "Close"
            public static let placeholderCard = "Type a change, or ⌘⏎ to approve"
            /// A withheld step's field: it cannot be approved, so ⌘⏎ is never
            /// named (acting with ChatGPT, M4).
            public static let placeholderWithheld = "Type what you want instead"
            public static let placeholderReply = "Reply to continue"

            // MARK: Reading a tool's name

            /// A lookup's verb, as the live line and the step say it.
            static let lookupVerbs: [String: (gerund: String, past: String)] = [
                "list": ("Listing", "Listed"), "get": ("Reading", "Read"), "read": ("Reading", "Read"),
                "fetch": ("Fetching", "Fetched"), "view": ("Reading", "Read"), "show": ("Reading", "Read"),
                "describe": ("Reading", "Read"), "search": ("Searching", "Searched"), "find": ("Finding", "Found"),
                "lookup": ("Looking up", "Looked up"), "query": ("Querying", "Queried"),
                "whoami": ("Checking who you are", "Checked who you are"),
            ]

            /// A write's first word, in the past.
            static let writeVerbs: [String: String] = [
                "create": "Created", "save": "Saved", "update": "Updated", "send": "Sent", "post": "Posted",
                "add": "Added", "delete": "Deleted", "remove": "Removed", "archive": "Archived", "move": "Moved",
                "edit": "Edited", "set": "Set", "mark": "Marked", "assign": "Assigned", "draft": "Drafted",
                "comment": "Commented", "reply": "Replied", "schedule": "Scheduled", "upsert": "Saved",
                "resolve": "Resolved", "close": "Closed", "invite": "Invited", "attach": "Attached", "share": "Shared",
            ]

            /// A tool's own words: its first, as a verb, and the rest, with the
            /// connection's name dropped from the front (`notion-search` →
            /// search; `slack_read_channel` → read, channel).
            static func toolWords(_ toolPart: String, connection: String) -> (verb: String?, rest: [String]) {
                let name = Set(ActTitle.keyWords(of: connection) + [connection.lowercased()])
                var words = ActTitle.keyWords(of: toolPart)[...]
                while words.count > 1, let first = words.first, name.contains(first) { words = words.dropFirst() }
                guard let first = words.first else { return (nil, []) }
                return (first, Array(words.dropFirst()))
            }
        }

        // MARK: - Settings › Connections (the build spec §7; DESIGN decision 265)

        public enum Connections {
            public static let section = "Your connections"
            public static let intro =
                "Glint acts through the connectors you added at claude.ai. Name one when you type and Claude works with it: it looks things up without asking, and asks before it changes anything — unless you set a tool otherwise below."
            /// The pane's opening line, by engine: Claude's is `intro`.
            public static func intro(_ engine: EngineID) -> String {
                switch engine {
                case .claude: intro
                case .chatgpt:
                    "Glint acts through the apps you connected in ChatGPT. Name one when you type and ChatGPT works with it: it looks things up without asking, and asks before it changes anything, unless you set a tool otherwise below."
                }
            }

            // MARK: Acting with ChatGPT's switch (§8)

            public static let actWithChatGPT = "Act with ChatGPT"
            public static let experimental = "Experimental"
            /// The owner's words (2026-12-02), after the tag.
            public static let lessTested = "Less tested than acting with Claude."
            /// The row as it reads: `Experimental · Less tested than acting with Claude.`
            public static var experimentalLine: String { experimental + separator + lessTested }
            public static let connect = "Connect"
            public static let reconnect = "Reconnect"
            public static let refresh = "Refresh"
            public static let refreshing = "Refreshing…"
            public static let connected = "Connected"
            public static let needsSignIn = "Needs sign-in"
            public static let stillConnecting = "Connecting…"
            public static let failed = "Failed to connect"
            public static let off = "Off at claude.ai"
            public static let notConnected = "Not connected"

            /// A connection's state as its row says it, by what discovery read.
            /// A status it has no word for is not connected, as far as Glint
            /// can say.
            public static func state(_ status: String?) -> String {
                switch status {
                case "connected": connected
                case "pending": stillConnecting
                case "needs-auth": needsSignIn
                case "failed": failed
                case "disabled": off
                default: notConnected
                }
            }

            /// A listed connection's button, by what discovery read: none while
            /// it works or is still connecting, `Reconnect` where the user has
            /// something to do at claude.ai, `Connect` where Glint has no word
            /// for its state — the row then says `Not connected` (DESIGN
            /// decision 350; owner, 2026-11-23: "Connected" beside "Reconnect"
            /// read as a contradiction).
            public static func button(_ status: String?) -> String? {
                switch status {
                case "connected", "pending": nil
                case "needs-auth", "failed", "disabled": reconnect
                default: connect
                }
            }

            /// `Tools · 4 look things up, 12 change things`.
            public static func tools(lookups: Int, writes: Int) -> String {
                var parts: [String] = []
                if lookups > 0 { parts.append("\(lookups) look\(lookups == 1 ? "s" : "") things up") }
                if writes > 0 { parts.append("\(writes) change\(writes == 1 ? "s" : "") things") }
                return "Tools" + separator + (parts.isEmpty ? "none listed" : parts.joined(separator: ", "))
            }

            /// A tool's kind, under its name.
            public static func kind(_ kind: ActToolKind) -> String {
                switch kind {
                case .read: "Looks things up"
                case .webRead: "Looks things up at a web address"
                case .write: "Changes things"
                }
            }

            /// A rule as the picker says it; the default is marked.
            public static func rule(_ rule: ActToolRule) -> String {
                switch rule {
                case .allow: "Always allow"
                case .ask: "Ask"
                case .never: "Never"
                }
            }

            public static func ruleIsDefault(_ rule: ActToolRule) -> String { "\(self.rule(rule)) (default)" }

            public static let showTools = "Show tools"
            public static let hideTools = "Hide tools"
            public static let resetRules = "Reset to defaults"
            public static let defaultsAre = "By default lookups run without asking, and changes ask."
            public static let webReadsSection = "Lookups at web addresses"
            public static let webReads = "Let lookups that open web addresses run without asking"
            /// What a lookup at a web address risks, said wherever one may be
            /// let run without asking: this switch, and a web read's card that
            /// offers Always allow (`ActCardModel.alwaysAllowWarning`).
            public static let webAddressRisk =
                "it could carry words from your selection to an address the selection names."
            public static let webReadsDetail = "Off, a lookup that takes a web address asks first: " + webAddressRisk
            /// Over a web read's buttons when the card offers Always allow:
            /// pressed, the tool runs unasked from the next conversation on
            /// (THREAT-MODEL T37), with the switch's own warning.
            public static let alwaysAllowWebRead =
                "Always allow lets this lookup open web addresses without asking from your next conversation on: "
                    + webAddressRisk

            /// The residue as an act conversation has it, in the threat model's
            /// order: no learning, Always allow as the user's own choice, and
            /// what a conversation adds.
            public static let residue = [
                Act.residue[0], Act.residue[1], Act.residue[2], Act.residue[3], Act.residue[4],
                "Claude reads what you selected and what your tools send back, and text someone else wrote can steer which tool it picks, where, and with which words: the preview, which shows every field before a change, is the guard.",
                "Lookups run without asking, and a search can carry words from your selection to the connection.",
                "Under Always allow nobody reads the words first: text hidden in what you selected can choose the words posted as you. At most three go unread for each message you send.",
                Act.residue[6], Act.residue[7], Act.residue[9], Act.residue[10],
            ]

            public static let residueIntro =
                "Glint shows you every change first, unless you set its tool to Always allow, and sends nothing until you approve it. This much stays true anyway:"

            /// The residue for acting with `engine` (constraint 5), keyed per
            /// engine (lane N of acting with ChatGPT, 2026-12-01): Claude's is
            /// `residue`, word for word. ChatGPT's is **none yet**: its
            /// sentences are drafts (the act design's §10, the draft T40–T46's
            /// list) until THREAT-MODEL §6 holds them and their word-for-word
            /// tests do, and acting with ChatGPT is never offered without them.
            public static func residue(for engine: EngineID) -> [String]? {
                switch engine {
                case .claude: residue
                case .chatgpt: nil
                }
            }
        }

        // MARK: - After an allow: it may have happened

        /// Why an act may have happened without Glint knowing how it ended:
        /// GlintEngines' `ActViolation` [Engines], mapped by App.
        public enum MayHaveHappened: Sendable, Equatable {
            /// Something other than Glint approved the call.
            case approvedElsewhere
            /// Claude Code ran a call Glint did not allow.
            case otherCall
            /// A second call came after the allow.
            case secondCall
            /// The request was withdrawn as Glint's answer crossed it.
            case withdrawn
            /// The process ended — closed, slept, quit, timed out — before the
            /// vendor's answer.
            case endedBeforeAnswer
            /// The turn ended with no answer for the call.
            case noAnswer
        }

        /// "May have happened — check <destination>", with why.
        public static func mayHaveHappened(_ why: MayHaveHappened, label: String,
                                           engine: EngineID = .claude) -> String
        {
            let program = Copy.cliName(engine)
            let detail = switch why {
            case .approvedElsewhere: "Something other than Glint approved the call."
            case .otherCall: "\(program) ran a call Glint didn't approve."
            case .secondCall: "\(program) made a second call."
            case .withdrawn: "\(program) withdrew the request as Glint sent it."
            case .endedBeforeAnswer: "Glint stopped waiting before the answer came."
            case .noAnswer: "The answer never came back."
            }
            return "This may have happened — check \(label). " + detail
        }

        // MARK: - The menu bar (DESIGN decision 197)

        /// The headline after an act that may have happened while the
        /// popover was gone.
        public static func headlineMayHaveHappened(label: String) -> String {
            headlineMayHaveHappened(labels: [label])
        }

        /// Every act that may have happened and is not dismissed yet, by its
        /// label (the M8 review's COMMIT-4): `An action may have happened —
        /// check ENG triage.`; `Actions may have happened — check ENG triage
        /// and #eng.`; past three names, `… and 2 more.` — Settings › Actions
        /// names them all.
        public static func headlineMayHaveHappened(labels: [String]) -> String {
            guard labels.count > 1 else { return "An action may have happened — check \(labels.first ?? "")." }
            return "Actions may have happened — check \(names(labels, shown: 3))."
        }

        /// The headline when an act left something on disk Glint would not
        /// remove (§0.7): never opened, only reported.
        public static let headlineSpilled = "An action left a file Glint couldn't remove."
        public static let headlineAction = "Show in Settings…"
        public static let dismissNote = "Dismiss"

        // MARK: - The footer

        public static let nextField = "Next field"
        public static let cancel = "Cancel"
        public static let close = "Close"
        public static let startAgain = "Start again"
        public static let startAgainAndSend = "Start again and send"

        // MARK: - Accessibility

        public static let cardLabel = "Review card"
        public static func fieldLabel(_ name: String) -> String { "\(name), filled from the selection" }

        // MARK: - Helpers

        static func count(_ value: Int, _ one: String, _ many: String) -> String {
            "\(value) \(value == 1 ? one : many)"
        }

        /// `A`, `A and B`, `A, B and C`; past `shown` names, `A, B, C and 2
        /// more`. `shown: nil` names every one.
        public static func names(_ names: [String], shown: Int?) -> String {
            let limit = shown ?? names.count
            if names.count > limit, limit > 0 {
                return names.prefix(limit).joined(separator: ", ") + " and \(names.count - limit) more"
            }
            guard let last = names.last else { return "" }
            guard names.count > 1 else { return last }
            return names.dropLast().joined(separator: ", ") + " and " + last
        }

        /// `20,000`.
        static func grouped(_ value: Int) -> String {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.numberStyle = .decimal
            formatter.groupingSeparator = ","
            formatter.usesGroupingSeparator = true
            return formatter.string(from: NSNumber(value: value)) ?? String(value)
        }
    }
}

/// The CLI's reason as the card shows it: verbatim, with ANSI escape
/// sequences, control characters and the characters Glint refuses as hidden
/// taken out, and line breaks as spaces (research §2.4 check 5: 2.1.278's
/// schema notes `decision_reason` can carry ANSI escapes).
public enum ActReasonText {
    public static func clean(_ raw: String) -> String {
        var out = ""
        let scalars = Array(raw.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\u{1B}" || scalar == "\u{9B}" {
                index = endOfEscape(in: scalars, from: index)
                continue
            }
            if scalar == "\n" || scalar == "\r" || scalar == "\t" {
                out.unicodeScalars.append(" ")
            } else if scalar != "\u{FEFF}", !InvisibleCharacters.containsHidden(String(scalar)) {
                // Asked one scalar at a time, so a variation selector has no
                // base and goes too: a reason needs none.
                out.unicodeScalars.append(scalar)
            }
            index += 1
        }
        let collapsed = out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return collapsed.trimmingCharacters(in: .whitespaces)
    }

    /// The index after the escape sequence starting at `start`: CSI (`ESC [`
    /// or U+009B, up to a final byte in `@`…`~`), OSC (`ESC ]`, up to BEL or
    /// `ESC \`), or a two-character escape.
    private static func endOfEscape(in scalars: [Unicode.Scalar], from start: Int) -> Int {
        var index = start + 1
        let isCSI = scalars[start] == "\u{9B}" || (index < scalars.count && scalars[index] == "[")
        let isOSC = scalars[start] == "\u{1B}" && index < scalars.count && scalars[index] == "]"
        if scalars[start] == "\u{1B}", index < scalars.count, isCSI || isOSC { index += 1 }
        if isCSI {
            while index < scalars.count {
                let value = scalars[index].value
                index += 1
                if (0x40 ... 0x7E).contains(value) { break }
            }
            return index
        }
        if isOSC {
            while index < scalars.count {
                if scalars[index] == "\u{07}" { return index + 1 }
                if scalars[index] == "\u{1B}", index + 1 < scalars.count, scalars[index + 1] == "\\" { return index + 2 }
                index += 1
            }
            return index
        }
        return min(start + 2, scalars.count)
    }
}
