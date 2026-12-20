//
//  CamGhostConfig.swift
//  CamGhost
//
//  Đọc cấu hình từ plist, tự nạp lại khi file thay đổi (không cần respring).
//  Thứ tự tìm file cấu hình:
//    1) /var/mobile/Media/CamGhost/config.plist      (máy jailbreak)
//    2) <App>/Documents/CamGhost/config.plist        (máy thường - inject dylib)
//    3) <App>/Library/Application Support/CamGhost/config.plist
//

import Foundation

public struct CamGhostConfig {

    public enum SourceMode: String {
        case video   // phát video lặp lại (dùng cho liveness / call)
        case image   // ảnh tĩnh
    }

    public var enabled: Bool = true
    public var mode: SourceMode = .video

    /// Tên file hoặc đường dẫn tuyệt đối
    public var videoFile: String = "source.mov"
    public var imageFile: String = "source.jpg"

    /// Lật ngang (camera trước thường bị ngược)
    public var mirror: Bool = false   // KYC: ảnh phải đúng chiều (bật true nếu muốn giống preview camera trước)

    /// Bơm frame vào AVCaptureVideoDataOutput (call video, WebRTC, Zalo/WA/TG/Messenger)
    public var applyToVideoOutput: Bool = true

    /// Thay ảnh trả về từ AVCapturePhotoOutput (chụp ảnh eKYC)
    public var applyToPhotoOutput: Bool = true

    /// Thay ảnh trả về từ UIImagePickerController (nhiều app eKYC dùng cái này)
    public var applyToImagePicker: Bool = true

    /// Cho LAContext.evaluatePolicy luôn trả về true (bỏ qua FaceID/TouchID bước xác thực)
    public var bypassBiometrics: Bool = false

    /// Rỗng = áp dụng cho mọi app. Có bundle id = chỉ áp dụng cho các app đó.
    public var bundleAllowList: [String] = []

    /// Vị trí + độ phóng của nguồn giả trong khung hình (dùng cho KYC)
    public var offsetX: Double = 0
    public var offsetY: Double = 0
    public var scale: Double = 1

    /// Hiện nút ✥ nổi trong app để kéo ảnh/video đi chỗ khác (bật/tắt được)
    public var showMovePad: Bool = true

    public init() {}

    // MARK: - Parse

    public static func parse(_ dict: [String: Any]) -> CamGhostConfig {
        var c = CamGhostConfig()
        if let v = dict["Enabled"] as? Bool { c.enabled = v }
        if let v = dict["Mode"] as? String, let m = SourceMode(rawValue: v.lowercased()) { c.mode = m }
        if let v = dict["VideoFile"] as? String { c.videoFile = v }
        if let v = dict["ImageFile"] as? String { c.imageFile = v }
        if let v = dict["Mirror"] as? Bool { c.mirror = v }
        if let v = dict["ApplyToVideoOutput"] as? Bool { c.applyToVideoOutput = v }
        if let v = dict["ApplyToPhotoOutput"] as? Bool { c.applyToPhotoOutput = v }
        if let v = dict["ApplyToImagePicker"] as? Bool { c.applyToImagePicker = v }
        if let v = dict["BypassBiometrics"] as? Bool { c.bypassBiometrics = v }
        if let v = dict["BundleAllowList"] as? [String] { c.bundleAllowList = v }
        if let v = dict["OffsetX"] as? NSNumber { c.offsetX = v.doubleValue }
        if let v = dict["OffsetY"] as? NSNumber { c.offsetY = v.doubleValue }
        if let v = dict["Scale"] as? NSNumber { c.scale = max(0.4, min(4.0, v.doubleValue)) }
        if let v = dict["ShowMovePad"] as? Bool { c.showMovePad = v }
        return c
    }

    /// Config này có được phép chạy trong app hiện tại không
    public func allowsCurrentBundle() -> Bool {
        guard !bundleAllowList.isEmpty else { return true }
        let bid = Bundle.main.bundleIdentifier ?? ""
        return bundleAllowList.contains(bid)
    }
}

// MARK: - Store

public final class ConfigStore {

    public static let shared = ConfigStore()

    private let lock = NSRecursiveLock()
    private var cached: CamGhostConfig?
    private var cachedStamp: String?
    private var lastCheck: Date = .distantPast
    private var watcher: DispatchSourceTimer?

    public var config: CamGhostConfig {
        lock.lock(); defer { lock.unlock() }
        refreshIfNeededLocked()
        return cached ?? CamGhostConfig()
    }

    public func invalidate() {
        lock.lock(); defer { lock.unlock() }
        cachedStamp = nil
        lastCheck = .distantPast
        refreshIfNeededLocked()
    }

