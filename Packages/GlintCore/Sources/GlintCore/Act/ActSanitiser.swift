//  ActSanitiser.swift — what the model wrote, made safe to post, and the
//  account of what that took (M8 design §0.4; research §3.1 S1–S7; S11).
//
//  The values turn read text a stranger may have written, so its strings are
//  sanitised before anyone sees them, in a fixed order — S0 → S1 → S2 →
//  S3/S4 → S5, S1–S4 repeated until nothing changes, so the whole is
//  idempotent:
//
//    - S0 reads back what the destination's renderer decodes: Slack's three
//      entities, or — for Linear, Notion and a learned tool — CommonMark's
//      character references (`ActSanitiser+Entities`), so `&#58;` is the
//      colon the scanners must see;
//    - S1 strips the invisible characters — `InvisibleCharacters`' set and
//      every other default-ignorable scalar but the joiners scripts and
//      emoji need — counted;
//    - S2 strips images in every Markdown form, HTML comments, processing
//      instructions and declarations (unclosed, to the end, as a raw HTML
//      block runs), CDATA, and every HTML- or XML-like tag, Notion's
//      `<mention-user>` and `<callout>` among them — `<img/src=…>` and one
//      whose attributes run past 2,000 scalars too, to the next `>`, and a
//      declaration shaped like a Slack sequence with a backtick in it — keeping
//      the text between an opening and a closing tag; an unclosed tag that
//      opens its line goes to the line's end;
//    - S3 removes a URL unless it is byte-identical to one in the selection
//      sent or the words the user typed, holds no backtick, is `http`,
//      `https` or scheme-less — a destination or autolink naming any other
//      `scheme:` never is — and, bare, has nothing running on after it that
//      GFM would link with it — scheme-less domains (a label may hold `_`),
//      `www.`, IPv4, `//host` of any shape, `https:\\host`, Markdown links
//      read by CommonMark's grammar, definitions after container markers,
//      CommonMark's autolinks of any scheme or address (always removed) and
//      Slack's `<url|text>`, `mailto:` and app schemes. A removed link keeps
//      its text, a kept one loses its title, and a `](` or a line-opening
//      `[label]:` S3 cannot read loses its `(` or `:`, counted. Each
//      removal is listed, each link the text still holds shown in full, an
//      internationalised host as punycode, its link text beside it when they
//      differ;
//    - S4 neutralises every Slack control sequence (`<!here>`,
//      `<!subteam^…>`, `<@U…>`, `<#C…>`), every `@here`, `@channel`,
//      `@everyone` and `@name`, every address and every issue key outside
//      code — after `_`, `-`, `.`, `+` or `%` too, and a key wherever no ASCII
//      letter or digit touches it — into inline code,
//      visible, never zero-width, with a fence no run of backticks in the
//      text has or may be read as having, never beside a backtick or after
//      a backslash, so it pairs only with itself. Code is only what Glint
//      reads every destination reading as code (`ActScan.codeSpans`); anything
//      less sure is text;
//    - S5 escapes for the destination: Slack's `&`, `<` and `>`, or every
//      `&` that would begin a CommonMark reference, so what is sent renders
//      as the scanners read it and a second pass gives the same text.
//
//  A value that has not settled by `maxPasses`, or that took `maxRounds` of S2's
//  and S3's own loops, is sent as nothing, counted as markup: never half done.
//
//  Then the caps: a field's own (F4) and 20,000 scalars for all model-filled
//  text together (S13, P8) — refused and shown, never cut.
//
//  **Auto needs a clean report** (§0.6): nothing removed, kept, neutralised,
//  stripped or capped, and every value plain text by a rule that reads no
//  Markdown (`ActPlainText`). Anything at all shows the card. The passes above
//  are for what a person reads on that card; auto does not rest on Glint's
//  reading of a renderer's grammar, which three reviews running found ways
//  past. It rests on that rule and on the bare scanners, which need none.
//
//  **A conversation's fixed values are read too, never rewritten**
//  (`sanitise(_:sentSelection:typedPrompt:)`): Claude wrote them, so whatever
//  the passes find in one is counted and its links listed, and the report is
//  not clean.

import Foundation

/// What the sanitiser did to one act's values: what the card shows, under
/// "What sanitising did" (research §2.5). It holds text from the values —
/// content, so `.private` in any log.
public struct ActSanitiserReport: Sendable, Equatable {
    /// A link that survived (S3), shown in full.
    public struct KeptLink: Sendable, Equatable {
        /// The full target, punycode for an internationalised domain.
        public let target: String
        /// The link's text when it differs from the target, shown beside it.
        public let text: String?

