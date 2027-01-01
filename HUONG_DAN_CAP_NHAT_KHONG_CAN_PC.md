# Hướng dẫn Cập nhật ViệtĐồ Watch 1 Chạm Ngay Trên iPhone (Miễn phí $0 • Không cần cắm PC)

Với **SideStore** kết hợp nguồn cập nhật tự động của dự án (`sidestore-source.json`), bạn **chỉ cần cắm PC 1 lần duy nhất** để cài SideStore ban đầu. Từ lần sau trở đi, mỗi khi có phiên bản mới của **ViệtĐồ G-Nav**, bạn chỉ cần bấm **Cập nhật ngay** trực tiếp trên iPhone (không cần máy tính, hoàn toàn miễn phí \$0).

---

## Phần A: Thiết lập 1 lần duy nhất (5 phút)

### Bước 1: Cài đặt SideStore lên iPhone (chỉ cần PC lần đầu này)
1. Tải và làm theo hướng dẫn chính thức tại **[sidestore.io](https://sidestore.io)** (cài iTunes/iCloud trên Windows + tải **AltServer** bản dành cho SideStore + cài app **WireGuard** miễn phí trên App Store của iPhone).
2. Cắm iPhone vào Windows 1 lần để cài app **SideStore** lên iPhone và nhập file cấu hình VPN WireGuard của SideStore.
3. Từ bước này trở đi, **rút cáp PC — không bao giờ cần dùng PC để cài/cập nhật app nữa!**

### Bước 2: Thêm nguồn ViệtĐồ G-Nav vào SideStore (1 chạm)
- **Cách nhanh nhất:** Mở **ViệtĐồ Watch** trên iPhone → tab **Cài đặt** → bấm **"Thêm nguồn ViệtĐồ vào SideStore (1 chạm)"**.
- **Hoặc nhập tay trong SideStore:** Mở app **SideStore** → tab **Sources** → dấu `+` → dán link:
  ```text
  https://raw.githubusercontent.com/thanhnhhn-ship-it/vietdo-watch/main/sidestore-source.json
  ```

> **Lưu ý cho Apple ID miễn phí (tối đa 3 App ID):**
> SideStore dùng 1 App ID + ViệtĐồ iPhone dùng 1 App ID + ViệtĐồ Apple Watch dùng 1 App ID = đúng **3/3 App ID miễn phí**. Hãy giữ trống không cài thêm app ngoài khác trên cùng Apple ID đó và chọn **Keep App Extensions** nếu SideStore hỏi để Apple Watch hoạt động đầy đủ.

---

## Phần B: Cập nhật phiên bản mới về sau (100% trên iPhone, 0 đồng, không cần PC)

1. Khi có bản build mới (`VietDoWatch-unsigned.ipa` đã được đăng lên **GitHub Releases** — tự động nếu đặt biến `GH_RELEASE_TOKEN` trong Codemagic, hoặc bạn tải từ Codemagic rồi tạo Release mới trên GitHub):
   - GitHub Actions (`update-sidestore-source.yml`) sẽ tự động cập nhật file `sidestore-source.json` trong vòng 10 giây.
2. Trên **iPhone**:
   - Bật VPN **WireGuard (SideStore)** trên iPhone.
   - Mở **ViệtĐồ Watch** → tab **Cài đặt** (sẽ hiện huy hiệu **Mới**) → bấm **Cập nhật ngay** *(hoặc mở trực tiếp app **SideStore** → bấm **Update** bên cạnh ViệtĐồ Watch)*.
3. iPhone tự tải `.ipa`, tự ký và cài đè bản mới trong ~30 giây, sau đó tự đẩy bản mới sang **Apple Watch**!

> **Gia hạn chứng chỉ 7 ngày (cũng không cần PC):** Cứ mỗi 5–6 ngày, chỉ cần bật VPN WireGuard trên iPhone, mở **SideStore** và bấm **Refresh All** (mất 10 giây, không cần máy tính).
