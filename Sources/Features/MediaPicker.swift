//
//  MediaPicker.swift
//  GhostCam
//
//  Bọc PHPickerViewController (không cần quyền truy cập thư viện ảnh).
//

import SwiftUI
import Photos
import PhotosUI

struct MediaPicker: UIViewControllerRepresentable {

    let filter: PHPickerFilter
    let onPick: (PHPickerResult) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: PHPhotoLibrary.shared())
        config.filter = filter
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration: config)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {

        private let onPick: (PHPickerResult) -> Void

        init(onPick: @escaping (PHPickerResult) -> Void) {
            self.onPick = onPick
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            if let result = results.first {
                onPick(result)
            }
        }
    }
}
