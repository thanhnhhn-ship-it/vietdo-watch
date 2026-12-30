# Hướng dẫn Cài đặt **ViệtĐồ Watch** lên Apple Watch qua TestFlight (100% từ Windows, Không cần máy Mac)

Quy trình này sử dụng **GitHub Actions (`macos-15`)** + **Apple Cloud Signing** để tự động biên dịch, ký chứng chỉ và đẩy thẳng ứng dụng (gồm cả app iPhone và app Apple Watch) lên **TestFlight**. Toàn bộ thao tác bạn chỉ cần làm trên trình duyệt Chrome/Edge của máy Windows.

---

## Bước 1: Tạo 2 Bundle ID & Ứng dụng trên Apple Developer (Làm 1 lần duy nhất)

1. Mở trình duyệt Windows, đăng nhập **[developer.apple.com/account](https://developer.apple.com/account)** (tài khoản Apple Developer Program):
   - Ghi lại **Team ID** (chuỗi 10 ký tự trong mục *Membership details*, ví dụ `A1B2C3D4E5`).
2. Vào **Certificates, Identifiers & Profiles → Identifiers → bấm nút `+` → chọn App IDs → App**:
   - **Tạo App ID 1 (cho iPhone):**
     - Description: `VietDo Watch iOS`
     - Bundle ID (Explicit): đặt tên duy nhất của riêng bạn, ví dụ `com.tenban.vietdowatch`
     - Bấm **Continue → Register**.
   - **Tạo App ID 2 (cho Apple Watch):**
     - Description: `VietDo Watch watchOS`
     - Bundle ID (Explicit): **bắt buộc có đuôi `.watchkitapp`** ghép ngay sau App ID 1, ví dụ `com.tenban.vietdowatch.watchkitapp`
     - Bấm **Continue → Register**.
3. Mở **[appstoreconnect.apple.com](https://appstoreconnect.apple.com)** → **Apps → bấm `+` → New App**:
   - Platforms: tích **iOS** (Apple tự nhận diện Apple Watch App nhúng kèm bên trong).
   - Name: `VietDo Watch` (hoặc tên riêng của bạn).
   - Primary Language: `Vietnamese`.
   - Bundle ID: chọn `com.tenban.vietdowatch` vừa tạo.
   - SKU: `vietdowatch01`.
   - Bấm **Create**.

---

## Bước 2: Tạo App Store Connect API Key (`.p8`) ngay trên Windows

1. Tại **[appstoreconnect.apple.com](https://appstoreconnect.apple.com)**, vào **Users and Access → Integrations → App Store Connect API → Team Keys**.
2. Bấm nút **`+`** (Generate API Key):
   - Name: `GitHubActions-VietDo`
   - Access: chọn **App Manager** (hoặc **Admin**).
   - Bấm **Generate**.
3. Ghi lại **3 thông tin** sau trên màn hình đó:
   - **Issuer ID** (nằm ở đầu bảng, dạng UUID).
   - **Key ID** (10 ký tự ở dòng key vừa tạo).
   - Bấm **Download API Key** để tải tệp `AuthKey_XXXXXXXXXX.p8` về máy Windows *(lưu ý chỉ tải được 1 lần duy nhất)*. Mở tệp `.p8` này bằng Notepad để copy toàn bộ nội dung (gồm cả dòng `-----BEGIN PRIVATE KEY-----` và `-----END PRIVATE KEY-----`).

---

## Bước 3: Đẩy dự án lên GitHub & Nhập 5 Secrets

1. Tạo một repository mới trên **[github.com](https://github.com)** (ví dụ `vietdo-watch`, có thể để **Private**).
2. Mở PowerShell trong thư mục `d:\HE THONG GIAM SAT TU DONG\PHAT TRIEN\VietDoWatch` và đẩy mã nguồn lên:
   ```powershell
   git init
   git add .
   git commit -m "Initial VietDoWatch iOS + watchOS app"
   git branch -M main
   git remote add origin https://github.com/<TEN_GITHUB_CUA_BAN>/vietdo-watch.git
   git push -u origin main
   ```
3. Trên trang repository GitHub của bạn, vào **Settings → Secrets and variables → Actions → New repository secret** và thêm đủ **5 Secret** sau:

| Tên Secret (gõ chính xác) | Giá trị điền vào |
| :--- | :--- |
| `APPLE_TEAM_ID` | Team ID 10 ký tự ở Bước 1 (VD: `A1B2C3D4E5`) |
| `BUNDLE_ID_IOS` | Bundle ID iPhone ở Bước 1 (VD: `com.tenban.vietdowatch`) |
| `ASC_KEY_ID` | Key ID ở Bước 2 |
| `ASC_ISSUER_ID` | Issuer ID ở Bước 2 |
| `ASC_PRIVATE_KEY` | Toàn bộ nội dung văn bản bên trong tệp `AuthKey_XXXX.p8` |

---

## Bước 4: Bấm 1 Nút để Biên dịch & Đẩy lên TestFlight

1. Trên GitHub, vào tab **Actions**.
2. Ở cột bên trái, chọn **Deploy VietDoWatch to TestFlight (No Mac Required)**.
3. Bấm nút **Run workflow → Run workflow** (màu xanh lá).
4. Chờ khoảng **4–6 phút** để máy chủ `macos-15` của GitHub tự sinh project Xcode, biên dịch cả iPhone + Apple Watch, tự ký Cloud Signing và tải thẳng lên Apple TestFlight.

---

## Bước 5: Cài đặt lên iPhone & Apple Watch (Không cần cắm cáp)

1. Sau khi GitHub Actions báo xanh (`✓`), chờ Apple xử lý bản build khoảng **5–10 phút** (bạn sẽ nhận email thông báo từ App Store Connect).
2. Vào **App Store Connect → Apps → VietDo Watch → tab TestFlight → Internal Testing → bấm `+`** tạo nhóm thử nghiệm nội bộ (ví dụ `MyWatch`) và thêm chính Apple ID của bạn vào.
3. Trên **iPhone**, mở ứng dụng **TestFlight** (tải từ App Store) → bấm **Cài đặt (Install)** ứng dụng **ViệtĐồ Watch**.
4. Mở ứng dụng **Watch** trên iPhone → kéo xuống mục **Ứng dụng có sẵn** → bấm **Cài đặt** bên cạnh **ViệtĐồ** (hoặc bật *Cài đặt ứng dụng tự động*).
5. Biểu tượng **ViệtĐồ** xuất hiện trực tiếp trên mặt đồng hồ **Apple Watch** của bạn — xoay Digital Crown để phóng to/thu nhỏ bản đồ toàn Việt Nam và trải nghiệm dẫn đường xe máy tiếng Việt ngay!
