//
//  SourceView.swift
//  GhostCam
//
//  Tab 1: nạp nguồn giả + xem trạng thái (dylib đã nạp chưa, file nguồn có chưa).
//

import SwiftUI
import UIKit
import PhotosUI

struct SourceView: View {

    @ObservedObject private var store = SourceStore.shared

    @State private var showVideoPicker = false
    @State private var showImagePicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {

                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Trạng thái").font(.headline)
                        statusRow(title: "CamGhost.dylib",
                                  value: store.dylibLoaded ? "ĐÃ NẠP" : "CHƯA NẠP",
                                  ok: store.dylibLoaded)
                        statusRow(title: "source.mov",
                                  value: store.videoExists ? "CÓ \(store.videoInfo)" : "chưa có",
                                  ok: store.videoExists)
                        statusRow(title: "source.jpg",
                                  value: store.imageExists ? "CÓ \(store.imageInfo)" : "chưa có",
                                  ok: store.imageExists)
                        Text(store.dir.path)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                        if !store.lastMessage.isEmpty {
                            Text(store.lastMessage)
                                .font(.footnote)
                                .foregroundColor(.blue)
                        }
                    }
                }

                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Nguồn giả").font(.headline)

                        Picker("Chế độ",
                               selection: Binding(get: { store.mode },
                                                  set: { store.setMode($0) })) {
                            Text("Video lặp").tag("video")
                            Text("Ảnh tĩnh").tag("image")
                        }
                        .pickerStyle(SegmentedPickerStyle())

                        Button {
                            showVideoPicker = true
                        } label: {
                            actionLabel("Chọn video từ thư viện", systemImage: "film")
                        }

                        Button {
                            showImagePicker = true
                        } label: {
                            actionLabel("Chọn ảnh từ thư viện", systemImage: "photo")
                        }

                        HStack(spacing: 12) {
                            Button("Xoá video") { store.clearVideo() }
                                .buttonStyle(BorderlessButtonStyle())
                                .foregroundColor(.red)
                            Button("Xoá ảnh") { store.clearImage() }
                                .buttonStyle(BorderlessButtonStyle())
                                .foregroundColor(.red)
                        }
                        .font(.footnote)
                    }
                }

                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(get: { store.showMovePad },
                                             set: { store.setShowMovePad($0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Nút ✥ di chuyển ảnh").font(.subheadline.bold())
                                Text("Bật → app được inject hiện nút ✥ để kéo ảnh/video đi bất cứ đâu (KYC)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text("Kéo ngón tay để di ảnh • chụm 2 ngón để zoom • nhấn giữ ✥ để đặt lại giữa khung • trong lúc kéo có nút “Ẩn 10 giây” / “Tắt nút”")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cách test").font(.headline)
                        Text("1. Nạp ảnh hoặc video (Mode tự đổi theo loại vừa nạp).")
                        Text("2. Sang tab Test hook, bấm Bắt đầu.")
                        Text("3. Thay ảnh khác → bấm Nạp lại nguồn, khung hình đổi ngay.")
                        Text("4. Dòng Chẩn đoán hook cho biết hook có bắt được camera không.")
                    }
                    .font(.footnote)
                    .foregroundColor(.secondary)
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showVideoPicker) {
            MediaPicker(filter: .videos) { result in
                showVideoPicker = false
                store.saveVideo(from: result.itemProvider) { _ in }
            }
        }
        .sheet(isPresented: $showImagePicker) {
            MediaPicker(filter: .images) { result in
                showImagePicker = false
                store.saveImage(from: result.itemProvider) { _ in }
            }
        }
        .onAppear { store.reload() }
    }

    // MARK: - Thành phần nhỏ

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(14)
    }

    private func statusRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
                .foregroundColor(ok ? .green : .orange)
        }
    }

    private func actionLabel(_ text: String, systemImage: String) -> some View {
        HStack {
            Image(systemName: systemImage)
            Text(text)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color(UIColor.tertiarySystemBackground))
        .cornerRadius(10)
    }
}
