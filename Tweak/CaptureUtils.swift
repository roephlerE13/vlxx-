//
//  CaptureUtils.swift
//  CamGhost
//
//  Tạo CVPixelBuffer đúng format app đang dùng + đóng gói lại thành CMSampleBuffer.
//

import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import CoreImage
import UIKit

public enum CaptureUtils {

    // MARK: - Format

    public static func isSupported(_ subtype: FourCharCode) -> Bool {
        // So sánh qua FourCharCode(...) thay vì switch-case: hằng số CoreVideo
        // có thể là Int hoặc OSType tuỳ SDK -> switch trực tiếp dễ lỗi type.
        return subtype == FourCharCode(kCVPixelFormatType_32BGRA)
            || subtype == FourCharCode(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
            || subtype == FourCharCode(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    }

    private static func isYUV(_ subtype: FourCharCode) -> Bool {
        return subtype == FourCharCode(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
            || subtype == FourCharCode(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    }

    public static func makePixelBuffer(subtype: FourCharCode, size: CGSize) -> CVPixelBuffer? {
        let attrs: CFDictionary = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ] as CFDictionary

        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault,
                                         Int(size.width),
                                         Int(size.height),
                                         subtype,
                                         attrs,
                                         &buffer)
        return status == kCVReturnSuccess ? buffer : nil
    }

    // MARK: - Sample buffer

    /// Nhận buffer gốc của camera, trả về buffer đã thay frame. nil = giữ nguyên frame thật.
    public static func processSampleBuffer(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }

        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            CamGhostDiag.shared.fail("no-format-desc")
            return nil
        }
        let subtype = CMFormatDescriptionGetMediaSubType(format)
        guard isSupported(subtype) else {
            CamGhostDiag.shared.fail("format-\(fourCC(subtype))")
            return nil
        }

        let dims = CMVideoFormatDescriptionGetDimensions(format)
        guard dims.width > 0, dims.height > 0 else { return nil }
        let size = CGSize(width: Int(dims.width), height: Int(dims.height))

        guard let pixelBuffer = makePixelBuffer(subtype: subtype, size: size) else {
            CamGhostDiag.shared.fail("pixbuf-create-fail")
            return nil
        }
        guard FrameSource.shared.fill(buffer: pixelBuffer,
                                      size: size,
                                      mirror: config.mirror,
                                      config: config) else {
            return nil
        }

        var timing = CMSampleTimingInfo()
        let timingStatus = CMSampleBufferGetSampleTimingInfo(sampleBuffer, at: 0, timingInfoOut: &timing)
        if timingStatus != noErr || !timing.duration.isValid || timing.duration.seconds <= 0 {
            // Nhiều máy trả duration = 0 / invalid -> CreateReadyWithImageBuffer fail
            // => phải tự dựng timing hợp lệ, nếu không frame giả không bao giờ được dùng.
            timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                        presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
                                        decodeTimeStamp: .invalid)
        }

        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                              imageBuffer: pixelBuffer,
                                                              formatDescription: format,
                                                              sampleTiming: &timing,
                                                              sampleBufferOut: &out)
        guard status == noErr, let buffer = out else {
            CamGhostDiag.shared.fail("create-sbuf-\(status)")
            return nil
        }
        CamGhostDiag.shared.ok()
        return buffer
    }

    private static func fourCC(_ value: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        let scalars = bytes.map { Character(UnicodeScalar($0)) }
        return String(scalars)
    }

    // MARK: - Ảnh tĩnh cho photo output / picker

    public static func fakeUIImage() -> UIImage? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }
        let c = config.mode == .video
            ? CamGhostConfig.parse(["Mode": "image", "ImageFile": config.imageFile])
            : config
        if let img = FrameSource.shared.currentUIImage(config: c) { return img }
        return FrameSource.shared.currentUIImage(config: config)
    }

    public static func fakeJPEGData(quality: CGFloat = 0.92) -> Data? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }

        // Dựng ảnh qua FrameSource để ảnh chụp ra ĐÚNG vị trí/độ phóng đã căn
        // (trước đây trả nguyên file gốc -> ảnh eKYC lệch chỗ so với khung camera).
        if let img = FrameSource.shared.currentUIImage(config: config),
           let data = img.jpegData(compressionQuality: quality) {
            return data
        }
        if let img = fakeImageForPhotoOrVideo(), let data = img.jpegData(compressionQuality: quality) {
            return data
        }
        // cuối cùng: file gốc (ảnh có sẵn nhưng decode qua CoreImage lỗi)
        guard let url = ConfigStore.resolve(config.imageFile),
              let data = try? Data(contentsOf: url) else { return nil }
        return data
    }

    /// Nếu app chụp ảnh nhưng user chỉ có video -> lấy 1 frame video làm ảnh
    public static func fakeImageForPhotoOrVideo() -> UIImage? {
        let config = ConfigStore.shared.config
        if let img = fakeUIImage() { return img }
        if config.mode == .video, let v = ConfigStore.resolve(config.videoFile) {
            let asset = AVURLAsset(url: v)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) {
                return UIImage(cgImage: cg)
            }
        }
        return nil
    }
}
