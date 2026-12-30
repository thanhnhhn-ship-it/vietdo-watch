import SwiftUI

/// Dịch vụ tải gói bản đồ Offline Việt Nam từ Cloudflare R2 (manifest.json) về iPhone rồi đẩy sang Apple Watch.
@MainActor
final class OfflinePackDownloader: ObservableObject {
    @Published var manifest: OfflineManifest?
    @Published var isLoadingManifest = false
    @Published var downloadingPackId: String?
    @Published var statusText: String = "Nhấn làm mới để tải danh sách gói bản đồ Việt Nam"

    func fetchManifest() async {
        isLoadingManifest = true
        defer { isLoadingManifest = false }
        let url = VNMapConfig.cdnBaseURL.appendingPathComponent("manifest.json")
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            manifest = try JSONDecoder().decode(OfflineManifest.self, from: data)
            statusText = "Phiên bản bản đồ VN mới nhất: \(manifest?.version ?? "-")"
        } catch {
            statusText = "Chưa kết nối được CDN R2 (hãy cập nhật URL trong Cài đặt hoặc chạy pipeline)."
        }
    }

    func downloadAndPushToWatch(_ pack: OfflinePackInfo) async {
        downloadingPackId = pack.id
        defer { downloadingPackId = nil }

        let remoteURL = VNMapConfig.cdnBaseURL.appendingPathComponent(pack.file)
        statusText = "Đang tải \(pack.displayTitle) (\(pack.formattedSize))..."

        do {
            let (tempURL, response) = try await URLSession.shared.download(from: remoteURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                statusText = "Tải thất bại (\(pack.file))"
                return
            }

            if !pack.sha256.isEmpty {
                let actual = WatchSyncService.sha256Hex(of: tempURL)
                guard actual == pack.sha256 else {
                    statusText = "Lỗi toàn vẹn SHA-256 cho \(pack.displayTitle)"
                    return
                }
            }

            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let localDir = docs.appendingPathComponent("DownloadedPacks", isDirectory: true)
            try? FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
            let localURL = localDir.appendingPathComponent(pack.file)
            if FileManager.default.fileExists(atPath: localURL.path) {
                try FileManager.default.removeItem(at: localURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: localURL)

            WatchSyncService.shared.transferOfflinePack(fileURL: localURL, packId: pack.id, sha256: pack.sha256)
            statusText = "Đã tải xong & đang đẩy \(pack.displayTitle) sang Apple Watch..."
        } catch {
            statusText = "Lỗi tải: \(error.localizedDescription)"
        }
    }
}

@main
struct VietDoCompanionApp: App {
    var body: some Scene {
        WindowGroup {
            CompanionRootView()
        }
    }
}

struct CompanionRootView: View {
    @StateObject private var sync = WatchSyncService.shared
    @StateObject private var downloader = OfflinePackDownloader()

    @State private var query = ""
    @State private var searchResults: [VietnamPlace] = VietnamPlace.featuredVietnamPlaces
    @State private var isSearching = false

    @State private var cdnURLInput = VNMapConfig.cdnBaseURL.absoluteString
    @State private var valhallaURLInput = VNMapConfig.valhallaBaseURL.absoluteString

    var body: some View {
        TabView {
            // Tab 1: Tìm nhanh địa chỉ Việt Nam & Gửi ngay sang Apple Watch
            NavigationStack {
                List {
                    Section {
                        HStack {
                            Image(systemName: sync.isReachable ? "applewatch.radiowaves.left.and.right" : "applewatch.slash")
                                .foregroundColor(sync.isReachable ? .green : .orange)
                            VStack(alignment: .leading) {
                                Text(sync.isReachable ? "Apple Watch đã kết nối" : "Apple Watch đang chờ kết nối")
                                    .font(.headline)
                                Text(sync.lastSyncMessage)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Section("Địa điểm Việt Nam — Chạm để gửi sang đồng hồ") {
                        if isSearching {
                            ProgressView("Đang tìm trên toàn Việt Nam...")
                        } else {
                            ForEach(searchResults) { place in
                                Button {
                                    sync.sendDestinationToWatch(place)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(place.name)
                                                .font(.headline)
                                                .foregroundColor(.primary)
                                            Text(place.address.isEmpty ? place.category : place.address)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(2)
                                        }
                                        Spacer()
                                        Image(systemName: "paperplane.circle.fill")
                                            .font(.title2)
                                            .foregroundColor(.blue)
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle("ViệtĐồ Watch")
                .searchable(text: $query, prompt: "Tìm đường, ngõ, cây xăng, quán ăn VN...")
                .onSubmit(of: .search) {
                    Task {
                        isSearching = true
                        searchResults = await VietnamSearchService.shared.search(query: query, near: nil)
                        isSearching = false
                    }
                }
            }
            .tabItem {
                Label("Gửi Watch", systemImage: "paperplane.fill")
            }

            // Tab 2: Quản lý & Tải gói Bản đồ Offline toàn Việt Nam
            NavigationStack {
                List {
                    Section("Trạng thái kho bản đồ Offline") {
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
                                    VStack(alignment: .leading) {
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
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Bản đồ Offline")
            }
            .tabItem {
                Label("Offline VN", systemImage: "arrow.down.circle.fill")
            }

            // Tab 3: Cấu hình Máy chủ R2 & Valhalla riêng
            NavigationStack {
                Form {
                    Section("Máy chủ Định tuyến Valhalla (Xe máy / Ô tô VN)") {
                        TextField("https://valhalla1.openstreetmap.de", text: $valhallaURLInput)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    Section("Kho lưu trữ Gói Offline (Cloudflare R2)") {
                        TextField("https://pub-vietdowatch.r2.dev/latest", text: $cdnURLInput)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    Section {
                        Button("Lưu cấu hình máy chủ") {
                            UserDefaults.standard.set(valhallaURLInput, forKey: "vnmap_valhalla_url")
                            UserDefaults.standard.set(cdnURLInput, forKey: "vnmap_cdn_base_url")
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Section("Thông tin bản đồ") {
                        LabeledContent("Phạm vi", value: "Toàn quốc Việt Nam")
                        LabeledContent("Chủ quyền biển đảo", value: "Hoàng Sa & Trường Sa (Việt Nam)")
                        LabeledContent("Hỗ trợ", value: "watchOS 10+ • iOS 17+")
                    }
                }
                .navigationTitle("Cài đặt")
            }
            .tabItem {
                Label("Cài đặt", systemImage: "gearshape.fill")
            }
        }
    }
}
