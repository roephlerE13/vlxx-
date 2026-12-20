//
//  GhostTransform.swift
//  CamGhost
//
//  Vị trí + độ phóng của nguồn giả trong khung hình camera.
//  Dùng cho KYC: ảnh/video cần đặt đúng chỗ trong khung (không phải lúc nào
//  cũng muốn nó phủ kín giữa khung).
//
//  Quy ước (toạ độ MÀN HÌNH, cho dễ hiểu khi kéo bằng ngón tay):
//    offsetX =  0 -> giữa;  +1 -> dịch sang phải đúng 1 khung;  -1 -> sang trái
//    offsetY =  0 -> giữa;  +1 -> dịch xuống dưới 1 khung;      -1 -> lên trên
//    scale   =  1 -> vừa khung (aspect fill); >1 -> phóng to; <1 -> thu nhỏ
//
//  Giá trị được lưu vào config.plist (OffsetX / OffsetY / Scale) nên app nào
//  được inject cũng dùng đúng vị trí đã căn.
//

import Foundation
import CoreGraphics

public struct GhostTransform: Equatable {

    public var offsetX: CGFloat
    public var offsetY: CGFloat
    public var scale: CGFloat

    public static let identity = GhostTransform()
    public static let minScale: CGFloat = 0.4
    public static let maxScale: CGFloat = 4.0
    public static let maxOffset: CGFloat = 1.5

    public init(offsetX: CGFloat = 0, offsetY: CGFloat = 0, scale: CGFloat = 1) {
        self.offsetX = min(max(offsetX, -GhostTransform.maxOffset), GhostTransform.maxOffset)
        self.offsetY = min(max(offsetY, -GhostTransform.maxOffset), GhostTransform.maxOffset)
        self.scale = min(max(scale, GhostTransform.minScale), GhostTransform.maxScale)
    }

    /// Chuỗi so sánh: config đổi giá trị là biết ngay.
    public var stamp: String {
        String(format: "%.4f|%.4f|%.3f",
               Double(offsetX), Double(offsetY), Double(scale))
    }

    public var isIdentity: Bool {
        abs(offsetX) < 0.0005 && abs(offsetY) < 0.0005 && abs(scale - 1) < 0.0005
    }
}

// MARK: - Store (giá trị đang dùng thật, cập nhật tức thì khi kéo)

public final class GhostTransformStore {

    public static let shared = GhostTransformStore()

    private let lock = NSLock()
    private var current = GhostTransform.identity
    private var loaded = false
    /// Stamp của config đọc được LẦN TRƯỚC (không phải giá trị vừa kéo tay).
    /// Bug bản trước: so stamp cấu hình với giá trị vừa kéo -> mỗi frame lại
    /// tưởng "config vừa đổi" và kéo ảnh giật về chỗ cũ cho tới lúc thả tay.
    private var lastConfigStamp: String?

    private init() {}

    /// Gọi mỗi frame (30fps) -> phải rẻ. Chỉ đọc config + so stamp.
    public func transform() -> GhostTransform {
        let c = ConfigStore.shared.config
        let fromConfig = GhostTransform(offsetX: CGFloat(c.offsetX),
                                        offsetY: CGFloat(c.offsetY),
                                        scale: CGFloat(c.scale))

        lock.lock(); defer { lock.unlock() }
        if !loaded {
            loaded = true
            current = fromConfig
            lastConfigStamp = fromConfig.stamp
            return current
        }
        // Chỉ nhận giá trị mới khi CONFIG đổi (người dùng sửa file / app khác ghi),
        // không phải khi vừa kéo tay bằng nút ✥.
        if lastConfigStamp != fromConfig.stamp {
            current = fromConfig
            lastConfigStamp = fromConfig.stamp
        }
        return current
    }

    /// persist = true -> ghi luôn vào config.plist (gọi lúc thả tay)
    public func set(_ t: GhostTransform, persist: Bool) {
        lock.lock()
        current = t
        lock.unlock()
        if persist {
            ConfigStore.shared.saveTransform(t)
            lock.lock()
            lastConfigStamp = t.stamp   // config vừa ghi = giá trị này, không giật lại
            lock.unlock()
        }
    }

    public func reset(persist: Bool = true) {
        set(.identity, persist: persist)
    }
}

// MARK: - C API cho app host (demo) điều khiển bằng dlsym

@_cdecl("CamGhostSetTransform")
public func CamGhostSetTransform(_ x: Double, _ y: Double, _ scale: Double, _ persist: Int32) {
    GhostTransformStore.shared.set(GhostTransform(offsetX: CGFloat(x),
                                                  offsetY: CGFloat(y),
                                                  scale: CGFloat(scale)),
                                   persist: persist != 0)
}

@_cdecl("CamGhostGetTransform")
public func CamGhostGetTransform(_ x: UnsafeMutablePointer<Double>?,
                                 _ y: UnsafeMutablePointer<Double>?,
                                 _ scale: UnsafeMutablePointer<Double>?) {
    let t = GhostTransformStore.shared.transform()
    x?.pointee = Double(t.offsetX)
    y?.pointee = Double(t.offsetY)
    scale?.pointee = Double(t.scale)
}

@_cdecl("CamGhostResetTransform")
public func CamGhostResetTransform() {
    GhostTransformStore.shared.reset(persist: true)
}