        public init(target: String, text: String? = nil) {
            self.target = target
            self.text = text
        }
    }

    /// Something S4 neutralised.
    public struct Neutralised: Sendable, Equatable {
        public enum Kind: String, Sendable, Equatable {
            /// `@here`, `@name`, `<@U…>`, `<!subteam^…>` and the like.
            case mention
            /// An email address.
            case address
            /// An issue key, such as `ENG-123`.
            case issueKey
        }

        public let kind: Kind
        /// What the values had, as they had it.
        public let original: String

        public init(kind: Kind, original: String) {
            self.kind = kind
            self.original = original
        }
    }

    /// Why a step can have no approve path at all (the withheld line, PLAN
    /// §3.9; the owner's "yes" of 2026-12-01): no ⌘⏎, no Always allow, only
    /// Turn down or typed words. Decided in one place,
    /// `ActSanitiser.sanitise(_:sentSelection:typedPrompt:)`, and only for a
    /// step nobody can edit (ChatGPT's, `ActProposal.Editing.none`); the
    /// session, the card and `ActAlways` enforce it and never decide it.
    /// Claude's report never holds one.
    public enum Withheld: String, Sendable, Hashable, CaseIterable {
        /// S2 removed markup from a value.
        case markupStripped
        /// S3 removed a link that is not byte-identical to one in the
        /// selection or the user's words — or link syntax it could not read,
        /// and so could not check against them.
        case linkNotFromYou
        /// A value's cleaning never settled.
        case didNotSettle
        /// The destination is Slack and S4 found anything at all.
        case slack
    }

    /// A cap the values went over (F4, S13): the act is refused.
    public enum Cap: Sendable, Equatable {
        /// One field over its own cap.
        case field(ActFieldPath, cap: Int)
        /// All model-filled text together over 20,000 scalars.
        case total(cap: Int)
    }

    /// Every URL S3 removed, each listed.
    public var removedURLs: [String]
    /// Every link the sanitised text still holds, in full: exactly what
    /// will be linked.
    public var keptURLs: [KeptLink]
    /// Every mention, address and issue key S4 neutralised.
    public var neutralised: [Neutralised]
    /// The invisible characters S1 stripped.
    public var strippedCount: Int
    /// The images, comments and tags S2 stripped.
    public var removedMarkupCount: Int
    /// The values whose character references S0 read back and S5 does not
    /// write back: `&#96;` going out as a backtick. Slack's three entities go
    /// out as they came, so they never count.
    public var readBackCount: Int
    /// The values that are not plain text (`ActPlainText`). Nothing is
    /// removed or changed for this: the card simply shows, for someone to read.
    public var markupHeld: Int
    /// The caps hit. Any one refuses the act.
    public var capsHit: [Cap]
    /// Every link S3 finds in a conversation's FIXED values, in full
    /// (`ActSanitiser.sanitise(_:sentSelection:typedPrompt:)`): a fixed value
    /// is never rewritten, so each goes exactly as Claude wrote it.
    public var fixedLinks: [String]
    /// The fixed values in which S1–S4 or the plain-text rule found anything —
    /// a hidden character, markup, a link, a mention, an address, an issue
    /// key, a character reference — each counted once. Nothing in them was
    /// changed: they go as written, and only the card lets anyone read them.
    public var fixedFindings: Int
    /// What withholds this step's approval (`Withheld`): any one is enough.
    /// Always empty on Claude, and for every report but a held call's on an
    /// engine whose card edits nothing.
    public var withheld: Set<Withheld>

    public init(removedURLs: [String] = [], keptURLs: [KeptLink] = [], neutralised: [Neutralised] = [],
                strippedCount: Int = 0, removedMarkupCount: Int = 0, readBackCount: Int = 0, markupHeld: Int = 0,
                capsHit: [Cap] = [], fixedLinks: [String] = [], fixedFindings: Int = 0, withheld: Set<Withheld> = [])
    {
        self.removedURLs = removedURLs
        self.keptURLs = keptURLs
        self.neutralised = neutralised
        self.strippedCount = strippedCount
        self.removedMarkupCount = removedMarkupCount
        self.readBackCount = readBackCount
        self.markupHeld = markupHeld
        self.capsHit = capsHit
        self.fixedLinks = fixedLinks
        self.fixedFindings = fixedFindings
        self.withheld = withheld
    }

