//
//  CameraProbe.swift
//  GhostCam
//
//  Mở AVCaptureSession thật + AVCaptureVideoDataOutput.
//  Frame hiển thị trên màn hình lấy từ output (không phải preview layer),
//  nên nếu CamGhost.dylib chèn frame giả thì màn hình sẽ hiện video giả.
//  Nút chụp ảnh dùng AVCapturePhotoOutput -> test luôn hook fileDataRepresentation.
//

import Foundation
import Combine
import AVFoundation
import UIKit
import CoreImage

final class CameraProbe: NSObject, ObservableObject {

    let session = AVCaptureSession()

    @Published var frame: UIImage?
    @Published var lastPhoto: UIImage?
    @Published var errorText: String = ""
    @Published var isRunning: Bool = false

    private let queue = DispatchQueue(label: "ghostcam.probe.capture")
    private let ciContext = CIContext(options: [CIContextOption.cacheIntermediates: false])
    private var photoOutput: AVCapturePhotoOutput?
    private var configured = false

    // MARK: - Điều khiển

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureIfNeeded()
            beginRunning()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.configureIfNeeded()
                        self.beginRunning()
                    } else {
                        self.errorText = "Chưa cấp quyền camera"
                    }
                }
            }
        default:
            errorText = "Quyền camera bị từ chối — vào Cài đặt để bật lại"
        }
    }

    func stop() {
        guard session.isRunning else { return }
        queue.async {
            self.session.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    /// Dừng rồi chạy lại session: hook startRunning sẽ quét lại output/delegate,
    /// và nguồn vừa thay (ảnh/video mới) được nạp lại ngay.
    func restart() {
        queue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
            self.session.startRunning()
            let running = self.session.isRunning
            DispatchQueue.main.async { self.isRunning = running }
        }
    }

    func capturePhoto() {
        guard let output = photoOutput else { return }
        let settings = AVCapturePhotoSettings()
        output.capturePhoto(with: settings, delegate: self)
    }

    // MARK: - Cấu hình

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true

        session.beginConfiguration()
        if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)

        if let device = device, let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        } else {
            errorText = "Không mở được camera"
        }

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }

        let photo = AVCapturePhotoOutput()
        if session.canAddOutput(photo) {
            session.addOutput(photo)
            photoOutput = photo
        }

        session.commitConfiguration()
    }

    private func beginRunning() {
        guard !session.isRunning else { return }
        queue.async {
            self.session.startRunning()
            DispatchQueue.main.async { self.isRunning = self.session.isRunning }
        }
    }
}

// MARK: - Video frames

extension CameraProbe: AVCaptureVideoDataOutputSampleBufferDelegate {

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let image = UIImage(cgImage: cgImage)
        DispatchQueue.main.async { self.frame = image }
    }
}

// MARK: - Photo

extension CameraProbe: AVCapturePhotoCaptureDelegate {

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        if let error = error {
            DispatchQueue.main.async { self.errorText = error.localizedDescription }
            return
        }
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        DispatchQueue.main.async { self.lastPhoto = image }
    }
}
