import SwiftUI

/// Màn hình Quản lý & Tải các gói bản đồ ngoại tuyến toàn Việt Nam (offline PMTiles).
/// Hỗ trợ tải từ CDN Cloudflare R2 về iPhone và đẩy sang Apple Watch qua WatchConnectivity.
struct PhoneOfflinePacksView: View {
    @ObservedObject var downloader: OfflinePackDownloader

    var body: some View {
        List {
            Section("Máy chủ CDN R2 Việt Nam") {
                Text(downloader.statusText)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button {
                    Task { await downloader.fetchManifest() }
                } label: {
                    Label("Kiểm tra bản cập nhật Việt Nam", systemImage: "arrow.clockwise")
                }
                .disabled(downloader.isLoadingManifest)
            }

            if let packs = downloader.manifest?.packs {
                Section("Các gói bản đồ (Đẩy qua Wi-Fi sang Watch)") {
                    ForEach(packs) { pack in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.displayTitle)
                                    .font(.headline)
                                Text("\(pack.file) • \(pack.formattedSize)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if downloader.downloadingPackId == pack.id {
                                ProgressView()
                            } else {
                                Button("Tải & Đẩy") {
                                    Task { await downloader.downloadAndPushToWatch(pack) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Bản đồ Offline")
        .task {
            if downloader.manifest == nil {
                await downloader.fetchManifest()
            }
        }
    }
}