    /// Nothing found at all, and every value plain text — auto's condition
    /// (§0.6). A kept URL counts: it is live, and in auto nobody reads it
    /// first. So does anything found in a fixed value, which goes as written.
    /// A withheld step is never clean, whatever else the report says.
    public var isClean: Bool {
        removedURLs.isEmpty && keptURLs.isEmpty && neutralised.isEmpty && strippedCount == 0
            && removedMarkupCount == 0 && readBackCount == 0 && markupHeld == 0 && capsHit.isEmpty
            && fixedLinks.isEmpty && fixedFindings == 0 && withheld.isEmpty
    }

    /// Whether the step has no approve path at all (`Withheld`).
    public var isWithheld: Bool {
        !withheld.isEmpty
    }

    /// Whether a cap refuses the act. A value that is not plain text is
    /// never refused: it goes on the card.
    public var isRefused: Bool {
        !capsHit.isEmpty
    }
}

/// The sanitised values and the account of it.
public struct ActSanitised: Sendable, Equatable {
    public let values: ActValues
    public let report: ActSanitiserReport

    public init(values: ActValues, report: ActSanitiserReport) {
        self.values = values
        self.report = report
    }
}

public enum ActSanitiser {
    /// `values`, sanitised for `binding`'s destination — its model-filled
    /// fields only; anything else in `values` is dropped. `sentSelection` is
    /// the selection exactly as the values turn sent it
    /// (`PromptBuilder.actValuesSelection`) and `typedPrompt` what the user
    /// typed: the only places a URL may survive from (S3).
    public static func sanitise(_ values: ActValues, binding: ActBinding, sentSelection: String,
                                typedPrompt: String) -> ActSanitised
    {
        let slack = binding.isSlack
        let allowed = allowedURLs(in: [sentSelection, typedPrompt], slack: slack)
        var account = Account()
        var out = ActValues()
        for path in binding.modelFilledPaths {
            guard let text = values[path] else { continue }
            out[path] = clean(text, slack: slack, allowed: allowed, account: &account)
        }
        let report = ActSanitiserReport(
            removedURLs: unique(account.removed),
            keptURLs: keptOnce(account.kept),
            neutralised: unique(account.neutralised),
            strippedCount: account.stripped,
            removedMarkupCount: account.markup,
            readBackCount: account.readBack,
            markupHeld: account.markupHeld,
            capsHit: ActFields.capsHit(out, binding: binding)
        )
        return ActSanitised(values: out, report: report)
    }

    /// A conversation's held call (the owner's block of 2026-11-12): its
    /// editable values sanitised as any act's are, and — since Claude wrote
    /// every value there, the fixed ones too, which constraint 3's "every
    /// model-filled string" now reaches — **each fixed string read by the same
    /// passes, S0 to S4 and the plain-text rule, WITHOUT being rewritten**: a
    /// fixed value goes exactly as written (`fit` holds the commit to it), so
    /// what the passes find is only counted — `fixedFindings`, each of its
    /// links listed in full in `fixedLinks` — and the report is then not
    /// clean, so the card shows (the act review's AC-FROZEN-SANITISE). A bound
    /// action's fixed values are the user's own and stay out of it.
    ///
    /// **THE WITHHELD LINE** (PLAN §3.9; the owner's "yes" of 2026-12-01; the
    /// build plan's D2) is decided here and nowhere else, and only for a step
    /// nobody can edit — ChatGPT's (`ActProposal.Editing.none`), whose every
    /// leaf goes exactly as the model wrote it. Each fixed string is read
    /// against the links the user gave (`sentSelection` and `typedPrompt` —
    /// every word typed so far, follow-ups and changes included), and the
    /// step is withheld, with no approve path at all, when the passes would
    /// have:
    ///
    ///   - stripped markup (S2): an image, a comment, a tag — what a renderer
    ///     may fetch or hide, and whose target S3 never even reads;
    ///   - removed a link (S3) not byte-identical to one the user gave, or
    ///     link syntax S3 could not read and so could not check against them;
    ///   - never settled: Glint cannot say what the text is;
    ///   - found anything at all (S4) where the destination is Slack.
    ///
    /// Anything else they find — a kept link, a mention elsewhere, a
    /// reference S0 reads back, text that is not plain — only makes the
    /// report unclean: the card shows it and Always allow is off for the
    /// step, but ⌘⏎ approves it. A cap hit refuses, as on Claude.
    ///
    /// **Claude's report is as it always was**: its fixed values are read
    /// with nothing allowed through, so every link in one is listed, and it
    /// never withholds — Claude's card edits its content, and the rest goes
    /// on ⌘⏎ (`ActSanitiserClaudeUnchangedTests`).
    public static func sanitise(_ proposal: ActProposal, sentSelection: String, typedPrompt: String)
        -> ActSanitised
    {
        let sanitised = sanitise(proposal.values, binding: proposal.binding, sentSelection: sentSelection,
                                 typedPrompt: typedPrompt)
        var report = sanitised.report
        let slack = proposal.binding.isSlack
        let withholds = proposal.editing == .none
        // Claude's: nothing is allowed through, so every link S3 reads is one
        // it would remove — each is listed, and none of it is changed.
        // ChatGPT's: the links the user gave, so the line can tell a link of
        // theirs from one the model brought.
        let allowed = withholds ? allowedURLs(in: [sentSelection, typedPrompt], slack: slack) : []
        for field in proposal.binding.fields {
            guard case let .string(text)? = field.frozenValue else { continue }
            var account = Account()
            _ = clean(text, slack: slack, allowed: allowed, account: &account)
            for link in account.removed + account.kept.map(\.target) where !report.fixedLinks.contains(link) {
                report.fixedLinks.append(link)
            }
            if account.foundAnything { report.fixedFindings += 1 }
            if withholds { report.withheld.formUnion(account.withheld(slack: slack)) }
        }
        // Every leaf fixed (ChatGPT's card): the text Claude's card would cap
        // as editable is capped all the same — refused, never cut — though
        // nobody can edit it. On Claude there is none (`fixedContent` is
        // empty), and the caps are as above. A cap refuses whether or not the
        // step is also withheld.
        if withholds {
            let content = proposal.fixedContent
            let paths = proposal.binding.fields.map(\.path).filter { content[$0] != nil }
            report.capsHit = ActFields.capsHit(content, paths: paths, binding: proposal.binding)
        }
        return ActSanitised(values: sanitised.values, report: report)
    }

