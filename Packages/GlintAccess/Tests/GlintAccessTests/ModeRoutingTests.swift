//  ModeRoutingTests.swift — the mode a popover opens in, fed what `open()`
//  really holds.
//
//  Every target here is **promoted**, as production promotes every spark click
//  before `open()` runs (`Coordinator.sparkClicked`). A routing rule keyed on
//  `target.trigger == .gesture` would pass a test fed `.gesture` directly and
//  never fire in the app — the shape of F2's original fix in the M5 critique.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

private func promotedTarget() -> SelectionTarget {
    SelectionTarget(pid: 42, bundleID: "com.apple.textedit", appName: "TextEdit",
                    mouseUpPoint: CGPoint(x: 300, y: 400), pointerEvidence: .selectionEndpoint,
                    trigger: .gesture)
        .promotedToExplicit()
}

private func selection(text: String, editable: Bool) -> Selection {
    Selection(text: text, range: text.isEmpty ? nil : NSRange(location: 0, length: text.utf16.count),
              bounds: nil, isEditable: editable, pid: 42, bundleID: "com.apple.textedit",
              windowTitle: "Draft", boundsSource: .mouseUpPoint,
              strategyUsed: text.isEmpty ? .none : .axSelectedText)
}

@Test func textInAnEditableElementIsEdit() {
    for source in InvocationSource.allCases {
        let decision = ModeRouting.decide(source: source, target: promotedTarget(),
                                          selection: selection(text: "brown fox", editable: true),
                                          editableFocus: true)
        #expect(decision.mode == .edit, "\(source)")
        #expect(decision.empty == nil, "\(source)")
    }
}

@Test func textElsewhereIsRead() {
    for source in InvocationSource.allCases {
        for editableFocus in [false, true] {
            let decision = ModeRouting.decide(source: source, target: promotedTarget(),
                                              selection: selection(text: "brown fox", editable: false),
                                              editableFocus: editableFocus)
            #expect(decision.mode == .read, "\(source) editableFocus=\(editableFocus)")
            #expect(decision.empty == nil)
        }
    }
}

/// F2: a spark is only ever shown over a selection, so a click on it whose
/// read came back empty is a failed read — never a caret. Compose there would
/// insert "at the caret" over the selection the user pointed at, and the
/// notice would say nothing was selected.
@Test func sparkClickOverUnreadableGoesToAsk() {
    let target = promotedTarget()
    #expect(target.trigger == .explicit, "the fixture must be what production feeds")
    for editableFocus in [true, false] {
        for editable in [true, false] {
            let decision = ModeRouting.decide(source: .sparkClick, target: target,
                                              selection: selection(text: "", editable: editable),
                                              editableFocus: editableFocus)
            #expect(decision.mode == .ask, "editableFocus=\(editableFocus) editable=\(editable)")
            #expect(decision.empty == .unreadable)
        }
    }
}

/// Whitespace is no text (`Selection.hasText`): the same rule.
@Test func aSparkClickThatReadOnlyWhitespaceIsStillUnreadable() {
    let decision = ModeRouting.decide(source: .sparkClick, target: promotedTarget(),
                                      selection: selection(text: "  \n", editable: true), editableFocus: true)
    #expect(decision.mode == .ask)
    #expect(decision.empty == .unreadable)
}

@Test func theHotkeyAtACaretInAnEditableFieldIsCompose() {
    let decision = ModeRouting.decide(source: .hotkey, target: promotedTarget(),
                                      selection: selection(text: "", editable: true), editableFocus: true)
    #expect(decision.mode == .compose)
    #expect(decision.empty == nil)
}

@Test func theHotkeyWithNothingSelectedAndNothingEditableIsAskWithNoSelection() {
    let decision = ModeRouting.decide(source: .hotkey, target: promotedTarget(),
                                      selection: selection(text: "", editable: false), editableFocus: false)
    #expect(decision.mode == .ask)
    #expect(decision.empty == .noSelection)
}

/// The trigger a target carries says nothing about how the popover was asked
/// for once it is promoted, so it must change no decision.
@Test func theTargetsTriggerChangesNothing() {
    let gesture = SelectionTarget(pid: 42, bundleID: "com.apple.textedit", appName: "TextEdit", trigger: .gesture)
    let explicit = gesture.promotedToExplicit()
    for source in InvocationSource.allCases {
        for text in ["", "brown fox"] {
            for editableFocus in [false, true] {
                let chosen = selection(text: text, editable: true)
                let fromGesture = ModeRouting.decide(source: source, target: gesture, selection: chosen,
                                                     editableFocus: editableFocus)
                let fromExplicit = ModeRouting.decide(source: source, target: explicit, selection: chosen,
                                                      editableFocus: editableFocus)
                #expect(fromGesture.mode == fromExplicit.mode)
                #expect(fromGesture.empty == fromExplicit.empty)
            }
        }
    }
}
