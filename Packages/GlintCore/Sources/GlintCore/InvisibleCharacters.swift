//  InvisibleCharacters.swift — text a person cannot see but a model reads.
//
//  A voice file or an `actions.json` template is text Glint puts in front of
//  the model on every turn. Some of it can be invisible in every editor and
//  in Glint's own preview, and still be read: Unicode tag characters spell
//  out ASCII a model follows ("ASCII smuggling"), bidirectional controls make
//  the text shown differ from the text sent, and zero-width characters hide
//  words between letters. An imported skill is the obvious carrier
//  (THREAT-MODEL T15). So such files are **refused** — never cleaned, since a
//  silent clean would send something other than what the user previewed.
//
//  The scan is over Unicode scalars, never `Character`s: a tag sequence
//  attaches to the letter before it and hides inside its grapheme, so
//  "Hi" followed by six tag characters is two characters — and still carries
//  six hidden scalars.
//
//  Variation selectors are the same trick with a legitimate use. One after an
//  emoji picks its presentation (U+FE0F), one after a CJK ideograph picks a
//  glyph variant (U+E0100–E01EF); either is invisible and carries nothing.
//  But 256 selectors are enough to spell any byte, and a run of them after an
//  emoji — or one after every ordinary letter — hides a whole message in
//  text that looks unchanged (publicly shown in 2025; M5 lane S1's review).
//  So a selector is allowed only once, and only after a scalar that takes
//  one: an emoji for U+FE0E/U+FE0F, an ideograph for the others.

import Foundation

public enum InvisibleCharacters {
    /// Every hidden scalar in `text`, in order. Empty when there is none.
    ///
    /// Refused: tag characters (U+E0000–E007F), the bidirectional embeddings
    /// and overrides (U+202A–202E) and isolates (U+2066–2069), ZERO WIDTH
    /// SPACE (U+200B), WORD JOINER (U+2060), a BYTE ORDER MARK anywhere but
    /// the very start (U+FEFF), and the C0 and C1 control characters (with
    /// DELETE) except tab and line feed.
    ///
    /// Allowed: ZERO WIDTH NON-JOINER (U+200C) and ZERO WIDTH JOINER
    /// (U+200D), which scripts such as Persian and the emoji sequences need,
    /// and which carry nothing on their own.
    ///
    /// Variation selectors (U+FE00–FE0F, U+E0100–E01EF) are refused unless
    /// each is the only one after the scalar before it, and that scalar takes
    /// it: an emoji for VS15 and VS16 (U+FE0E, U+FE0F), an ideograph for every
    /// other selector. So "❤️" and an ideographic variation sequence pass; a
    /// selector after a Latin letter, at the start, or after another selector
    /// does not.
    public static func scan(_ text: String) -> [Unicode.Scalar] {
        var hidden: [Unicode.Scalar] = []
        var previous: Unicode.Scalar?
        for (index, scalar) in text.unicodeScalars.enumerated() {
            if isHidden(scalar, at: index, after: previous) { hidden.append(scalar) }
            previous = scalar
        }
        return hidden
    }

    /// Whether `text` holds any scalar `scan` refuses.
    public static func containsHidden(_ text: String) -> Bool {
        var previous: Unicode.Scalar?
        for (index, scalar) in text.unicodeScalars.enumerated() {
            if isHidden(scalar, at: index, after: previous) { return true }
            previous = scalar
        }
        return false
    }

    static func isHidden(_ scalar: Unicode.Scalar, at index: Int, after previous: Unicode.Scalar?) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A: false
        case 0x00 ... 0x1F, 0x7F ... 0x9F: true
        case 0x200B, 0x2060: true
        case 0x202A ... 0x202E, 0x2066 ... 0x2069: true
        case 0xFEFF: index != 0
        case 0xE0000 ... 0xE007F: true
        case 0xFE00 ... 0xFE0F, 0xE0100 ... 0xE01EF: !selectsAVariant(scalar, of: previous)
        default: false
        }
    }

    /// Whether `selector` is doing a variation selector's job on `base`: it
    /// follows a scalar that takes it. A selector is itself neither an emoji
    /// nor an ideograph, so a second selector in a row is refused by the same
    /// rule (`aSelectorIsNeitherAnEmojiNorAnIdeograph` pins that premise).
    private static func selectsAVariant(_ selector: Unicode.Scalar, of base: Unicode.Scalar?) -> Bool {
        guard let base else { return false }
        switch selector.value {
        case 0xFE0E, 0xFE0F: return base.properties.isEmoji
        default: return base.properties.isIdeographic
        }
    }
}