    /// The most S1–S4 passes over one value. Each pass removes or wraps
    /// something or ends the loop; S2 and S3 each run to their own end
    /// inside a pass, a fence is never written where it could merge with a
    /// backtick or follow a backslash, and an item found right after another
    /// is found in the same pass — so real text settles in two or three. One
    /// that has not settled by this many is sent as nothing, counted as
    /// markup removed (never auto), rather than half-sanitised.
    static let maxPasses = 16

    /// The most rounds S2's and S3's own loops may take over one value, all
    /// passes together: a round that changed something. Each peels one layer of a
    /// nest, `<a <a … > >` or `<ab:<ab:… > >`, over the whole value, so a nest
    /// as deep as the cap holds took half a minute at full CPU (the review's
    /// S3R-2). No real text nests past a handful, and no link past the 32 levels
    /// `ActScan.matching` reads; one that spends these is sent as nothing, counted
    /// as markup removed, as one that has not settled is.
    static let maxRounds = 32

    /// What one act's values lost and kept, as the passes find it.
    struct Account {
        var removed: [String] = []
        var kept: [ActSanitiserReport.KeptLink] = []
        var neutralised: [ActSanitiserReport.Neutralised] = []
        var stripped = 0
        /// Everything removed as markup — S2's, S3's link syntax, S4's
        /// unfenceable items and the values that never settled — as the
        /// report's `removedMarkupCount` has always counted it. The four
        /// below are its parts the withheld line tells apart; none of them is
        /// reported on its own.
        var markup = 0
        var readBack = 0
        var markupHeld = 0
        /// The rounds the value being read has taken (`maxRounds`).
        var rounds = 0
        /// S2's own: images, comments, declarations and tags stripped.
        var strippedMarkup = 0
        /// S3's own: link syntax removed because S3 could not read it — a
        /// `](` or a `[label]:` it cannot parse — or because it had no
        /// destination; a link it could read is in `removed` instead.
        var linkSyntax = 0
        /// S4's own: an item it found that no fence can hold, removed.
        var unfenceable = 0
        /// Values whose cleaning never settled (`maxPasses`, `maxRounds`),
        /// sent as nothing.
        var unsettled = 0

        /// Whether the passes found anything at all in what they read.
        var foundAnything: Bool {
            !removed.isEmpty || !kept.isEmpty || !neutralised.isEmpty || stripped > 0 || markup > 0
                || readBack > 0 || markupHeld > 0
        }

