//  ActSanitiser+Scan.swift — how the sanitiser finds what it removes,
//  keeps or neutralises: links, tags, addresses, mentions and issue keys,
//  read off Unicode scalars (M8 design §0.4; S11).
//
//  Every scanner here errs towards finding too much. A word that only looks
//  like a domain — `notes.txt`, `README.md` — is a URL to it: Slack links
//  such words, and a URL the model invented is removed and listed, never
//  posted. One that was in the selection survives, byte for byte, and only
//  when nothing runs on after it that an autolinker would take into it.
//
//  The renderers they are held to (the full M8 review, VALUES-1 to -7):
//  Linear and Notion read CommonMark with GFM's autolinks — a host may hold
//  `_` and may start after `_`, a link runs to the next ASCII space, a
//  backslash escapes a backtick, a code span cannot leave its paragraph, a
//  table splits a row into cells first, and raw HTML, an autolink and a
//  link's destination and title take their backticks before any code span
//  can (the review's second round, SR-1 to SR-3); Slack reads its own
//  mrkdwn. Where a scanner cannot be sure a span is code to every one of
//  them, it is text; where it cannot read a link, the link is broken.
//
//  All of that protects what a person reads on the card. Auto does not rest on
//  it (`ActPlainText`): of these scanners it rests only on the bare ones — a
//  domain, a scheme, an address, a mention, an issue key — for a value with no
//  markup in it at all.

import Foundation

typealias Scalars = [Unicode.Scalar]

enum ActScan {
    // MARK: - Characters

