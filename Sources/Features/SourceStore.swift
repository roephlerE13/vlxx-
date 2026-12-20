//
//  SourceStore.swift
//  GhostCam
//
//  Quản lý thư mục nguồn giả nằm trong container của app:
//      <App>/Documents/CamGhost/source.mov      (video lặp)
//      <App>/Documents/CamGhost/source.jpg      (ảnh tĩnh)
//      <App>/Documents/CamGhost/config.plist    (cấu hình CamGhost đọc lúc chạy)
//
//  CamGhost.dylib đọc đúng thư mục này (xem ConfigStore trong CamGhostConfig.swift),
//  nên app này vừa là công cụ nạp nguồn, vừa là chỗ test hook.
//

import Foundation
import Combine
import UIKit
import Darwin
import UniformTypeIdentifiers

final class SourceStore: ObservableObject {

    static let shared = SourceStore()

    @Published var videoExists: Bool = false
    @Published var imageExists: Bool = false
    @Published var dylibLoaded: Bool = false
    @Published var mode: String = "video"
    @Published var videoInfo: String = ""
    @Published var imageInfo: String = ""
    @Published var lastMessage: String = ""
    @Published var showMovePad: Bool = false
    @Published var offsetX: Double = 0
    @Published var offsetY: Double = 0
    @Published var scale: Double = 1

    let dir: URL
    let configURL: URL

    private init() {
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = doc.appendingPathComponent("CamGhost", isDirectory: true)
        configURL = dir.appendingPathComponent("config.plist")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        writeDefaultConfigIfNeeded()
        reload()
    }

    // MARK: - Trạng thái

    /// Kiểm tra dylib đã được nạp vào process chưa (ký hiệu C do CamGhost xuất ra)
    static func isDylibLoaded() -> Bool {
        guard let handle = dlopen(nil, RTLD_NOW) else { return false }
        return dlsym(handle, "CamGhostStart") != nil
    }

    func reload() {
        let fm = FileManager.default
        videoExists = fm.fileExists(atPath: videoURL.path)
        imageExists = fm.fileExists(atPath: imageURL.path)
        videoInfo = SourceStore.describe(videoURL)
        imageInfo = SourceStore.describe(imageURL)
        if let dict = NSDictionary(contentsOf: configURL) as? [String: Any] {
            if let m = dict["Mode"] as? String { mode = m }
            if let v = dict["ShowMovePad"] as? Bool { showMovePad = v }
            if let v = dict["OffsetX"] as? NSNumber { offsetX = v.doubleValue }
            if let v = dict["OffsetY"] as? NSNumber { offsetY = v.doubleValue }
            if let v = dict["Scale"] as? NSNumber { scale = v.doubleValue }
        }
        dylibLoaded = SourceStore.isDylibLoaded()
    }

