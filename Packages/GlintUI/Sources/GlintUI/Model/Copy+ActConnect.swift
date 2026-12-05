//  Copy+ActConnect.swift — the words of Settings › Actions' "Connect an
//  action to a tool" (M8 lane C; DESIGN decision 195). Pinned by
//  `CopyActTests`. Each step says what it costs before it costs it.

import Foundation
import GlintCore

extension Copy {
    public enum ActConnect {
        public static let section = "Connect an action to a tool"
        public static let intro =
            "Bind an action to one tool of a connector you added at claude.ai. The action's chip then writes there as you — after a card you read, every time, unless you turn on auto for it."
        public static let start = "Connect…"
        public static let cancel = "Cancel"
        public static let back = "Back"
        public static let done = "Done"

        // MARK: Discovery (free)

        public static let discovering = "Looking for your connectors… This is free: Claude Code lists them without a turn."
        public static func otherServers(_ count: Int) -> String? {
            guard count > 0 else { return nil }
            return count == 1
                ? "1 other server loaded too. Glint never offers it: only claude.ai connectors."
                : "\(count) other servers loaded too. Glint never offers them: only claude.ai connectors."
        }

        public static let noConnectors =
            "No connectors were found. Add one at claude.ai › Settings › Connectors, then look again."

        /// A connector's state, as its row says it.
        public static func connectorState(_ connector: ActConnectFlow.Connector) -> String {
            switch connector.status {
            case "connected": connector.bindable ? "Connected" : "Glint can't bind its tools"
            case "needs-auth": "Sign in again at claude.ai › Settings › Connectors"
            case "pending": "Still connecting"
            case "failed": "Failed to connect"
            case "disabled": "Off at claude.ai"
            default: "Not available"
            }
        }

        public static func connectorNotBindable(_ connector: ActConnectFlow.Connector) -> String {
            let vendor = Act.vendor(connector.name)
            switch connector.status {
            case "connected":
                return "Glint won't bind \(vendor)'s tools: its name, or one of its tools' names, could be mistaken for another's."
            case "needs-auth":
                return "Reconnect \(vendor) at claude.ai › Settings › Connectors, then look again."
            default:
                return "\(vendor) isn't connected. Check it at claude.ai › Settings › Connectors."
            }
        }

        // MARK: Tools

        public static func toolsTitle(_ connector: ActConnectFlow.Connector) -> String {
            "Choose a tool of \(Act.vendor(connector.name))"
        }

        public static func knownTool(_ table: ActKnownTable) -> String {
            switch table {
            case .linearSaveIssueCreate: "Create an issue"
            case .notionCreatePagesDraft: "Create a private draft page"
            case .slackSendMessageDraft: "Save a message draft"
            case .slackSendMessage: "Send a message at once"
            }
        }

        public static let knownToolDetail = "Glint knows this tool's fields."
        public static let learnedToolDetail = "Glint learns its fields first: one small Claude turn."

        public static func notBindable(_ count: Int) -> String? {
            guard count > 0 else { return nil }
            let tools = count == 1 ? "1 other tool" : "\(count) other tools"
            return "\(tools) can't be bound: Glint binds only tools that create, draft, add, comment, annotate or post."
        }

        public static let noTools = "Glint offers no tool of this connector to bind."

        // MARK: Learning the fields (one small turn)

        public static func learnCost(tool: String) -> String {
            "To learn the fields of \(tool), Glint asks Claude for one example call. That is one small Claude turn on your plan. Claude Code refuses the call itself, so nothing is created."
        }

        public static let learn = "Learn its fields"
        public static let learning = "Learning the fields… one small turn."
        public static func learnViolation(tool: String, vendor: String) -> String {
            "Claude may have just run \(tool) with example values — check \(vendor)."
        }

        public static let learnRefused = "Glint couldn't learn this tool's fields. Nothing was created."

        // MARK: The fields

        public static let fieldsTitle = "What each field sends"
        public static func choice(_ choice: ActConnectFlow.Choice) -> String {
            switch choice {
            case .fromSelection: "From the selection"
            case .value: "A value you type"
            case .notSent: "Not sent"
            }
        }

        public static let fixedValue = "Always"
        public static let fromSelectionDetail =
            "Written from what you select, then shown on the card for you to edit before ⌘⏎."
        public static let valueDetail = "Sent exactly as you type it here, every time."

        public static func choiceNotOffered(_ path: ActFieldPath) -> String {
            "\(path.description) can't be sent that way."
        }

