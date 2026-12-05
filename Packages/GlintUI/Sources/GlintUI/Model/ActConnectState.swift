//  ActConnectState.swift — what Settings › Actions draws of act mode (M8 lane
//  C): the flow that connects an action to a tool, and the note an act left
//  for the user to check. App's `ActWiring` is its only writer of what the
//  act session answers; the user's own edits to the draft go straight to the
//  flow (`ActConnectFlow.editDraft`), whose rules decide what they may be.

import Foundation
import GlintCore
import Observation

/// What the pane asks of App. Nothing here spends anything without the
/// user's own press: discovery when the flow opens, which is free; learning
/// only on `Learn its fields`, after the cost is on screen.
@MainActor
public protocol ActConnectActions: AnyObject {
    /// `Connect…`: the flow opens and discovery runs (free).
    func beginConnecting()
    /// A connector was chosen.
    func chooseConnector(_ connector: ActConnectFlow.Connector)
    /// A tool was chosen.
    func chooseTool(_ tool: ActConnectFlow.Tool, of connector: ActConnectFlow.Connector)
    /// `Learn its fields`: one small Claude turn.
    func learnFields()
    /// `Save action`: `ActFields.bind`, then `actions.json`.
    func saveBinding()
    /// `Cancel`, `Done`, or leaving the pane: the flow goes; a discovery or
    /// a learn still running is left to end on its own.
    func endConnecting()
    /// `Dismiss` on the note an act left.
    func dismissActNote()
}

@MainActor
@Observable
public final class ActConnectState {
    /// The flow, while it is open.
    public var flow: ActConnectFlow?
    /// What an act left for the user to check, until dismissed.
    public var note: ActAttention?
    public weak var actions: (any ActConnectActions)?

    public init() {}

    /// The note's sentence, as the pane says it.
    public var noteSentence: String? {
        note.map(Copy.ActConnect.note)
    }
}
