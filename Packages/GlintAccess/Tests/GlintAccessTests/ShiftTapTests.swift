//  ShiftTapTests.swift — the double tap of ⇧, the default since the owner's
//  first live run (DESIGN decisions 246, 247).
//
//  ⇧ is how people select text by keyboard, and capitals are the most common
//  thing a keyboard does with a modifier, so this default is only safe if
//  nothing but two bare, quick taps fires it. Most of this file says what does
//  **not** fire, in two halves, because the detector hears only what the
//  monitors feed it:
//
//    · **The detector's own rules**, on the scripts the global monitors really
//      produce: `flagsChanged`, and a key-down or a button-down as
//      `.otherInput`. Each script runs at many timings: a fast typist is the
//      case that matters and no one speed is the fast one.
//    · **What the monitors do not see**, through `ModifierTapMonitor.feed` and
//      `TapSurroundings`: a scroll, which no monitor watches (a global one
//      would wake Glint for every scroll in every app, PLAN M6b); a drag begun
//      before the first tap; a key something else consumed before any monitor
//      could hear it.

import AppKit
import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

// MARK: - The detector's own rules

private let shiftDown = ModifierTapInput.flags(.shift)
private let shiftUp = ModifierTapInput.flags([])
/// A key-down or a button-down, as the monitors report one.
private let other = ModifierTapInput.otherInput

/// How many times the default detector fires on `script`, each step
/// `(input, ms)` absolute.
private func fires(_ script: [(ModifierTapInput, Int)]) -> Int {
    var detector = ModifierTapDetector()
    let start = ContinuousClock.now
    var count = 0
    for (input, ms) in script where detector.handle(input, now: start.advanced(by: .milliseconds(ms))) {
        count += 1
    }
    return count
}

/// One ⇧ press lasting `hold` ms with `other` at each of `inside`, starting at
/// `at`: `(steps, the moment it was released)`.
private func press(at: Int, hold: Int, inside: [Int] = []) -> ([(ModifierTapInput, Int)], Int) {
    var steps = [(shiftDown, at)]
    steps += inside.map { (other, at + $0) }
    steps.append((shiftUp, at + hold))
    return (steps, at + hold)
}

/// `count` presses of `hold` ms, `gap` ms apart, each with something pressed
/// at `keyAt` ms into it. `keyAt` nil makes them bare.
private func presses(_ count: Int, hold: Int, gap: Int, keyAt: Int?) -> [(ModifierTapInput, Int)] {
    var script: [(ModifierTapInput, Int)] = []
    var at = 0
    for _ in 0 ..< count {
        let (steps, end) = press(at: at, hold: hold, inside: keyAt.map { [$0] } ?? [])
        script += steps
        at = end + gap
    }
    return script
}

/// Holds from a typist's flick to a slow press, gaps from a burst to the limit.
private let holds = [15, 30, 50, 80, 120, 180, 240]
private let gaps = [5, 20, 50, 100, 200, 300]

/// The product default, pinned: changing it is a decision of the owner's,
/// not a refactor (Double-tap ⌃ also starts Apple Dictation on his Mac).
@Test func theDefaultIsADoubleTapOfShift() {
    #expect(ModifierTapDetector.Configuration().modifier == .shift)
}

/// The one thing that fires: two bare, quick taps, at every speed a person
/// could mean them.
@Test func twoBareQuickTapsFire() {
    for hold in holds {
        for gap in gaps {
            #expect(fires(presses(2, hold: hold, gap: gap, keyAt: nil)) == 1, "hold \(hold) gap \(gap)")
        }
    }
}

