//
//  CameraTestView.swift
//  GhostCam
//
//  Tab 2: mở camera thật để xem hook có chèn frame giả không,
//  và căn vị trí ảnh/video trong khung (dùng cho KYC).
//

import SwiftUI

struct CameraTestView: View {

    @StateObject private var probe = CameraProbe()
    @ObservedObject private var store = SourceStore.shared
    @State private var diag: String = "đang đọc trạng thái..."

    // Di chuyển nguồn trong khung
    @State private var moveMode = false
    @State private var offsetX: Double = 0
    @State private var offsetY: Double = 0
    @State private var zoom: Double = 1
    @State private var dragBase: CGSize?
    @State private var pinchBase: Double?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {

                HStack {
                    Circle()
                        .fill(store.dylibLoaded ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)
                    Text(store.dylibLoaded ? "dylib đã nạp" : "dylib chưa nạp")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(probe.isRunning ? "camera đang chạy" : "camera dừng")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Chẩn đoán hook (CamGhost)")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    Text(diag)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(10)

                // Khung camera + lớp kéo ảnh
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.black)

                        if let frame = probe.frame {
                            Image(uiImage: frame)
                                .resizable()
                                .scaledToFit()
                                .cornerRadius(14)
                        } else {
                            Text("chưa có frame")
                                .foregroundColor(.gray)
                        }

                        if moveMode {
                            moveOverlay(size: geo.size)
                        }
                    }
                }
                .frame(height: 320)

                Text("Khung trên lấy từ AVCaptureVideoDataOutput — đúng chỗ CamGhost chèn frame. "
                     + "Thấy video/ảnh bạn nạp là hook chạy đúng.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Text(sourceLine)
                    .font(.caption)
                    .foregroundColor(store.mode == "image" ? .blue : .secondary)

                // MARK: Căn vị trí (KYC)

                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(get: { moveMode },
                                         set: { on in
                                            moveMode = on
                                            if on { loadTransform() }
                                         })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Di chuyển ảnh / video").font(.subheadline.bold())
                            Text("Bật rồi kéo ngón tay trong khung để đặt ảnh đi bất cứ đâu")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    if moveMode {
                        Text("X \(String(format: "%.2f", offsetX)) · Y \(String(format: "%.2f", offsetY)) · Zoom \(String(format: "%.2f", zoom))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)

                        HStack(spacing: 8) {
                            Image(systemName: "minus.magnifyingglass")
                                .foregroundColor(.secondary)
                            Slider(value: Binding(get: { zoom },
                                                  set: { zoom = $0; applyTransform(persist: false) }),
                                   in: 0.6...2.5)
                            Image(systemName: "plus.magnifyingglass")
                                .foregroundColor(.secondary)
                        }

                        Button("Đặt lại giữa khung") {
                            offsetX = 0
                            offsetY = 0
                            zoom = 1
                            applyTransform(persist: true)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        .font(.footnote)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(12)

                HStack(spacing: 10) {
                    Button("Bắt đầu") { probe.start() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Dừng") { probe.stop() }
                        .buttonStyle(PrimaryButtonStyle())
                }

                Button("Nạp lại nguồn (thay ảnh mới)") {
                    store.reload()
                    probe.restart()
                    loadTransform()
                }
                .buttonStyle(PrimaryButtonStyle())

                Button("Chụp ảnh (test photo hook)") { probe.capturePhoto() }
                    .buttonStyle(PrimaryButtonStyle())

                if let photo = probe.lastPhoto {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ảnh trả về từ AVCapturePhotoOutput")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 220)
                            .cornerRadius(10)
                    }
                }

                if !probe.errorText.isEmpty {
                    Text(probe.errorText)
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            }
            .padding(16)
        }
        // Chỉ KHOÁ CUỘN khi đang kéo (không dùng .disabled: .disabled làm nút bật/tắt
        // và thanh zoom bị vô hiệu luôn -> bật rồi không tắt được).
        .scrollDisabledCompat(moveMode)
        .overlay(
            Group {
                if moveMode {
                    Text("KÉO TRONG KHUNG ĐỂ DI ẢNH")
                        .font(.caption2.bold())
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .background(Color.green.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(8)
                        .padding(.bottom, 8)
                }
            },
            alignment: .bottom
        )
        .onAppear {
            store.reload()
            probe.start()
            loadTransform()
            refreshDiag()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            refreshDiag()
        }
        .onDisappear {
            probe.stop()
        }
    }

    // MARK: - Lớp kéo

    @ViewBuilder
    private func moveOverlay(size: CGSize) -> some View {
        ZStack {
            Color.white.opacity(0.02)
            Rectangle()
                .strokeBorder(Color.green.opacity(0.9),
                              style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            // tâm khung
            Path { p in
                p.move(to: CGPoint(x: size.width / 2 - 12, y: size.height / 2))
                p.addLine(to: CGPoint(x: size.width / 2 + 12, y: size.height / 2))
                p.move(to: CGPoint(x: size.width / 2, y: size.height / 2 - 12))
                p.addLine(to: CGPoint(x: size.width / 2, y: size.height / 2 + 12))
            }
            .stroke(Color.green.opacity(0.7), lineWidth: 1)
            .allowsHitTesting(false)
        }
        .cornerRadius(14)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragBase == nil {
                        dragBase = CGSize(width: offsetX, height: offsetY)
                    }
                    guard let base = dragBase else { return }
                    var nx = base.width + Double(value.translation.width / max(size.width, 1))
                    var ny = base.height + Double(value.translation.height / max(size.height, 1))
                    nx = min(max(nx, -1.2), 1.2)
                    ny = min(max(ny, -1.2), 1.2)
                    offsetX = nx
                    offsetY = ny
                    applyTransform(persist: false)
                }
                .onEnded { _ in
                    dragBase = nil
                    applyTransform(persist: true)
                }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    if pinchBase == nil { pinchBase = zoom }
                    let base = pinchBase ?? zoom
                    zoom = min(max(base * Double(value), 0.4), 4.0)
                    applyTransform(persist: false)
                }
                .onEnded { _ in
                    pinchBase = nil
                    applyTransform(persist: true)
                }
        )
    }

    // MARK: - Trạng thái

    private var sourceLine: String {
        if store.mode == "image" {
            return store.imageExists
                ? "Nguồn: ẢNH · source.jpg · \(store.imageInfo)"
                : "Nguồn: ẢNH · chưa có source.jpg"
        }
        return store.videoExists
            ? "Nguồn: VIDEO · source.mov · \(store.videoInfo)"
            : "Nguồn: VIDEO · chưa có source.mov"
    }

    private func loadTransform() {
        if let t = CamGhostLink.getTransform() {
            offsetX = Double(t.x)
            offsetY = Double(t.y)
            zoom = Double(t.scale)
        } else {
            store.reload()
            offsetX = store.offsetX
            offsetY = store.offsetY
            zoom = store.scale
        }
    }

    private func applyTransform(persist: Bool) {
        let ok = CamGhostLink.setTransform(x: CGFloat(offsetX),
                                           y: CGFloat(offsetY),
                                           scale: CGFloat(zoom),
                                           persist: persist)
        if !ok, persist {
            store.saveTransform(x: offsetX, y: offsetY, scale: zoom)
            store.lastMessage = "dylib chưa nạp — đã lưu vị trí vào config.plist"
        }
    }

    private func refreshDiag() {
        guard let text = CamGhostLink.status() else {
            diag = "dylib chưa xuất CamGhostStatusText (bản dylib cũ?)"
            return
        }
        let frames = CamGhostLink.frameCount()
        diag = text + "\nframes_api=\(frames)"
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(configuration.isPressed ? Color.blue.opacity(0.6) : Color.blue)
            .foregroundColor(.white)
            .cornerRadius(10)
    }
}

// MARK: - Tương thích iOS

extension View {

    /// `scrollDisabled` chỉ có từ iOS 16. Máy cũ (14/15) vẫn cuộn được —
    /// không sao, vì `moveOverlay` nằm trong khung camera nên vẫn kéo được ảnh;
    /// chỉ là lúc kéo dọc có thể bị ScrollView ăn mất quãng ngắn.
    @ViewBuilder
    func scrollDisabledCompat(_ disabled: Bool) -> some View {
        if #available(iOS 16.0, *) {
            self.scrollDisabled(disabled)
        } else {
            self
        }
    }
}
