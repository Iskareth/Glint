//  Copy+Actions.swift — the strings of `actions.json`: Settings › Actions
//  (M5's menu-bar `Actions ▸`, moved in M6a, D21), the Inspector's report —
//  which Settings › Actions shows too — and what the popover says about a
//  chip's engine (M5 lane A1; DESIGN §5, §9.5, decisions L17, L18, L23).
//
//  Every string here is a pure function of values, so `CopyActionsTests`
//  pins each. None takes text from the file: a report names paths, keys
//  Glint knows and counts (`ActionsIssue`), so what is shown — and exported
//  with the Inspector — is never a title, a template or a model id of the
//  user's.

import Foundation
import GlintCore

extension Copy {
    public enum Actions {
        // MARK: - Settings › Actions (DESIGN §9.5, decision L17)

        public static let reveal = "Reveal actions file"
        public static let reload = "Reload actions"

        /// Settings › Actions' status line: `12 actions`, or — when the last
        /// load refused the file — `actions.json has 2 problems`, which the
        /// report under it names one by one. Warnings are not problems: a
        /// file that loads with one says how many actions it has.
        public static func status(_ report: ActionsLoadReport) -> String {
            let errors = report.errors.count
            guard errors > 0 else { return count(report.loaded, "action", "actions") }
            return "actions.json has \(count(errors, "problem", "problems"))"
        }

        // MARK: - The popover (decisions L18, L23)

        /// The chip's `Run on ChatGPT`: the engine an action is pinned to,
        /// when it is not the selected one. `nil` runs on the selected
        /// engine and the footer keeps M4's `⏎ Run`.
        public static func chipEngineName(pin: EnginePin?, selected: EngineID) -> String? {
            guard let pin, pin.engine != selected else { return nil }
            return Copy.label(pin.engine)
        }

        /// The chip's engine for `action`, as `chipEngineName(pin:selected:)`
        /// says it — an action bound to a tool read as pinned to its
        /// binding's engine (Claude), which its values turn runs on whatever
        /// is selected, `model` key or none (the M8 review's BINDINGS-3).
        public static func chipEngineName(for action: Action, selected: EngineID) -> String? {
            guard let engine = action.actBinding?.engine ?? action.pin?.engine, engine != selected else { return nil }
            return Copy.label(engine)
        }

        /// ` · ChatGPT` after the sent prompt, when the turn ran on an engine
        /// other than the selected one (DESIGN decision L18).
        public static func engineNote(ranOn: EngineID, selected: EngineID) -> String? {
            guard ranOn != selected else { return nil }
            return Copy.separator + Copy.label(ranOn)
        }

        /// The sent-prompt row of a chip run: its title on an empty field
        /// (DESIGN §5), and `Polish: make it shorter` with words typed —
        /// what M4 showed, while only the words travel as the typed prompt
        /// beside the action's instruction (decision 18).
        public static func sentPrompt(title: String, typed: String) -> String {
            typed.isEmpty ? title : "\(title): \(typed)"
        }

        // MARK: - Inspector

        public static let inspectorTitle = "Actions"

        /// Where the actions in effect came from, and how many there are.
        public static func source(_ report: ActionsLoadReport) -> String {
            let actions = count(report.loaded, "action", "actions")
            switch report.source {
            case .builtInDefaults: return "Glint's built-in actions (no actions.json) — \(actions)"
            case .file: return "From actions.json — \(actions)"
            }
        }

        /// When the file was last read: `Read at 14:30:05`, on the 24-hour
        /// clock of `timeZone`.
        public static func readAt(_ date: Date, timeZone: TimeZone = .current) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "HH:mm:ss"
            return "Read at \(formatter.string(from: date))"
        }

        /// Said when the last load refused the file.
        public static let keptPrevious = "actions.json was not loaded: one error loads nothing, "
            + "so the actions in effect before it are kept."

        public static let noIssues = "No problems found."

        /// Above what a run found since the last load.
        public static let whileRunning = "Since then:"

        /// Why `Reveal actions file` showed nothing: the call and its
        /// `errno`, or what is wrong with Glint's folder — never a path,
        /// which holds the user's home folder.
        public static func revealFailed(_ error: Error) -> String {
            let lead = "Reveal couldn't write actions.json"
            switch error {
            case let OwnerOnlyFileError.system(_, call, errno): return "\(lead) (\(call), error \(errno))."
            case OwnerOnlyFileError.symlink: return "\(lead): its folder is a symbolic link."
            case OwnerOnlyFileError.notADirectory: return "\(lead): its folder is not a folder."
            case OwnerOnlyFileError.notOwned: return "\(lead): its folder belongs to another user."
            default: return "\(lead)."
            }
        }

