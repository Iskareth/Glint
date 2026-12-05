//  SystemAXClient.swift — the real Accessibility API behind the seam.
//
//  Thin by contract (CLAUDE.md): it translates `AXUIElement` calls into
//  `AXValueBox` and `AXFault` and decides nothing. Ported from the proven paths
//  in `Tools/spike-ax.swift`, including the two details that are easy to get
//  wrong and impossible to notice:
//
//  * a conditional cast to a CoreFoundation type **always succeeds** in Swift,
//    so every value is type-checked with `CFGetTypeID` before it is
//    reinterpreted (`unsafeDowncast`), and arrays are checked element by
//    element rather than bulk-cast;
//  * the messaging timeout is set **per element**, never on the system-wide
//    element, which would change the default for the whole session.

import ApplicationServices
import CoreGraphics
import Foundation

public struct SystemAXClient: AXClient {
    public init() {}

    public func isTrusted() -> Bool { AXIsProcessTrusted() }

    public func application(pid: pid_t) -> AXHandle {
        AXHandle(token: AXUIElementCreateApplication(pid))
    }

    public func systemWide() -> AXHandle {
        AXHandle(token: AXUIElementCreateSystemWide())
    }

    public func pid(of handle: AXHandle) -> pid_t? {
        guard let element = Self.element(handle) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    public func attribute(_ name: String, of handle: AXHandle) throws -> AXValueBox? {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &raw)
        guard error == .success else { throw Self.fault(error) }
        return Self.box(raw)
    }

    public func setAttribute(_ name: String, of handle: AXHandle, to value: AXValueBox) throws {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        guard let raw = Self.unbox(value) else { throw AXFault.notPermitted }
        let error = AXUIElementSetAttributeValue(element, name as CFString, raw)
        guard error == .success else { throw Self.fault(error) }
    }

    public func isSettable(_ name: String, of handle: AXHandle) -> Bool {
        guard let element = Self.element(handle) else { return false }
        var settable: DarwinBoolean = false
        let error = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return error == .success && settable.boolValue
    }

    public func parameterized(_ name: String, of handle: AXHandle, with parameter: AXValueBox) throws -> AXValueBox? {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        guard let raw = Self.unbox(parameter) else { throw AXFault.notPermitted }
        var result: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(element, name as CFString, raw, &result)
        guard error == .success else { throw Self.fault(error) }
        return Self.box(result)
    }

    public func press(_ handle: AXHandle) throws {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        let error = AXUIElementPerformAction(element, kAXPressAction as CFString)
        guard error == .success else { throw Self.fault(error) }
    }

    public func setMessagingTimeout(_ seconds: Double, on handle: AXHandle) {
        guard let element = Self.element(handle) else { return }
        _ = AXUIElementSetMessagingTimeout(element, Float(seconds))
    }

    // MARK: - Translation

    /// A conditional cast of a `CFTypeRef` to `AXUIElement` succeeds whatever
    /// the value actually is, so the type id is checked first.
    static func element(_ handle: AXHandle) -> AXUIElement? {
        let raw = handle.token
        guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(raw, to: AXUIElement.self)
    }

    static func box(_ raw: CFTypeRef?) -> AXValueBox? {
        guard let raw else { return nil }
        let typeID = CFGetTypeID(raw)
        switch typeID {
        case AXUIElementGetTypeID():
            return .element(AXHandle(token: raw))
        case CFStringGetTypeID():
            return .string(unsafeDowncast(raw, to: NSString.self) as String)
        case CFBooleanGetTypeID():
            return .bool(CFBooleanGetValue(unsafeDowncast(raw, to: CFBoolean.self)))
        case CFNumberGetTypeID():
            return .int(unsafeDowncast(raw, to: NSNumber.self).intValue)
        case CFArrayGetTypeID():
            let array = unsafeDowncast(raw, to: NSArray.self)
            var handles: [AXHandle] = []
            handles.reserveCapacity(array.count)
            for entry in array {
                let object = entry as AnyObject
                guard CFGetTypeID(object) == AXUIElementGetTypeID() else { continue }
                handles.append(AXHandle(token: object))
            }
            return .elements(handles)
        case AXValueGetTypeID():
            return axValue(unsafeDowncast(raw, to: AXValue.self))
        default:
            // A text-marker range and anything else we hand straight back.
            return .opaque(AXHandle(token: raw))
        }
    }

    private static func axValue(_ value: AXValue) -> AXValueBox? {
        switch AXValueGetType(value) {
        case .cgPoint:
            var point = CGPoint.zero
            guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
            return .point(point)
        case .cgSize:
            var size = CGSize.zero
            guard AXValueGetValue(value, .cgSize, &size) else { return nil }
            return .size(size)
        case .cgRect:
            var rect = CGRect.zero
            guard AXValueGetValue(value, .cgRect, &rect) else { return nil }
            return .rect(rect)
        case .cfRange:
            var range = CFRange(location: 0, length: 0)
            guard AXValueGetValue(value, .cfRange, &range) else { return nil }
            return .range(NSRange(location: range.location, length: range.length))
        default:
            return .opaque(AXHandle(token: value))
        }
    }

    static func unbox(_ value: AXValueBox) -> CFTypeRef? {
        switch value {
        case let .string(text):
            return text as CFString
        case let .bool(flag):
            return flag ? kCFBooleanTrue : kCFBooleanFalse
        case let .int(number):
            return number as CFNumber
        case let .range(range):
            var cfRange = CFRange(location: range.location, length: range.length)
            return AXValueCreate(.cfRange, &cfRange)
        case let .rect(rect):
            var value = rect
            return AXValueCreate(.cgRect, &value)
        case let .point(point):
            var value = point
            return AXValueCreate(.cgPoint, &value)
        case let .size(size):
            var value = size
            return AXValueCreate(.cgSize, &value)
        case let .element(handle), let .opaque(handle):
            return handle.token
        case .elements:
            // Nothing this module writes takes an array.
            return nil
        }
    }

    static func fault(_ error: AXError) -> AXFault {
        switch error {
        case .attributeUnsupported, .parameterizedAttributeUnsupported, .actionUnsupported:
            .unsupported
        case .noValue:
            .noValue
        case .invalidUIElement, .invalidUIElementObserver:
            .invalidElement
        case .cannotComplete:
            .cannotComplete
        case .apiDisabled, .notImplemented, .illegalArgument, .failure:
            .notPermitted
        default:
            .other(error.rawValue)
        }
    }
}
