import SwiftUI
import CoreLocation

/// Màn hình chọn lớp bản đồ, nhảy nhanh đến các khu vực Việt Nam và xem trạng thái bản đồ Offline trên Watch.
struct OfflineAndLayersView: View {
    @Binding var theme: MapTheme
    @ObservedObject var tileProvider: VietnamTileProvider
    let onJumpTo: (CLLocationCoordinate2D, Double) -> Void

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
                        theme = mode
                    } label: {
                        HStack {
                            Image(systemName: mode.symbolName)
                                .foregroundColor(theme == mode ? .green : .secondary)
                            Text(mode.displayName)
                            Spacer()
                            if theme == mode {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }
            }

            Section("Xem nhanh khu vực VN") {
                ForEach(quickRegions, id: \.name) { reg in
                    Button(reg.name) {
                        onJumpTo(CLLocationCoordinate2D(latitude: reg.lat, longitude: reg.lon), reg.zoom)
                    }
                    .font(.system(size: 12))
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
                    Text("Chưa có gói PMTiles. Hãy mở app ViệtĐồ trên iPhone để đẩy gói bản đồ Vùng/Tỉnh sang Watch.")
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
                    tileProvider.clearDiskCache()
                } label: {
                    Text("Xóa bộ nhớ đệm bản đồ")
                        .font(.system(size: 12))
                }
            }
        }
        .navigationTitle("Bản đồ VN")
    }
}
