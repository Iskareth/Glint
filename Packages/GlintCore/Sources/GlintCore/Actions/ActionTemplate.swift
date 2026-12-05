//  ActionTemplate.swift — an action's instruction, with its placeholders
//  (PLAN §3.4, M5 lane A1).
//
//  A template is text the user may have written or imported, and it goes in
//  front of the model on every run of its chip. So it is held to what a voice
//  is held to (THREAT-MODEL T15): no hidden characters, and none of the tags
//  Glint frames data with — a template that could open or close `<selection>`
//  could make the model read the user's selection as an instruction, or an
//  instruction as the selection.
//
//  Its placeholders are **references, never the text they name**:
//  `{selection}` becomes "the selected text (in the selection block)", and
//  the selection itself travels once, in its own frame (PLAN §4.5). `expand`
//  takes no selection, context or window title at all, so an instruction can
//  carry nothing from the screen however the template is written. The
//  references name their frames without angle brackets: the instruction is
//  data like any other text inside the envelope, and `PromptBuilder` would
//  disarm a tag written there with a zero-width space.

import Foundation

public struct ActionTemplate: Sendable, Equatable {
    public enum Segment: Sendable, Equatable {
        case text(String)
        /// `{selection}` — Read and Edit only (`ActionsFile`).
        case selection
        /// `{context}` — the text around the selection or the caret, which
        /// lane A2 read in Edit and Compose until M10a. Still parsed; an
        /// action using it is never offered (D1, `ActionAvailability`).
        case context
        /// `{language}` — the user's first preferred language, in English
        /// (`ActionLanguage`).
        case language
    }

    public let segments: [Segment]

    /// What `{selection}` expands to. The selected text itself is in the
    /// `<selection>` frame, sent once.
    public static let selectionReference = "the selected text (in the selection block)"
    /// What `{context}` expands to.
    public static let contextReference = "the surrounding text (in the context block)"

    init(segments: [Segment]) {
        self.segments = segments
    }

    public var usesSelection: Bool { segments.contains(.selection) }
    public var usesContext: Bool { segments.contains(.context) }
    public var usesLanguage: Bool { segments.contains(.language) }

    /// The template as `actions.json` writes it: placeholders in braces, a
    /// literal brace doubled. `parse(source)` gives this template back.
    public var source: String {
        segments.map { segment in
            switch segment {
            case let .text(text):
                text.replacingOccurrences(of: "{", with: "{{").replacingOccurrences(of: "}", with: "}}")
            case .selection: "{selection}"
            case .context: "{context}"
            case .language: "{language}"
            }
        }.joined()
    }

    /// The instruction a run of this action sends: every placeholder replaced
    /// by its fixed reference, `{language}` by `language`. Nothing else goes
    /// in — this is the only way an `ActionInstruction` is made.
    public func expand(title: String, language: String) -> ActionInstruction {
        let text = segments.map { segment in
            switch segment {
            case let .text(text): text
            case .selection: Self.selectionReference
            case .context: Self.contextReference
            case .language: language
            }
        }.joined()
        return ActionInstruction(title: title, text: text)
    }

    // MARK: - Parsing

    /// The template in `source`, or every problem with it.
    public static func parse(_ source: String) -> Result<ActionTemplate, ActionTemplateProblems> {
        var problems: [ActionTemplateProblem] = []
        let hidden = InvisibleCharacters.scan(source)
        if !hidden.isEmpty { problems.append(.hiddenCharacters(count: hidden.count)) }
        problems += protectedTags(in: source).map(ActionTemplateProblem.protectedTag)

        let (segments, braceProblems) = scan(source)
        problems += braceProblems
        guard problems.isEmpty else { return .failure(ActionTemplateProblems(problems: problems)) }
        return .success(ActionTemplate(segments: segments))
    }

