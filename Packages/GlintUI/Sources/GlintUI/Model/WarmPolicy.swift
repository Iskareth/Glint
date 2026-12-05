//  WarmPolicy.swift — who may start an engine's warm process (M6a, D24;
//  PLAN §4.3's "Keep engines warm").
//
//  On (the default), Glint warms the selected engine whenever it can: at
//  launch, on wake, when an engine is selected, after a sign-in, and when the
//  setting is turned on. Off, nothing warms ahead of the user — the first
//  spark or popover does, and pays the cold start once. A spark, a popover
//  and Try it's practice step always warm: they are the user reaching for an
//  answer (Try it is about to send its sample).

public enum WarmTrigger: Sendable, CaseIterable {
    case launch, wake, selected, signedIn, settingChanged, spark, popover, tryIt
}

public enum WarmPolicy {
    public static func shouldWarm(_ trigger: WarmTrigger, keepWarm: Bool) -> Bool {
        switch trigger {
        case .spark, .popover, .tryIt: true
        case .launch, .wake, .selected, .signedIn, .settingChanged: keepWarm
        }
    }
}
