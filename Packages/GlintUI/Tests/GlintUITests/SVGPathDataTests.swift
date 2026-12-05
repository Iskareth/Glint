//  SVGPathDataTests.swift — SVG path data from a `CGPath`: precision and
//  closure (M6a).

import CoreGraphics
import Testing
@testable import GlintUI

@Test func precision() {
    // Rounded to the precision asked for, trailing zeros and a bare point
    // dropped, never `-0`, always a `.` whatever the locale.
    #expect(SVGPathData.number(12.3456, precision: 2) == "12.35")
    #expect(SVGPathData.number(12.3456, precision: 0) == "12")
    #expect(SVGPathData.number(12.3456, precision: 3) == "12.346")
    #expect(SVGPathData.number(2.10, precision: 2) == "2.1")
    #expect(SVGPathData.number(100, precision: 2) == "100")
    #expect(SVGPathData.number(0.05, precision: 2) == "0.05")
    #expect(SVGPathData.number(0.1 + 0.2, precision: 2) == "0.3")
    #expect(SVGPathData.number(-1.5, precision: 2) == "-1.5")
    #expect(SVGPathData.number(-0.001, precision: 2) == "0")
    #expect(SVGPathData.number(0.005, precision: 2) == "0.01")
    #expect(SVGPathData.number(-0.005, precision: 2) == "-0.01")
    #expect(SVGPathData.number(.nan, precision: 2) == "0")

    // On a path: the same point at three precisions.
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 1.23456, y: 7.8))
    path.addLine(to: CGPoint(x: 10, y: -0.0001))
    #expect(SVGPathData.svg(path, precision: 2) == "M1.23 7.8 L10 0")
    #expect(SVGPathData.svg(path, precision: 0) == "M1 8 L10 0")
    #expect(SVGPathData.svg(path, precision: 4) == "M1.2346 7.8 L10 -0.0001")
    // The default is two decimals: the mockup's own precision.
    #expect(SVGPathData.svg(path) == SVGPathData.svg(path, precision: 2))
}

@Test func closure() {
    // A closed polygon ends in `Z`; an open one does not.
    let closed = CGMutablePath()
    closed.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)])
    closed.closeSubpath()
    #expect(SVGPathData.svg(closed) == "M0 0 L10 0 L10 10 Z")
    let open = CGMutablePath()
    open.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)])
    #expect(SVGPathData.svg(open) == "M0 0 L10 0")

    // Two closed subpaths: two `M`s and two `Z`s, in order.
    let twice = CGMutablePath()
    twice.addPath(closed)
    twice.addPath(closed, transform: CGAffineTransform(translationX: 20, y: 0))
    #expect(SVGPathData.svg(twice) == "M0 0 L10 0 L10 10 Z M20 0 L30 0 L30 10 Z")

    // Curves keep their control points.
    let curved = CGMutablePath()
    curved.move(to: .zero)
    curved.addQuadCurve(to: CGPoint(x: 10, y: 0), control: CGPoint(x: 5, y: 5))
    curved.addCurve(to: CGPoint(x: 20, y: 0), control1: CGPoint(x: 12, y: 3), control2: CGPoint(x: 18, y: 3))
    curved.closeSubpath()
    #expect(SVGPathData.svg(curved) == "M0 0 Q5 5 10 0 C12 3 18 3 20 0 Z")

    // Every part of the mark is closed, once.
    for part in MarkPart.allCases {
        let data = SVGPathData.svg(MarkGeometry.canonicalPath(part).cgPath)
        #expect(data.hasPrefix("M") && data.hasSuffix(" Z"), "\(part): \(data)")
        #expect(data.filter { $0 == "Z" }.count == 1)
    }
}
