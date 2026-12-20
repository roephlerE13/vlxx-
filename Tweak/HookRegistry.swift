//
//  HookRegistry.swift
//  CamGhost
//
//  Swizzle thuần Objective-C runtime (không cần CydiaSubstrate / ElleKit)
//  -> chạy được cả khi chỉ inject dylib vào IPA đã ký lại (TrollStore/Sideloadly).
//

import Foundation
import ObjectiveC

public final class HookRegistry {

    public static let shared = HookRegistry()

    private let lock = NSRecursiveLock()
    private var originals: [String: IMP] = [:]

    private func key(_ owner: AnyClass, _ sel: Selector) -> String {
        "\(NSStringFromClass(owner))|\(NSStringFromSelector(sel))"
    }

    /// Tìm class thật sự khai báo method (đi ngược lên superclass)
    public static func owner(of cls: AnyClass, selector sel: Selector) -> AnyClass? {
        var current: AnyClass? = cls
        while let c = current {
            var count: UInt32 = 0
            if let methods = class_copyMethodList(c, &count) {
                defer { free(methods) }
                for i in 0..<Int(count) where method_getName(methods[i]) == sel {
                    return c
                }
            }
            current = class_getSuperclass(c)
        }
        return nil
    }

    @discardableResult
    public func hook(_ cls: AnyClass, selector sel: Selector, replacement: IMP) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let owner = HookRegistry.owner(of: cls, selector: sel) else { return false }
        let k = key(owner, sel)
        if originals[k] != nil { return false }              // đã hook rồi
        guard let method = class_getInstanceMethod(owner, sel) else { return false }
        originals[k] = method_getImplementation(method)
        method_setImplementation(method, replacement)
        return true
    }

    /// IMP gốc của object (dùng để gọi lại code cũ)
    public func originalIMP(for obj: AnyObject, selector sel: Selector) -> IMP? {
        guard let cls = object_getClass(obj) else { return nil }
        lock.lock(); defer { lock.unlock() }
        let owner = HookRegistry.owner(of: cls, selector: sel) ?? cls
        return originals[key(owner, sel)]
    }
}

/// Chuyển function pointer Swift -> IMP
@inline(__always)
public func asIMP<T>(_ f: T) -> IMP {
    unsafeBitCast(f, to: IMP.self)
}
