//  GlintPreferences.swift — the M6a settings, as one value (PLAN §3.7).
//
//  What `PreferenceStore` reads. Every field has a default, and the defaults
//  are today's behaviour. The double tap's is off since 2026-11-12, when
//  ⌃Space — a chord, so KeyboardShortcuts', not this value's — became the
//  way in (DESIGN decisions 251 and 252).
//
//  Not here: the selected engine, the models and the voice, which keep their
//  own readers (`EnginePreferences`, `VoicePreferences` [UI]); the spark's
//  pause, which `AppDelegate.setSparkPaused` [App] alone writes; the chords,
//  which KeyboardShortcuts stores; and launch at login, which is never stored
//  (`GlintPreferenceKey`).

public struct GlintPreferences: Sendable, Equatable {
    /// The double tap's modifier; nil is off (D16), the default since
    /// ⌃Space became the way in (DESIGN decision 251).
    public var doubleTap: DoubleTapModifier?
    public var sparkPlacement: SparkPlacement
    public var sparkTiming: SparkTiming
    public var keepEnginesWarm: Bool
    public var offerOtherEngine: Bool
    /// The user's own exclusions, lowercased, at most `maxExcludedApps`.
    public var excludedApps: Set<String>
    /// The Chromium and Electron preparation (D11).
    public var prepareApps: Bool
    public var onboarding: OnboardingRecord
    /// Settings › Appearance (M10a).
    public var glassClearness: GlassClearness
    public var textScale: TextScale

    /// A bound on a list a user builds one app at a time, so a damaged or
    /// hand-edited value cannot make every profile lookup carry thousands of
    /// ids. Settings › Apps refuses to add past it.
    public static let maxExcludedApps = 200

    public init(
        doubleTap: DoubleTapModifier?,
        sparkPlacement: SparkPlacement,
        sparkTiming: SparkTiming,
        keepEnginesWarm: Bool,
        offerOtherEngine: Bool,
        excludedApps: Set<String>,
        prepareApps: Bool,
        onboarding: OnboardingRecord,
        glassClearness: GlassClearness = .default,
        textScale: TextScale = .standard
    ) {
        self.doubleTap = doubleTap
        self.sparkPlacement = sparkPlacement
        self.sparkTiming = sparkTiming
        self.keepEnginesWarm = keepEnginesWarm
        self.offerOtherEngine = offerOtherEngine
        self.excludedApps = excludedApps
        self.prepareApps = prepareApps
        self.onboarding = onboarding
        self.glassClearness = glassClearness
        self.textScale = textScale
    }

    public static let defaults = GlintPreferences(
        doubleTap: nil,
        sparkPlacement: .readAndEdit,
        sparkTiming: .default,
        keepEnginesWarm: true,
        offerOtherEngine: true,
        excludedApps: [],
        prepareApps: true,
        onboarding: OnboardingRecord(),
        glassClearness: .default,
        textScale: .standard
    )
}