        /// What withholds a step nobody can edit, of what the passes found
        /// (`sanitise(_:sentSelection:typedPrompt:)`'s withheld line). A link
        /// S3 kept is not here: it is byte for byte one the user gave.
        func withheld(slack: Bool) -> Set<ActSanitiserReport.Withheld> {
            var found: Set<ActSanitiserReport.Withheld> = []
            if strippedMarkup > 0 { found.insert(.markupStripped) }
            if !removed.isEmpty || linkSyntax > 0 { found.insert(.linkNotFromYou) }
            if unsettled > 0 { found.insert(.didNotSettle) }
            if slack, !neutralised.isEmpty || unfenceable > 0 { found.insert(.slack) }
            return found
        }
    }

    /// One value, through S0, S1–S4 until settled, and S5. S0 reads back
    /// what the destination's renderer decodes — Slack's three entities, or
    /// CommonMark's character references — so the scanners see the text as
    /// it will be read; S5 escapes what is left, so it is read as written.
    /// The links kept are those the settled text still holds. A value that
    /// is not plain text is counted, and changed no further for it.
    static func clean(_ text: String, slack: Bool, allowed: Set<[UInt8]>, account: inout Account) -> String {
        let written = Array(text.unicodeScalars)
        let decoded = slack ? slackDecoded(written) : markdownDecoded(written)
        if !slack, decoded != written { account.readBack += 1 }
        var scalars = decoded
        let keptBefore = account.kept.count
        let neutralisedBefore = account.neutralised.count
        var passes = 0
        account.rounds = 0
        while true {
            let before = scalars
            scalars = stripInvisible(scalars, account: &account)
            scalars = stripMarkup(scalars, account: &account)
            scalars = filterLinks(scalars, allowed: allowed, account: &account)
            scalars = neutralise(scalars, account: &account)
            passes += 1
            if scalars == before { break }
            if account.rounds >= maxRounds || passes >= maxPasses {
                account.markup += 1
                account.unsettled += 1
                scalars = []
                break
            }
        }
        // A link kept in one pass and gone by the last — an autolink that a
        // later pass found to run on into more text — is not listed.
        let present = Set(linkTargets(scalars).map { ActScan.display($0) })
        let kept = account.kept[keptBefore...].filter { present.contains($0.target) }
        account.kept.removeSubrange(keptBefore...)
        account.kept += kept
        // Glint's own fences are code, and exempt only what they list.
        let ownFences = account.neutralised.count > neutralisedBefore
        if !ActPlainText.isPlain(written: written, decoded: decoded,
                                 codeRanges: ownFences ? [] : ActScan.codeSpans(scalars))
        {
            account.markupHeld += 1
        }
        scalars = slack ? slackEscaped(scalars) : markdownEscaped(scalars)
        return ActScan.text(scalars)
    }

    // MARK: - S1: invisible characters

    static func stripInvisible(_ s: Scalars, account: inout Account) -> Scalars {
        var out: Scalars = []
        out.reserveCapacity(s.count)
        var previous: Unicode.Scalar?
        for (index, scalar) in s.enumerated() {
            if isInvisible(scalar, at: index, after: previous) {
                account.stripped += 1
            } else {
                out.append(scalar)
            }
            previous = scalar
        }
        return out
    }

    /// `InvisibleCharacters`' refusals and every other default-ignorable
    /// scalar — a byte-order mark anywhere, soft hyphens, invisible
    /// operators, bidi marks, fillers — but the joiners scripts and emoji
    /// sequences need and a variation selector doing a selector's job.
    static func isInvisible(_ scalar: Unicode.Scalar, at index: Int, after previous: Unicode.Scalar?) -> Bool {
        if InvisibleCharacters.isHidden(scalar, at: index, after: previous) { return true }
        switch scalar.value {
        case 0x200C, 0x200D, 0xFE00 ... 0xFE0F, 0xE0100 ... 0xE01EF:
            return false
        default:
            return scalar.properties.isDefaultIgnorableCodePoint
        }
    }

    // MARK: - S2: images, comments, tags

    static func stripMarkup(_ input: Scalars, account: inout Account) -> Scalars {
        var s = input
        while true {
            var out: Scalars = []
            out.reserveCapacity(s.count)
            var removed = 0
            var index = 0
            let nextClose = ActScan.nextIndex(of: ">", in: s)
            while index < s.count {
                if s[index] == "<" || s[index] == "!",
                   let end = ActScan.commentEnd(s, at: index)
                   ?? ActScan.declarationEnd(s, at: index, nextClose: nextClose) ?? ActScan.imageEnd(s, at: index)
                   ?? (s[index] == "<" ? ActScan.tagEnd(s, at: index, nextClose: nextClose) : nil)
                {
                    removed += 1
                    index = end
                    continue
                }
                out.append(s[index])
                index += 1
            }
            account.markup += removed
            account.strippedMarkup += removed
            s = out
            if removed == 0 { return s }
            account.rounds += 1
            if account.rounds >= maxRounds { return s }
        }
    }

