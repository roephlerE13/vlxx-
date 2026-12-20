# GhostCam + CamGhost (iOS virtual camera, build bằng GitHub Actions)

Dựa trên [ios-swiftui-app-template](https://github.com/hoangnd107/ios-swiftui-app-template) (MIT — xem `LICENSE`).
Giữ nguyên cách build của template đó (XcodeGen + GitHub Actions, không cần Mac), chỉ thêm phần **CamGhost**
(dylib chèn frame giả vào camera) và app demo để test.

---

## Có gì trong repo

```
.github/workflows/
  ios-build.yml      # build app demo GhostCam -> IPA không ký (giống template gốc)
  build-all.yml      # build CamGhost.dylib -> build IPA -> inject -> xuất 2 artifact
  release.yml        # push tag v* -> build IPA + tạo GitHub Release
  tests.yml          # unit test trên simulator (PR / chạy tay)
  probe-runners.yml  # kiểm tra repo được cấp runner macOS nào

Tweak/               # source CamGhost.dylib (Swift + 1 file ObjC bootstrap)
Sources/             # app demo GhostCam: nạp video/ảnh + mở camera để test hook
Scripts/
  build_dylib.sh     # swiftc trực tiếp, không cần Theos
  build_ipa.sh       # xcodegen + xcodebuild -> IPA không ký
  inject_ipa.sh      # insert_dylib -> IPA đã inject CamGhost
project.yml          # XcodeGen spec (nguồn duy nhất cho tên app / bundle id)
```

---

Mở nhanh: `HUONG-DAN.txt` (các bước trên GitHub + lỗi thường gặp).

## Chạy lần đầu

1. Push repo lên GitHub (phải thấy thư mục `.github/workflows/` trong tab Code —
   upload bằng browser hay bị rớt thư mục ẩn, khi đó tạo file bằng *Add file → Create new file*
   và gõ `.github/workflows/build-all.yml`).
2. Tab **Actions** → **Build CamGhost + IPA** → **Run workflow** → để trống `ipa_url` → Run.
3. Xong tải 2 artifact:
   - `CamGhost-dylib` → `CamGhost.dylib` (dùng cho TrollFools)
   - `patched-ipa` → `GhostCam_CamGhost.ipa` (app demo đã inject — cài lên test hook)

App demo có 2 tab:
- **Nguồn giả**: chọn video (quay sẵn) hoặc ảnh → lưu vào `Documents/CamGhost/source.mov|jpg`.
  Có công tắc bật/tắt **nút ✥ di chuyển ảnh** (`ShowMovePad`).
- **Test hook**: mở `AVCaptureVideoDataOutput`, ảnh hiện trên màn hình lấy đúng từ output đó.
  Thấy video/ảnh mình nạp → hook chạy đúng. Bật **Di chuyển ảnh / video** rồi kéo trên
  khung để căn vị trí; cặp `OffsetX / OffsetY / Scale` được lưu vào `config.plist`
  nên app khác được inject cũng dùng đúng vị trí đó.

### Nút ✥ trong app thật

`ShowMovePad = true` → app được inject hiện nút ✥ nổi:

| Thao tác | Tác dụng |
|---|---|
| chạm ✥ | vào/ra chế độ di chuyển (khung viền xanh) |
| kéo 1 ngón | ảnh/video chạy theo tay, thả là lưu vào config |
| chụm 2 ngón | zoom 0.4× – 4× |
| nhấn giữ ✥ | đặt lại giữa khung |
| kéo nút ✥ | đổi chỗ nút trên màn hình |
| "Ẩn 10 giây" | ẩn nút lúc app quét mặt / chụp giấy tờ |
| "Tắt nút" | tắt hẳn (`ShowMovePad = false`), mở lại app vẫn không hiện |

---

## Inject vào app thật

`ipa_url` phải là IPA **đã decrypt** (IPA tải App Store còn FairPlay → inject vào là crash ngay).
Có 3 cách lấy: `frida-ios-dump` / `bagbak` / `TrollDecrypt` (TrollStore).

```
Actions → Build CamGhost + IPA → Run workflow
  ipa_url     = link trực tiếp tới .ipa đã decrypt
  binary_name = để trống nếu tên binary trùng tên .app
```

Hoặc máy có **TrollStore**: khỏi cần IPA — tải artifact `CamGhost-dylib` rồi
mở **TrollFools** → chọn app đang cài → Inject dylib. Gỡ cũng bằng TrollFools.

---

## Cấu hình (không cần build lại)

Trong container app: `Documents/CamGhost/config.plist`

| Key | Việc |
|---|---|
| `Enabled` | bật/tắt toàn bộ |
| `Mode` | `video` (lặp video) hoặc `image` (ảnh tĩnh) |
| `VideoFile` / `ImageFile` | tên file trong `Documents/CamGhost/` (hoặc đường dẫn tuyệt đối) |
| `Mirror` | lật ngang (camera trước) |
| `ApplyToVideoOutput` | chèn vào `AVCaptureVideoDataOutput` (call video: Zalo/WA/TG/Messenger/Meet) |
| `ApplyToPhotoOutput` | thay ảnh `AVCapturePhoto` (chụp eKYC) |
| `ApplyToImagePicker` | thay ảnh `UIImagePickerController` |
| `BypassBiometrics` | `LAContext.evaluatePolicy` luôn trả `true` (chỉ trong app đã inject) |
| `BundleAllowList` | rỗng = mọi app; có bundle id = chỉ các app đó |

Đổi file config/nguồn là ăn ngay, không cần kill app.

---

## Giới hạn thật (khỏi mất công debug)

- **FaceTime** không ăn: chạy trong daemon `AVConference` ngoài process app → phải jailbreak
  mới hook được (`mediaserverd`).
- Preview của chính bạn vẫn hiện camera thật — bên kia mới thấy frame giả.
- App eKYC / ngân hàng thường có integrity check + phát hiện inject → có thể văng khi mở.
- Liveness: cho nó phát video quay sẵn chính chủ (nghiêng trái/phải, nháy mắt) — frame là video
  thật nên liveness tự qua.

---

## Chạy local (nếu có Mac)

```bash
brew install xcodegen ldid
bash Scripts/build_dylib.sh                    # -> build/CamGhost.dylib
bash Scripts/build_ipa.sh                      # -> build/GhostCam-1.0.0-unsigned.ipa
bash Scripts/inject_ipa.sh app_decrypted.ipa   # -> out/App_CamGhost.ipa
```
