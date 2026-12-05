//  MemoryFootprint.swift — how much memory a warm engine process holds, read
//  live (Settings › AI's `Uses about {n} MB while warm`, M6a D24).
//
//  A reading, never an estimate: PLAN keeps the warm process's cost an open
//  measurement (ENGINES §3.8, U6), so the pane shows what the engine's own
//  processes hold right now — each pid's **physical footprint** (the
//  `ri_phys_footprint` of `proc_pid_rusage`, `RUSAGE_INFO_V2`), for each pid
//  the engine reports (`Engine.residentProcessIdentifiers`) — read when the
//  pane appears and never on a timer.
//
//  **The footprint, not the resident size** (M6a review, finding 12). The
//  footprint is what Activity Monitor's Memory column and `top`'s MEM show,
//  and what the owner compares the figure with (OWNER-CHECKS 170). The
//  resident size (`proc_pidinfo`'s `pti_resident_size`, which this read
//  before) differs from it both ways, measured on the dev Mac: a running
//  `claude` 567 MiB resident against a 419 MiB footprint (`top` 421M); an idle
//  Finder 19 MiB resident against a 95 MiB footprint (`top` 95M), its pages
//  compressed — and a warm engine sits idle between uses, when macOS
//  compresses. Clean file-backed pages (the binary, a mapped file) count in
//  the resident size and not in the footprint; compressed pages the other way
//  round.
//
//  Behind a protocol so a test can stand in for it (CLAUDE.md: every OS
//  boundary). `proc_pid_rusage` is public API (`libproc.h`) and needs no
//  entitlement for a process of the same user — these are Glint's own
//  children.

import Darwin

public protocol MemoryFootprintReader: Sendable {
    /// The physical footprint of `pid` in bytes — Activity Monitor's Memory
    /// column — or nil when there is no such process: it has exited and been
    /// reaped, or the pid was never valid.
    func footprintBytes(of pid: Int32) -> UInt64?
}

public struct SystemMemoryFootprint: MemoryFootprintReader {
    public init() {}

    public func footprintBytes(of pid: Int32) -> UInt64? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            // `rusage_info_t` is the C API's untyped pointer to the structure
            // the flavour names.
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { buffer in
                proc_pid_rusage(pid, RUSAGE_INFO_V2, buffer)
            }
        }
        // Anything but success is no answer: the process is gone, or not one
        // this user may read.
        guard result == 0 else { return nil }
        return info.ri_phys_footprint
    }
}
