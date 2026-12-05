//  AppsPane.swift — Settings › Apps: the apps Glint leaves alone (M6a lane H,
//  O7, D12).
//
//  Excluded apps only (O7): no per-app voice, paste method or spark — those
//  are v1.1, and excluding an app is the per-app control (D10). The pane's one
//  sentence says what an exclusion does; then the user's own exclusions, each
//  with `Remove`, and `Add app…`, which opens an add flow in the pane —
//  `Choose an app…` (the open panel, App's) or one of the apps open now; then
//  the built-ins, read-only, in `GuardRail`'s four groups, each opened with
//  `Show`. Every row is the app's name, or, where the app is not installed,
//  its bundle id as a readout. No icons (D12). Both lists draw their rows
//  with one view, `ExcludedAppRowView`, which shows `Remove` only where the
//  row is removable.
//
//  The rows and what an `Add` may do are `ExcludedAppsList`'s; this view only
//  draws `HousekeepingState` and reports through `HousekeepingActions`.

import SwiftUI

public struct AppsPane: View {
    private let state: HousekeepingState
    private let actions: any HousekeepingActions

    public init(state: HousekeepingState, actions: any HousekeepingActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            HousekeepingSentence(Copy.Housekeeping.appsSentence)
            ObsidianSection(title: Copy.Housekeeping.yourApps) {
                ObsidianPanel { userRows }
                if let message = state.appsMessage {
                    CompanionNoticeRow(glyph: "info.circle", sentence: message)
                        .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
                }
                if !state.isAddingApp {
                    Button(Copy.Housekeeping.addApp) { actions.beginAddingApp() }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                }
            }
            if state.isAddingApp {
                ObsidianSection(title: Copy.Housekeeping.addTitle) {
                    ObsidianPanel { addRows }
                    Button(Copy.Housekeeping.cancel) { actions.cancelAddingApp() }
                        .buttonStyle(ObsidianButtonStyle(.link, on: .base))
                }
            }
            ObsidianSection(title: Copy.Housekeeping.builtInTitle) {
                HousekeepingSentence(Copy.Housekeeping.builtInNote)
                ObsidianPanel { builtInRows }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The user's own

    @ViewBuilder
    private var userRows: some View {
        if state.userApps.isEmpty {
            ObsidianRow(title: Copy.Housekeeping.noUserApps)
        }
        ForEach(Array(state.userApps.enumerated()), id: \.element.id) { index, row in
            ExcludedAppRowView(row: row, separatorAbove: index > 0, actions: actions)
        }
    }

    // MARK: Adding

    @ViewBuilder
    private var addRows: some View {
        ObsidianRow(title: Copy.Housekeeping.anyApp, detail: Copy.Housekeeping.anyAppDetail) {
            Button(Copy.Housekeeping.chooseApp) { actions.chooseApp() }
                .buttonStyle(ObsidianButtonStyle(.secondary))
        }
        HousekeepingRow(separatorAbove: true) {
            HousekeepingReadout(Copy.Housekeeping.openNow, on: .panel)
        } accessory: {
            EmptyView()
        }
        if state.runningApps.isEmpty {
            ObsidianRow(title: Copy.Housekeeping.noOtherOpenApps, separatorAbove: true)
        }
        ForEach(state.runningApps) { row in
            HousekeepingRow(separatorAbove: true) {
                ExcludedAppTitle(row: row)
            } accessory: {
                Button(Copy.Housekeeping.add) { actions.addRunningApp(row.id) }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
                    .accessibilityLabel(Copy.Housekeeping.addLabel(row.title))
            }
        }
    }

    // MARK: The built-ins

    @ViewBuilder
    private var builtInRows: some View {
        ForEach(Array(state.builtInGroups.enumerated()), id: \.element.id) { index, group in
            let isOpen = state.openGroups.contains(group.kind)
            ObsidianRow(title: Copy.Housekeeping.groupTitle(group.kind),
                        detail: Copy.Housekeeping.groupCount(group.rows.count),
                        separatorAbove: index > 0)
            {
                Button(isOpen ? Copy.Housekeeping.hideApps : Copy.Housekeeping.showApps) {
                    if isOpen { state.openGroups.remove(group.kind) } else { state.openGroups.insert(group.kind) }
                }
                .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
                .accessibilityLabel(isOpen ? Copy.Housekeeping.hideAppsLabel(group.kind)
                    : Copy.Housekeeping.showAppsLabel(group.kind))
            }
            if isOpen {
                ForEach(group.rows) { row in
                    ExcludedAppRowView(row: row, separatorAbove: true, compact: true, actions: actions)
                }
            }
        }
    }
}

/// One excluded app, in the user's list or a built-in group: its title, and
/// `Remove` where — and only where — the row is removable. The list decides
/// that (`ExcludedAppsList`: the user's own rows are, a built-in never is), so
/// a built-in row is read-only on screen as well as in `remove(_:)` (D12).
struct ExcludedAppRowView: View {
    let row: ExcludedAppRow
    var separatorAbove = false
    var compact = false
    let actions: any HousekeepingActions

    var body: some View {
        HousekeepingRow(separatorAbove: separatorAbove, compact: compact) {
            ExcludedAppTitle(row: row)
        } accessory: {
            if row.removable {
                Button(Copy.Housekeeping.remove) { actions.removeExcludedApp(row.id) }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
                    .accessibilityLabel(Copy.Housekeeping.removeLabel(row.title))
            }
        }
    }
}

/// An excluded app's name, or its id as a readout where it is not installed.
struct ExcludedAppTitle: View {
    let row: ExcludedAppRow

    var body: some View {
        if let name = row.name {
            HousekeepingRowTitle(name)
        } else {
            HousekeepingReadout(row.id, on: .panel, monospaced: true)
        }
    }
}

// MARK: - Shared by the four panes

/// A panel row whose title is a view — a name, or a readout — laid out as
/// `ObsidianRow` lays its own out (`Tokens.Obsidian.Panel`). `compact` is a
/// built-in group's app: the row without its minimum height, indented under
/// the group.
struct HousekeepingRow<Title: View, Accessory: View>: View {
    private let separatorAbove: Bool
    private let compact: Bool
    private let title: Title
    private let accessory: Accessory

    init(separatorAbove: Bool = false, compact: Bool = false,
         @ViewBuilder title: () -> Title, @ViewBuilder accessory: () -> Accessory)
    {
        self.separatorAbove = separatorAbove
        self.compact = compact
        self.title = title()
        self.accessory = accessory()
    }

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            HStack(spacing: panel.accessoryGap) {
                title
                Spacer(minLength: 0)
                accessory
            }
            .padding(.leading, compact ? panel.padding * 2 : panel.padding)
            .padding(.trailing, panel.padding)
            .padding(.vertical, panel.verticalPadding)
            .frame(minHeight: compact ? nil : panel.rowMinHeight)
            .overlay(alignment: .top) {
                if separatorAbove {
                    Rectangle()
                        .fill(ObsidianSurface.separator(on: .panel, design: design).color)
                        .frame(height: ObsidianSurface.hairlineWidth(design))
                        .padding(.leading, panel.separatorInset)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

/// A row's title in `ObsidianRow`'s type and ink.
struct HousekeepingRowTitle: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            Text(text)
                .obsidianType(panel.titleSize, lineHeight: panel.titleLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A readout without a dot (D39): uppercase and tabular in the layer's quiet
/// ink, and monospaced where it is an identifier — a bundle id — rather than
/// words.
struct HousekeepingReadout: View {
    private let text: String
    private let layer: ObsidianLayer
    private let monospaced: Bool

    init(_ text: String, on layer: ObsidianLayer, monospaced: Bool = false) {
        self.text = text
        self.layer = layer
        self.monospaced = monospaced
    }

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Readout.self
            Text(text)
                .font(.system(size: tokens.size, weight: .medium, design: monospaced ? .monospaced : .default)
                    .monospacedDigit())
                .tracking(tokens.tracking)
                .textCase(.uppercase)
                .foregroundStyle(ObsidianSurface.ink(.readout, on: layer, design: design))
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel(text)
        }
    }
}

/// A sentence on the base, in the line-under-a-panel ink (D40), wrapping in
/// the column.
struct HousekeepingSentence: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.WarningLine.self
            Text(text)
                .obsidianType(tokens.size, lineHeight: tokens.lineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Tokens.Obsidian.Section.labelInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