/// Capitals typed fast: ⇧ down, A, ⇧ up, ⇧ down, B, ⇧ up — the letter early or
/// late in the press, at every speed.
@Test func capitalsTypedFastDoNotFire() {
    for hold in holds {
        for gap in gaps {
            for keyAt in [1, hold / 2, hold - 1] {
                #expect(fires(presses(2, hold: hold, gap: gap, keyAt: keyAt)) == 0,
                        "hold \(hold) gap \(gap) key at \(keyAt)")
            }
        }
    }
    // A run of them is no better: HELLO, each letter its own press of ⇧.
    #expect(fires(presses(5, hold: 40, gap: 30, keyAt: 20)) == 0)
}

/// Rollover: the previous letter's key is still down as ⇧ goes down, and the
/// next letter lands before ⇧ comes up. Only key-downs are heard, so what
/// matters is that each press of ⇧ still has one inside it.
@Test func capitalsWithRolloverDoNotFire() {
    let script: [(ModifierTapInput, Int)] = [
        (other, 0), // the lower-case letter before them
        (shiftDown, 15), (other, 40), (shiftUp, 55), // its key-up comes here, unheard
        (shiftDown, 60), (other, 70), (shiftUp, 95),
        (other, 110),
    ]
    #expect(fires(script) == 0)
}

/// A letter between two bare presses, or either side of one bare press: a
/// pair is two bare taps with nothing between them, not any two of three.
@Test func aLetterAnywhereNearThePairBreaksIt() {
    // bare, capital, bare
    #expect(fires(press(at: 0, hold: 50).0 + press(at: 100, hold: 50, inside: [20]).0
            + press(at: 200, hold: 50).0) == 0)
    // capital, bare, capital
    #expect(fires(press(at: 0, hold: 50, inside: [20]).0 + press(at: 100, hold: 50).0
            + press(at: 200, hold: 50, inside: [20]).0) == 0)
    // bare, a lower-case letter, bare
    #expect(fires(press(at: 0, hold: 50).0 + [(other, 90)] + press(at: 120, hold: 50).0) == 0)
    // A capital and then two bare taps **is** two bare taps: nothing can tell
    // them from the gesture itself. Recorded here so that nobody reads the
    // zeros above as more than they say.
    #expect(fires(press(at: 0, hold: 50, inside: [20]).0 + press(at: 100, hold: 50).0
            + press(at: 200, hold: 50).0) == 1)
}

/// ⇧-arrow selection repeated quickly: one press of ⇧ per arrow, or one held
/// through a run of them with the key's repeats.
@Test func shiftArrowSelectionDoesNotFire() {
    for hold in holds {
        for gap in gaps {
            #expect(fires(presses(6, hold: hold, gap: gap, keyAt: hold / 2)) == 0, "hold \(hold) gap \(gap)")
        }
    }
    // Held through three arrows, released and pressed again for three more.
    let held: [(ModifierTapInput, Int)] = [
        (shiftDown, 0), (other, 20), (other, 60), (other, 100), (shiftUp, 120),
        (shiftDown, 170), (other, 190), (other, 230), (other, 270), (shiftUp, 290),
    ]
    #expect(fires(held) == 0)
    // An arrow alone between two taps: select, step, select.
    #expect(fires(press(at: 0, hold: 40).0 + [(other, 70)] + press(at: 100, hold: 40).0) == 0)
}

/// ⇧-click twice to extend a selection, the click's button-down inside each
/// press. The script is the same as a capital's because the monitors report
/// both alike, and `theMonitorsWatchEveryKeyAndButton` holds that they do.
@Test func shiftClickTwiceDoesNotFire() {
    for hold in holds {
        for gap in gaps {
            #expect(fires(presses(2, hold: hold, gap: gap, keyAt: hold / 2)) == 0, "hold \(hold) gap \(gap)")
        }
    }
}

