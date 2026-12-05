//  SparkPlacement.swift — where the spark may appear (PLAN §3.7, D10).
//
//  Global in v1: one choice for every app, applied through `AppOverrides`
//  [Access], which can only **narrow** a profile's spark policy (THREAT-MODEL
//  T14). Per-app spark control is not in v1; excluding an app in Settings ›
//  Apps is the per-app control, and it is the stronger one — it also refuses
//  the shortcut's read.

public enum SparkPlacement: String, CaseIterable, Sendable {
    /// Read-only text and editable fields alike — the spark's default.
    case readAndEdit
    /// Editable fields only. A profile already narrower than this (editable
    /// only, or off) stays as it is.
    case editOnly
}