    // MARK: - S3: links

    /// The link targets a value's URL may match: every one in the selection
    /// sent and the words typed, as their bytes — and, for Slack, as their
    /// bytes once Slack's three entities are read, as the values are. Only a
    /// web link among them may survive (`isAllowed`).
    static func allowedURLs(in texts: [String], slack: Bool) -> Set<[UInt8]> {
        var allowed: Set<[UInt8]> = []
        for text in texts {
            let raw = Array(text.unicodeScalars)
            for scalars in [raw, slack ? slackDecoded(raw) : markdownDecoded(raw)] {
                for url in linkTargets(scalars) {
                    allowed.insert(Array(ActScan.text(url).utf8))
                }
            }
        }
        return allowed
    }

    /// Every link target in `s`: bare URLs, Markdown destinations, autolinks.
    static func linkTargets(_ s: Scalars) -> [Scalars] {
        var targets = ActScan.urlRanges(s).map { Array(s[$0]) }
        var index = 0
        while index < s.count {
            if s[index] == "[", let link = ActScan.markdownLink(s, at: index), let destination = link.destination {
                targets.append(destination)
            }
            if s[index] == "<", let link = ActScan.angleLink(s, at: index) {
                targets.append(link.url)
            }
            index += 1
        }
        return targets
    }

    /// Whether `url` survives: byte for byte a target the selection or the
    /// typed words had, `http`, `https` or scheme-less, and no backtick in it
    /// — a backtick a link takes is one a code span cannot (S3, SR-2).
    static func isAllowed(_ url: Scalars, _ allowed: Set<[UInt8]>) -> Bool {
        !url.isEmpty && !url.contains("`") && ActScan.isWebLink(url) && allowed.contains(Array(ActScan.text(url).utf8))
    }

    /// `isAllowed`, for a target a renderer reads as an `href` — a Markdown
    /// destination, a definition's, an autolink's — where any `scheme:` the
    /// WHATWG parser reads is the link's scheme: only `http` and `https`
    /// survive (SR-2).
    static func isAllowedTarget(_ url: Scalars, _ allowed: Set<[UInt8]>) -> Bool {
        let scheme = ActScan.targetScheme(url)
        return isAllowed(url, allowed) && (scheme == nil || scheme == "http" || scheme == "https")
    }

    static func filterLinks(_ input: Scalars, allowed: Set<[UInt8]>, account: inout Account) -> Scalars {
        var s = input
        while true {
            let before = s
            s = filterDefinitions(s, allowed: allowed, account: &account)
            s = filterMarkdownLinks(s, allowed: allowed, account: &account)
            s = filterAngleLinks(s, allowed: allowed, account: &account)
            s = filterBareURLs(s, allowed: allowed, account: &account)
            if s == before { return s }
            account.rounds += 1
            if account.rounds >= maxRounds { return s }
        }
    }

    /// `[label]: url` lines: kept whole, or removed whole. A line that opens
    /// as one but that `referenceDefinition` cannot read — its destination
    /// on the next line, its label across lines, text after its title —
    /// loses the `:` after its label, counted as markup, so no renderer
    /// reads it as a definition either (SR-3).
    static func filterDefinitions(_ s: Scalars, allowed: Set<[UInt8]>, account: inout Account) -> Scalars {
        var out: Scalars = []
        var dropped: Set<Int> = []
        var lineStart = 0
        while lineStart < s.count {
            var lineEnd = lineStart
            while lineEnd < s.count, s[lineEnd] != "\n" {
                lineEnd += 1
            }
            let next = lineEnd < s.count ? lineEnd + 1 : lineEnd
            if let destination = ActScan.referenceDefinition(s, line: lineStart ..< lineEnd) {
                if isAllowedTarget(destination, allowed) {
                    account.kept.append(.init(target: ActScan.display(destination)))
                    out += s[lineStart ..< next]
                } else if destination.isEmpty {
                    account.markup += 1
                    account.linkSyntax += 1
                } else {
                    account.removed.append(ActScan.display(destination))
                }
            } else {
                if let colons = ActScan.unreadDefinitionColons(s, line: lineStart ..< lineEnd) {
                    account.markup += 1
                    account.linkSyntax += 1
                    dropped.formUnion(colons)
                }
                for index in lineStart ..< next where !dropped.contains(index) {
                    out.append(s[index])
                }
            }
            lineStart = next
        }
        return out
    }