/// ⇧ held and released twice slowly: each press too long, the pause too long,
/// or both. ⇧ has a shorter limit on a press than the other modifiers, because
/// a press of ⇧ abandoned before a letter is an everyday thing.
@Test func shiftHeldAndReleasedTwiceSlowlyDoesNotFire() {
    for hold in [251, 300, 399, 400, 500, 900] {
        #expect(fires(presses(2, hold: hold, gap: 100, keyAt: nil)) == 0, "hold \(hold)")
    }
    for gap in [301, 400, 600, 1_000] {
        #expect(fires(presses(2, hold: 80, gap: gap, keyAt: nil)) == 0, "gap \(gap)")
    }
    #expect(fires(presses(2, hold: 600, gap: 800, keyAt: nil)) == 0)
    // One long press and one short, either way round.
    #expect(fires(press(at: 0, hold: 500).0 + press(at: 600, hold: 60).0) == 0)
    #expect(fires(press(at: 0, hold: 60).0 + press(at: 160, hold: 500).0) == 0)
    // The edges of the rule.
    #expect(fires(presses(2, hold: 250, gap: 300, keyAt: nil)) == 1)
    #expect(fires(presses(2, hold: 251, gap: 300, keyAt: nil)) == 0)
    #expect(fires(presses(2, hold: 250, gap: 301, keyAt: nil)) == 0)
}

/// The longer limit stays with the modifiers it was set for: ⇧'s is its own.
@Test func onlyShiftHasTheShorterHold() {
    #expect(ModifierTapDetector.Configuration(modifier: .shift).maximumHold == .milliseconds(250))
    for modifier: NSEvent.ModifierFlags in [.control, .option, .command] {
        #expect(ModifierTapDetector.Configuration(modifier: modifier).maximumHold == .milliseconds(400))
    }
    #expect(ModifierTapDetector.Configuration(modifier: .shift, maximumHold: .milliseconds(90)).maximumHold
        == .milliseconds(90))
}

/// A chord holding ⇧: ⌘⇧4 twice, with the other modifier first or last.
@Test func aChordWithShiftInItDoesNotFire() {
    let commandFirst: [(ModifierTapInput, Int)] = [
        (.flags(.command), 0), (.flags([.command, .shift]), 20), (other, 40), (.flags(.command), 60), (.flags([]), 70),
        (.flags(.command), 120), (.flags([.command, .shift]), 140), (other, 160), (.flags(.command), 180),
        (.flags([]), 190),
    ]
    #expect(fires(commandFirst) == 0)
    let shiftFirst: [(ModifierTapInput, Int)] = [
        (.flags(.shift), 0), (.flags([.command, .shift]), 20), (.flags(.shift), 50), (.flags([]), 60),
        (.flags(.shift), 110), (.flags([.command, .shift]), 130), (.flags(.shift), 160), (.flags([]), 170),
    ]
    #expect(fires(shiftFirst) == 0)
}

// MARK: - What the monitors do not see

/// `TapSurroundings` on the rig's clock: `secondsSinceOtherInput` answers as
/// `CGEventSource` does, from when the last thing happened to now.
private final class Surroundings: TapSurroundings, @unchecked Sendable {
    let clock: FakeClock
    var lastOtherInput: ContinuousClock.Instant?
    var buttonDown = false

    init(clock: FakeClock) { self.clock = clock }

    func secondsSinceOtherInput() -> Double {
        guard let lastOtherInput else { return 86_400 }
        let elapsed = (clock.now() - lastOtherInput).components
        return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }

    func isMouseButtonDown() -> Bool { buttonDown }
}

/// A monitor on a virtual clock, fed as the global monitors feed it.
@MainActor
private final class Rig {
    let clock = FakeClock()
    let surroundings: Surroundings
    let monitor: ModifierTapMonitor
    private(set) var fired = 0

    init() {
        surroundings = Surroundings(clock: clock)
        monitor = ModifierTapMonitor(clock: clock, surroundings: surroundings)
        monitor.onDoubleTap = { [weak self] in self?.fired += 1 }
    }

    func wait(_ ms: Int) {
        clock.advance(by: .milliseconds(ms), asSleep: false)
    }

