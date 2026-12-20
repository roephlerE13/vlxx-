//
//  Diagnostics.swift
//  CamGhost
//
//  Đếm + báo trạng thái ra ngoài để app demo hiển thị được:
//    - đã cài mấy hook
//    - đã hook được delegate nào chưa (0 = hook chưa bắt được ai -> frame thật)
//    - đã thay được bao nhiêu frame
//    - lý do gần nhất khiến không thay được frame
//
//  App demo đọc qua dlsym: CamGhostStatusText / CamGhostFrameCount.
//

import Foundation

public final class CamGhostDiag {

    public static let shared = CamGhostDiag()

    private let lock = NSLock()
    private var hooks: [String] = []
    private var delegateHooks = 0
    private var frames = 0
    private var error = "ok"

    public func hookInstalled(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        if !hooks.contains(name) { hooks.append(name) }
    }

    public func delegateHooked() {
        lock.lock(); delegateHooks += 1; lock.unlock()
    }

    public func frameReplaced() {
        lock.lock(); frames += 1; lock.unlock()
    }

    public func fail(_ reason: String) {
        lock.lock(); error = reason; lock.unlock()
    }

    public func ok() {
        lock.lock(); error = "ok"; lock.unlock()
    }

    public var frameCount: Int {
        lock.lock(); defer { lock.unlock() }
        return frames
    }

    public func snapshot() -> String {
        lock.lock(); defer { lock.unlock() }
        let c = ConfigStore.shared.config
        let src: String
        switch c.mode {
        case .video:
            src = ConfigStore.resolve(c.videoFile)?.lastPathComponent ?? "nil"
        case .image:
            src = ConfigStore.resolve(c.imageFile)?.lastPathComponent ?? "nil"
        }
        let t = GhostTransformStore.shared.transform()
        let pos = String(format: "%.2f,%.2f x%.2f", Double(t.offsetX), Double(t.offsetY), Double(t.scale))
        return "hooks=\(hooks.count) delegate=\(delegateHooks) frames=\(frames) mode=\(c.mode.rawValue) src=\(src) pos=\(pos) err=\(error)"
    }
}

// MARK: - C API cho app host đọc bằng dlsym

@_cdecl("CamGhostFrameCount")
public func CamGhostFrameCount() -> Int32 {
    return Int32(CamGhostDiag.shared.frameCount)
}

@_cdecl("CamGhostStatusText")
public func CamGhostStatusText(_ out: UnsafeMutablePointer<CChar>?, _ cap: Int32) {
    guard let out = out, cap > 1 else { return }
    let text = CamGhostDiag.shared.snapshot()
    let bytes = Array(text.utf8.prefix(Int(cap) - 1))
    for (i, b) in bytes.enumerated() { out[i] = CChar(bitPattern: b) }
    out[bytes.count] = 0
}
