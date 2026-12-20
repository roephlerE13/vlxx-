//
//  GhostCamApp.swift
//  GhostCam (demo host app)
//
//  Mục đích: app này KHÔNG phải sản phẩm cuối. Nó là chỗ để:
//   1) nạp nguồn giả (video/ảnh) vào Documents/CamGhost/ + config.plist
//   2) mở AVCaptureSession thật để test xem CamGhost.dylib có chèn frame giả không
//  Inject CamGhost.dylib vào chính app này là cách test nhanh nhất, không cần jailbreak.
//

import SwiftUI

@main
struct GhostCamApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
