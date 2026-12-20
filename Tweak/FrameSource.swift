//
//  FrameSource.swift
//  CamGhost
//
//  Nguồn frame giả: video (lặp vô hạn) hoặc ảnh tĩnh.
//  Trả về CIImage, render thẳng vào CVPixelBuffer của app -> 0 copy qua CPU.
//
//  QUAN TRỌNG (bug bản trước): cache chỉ so sánh ĐƯỜNG DẪN. Người dùng thay
//  source.jpg bằng ảnh khác (cùng tên, cùng chỗ) -> cache vẫn trả ảnh CŨ, nên
//  "vừa thay ảnh mà không ra ảnh mới". Giờ cache so theo mtime + size.
//

import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import UIKit

public final class FrameSource {

    public static let shared = FrameSource()

    private let lock = NSRecursiveLock()
    private let ciContext = CIContext(options: [CIContextOption.cacheIntermediates: false])

    private var reader: AVAssetReader?
    private var readerOutput: AVAssetReaderTrackOutput?
    private var loadedVideoKey: String?

    private var staticImage: CIImage?
    private var loadedImageKey: String?
    private var lastStartAttempt: Date = .distantPast

    private init() {}

    // MARK: - Public

    /// Render 1 frame giả vào buffer. Trả về false = không có nguồn -> app dùng camera thật.
    @discardableResult
    public func fill(buffer: CVPixelBuffer, size: CGSize, mirror: Bool, config: CamGhostConfig) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        lock.lock(); defer { lock.unlock() }

        guard let image = nextImageLocked(config: config) else { return false }

        let t = GhostTransformStore.shared.transform()
        let composed = FrameSource.compose(image, into: size, mirror: mirror, transform: t)