    /// "17/12 12:03 · 240 KB" — để thấy rõ file vừa bị thay
    static func describe(_ url: URL) -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return "" }
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        let date = (attrs?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
        let df = DateFormatter()
        df.dateFormat = "dd/MM HH:mm"
        let kb = size >= 1024 * 1024
            ? String(format: "%.1f MB", Double(size) / 1048576.0)
            : String(format: "%d KB", max(1, size / 1024))
        return "\(df.string(from: date)) · \(kb)"
    }

    var videoURL: URL { dir.appendingPathComponent("source.mov") }
    var imageURL: URL { dir.appendingPathComponent("source.jpg") }

    // MARK: - Config

    private func writeDefaultConfigIfNeeded() {
        guard !FileManager.default.fileExists(atPath: configURL.path) else { return }
        let dict: [String: Any] = [
            "Enabled": true,
            "Mode": "video",
            "VideoFile": "source.mov",
            "ImageFile": "source.jpg",
            "Mirror": false,
            "ApplyToVideoOutput": true,
            "ApplyToPhotoOutput": true,
            "ApplyToImagePicker": true,
            "BypassBiometrics": false,
            "BundleAllowList": [String](),
            "OffsetX": 0.0,
            "OffsetY": 0.0,
            "Scale": 1.0,
            // App demo có giao diện kéo riêng ở tab Test hook -> mặc định tắt nút nổi.
            // Bật lên để test đúng nút ✥ sẽ xuất hiện trong app thật.
            "ShowMovePad": false
        ]
        write(dict)
    }

    /// Ghi config cho app demo. Máy jailbreak có /var/mobile/Media/CamGhost ->
    /// ghi thêm 1 bản ở đó, để app được inject (Zalo, app KYC...) đọc đúng
    /// cùng cài đặt (bật/tắt nút ✥, vị trí ảnh) mà không phải căn lại từ đầu.
    private func write(_ dict: [String: Any]) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict,
                                                             format: .xml,
                                                             options: 0) else { return }
        try? data.write(to: configURL)

        let fm = FileManager.default
        let media = URL(fileURLWithPath: "/var/mobile/Media/CamGhost", isDirectory: true)
        if fm.fileExists(atPath: media.path) {
            try? data.write(to: media.appendingPathComponent("config.plist"))
        }
    }

    func setMode(_ value: String) {
        var dict = (NSDictionary(contentsOf: configURL) as? [String: Any]) ?? [:]
        dict["Mode"] = value
        write(dict)
        mode = value
        lastMessage = "Mode = \(value)"
    }

    func setShowMovePad(_ value: Bool) {
        var dict = (NSDictionary(contentsOf: configURL) as? [String: Any]) ?? [:]
        dict["ShowMovePad"] = value
        write(dict)
        showMovePad = value
        lastMessage = value ? "Bật nút ✥ nổi" : "Tắt nút ✥ nổi"
    }

    /// Lưu vị trí/độ phóng (ô kéo ở tab Test hook dùng khi dylib không nạp được)
    func saveTransform(x: Double, y: Double, scale: Double) {
        var dict = (NSDictionary(contentsOf: configURL) as? [String: Any]) ?? [:]
        dict["OffsetX"] = x
        dict["OffsetY"] = y
        dict["Scale"] = scale
        write(dict)
        offsetX = x
        offsetY = y
        self.scale = scale
    }

    // MARK: - Nạp nguồn

    func saveVideo(from provider: NSItemProvider, done: @escaping (Bool) -> Void) {
        let typeID = UTType.movie.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else {
            lastMessage = "File này không phải video"
            done(false)
            return
        }
        let dest = videoURL
        provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
            guard let url = url else {
                DispatchQueue.main.async { done(false) }
                return
            }
            let fm = FileManager.default
            try? fm.removeItem(at: dest)
            var ok = (try? fm.copyItem(at: url, to: dest)) != nil
            if !ok, let data = try? Data(contentsOf: url) {
                ok = (try? data.write(to: dest)) != nil
            }
            DispatchQueue.main.async {
                self.reload()
                if ok { self.setMode("video") }
                self.lastMessage = ok ? "Đã lưu video → source.mov (Mode = video)" : "Lưu video thất bại"
                done(ok)
            }
        }
    }

    func saveImage(from provider: NSItemProvider, done: @escaping (Bool) -> Void) {
        let typeID = UTType.image.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else {
            lastMessage = "File này không phải ảnh"
            done(false)
            return
        }
        let dest = imageURL
        provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
            guard let data = data,
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.95) else {
                DispatchQueue.main.async { done(false) }
                return
            }
            let ok = (try? jpeg.write(to: dest)) != nil
            DispatchQueue.main.async {
                self.reload()
                if ok { self.setMode("image") }
                self.lastMessage = ok ? "Đã lưu ảnh → source.jpg (Mode = image)" : "Lưu ảnh thất bại"
                done(ok)
            }
        }
    }

    func clearVideo() {
        try? FileManager.default.removeItem(at: videoURL)
        reload()
        lastMessage = "Đã xoá source.mov"
    }

    func clearImage() {
        try? FileManager.default.removeItem(at: imageURL)
        reload()
        lastMessage = "Đã xoá source.jpg"
    }
}
