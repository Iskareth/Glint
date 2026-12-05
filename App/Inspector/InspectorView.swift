//  InspectorView.swift — what the last reads did, on screen (PLAN §4.8).
//
//  ## Why this exists at all
//
//  Every substantive bug in M1 was found the same way: the owner ran
//  `log stream`, pasted the output, and the cause was in it. Three of them were
//  a **correct guard fed a lying input** — the insertion guard asking "is the
//  source app in front?" and being told "no, Glint is"; a read that succeeded
//  and was discarded; a popover reporting the height it had rather than the
//  height it wanted. None was visible by reading the code, and none would have
//  been guessed.
//
//  M2 is ten applications' worth of that, so the log-and-paste loop is the
//  thing to replace. This window shows a guard's **inputs**, not just its
//  verdict, which is exactly what was missing each time.
//
//  It shows structure only, because `ReadTrace` can hold nothing else
//  (Inspection.swift). That is deliberate and it is the reason Export is safe
//  to hand to anyone.

import GlintAccess
import SwiftUI

struct InspectorView: View {
    let traces: [ReadTrace]
    /// `actions.json`'s report (M5 lane A1), the coordinator's holder's.
    let actions: ActionsBoard
    var onClear: () -> Void = {}
    var onExport: () -> Void = {}

    @State private var selected: Int?

    var body: some View {
        VStack(spacing: 0) {
            VSplitView {
                list
                    .frame(minHeight: 140, idealHeight: 200)
                detail
                    .frame(minHeight: 180, maxHeight: .infinity)
            }
            // `actions.json`'s load report (M5 lane A1): paths and keys, never
            // a value, so it is as safe to export as the reads above.
            ActionsSection(board: actions)
        }
        .frame(minWidth: 560, minHeight: 420)
        .toolbar {
            ToolbarItemGroup {
                Button("Export…", action: onExport).disabled(traces.isEmpty)
                Button("Clear", action: onClear).disabled(traces.isEmpty)
            }
        }
    }

    private var current: ReadTrace? {
        guard let selected, selected < traces.count else { return traces.first }
        return traces[selected]
    }

    // MARK: The list

    private var list: some View {
        Group {
            if traces.isEmpty {
                emptyState
            } else {
                List(Array(traces.enumerated()), id: \.offset, selection: $selected) { index, trace in
                    row(trace).tag(index)
                }
                .listStyle(.inset)
            }
        }
    }

    /// Says what to do, not that there is nothing — the window is most often
    /// opened *before* the thing it is meant to explain.
    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("No reads yet").font(.headline)
            Text("Select some text in another app. Every read lands here, including the ones that "
                + "refuse — those are the ones that are silent on screen.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func row(_ trace: ReadTrace) -> some View {
        HStack(spacing: 8) {
            // Decorative: the headline beside it says what the glyph shows
            // (`refused — …`, `budget exceeded — …`), so VoiceOver reads the
            // words, not the symbol's name (DESIGN §10).
            Image(systemName: trace.glyph)
                .foregroundStyle(trace.isRefused ? Color(nsColor: .systemOrange) : .secondary)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(trace.appName).frame(width: 110, alignment: .leading).lineLimit(1)
            Text(trace.headline)
                .foregroundStyle(trace.isRefused ? .primary : .secondary)
                .lineLimit(1)
            Spacer()
            Text("\(trace.selectedLength) ch").foregroundStyle(.secondary).monospacedDigit()
            Text("\(trace.durationMilliseconds) ms")
                .foregroundStyle(trace.durationMilliseconds > 80 ? Color(nsColor: .systemOrange) : .secondary)
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)
        }
        .font(.callout)
    }

    // MARK: The detail

    @ViewBuilder
    private var detail: some View {
        if let trace = current {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("Target") {
                        field("App", "\(trace.appName) — \(trace.bundleID)")
                        field("pid", "\(trace.pid)")
                        field("Trigger", trace.trigger)
                        field("Clipboard strategies", trace.allowedExplicitStrategies ? "allowed" : "not allowed")
                    }
                    section("Profile") {
                        field("Family", trace.family)
                        field("Spark", trace.gestureOnlySpark ? "on the gesture, read on click" : "after the read")
                        field("AX prep", trace.prepared ?? "none")
                    }
                    section("Guards") {
                        // The field that matters most in this window: a refusal
                        // is silent on screen by design (PLAN §4.6 step 5), so
                        // this is the only place it is ever visible.
                        field("Refusal", trace.refusal ?? "none — the read proceeded")
                    }
                    section("Element") {
                        field("Focused element", trace.focusedElementFound ? "found" : "none")
                        field("Role", trace.role.isEmpty ? "(none)" : trace.role)
                        field("Subrole", trace.subrole.isEmpty ? "(none)" : trace.subrole)
                        field("Editable", trace.isEditable ? "yes" : "no")
                        field("Input method composing", trace.inputMethodComposing ? "yes — nothing read" : "no")
                    }
                    section("Read") {
                        field("Budget", trace.budgeted ? (trace.budgetExceeded ? "exceeded" : "met") : "none (explicit)")
                        field("Strategy", trace.strategyUsed ?? "none answered")
                        field("Selected", "\(trace.selectedLength) UTF-16 units")
                        field("Bounds", trace.boundsSource ?? "none")
                        // Why that source won. Without it a multi-line selection
                        // anchored at the pointer reads as a failure to get the
                        // bounds, when it is the M1 fix working (ReadTrace).
                        field("Anchor rule", trace.anchorRule ?? "—")
                        field("Strategies tried", trace.strategiesTried.isEmpty
                            ? "—" : trace.strategiesTried.joined(separator: " → "))
                        // DESIGN decision L9: a skip of menu-Copy and ⌘C is
                        // otherwise only a log line (M5 lane A2).
                        field("Trusted caret", trace.trustedCaretDescription)
                        field("Anchor", trace.anchorDescription)
                        field("Took", "\(trace.durationMilliseconds) ms")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Color.clear
        }
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
            rows()
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .trailing)
            Text(value).textSelection(.enabled)
        }
        .font(.callout)
    }
}

extension ReadTrace {
    var isRefused: Bool { refusal != nil }

    /// One phrase for the row: what happened, in the order it matters.
    var headline: String {
        if let refusal { return "refused — \(refusal)" }
        if budgetExceeded { return "budget exceeded — reads on click" }
        if let strategyUsed, selectedLength > 0 { return strategyUsed }
        if strategyUsed != nil { return "no text — no spark" }
        return "no strategy answered"
    }

    var glyph: String {
        if isRefused { return "hand.raised" }
        if budgetExceeded { return "clock" }
        return selectedLength > 0 ? "text.cursor" : "circle.dashed"
    }

    var trustedCaretDescription: String {
        switch trustedCaret {
        case true?: "nothing selected — menu-Copy and ⌘C skipped"
        case false?: "not trusted — the copies ran"
        case nil: "not asked"
        }
    }

    var anchorDescription: String {
        guard let anchor else { return "none" }
        return "\(Int(anchor.origin.x)), \(Int(anchor.origin.y))  \(Int(anchor.width))×\(Int(anchor.height))"
    }
}
