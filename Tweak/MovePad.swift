//
//  MovePad.swift
//  CamGhost
//
//  Nút ✥ nổi trong app đang dùng camera (Zalo / WhatsApp / app eKYC ...).
//  Bật = có nút, tắt = không có (ShowMovePad trong config.plist).
//
//  Cách dùng:
//    - Chạm nút  ✥  -> vào chế độ di chuyển (khung viền sáng)
//    - Kéo ngón tay -> ảnh/video giả chạy theo ngón tay trong khung camera
//    - Chụm 2 ngón  -> phóng to / thu nhỏ
//    - Chạm nút lần nữa -> thoát chế độ di chuyển (app dùng bình thường)
//    - Nhấn giữ nút -> đặt lại vị trí giữa khung
//    - Kéo nút      -> đổi chỗ nút trên màn hình
//
//  Vị trí lưu vào config.plist (OffsetX / OffsetY / Scale) nên mở lại app
//  hay sang app khác vẫn đúng chỗ đã căn.
//

import UIKit
import Foundation

public final class CamGhostMovePad: NSObject {

    public static let shared = CamGhostMovePad()

    private var button: UIButton?
    private var overlay: UIView?
    private var hint: UILabel?
    private var timer: Timer?
    private var hideTimer: Timer?

    private var active = false
    private var panOrigin = GhostTransform.identity
    private var pinchOrigin = GhostTransform.identity
    private var buttonDragStart: CGPoint = .zero

    private override init() { super.init() }

    // MARK: - Vòng đời

