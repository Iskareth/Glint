//  ActSanitiser+Entities.swift — CommonMark's character references, read
//  back before the scanners and escaped after them (S0 and S5 for Linear,
//  Notion and a learned tool; the full M8 review's VALUES-6).
//
//  CommonMark decodes `&#58;`, `&#x3a;` and `&colon;` in text and in link
//  destinations, so `https&#58;//evil&#46;example` renders as a URL the
//  scanners, reading raw scalars, would never see. So the value is read back
//  first — one level, left to right, as the renderer does — numeric
//  references always, named ones from the table below; and after the passes
//  every `&` that would still begin a reference is written `&amp;`, so it
//  renders as written. Either way the destination reads exactly the text
//  the scanners read: a reference Glint does not know shows as itself.
//
//  The escaping is undone by the next read-back (`&amp;` is in the table),
//  so a second pass gives the same text.

import Foundation

extension ActSanitiser {
    /// One level of character references read back, as CommonMark reads
    /// them: numeric ones always, named ones Glint knows; any other kept.
    static func markdownDecoded(_ s: Scalars) -> Scalars {
        guard s.contains("&") else { return s }
        var out: Scalars = []
        out.reserveCapacity(s.count)
        var index = 0
        while index < s.count {
            if s[index] == "&", let reference = ActEntities.reference(in: s, at: index),
               let value = reference.value
            {
                out += value
                index = reference.end
                continue
            }
            out.append(s[index])
            index += 1
        }
        return out
    }

    /// Every `&` that begins something CommonMark could read as a reference,
    /// as `&amp;`: what is sent shows as it is written.
    static func markdownEscaped(_ s: Scalars) -> Scalars {
        guard s.contains("&") else { return s }
        var out: Scalars = []
        out.reserveCapacity(s.count)
        for (index, scalar) in s.enumerated() {
            if scalar == "&", ActEntities.reference(in: s, at: index) != nil {
                out += Array("&amp;".unicodeScalars)
            } else {
                out.append(scalar)
            }
        }
        return out
    }
}

enum ActEntities {
    /// A reference-shaped run at `index` — `&#` and 1–7 digits, `&#x` and
    /// 1–6 hex digits, or `&` and a name of at most 32 ASCII letters and
    /// digits, then `;` — its end, and what it reads as: `nil` for a name
    /// Glint does not know.
    static func reference(in s: Scalars, at index: Int) -> (end: Int, value: Scalars?)? {
        guard index + 2 < s.count, s[index] == "&" else { return nil }
        if s[index + 1] == "#" {
            var start = index + 2
            let hex = s[start] == "x" || s[start] == "X"
            if hex { start += 1 }
            var end = start
            while end < s.count, end - start < (hex ? 6 : 7),
                  hex ? s[end].properties.isASCIIHexDigit : ActScan.isASCIIDigit(s[end])
            {
                end += 1
            }
            guard end > start, end < s.count, s[end] == ";",
                  let number = UInt32(ActScan.text(s[start ..< end]), radix: hex ? 16 : 10)
            else { return nil }
            // As CommonMark has it: U+0000 and what is no scalar read as U+FFFD.
            let scalar = number == 0 ? nil : Unicode.Scalar(number)
            return (end + 1, [scalar ?? "\u{FFFD}"])
        }
        guard ActScan.isASCIILetter(s[index + 1]) else { return nil }
        var end = index + 1
        while end < s.count, end - index <= 32, ActScan.isASCIILetter(s[end]) || ActScan.isASCIIDigit(s[end]) {
            end += 1
        }
        guard end < s.count, s[end] == ";" else { return nil }
        let name = ActScan.text(s[(index + 1) ..< end])
        return (end + 1, named[name].map { Array($0.unicodeScalars) })
    }

    /// The HTML5 names Glint reads back: the escapes text uses, every name
    /// of an ASCII punctuation mark — the separators a URL, an address or a
    /// key could hide behind — and the spaces, dashes and invisible ones
    /// (which S1 then strips). Case matters, as in HTML.
    static let named: [String: String] = [
        "amp": "&", "AMP": "&", "lt": "<", "LT": "<", "gt": ">", "GT": ">", "quot": "\"", "QUOT": "\"",
        "apos": "'", "excl": "!", "num": "#", "dollar": "$", "percnt": "%", "lpar": "(", "rpar": ")", "ast": "*",
        "midast": "*", "plus": "+", "comma": ",", "period": ".", "sol": "/", "colon": ":", "semi": ";",
        "equals": "=", "quest": "?", "commat": "@", "lsqb": "[", "lbrack": "[", "bsol": "\\", "rsqb": "]",
        "rbrack": "]", "Hat": "^", "lowbar": "_", "UnderBar": "_", "grave": "`", "DiacriticalGrave": "`",
        "lcub": "{", "lbrace": "{", "verbar": "|", "vert": "|", "VerticalLine": "|", "rcub": "}", "rbrace": "}",
        "Tab": "\t", "NewLine": "\n", "nbsp": "\u{A0}", "NonBreakingSpace": "\u{A0}", "ensp": "\u{2002}",
        "emsp": "\u{2003}", "thinsp": "\u{2009}", "hyphen": "\u{2010}", "dash": "\u{2010}", "ndash": "\u{2013}",
        "mdash": "\u{2014}", "hellip": "\u{2026}", "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}",
        "rdquo": "\u{201D}", "laquo": "\u{AB}", "raquo": "\u{BB}", "middot": "\u{B7}", "bull": "\u{2022}",
        "copy": "\u{A9}", "reg": "\u{AE}", "trade": "\u{2122}", "shy": "\u{AD}", "ZeroWidthSpace": "\u{200B}",
        "NegativeVeryThinSpace": "\u{200B}", "NegativeThinSpace": "\u{200B}", "NegativeMediumSpace": "\u{200B}",
        "NegativeThickSpace": "\u{200B}", "zwnj": "\u{200C}", "zwj": "\u{200D}", "lrm": "\u{200E}",
        "rlm": "\u{200F}",
    ]
}
