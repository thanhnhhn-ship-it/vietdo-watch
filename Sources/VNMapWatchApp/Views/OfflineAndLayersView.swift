import SwiftUI
import CoreLocation
import WatchKit

/// Màn hình chọn lớp bản đồ, lưu nhanh Nhà/Cơ quan, quản lý Offline và Ghi nhận tác giả.
struct OfflineAndLayersView: View {
    @Binding var theme: MapTheme
    @ObservedObject var tileProvider: VietnamTileProvider
    let currentLocation: CLLocationCoordinate2D
    let onJumpTo: (CLLocationCoordinate2D, Double) -> Void

    @ObservedObject private var savedStore = SavedPlacesStore.shared

    private let quickRegions: [(name: String, lat: Double, lon: Double, zoom: Double)] = [
        ("Toàn Việt Nam (Hoàng Sa - Trường Sa)", 15.8, 108.5, 5.2),
        ("TP. Hà Nội", 21.0285, 105.8542, 14.5),
        ("TP. Đà Nẵng", 16.0544, 108.2022, 14.0),
        ("TP. Hồ Chí Minh", 10.7769, 106.7009, 14.5),
        ("TP. Cần Thơ", 10.0452, 105.7469, 14.0)
    ]

    var body: some View {
        List {
            Section("Kiểu bản đồ") {
                ForEach(MapTheme.allCases) { mode in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        theme = mode
                    } label: {
                        HStack {
                            Image(systemName: mode.symbolName)
                                .foregroundColor(theme == mode ? .green : .secondary)
                            Text(mode.displayName)
                                .font(.system(size: 13))
                            Spacer()
                            if theme == mode {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }
            }

            Section("Lưu nhanh vị trí hiện tại") {
                Button {
                    WKInterfaceDevice.current().play(.success)
                    savedStore.setHome(coordinate: currentLocation)
                } label: {
                    Label("Đặt vị trí hiện tại làm Nhà", systemImage: "house.fill")
                        .font(.system(size: 12))
                }
                Button {
                    WKInterfaceDevice.current().play(.success)
                    savedStore.setWork(coordinate: currentLocation)
                } label: {
                    Label("Đặt vị trí hiện tại làm Cơ quan", systemImage: "building.2.fill")
                        .font(.system(size: 12))
                }
            }

            Section("Xem nhanh khu vực VN") {
                ForEach(quickRegions, id: \.name) { reg in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        onJumpTo(CLLocationCoordinate2D(latitude: reg.lat, longitude: reg.lon), reg.zoom)
                    } label: {
                        Text(reg.name)
                            .font(.system(size: 12))
                    }
                }
            }

            Section("Dữ liệu Offline trên Watch") {
                HStack {
                    Text("Tìm kiếm VN Offline")
                        .font(.system(size: 11))
                    Spacer()
                    Text(VietnamSearchService.shared.hasOfflineSearchDatabase() ? "Sẵn sàng" : "Online")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(VietnamSearchService.shared.hasOfflineSearchDatabase() ? .green : .orange)
                }

                if tileProvider.installedOfflinePacks.isEmpty {
                    Text("Mở app ViệtĐồ trên iPhone để đẩy gói bản đồ Vùng/Tỉnh sang Watch.")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                } else {
                    ForEach(tileProvider.installedOfflinePacks, id: \.self) { pack in
                        Label(pack, systemImage: "internaldrive.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.green)
                    }
                }

                HStack {
                    Text("Bộ nhớ đang dùng")
                        .font(.system(size: 11))
                    Spacer()
                    Text(String(format: "%.1f MB", tileProvider.cachedDiskSizeMB()))
                        .font(.system(size: 11, weight: .semibold))
                }

                Button(role: .destructive) {
                    WKInterfaceDevice.current().play(.click)
                    tileProvider.clearDiskCache()
                } label: {
                    Text("Xóa bộ nhớ đệm bản đồ")
                        .font(.system(size: 12))
                }
            }

            Section("Giới thiệu & Bản quyền") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(AppAuthorInfo.appName) v\(AppAuthorInfo.version)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))
                    Text("Tác giả: \(AppAuthorInfo.authorName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Đơn vị: \(AppAuthorInfo.organization)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.cyan)
                    Text("Bản đồ toàn quốc Việt Nam — Quần đảo Hoàng Sa & Trường Sa (Việt Nam)")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 3)
            }
        }
        .navigationTitle("ViệtĐồ 3D")
    }
}
