//  ActSanitiser+Plain.swift — the plain-text gate: what auto rests on (M8
//  design §0.6, the lead's decision of 2026-11-04, reversible; DESIGN decision
//  230; THREAT-MODEL T21, T22, T24).
//
//  Three reviews running found a new way past the sanitiser, each through a
//  disagreement between Glint's reading of CommonMark and a renderer's — code
//  spans (VALUES-2, VALUES-4, SR-1, SR-2), link grammar (VALUES-1, SR-3) — and
//  each ended in a clean report, which is what lets auto post with nobody
//  reading. Growing the parser cannot end that. So a report is clean only when
//  every model-filled value is plain text by a rule that needs no parser: a
//  reader can check it at a glance, and no renderer's grammar comes into it.
//
//  A value is plain only when:
//
//    - it holds no backtick, backslash, `<`, `[` or `@`. Code spans, escapes,
//      raw HTML and autolinks, links, images and definitions, and mentions and
//      addresses cannot be written without one of them;
//    - S0 read nothing back, and it holds no `&#` and nothing else shaped like
//      a character reference, known or not, for any destination: `&#96;` is a
//      backtick, a reader less strict than CommonMark takes `&#96` or eight
//      digits, and whether Slack's connector decodes a second time is not
//      Glint's to know;
//    - it holds no `//` and no word starting `www.`: the bare links a renderer
//      makes whatever the characters around them, which the scanners read by
//      rules that have been wrong (`1https://…`, `www.😀.ws`);
//    - it holds no `~~~` and no table — a `|` with a line of only dashes, bars,
//      colons, spaces and `>`s — and no number a list would drop: one opening a
//      line, past any markers, must count on from the last such number or start
//      again at 1, with no zero before it. What follows a tilde fence on its
//      line, a row's cells past its header's and a list's numbers after its
//      first are dropped from what renders (measured against micromark with
//      GFM, 2026-11-04): hidden text, and no other word or number is;
//    - it holds nothing invisible but what a script or an emoji needs: no format
//      character and no other default-ignorable scalar, whatever S1 knows; a
//      joiner only between two non-ASCII scalars, neither an ideograph, and a
//      variation selector only as an emoji's or a keycap's presentation. A run
//      of joiners, one between Latin letters, or a selector after an ideograph
//      (eight bits each, U+E0100–E01EF) spells bytes no one can see. What is
//      left carries a bit or two a place, and this is no promise that nothing
//      can be hidden: a word's choice or a no-break space carries bytes too;
//    - nothing in the settled text is exempt from S4 as code. Today only a
//      backtick can make such a range, so the first rule already holds it;
//      this one is here for whatever `ActScan.codeSpans` learns next.
//
//  What cannot make a link, an image, a mention or hidden text on its own stays
//  out of it: `*`, `_`, `(`, `!`, `]`, a lone `|`, a line of dashes, a `>` or `-`
//  opening a line, and an indented line, which is code to a renderer and text
//  to the scanners, so what is in it is found.
//
//  Nothing is removed or changed for this. The value goes on the card
//  (`ActSanitiserReport.markupHeld`), and what still passes is for the bare
//  scanners: the only part of auto that depends on how a renderer reads.

import Foundation

enum ActPlainText {
    /// Whether one value, as the model wrote it and as S0 read it back, is
    /// plain text. `codeRanges` is what `ActScan.codeSpans` finds in the
    /// settled text, less Glint's own fences.
    static func isPlain(written: Scalars, decoded: Scalars, codeRanges: [Range<Int>]) -> Bool {
        !written.contains(where: isMarkup) && decoded == written && !holdsReference(written)
            && !holdsBareLink(written) && !hidesText(written) && !holdsDroppedNumber(written)
            && !holdsInvisible(written) && codeRanges.isEmpty
    }