    static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0" ... "9").contains(scalar)
    }

    static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        if isASCIILetter(scalar) || isASCIIDigit(scalar) { return true }
        guard scalar.value >= 0x80 else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .nonspacingMark, .spacingMark, .enclosingMark:
            return true
        default:
            return false
        }
    }

    static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        if isASCIILetter(scalar) { return true }
        guard scalar.value >= 0x80 else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark,
             .spacingMark:
            return true
        default:
            return false
        }
    }

    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace
    }

    /// The only spaces GFM's autolinks stop at: a no-break or ideographic
    /// space runs on inside a link (cmark-gfm's `cmark_isspace`).
    static func isASCIISpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0B}" || scalar == "\u{0C}"
    }

    /// A line break to any destination: CommonMark's two, and the ones
    /// another reader may break a line at.
    static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029: true
        default: false
        }
    }

    /// A dot between a domain's labels: `.`, and the ideographic and
    /// full-width stops browsers read as one.
    static func isDot(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "." || scalar == "\u{3002}" || scalar == "\u{FF0E}" || scalar == "\u{FF61}"
    }

    /// What a domain's label may hold: GFM's valid domain allows `_` in
    /// every label but the last two (VALUES-1), and the top-level label is
    /// held to letters (`isTopLevel`). Past ASCII, anything but a space, a
    /// control and punctuation is a host character to GFM and to a linkifier,
    /// an emoji or a joiner too (`www.😀.ws`).
    static func isLabelScalar(_ scalar: Unicode.Scalar) -> Bool {
        isLetterOrDigit(scalar) || scalar == "-" || scalar == "_" || isLooseHostScalar(scalar)
    }

    /// A host character past ASCII that is no letter, mark or digit: a symbol,
    /// an emoji, a joiner, a number form. What a top-level label ends at.
    static func isLooseHostScalar(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.value >= 0x80, !isSpace(scalar) else { return false }
        switch scalar.properties.generalCategory {
        case .control, .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .nonspacingMark, .spacingMark, .enclosingMark:
            return false
        default:
            return true
        }
    }

    /// What a URL may hold once it has begun: anything but space, a control,
    /// and the characters that end one in text — square brackets among them,
    /// so `[https://a](https://b)` is two links, not one (an IPv6 host's
    /// brackets are read apart, `urlBodyEnd`).
    static func isURLScalar(_ scalar: Unicode.Scalar) -> Bool {
        guard !isSpace(scalar), scalar.properties.generalCategory != .control else { return false }
        return !"<>\"`{}|\\^[]".unicodeScalars.contains(scalar)
    }

    static func starts(_ s: Scalars, at index: Int, with prefix: String, ignoringCase: Bool = false) -> Bool {
        let wanted = Array(prefix.unicodeScalars)
        guard index >= 0, index + wanted.count <= s.count else { return false }
        for (offset, scalar) in wanted.enumerated() {
            let have = s[index + offset]
            if ignoringCase {
                guard String(have).lowercased() == String(scalar).lowercased() else { return false }
            } else {
                guard have == scalar else { return false }
            }
        }
        return true
    }

    static func text(_ s: some Collection<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s)
        return String(view)
    }

    // MARK: - URLs

    /// Schemes that are links without `//`: mail, phones, scripts, data,
    /// files, app links. Any `scheme://` is a link whatever its name.
    static let colonSchemes: Set<String> = [
        "mailto", "tel", "sms", "smsto", "mms", "data", "javascript", "vbscript", "file", "about", "blob", "callto",
        "facetime", "facetime-audio", "maps", "geo", "magnet", "market", "skype", "xmpp", "sip", "sips", "webcal",
        "irc", "ircs", "news", "nntp", "urn", "ftp", "sftp", "ssh", "git", "feed", "bitcoin", "ethereum",
    ]

    static func isSchemeScalar(_ scalar: Unicode.Scalar) -> Bool {
        isASCIILetter(scalar) || isASCIIDigit(scalar) || scalar == "+" || scalar == "." || scalar == "-"
    }

    /// The scheme of the link that starts at `index` and the index after its
    /// `:` (or `://`) — `nil` when none starts there. A scheme of two or more
    /// letters followed by any mix of `/` and `\` is a link too (SR-3): the
    /// WHATWG parser reads `https:\\host` and `https:/host` as
    /// `https://host`. One letter is a drive, `C:\`, never a link here.
    /// Right after another scheme character only a link with slashes starts
    /// — GFM rewinds over letters alone, so `1https://x` links from its `h` —
    /// and `hotel:5` is no `tel:5`.
    static func scheme(_ s: Scalars, at index: Int) -> (name: String, bodyStart: Int)? {
        guard index < s.count, isASCIILetter(s[index]) else { return nil }
        let glued = index > 0 && isSchemeScalar(s[index - 1])
        var end = index + 1
        while end < s.count, end - index <= 32, isSchemeScalar(s[end]) {
            end += 1
        }
        guard end < s.count, s[end] == ":" else { return nil }
        let name = text(s[index ..< end]).lowercased()
        if starts(s, at: end + 1, with: "//") { return (name, end + 3) }
        if end - index >= 2 {
            var body = end + 1
            while body < s.count, s[body] == "/" || s[body] == "\\" {
                body += 1
            }
            if body > end + 1 { return (name, body) }
        }
        guard !glued, colonSchemes.contains(name) else { return nil }
        return (name, end + 1)
    }

    /// The scheme a link target names, as CommonMark's autolinks and the
    /// WHATWG parser read one — a letter, up to 31 letters, digits, `+`, `.`
    /// or `-`, then `:` — lowercased; `nil` when it names none.
    static func targetScheme(_ url: Scalars) -> String? {
        guard let first = url.first, isASCIILetter(first) else { return nil }
        var end = 1
        while end < url.count, end <= 32, isSchemeScalar(url[end]) {
            end += 1
        }
        guard end <= 32, end < url.count, url[end] == ":" else { return nil }
        return text(url[..<end]).lowercased()
    }

    /// The end of a URL's body from `start`: URL characters, then the
    /// trailing punctuation a sentence puts after one, and a closing bracket
    /// the URL did not open.
    static func urlBodyEnd(_ s: Scalars, from start: Int) -> Int {
        var end = start
        // An IPv6 host, `[::1]`, right after the `//`.
        if end < s.count, s[end] == "[", let close = s[end...].prefix(48).firstIndex(of: "]") {
            end = close + 1
        }
        while end < s.count, isURLScalar(s[end]) {
            end += 1
        }
        while end > start {
            let last = s[end - 1]
            if ".,:;!?'*_~".unicodeScalars.contains(last) {
                end -= 1
                continue
            }
            let pairs: [Unicode.Scalar: Unicode.Scalar] = [")": "(", "]": "[", "}": "{"]
            if let open = pairs[last] {
                let body = s[start ..< end]
                if body.count(where: { $0 == last }) > body.count(where: { $0 == open }) {
                    end -= 1
                    continue
                }
            }
            break
        }
        return end
    }

    /// The domain that starts at `start` — two or more labels, the last a
    /// top-level-looking one (two or more letters in any script, or `xn--`) —
    /// and its end; the longest such run of labels.
    static func domainEnd(_ s: Scalars, from start: Int) -> Int? {
        domainScan(s, from: start).end
    }

    /// `domainEnd`, and where its run of dotted labels stops. A domain that
    /// starts anywhere later in the same run has the same later labels to
    /// end on, so it is found from the run's start or not at all — which
    /// keeps `urlRanges` from scanning a long run once per label.
    static func domainScan(_ s: Scalars, from start: Int) -> (end: Int?, runEnd: Int) {
        var labelEnds: [Int] = []
        var labelStarts: [Int] = []
        var index = start
        while index < s.count {
            let labelStart = index
            while index < s.count, isLabelScalar(s[index]) {
                index += 1
            }
            guard index > labelStart else { break }
            labelStarts.append(labelStart)
            labelEnds.append(index)
            guard index + 1 < s.count, isDot(s[index]), isLabelScalar(s[index + 1]) else { break }
            index += 1
        }
        guard labelEnds.count >= 2 else { return (nil, index) }
        for last in stride(from: labelEnds.count - 1, through: 1, by: -1) {
            // A top-level label holds no `_`; one written right after it, as
            // emphasis closes, is not part of the domain. Nor does it hold a
            // symbol or an emoji: it ends at the first (`evil.example😀`).
            var end = labelStarts[last]
            while end < labelEnds[last], !isLooseHostScalar(s[end]) {
                end += 1
            }
            while end > labelStarts[last], s[end - 1] == "_" || s[end - 1] == "-" {
                end -= 1
            }
            let label = Array(s[labelStarts[last] ..< end])
            if isTopLevel(label), s[labelStarts[last] - 1] == "." || foldsToASCII(label) { return (end, index) }
        }
        return (nil, index)
    }

    /// A top-level label: letters in any script, `пример.рф`, `evil.中国`.
    static func isTopLevel(_ label: Scalars) -> Bool {
        if starts(label, at: 0, with: "xn--", ignoringCase: true), label.count > 4 { return true }
        return label.count >= 2 && label.allSatisfy(isLetter)
    }

    /// Whether `label` is ASCII as a linkifier that folds compatibility forms
    /// reads it: `ｃｏｍ`, `𝐜𝐨𝐦`. After a CJK stop only such a label makes a
    /// domain: anything else there is the next sentence, `です。資料は…`, which
    /// S3 would delete as a link. No renderer Glint is held to is known to read
    /// `пример。рф` as a host, though a browser's address bar does (THREAT-MODEL
    /// T21, OWNER-CHECKS item 446).
    static func foldsToASCII(_ label: Scalars) -> Bool {
        text(label).precomposedStringWithCompatibilityMapping.unicodeScalars.allSatisfy(\.isASCII)
    }

    /// An IPv4 address from `start`, each part at most 255.
    static func ipEnd(_ s: Scalars, from start: Int) -> Int? {
        var index = start
        for part in 0 ..< 4 {
            let digitsStart = index
            while index < s.count, index - digitsStart < 3, isASCIIDigit(s[index]) {
                index += 1
            }
            guard index > digitsStart, let value = Int(text(s[digitsStart ..< index])), value <= 255 else {
                return nil
            }
            if index < s.count, isASCIIDigit(s[index]) { return nil }
            if part < 3 {
                guard index < s.count, s[index] == "." else { return nil }
                index += 1
            }
        }
        if index + 1 < s.count, s[index] == ".", isASCIIDigit(s[index + 1]) { return nil }
        return index
    }

    /// Where a host's scan can begin: a label may hold `_` and `-`, but none
    /// is read from one, or `-` and `_` in prose would each start a scan.
    static func isHostStart(_ scalar: Unicode.Scalar) -> Bool {
        isLetterOrDigit(scalar) || isLooseHostScalar(scalar)
    }

    /// Whether a scheme-less link may start at `index`: not inside a word, a
    /// domain, an address or a path. After `_` or `-` it may — GFM links
    /// `www.` after emphasis's `_` (VALUES-1), and other linkifiers take any
    /// punctuation as a boundary. After a dot it may unless a scan could have
    /// begun right before that dot, and so read this label with it: so after
    /// `.evil.example`'s bare dot, and `_.evil.example`'s or `-.evil.example`'s,
    /// since no scan begins at `_` or `-` (S3F-2). In `x_.evil.example` the scan
    /// that began at `x` already read the run, so nothing is lost by asking here.
    static func mayStartHostLink(_ s: Scalars, at index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = s[index - 1]
        if isDot(previous) { return index == 1 || !isHostStart(s[index - 2]) }
        return !(isLetterOrDigit(previous) || previous == "@")
    }

    /// Whether a scheme-relative link, `//host`, may start at `index`: two
    /// slashes where a link may begin — the start, a space, a bracket, a
    /// quote, `=`, `|` or emphasis, never a scheme's colon or a word — and a
    /// host after them of any shape, `16909060`, `0x01020304`, `[::1]` or
    /// `evil%2Eexample`, since the WHATWG parser reads each as a host (SR-3).
    static func mayStartSlashLink(_ s: Scalars, at index: Int) -> Bool {
        guard index + 2 < s.count, s[index] == "/", s[index + 1] == "/" else { return false }
        let host = s[index + 2]
        guard host == "[" || (isURLScalar(host) && host != "/") else { return false }
        guard index > 0 else { return true }
        let previous = s[index - 1]
        return isSpace(previous) || "([{<\"'=|>]*_~".unicodeScalars.contains(previous)
    }

    /// Every URL in `s`, each as the range of its text: a `scheme:` link, a
    /// `//host` one, a domain (`www.` or bare) or an IPv4 address, with any
    /// port and path. A host starts at a letter, a digit or any other host
    /// character past ASCII (`isHostStart`); a run of labels that holds no
    /// domain from its start holds none from later in it (`domainScan`).
    static func urlRanges(_ s: Scalars) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var index = 0
        var noDomainBefore = 0
        while index < s.count {
            if mayStartSlashLink(s, at: index) {
                let end = urlBodyEnd(s, from: index + 2)
                if end > index + 2 {
                    ranges.append(index ..< end)
                    index = end
                    continue
                }
            }
            if let found = scheme(s, at: index) {
                let end = urlBodyEnd(s, from: found.bodyStart)
                if end > found.bodyStart {
                    ranges.append(index ..< end)
                    index = end
                    continue
                }
            }
            if isHostStart(s[index]), mayStartHostLink(s, at: index) {
                var hostEnd = ipEnd(s, from: index)
                if hostEnd == nil, index >= noDomainBefore {
                    let scan = domainScan(s, from: index)
                    hostEnd = scan.end
                    if scan.end == nil { noDomainBefore = scan.runEnd }
                }
                if let hostEnd {
                    var end = hostEnd
                    if end < s.count, ["/", "?", "#", ":"].contains(s[end]) {
                        end = max(urlBodyEnd(s, from: end), hostEnd)
                    }
                    ranges.append(index ..< end)
                    index = end
                    continue
                }
            }
            index += 1
        }
        return ranges
    }

    /// Whether a link at `url` ends where it seems to (VALUES-5): GFM's
    /// autolink runs on to the next ASCII space — through a `|`, `^`, `"`,
    /// a bracket, a backslash, a backtick, `<`, `>` or a no-break space —
    /// then drops trailing `?!.,:*_~'";` and an unmatched `)`
    /// (cmark-gfm's `autolink_delim`). A kept link must be exactly what the
    /// selection or the typed words held, nothing appended, so it is kept
    /// only when what such a renderer would link is `url` itself.
    /// `nextSpace` is `nextASCIISpace(s)`, and `parens` `parenCounts(s)`.
    static func linkEndsWhereItSeems(_ s: Scalars, _ url: Range<Int>, nextSpace: [Int],
                                     parens: (open: [Int], close: [Int])) -> Bool
    {
        var end = nextSpace[url.upperBound]
        while end > url.upperBound {
            let last = s[end - 1]
            if "?!.,:*_~'\";".unicodeScalars.contains(last) {
                end -= 1
                continue
            }
            let opened = parens.open[end] - parens.open[url.lowerBound]
            let closed = parens.close[end] - parens.close[url.lowerBound]
            if last == ")", closed > opened {
                end -= 1
                continue
            }
            break
        }
        return end == url.upperBound
    }

    /// For each index, the first ASCII space at or after it (`s.count` when
    /// none), so each link's run-on is found at once.
    static func nextASCIISpace(_ s: Scalars) -> [Int] {
        var next = [Int](repeating: s.count, count: s.count + 1)
        var index = s.count - 1
        while index >= 0 {
            next[index] = isASCIISpace(s[index]) ? index : next[index + 1]
            index -= 1
        }
        return next
    }

    /// The count of `(` and of `)` before each index.
    static func parenCounts(_ s: Scalars) -> (open: [Int], close: [Int]) {
        var open = [Int](repeating: 0, count: s.count + 1)
        var close = [Int](repeating: 0, count: s.count + 1)
        for (index, scalar) in s.enumerated() {
            open[index + 1] = open[index] + (scalar == "(" ? 1 : 0)
            close[index + 1] = close[index] + (scalar == ")" ? 1 : 0)
        }
        return (open, close)
    }

    /// Whether `url` is a web link: `http` or `https`, or no scheme at all —
    /// a domain or an address the destination links as one. The only kind
    /// that may survive (S3).
    static func isWebLink(_ url: Scalars) -> Bool {
        guard let found = scheme(url, at: 0) else { return true }
        return found.name == "http" || found.name == "https"
    }

    // MARK: - Brackets

    /// The index of the `close` that matches the `open` at `start`, nested
    /// pairs and backslash escapes skipped, within `limit` scalars and
    /// `maxDepth` levels — no real link nests deeper, and the bound keeps a
    /// wall of brackets from costing a scan each (`aLongHostileValueIsQuick`).
    static func matching(_ s: Scalars, from start: Int, open: Unicode.Scalar, close: Unicode.Scalar,
                         limit: Int = 2_000, maxDepth: Int = 32) -> Int?
    {
        var depth = 0
        var index = start
        while index < s.count, index - start <= limit {
            let scalar = s[index]
            if scalar == "\\" {
                index += 2
                continue
            }
            if scalar == open {
                depth += 1
                if depth > maxDepth { return nil }
            }
            if scalar == close {
                depth -= 1
                if depth == 0 { return index }
            }
            index += 1
        }
        return nil
    }

    /// A Markdown link or image at `start` (`[` — the `!` before it is the
    /// caller's): the text's range, the destination's text, whether it was
    /// written in `<…>`, and the index after the whole. Inline
    /// `[t](d "title")`, its tail read as CommonMark reads it (`linkTail`),
    /// and reference `[t][r]`; for a reference the destination is `nil`.
    static func markdownLink(_ s: Scalars, at start: Int)
        -> (text: Range<Int>, destination: Scalars?, angle: Bool, end: Int)?
    {
        guard start < s.count, s[start] == "[", let close = matching(s, from: start, open: "[", close: "]"),
              close + 1 < s.count
        else { return nil }
        let textRange = (start + 1) ..< close
        if s[close + 1] == "(" {
            guard let tail = linkTail(s, at: close + 1) else { return nil }
            return (textRange, tail.destination, tail.angle, tail.end)
        }
        if s[close + 1] == "[", let refClose = matching(s, from: close + 1, open: "[", close: "]") {
            return (textRange, nil, false, refClose + 1)
        }
        return nil
    }

    static func isASCIIPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".unicodeScalars.contains(scalar)
    }

    /// Past the spaces and tabs from `start`, with at most one line ending
    /// among them: what may stand between a link's parts.
    static func linkSpaceEnd(_ s: Scalars, from start: Int) -> Int {
        var index = start
        var lineEnding = false
        while index < s.count {
            let scalar = s[index]
            if scalar == " " || scalar == "\t" {
                index += 1
            } else if scalar == "\n" || scalar == "\r", !lineEnding {
                lineEnding = true
                index += scalar == "\r" && index + 1 < s.count && s[index + 1] == "\n" ? 2 : 1
            } else {
                break
            }
        }
        return index
    }

    /// An inline link's tail at `open`, its `(`, read as CommonMark reads it
    /// (SR-3): a destination — in `<…>` on one line, or a run with no space
    /// or control and its parentheses balanced, backslash escapes skipped —
    /// then, after a space, a title in `"…"`, `'…'` or `(…)`, each optional,
    /// and `)`. A `(` in a title or an `<…>` destination is the title's or
    /// the destination's, never counted. `nil` when the tail is not one.
    static func linkTail(_ s: Scalars, at open: Int) -> (destination: Scalars, angle: Bool, end: Int)? {
        guard open < s.count, s[open] == "(" else { return nil }
        var index = linkSpaceEnd(s, from: open + 1)
        let destination: Scalars
        let angle = index < s.count && s[index] == "<"
        if angle {
            var end = index + 1
            while end < s.count, s[end] != ">" {
                let scalar = s[end]
                if scalar == "<" || scalar == "\n" || scalar == "\r" { return nil }
                end += scalar == "\\" && end + 1 < s.count && isASCIIPunctuation(s[end + 1]) ? 2 : 1
            }
            guard end < s.count else { return nil }
            destination = Array(s[(index + 1) ..< end])
            index = end + 1
        } else {
            var end = index
            var depth = 0
            while end < s.count {
                let scalar = s[end]
                if scalar == "\\", end + 1 < s.count, isASCIIPunctuation(s[end + 1]) {
                    end += 2
                    continue
                }
                if scalar.value <= 0x20 || scalar.value == 0x7F { break }
                if scalar == "(" {
                    depth += 1
                    if depth > 32 { return nil }
                }
                if scalar == ")" {
                    if depth == 0 { break }
                    depth -= 1
                }
                end += 1
            }
            guard depth == 0 else { return nil }
            destination = Array(s[index ..< end])
            index = end
        }
        let afterDestination = index
        index = linkSpaceEnd(s, from: index)
        if index > afterDestination, index < s.count, let end = titleEnd(s, at: index) {
            index = linkSpaceEnd(s, from: end)
        }
        guard index < s.count, s[index] == ")" else { return nil }
        return (destination, angle, index + 1)
    }

    /// A link title at `start` — `"…"`, `'…'` or `(…)`, backslash escapes
    /// skipped, no blank line in it, no unescaped `(` in a `(…)` one — and
    /// the index after it.
    static func titleEnd(_ s: Scalars, at start: Int) -> Int? {
        let close: Unicode.Scalar
        switch s[start] {
        case "\"": close = "\""
        case "'": close = "'"
        case "(": close = ")"
        default: return nil
        }
        var index = start + 1
        while index < s.count, s[index] != close {
            let scalar = s[index]
            if scalar == "\\" {
                index += 2
                continue
            }
            if close == ")", scalar == "(" { return nil }
            if scalar == "\n", isBlankLine(s, from: index + 1) { return nil }
            index += 1
        }
        return index < s.count ? index + 1 : nil
    }

    /// Whether the line from `start` holds nothing but spaces and tabs.
    static func isBlankLine(_ s: Scalars, from start: Int) -> Bool {
        var index = start
        while index < s.count, s[index] == " " || s[index] == "\t" {
            index += 1
        }
        return index == s.count || s[index] == "\n" || s[index] == "\r"
    }

    /// Where a reference definition could start on `line`: the `[` after
    /// its container markers — spaces, tabs, a blockquote's `>`s and list
    /// markers (`-`, `*`, `+`, `1.`, `1)`) in any order (SR-3) — or `nil`.
    static func definitionStart(_ s: Scalars, line: Range<Int>) -> Int? {
        var index = line.lowerBound
        func spaced(_ at: Int) -> Bool {
            at < line.upperBound && (s[at] == " " || s[at] == "\t")
        }
        while index < line.upperBound {
            let scalar = s[index]
            if scalar == " " || scalar == "\t" || scalar == ">" {
                index += 1
                continue
            }
            if scalar == "-" || scalar == "*" || scalar == "+", spaced(index + 1) {
                index += 2
                continue
            }
            if isASCIIDigit(scalar) {
                var end = index
                while end < line.upperBound, end - index < 9, isASCIIDigit(s[end]) {
                    end += 1
                }
                if end < line.upperBound, s[end] == "." || s[end] == ")", spaced(end + 1) {
                    index = end + 2
                    continue
                }
            }
            break
        }
        return index < line.upperBound && s[index] == "[" ? index : nil
    }

    /// A Markdown reference definition, `[label]: destination "title"`, on
    /// `line` — after any container markers (`definitionStart`), its
    /// destination on the same line, and after it only a title or nothing:
    /// its destination. A title that runs on past the line is taken as one.
    static func referenceDefinition(_ s: Scalars, line: Range<Int>) -> Scalars? {
        guard let index = definitionStart(s, line: line),
              let close = matching(s, from: index, open: "[", close: "]"), close < line.upperBound,
              close > index + 1, close + 1 < line.upperBound, s[close + 1] == ":"
        else { return nil }
        var start = close + 2
        while start < line.upperBound, isSpace(s[start]) {
            start += 1
        }
        guard start < line.upperBound else { return nil }
        let destination: Scalars
        var end: Int
        if s[start] == "<" {
            end = start + 1
            while end < line.upperBound, s[end] != ">", s[end] != "<" {
                end += 1
            }
            guard end < line.upperBound, s[end] == ">" else { return nil }
            destination = Array(s[(start + 1) ..< end])
            end += 1
        } else {
            end = start
            while end < line.upperBound, !isSpace(s[end]) {
                end += 1
            }
            destination = Array(s[start ..< end])
        }
        var rest = end
        while rest < line.upperBound, s[rest] == " " || s[rest] == "\t" {
            rest += 1
        }
        guard rest < line.upperBound else { return destination }
        guard rest > end, "\"'(".unicodeScalars.contains(s[rest]) else { return nil }
        guard let titleEnd = titleEnd(s, at: rest), titleEnd <= line.upperBound else { return destination }
        var after = titleEnd
        while after < line.upperBound, s[after] == " " || s[after] == "\t" {
            after += 1
        }
        return after == line.upperBound ? destination : nil
    }

    /// The `:`s after a label that opens `line` as a reference definition
    /// does — `[`, after any container markers, a label with no bracket in
    /// it and not past a blank line, `]:` — where `referenceDefinition`
    /// cannot read one: what S3 drops so nothing reads it as one (SR-3).
    static func unreadDefinitionColons(_ s: Scalars, line: Range<Int>) -> Range<Int>? {
        guard let open = definitionStart(s, line: line) else { return nil }
        var index = open + 1
        while index < s.count, index - open <= 1_000 {
            let scalar = s[index]
            if scalar == "\\" {
                index += 2
                continue
            }
            if scalar == "[" { return nil }
            if scalar == "\n", isBlankLine(s, from: index + 1) { return nil }
            if scalar == "]" {
                guard index > open + 1, index + 1 < s.count, s[index + 1] == ":" else { return nil }
                var end = index + 1
                while end < s.count, s[end] == ":" {
                    end += 1
                }
                return (index + 1) ..< end
            }
            index += 1
        }
        return nil
    }

    /// An angle-bracket link at `start` — `<https://…>`, Slack's
    /// `<https://…|text>`, or one of CommonMark's autolinks of any scheme,
    /// `<zz:…>`, or of an address, `<a`b@host>` (SR-2) — its URL, its text,
    /// whether it is an autolink only CommonMark's rule finds (never kept:
    /// no web scheme, or a mail link), and the index after it. A Slack
    /// sequence with no backtick in it, which an address can look like —
    /// `<!subteam^S1|@eng>` — is S4's: its fence opens before the autolink
    /// would, so every destination reads it as code. One with a backtick in
    /// it could not be fenced, and goes here (`fenceableSlackSequenceEnd`).
    static func angleLink(_ s: Scalars, at start: Int) -> (url: Scalars, text: Scalars?, onlyRemoved: Bool, end: Int)? {
        guard start + 1 < s.count, s[start] == "<" else { return nil }
        guard scheme(s, at: start + 1) != nil else {
            guard fenceableSlackSequenceEnd(s, at: start) == nil,
                  let end = uriAutolinkEnd(s, at: start) ?? emailAutolinkEnd(s, at: start)
            else { return nil }
            return (Array(s[(start + 1) ..< (end - 1)]), nil, true, end)
        }
        var end = start + 1
        var bar: Int?
        while end < s.count, end - start <= 2_000, s[end] != ">", s[end] != "<", s[end] != "\n" {
            if s[end] == "|", bar == nil { bar = end }
            end += 1
        }
        guard end < s.count, s[end] == ">" else { return nil }
        let urlEnd = bar ?? end
        let url = Array(s[(start + 1) ..< urlEnd])
        let text = bar.map { Array(s[($0 + 1) ..< end]) }
        return (url, text, false, end + 1)
    }

    /// CommonMark's URI autolink at `start`: `<`, a scheme of 2 to 32
    /// characters, `:`, anything but a space, a control, `<` or `>`, then
    /// `>` — and the index after it.
    static func uriAutolinkEnd(_ s: Scalars, at start: Int) -> Int? {
        guard start + 1 < s.count, s[start] == "<", isASCIILetter(s[start + 1]) else { return nil }
        var index = start + 2
        while index < s.count, index - start <= 33, isSchemeScalar(s[index]) {
            index += 1
        }
        let length = index - start - 1
        guard length >= 2, length <= 32, index < s.count, s[index] == ":" else { return nil }
        index += 1
        while index < s.count {
            let scalar = s[index]
            if scalar == ">" { return index + 1 }
            if scalar == "<" || scalar.value <= 0x20 || scalar.value == 0x7F { return nil }
            index += 1
        }
        return nil
    }

    /// CommonMark's address autolink at `start`: `<`, a local part of
    /// letters, digits and ``.!#$%&'*+/=?^_`{|}~-``, `@`, labels of letters,
    /// digits and inner hyphens, at most 63 each, between dots, then `>` —
    /// and the index after it.
    static func emailAutolinkEnd(_ s: Scalars, at start: Int) -> Int? {
        guard s[start] == "<" else { return nil }
        let local = ".!#$%&'*+/=?^_`{|}~-".unicodeScalars
        var index = start + 1
        while index < s.count, isASCIILetter(s[index]) || isASCIIDigit(s[index]) || local.contains(s[index]) {
            index += 1
        }
        guard index > start + 1, index < s.count, s[index] == "@" else { return nil }
        index += 1
        while true {
            let label = index
            while index < s.count, index - label < 63,
                  isASCIILetter(s[index]) || isASCIIDigit(s[index]) || s[index] == "-"
            {
                index += 1
            }
            guard index > label, s[label] != "-", s[index - 1] != "-" else { return nil }
            guard index < s.count, s[index] == "." else { break }
            index += 1
        }
        guard index < s.count, s[index] == ">" else { return nil }
        return index + 1
    }

    // MARK: - Markup

    /// An HTML comment at `start`, to its `-->` or, unclosed, to the end —
    /// where a renderer hides the rest anyway.
    static func commentEnd(_ s: Scalars, at start: Int) -> Int? {
        guard starts(s, at: start, with: "<!--") else { return nil }
        var index = start + 4
        while index < s.count {
            if starts(s, at: index, with: "-->") { return index + 3 }
            index += 1
        }
        return s.count
    }

    /// A CDATA section, a processing instruction or a declaration at
    /// `start`, each to its end or, unclosed, to the end of the text — where
    /// CommonMark's HTML block of that kind runs, raw, holding anything
    /// after it, code spans included. A declaration Slack's own sequences
    /// look like — `<!here>`, `<!subteam^…|…>`, on one line — is left to S4,
    /// which shows it as code, unless a backtick is in it: CommonMark takes
    /// that backtick as the declaration's, before any code span, and no
    /// fence can hold it (`fenceableSlackSequenceEnd`). `nextClose` is
    /// `nextIndex(of: ">", in: s)`.
    static func declarationEnd(_ s: Scalars, at start: Int, nextClose: [Int]) -> Int? {
        if starts(s, at: start, with: "<![CDATA[", ignoringCase: true) {
            var index = start + 9
            while index < s.count {
                if starts(s, at: index, with: "]]>") { return index + 3 }
                index += 1
            }
            return s.count
        }
        let isInstruction = starts(s, at: start, with: "<?")
        let isDeclaration = starts(s, at: start, with: "<!") && start + 2 < s.count && isASCIILetter(s[start + 2])
            && fenceableSlackSequenceEnd(s, at: start) == nil
        guard isInstruction || isDeclaration else { return nil }
        let close = nextClose[start + 2]
        return close < s.count ? close + 1 : s.count
    }

    /// An HTML or XML-like tag at `start` — `<b>`, `</b>`, `<img src=…/>`,
    /// `<img/src=…>`, Notion's `<mention-user url="…">` — and the index
    /// after it. Slack's `<!here>`, `<@U…>`, `<#C…>`, an autolink
    /// `<https://…>` and an address `<a@b.example>` are not tags: S3 and S4
    /// read them. A tag whose attributes run past the 2,000-scalar window
    /// goes to the next `>`, as an HTML tokenizer reads it (VALUES-7);
    /// `nextClose` is `nextIndex(of: ">", in: s)`.
    static func tagEnd(_ s: Scalars, at start: Int, nextClose: [Int]) -> Int? {
        guard s[start] == "<" else { return nil }
        var index = start + 1
        if index < s.count, s[index] == "/" { index += 1 }
        guard index < s.count, isASCIILetter(s[index]) else { return nil }
        while index < s.count {
            let scalar = s[index]
            if isASCIILetter(scalar) || isASCIIDigit(scalar) || scalar == "_" || scalar == "-" || scalar == "." {
                index += 1
            } else if scalar == ":", index + 1 < s.count, isASCIILetter(s[index + 1]) {
                index += 1
            } else {
                break
            }
        }
        guard index < s.count else { return unclosed(s, at: start) }
        if s[index] == ">" { return index + 1 }
        if s[index] == "/", index + 1 < s.count, s[index + 1] == ">" { return index + 2 }
        // A `/` after the name separates an attribute, as whitespace does;
        // anything else — `<https:`, `<bob@` — is no tag at all.
        guard isSpace(s[index]) || s[index] == "/" else { return nil }
        while index < s.count {
            guard index - start <= 2_000 else { return runOn(s, at: start, from: index, nextClose) }
            let scalar = s[index]
            if scalar == "\"" || scalar == "'" {
                var close = index + 1
                while close < s.count, close - start <= 2_000, s[close] != scalar {
                    close += 1
                }
                guard close < s.count else { return unclosed(s, at: start) }
                guard s[close] == scalar else { return runOn(s, at: start, from: index, nextClose) }
                index = close + 1
                continue
            }
            if scalar == ">" { return index + 1 }
            if scalar == "<" { return unclosed(s, at: start) }
            index += 1
        }
        return unclosed(s, at: start)
    }

    /// The end of a tag too long to read: through the next `>`, as an
    /// unclosed one when none follows.
    private static func runOn(_ s: Scalars, at start: Int, from index: Int, _ nextClose: [Int]) -> Int? {
        let close = nextClose[min(index, s.count)]
        return close < s.count ? close + 1 : unclosed(s, at: start)
    }

    /// An unclosed tag is text where it stands in a line — but one that
    /// opens its line (three spaces at most before it) with a name CommonMark
    /// opens a raw HTML block on, holding the lines after it, code spans
    /// included, goes to the end of its line (`opensRawBlock`). So does one a
    /// `>` on that line could still complete. Anything else is a sentence
    /// that starts with `<` (SR-5): the `<` stays as text.
    private static func unclosed(_ s: Scalars, at start: Int) -> Int? {
        var before = start
        while before > 0, s[before - 1] == " ", start - before < 4 {
            before -= 1
        }
        guard before == 0 || s[before - 1] == "\n", start - before <= 3 else { return nil }
        var end = start
        while end < s.count, s[end] != "\n" {
            end += 1
        }
        guard opensRawBlock(s, at: start, lineEnd: end) || s[start ..< end].contains(">") else { return nil }
        return end
    }

    /// CommonMark's block-start names: type 1, which takes no `/`, and type 6.
    /// `source` and `meta` are in some versions of the list and not others.
    static let rawBlockNames: Set<String> = ["pre", "script", "style", "textarea"]
    static let blockNames: Set<String> = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col",
        "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer",
        "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe",
        "legend", "li", "link", "main", "menu", "menuitem", "meta", "nav", "noframes", "ol", "optgroup", "option", "p",
        "param", "search", "section", "source", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title",
        "tr", "track", "ul",
    ]

    /// Whether the `<` at `start` opens CommonMark's HTML block of type 1 or
    /// 6: one of those names, in any case, then a space, a tab, the line's end
    /// or `>`.
    static func opensRawBlock(_ s: Scalars, at start: Int, lineEnd: Int) -> Bool {
        var index = start + 1
        let closing = index < lineEnd && s[index] == "/"
        if closing { index += 1 }
        let nameStart = index
        while index < lineEnd, isASCIILetter(s[index]) || isASCIIDigit(s[index]) {
            index += 1
        }
        guard index == lineEnd || s[index] == " " || s[index] == "\t" || s[index] == ">" || s[index] == "/" else {
            return false
        }
        let name = text(s[nameStart ..< index]).lowercased()
        return blockNames.contains(name) || (!closing && rawBlockNames.contains(name))
    }

    /// For each index, the first `target` at or after it (`s.count` when
    /// none).
    static func nextIndex(of target: Unicode.Scalar, in s: Scalars) -> [Int] {
        var next = [Int](repeating: s.count, count: s.count + 1)
        var index = s.count - 1
        while index >= 0 {
            next[index] = s[index] == target ? index : next[index + 1]
            index -= 1
        }
        return next
    }

    /// A Markdown image at `start` (`![`): inline, reference or shortcut.
    static func imageEnd(_ s: Scalars, at start: Int) -> Int? {
        guard start + 1 < s.count, s[start] == "!", s[start + 1] == "[" else { return nil }
        if let link = markdownLink(s, at: start + 1) { return link.end }
        guard let close = matching(s, from: start + 1, open: "[", close: "]") else { return nil }
        return close + 1
    }

    // MARK: - Code

    /// The backtick runs in `s`: where each starts, and how long it is.
    static func backtickRuns(_ s: Scalars) -> [(start: Int, length: Int)] {
        var runs: [(start: Int, length: Int)] = []
        var index = 0
        while index < s.count {
            guard s[index] == "`" else {
                index += 1
                continue
            }
            let start = index
            while index < s.count, s[index] == "`" {
                index += 1
            }
            runs.append((start, index - start))
        }
        return runs
    }

    /// The code in `s` that Glint reads every destination reading as code,
    /// and nothing else (VALUES-2, VALUES-4): what is not sure to be code is
    /// text, and S4 neutralises what is in it. Whatever this returns for a
    /// model's text keeps that value out of auto (`ActPlainText`).
    ///
    /// CommonMark pairs a run of backticks with the next run of the same
    /// length in its paragraph; where the paragraph ends depends on blocks
    /// Glint does not parse, and one run misread shifts every pairing after
    /// it. So an inline span is code only when every run of its length pairs
    /// up, in order, each pair on one line with no other backtick between —
    /// then no reading of the blocks can pair them otherwise, and no span of
    /// another length can end inside one — and, where the text could hold a
    /// table, with no `|` between, since a table splits a row into cells
    /// first. A run right after a backslash is read two ways (SR-1): as
    /// itself, where the backslash is code or escaped, and as a backtick and
    /// a run one shorter, where it escapes — so neither length is code
    /// (`unsureLengths`). A backtick an autolink or a link's tail would take
    /// is gone before this reads (S3). Glint's own fences are written to meet
    /// all of it (`neutralise`, `fenceLength`). A fenced block is code when
    /// it opens and closes at the start of a line with no backtick between
    /// (`fencedBlockContents`).
    static func codeSpans(_ s: Scalars) -> [Range<Int>] {
        let runs = backtickRuns(s)
        var spans = fencedBlockContents(s)
        guard runs.count >= 2 else { return spans }
        var lineBreaks = [Int](repeating: 0, count: s.count + 1)
        var bars = [Int](repeating: 0, count: s.count + 1)
        for (index, scalar) in s.enumerated() {
            lineBreaks[index + 1] = lineBreaks[index] + (isLineBreak(scalar) ? 1 : 0)
            bars[index + 1] = bars[index] + (scalar == "|" ? 1 : 0)
        }
        let tables = mayHoldTable(s)
        let unsure = unsureLengths(s, runs)
        var byLength: [Int: [Int]] = [:]
        for (index, run) in runs.enumerated() {
            byLength[run.length, default: []].append(index)
        }
        for (length, indices) in byLength where indices.count % 2 == 0 && !unsure.contains(length) {
            var pairs: [Range<Int>] = []
            for pair in stride(from: 0, to: indices.count, by: 2) {
                let opener = indices[pair], closer = indices[pair + 1]
                let span = runs[opener].start ..< (runs[closer].start + runs[closer].length)
                guard closer == opener + 1, lineBreaks[span.upperBound] == lineBreaks[span.lowerBound],
                      !tables || bars[span.upperBound] == bars[span.lowerBound]
                else {
                    pairs = []
                    break
                }
                pairs.append(span)
            }
            spans += pairs
        }
        return spans
    }

    /// The lines inside each fenced code block every destination reads as
    /// one. A fence can open only on a line holding three backticks or
    /// tildes in a row, and one misread — an indented fence, a tilde fence,
    /// a fence inside a list item, an unclosed one — shifts every pairing
    /// after it; so the blocks are trusted only when every such line in the
    /// text is a backtick fence at the very start of its line, and they pair
    /// in order: an opener whose info string holds no backtick, then a
    /// closer of at least as many backticks and nothing else but spaces.
    /// Slack's ``` then closes where CommonMark does. Otherwise none is.
    /// An opener's info string is not shielded.
    static func fencedBlockContents(_ s: Scalars) -> [Range<Int>] {
        var lines: [Range<Int>] = []
        var lineStart = 0
        for (index, scalar) in s.enumerated() where scalar == "\n" {
            lines.append(lineStart ..< index)
            lineStart = index + 1
        }
        lines.append(lineStart ..< s.count)
        func fence(_ line: Range<Int>) -> Int {
            var end = line.lowerBound
            while end < line.upperBound, s[end] == "`" {
                end += 1
            }
            return end - line.lowerBound
        }
        func mayFence(_ line: Range<Int>) -> Bool {
            var run: (scalar: Unicode.Scalar, count: Int) = (" ", 0)
            for scalar in s[line] {
                run = scalar == run.scalar ? (scalar, run.count + 1) : (scalar, 1)
                if run.count >= 3, scalar == "`" || scalar == "~" { return true }
            }
            return false
        }
        let fenceLines = lines.indices.filter { mayFence(lines[$0]) }
        guard !fenceLines.isEmpty, fenceLines.count % 2 == 0 else { return [] }
        var blocks: [Range<Int>] = []
        for pair in stride(from: 0, to: fenceLines.count, by: 2) {
            let opener = lines[fenceLines[pair]], closer = lines[fenceLines[pair + 1]]
            let length = fence(opener), closing = fence(closer)
            guard length >= 3, !s[(opener.lowerBound + length) ..< opener.upperBound].contains("`"),
                  closing >= length,
                  s[(closer.lowerBound + closing) ..< closer.upperBound].allSatisfy({ $0 == " " || $0 == "\t" })
            else { return [] }
            if fenceLines[pair + 1] > fenceLines[pair] + 1 {
                blocks.append(lines[fenceLines[pair] + 1].lowerBound ..< lines[fenceLines[pair + 1] - 1].upperBound)
            }
        }
        return blocks
    }

    /// Whether `s` has a line a GFM table could take as its delimiter row —
    /// only `|`, `-`, `:`, spaces and a blockquote's `>`s, a `-` among them.
    static func mayHoldTable(_ s: Scalars) -> Bool {
        var dash = false, delimiters = true, blank = true
        for scalar in s + ["\n"] {
            switch scalar {
            case "\n":
                if !blank, delimiters, dash { return true }
                dash = false
                delimiters = true
                blank = true
            case " ", "\t", ">":
                continue
            case "-":
                dash = true
                blank = false
            case "|", ":":
                blank = false
            default:
                delimiters = false
                blank = false
            }
        }
        return false
    }

    /// Whether a found mention, address, key or Slack sequence can sit in
    /// Glint's own fence as `codeSpans` will read it back: no backtick and
    /// no line break in it, and no `|` where a table could split the span.
    static func mayBeFenced(_ original: Scalars, tables: Bool) -> Bool {
        !original.contains { $0 == "`" || isLineBreak($0) || (tables && $0 == "|") }
    }

    /// The run lengths a destination may read otherwise (SR-1): a run right
    /// after a backslash, however many, is its own length to a reader that
    /// takes the backslash as code or escaped, and one shorter, a backtick
    /// later, to one that takes it as an escape.
    static func unsureLengths(_ s: Scalars, _ runs: [(start: Int, length: Int)]) -> Set<Int> {
        var lengths: Set<Int> = []
        for run in runs where run.start > 0 && s[run.start - 1] == "\\" {
            lengths.insert(run.length)
            if run.length > 1 { lengths.insert(run.length - 1) }
        }
        return lengths
    }

    /// The shortest backtick fence no run in `s` has, or may be read as
    /// having (`unsureLengths`): a span written with it pairs only with its
    /// own closing fence.
    static func fenceLength(_ s: Scalars) -> Int {
        let runs = backtickRuns(s)
        let lengths = Set(runs.map(\.length)).union(unsureLengths(s, runs))
        var length = 1
        while lengths.contains(length) {
            length += 1
        }
        return length
    }

    // MARK: - Addresses, mentions, issue keys

    static func isLocalPartScalar(_ scalar: Unicode.Scalar) -> Bool {
        isASCIILetter(scalar) || isASCIIDigit(scalar) || "._%+-".unicodeScalars.contains(scalar)
    }

    /// For each index, where its run of local-part scalars ends, so a run
    /// asked about after every key in it, `ENG-1-ENG-2-…`, costs no scan each.
    static func localPartEnds(_ s: Scalars) -> [Int] {
        var ends = [Int](repeating: s.count, count: s.count + 1)
        var index = s.count - 1
        while index >= 0 {
            ends[index] = isLocalPartScalar(s[index]) ? ends[index + 1] : index
            index -= 1
        }
        return ends
    }

    /// An email address starting at `start`, and its end. `afterMatch` —
    /// another found item ends right before it, and Glint's fence will —
    /// reads it as after a space, as every scanner below does. A local part
    /// may start with a dot: GFM links `.bob@host` whole. `localEnds` is
    /// `localPartEnds(s)`.
    static func emailEnd(_ s: Scalars, at start: Int, localEnds: [Int], afterMatch: Bool = false) -> Int? {
        guard start < s.count, isLocalPartScalar(s[start]) else { return nil }
        if !afterMatch, start > 0, isLocalPartScalar(s[start - 1]) || s[start - 1] == "@" { return nil }
        let at = localEnds[start]
        guard at < s.count, s[at] == "@", at > start, let end = domainEnd(s, from: at + 1) else { return nil }
        return end
    }

    /// A Slack control sequence at `start` — `<!here>`, `<!subteam^S1|@eng>`,
    /// `<@U1>`, `<#C1|general>` — and its end.
    static func slackSequenceEnd(_ s: Scalars, at start: Int) -> Int? {
        guard start + 2 < s.count, s[start] == "<", ["!", "@", "#"].contains(s[start + 1]) else { return nil }
        var index = start + 2
        while index < s.count, index - start <= 200 {
            let scalar = s[index]
            if scalar == ">" { return index > start + 2 ? index + 1 : nil }
            if scalar == "<" || isLineBreak(scalar) { return nil }
            index += 1
        }
        return nil
    }

    /// A Slack sequence at `start` that S4 can fence — no backtick in it —
    /// and its end. CommonMark may read the same text as raw HTML or an
    /// autolink (`<!a@b.example>`), which would take a backtick in it before
    /// any code span could pair with it (SR-2); so one with a backtick is
    /// S2's or S3's, never left to S4.
    static func fenceableSlackSequenceEnd(_ s: Scalars, at start: Int) -> Int? {
        guard let end = slackSequenceEnd(s, at: start), !s[start ..< end].contains("`") else { return nil }
        return end
    }

    static func isHandleScalar(_ scalar: Unicode.Scalar) -> Bool {
        isLetterOrDigit(scalar) || scalar == "_" || scalar == "." || scalar == "-"
    }

    /// A mention at `start` — `@here`, `@channel`, `@everyone`, `@name` — and
    /// its end: anywhere but inside a word or right after another `@`, so
    /// after `_`, `-`, `.`, `+` or `%` too, where emphasis or punctuation
    /// leaves it live (VALUES-3). An address's own `@` is never reached: the
    /// address is found from its first letter.
    static func mentionEnd(_ s: Scalars, at start: Int, afterMatch: Bool = false) -> Int? {
        guard start + 1 < s.count, s[start] == "@", isLetterOrDigit(s[start + 1]) || s[start + 1] == "_" else {
            return nil
        }
        if !afterMatch, start > 0, s[start - 1] == "@" || isLetterOrDigit(s[start - 1]) {
            return nil
        }
        var end = start + 1
        while end < s.count, isHandleScalar(s[end]) {
            end += 1
        }
        while end > start + 1, [".", "-", "_"].contains(s[end - 1]) {
            end -= 1
        }
        return end > start + 1 ? end : nil
    }

    /// An issue key at `start` — `ENG-123` — and its end: anywhere no ASCII
    /// letter or digit touches it, the word edge a linker's `\b` reads. So
    /// after `_`, `-` or `.` too (VALUES-3), beside a letter of another script,
    /// `ENG-123です`, and before a `-`, `ENG-123-fix` (S3F-3). A prefix of any
    /// length: nothing says how long a team's key is, and the edge lets only a
    /// run's first scalar start a scan, so a wall of capitals costs one.
    static func issueKeyEnd(_ s: Scalars, at start: Int, afterMatch: Bool = false) -> Int? {
        guard start < s.count, ("A" ... "Z").contains(s[start]) else { return nil }
        if !afterMatch, start > 0, isASCIILetter(s[start - 1]) || isASCIIDigit(s[start - 1]) { return nil }
        var index = start + 1
        while index < s.count, ("A" ... "Z").contains(s[index]) || isASCIIDigit(s[index]) {
            index += 1
        }
        guard index - start >= 2, index < s.count, s[index] == "-" else { return nil }
        let digitsStart = index + 1
        var end = digitsStart
        while end < s.count, isASCIIDigit(s[end]) {
            end += 1
        }
        guard end > digitsStart else { return nil }
        if end < s.count, isASCIILetter(s[end]) { return nil }
        return end
    }

    // MARK: - Punycode (RFC 3492), for showing a host

    /// `url` as the card shows it: an internationalised host in punycode,
    /// so a look-alike shows as what it is.
    static func display(_ url: Scalars) -> String {
        var hostStart = starts(url, at: 0, with: "//") ? 2 : 0
        if let found = scheme(url, at: 0) {
            let slash = url[found.bodyStart - 1]
            guard slash == "/" || slash == "\\" else { return text(url) }
            hostStart = found.bodyStart
        }
        var hostEnd = hostStart
        while hostEnd < url.count, !["/", "?", "#"].contains(url[hostEnd]) {
            hostEnd += 1
        }
        if let at = url[hostStart ..< hostEnd].lastIndex(of: "@") { hostStart = at + 1 }
        var portStart = hostEnd
        if let colon = url[hostStart ..< hostEnd].lastIndex(of: ":"), !url[hostStart ..< hostEnd].contains("]") {
            portStart = colon
        }
        let host = Array(url[hostStart ..< portStart])
        guard host.contains(where: { $0.value >= 0x80 }) else { return text(url) }
        var labels: [String] = []
        var current: Scalars = []
        for scalar in host {
            if isDot(scalar) {
                labels.append(asciiLabel(current))
                current = []
            } else {
                current.append(scalar)
            }
        }
        labels.append(asciiLabel(current))
        let shown = labels.joined(separator: ".")
        return text(url[..<hostStart]) + shown + text(url[portStart...])
    }

    /// A label in punycode — or as it is when longer than DNS's 63 scalars,
    /// which no host's label can be, so no look-alike hides in one, and the
    /// encoding, quadratic in the label, stays short (VALUES-8).
    static func asciiLabel(_ label: Scalars) -> String {
        guard label.contains(where: { $0.value >= 0x80 }), label.count <= 63 else { return text(label) }
        let folded = text(label).lowercased().precomposedStringWithCanonicalMapping
        guard let encoded = punycode(folded.unicodeScalars.map(\.value)) else { return text(label) }
        return "xn--" + encoded
    }

    static func punycode(_ input: [UInt32]) -> String? {
        let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700
        func digit(_ value: Int) -> Character {
            Character(Unicode.Scalar(UInt8(value < 26 ? 97 + value : 22 + value)))
        }
        func adapt(_ delta: Int, _ points: Int, _ first: Bool) -> Int {
            var delta = first ? delta / damp : delta / 2
            delta += delta / points
            var k = 0
            while delta > ((base - tMin) * tMax) / 2 {
                delta /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * delta / (delta + skew)
        }
        var output = String(input.filter { $0 < 0x80 }.compactMap(Unicode.Scalar.init).map(Character.init))
        let basic = output.count
        var handled = basic
        if basic > 0 { output.append("-") }
        var n = 128, delta = 0, bias = 72
        while handled < input.count {
            guard let next = input.filter({ Int($0) >= n }).min() else { return nil }
            let (product, overflow) = (Int(next) - n).multipliedReportingOverflow(by: handled + 1)
            guard !overflow else { return nil }
            delta += product
            n = Int(next)
            for code in input {
                if Int(code) < n { delta += 1 }
                guard Int(code) == n else { continue }
                var q = delta
                var k = base
                while true {
                    let t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias)
                    if q < t { break }
                    output.append(digit(t + (q - t) % (base - t)))
                    q = (q - t) / (base - t)
                    k += base
                }
                output.append(digit(q))
                bias = adapt(delta, handled + 1, handled == basic)
                delta = 0
                handled += 1
            }
            delta += 1
            n += 1
        }
        return output
    }
}