    /// Each of Glint's frame tags that `source` opens or closes, compared
    /// without case — the same forms `PromptBuilder` disarms in data.
    static func protectedTags(in source: String) -> [String] {
        PromptBuilder.protectedTags.filter { tag in
            ["<" + tag, "</" + tag].contains { source.range(of: $0, options: .caseInsensitive) != nil }
        }
    }

    /// The segments, and every brace that does not make a placeholder or a
    /// doubled literal. Offsets are in characters from the start.
    private static func scan(_ source: String) -> ([Segment], [ActionTemplateProblem]) {
        let characters = Array(source)
        var segments: [Segment] = []
        var problems: [ActionTemplateProblem] = []
        var text = ""

        func flush() {
            if !text.isEmpty { segments.append(.text(text)) }
            text = ""
        }

        var index = 0
        while index < characters.count {
            let character = characters[index]
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            switch character {
            case "{" where next == "{":
                text.append("{")
                index += 2
            case "}" where next == "}":
                text.append("}")
                index += 2
            case "{":
                // The name runs to the next `}`; another `{` first, or the
                // end, leaves this one unclosed.
                var end = index + 1
                while end < characters.count, characters[end] != "}", characters[end] != "{" {
                    end += 1
                }
                guard end < characters.count, characters[end] == "}" else {
                    problems.append(.unbalancedBrace(at: index))
                    index += 1
                    continue
                }
                switch String(characters[(index + 1) ..< end]) {
                case "selection":
                    flush()
                    segments.append(.selection)
                case "context":
                    flush()
                    segments.append(.context)
                case "language":
                    flush()
                    segments.append(.language)
                default:
                    problems.append(.unknownPlaceholder(at: index))
                }
                index = end + 1
            case "}":
                problems.append(.unbalancedBrace(at: index))
                index += 1
            default:
                text.append(character)
                index += 1
            }
        }
        flush()
        return (segments, problems)
    }
}

/// What is wrong with a template. None carries the template's text: the load
/// report holds paths, keys and positions only (`ActionsLoadReport`).
public enum ActionTemplateProblem: Sendable, Equatable {
    /// A `{name}` that is not `{selection}`, `{context}` or `{language}`.
    case unknownPlaceholder(at: Int)
    /// A `{` with no `}` before the next `{` or the end, or a `}` with no
    /// `{`. A literal brace is written twice: `{{`, `}}`.
    case unbalancedBrace(at: Int)
    /// One of `PromptBuilder.protectedTags`, opened or closed, in any case.
    case protectedTag(String)
    /// Characters a person cannot see but a model reads
    /// (`InvisibleCharacters`).
    case hiddenCharacters(count: Int)
}

public struct ActionTemplateProblems: Error, Sendable, Equatable {
    public let problems: [ActionTemplateProblem]
}

// MARK: - {language}

/// `{language}`: the user's first preferred language, as its English name —
/// "Swedish", "Chinese, Traditional" — so "Translate … into {language}" reads
/// the same to every model (DESIGN decision L20). No setting of Glint's: the
/// system's own list, and typing "into German" overrides it, because the
/// Translate template says the user may name another.
public enum ActionLanguage {
    /// When the system names no language Glint can put a name to.
    public static let fallback = "English"

    private static let english = Locale(identifier: "en")

    /// The English name of `preferredLanguages.first` (`Locale
    /// .preferredLanguages`): its language, with its script when the
    /// identifier names one ("zh-Hant-TW" → "Chinese, Traditional"), and
    /// never its region.
    public static func englishName(preferredLanguages: [String]) -> String {
        guard let identifier = preferredLanguages.first else { return fallback }
        let parts = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let language = parts.first, !language.isEmpty else { return fallback }
        let name: String? = if parts.count > 1, parts[1].count == 4 {
            english.localizedString(forIdentifier: "\(language)-\(parts[1])")
        } else {
            english.localizedString(forLanguageCode: language)
        }
        guard let name, !name.isEmpty, name != language else { return fallback }
        return name
    }
}
