import SwiftUI
import CoreLocation

@MainActor
final class PhoneLocationManager: NSObject, ObservableObject {
    @Published var currentCoordinate: CLLocationCoordinate2D = WebMercator.defaultCenter
    @Published var hasFix = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }
}

extension PhoneLocationManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let coord = latest.coordinate
        Task { @MainActor in
            self.currentCoordinate = coord
            self.hasFix = true
        }
    }
}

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
    @StateObject private var location = PhoneLocationManager()

    @State private var query = ""
    @State private var selectedMode: TravelMode = .motorbike
    @State private var searchResults: [VietnamPlace] = VietnamPlace.featuredVietnamPlaces
    @State private var isSearching = false
    @State private var sendingPlaceId: String?

    @State private var cdnURLInput = VNMapConfig.cdnBaseURL.absoluteString
    @State private var valhallaURLInput = VNMapConfig.valhallaBaseURL.absoluteString

    var body: some View {
        TabView {
            // Tab 1: Chuẩn G Navigation — Tính tuyến trên iPhone & phát trực tiếp sang Apple Watch
            NavigationStack {
                List {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: sync.isReachable ? "applewatch.radiowaves.left.and.right" : "applewatch")
                                .font(.title2)
                                .foregroundColor(sync.isReachable ? .green : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sync.isReachable ? "Apple Watch đã sẵn sàng" : "Mở ViệtĐồ trên Watch để đồng bộ nhanh")
                                    .font(.headline)
                                Text(sync.lastSyncMessage)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Picker("Phương tiện dẫn đường", selection: $selectedMode) {
                            ForEach(TravelMode.allCases) { mode in
                                Label(mode.displayName, systemImage: mode.symbolName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("\(AppAuthorInfo.appName) v\(AppAuthorInfo.version) • \(AppAuthorInfo.fullCredit)")
                    }

                    Section("Chạm 1 lần để phát lộ trình dẫn đường thẳng sang Apple Watch") {
                        if isSearching {
                            ProgressView("Đang tìm trên toàn Việt Nam...")
                        } else {
                            ForEach(searchResults) { place in
                                Button {
                                    startGNavOnWatch(to: place)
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
                                        if sendingPlaceId == place.id {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                                .font(.title2)
                                                .foregroundColor(.green)
                                        }
                                    }
                                }
                                .disabled(sendingPlaceId != nil)
                            }
                        }
                    }
                }
                .navigationTitle(AppAuthorInfo.appName)
                .searchable(text: $query, prompt: "Tìm đường, ngõ, cây xăng, quán ăn VN...")
                .onSubmit(of: .search) {
                    Task {
                        isSearching = true
                        searchResults = await VietnamSearchService.shared.search(query: query, near: location.currentCoordinate)
                        isSearching = false
                    }
                }
                .onAppear {
                    location.start()
                }
            }
            .tabItem {
                Label("G-Nav Watch", systemImage: "location.north.circle.fill")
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

            // Tab 3: Cài đặt & Ghi nhận Tác giả
            NavigationStack {
                Form {
                    Section("Tác giả & Bản quyền") {
                        LabeledContent("Ứng dụng", value: "\(AppAuthorInfo.appName) v\(AppAuthorInfo.version)")
                        LabeledContent("Tác giả", value: AppAuthorInfo.authorName)
                        LabeledContent("Đơn vị", value: AppAuthorInfo.organization)
                        LabeledContent("Chủ quyền biển đảo", value: "Hoàng Sa & Trường Sa (VN)")
                    }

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
                }
                .navigationTitle("Cài đặt")
            }
            .tabItem {
                Label("Cài đặt", systemImage: "gearshape.fill")
            }
        }
    }

    /// Tính lộ trình hoàn chỉnh bằng Valhalla trên iPhone rồi phát thẳng sang Apple Watch để mở dẫn đường ngay!
    private func startGNavOnWatch(to place: VietnamPlace) {
        sendingPlaceId = place.id
        Task {
            let route = await ValhallaRouteService.shared.computeRoute(
                from: location.currentCoordinate,
                to: place,
                mode: selectedMode
            )
            sync.sendRouteToWatch(route)
            sendingPlaceId = nil
        }
    }
}
