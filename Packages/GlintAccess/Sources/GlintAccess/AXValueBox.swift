//  AXValueBox.swift — the payloads that cross the AXClient seam.
//
//  ARCHITECTURE §2.2: `AXValueBox` is "a sum type over the handful of AX
//  payloads Glint reads and writes (string, range, rect, bool, element)". It
//  stays in GlintAccess — it is named in no other module's API — and it exists
//  so the seam carries no `CFTypeRef` and a fake can be written without
//  ApplicationServices.

import CoreGraphics
import Foundation

/// An opaque, **actor-local** reference to one accessibility element (or to a
/// CF value Glint never inspects, such as a text-marker range).
///
/// Deliberately a class and deliberately **not** `Sendable`: an `AXUIElement`
/// may not cross an actor boundary (ARCHITECTURE §2.2), and the compiler is the
/// thing that should enforce that rather than a comment. `SelectionReader` and
/// `TextInserter` each resolve their own handles inside their own actor and
/// never pass one out; `Selection` carries none.
public final class AXHandle {
    /// The wrapped value. `AXUIElement` for `SystemAXClient`; whatever a fake
    /// finds convenient. Never interpreted outside the client that made it.
    public let token: AnyObject

    public init(token: AnyObject) { self.token = token }
}

extension AXHandle: Equatable {
    /// Identity, not value: two handles are the same handle or they are not.
    /// `AXUIElement` has its own equality, so `SystemAXClient` compares tokens
    /// with `CFEqual` where that matters; nothing in this module relies on it.
    public static func == (lhs: AXHandle, rhs: AXHandle) -> Bool { lhs === rhs }
}

/// Why an accessibility call did not answer.
///
/// A small, closed vocabulary rather than the raw `AXError`, so that a fake can
/// produce every failure this module handles without importing
/// ApplicationServices, and so a new `AXError` case cannot silently become an
/// unhandled path. `SystemAXClient` maps `AXError` onto it.
public enum AXFault: Error, Equatable, Sendable {
    /// The element does not implement the attribute (`kAXErrorAttributeUnsupported`,
    /// `kAXErrorParameterizedAttributeUnsupported`). The normal answer for a
    /// native app asked for a web-area attribute — not an error worth a log line.
    case unsupported
    /// No value, though the attribute exists (`kAXErrorNoValue`).
    case noValue
    /// The element went away (`kAXErrorInvalidUIElement`, `…ObserverInvalid`).
    case invalidElement
    /// The app did not answer in time, or is not answering at all
    /// (`kAXErrorCannotComplete`). This is the 0.3 s per-element timeout firing;
    /// measured on Notes' first touch, APP-COMPAT §8.
    case cannotComplete
    /// Accessibility is not granted, or the app refused (`kAXErrorAPIDisabled`,
    /// `kAXErrorNotImplemented`, `…IllegalArgument` on a write).
    case notPermitted
    /// Anything else, with the raw code so a trace can name it.
    case other(Int32)
}

/// One accessibility payload, in or out.
///
/// Not `Sendable` on purpose: `.element` and `.opaque` carry `AXHandle`s, and
/// this type is only ever a local of the reader or the inserter.
public enum AXValueBox {
    case string(String)
    case bool(Bool)
    case int(Int)
    /// UTF-16, in the element's own coordinates — the only unit AX speaks.
    case range(NSRange)
    /// Quartz coordinates (top-left origin of the primary display) as AX
    /// reports them. Flipping into AppKit points is `Geometry`'s job, at the
    /// edge of the module, never here.
    case rect(CGRect)
    case point(CGPoint)
    case size(CGSize)
    case element(AXHandle)
    case elements([AXHandle])
    /// A CF value Glint passes back to another AX call without ever looking
    /// inside it: `AXSelectedTextMarkerRange` is the only one today.
    case opaque(AXHandle)
}

public extension AXValueBox {
    var stringValue: String? { if case let .string(value) = self { value } else { nil } }
    var boolValue: Bool? { if case let .bool(value) = self { value } else { nil } }
    var intValue: Int? { if case let .int(value) = self { value } else { nil } }
    var rangeValue: NSRange? { if case let .range(value) = self { value } else { nil } }
    var rectValue: CGRect? { if case let .rect(value) = self { value } else { nil } }
    var pointValue: CGPoint? { if case let .point(value) = self { value } else { nil } }
    var sizeValue: CGSize? { if case let .size(value) = self { value } else { nil } }
    var elementValue: AXHandle? { if case let .element(value) = self { value } else { nil } }
    var elementsValue: [AXHandle]? { if case let .elements(value) = self { value } else { nil } }

    /// A marker range, or any other value we only ever hand straight back.
    var opaqueValue: AXHandle? {
        switch self {
        case let .opaque(handle): handle
        case let .element(handle): handle
        default: nil
        }
    }
}
