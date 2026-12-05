//  SVGPathData.swift — a `CGPath` written as SVG path data.
//
//  The mark is literal data in `MarkGeometry`, and the `.icon`'s layers
//  (`App/AppIcon.icon/Assets/*.svg`) are SVG. This is the bridge, so the SVG is
//  produced from the Swift geometry rather than retyped beside it, and a test
//  can hold the two equal (`AppIconSpecTests.theIconLayersAreTheMarksGeometry`,
//  `SVGPathDataTests`).

import CoreGraphics
import Foundation

/// SVG path data from a `CGPath`.
public enum SVGPathData {
    /// The path as SVG path data: absolute commands (`M`, `L`, `Q`, `C`, `Z`)
    /// separated by single spaces, each coordinate rounded to `precision`
    /// decimals with trailing zeros dropped — `M123.05 70.18 C116.15 67.68 … Z`.
    ///
    /// Locale-independent (always a `.` and never a grouping separator), and
    /// never `-0`, so the same path always writes the same string.
    public static func svg(_ path: CGPath, precision: Int = 2) -> String {
        var parts: [String] = []
        let digits = max(precision, 0)
        func point(_ point: CGPoint) -> String {
            "\(number(point.x, precision: digits)) \(number(point.y, precision: digits))"
        }
        path.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                parts.append("M\(point(points[0]))")
            case .addLineToPoint:
                parts.append("L\(point(points[0]))")
            case .addQuadCurveToPoint:
                parts.append("Q\(point(points[0])) \(point(points[1]))")
            case .addCurveToPoint:
                parts.append("C\(point(points[0])) \(point(points[1])) \(point(points[2]))")
            case .closeSubpath:
                parts.append("Z")
            @unknown default:
                break
            }
        }
        return parts.joined(separator: " ")
    }

    /// One coordinate: rounded half away from zero to `precision` decimals,
    /// trailing zeros and a bare `.` dropped, `-0` written `0`.
    static func number(_ value: CGFloat, precision: Int) -> String {
        guard value.isFinite else { return "0" }
        var scale: Double = 1
        for _ in 0 ..< precision { scale *= 10 }
        let scaled = (Double(value) * scale).rounded(.toNearestOrAwayFromZero)
        guard scaled != 0 else { return "0" }
        let negative = scaled < 0
        let magnitude = abs(scaled)
        let whole = (magnitude / scale).rounded(.towardZero)
        let fraction = magnitude - whole * scale
        var text = String(Int64(whole))
        if precision > 0, fraction > 0 {
            var digits = String(Int64(fraction))
            while digits.count < precision { digits = "0" + digits }
            while digits.hasSuffix("0") { digits.removeLast() }
            text += "." + digits
        }
        return negative ? "-" + text : text
    }
}
