//  AccessKit.swift — one place that wires the real implementations together.
//
//  Every type in this module takes its dependencies explicitly, which is what
//  makes the tests headless. That leaves `Coordinator` [App] with a dozen
//  constructor arguments it has no opinion about, so the live assembly lives
//  here rather than being retyped there. It owns no policy: it chooses the
//  system implementations and nothing else.

import Foundation

public struct AccessKit: Sendable {
    public let ax: any AXClient
    public let workspace: any Workspace
    public let pasteboard: any Pasteboard
    /// One lock, shared by the reader and the inserter — that sharing is the
    /// whole point, so it is built here and never defaulted into either actor.
    public let clipboard: ClipboardLock
    public let poster: any EventPoster
    public let clock: any Clock
    public let screens: any ScreenGeometry
    public let secureInput: any SecureInputProbe
    /// The profile table as Settings leaves it (M6a): exclusions, where the
    /// spark shows and the preparation switch, applied narrow-only
    /// (`AppOverrides`). The reader and the inserter hold this same object.
    public let liveProfiles: LiveAppProfiles
    /// One snapshot of the table in force, for a caller that resolves one app
    /// now — `Coordinator` [App] deciding a spark, the capture path building
    /// its exclusions. A caller that needs the table twice takes this once.
    public var profiles: AppProfiles { liveProfiles.current }
    public let frontmost: FrontmostResolver
    public let guardRail: GuardRail
    public let reader: SelectionReader
    public let inserter: TextInserter
    /// The last 50 reads, in memory, for the Inspector (PLAN §4.8). Always
    /// present: it costs one array insert per read and it is the difference
    /// between "the spark didn't appear" being a report and being a finding.
    public let traces: TraceRing

    public init(
        profiles: AppProfiles = AppProfiles(),
        ax: any AXClient = SystemAXClient(),
        workspace: any Workspace = SystemWorkspace(),
        pasteboard: any Pasteboard = SystemPasteboard(),
        poster: any EventPoster = SystemEventPoster(),
        clock: any Clock = SystemClock(),
        screens: any ScreenGeometry = SystemScreenGeometry(),
        secureInput: any SecureInputProbe = SystemSecureInput(),
        readerConfiguration: SelectionReader.Configuration = .init(),
        inserterConfiguration: TextInserter.Configuration = .init(),
        traces: TraceRing = TraceRing()
    ) {
        self.ax = ax
        self.workspace = workspace
        self.pasteboard = pasteboard
        self.poster = poster
        self.clock = clock
        self.screens = screens
        self.secureInput = secureInput
        let liveProfiles = LiveAppProfiles(base: profiles)
        self.liveProfiles = liveProfiles
        let clipboard = ClipboardLock()
        self.clipboard = clipboard
        let frontmost = FrontmostResolver(ax: ax, workspace: workspace)
        let guardRail = GuardRail(probe: secureInput, ownPID: workspace.ownPID())
        self.traces = traces
        let reader = SelectionReader(ax: ax, liveProfiles: liveProfiles, guardRail: guardRail,
                                     pasteboard: pasteboard, clipboard: clipboard, poster: poster,
                                     clock: clock, screens: screens,
                                     configuration: readerConfiguration, inspection: traces)
        self.frontmost = frontmost
        self.guardRail = guardRail
        self.reader = reader
        inserter = TextInserter(ax: ax, reader: reader, liveProfiles: liveProfiles, guardRail: guardRail,
                                pasteboard: pasteboard, clipboard: clipboard, poster: poster,
                                clock: clock, frontmost: frontmost,
                                configuration: inserterConfiguration)
    }

    /// The Accessibility grant, which every part of this module needs.
    /// `AppDelegate` polls it on activation and keeps the spark off while it is
    /// false; this never prompts (ARCHITECTURE §5).
    public func isTrusted() -> Bool { ax.isTrusted() }

    /// Builds the observer. Kept separate from `init` because the observer is
    /// `@MainActor` and needs the callback that `Coordinator` installs.
    @MainActor
    public func makeObserver(
        configuration: SelectionObserver.Configuration = .init(),
        onActivity: @escaping @MainActor () -> Void = {},
        onDetected: @escaping @MainActor (SelectionTarget) -> Void
    ) -> SelectionObserver {
        // `ownPID` is the same value `GuardRail` gets in `init`: the observer
        // must not report Glint as the app the user selected in, and the guard
        // must not read Glint's own windows. One fact, two users.
        SelectionObserver(pointer: SystemPointerLocation(), frontmost: frontmost,
                          ownPID: guardRail.ownPID, clock: clock,
                          configuration: configuration, onActivity: onActivity,
                          onDetected: onDetected)
    }
}
