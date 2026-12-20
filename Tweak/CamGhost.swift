//
//  CamGhost.swift
//  CamGhost
//
//  Điểm khởi động. Được gọi từ constructor trong CamGhostBootstrap.m
//

import Foundation
import UIKit
import AVFoundation

public final class CamGhost {

    public static let shared = CamGhost()
    private var installed = false

    public func start() {
        guard !installed else { return }
        installed = true

        // nạp cấu hình trước
        _ = ConfigStore.shared.config

        VideoOutputHooks.install()
        PhotoOutputHooks.install()
        PickerHooks.install()

        if ConfigStore.shared.config.bypassBiometrics {
            BiometricHooks.install()
        }

        // Nút ✥ nổi để kéo ảnh/video trong khung camera (bật/tắt bằng ShowMovePad)
        CamGhostMovePad.shared.start()

        // đổi config.plist -> tự nạp lại, không cần kill app
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil,
                                               queue: .main) { _ in
            ConfigStore.shared.invalidate()
        }

        NSLog("[CamGhost] ready in \(Bundle.main.bundleIdentifier ?? "?")")
    }
}

@_cdecl("CamGhostStart")
public func CamGhostStart() {
    CamGhost.shared.start()
}