    /// The characters no link, image, raw HTML, code span, escape, mention or
    /// address can be written without.
    static func isMarkup(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "`", "\\", "<", "[", "@": true
        default: false
        }
    }

    /// Whether `s` holds `&#`, or anything else shaped like a character
    /// reference (`ActEntities.reference`), a name Glint does not know included.
    static func holdsReference(_ s: Scalars) -> Bool {
        s.indices.contains { index in
            guard s[index] == "&" else { return false }
            return ActScan.starts(s, at: index, with: "&#") || ActEntities.reference(in: s, at: index) != nil
        }
    }

    /// Whether `s` holds `//`, or a word starting `www.`: GFM links `www. ` too,
    /// and `Awww. Thanks` does not start with it.
    static func holdsBareLink(_ s: Scalars) -> Bool {
        s.indices.contains { index in
            if ActScan.starts(s, at: index, with: "//") { return true }
            guard ActScan.starts(s, at: index, with: "www", ignoringCase: true), index + 3 < s.count,
                  ActScan.isDot(s[index + 3])
            else { return false }
            return index == 0 || !ActScan.isLetterOrDigit(s[index - 1])
        }
    }

    /// Whether `s` holds what a renderer drops: three tildes anywhere, since a
    /// fence can open inside a blockquote or a list, or a table.
    static func hidesText(_ s: Scalars) -> Bool {
        s.indices.contains { ActScan.starts(s, at: $0, with: "~~~") } || (s.contains("|") && ActScan.mayHoldTable(s))
    }

    /// Whether `s` holds a number a list would drop. A list shows 1, 2, 3 whatever
    /// its source says, so any number after its first can carry digits no reader
    /// sees: a number opening a line — past spaces, `>`s, bullets and other
    /// numbers, since a list goes on through a blank line, a lazy line, a
    /// blockquote and a nested list alike — is held unless it counts on from the
    /// last, wherever that stood, or starts again at 1, and it is held with a zero
    /// before it (`04.` shows 4). A first number stays on the screen; a list numbered
    /// 1, 1, 1 is how some people write one, at a bit a line.
    static func holdsDroppedNumber(_ s: Scalars) -> Bool {
        func endsMarker(_ index: Int) -> Bool {
            index == s.count || s[index] == " " || s[index] == "\t" || ActScan.isLineBreak(s[index])
        }
        var last: Int?
        var index = 0
        while index < s.count {
            opening: while index < s.count {
                let scalar = s[index]
                if scalar == " " || scalar == "\t" || scalar == ">" {
                    index += 1
                } else if scalar == "-" || scalar == "*" || scalar == "+", index + 1 < s.count,
                          s[index + 1] == " " || s[index + 1] == "\t"
                {
                    index += 2
                } else {
                    var end = index
                    while end < s.count, end - index < 10, ActScan.isASCIIDigit(s[end]) {
                        end += 1
                    }
                    // CommonMark's marker: at most nine digits.
                    guard end > index, end - index <= 9, end < s.count, s[end] == "." || s[end] == ")",
                          endsMarker(end + 1), let value = Int(ActScan.text(s[index ..< end]))
                    else { break opening }
                    if s[index] == "0", end - index > 1 { return true }
                    if let last, value != last + 1, value != 1 { return true }
                    last = value
                    index = end + 1
                }
            }
            while index < s.count, !ActScan.isLineBreak(s[index]) {
                index += 1
            }
            index += 1
        }
        return false
    }

    /// Whether `s` holds a format character or a default-ignorable scalar, but a
    /// joiner where a script or an emoji uses one and a selector doing a
    /// presentation's job. Persian's non-joiner and an emoji's joiner stand
    /// between two non-ASCII scalars; no ideographic text uses either.
    static func holdsInvisible(_ s: Scalars) -> Bool {
        s.indices.contains { index in
            if isJoiner(s[index]) {
                guard index > 0, index + 1 < s.count else { return true }
                return [s[index - 1], s[index + 1]].contains { $0.isASCII || isJoiner($0) || $0.properties.isIdeographic }
            }
            if isPresentationSelector(s, at: index) { return false }
            return s[index].properties.generalCategory == .format || s[index].properties.isDefaultIgnorableCodePoint
        }
    }

    private static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\u{200C}" || scalar == "\u{200D}"
    }

    /// U+FE0E or U+FE0F on an emoji, or U+FE0F on a digit, `#` or `*` a keycap's
    /// mark follows. Those three are emoji to Unicode, and alone a selector
    /// after one changes nothing anyone sees.
    private static func isPresentationSelector(_ s: Scalars, at index: Int) -> Bool {
        guard s[index] == "\u{FE0E}" || s[index] == "\u{FE0F}", index > 0, s[index - 1].properties.isEmoji else {
            return false
        }
        return !s[index - 1].isASCII || (s[index] == "\u{FE0F}" && index + 1 < s.count && s[index + 1] == "\u{20E3}")
    }
}