        /// The Inspector's `Actions` section as lines, in the order it shows
        /// them — the source and when it was read, the refusal, each issue
        /// (or `No problems found.`), `Since then:` and what a run found, and
        /// why a Reveal wrote nothing. What the Inspector's Export writes
        /// beside the reads, so the file says what the window said. Paths,
        /// keys and counts only, as every line here (`ActionsIssue`).
        public static func reportLines(
            _ report: ActionsLoadReport?,
            runtimeIssues: [ActionsIssue],
            revealFailure: String?,
            timeZone: TimeZone = .current
        ) -> [String] {
            var lines: [String] = []
            if let report {
                lines.append(source(report) + Copy.separator + readAt(report.at, timeZone: timeZone))
                if report.keptPreviousSet { lines.append(keptPrevious) }
                if report.issues.isEmpty, runtimeIssues.isEmpty {
                    lines.append(noIssues)
                } else {
                    lines += report.issues.map(issueLine)
                    if !runtimeIssues.isEmpty { lines += [whileRunning] + runtimeIssues.map(issueLine) }
                }
            }
            if let revealFailure { lines.append(revealFailure) }
            return lines
        }

        /// One line per issue: `Error · $.actions[2].effect — effect must be "text".`
        public static func issueLine(_ issue: ActionsIssue) -> String {
            let severity = switch issue.severity {
            case .error: "Error"
            case .warning: "Warning"
            }
            return "\(severity) · \(issue.path) — \(problem(issue.problem))"
        }

        /// The sentence for a problem. Fixed text, counts and Glint's own
        /// names only.
        public static func problem(_ problem: ActionsProblem) -> String {
            switch problem {
            case let .notJSON(location):
                guard let location else { return "Not JSON." }
                return "Not JSON (line \(location.line), column \(location.column))."
            case let .unreadable(failure):
                return unreadable(failure)
            case .notAnObject:
                return "The file must be one JSON object."
            case .unsupportedVersion:
                return "version must be 1."
            case let .unknownKey(name):
                guard let name else { return "Unknown key." }
                return "Unknown key \"\(name)\"."
            case let .reservedKey(name):
                return "\"\(name)\" is reserved for act mode: only an action's own \"tool\" and \"fields\" hold "
                    + "a binding."
            case let .actBinding(problem):
                return binding(problem)
            case let .unknownActValue(expected):
                return "Must be one of: " + expected.joined(separator: ", ") + "."
            case .notARecipeName:
                return "Not a name Glint keeps out of an act: another tool of the same connector, or another "
                    + "connector, as Glint listed them."
            case let .missingKey(name):
                return "\"\(name)\" is missing."
            case let .wrongType(kind):
                return "Must be \(article(kind))."
            case .effectNotText:
                return "effect must be \"text\"."
            case .invalidID:
                return "id must be 1–40 lowercase letters, digits, dots, underscores or hyphens."
            case let .duplicateID(firstAt):
                return "The same id as \(firstAt)."
            case .emptyTitle:
                return "title is empty."
            case let .titleTooLong(max):
                return "title is longer than \(max) characters."
            case .titleNotOneLine:
                return "title must be one line."
            case .invalidSymbol:
                return "symbol must be an SF Symbol name: letters, digits and dots."
            case .noModes:
                return "modes is empty."
            case .unknownMode:
                return "Not a mode: use read, edit, compose or ask."
            case .modeListedTwice:
                return "This mode is listed twice."
            case .emptyPrompt:
                return "prompt is empty."
            case let .promptTooLong(max):
                return "prompt is longer than \(grouped(max)) characters."
            case let .template(template):
                return self.template(template)
            case let .selectionInMode(mode):
                return "{selection} can't be used in \(mode.rawValue): nothing is selected there."
            case .unknownOutput:
                return "output must be replace, insert, copy or show."
            case let .outputWiderThanMode(mode):
                return "output writes more than \(mode.rawValue) does: an action may only narrow where its answer goes."
            case .modelWithoutEngine:
                return "model must name its engine first: claude, chatgpt, or one of them and a model, "
                    + "as in \"claude:opus\"."
            case .unknownEngine:
                return "Unknown engine: use claude or chatgpt."
            case .emptyModelID:
                return "There is no model after the colon."
            case .invalidModelID:
                return "Not a model id: it must start with a letter or digit and hold only letters, digits "
                    + "and . _ - : [ ]."
            case .hiddenCharacters:
                return "Holds characters that can't be seen."
            case let .moreThanFiveInMode(mode, count):
                return "\(count) actions in \(mode.rawValue): ⌘1–⌘5 reach the first five, and the rest scroll."
            case .titleOverThreeWords:
                return "title is more than three words; a chip reads best as one to three."
            case .contextNeverRead:
                return "{context} is never read in read or ask, so it stays empty there."
            case let .modelNotOffered(engine):
                return "\(Copy.label(engine)) doesn't offer this model, so its default model ran instead."
            }
        }