    /// Something happened that no monitor reported, and the window server
    /// counted: a scroll, a drag, a key consumed before a monitor heard it.
    func unseen() {
        surroundings.lastOtherInput = clock.now()
    }

    func down() { monitor.feed(.flags(.shift)) }
    func up() { monitor.feed(.flags([])) }

    /// One tap: 70 ms held, with `during` halfway through it.
    func tap(during: (() -> Void)? = nil) {
        down()
        wait(35)
        during?()
        wait(35)
        up()
    }
}

/// Without anything else going on, the real path fires.
@MainActor
@Test func theMonitorFiresOnABarePair() {
    let rig = Rig()
    rig.tap()
    rig.wait(120)
    rig.tap()
    #expect(rig.fired == 1)
}

/// ⇧ tapped twice with a scroll between them.
@MainActor
@Test func aScrollBetweenTheTapsDoesNotFire() {
    let rig = Rig()
    rig.tap()
    rig.wait(60)
    rig.unseen()
    rig.wait(60)
    rig.tap()
    #expect(rig.fired == 0)

    // And it costs only that pair: the next one fires.
    rig.wait(120)
    rig.tap()
    rig.wait(120)
    rig.tap()
    #expect(rig.fired == 1)
}

/// ⇧ held to scroll sideways, twice: the scroll inside each press.
@MainActor
@Test func aScrollInsideEitherPressDoesNotFire() {
    let first = Rig()
    first.tap(during: first.unseen)
    first.wait(120)
    first.tap()
    #expect(first.fired == 0, "a scroll inside the first press")

    let second = Rig()
    second.tap()
    second.wait(120)
    second.tap(during: second.unseen)
    #expect(second.fired == 0, "a scroll inside the second press")
}

/// A scroll that stopped before the first press is nothing to do with the
/// pair: scrolling to the text and then invoking Glint must work.
@MainActor
@Test func aScrollBeforeThePairDoesNotStopIt() {
    let rig = Rig()
    rig.unseen()
    rig.wait(5)
    rig.tap()
    rig.wait(120)
    rig.tap()
    #expect(rig.fired == 1)
}

/// A designer's ⇧ to constrain a drag: the button went down before the first
/// tap, so the monitors heard nothing between the taps, and a slow drag moves
/// the mouse too little for a drag event to fall between them.
@MainActor
@Test func aButtonHeldThroughThePairDoesNotFire() {
    let rig = Rig()
    rig.surroundings.buttonDown = true
    rig.tap()
    rig.wait(120)
    rig.tap()
    #expect(rig.fired == 0)
    rig.surroundings.buttonDown = false
    rig.wait(120)
    rig.tap()
    rig.wait(120)
    rig.tap()
    #expect(rig.fired == 1)
}

/// What the real surroundings count: every key and button event, drags and the
/// scroll wheel — and neither modifier changes, or no pair would ever pass, nor
/// the pointer simply moving, which a hand on a trackpad does all the time.
@Test func theSurroundingsCountEverythingButModifiersAndThePointer() {
    let counted = SystemTapSurroundings.otherInput
    for type: CGEventType in [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                              .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                              .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel]
    {
        #expect(counted.contains(type), "\(type.rawValue) is not counted")
    }
    #expect(!counted.contains(.flagsChanged), "a pair's own taps would refuse it")
    #expect(!counted.contains(.mouseMoved))
    // It answers at all, in a process with no window.
    #expect(SystemTapSurroundings().secondsSinceOtherInput() >= 0)
}

/// The monitors still watch what they watched: the scroll is asked for instead
/// of watched, so no scroll in any app wakes Glint (PLAN M6b's idle criterion).
@Test func theMonitorsWatchEveryKeyAndButton() throws {
    let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintAccess/ModifierTap.swift"), encoding: .utf8)
    #expect(source.contains("matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]"))
    #expect(!source.contains(".scrollWheel]"), "a global scroll monitor wakes Glint for every scroll in every app")
}
