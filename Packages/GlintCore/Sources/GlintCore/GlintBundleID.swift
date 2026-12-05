//  GlintBundleID.swift — Glint's own bundle ids, named once.
//
//  `practice` is the Try it helper (`Glint Practice.app`, D29): a separate
//  process, so the spark and the paste meet it exactly as they meet any other
//  app. It must therefore **never** be excluded — not by `GuardRail`'s
//  built-in list, not by a profile row, not by the user (Settings › Apps
//  refuses it) — or Try it would fail silently
//  (`AppOverridesTests.thePracticeHelperIsNeverExcludedByDefault` [Access]).

public enum GlintBundleID {
    public static let app = "com.iskareth.glint"
    public static let practice = "com.iskareth.glint.practice"
}
