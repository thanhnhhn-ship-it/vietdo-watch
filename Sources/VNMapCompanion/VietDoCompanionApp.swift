import SwiftUI
import CoreLocation
import UIKit

/// Quản lý GPS thời gian thực cho ứng dụng iPhone (hỗ trợ tốc độ, hướng di chuyển & dẫn đường trực tiếp).
@MainActor
final class PhoneLocationManager: NSObject, ObservableObject {
    @Published var currentCoordinate: CLLocationCoordinate2D = WebMercator.defaultCenter
    @Published var headingDegrees: Double = 0.0
    @Published var speedKmh: Double = 0.0
    @Published var hasFix = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 3
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }
}

extension PhoneLocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0 else { return }
        let coord = latest.coordinate
        let speed = max(0, latest.speed * 3.6)
        let course = latest.course >= 0 ? latest.course : nil
        Task { @MainActor in
            self.currentCoordinate = coord
            self.speedKmh = speed
            if let course {
                self.headingDegrees = course
            }
            self.hasFix = true
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let deg = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard deg >= 0 else { return }
        Task { @MainActor in
            self.headingDegrees = deg
        }
    }
}

/// AppDelegate khởi tạo Google Maps SDK for iOS sớm ngay khi mở ứng dụng (kèm Usage Attribution ID).
final class CompanionAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Task { @MainActor in
            let apiKey = AppSettingsStore.shared.effectiveGoogleMapsAPIKey
            if !apiKey.isEmpty {
                GoogleMapsSDKManager.shared.configureIfPossible(apiKey: apiKey)
            }
        }
        return true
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
    @UIApplicationDelegateAdaptor(CompanionAppDelegate.self) private var appDelegate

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
    @StateObject private var tileProvider = VietnamTileProvider()
    @ObservedObject private var settingsStore = AppSettingsStore.shared
    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @ObservedObject private var sdkManager = GoogleMapsSDKManager.shared
    @ObservedObject private var updater = AppUpdateService.shared

    @State private var selectedTab: Int = 0
    @State private var sharedRoute: ComputedRoute?

    @State private var query = ""
    @State private var selectedMode: TravelMode = .motorbike
    @State private var searchResults: [VietnamPlace] = VietnamPlace.featuredVietnamPlaces
    @State private var isSearching = false
    @State private var sendingPlaceId: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            // Tab 0: Bản đồ Thông minh Toàn Màn Hình ngay trên iPhone!
            PhoneMapView(
                location: location,
                tileProvider: tileProvider,
                sync: sync,
                settingsStore: settingsStore,
                savedStore: savedStore,
                sdkManager: sdkManager,
                selectedTab: $selectedTab,
                sharedRoute: $sharedRoute
            )
            .tabItem {
                Label("Bản đồ", systemImage: "map.fill")
            }
            .tag(0)

            // Tab 1: G-Nav Watch — Phát nhanh lộ trình & địa điểm sang Apple Watch
            watchDispatchTab
                .tabItem {
                    Label("G-Nav Watch", systemImage: "applewatch.radiowaves.left.and.right")
                }
                .tag(1)

            // Tab 2: Quản lý & Tải gói Bản đồ Offline toàn Việt Nam
            offlinePacksTab
                .tabItem {
                    Label("Offline VN", systemImage: "arrow.down.circle.fill")
                }
                .tag(2)

            // Tab 3: Cài đặt chi tiết ứng dụng & Cập nhật không cần PC
            PhoneSettingsView(
                settingsStore: settingsStore,
                savedStore: savedStore,
                tileProvider: tileProvider,
                sync: sync,
                location: location,
                sdkManager: sdkManager
            )
            .tabItem {
                Label("Cài đặt", systemImage: "gearshape.fill")
            }
            .badge(updater.hasUpdateAvailable ? "Mới" : nil)
            .tag(3)
        }
        .onAppear {
            location.start()
            selectedMode = settingsStore.settings.defaultTravelMode
            if settingsStore.hasGoogleMapsAPIKey {
                sdkManager.configureIfPossible(apiKey: settingsStore.effectiveGoogleMapsAPIKey)
            }
            Task {
                await updater.checkForUpdates(silent: true)
            }
        }
    }

    // MARK: - Tab 1: G-Nav Watch Hub

    private var watchDispatchTab: some View {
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

                // Đi nhanh Nhà riêng / Cơ quan
                if savedStore.homePlace != nil || savedStore.workPlace != nil {
                    Section("Đi nhanh 1 chạm sang Watch") {
                        if let home = savedStore.homePlace {
                            watchPlaceRow(home, icon: "house.fill", iconColor: .green)
                        }
                        if let work = savedStore.workPlace {
                            watchPlaceRow(work, icon: "building.2.fill", iconColor: .blue)
                        }
                    }
                }

                // Lịch sử gần đây
                if !savedStore.recentPlaces.isEmpty && query.isEmpty {
                    Section("Gần đây") {
                        ForEach(savedStore.recentPlaces.prefix(5)) { place in
                            watchPlaceRow(place, icon: "clock.arrow.circlepath", iconColor: .orange)
                        }
                    }
                }

                Section("Chạm để tính đường & phát thẳng sang Apple Watch") {
                    if isSearching {
                        ProgressView("Đang tìm trên toàn Việt Nam...")
                    } else {
                        ForEach(searchResults) { place in
                            watchPlaceRow(place, icon: "arrow.triangle.turn.up.right.diamond.fill", iconColor: .green)
                        }
                    }
                }
            }
            .navigationTitle("G-Nav Watch")
            .searchable(text: $query, prompt: "Tìm đường, ngõ, cây xăng, quán ăn VN...")
            .onSubmit(of: .search) {
                Task {
                    isSearching = true
                    let apiKey = settingsStore.effectiveGoogleMapsAPIKey
                    if settingsStore.settings.mapEngine == .googleMaps && !apiKey.isEmpty,
                       let googleHits = try? await GooglePlacesService.shared.searchText(
                           query: query,
                           near: location.currentCoordinate,
                           languageCode: settingsStore.settings.voiceLanguage == .vietnamese ? "vi" : "en",
                           apiKey: apiKey
                       ),
                       !googleHits.isEmpty {
                        searchResults = googleHits
                    } else {
                        searchResults = await VietnamSearchService.shared.search(query: query, near: location.currentCoordinate)
                    }
                    isSearching = false
                }
            }
        }
    }

    private func watchPlaceRow(_ place: VietnamPlace, icon: String, iconColor: Color) -> some View {
        HStack {
            Button {
                startGNavOnWatch(to: place)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .foregroundColor(iconColor)
                        .frame(width: 24)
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
                        Image(systemName: "applewatch.radiowaves.left.and.right")
                            .foregroundColor(.blue)
                    }
                }
            }
            .disabled(sendingPlaceId != nil)
        }
    }

    // MARK: - Tab 2: Offline Packs

    private var offlinePacksTab: some View {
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
    }

    /// Tính lộ trình thông minh trên iPhone, hiển thị lên Bản đồ iPhone và phát thẳng sang Apple Watch!
    private func startGNavOnWatch(to place: VietnamPlace) {
        sendingPlaceId = place.id
        savedStore.addRecent(place)
        Task {
            let outcome = await SmartRouteEngine.shared.computeRoute(
                from: location.currentCoordinate,
                to: place,
                mode: selectedMode
            )
            sharedRoute = outcome.route
            sync.sendRouteToWatch(outcome.route)
            PhoneHaptics.success()
            sendingPlaceId = nil
        }
    }
}