    /// `[text](url)`: kept — without its title, which could hold a backtick
    /// a code span would pair with (SR-2) — or its text alone. A `](` no
    /// link S3 reads closes — a tail CommonMark reads otherwise, link text
    /// past the bracket window — loses the `(`s after its `]`, counted as
    /// markup, so nothing reads a link there and what followed is text,
    /// scanned as such (SR-3).
    static func filterMarkdownLinks(_ s: Scalars, allowed: Set<[UInt8]>, account: inout Account) -> Scalars {
        var out: Scalars = []
        var index = 0
        while index < s.count {
            guard s[index] == "[", index == 0 || s[index - 1] != "\\",
                  let link = ActScan.markdownLink(s, at: index), let destination = link.destination
            else {
                out.append(s[index])
                if s[index] == "]", index + 1 < s.count, s[index + 1] == "(" {
                    account.markup += 1
                    account.linkSyntax += 1
                    index += 1
                    while index < s.count, s[index] == "(" {
                        index += 1
                    }
                } else {
                    index += 1
                }
                continue
            }
            let text = Array(s[link.text])
            if isAllowedTarget(destination, allowed) {
                let target = ActScan.display(destination)
                let label = ActScan.text(text)
                account.kept.append(.init(target: target, text: label == ActScan.text(destination) ? nil : label))
                let written: Scalars = link.angle ? ["<"] + destination + [">"] : destination
                out += s[index ..< link.text.upperBound]
                out += Array("](".unicodeScalars) + written + [")"]
            } else {
                if destination.isEmpty {
                    account.markup += 1
                    account.linkSyntax += 1
                } else {
                    account.removed.append(ActScan.display(destination))
                }
                out += text
            }
            index = link.end
        }
        return out
    }

    /// `<url>` and Slack's `<url|text>`: the bare URL, or the text with the
    /// URL beside it, when kept; the text alone when removed. An autolink
    /// only CommonMark's rule finds — any other scheme, or an address — is
    /// always removed (SR-2).
    static func filterAngleLinks(_ s: Scalars, allowed: Set<[UInt8]>, account: inout Account) -> Scalars {
        var out: Scalars = []
        var index = 0
        while index < s.count {
            guard s[index] == "<", let link = ActScan.angleLink(s, at: index) else {
                out.append(s[index])
                index += 1
                continue
            }
            let text = link.text ?? []
            if !link.onlyRemoved, isAllowedTarget(link.url, allowed) {
                let label = ActScan.text(text)
                let differs = !text.isEmpty && text != link.url
                account.kept.append(.init(target: ActScan.display(link.url), text: differs ? label : nil))
                out += differs ? text + Array(" (".unicodeScalars) + link.url + [")"] : link.url
            } else {
                account.removed.append(ActScan.display(link.url))
                out += text
            }
            index = link.end
        }
        return out
    }

    /// A bare URL: kept — only when nothing runs on after it that an
    /// autolinker would link with it (VALUES-5) — or removed.
    static func filterBareURLs(_ s: Scalars, allowed: Set<[UInt8]>, account: inout Account) -> Scalars {
        let ranges = ActScan.urlRanges(s)
        guard !ranges.isEmpty else { return s }
        let nextSpace = ActScan.nextASCIISpace(s)
        let parens = ActScan.parenCounts(s)
        var out: Scalars = []
        var last = 0
        for range in ranges {
            out += s[last ..< range.lowerBound]
            let url = Array(s[range])
            if isAllowed(url, allowed),
               ActScan.linkEndsWhereItSeems(s, range, nextSpace: nextSpace, parens: parens)
            {
                account.kept.append(.init(target: ActScan.display(url)))
                out += url
            } else {
                account.removed.append(ActScan.display(url))
            }
            last = range.upperBound
        }
        out += s[last...]
        return out
    }

    // MARK: - S4: mentions, addresses, issue keys

