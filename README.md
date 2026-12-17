# 📱 VunguyenCloud Mobile Apps (iOS `.ipa` & Android `.apk`)

Bộ ứng dụng **Native chính chủ** cho hệ thống lưu trữ đám mây riêng **VunguyenCloud** (`https://nas.vustudio.ap.vn`):

- **📱 iOS (`VunguyenCloud.ipa` — SwiftUI Native):**
  - Toàn bộ tính năng VunguyenCloud NAS luôn tự cập nhật từ HP Z2 G9 (File Station, Kho Ảnh AI OCR, Video 4G HLS, File Drop Zalo, Dark Mode, Quản trị).
  - **Phát nhạc Lossless tắt màn hình gốc (`AVPlayer` + `AVAudioSession.playback` + `UIBackgroundModes: audio`):** Nghe liên tục khi khóa iPhone, hiện điều khiển trên Màn hình khóa, Dynamic Island, AirPods & CarPlay.
  - **Tự động sao lưu Kho Ảnh iPhone (`PHPhotoLibrary`):** Quét trực tiếp Camera Roll, chỉ tải ảnh/video mới khi có Wi-Fi (chia mảnh 8 MB hỗ trợ video 4K).
  - **Khóa ứng dụng bằng Face ID / Touch ID** & tự chuyển mạng LAN Gigabit ↔ HTTPS.

- **🤖 Android (`VunguyenCloud.apk` — Kotlin Native):**
  - **Foreground Audio Service (`MediaSessionCompat` + `PARTIAL_WAKE_LOCK`):** Phát nhạc Lossless tắt màn hình liên tục, hiện thanh điều khiển trên màn hình khóa & thông báo.
  - Tải nhiều ảnh/video, tải tệp gốc thẳng vào thư mục `Downloads` và tự nhận diện mạng LAN Gigabit ↔ HTTPS.

---

## 🚀 Cách xuất file `VunguyenCloud.ipa` & `VunguyenCloud.apk` MIỄN PHÍ 100% (không cần máy Mac)

### Bước 1: Tạo 1 kho (Repository) miễn phí trên GitHub
1. Đăng nhập https://github.com → bấm nút **`+` → New repository** → đặt tên `VunguyenCloud-Mobile` (chọn **Private** hoặc **Public**) → bấm **Create repository**.
2. Mở PowerShell tại thư mục `E:\AI GIONG DOC PTV\VunguyenCloud-Mobile` và chạy 2 lệnh:
   ```powershell
   git remote add origin https://github.com/<TEN_GITHUB_CUA_BAN>/VunguyenCloud-Mobile.git
   git push -u origin main
   ```

### Bước 2: Tải về `VunguyenCloud.ipa` và `VunguyenCloud.apk`
1. Trên trang GitHub kho vừa tạo, bấm vào tab **Actions**.
2. Quy trình **Build VunguyenCloud iOS (.ipa) & Android (.apk)** sẽ tự động chạy (~3–4 phút) và hiện dấu tích xanh ✅.
3. Bấm vào lượt chạy thành công → kéo xuống mục **Artifacts** → tải về:
   - **`VunguyenCloud-iOS-IPA`** (giải nén ra file `VunguyenCloud.ipa`)
   - **`VunguyenCloud-Android-APK`** (giải nén ra file `VunguyenCloud.apk`)

---

## 📲 Cách cài đặt MIỄN PHÍ lên điện thoại

### A. Cài `VunguyenCloud.ipa` lên iPhone (Miễn phí 0đ · Tự gia hạn không dây qua Wi-Fi)
1. Tải **SideStore** (hoặc **Sideloadly**) miễn phí về máy tính Windows tại https://sidestore.io (cắm cáp iPhone vào máy tính **duy nhất 1 lần đầu** để cài SideStore).
2. Chuyển file **`VunguyenCloud.ipa`** sang iPhone (qua Zalo / VunguyenCloud Web).
3. Mở **SideStore** trên iPhone → bấm **`+`** → chọn file **`VunguyenCloud.ipa`** → cài đặt xong mở dùng ngay!
4. Sau này mỗi tuần chỉ cần mở SideStore bấm **Refresh All** qua Wi-Fi (hoặc tạo Phím tắt Shortcuts tự chạy mỗi 5 ngày) — không bao giờ cần cắm cáp máy tính nữa!

### B. Cài `VunguyenCloud.apk` lên Android (Miễn phí 0đ · Vĩnh viễn)
1. Chép file **`VunguyenCloud.apk`** sang máy Android (hoặc chép lên `E:\Z2_NAS_STUDIO\frontend\downloads\VunguyenCloud.apk` trên HP Z2 G9 để tải trực tiếp qua link).
2. Bấm vào file `.apk` → cho phép cài ứng dụng → dùng **vĩnh viễn không cần gia hạn**!