    /// Kiểm tra lại file cấu hình tối đa 1 lần / 1.5 giây (gọi từ callback 30fps)
    private func refreshIfNeededLocked() {
        let now = Date()
        if cached != nil, now.timeIntervalSince(lastCheck) < 1.5 { return }
        lastCheck = now

        guard let url = ConfigStore.configURL() else {
            if cached == nil { cached = CamGhostConfig() }
            return
        }
        let stamp = ConfigStore.stamp(for: url)
        if stamp == cachedStamp, cached != nil { return }

        if let dict = NSDictionary(contentsOf: url) as? [String: Any] {
            cached = CamGhostConfig.parse(dict)
        } else if cached == nil {
            cached = CamGhostConfig()
        }
        cachedStamp = stamp
    }

    private static func stamp(for url: URL) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let m = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let s = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        return "\(m)-\(s)"
    }

    public static func configURL() -> URL? {
        for u in candidateConfigURLs() where FileManager.default.fileExists(atPath: u.path) {
            return u
        }
        return nil
    }

    /// Chỗ ghi config khi app chưa có file (inject vào app khác, lần đầu kéo ảnh)
    /// KHÔNG bao giờ ghi vào bundle: .app trên máy thường là read-only.
    public static func writableConfigURL() -> URL? {
        let media = URL(fileURLWithPath: "/var/mobile/Media/CamGhost", isDirectory: true)
        let fm = FileManager.default
        if fm.fileExists(atPath: media.path) {
            return media.appendingPathComponent("config.plist")
        }
        guard let doc = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = doc.appendingPathComponent("CamGhost", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.plist")
    }

    /// Lưu vị trí/độ phóng vào config.plist (giữ nguyên các key khác)
    public func saveTransform(_ t: GhostTransform) {
        saveValues(["OffsetX": Double(t.offsetX),
                    "OffsetY": Double(t.offsetY),
                    "Scale": Double(t.scale)])
    }

    /// Bật/tắt nút ✥ (ghi vào config.plist của app đang chạy)
    public func setShowMovePad(_ on: Bool) {
        saveValues(["ShowMovePad": on])
    }

    /// Ghi 1 hay nhiều key vào config, giữ nguyên các key còn lại.
    public func saveValues(_ values: [String: Any]) {
        guard let url = ConfigStore.writableConfigURL() else { return }
        var dict = (NSDictionary(contentsOf: url) as? [String: Any]) ?? [:]
        for (k, v) in values { dict[k] = v }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict,
                                                             format: .xml,
                                                             options: 0) else { return }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }

        lock.lock()
        // file vừa đổi -> lần đọc sau lấy đúng giá trị vừa ghi
        if let parsed = NSDictionary(contentsOf: url) as? [String: Any] {
            cached = CamGhostConfig.parse(parsed)
            cachedStamp = stamp(for: url)
        }
        lastCheck = Date()
        lock.unlock()
    }

    private static func candidateConfigURLs() -> [URL] {
        var urls: [URL] = []
        urls.append(URL(fileURLWithPath: "/var/mobile/Media/CamGhost/config.plist"))
        if let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            urls.append(doc.appendingPathComponent("CamGhost/config.plist"))
        }
        if let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            urls.append(sup.appendingPathComponent("CamGhost/config.plist"))
        }
        // config nhúng sẵn trong .app lúc inject (chỉ đọc) — đứng cuối để
        // config người dùng sửa trong Documents luôn thắng.
        urls.append(Bundle.main.bundleURL.appendingPathComponent("CamGhost/config.plist"))
        return urls
    }

    /// Mọi chỗ có thể chứa source.mov / source.jpg, theo thứ tự ưu tiên:
    ///   1) /var/mobile/Media/CamGhost   (máy jailbreak)
    ///   2) <App>/Documents/CamGhost     (app demo ghi vào đây; người dùng thay ảnh/video ở đây)
    ///   3) <App>/Library/Application Support/CamGhost
    ///   4) <App>/CamGhost               (nhúng sẵn trong bundle lúc inject IPA —
    ///                                    máy thường không có Filza vẫn dùng được)
    public static func assetDirectories() -> [URL] {
        var urls: [URL] = []
        urls.append(URL(fileURLWithPath: "/var/mobile/Media/CamGhost", isDirectory: true))
        if let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            urls.append(doc.appendingPathComponent("CamGhost", isDirectory: true))
        }
        if let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            urls.append(sup.appendingPathComponent("CamGhost", isDirectory: true))
        }
        urls.append(Bundle.main.bundleURL.appendingPathComponent("CamGhost", isDirectory: true))
        return urls
    }

    /// Thư mục chứa source.mov / source.jpg (cái đầu tiên tồn tại)
    public static func assetDirectory() -> URL? {
        return assetDirectories().first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Tìm file theo tên trong tất cả thư mục ứng viên.
    /// Quan trọng: không dừng ở thư mục đầu tiên tồn tại — bundle có sẵn source.mov
    /// nhưng người dùng vừa thay source.jpg trong Documents thì vẫn phải thấy file mới.
    public static func resolve(_ name: String) -> URL? {
        if name.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: name) ? URL(fileURLWithPath: name) : nil
        }
        for dir in assetDirectories() {
            let u = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }
}
