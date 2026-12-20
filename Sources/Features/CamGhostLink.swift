//
//  CamGhostLink.swift
//  GhostCam
//
//  Đọc trạng thái từ CamGhost.dylib qua dlsym (không cần bridging header):
//    CamGhostStatusText  -> "hooks=3 delegate=1 frames=123 mode=video src=source.mov err=ok"
//    CamGhostFrameCount  -> số frame giả đã chèn
//
//  hooks=0            -> dylib nạp nhưng chưa cài được hook
//  delegate=0         -> hook chưa bắt được delegate camera (app mở camera trước)
//  frames=0, delegate>0 -> bắt được delegate nhưng không tạo được frame (xem err=)
//

import Foundation
import Darwin

enum CamGhostLink {

    static func status() -> String? {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "CamGhostStatusText") else { return nil }
        typealias StatusFn = @convention(c) (UnsafeMutablePointer<CChar>?, Int32) -> Void
        let fn = unsafeBitCast(sym, to: StatusFn.self)
        var buffer = [CChar](repeating: 0, count: 512)
        buffer.withUnsafeMutableBufferPointer { ptr in
            fn(ptr.baseAddress, Int32(ptr.count))
        }
        let text = String(cString: buffer)
        return text.isEmpty ? nil : text
    }

    /// Kéo ảnh/video trong khung: gọi thẳng vào dylib -> đổi ngay frame kế tiếp.
    /// persist = true -> dylib ghi luôn OffsetX/OffsetY/Scale vào config.plist.
    @discardableResult
    static func setTransform(x: CGFloat, y: CGFloat, scale: CGFloat, persist: Bool) -> Bool {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "CamGhostSetTransform") else { return false }
        typealias Fn = @convention(c) (Double, Double, Double, Int32) -> Void
        unsafeBitCast(sym, to: Fn.self)(Double(x), Double(y), Double(scale), persist ? 1 : 0)
        return true
    }

    static func getTransform() -> (x: CGFloat, y: CGFloat, scale: CGFloat)? {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "CamGhostGetTransform") else { return nil }
        typealias Fn = @convention(c) (UnsafeMutablePointer<Double>?,
                                       UnsafeMutablePointer<Double>?,
                                       UnsafeMutablePointer<Double>?) -> Void
        var x = 0.0
        var y = 0.0
        var s = 1.0
        unsafeBitCast(sym, to: Fn.self)(&x, &y, &s)
        return (CGFloat(x), CGFloat(y), CGFloat(s))
    }

    static func frameCount() -> Int {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, "CamGhostFrameCount") else { return -1 }
        typealias CountFn = @convention(c) () -> Int32
        let fn = unsafeBitCast(sym, to: CountFn.self)
        return Int(fn())
    }
}
