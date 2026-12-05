//  MemoryFootprintTests.swift — the live memory reading behind Settings ›
//  AI's `Uses about {n} MB while warm` (D24): a real number for a live
//  process — its physical footprint, as Activity Monitor shows it (review
//  finding 12) — and nothing at all for one that is not there.

import Darwin
import Foundation
import Testing
@testable import GlintEngines

@Test func theOwnProcessHasAFootprint() throws {
    let bytes = try #require(SystemMemoryFootprint().footprintBytes(of: getpid()))
    #expect(bytes > 0)
    // A test runner is megabytes, not bytes: a reading in the wrong unit
    // would be off by orders of magnitude.
    #expect(bytes > 1_000_000)
}

private let mebibyte: Int64 = 1_048_576

/// This task's physical footprint as the kernel keeps it — `task_info`'s
/// `phys_footprint`, the figure Activity Monitor's Memory column and `top`'s
/// MEM show — read the other way round, for the test to compare with.
private func ownFootprint() -> Int64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    #expect(result == KERN_SUCCESS)
    return Int64(info.phys_footprint)
}

/// A file of `megabytes` written a mebibyte at a time, mapped read-only and
/// read page by page: resident pages that are clean and file-backed, which
/// the resident size counts and the footprint does not.
private final class MappedFile {
    private let path: String
    private let base: UnsafeMutableRawPointer
    private let size: Int
    private(set) var touched = 0

    init(megabytes: Int) throws {
        path = NSTemporaryDirectory() + "glint-footprint-\(getpid())-\(UUID().uuidString).bin"
        size = megabytes * Int(mebibyte)
        let chunk = Data(repeating: 0x5A, count: Int(mebibyte))
        FileManager.default.createFile(atPath: path, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        for _ in 0 ..< megabytes { try handle.write(contentsOf: chunk) }
        try handle.close()
        let descriptor = open(path, O_RDONLY)
        defer { close(descriptor) }
        let mapped = mmap(nil, size, PROT_READ, MAP_PRIVATE, descriptor, 0)
        guard let mapped, mapped != MAP_FAILED else { throw CocoaError(.fileReadUnknown) }
        base = mapped
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        for offset in stride(from: 0, to: size, by: Int(getpagesize())) { touched &+= Int(bytes[offset]) }
    }

    deinit {
        munmap(base, size)
        unlink(path)
    }
}

/// Review finding 12: the figure is the **physical footprint** — what
/// Activity Monitor's Memory column and `top`'s MEM show, and what the owner
/// compares it with (OWNER-CHECKS 170) — not the resident size. They differ
/// both ways: a running `claude` measured 567 MiB resident against a 419 MiB
/// footprint, and an idle Finder 19 MiB against 95 MiB, its pages
/// compressed. Here, a mapped file's clean pages make the resident size grow
/// by the whole file while the footprint stays where it was.
///
/// Each reading is paired with this task's own footprint read straight
/// after it, so what the suite's other tests allocate meanwhile — they run
/// in parallel in this process — moves both alike and cancels out: the
/// reading's growth across the mapping must be the footprint's growth.
@Test func theReadingIsThePhysicalFootprintActivityMonitorShows() throws {
    let reader = SystemMemoryFootprint()
    let before = Int64(try #require(reader.footprintBytes(of: getpid())))
    let ownBefore = ownFootprint()
    let file = try MappedFile(megabytes: 128)
    let after = Int64(try #require(reader.footprintBytes(of: getpid())))
    let ownAfter = ownFootprint()
    #expect(file.touched >= 0)
    let grown = after - before
    let footprintGrown = ownAfter - ownBefore
    #expect(abs(grown - footprintGrown) < 24 * mebibyte, """
    the reading grew by \(grown / mebibyte) MiB across 128 MiB of a mapped file's clean pages, this task's \
    footprint by \(footprintGrown / mebibyte) MiB — the resident size, not the footprint
    """)
    #expect(abs(after - ownAfter) < 16 * mebibyte,
            "the reading is \(after / mebibyte) MiB, this task's footprint \(ownAfter / mebibyte) MiB")
}

@Test func noPidHasNoReading() {
    let reader = SystemMemoryFootprint()
    #expect(reader.footprintBytes(of: 0) == nil)
    #expect(reader.footprintBytes(of: -1) == nil)
    #expect(reader.footprintBytes(of: .min) == nil)
}

@Test func aReapedChildHasNoReading() throws {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try child.run()
    child.waitUntilExit()
    let pid = child.processIdentifier
    // Reaped by `waitUntilExit`: the pid names no process now (unless the
    // system has already handed it out again, which a fresh pid makes
    // vanishingly unlikely).
    #expect(kill(pid, 0) == -1 && errno == ESRCH, "the child was not reaped")
    #expect(SystemMemoryFootprint().footprintBytes(of: pid) == nil)
}