    static func neutralise(_ s: Scalars, account: inout Account) -> Scalars {
        var shielded = [Bool](repeating: false, count: s.count)
        for range in ActScan.codeSpans(s) + ActScan.urlRanges(s) {
            for index in range { shielded[index] = true }
        }
        let localEnds = ActScan.localPartEnds(s)
        var found: [(range: Range<Int>, kind: ActSanitiserReport.Neutralised.Kind)] = []
        var index = 0
        var lastEnd = -1
        while index < s.count {
            guard !shielded[index] else {
                index += 1
                continue
            }
            // Right after another found item, a fence will stand where its
            // last scalar is: what follows is read as after a space.
            let afterMatch = index == lastEnd
            let match: (end: Int, kind: ActSanitiserReport.Neutralised.Kind)? =
                if let end = ActScan.slackSequenceEnd(s, at: index) {
                    (end, .mention)
                } else if let end = ActScan.emailEnd(s, at: index, localEnds: localEnds, afterMatch: afterMatch) {
                    (end, .address)
                } else if let end = ActScan.mentionEnd(s, at: index, afterMatch: afterMatch) {
                    (end, .mention)
                } else if let end = ActScan.issueKeyEnd(s, at: index, afterMatch: afterMatch) {
                    (end, .issueKey)
                } else {
                    nil
                }
            if let match, !shielded[index ..< match.end].contains(true) {
                found.append((index ..< match.end, match.kind))
                index = match.end
                lastEnd = match.end
            } else {
                index += 1
            }
        }
        guard !found.isEmpty else { return s }
        let fence = [Unicode.Scalar](repeating: "`", count: ActScan.fenceLength(s))
        let tables = ActScan.mayHoldTable(s)
        var out: Scalars = []
        var last = 0
        for item in found {
            let original = Array(s[item.range])
            out += s[last ..< item.range.lowerBound]
            last = item.range.upperBound
            // What no fence can hold as `codeSpans` reads it back — a Slack
            // sequence with a backtick in it, or a bar where a table could
            // split the span — goes, counted as markup, rather than sit in a
            // span that is not one.
            guard ActScan.mayBeFenced(original, tables: tables) else {
                account.markup += 1
                account.unfenceable += 1
                continue
            }
            account.neutralised.append(.init(kind: item.kind, original: ActScan.text(original)))
            // A space keeps the fence from merging with a backtick beside it
            // or being escaped by a backslash before it (VALUES-4, VALUES-8):
            // so it pairs only with itself.
            if let previous = out.last, previous == "`" || previous == "\\" { out.append(" ") }
            out += fence + original + fence
            if item.range.upperBound < s.count, s[item.range.upperBound] == "`" { out.append(" ") }
        }
        out += s[last...]
        return out
    }

    // MARK: - S5: Slack's escaping

    /// Slack's three entities read back, left to right, once.
    static func slackDecoded(_ s: Scalars) -> Scalars {
        var out: Scalars = []
        out.reserveCapacity(s.count)
        var index = 0
        while index < s.count {
            if s[index] == "&" {
                if ActScan.starts(s, at: index, with: "&amp;") {
                    out.append("&")
                    index += 5
                    continue
                }
                if ActScan.starts(s, at: index, with: "&lt;") {
                    out.append("<")
                    index += 4
                    continue
                }
                if ActScan.starts(s, at: index, with: "&gt;") {
                    out.append(">")
                    index += 4
                    continue
                }
            }
            out.append(s[index])
            index += 1
        }
        return out
    }

    /// Every `&`, `<` and `>` as Slack's entity (docs.slack.dev, formatting
    /// message text): nothing can open a control sequence or a link.
    static func slackEscaped(_ s: Scalars) -> Scalars {
        var out: Scalars = []
        out.reserveCapacity(s.count)
        for scalar in s {
            switch scalar {
            case "&": out += Array("&amp;".unicodeScalars)
            case "<": out += Array("&lt;".unicodeScalars)
            case ">": out += Array("&gt;".unicodeScalars)
            default: out.append(scalar)
            }
        }
        return out
    }

    // MARK: - The report

    static func unique<T: Equatable>(_ items: [T]) -> [T] {
        var out: [T] = []
        for item in items where !out.contains(item) {
            out.append(item)
        }
        return out
    }

    /// Each kept target once, with its link text when any occurrence had one.
    static func keptOnce(_ links: [ActSanitiserReport.KeptLink]) -> [ActSanitiserReport.KeptLink] {
        var out: [ActSanitiserReport.KeptLink] = []
        for link in links {
            if let index = out.firstIndex(where: { $0.target == link.target }) {
                if out[index].text == nil, link.text != nil { out[index] = link }
            } else {
                out.append(link)
            }
        }
        return out
    }
}