        let isYUV = !FrameSource.isBGRA(CVPixelBufferGetPixelFormatType(buffer))
        ciContext.render(composed,
                         to: buffer,
                         bounds: CGRect(origin: .zero, size: size),
                         colorSpace: isYUV ? nil : CGColorSpaceCreateDeviceRGB())
        return true
    }

    /// Ảnh UIImage (cho photo output / image picker)
    /// Ảnh tĩnh KHÔNG lật ngang: ảnh chụp eKYC mà lật là chữ/giấy tờ bị ngược.
    public func currentUIImage(config: CamGhostConfig) -> UIImage? {
        lock.lock(); defer { lock.unlock() }
        guard let img = nextImageLocked(config: config) else { return nil }

        let t = GhostTransformStore.shared.transform()
        let size = FrameSource.renderSize(for: img)
        let composed = FrameSource.compose(img, into: size, mirror: false, transform: t)
        guard let cg = ciContext.createCGImage(composed, from: CGRect(origin: .zero, size: size)) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    /// Kích thước canvas cho ảnh tĩnh: giữ tỉ lệ gốc, chặn cạnh dài 1600px.
    private static func renderSize(for image: CIImage) -> CGSize {
        let e = image.extent
        guard e.width > 0, e.height > 0 else { return CGSize(width: 1080, height: 1440) }
        let maxSide: CGFloat = 1600
        let k = min(1, maxSide / max(e.width, e.height))
        return CGSize(width: max(1, (e.width * k).rounded()),
                      height: max(1, (e.height * k).rounded()))
    }

    // MARK: - Nguồn

    private func nextImageLocked(config: CamGhostConfig) -> CIImage? {
        switch config.mode {
        case .image:
            if let img = loadStaticImage(config: config) { return img }
            // ảnh thiếu/hỏng -> thử video
            if let img = nextVideoImage(config: config) { return img }
            CamGhostDiag.shared.fail("no-image")
            return nil
        case .video:
            if let img = nextVideoImage(config: config) { return img }
            // video lỗi -> fallback ảnh nếu có
            if let img = loadStaticImage(config: config) { return img }
            CamGhostDiag.shared.fail("no-video-no-image")
            return nil
        }
    }

    private func loadStaticImage(config: CamGhostConfig) -> CIImage? {
        guard let url = ConfigStore.resolve(config.imageFile) else { return nil }
        let key = url.path + "|" + FrameSource.stamp(url)
        if loadedImageKey == key, let img = staticImage { return img }

        // file mới (hoặc bị thay) -> nạp lại, bỏ ảnh cache
        staticImage = nil
        loadedImageKey = nil
        var candidate = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
        if candidate == nil { candidate = CIImage(contentsOf: url) }
        guard let img = candidate else {
            CamGhostDiag.shared.fail("image-decode-fail")
            return nil
        }
        loadedImageKey = key
        staticImage = img
        return img
    }

    private func nextVideoImage(config: CamGhostConfig) -> CIImage? {
        guard let url = ConfigStore.resolve(config.videoFile) else { return nil }
        let key = url.path + "|" + FrameSource.stamp(url)

        if loadedVideoKey != key {
            loadedVideoKey = key
            reader?.cancelReading()
            reader = nil
            readerOutput = nil
            startReader(url: url, force: true)
        } else if reader?.status != .reading {
            startReader(url: url)
        }
        guard let out = readerOutput else { return nil }

        if let sbuf = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sbuf) {
            return CIImage(cvPixelBuffer: pb)
        }
        // hết video -> quay vòng ngay từ frame đầu (force: bỏ qua rate-limit,
        // không thì mỗi vòng lặp tụt 1 frame về camera thật)
        startReader(url: url, force: true)
        if let sbuf = readerOutput?.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sbuf) {
            return CIImage(cvPixelBuffer: pb)
        }
        return nil
    }

    private func startReader(url: URL, force: Bool = false) {
        // video hỏng/không đọc được -> chỉ thử lại 1 lần/giây, không spam 30fps
        let now = Date()
        if !force, now.timeIntervalSince(lastStartAttempt) <= 1.0 { return }
        lastStartAttempt = now

        reader?.cancelReading()
        reader = nil
        readerOutput = nil

        // Cùng MỘT asset cho cả track và reader — nếu tạo 2 AVURLAsset riêng
        // thì track không thuộc asset của reader, r.add(out) sẽ fail/crash
        // => video không bao giờ đọc được, app rơi về camera thật.
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else {
            CamGhostDiag.shared.fail("video-no-track")
            return
        }
        guard let r = try? AVAssetReader(asset: asset) else {
            CamGhostDiag.shared.fail("video-reader-fail")
            return
        }
        let settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        out.alwaysCopiesSampleData = false
        guard r.canAdd(out) else {
            CamGhostDiag.shared.fail("video-cannot-add-output")
            return
        }
        r.add(out)
        guard r.startReading() else {
            CamGhostDiag.shared.fail("video-start-reading-fail")
            return
        }

        reader = r
        readerOutput = out
    }

    // MARK: - Helper

    private static func isBGRA(subtype: OSType) -> Bool {
        return subtype == OSType(kCVPixelFormatType_32BGRA)
    }

    /// Dấu vân tay file: đổi nội dung/đổi ảnh là stamp đổi -> cache tự nạp lại.
    private static func stamp(_ url: URL) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let m = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let s = (attrs?[.size] as? NSNumber)?.intValue ?? -1
        return "\(m)-\(s)"
    }

    /// Scale + crop giữa (aspect fill)
    private static func aspectFill(_ image: CIImage, into size: CGSize) -> CIImage {
        let e = image.extent
        guard e.width > 0, e.height > 0 else { return image }
        let scale = max(size.width / e.width, size.height / e.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let se = scaled.extent
        let dx = (size.width - se.width) / 2 - se.origin.x
        let dy = (size.height - se.height) / 2 - se.origin.y
        return scaled
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// Kéo giãn kín khung (không crop) — dùng làm NỀN cho phần ảnh bị kéo ra ngoài.
    private static func fullFill(_ image: CIImage, into size: CGSize) -> CIImage {
        let e = image.extent
        guard e.width > 0, e.height > 0 else { return image }
        let sx = size.width / e.width
        let sy = size.height / e.height
        return image
            .transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// Dựng khung hình cuối: aspect fill -> phóng -> lật (nếu cần) -> dịch.
    /// Nền = chính ảnh đó kéo giãn kín khung, nên kéo ảnh đi chỗ khác vẫn
    /// không lộ viền đen (trước đây nền đen -> khung KYC trông giả).
    static func compose(_ image: CIImage,
                        into size: CGSize,
                        mirror: Bool,
                        transform: GhostTransform) -> CIImage {
        let rect = CGRect(origin: .zero, size: size)
        var out = aspectFill(image, into: size)

        if abs(transform.scale - 1) > 0.001 {
            let cx = size.width / 2
            let cy = size.height / 2
            out = out
                .transformed(by: CGAffineTransform(translationX: cx, y: cy))
                .transformed(by: CGAffineTransform(scaleX: transform.scale, y: transform.scale))
                .transformed(by: CGAffineTransform(translationX: -cx, y: -cy))
        }

        if mirror {
            out = out
                .transformed(by: CGAffineTransform(translationX: size.width, y: 0)
                    .scaledBy(x: -1, y: 1))
                .cropped(to: rect)
        }

        let dx = transform.offsetX * size.width
        let dy = -transform.offsetY * size.height
        if abs(dx) > 0.01 || abs(dy) > 0.01 {
            out = out.transformed(by: CGAffineTransform(translationX: dx, y: dy))
        }

        if transform.isIdentity { return out.cropped(to: rect) }

        let background = fullFill(image, into: size)
        return out.composited(over: background).cropped(to: rect)
    }
}