        /// The sentence for an act binding the rules refuse (M8, lane B):
        /// Glint's words and the field's path when it is plain names — the
        /// load report never carries text of the file's, so a path that is
        /// not is "A field". Lane C's binding screen can say the same.
        public static func binding(_ problem: ActFieldsProblem) -> String {
            func field(_ path: ActFieldPath) -> String {
                path.components.isEmpty ? "A field" : path.description
            }
            switch problem {
            case .toolNotBindable:
                return "This tool can't be connected to an action: Glint binds only tools that create or draft, "
                    + "and none that reach further."
            case .engineNotSupported:
                return "Act mode runs on Claude only."
            case .tableMismatch:
                return "The tool and its table don't match: a tool Glint knows is bound by its table."
            case let .notModelFillable(path):
                return "\(field(path)) can't be filled from the selection: type its value, or leave it unset."
            case let .notAString(path):
                return "\(field(path)) can't be filled from the selection: only text can."
            case .upsertID:
                return "id is never sent: it would change an existing item instead of making a new one."
            case let .fieldListedTwice(path):
                return "\(field(path)) is listed twice."
            case let .badFieldName(path):
                return "\(field(path)) isn't a field name Glint sends: letters, digits and . _ - only."
            case let .missingField(path):
                return "\(field(path)) must be set."
            case .autoNotAllowed:
                return "Only a tool Glint knows can run without review."
            case .badLabel:
                return "label must be one visible line of at most \(ActFields.maxLabelCharacters) characters."
            case let .fieldNotAllowed(path):
                return "\(field(path)) can't be sent this way: the table doesn't allow it."
            case let .hiddenCharacters(path):
                return "\(field(path)) holds characters that can't be seen."
            }
        }

        static func template(_ problem: ActionTemplateProblem) -> String {
            switch problem {
            case let .unknownPlaceholder(at):
                "Unknown placeholder at character \(at + 1): use {selection}, {context} or {language}."
            case let .unbalancedBrace(at):
                "Unmatched brace at character \(at + 1); write a literal brace twice: {{ or }}."
            case let .protectedTag(tag):
                "prompt can't contain Glint's <\(tag)> tag."
            case let .hiddenCharacters(count):
                "prompt holds \(Copy.Actions.count(count, "character", "characters")) that can't be seen."
            }
        }

        static func unreadable(_ failure: ActionsReadFailure) -> String {
            switch failure {
            case .symlink: "actions.json is a symbolic link, which Glint doesn't follow."
            case .notARegularFile: "actions.json is not a regular file."
            case let .tooLarge(cap): "actions.json is larger than \(cap / 1024) KB."
            case let .system(call, errno): "actions.json couldn't be read (\(call), error \(errno))."
            }
        }

        static func article(_ kind: JSONKind) -> String {
            switch kind {
            case .string: "a string"
            case .number: "a number"
            case .array: "a list"
            case .object: "an object"
            }
        }

        static func count(_ value: Int, _ one: String, _ many: String) -> String {
            "\(value) \(value == 1 ? one : many)"
        }

        /// `4,000`: thousands grouped with a comma, as DESIGN's English copy
        /// writes numbers, whatever the system's locale.
        static func grouped(_ value: Int) -> String {
            let digits = String(value.magnitude)
            var out = ""
            for (index, digit) in digits.enumerated() {
                if index > 0, (digits.count - index).isMultiple(of: 3) { out += "," }
                out.append(digit)
            }
            return value < 0 ? "-" + out : out
        }
    }
}