        public static func valueNotOfKind(_ path: ActFieldPath, kind: ActFieldKind) -> String {
            let expected = switch kind {
            case .string: "some text, with no hidden characters"
            case .number: "a number"
            case .boolean: "true or false"
            case .object: "a JSON object"
            case .array: "a JSON array"
            case .null: "null"
            }
            return "\(path.description) needs \(expected)."
        }

        // MARK: Label, title, mode

        public static let labelTitle = "Destination name"
        public static let labelPlaceholder = "ENG triage"
        public static let labelDetail = "Your own name for where this writes. The card and What's sent use it; it is never sent."
        public static let chipTitle = "Chip title"
        public static let chipPlaceholder = "File in Linear"

        public static let modeTitle = "How it runs"
        public static let manual = "Manual — a card to read every time"
        public static let auto = "Auto — send without the card"
        public static let autoOnlyKnown = "Auto is offered only for tools Glint knows."
        public static func sendConfirmation(_ label: String) -> String {
            "Sends without review to \(label.isEmpty ? "this destination" : label) as you"
        }

        public static func sendNotConfirmed(_ label: String) -> String {
            "Confirm “\(sendConfirmation(label))” to send without the card, or choose Manual."
        }

        public static let save = "Save action"
        public static let saving = "Saving…"
        public static func saved(_ title: String) -> String {
            "Saved. “\(title)” is a chip now, in Read and Edit."
        }

        public static let couldNotSave = "Glint couldn't write actions.json. Nothing changed."
        public static let fileHasProblems = "actions.json has problems. Fix them, reload, then save again."
        public static let titleNeeded = "Give the chip a title: one line, at most 40 characters."

        /// Why `ActFields.bind` refused the binding, one sentence a reason.
        public static func problem(_ problem: ActFieldsProblem) -> String {
            switch problem {
            case .toolNotBindable: "Glint won't bind this tool."
            case .engineNotSupported: "Actions run on Claude only."
            case .tableMismatch: "This tool isn't the one Glint's table is for."
            case let .notModelFillable(path): "\(path.description) can't be filled from the selection."
            case let .notAString(path): "\(path.description) isn't text, so it can't be filled from the selection."
            case .upsertID: "An id would turn creating into changing something that exists, so it is never sent."
            case let .fieldListedTwice(path): "\(path.description) is listed twice."
            case let .badFieldName(path): "\(path.description) isn't a field name Glint will use."
            case let .missingField(path): "\(path.description) must be set."
            case .autoNotAllowed: "Auto is offered only for tools Glint knows."
            case .badLabel: "Give the destination a name: one line, nothing hidden."
            // Lane B's two, worded once for actions.json and the screen alike
            // (`Copy.Actions.binding`), "A field" where the path is empty.
            case .fieldNotAllowed, .hiddenCharacters: Copy.Actions.binding(problem)
            }
        }

        // MARK: The residue (Settings, beside the actions)

        public static let residueTitle = "What an action can still do"
        public static let residueIntro =
            "Glint binds each action to one tool, freezes where it writes, and shows you the words first. This much stays true anyway:"

        // MARK: An act's note, until dismissed (DESIGN decision 197)

        public static func noteMayHaveHappened(label: String) -> String {
            noteMayHaveHappened(labels: [label])
        }

        /// Every act not dismissed yet, each by its label (the M8 review's
        /// COMMIT-4).
        public static func noteMayHaveHappened(labels: [String]) -> String {
            guard labels.count > 1 else {
                return "An action may have happened while the popover was gone. Check \(labels.first ?? ""): "
                    + "Glint couldn't see how it ended."
            }
            return "Actions may have happened while the popover was gone. Check \(Copy.Act.names(labels, shown: nil)): "
                + "Glint couldn't see how they ended."
        }

        /// The note as Settings › Actions says it: every act that may have
        /// happened, and the spill beside it — neither in the other's place.
        public static func note(_ attention: ActAttention) -> String {
            var sentences: [String] = []
            if !attention.mayHaveHappenedLabels.isEmpty {
                sentences.append(noteMayHaveHappened(labels: attention.mayHaveHappenedLabels))
            }
            if attention.leftAFile { sentences.append(noteSpilled) }
            return sentences.joined(separator: " ")
        }

        public static let noteSpilled =
            "An action's reply was saved by Claude Code in a folder Glint wouldn't remove. Glint never opened it. Look in your Claude Code configuration folder's projects for a glint-act entry."
    }
}
