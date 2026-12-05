//  InlineWriting.swift — `RunningProcess.enqueue` for the in-memory test
//  processes.
//
//  The protocol gives `enqueue` no default on purpose: every process the app
//  runs writes through `SerialLineWriter`, and a new conformer must say how
//  it writes rather than fall back to writing on its caller's actor. The
//  in-memory fakes here have nothing that can block, so they write inline —
//  `write`, then the outcome, before `enqueue` returns — which keeps their
//  answers in the order the existing tests read them. A test that needs the
//  real writer's timing asks a fake for it (`FakeClaudeProcess`'s
//  `ClaudeBehaviour.writesOffActor`).

import Foundation
@testable import GlintEngines

extension RunningProcess {
    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        do {
            try write(line)
            completion(.written)
        } catch {
            completion(.failed(error))
        }
    }
}