    public func start() {
        DispatchQueue.main.async {
            guard self.timer == nil else { return }
            let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
                self?.sync()
            }
            RunLoop.main.add(t, forMode: .common)
            self.timer = t
            self.sync()
        }
    }

    /// Đọc config mỗi 1.5s: bật/tắt ShowMovePad là có/không có nút, không cần respring.
    private func sync() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.sync() }
            return
        }
        let c = ConfigStore.shared.config
        let want = c.enabled && c.showMovePad && c.allowsCurrentBundle()
        if want && button == nil {
            attach()
        } else if !want && button != nil {
            detach()
        }
    }

    // MARK: - Gắn nút

    private func attach() {
        guard button == nil, let window = keyWindow() else { return }

        let size: CGFloat = 52
        let b = UIButton(type: .custom)
        b.frame = CGRect(x: max(8, window.bounds.width - size - 12),
                         y: 150,
                         width: size,
                         height: size)
        b.backgroundColor = UIColor(white: 0, alpha: 0.42)
        b.layer.cornerRadius = size / 2
        b.layer.borderWidth = 1
        b.layer.borderColor = UIColor(white: 1, alpha: 0.45).cgColor
        b.setTitle("✥", for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 26, weight: .semibold)
        b.addTarget(self, action: #selector(toggleMode), for: .touchUpInside)
        b.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panButton(_:))))
        b.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(resetTransform(_:))))
        window.addSubview(b)
        button = b
    }

    private func detach() {
        hideOverlay()
        button?.removeFromSuperview()
        button = nil
    }

    private func keyWindow() -> UIWindow? {
        if #available(iOS 13.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let ws = scene as? UIWindowScene else { continue }
                if let w = ws.windows.first(where: { $0.isKeyWindow }) { return w }
                if let w = ws.windows.first { return w }
            }
        }
        return UIApplication.shared.windows.first { $0.isKeyWindow } ?? UIApplication.shared.windows.first
    }

    // MARK: - Bật / tắt chế độ di chuyển

    @objc private func toggleMode() {
        if active { hideOverlay() } else { showOverlay() }
    }

    private func showOverlay() {
        guard !active, let window = button?.window else { return }

        let ov = UIView(frame: window.bounds)
        ov.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ov.backgroundColor = UIColor.white.withAlphaComponent(0.03)
        ov.layer.borderWidth = 2
        ov.layer.borderColor = UIColor.systemGreen.withAlphaComponent(0.75).cgColor
        ov.isMultipleTouchEnabled = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panOverlay(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1   // 1 ngón kéo ảnh, 2 ngón để zoom (không giành nhau)
        ov.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinchOverlay(_:)))
        pinch.delegate = self
        ov.addGestureRecognizer(pinch)
        window.addSubview(ov)

        let label = UILabel()
        label.numberOfLines = 3
        label.textAlignment = .center
        label.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.text = "Kéo để di ảnh • chụm 2 ngón để phóng to\nChạm ✥ để thoát • nhấn giữ ✥ để đặt lại"

        // Ẩn tạm 10 giây: lúc app KYC quét mặt/giấy tờ, nút không được che khung
        let hide10 = UIButton(type: .system)
        hide10.setTitle("Ẩn 10 giây", for: .normal)
        hide10.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        hide10.setTitleColor(.white, for: .normal)
        hide10.backgroundColor = UIColor(white: 1, alpha: 0.2)
        hide10.layer.cornerRadius = 8
        hide10.addTarget(self, action: #selector(hideFor10Seconds), for: .touchUpInside)

        // Tắt hẳn: ghi ShowMovePad=false vào config.plist của app này -> mở lại app cũng không có nút
        let off = UIButton(type: .system)
        off.setTitle("Tắt nút", for: .normal)
        off.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        off.setTitleColor(.white, for: .normal)
        off.backgroundColor = UIColor.systemRed.withAlphaComponent(0.75)
        off.layer.cornerRadius = 8
        off.addTarget(self, action: #selector(turnOffButton), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [hide10, off])
        row.axis = .horizontal
        row.spacing = 8
        row.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [label, row])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.backgroundColor = UIColor(white: 0, alpha: 0.6)
        container.layer.cornerRadius = 10
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        ov.addSubview(container)

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: ov.leadingAnchor, constant: 16),
            container.trailingAnchor.constraint(equalTo: ov.trailingAnchor, constant: -16),
            container.bottomAnchor.constraint(equalTo: ov.bottomAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            hide10.heightAnchor.constraint(equalToConstant: 34)
        ])

        overlay = ov
        hint = label
        active = true
        button?.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.65)
        if let b = button { window.bringSubviewToFront(b) }   // nút luôn nằm trên lớp kéo
    }

    private func hideOverlay() {
        overlay?.removeFromSuperview()
        overlay = nil
        hint = nil
        active = false
        button?.backgroundColor = UIColor(white: 0, alpha: 0.42)
    }

    /// Ẩn nút 10 giây rồi tự hiện lại (dùng lúc app KYC quét mặt)
    @objc private func hideFor10Seconds() {
        hideOverlay()
        guard let b = button else { return }
        b.isHidden = true
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            self?.button?.isHidden = false
            self?.hideTimer = nil
        }
    }

    /// Tắt hẳn: ghi config -> không hiện lại cho tới khi bật lại ShowMovePad
    @objc private func turnOffButton() {
        ConfigStore.shared.setShowMovePad(false)
        hideTimer?.invalidate()
        hideTimer = nil
        detach()
    }

    // MARK: - Cử chỉ

    @objc private func panOverlay(_ g: UIPanGestureRecognizer) {
        guard let ov = overlay else { return }
        let size = ov.bounds.size
        switch g.state {
        case .began:
            panOrigin = GhostTransformStore.shared.transform()
        case .changed:
            let t = g.translation(in: ov)
            let next = GhostTransform(offsetX: panOrigin.offsetX + t.x / max(size.width, 1),
                                      offsetY: panOrigin.offsetY + t.y / max(size.height, 1),
                                      scale: panOrigin.scale)
            GhostTransformStore.shared.set(next, persist: false)
        case .ended, .cancelled, .failed:
            GhostTransformStore.shared.set(GhostTransformStore.shared.transform(), persist: true)
        default:
            break
        }
    }

    @objc private func pinchOverlay(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began:
            pinchOrigin = GhostTransformStore.shared.transform()
        case .changed:
            let cur = GhostTransformStore.shared.transform()
            let next = GhostTransform(offsetX: cur.offsetX,
                                      offsetY: cur.offsetY,
                                      scale: pinchOrigin.scale * g.scale)
            GhostTransformStore.shared.set(next, persist: false)
        case .ended, .cancelled, .failed:
            GhostTransformStore.shared.set(GhostTransformStore.shared.transform(), persist: true)
        default:
            break
        }
    }

    @objc private func panButton(_ g: UIPanGestureRecognizer) {
        guard let b = button, let parent = b.superview else { return }
        let t = g.translation(in: parent)
        if g.state == .began {
            buttonDragStart = b.center
        }
        let start = buttonDragStart == .zero ? b.center : buttonDragStart
        b.center = CGPoint(x: start.x + t.x, y: start.y + t.y)
        if g.state == .ended || g.state == .cancelled {
            // giữ nút trong màn hình
            let half = b.bounds.width / 2
            b.center = CGPoint(x: min(max(b.center.x, half + 4), parent.bounds.width - half - 4),
                               y: min(max(b.center.y, half + 40), parent.bounds.height - half - 60))
        }
    }

    @objc private func resetTransform(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        GhostTransformStore.shared.reset(persist: true)
        hint?.text = "Đã đặt lại vị trí giữa khung"
    }
}

// MARK: - Không cướp chạm của nút

extension CamGhostMovePad: UIGestureRecognizerDelegate {

    /// Nút "Ẩn 10 giây" / "Tắt nút" nằm trong lớp kéo -> nếu không chặn,
    /// vừa chạm nút là ảnh cũng chạy theo tay.
    public func gestureRecognizer(_ g: UIGestureRecognizer,
                                  shouldReceive touch: UITouch) -> Bool {
        if touch.view is UIControl { return false }
        return true
    }
}
