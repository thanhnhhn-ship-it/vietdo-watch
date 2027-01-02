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

    @State private var selectedTab: Int = 1
    @State private var sharedRoute: ComputedRoute?

    @State private var query = ""
    @State private var selectedMode: TravelMode = .motorbike
    @State private var searchResults: [VietnamPlace] = VietnamPlace.featuredVietnamPlaces
    @State private var isSearching = false
    @State private var sendingPlaceId: String?
    @State private var isSearchSheetPresented = false

    var body: some View {
        TabView(selection: $selectedTab) {
            // Tab 0: Đồng hồ — Trung tâm điều khiển & Mô phỏng Apple Watch Live HUD (photo-6)
            watchDispatchTab
                .tabItem {
                    Label("Đồng hồ", systemImage: "applewatch.radiowaves.left.and.right")
                }
                .tag(0)

            // Tab 1: Dẫn đường — Bản đồ Toàn Màn Hình Thông Minh & Vệ tinh 2026 (photo-5)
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
                Label("Dẫn đường", systemImage: "map.fill")
            }
            .tag(1)

            // Tab 2: Cài đặt — Toàn bộ cấu hình Bản sắc Việt, Tốc độ QCVN 41, Bản đồ Offline & BariStore (photo-4)
            PhoneSettingsView(
                settingsStore: settingsStore,
                savedStore: savedStore,
                tileProvider: tileProvider,
                sync: sync,
                location: location,
                sdkManager: sdkManager,
                downloader: downloader
            )
            .tabItem {
                Label("Cài đặt", systemImage: "gearshape.fill")
            }
            .badge(updater.hasUpdateAvailable ? "Mới" : nil)
            .tag(2)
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

    // MARK: - Tab 0: Trung tâm Điều khiển Apple Watch (Lấy cảm hứng từ Gnavi photo-6)

    private var watchDispatchTab: some View {
        NavigationStack {
            List {
                // 1. Khung mô phỏng Titanium Apple Watch Live HUD
                Section {
                    appleWatchLivePreviewCard
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Trực quan Apple Watch • \(AppAuthorInfo.appName) v\(AppAuthorInfo.version)")
                }

                // 2. Hai thẻ chức năng lớn hiện đại (photo-6)
                Section {
                    actionCardsRow
                        .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                        .listRowBackground(Color.clear)
                }

                // 3. Cài đặt đồng bộ Apple Watch
                Section("Cài đặt đồng bộ Apple Watch") {
                    Toggle("Tự gửi địa điểm được chia sẻ", isOn: $settingsStore.settings.autoSendRouteToWatch)

                    Picker("Phương tiện dẫn đường", selection: $selectedMode) {
                        ForEach(TravelMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.symbolName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    DisclosureGroup("❓ Cách mở ViệtĐồ trên đồng hồ") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. Mở ứng dụng ViệtĐồ trên Apple Watch từ màn hình chính hoặc Smart Stack.")
                            Text("2. Bạn cũng có thể thêm tiện ích ViệtĐồ vào Mặt đồng hồ (Complication) để kích hoạt 1 chạm.")
                            Text("3. Mọi điểm đến bạn chọn trên iPhone sẽ lập tức đồng bộ sang đồng hồ với rung phản hồi haptic.")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)
                    }
                }

                // 4. Đi nhanh 1 chạm sang Watch
                Section("Đi nhanh 1 chạm sang Watch") {
                    if let home = savedStore.homePlace {
                        watchPlaceRow(home, icon: "house.fill", iconColor: .green)
                    }
                    if let work = savedStore.workPlace {
                        watchPlaceRow(work, icon: "building.2.fill", iconColor: .blue)
                    }
                    if let parked = savedStore.parkedLocation {
                        watchPlaceRow(parked, icon: "parkingsign.circle.fill", iconColor: .orange)
                    }
                }

                // 5. Lịch sử gần đây
                if !savedStore.recentPlaces.isEmpty && query.isEmpty {
                    Section("Gần đây") {
                        ForEach(savedStore.recentPlaces.prefix(5)) { place in
                            watchPlaceRow(place, icon: "clock.arrow.circlepath", iconColor: .orange)
                        }
                    }
                }

                // 6. Danh sách tìm kiếm & địa điểm gợi ý
                Section("Chạm để tính đường & phát thẳng sang Apple Watch") {
                    if isSearching {
                        ProgressView("Đang tìm trên toàn Việt Nam...")
                    } else {
                        ForEach(searchResults.prefix(8)) { place in
                            watchPlaceRow(place, icon: "arrow.triangle.turn.up.right.diamond.fill", iconColor: .green)
                        }
                    }
                }
            }
            .navigationTitle("Đồng hồ")
            .searchable(text: $query, prompt: "Tìm đường, ngõ, cây xăng, quán ăn VN...")
            .onSubmit(of: .search) {
                performSearchForWatch()
            }
        }
    }

    // MARK: - Khung mô phỏng Titanium Apple Watch Live Preview Card (photo-6)

    private var appleWatchLivePreviewCard: some View {
        VStack(spacing: 8) {
            // Thanh trạng thái đỉnh đồng hồ
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(sync.isReachable ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(sync.isReachable ? "Đã kết nối Apple Watch" : "Chờ mở Watch")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(sync.isReachable ? .green : .orange)
                }
                Spacer()
                Text("12:45")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
            }

            // Cụm hiển thị Tốc độ & Biển P.127
            HStack(alignment: .center, spacing: 14) {
                // Biển P.127 chuẩn QCVN 41
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 48, height: 48)
                        .overlay(Circle().stroke(Color.red, lineWidth: 5.5))
                    Text(sharedRoute != nil ? "50" : "60")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundColor(.black)
                }

                // Tốc độ GPS thời gian thực
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(format: "%.0f", location.hasFix ? location.speedKmh : 38))
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundColor(location.speedKmh > 50 ? .yellow : .white)
                        Text(settingsStore.settings.distanceUnit == .imperial ? "mph" : "km/h")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    Text(location.hasFix ? "GPS chuẩn xác" : "Mô phỏng tốc độ")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.6))
                }

                Spacer()
            }
            .padding(.vertical, 2)

            // Thẻ chỉ dẫn rẽ kế tiếp
            HStack(spacing: 10) {
                Image(systemName: "arrow.turn.up.right")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.green)
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(sharedRoute?.steps.first?.instruction ?? "150m Rẽ phải")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(sharedRoute?.destination.name ?? "Phố Đinh Tiên Hoàng")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(9)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))

            // Thanh tiến độ & thời gian đến dự kiến ETA
            HStack {
                Label(sharedRoute != nil ? "4.2 km" : "Sẵn sàng", systemImage: "figure.walk")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Text("Dự kiến 12:58 • 13 phút")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.green)
            }
            .padding(.top, 2)
        }
        .padding(15)
        .background(
            LinearGradient(
                colors: [Color(white: 0.16), Color(white: 0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color(white: 0.55), Color(white: 0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 3.5
                )
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
    }

    // MARK: - Hai thẻ chức năng lớn hiện đại (photo-6)

    private var actionCardsRow: some View {
        HStack(spacing: 12) {
            // Card 1: Tìm điểm đến
            Button {
                PhoneHaptics.light()
                selectedTab = 1 // Chuyển sang Bản đồ để tìm kiếm trực quan
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "magnifyingglass.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tìm điểm đến")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("Phát lộ trình sang Watch")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
            }
            .buttonStyle(.plain)

            // Card 2: Tùy chỉnh giao diện
            Button {
                PhoneHaptics.light()
                selectedTab = 2 // Chuyển sang Cài đặt
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tùy chỉnh giao diện")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Text("Bản sắc Việt & HUD")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    private func performSearchForWatch() {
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
