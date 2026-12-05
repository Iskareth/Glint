//  TrustPollPolicy.swift — how often Glint asks whether it has been granted
//  Accessibility (M6a, D19).
//
//  `AXIsProcessTrusted()` is the only way to learn of the grant: macOS posts
//  nothing. Asking is cheap but not free, and idle CPU is an acceptance item
//  (PLAN M6b), so the interval follows what the user is looking at — fast
//  while Permissions is on screen, where the grant is expected any second;
//  slower with the window open; slow in the background; never once trusted.
//  Activation asks as well, outside this policy (`AppDelegate.refreshTrust`).

public enum TrustPollPolicy {
    /// nil: no poll.
    public static func interval(trusted: Bool, permissionsOnScreen: Bool, windowOnScreen: Bool) -> Duration? {
        if trusted { return nil }
        if permissionsOnScreen { return .seconds(1) }
        if windowOnScreen { return .seconds(2) }
        return .seconds(10)
    }
}
