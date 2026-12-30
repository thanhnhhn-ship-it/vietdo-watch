# Hướng dẫn Cài đặt ViệtĐồ Watch Miễn phí ($0) từ Windows (Không cần Mac)

Xem bản hướng dẫn đầy đủ có hình ảnh trực quan trong cuộc trò chuyện Antigravity, hoặc làm nhanh 4 bước sau:

1. **Đẩy thư mục `VietDoWatch` lên GitHub** (tạo repo Public miễn phí, **không cần nhập Secret**):
   ```powershell
   cd "d:\HE THONG GIAM SAT TU DONG\PHAT TRIEN\VietDoWatch"
   git init
   git add .
   git commit -m "Build VietDoWatch IPA mien phi"
   git branch -M main
   git remote add origin https://github.com/<TEN_GITHUB_CUA_BAN>/vietdo-watch.git
   git push -u origin main
   ```
2. **Tải tệp `VietDoWatch-unsigned.ipa` trên GitHub Actions**:
   - Mở tab **Actions → Build VietDoWatch IPA (Miễn phí $0 — Không cần Mac / Secrets) → Run workflow**.
   - Chờ ~4 phút build xong → kéo xuống mục **Artifacts** tải `VietDoWatch-unsigned-ipa` → giải nén lấy `VietDoWatch-unsigned.ipa`.
3. **Cài từ Windows qua cáp USB bằng Apple ID miễn phí**:
   - Cài iTunes cho Windows (driver USB), tải **WatchBridge** (`github.com/AdminZachary/WatchBridge/releases`).
   - Bật **Developer Mode** trên cả iPhone & Apple Watch.
   - Đăng nhập Apple ID miễn phí trong WatchBridge → kéo tệp `VietDoWatch-unsigned.ipa` vào → bấm **Install**.
4. **Tin cậy & Mở trên Apple Watch**:
   - Trên iPhone: *Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị → Tin cậy Apple ID*.
   - Nếu chưa thấy trên đồng hồ, mở ứng dụng **Watch** trên iPhone → kéo xuống **Ứng dụng có sẵn** → bấm **Cài đặt** bên cạnh **ViệtĐồ**.
