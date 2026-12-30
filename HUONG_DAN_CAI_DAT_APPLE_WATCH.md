# Hướng dẫn Biên dịch & Cài đặt **ViệtĐồ Watch** lên Apple Watch

Thư mục `VietDoWatch` chứa trọn bộ mã nguồn ứng dụng bản đồ Việt Nam cho **Apple Watch (watchOS 10+)** + **iPhone Companion (iOS 17+)** + **Hạ tầng đóng gói Bản đồ Offline toàn Việt Nam (`PMTiles` + `Valhalla` xe máy + `SQLite FTS5`)**.

---

## 1. Tính năng có sẵn ngay khi cài đặt
- **Bản đồ toàn Việt Nam tương tác 60fps** bằng SwiftUI `Canvas` + **Digital Crown Zoom** (Z4.8 toàn quốc → Z18 từng con ngõ), hiển thị chuẩn xác **Quần đảo Hoàng Sa, Quần đảo Trường Sa, Biển Đông**.
- **3 chế độ hiển thị**: Ban đêm OLED True Black (tiết kiệm pin & chống chói ban đêm), Đường phố chi tiết, Ảnh vệ tinh.
- **Định tuyến xe máy Việt Nam (`motor_scooter`)**, Ô tô (`auto`) và Đi bộ (`pedestrian`) qua Valhalla, tự sinh chỉ dẫn Turn-by-Turn tiếng Việt (`vi-VN`).
- **Dẫn đường bằng nhịp rung (Taptic Engine)** phân biệt rẽ phải (3 nhịp đều) / rẽ trái (2 nhịp kép) + **giọng đọc tiếng Việt** + **Always-On Display** nền đen tối giản khi hạ cổ tay lái xe.
- **Tìm kiếm tiếng Việt** (giọng nói / không dấu / phím tắt 1 chạm: Cây xăng, Trạm sạc điện, Bệnh viện, Cà phê, ATM, Bãi gửi xe) + hỗ trợ **SQLite FTS5 Offline < 15 ms**.
- **Đồng bộ iPhone → Apple Watch**: Gửi nhanh điểm đến trong 1 chạm & đẩy gói bản đồ Offline (`PMTiles` / `vn-search.sqlite`) qua Wi-Fi cục bộ kèm kiểm tra mã băm **SHA-256**.

---

## 2. Cách cài đặt trực tiếp lên Apple Watch (Trên máy Mac có Xcode 16+)

> **Lưu ý nền tảng Apple:** Để ký mã (code-sign) và cài ứng dụng thật lên Apple Watch, Apple bắt buộc biên dịch bằng **Xcode trên macOS** (không thể biên dịch trực tiếp nhị phân watchOS trên Windows).

### Bước 1: Tạo dự án Xcode từ `project.yml`
Sao chép toàn bộ thư mục `VietDoWatch` sang máy Mac, mở Terminal trong thư mục `VietDoWatch` và chạy:
```bash
brew install xcodegen
xcodegen generate
open VietDoWatch.xcodeproj
```

### Bước 2: Bật Chế độ Nhà phát triển (Developer Mode)
1. Trên **iPhone**: *Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển (Developer Mode) → Bật* → Khởi động lại máy.
2. Trên **Apple Watch**: *Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển → Bật* → Khởi động lại đồng hồ.

### Bước 3: Chọn tài khoản Apple ID & Cài lên đồng hồ
1. Trong **Xcode**, chọn project `VietDoWatch` → lần lượt chọn 2 target **`VNMapCompanion`** và **`VNMapWatchApp`**:
   - Vào tab **Signing & Capabilities** → tích **Automatically manage signing** → chọn **Team** là Apple ID cá nhân (miễn phí, hiệu lực 7 ngày/lần ký) hoặc Apple Developer Program ($99/năm, hiệu lực 1 năm / phát hành TestFlight & App Store).
   - Nếu báo trùng Bundle Identifier, đổi `com.vietdowatch.app` thành tên riêng (ví dụ `com.<tenban>.vietdowatch`) và đồng bộ `WKCompanionAppBundleIdentifier` ở target `VNMapWatchApp`.
2. Cắm iPhone (đã ghép đôi Apple Watch) vào máy Mac, chọn đích chạy là **Apple Watch của bạn** trên thanh trên cùng của Xcode, rồi nhấn **Run (⌘R)**.
3. Xcode sẽ tự biên dịch và cài **ViệtĐồ** thẳng lên màn hình chính của Apple Watch (và ứng dụng đồng hành trên iPhone).

---

## 3. Nếu bạn đang dùng Windows (Chưa có máy Mac ngay)
Dự án đã tích hợp sẵn quy trình biên dịch trên máy chủ macOS của GitHub tại `.github/workflows/build-watchos.yml`:
1. Đẩy thư mục `VietDoWatch` lên một repository GitHub của bạn.
2. Vào tab **Actions → Build VietDoWatch (iOS + watchOS) → Run workflow** để biên dịch kiểm tra tự động trên `macos-15`.
3. Để cài lên Apple Watch thật từ CI/CD mà không cần máy Mac vật lý, bạn có thể kết hợp chứng chỉ Apple Developer với **TestFlight** (upload `.ipa` lên App Store Connect từ GitHub Actions macOS runner → cài TestFlight trên iPhone & Apple Watch).

---

## 4. Chạy Pipeline Đóng gói Bản đồ Offline toàn Việt Nam (`vnmap-pipeline/`)

Trên máy có **Docker** (Windows WSL2 / macOS / Linux VPS):

### Tạo trọn bộ gói Offline Việt Nam (`PMTiles` + `Valhalla` + `vn-search.sqlite`)
```bash
cd vnmap-pipeline
chmod +x build_vietnam_offline_pack.sh
./build_vietnam_offline_pack.sh
```
Kết quả nằm trong `vnmap-pipeline/dist/<YYYY.MM.DD>/`:
- `vn-full.pmtiles`, `vn-north.pmtiles`, `vn-central.pmtiles`, `vn-south.pmtiles`, `vn-hanoi.pmtiles`, `vn-hcm.pmtiles`
- `vn-routing-valhalla.tar.zst`
- `vn-search.sqlite`
- `manifest.json` (kèm kích thước & mã SHA-256)

### Chạy máy chủ Định tuyến Xe máy Việt Nam (Valhalla) riêng
```bash
cd vnmap-pipeline
docker compose up -d
```
Sau khi tải lên Cloudflare R2 và chạy Valhalla VPS, mở tab **Cài đặt** trong ứng dụng **ViệtĐồ Watch (iPhone)** để nhập URL CDN R2 và URL Valhalla của riêng bạn.
