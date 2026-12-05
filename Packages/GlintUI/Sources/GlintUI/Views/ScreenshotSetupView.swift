//  ScreenshotSetupView.swift — the Screenshots setup window's content
//  (DESIGN decision 69, §9.5; M5 lane D).
//
//  The one place the Screen & System Audio Recording permission is asked for:
//  `Allow…` is the only caller of the system prompt, and nothing is asked at
//  launch (PLAN §3.11 c7). The window opens from the capture button when the
//  permission is missing, and from nowhere by itself (DESIGN §3).
//
//  The status line is read when the window becomes active — never polled —
//  and says what the system says. The system wants Glint relaunched after a
//  grant (PLAN §3.11), so `Restart Glint` is offered while it is not allowed.

import SwiftUI

/// What the setup window shows, and what its buttons do. App fills the
/// actions; the status is set from the permission's preflight.
@MainActor
@Observable
public final class ScreenshotSetupModel {
    /// The permission, as the system last answered.
    public var isAllowed: Bool
    public var allow: () -> Void
    public var openSettings: () -> Void
    public var restart: () -> Void

    public init(isAllowed: Bool = false, allow: @escaping () -> Void = {}, openSettings: @escaping () -> Void = {},
                restart: @escaping () -> Void = {})
    {
        self.isAllowed = isAllowed
        self.allow = allow
        self.openSettings = openSettings
        self.restart = restart
    }

    /// The status line.
    public var statusLine: String {
        isAllowed ? Copy.Capture.statusAllowed : Copy.Capture.statusNotAllowed
    }

    /// `Restart Glint` is offered while the permission is not in effect: a
    /// grant made in System Settings takes hold only after a relaunch.
    public var offersRestart: Bool { !isAllowed }
}

public struct ScreenshotSetupView: View {
    let model: ScreenshotSetupModel

    public init(model: ScreenshotSetupModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Copy.Capture.setupSentence)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.statusLine)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(Copy.Capture.allowButton) { model.allow() }
                    .keyboardShortcut(.defaultAction)
                Button(Copy.Capture.openSettingsButton) { model.openSettings() }
                Spacer(minLength: 0)
                if model.offersRestart {
                    Button(Copy.Capture.restartButton) { model.restart() }
                }
            }
        }
        .padding(20)
        .frame(width: 440, alignment: .leading)
    }
}
