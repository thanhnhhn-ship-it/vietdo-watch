import SwiftUI
import CoreLocation
import WatchKit

@main
struct VietDoWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchRootView()
        }
    }
}

/// Hỗ trợ cử chỉ Double Tap (Chạm hai ngón tay) trên Apple Watch Series 9/10 & Ultra 2+ (watchOS 11+).
struct WatchDoubleTapModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 11.0, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}

struct WatchRootView: View {
    @StateObject private var tileProvider = VietnamTileProvider()
    @StateObject private var locationManager = WatchLocationManager()
    @StateObject private var syncService = WatchSyncService.shared
    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @ObservedObject private var settingsStore = AppSettingsStore.shared
    @ObservedObject private var alwaysOn = WatchAlwaysOnSessionManager.shared
    @ObservedObject private var roadIntelService = WatchRoadIntelService.shared
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var mapCenter: CLLocationCoordinate2D = WebMercator.defaultCenter
    @State private var zoomLevel: Double = 15.6
    @State private var theme: MapTheme = .vectorNative
    @State private var is3DMode: Bool = true
    @State private var isLowBatteryMode: Bool = false
    @State private var lastOverspeedAlertTime: Date = .distantPast

    @State private var showVoice = false
    @State private var showFavorites = false
    @State private var showSearch = false
    @State private var showLayers = false
    @State private var selectedPlace: VietnamPlace?
    @State private var activeRoute: ComputedRoute?
    @State private var watchToast: String?
    @State private var selectedWatchTab: Int = 0

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    private var activeSpeedLimit: Int {
        let limit = roadIntelService.effectiveSpeedLimit(for: settingsStore.settings.defaultTravelMode)
        return limit > 0 ? limit : 50
    }

    private var isOverspeed: Bool {
        Int(locationManager.speedKmh.rounded()) > activeSpeedLimit + 3
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if let route = activeRoute {
                    ActiveNavigationView(
                        route: route,
                        tileProvider: tileProvider,
                        locationManager: locationManager,
                        theme: theme,
                        isLowBatteryMode: isLowBatteryMode,
                        onStop: {
                            activeRoute = nil
                        }
                    )
                    .transition(.opacity)
                } else if isLuminanceReduced {
                    alwaysOnExploreOLED
                } else {
                    TabView(selection: $selectedWatchTab) {
                        watchMotoHUDTab
                            .tag(0)
                        watchMapTab
                            .tag(1)
                        NavigationStack {
                            watchVoiceTab
                        }
                        .tag(2)
                        NavigationStack {
                            watchUtilitiesTab
                        }
                        .tag(3)
                    }
                    .tabViewStyle(.page)

                    if let toast = watchToast {
                        VStack {
                            Spacer()
                            Text(toast)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(vnGold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.92))
                                .overlay(Capsule().stroke(vnGold.opacity(0.6), lineWidth: 0.8))
                                .clipShape(Capsule())
                                .padding(.bottom, 6)
                        }
                        .zIndex(200)
                        .transition(.opacity)
                    }
                }
            }
            .sheet(isPresented: $showVoice) {
                NavigationStack {
                    watchVoiceTab
                }
            }
            .sheet(isPresented: $showFavorites) {
                NavigationStack {
                    watchUtilitiesTab
                }
            }
            .sheet(isPresented: $showSearch) {
                NavigationStack {
                    WatchSearchView(userLocation: locationManager.currentCoordinate) { place in
                        showSearch = false
                        selectedPlace = place
                        mapCenter = place.coordinate
                        zoomLevel = 15.8
                    }
                }
            }
            .sheet(isPresented: $showLayers) {
                NavigationStack {
                    OfflineAndLayersView(
                        theme: $theme,
                        tileProvider: tileProvider,
                        currentLocation: locationManager.currentCoordinate
                    ) { coord, zoom in
                        mapCenter = coord
                        zoomLevel = zoom
                        showLayers = false
                    }
                }
            }
            .sheet(item: $selectedPlace) { place in
                NavigationStack {
                    WatchRouteSelectionView(
                        origin: locationManager.currentCoordinate,
                        destination: place
                    ) { computed in
                        selectedPlace = nil
                        activeRoute = computed
                    }
                }
            }
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onAppear {
            theme = settingsStore.settings.watchMapTheme
            locationManager.requestPermissionAndStart()
            alwaysOn.startIfNeeded()
            checkBatteryAndNightTheme()
            roadIntelService.refreshIfNeeded(at: locationManager.hasGPSFix ? locationManager.currentCoordinate : mapCenter)
            consumePendingQuickAction()

            let provider = tileProvider
            syncService.onOfflinePackInstalled = { [weak provider] in
                provider?.reloadOfflinePacks()
            }
        }
        .onChange(of: locationManager.currentCoordinate.latitude) { _, _ in
            roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate)
            checkOverspeedAlert()
            checkBatteryAndNightTheme()
        }
        .onChange(of: roadIntelService.roadIntel) { _, intel in
            if let intel {
                UserDefaults.standard.set(intel.roadName, forKey: "vietdo_widget_road_name")
                UserDefaults.standard.set(activeSpeedLimit, forKey: "vietdo_widget_speed_limit")
            }
        }
        .onChange(of: syncService.receivedDestination) { _, newPlace in
            if let place = newPlace {
                WKInterfaceDevice.current().play(.notification)
                selectedPlace = place
                mapCenter = place.coordinate
            }
        }
        .onChange(of: syncService.receivedRoute) { _, newRoute in
            if let route = newRoute {
                WKInterfaceDevice.current().play(.start)
                showVoice = false
                showFavorites = false
                showSearch = false
                showLayers = false
                selectedPlace = nil
                activeRoute = route
            }
        }
        .onChange(of: settingsStore.settings.watchMapTheme) { _, newTheme in
            theme = newTheme
        }
    }

    // MARK: - 4 Tab Chuẩn Apple Watch v8.2 Đồng Bộ với Trình Giả Lập iPhone & Cloud Run
    // Tab 0: Lái xe (Moto HUD 0.5s buồng lái xe máy / ô tô)
    // Tab 1: Bản đồ (Bản đồ 3D toàn màn hình, 3D/2D, Vệ tinh Copernicus 2026)
    // Tab 2: Giọng nói (Ra lệnh tiếng Việt rảnh tay)
    // Tab 3: Tiện ích (Nhà riêng, Cơ quan, 🅿️ Đỗ xe, Hay đến ★ & Cứu hộ SOS)

    // MARK: - TAB 0: LÁI XE (MOTO HUD BUỒNG LÁI 0.5s)
    private var watchMotoHUDTab: some View {
        ScrollView {
            VStack(spacing: 5) {
                // 1. Dải trạng thái / cảnh báo trên cùng
                if let nearest = roadIntelService.nearestAlert(from: locationManager.hasGPSFix ? locationManager.currentCoordinate : mapCenter) {
                    HStack(spacing: 4) {
                        Text(nearest.alert.signCode)
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(vnGold)
                            .cornerRadius(4)
                        Text("\(Int(nearest.distance))m • \(nearest.alert.title)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.85))
                    .overlay(Capsule().stroke(vnGold.opacity(0.6), lineWidth: 0.8))
                    .clipShape(Capsule())
                } else if isOverspeed {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5))
                            .foregroundColor(vnGold)
                        Text("VƯỢT TỐC ĐỘ: \(Int(locationManager.speedKmh.rounded())) / \(activeSpeedLimit) km/h")
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(vnCrimson)
                    .clipShape(Capsule())
                } else {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(alwaysOn.keepAwakeEnabled ? Color.green : Color.blue)
                            .frame(width: 5, height: 5)
                        Text("BUỒNG LÁI HUD 0.5s")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .foregroundColor(vnGold)
                        Spacer()
                        Text(Date.now, style: .time)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }

                // 2. Khối Glance HUD trung tâm
                let currentSpeed = Int(locationManager.speedKmh.rounded())
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(vnCrimson)
                            .frame(width: 42, height: 42)
                        Circle()
                            .stroke(vnGold, lineWidth: 1.5)
                            .frame(width: 42, height: 42)
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(vnGold)
                            .rotationEffect(.degrees(locationManager.headingDegrees))
                    }
                    .shadow(color: vnCrimson.opacity(0.6), radius: 4)

                    VStack(alignment: .leading, spacing: -2) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(currentSpeed)")
                                .font(.system(size: 27, weight: .heavy, design: .rounded))
                                .foregroundColor(isOverspeed ? vnGold : .white)
                            Text("km/h")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.8))
                        }

                        // Sơ đồ làn đường 3 làn (↖ ↑ ↗) & chỉ dẫn
                        HStack(spacing: 4) {
                            Text("↖")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.gray.opacity(0.8))
                            Text("↑")
                                .font(.system(size: 12, weight: .black))
                                .foregroundColor(vnGold)
                            Text("↗")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.gray.opacity(0.8))
                            Text("Làn xe máy bên phải")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.88))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(vnGold.opacity(0.4), lineWidth: 1))
                .cornerRadius(14)

                // 3. Tên đường hiện tại
                HStack(spacing: 4) {
                    Image(systemName: "road.lanes")
                        .font(.system(size: 9.5))
                        .foregroundColor(vnGold)
                    Text(roadIntelService.roadIntel?.roadName ?? "Đang định vị tuyến đường...")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 6)

                // 4. Lưới 4 nút thao tác nhanh 1 chạm (Quick Actions 2x2)
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            if let home = savedStore.homePlace {
                                startQuickRoute(to: home)
                            } else {
                                savedStore.setHome(coordinate: locationManager.currentCoordinate)
                                syncSavedToPhone()
                                flashToast("Đã lưu vị trí Nhà riêng")
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "house.fill")
                                    .foregroundColor(.green)
                                    .font(.system(size: 11))
                                Text(savedStore.homePlace != nil ? "Về Nhà" : "Lưu Nhà")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(Color.green.opacity(0.24))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.green.opacity(0.5), lineWidth: 0.8))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            if let work = savedStore.workPlace {
                                startQuickRoute(to: work)
                            } else {
                                savedStore.setWork(coordinate: locationManager.currentCoordinate)
                                syncSavedToPhone()
                                flashToast("Đã lưu vị trí Cơ quan")
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "building.2.fill")
                                    .foregroundColor(.cyan)
                                    .font(.system(size: 11))
                                Text(savedStore.workPlace != nil ? "Đi Làm" : "Lưu C.Q")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(Color.cyan.opacity(0.24))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cyan.opacity(0.5), lineWidth: 0.8))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 4) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            if let parked = savedStore.parkedLocation {
                                startQuickRoute(to: parked)
                            } else {
                                let saved = savedStore.saveParkedLocation(coordinate: locationManager.currentCoordinate)
                                UserDefaults.standard.set("🅿️ \(saved.name)", forKey: "vietdo_widget_parked_label")
                                syncSavedToPhone()
                                flashToast("Đã ghim 🅿️ chỗ đỗ xe")
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "parkingsign.circle.fill")
                                    .foregroundColor(.orange)
                                    .font(.system(size: 11))
                                Text(savedStore.parkedLocation != nil ? "Tìm Xe 🅿️" : "Ghim Xe")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(Color.orange.opacity(0.24))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.5), lineWidth: 0.8))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            selectedWatchTab = 1
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "map.fill")
                                    .foregroundColor(vnGold)
                                    .font(.system(size: 11))
                                Text("Bản Đồ 3D")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(vnCrimson.opacity(0.4))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(vnGold.opacity(0.6), lineWidth: 0.8))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 5. Thanh đáy: Biển báo P.127 + Độ cao DEM + La bàn độ
                HStack(spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 21, height: 21)
                        Circle()
                            .stroke(Color(red: 0.85, green: 0.12, blue: 0.09), lineWidth: 2.3)
                            .frame(width: 21, height: 21)
                        Text("\(activeSpeedLimit)")
                            .font(.system(size: activeSpeedLimit >= 100 ? 7 : 8.5, weight: .heavy, design: .rounded))
                            .foregroundColor(.black)
                    }

                    if locationManager.hasGPSFix {
                        HStack(spacing: 2) {
                            Text("⛰️ \(Int(locationManager.altitudeMeters.rounded()))m")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.8))
                        .cornerRadius(5)

                        HStack(spacing: 2) {
                            Text("🧭 \(Int(locationManager.headingDegrees.rounded()))°")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundColor(vnGold)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.8))
                        .cornerRadius(5)
                    }

                    Spacer()

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        selectedWatchTab = 2
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 25, height: 25)
                            .background(vnCrimson)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.top, 1)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    // MARK: - TAB 1: BẢN ĐỒ 3D TOÀN MÀN HÌNH
    private var watchMapTab: some View {
        ZStack {
            WatchMapCanvasView(
                tileProvider: tileProvider,
                center: $mapCenter,
                zoomLevel: $zoomLevel,
                theme: theme,
                userLocation: locationManager.hasGPSFix ? locationManager.currentCoordinate : nil,
                userHeading: locationManager.headingDegrees,
                destination: selectedPlace,
                interactive: true,
                is3DMode: is3DMode && !isLowBatteryMode
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Thanh điều khiển trên đỉnh
                HStack(spacing: 4) {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        selectedWatchTab = 2
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(vnCrimson)
                            .overlay(Circle().stroke(vnGold, lineWidth: 1.2))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        WKInterfaceDevice.current().play(.directionUp)
                        is3DMode.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(isLowBatteryMode ? Color.orange : (alwaysOn.keepAwakeEnabled ? Color.green : Color.gray))
                                .frame(width: 5, height: 5)
                            Text(isLowBatteryMode ? "PIN" : (is3DMode ? "3D" : "2D"))
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                .foregroundColor(is3DMode ? vnGold : .white)
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 26)
                        .background(Color.black.opacity(0.85))
                        .overlay(Capsule().stroke(vnGold.opacity(is3DMode ? 0.7 : 0.25), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        selectedWatchTab = 0
                    } label: {
                        Image(systemName: "gauge.with.needle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(vnGold)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.85))
                            .overlay(Circle().stroke(vnGold.opacity(0.6), lineWidth: 1))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)

                if let nearest = roadIntelService.nearestAlert(from: locationManager.hasGPSFix ? locationManager.currentCoordinate : mapCenter) {
                    HStack(spacing: 4) {
                        Text(nearest.alert.signCode)
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(vnGold)
                            .cornerRadius(3)
                        Text("\(Int(nearest.distance))m • \(nearest.alert.title)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.84))
                    .overlay(Capsule().stroke(vnGold.opacity(0.45), lineWidth: 0.8))
                    .clipShape(Capsule())
                    .padding(.top, 2)
                }

                Spacer()

                HStack(alignment: .bottom, spacing: 4) {
                    let currentSpeed = Int(locationManager.speedKmh.rounded())
                    HStack(spacing: 4) {
                        ZStack {
                            Circle().fill(Color.white).frame(width: 21, height: 21)
                            Circle().stroke(Color(red: 0.85, green: 0.12, blue: 0.09), lineWidth: 2.3).frame(width: 21, height: 21)
                            Text("\(activeSpeedLimit)")
                                .font(.system(size: activeSpeedLimit >= 100 ? 7 : 8.5, weight: .heavy, design: .rounded))
                                .foregroundColor(.black)
                        }
                        Text("\(currentSpeed)")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundColor(isOverspeed ? vnGold : .white)
                        Text("km/h")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(isOverspeed ? vnCrimson.opacity(0.96) : Color.black.opacity(0.86))
                    .overlay(Capsule().stroke(vnGold.opacity(isOverspeed ? 0.95 : 0.45), lineWidth: 0.8))
                    .clipShape(Capsule())

                    Spacer()

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        showLayers = true
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.85))
                            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 1))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        if locationManager.hasGPSFix {
                            mapCenter = locationManager.currentCoordinate
                            zoomLevel = max(zoomLevel, 16.0)
                            roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate, force: true)
                        } else {
                            locationManager.requestPermissionAndStart()
                        }
                    } label: {
                        Image(systemName: locationManager.hasGPSFix ? "location.fill" : "location")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(vnCrimson.opacity(0.94))
                            .overlay(Circle().stroke(vnGold.opacity(0.7), lineWidth: 1))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: - TAB 2: GIỌNG NÓI TIẾNG VIỆT
    private var watchVoiceTab: some View {
        WatchVoiceCommandView(
            userLocation: locationManager.hasGPSFix ? locationManager.currentCoordinate : mapCenter,
            onSelectPlace: { place in
                showVoice = false
                startQuickRoute(to: place)
            },
            onToggle3D: {
                is3DMode.toggle()
                showVoice = false
                flashToast(is3DMode ? "Đã bật 3D nổi khối" : "Đã chuyển 2D")
            },
            onSavedFavorite: { place in
                showVoice = false
                syncSavedToPhone()
                flashToast("Đã lưu ★ \(place.name)")
            }
        )
    }

    // MARK: - TAB 3: TIỆN ÍCH & ĐỖ XE
    private var watchUtilitiesTab: some View {
        WatchSavedPlacesView(
            userLocation: locationManager.hasGPSFix ? locationManager.currentCoordinate : mapCenter,
            onSelectPlace: { place in
                showFavorites = false
                selectedPlace = place
                mapCenter = place.coordinate
                zoomLevel = 16.0
                selectedWatchTab = 1
            },
            onOpenSearch: {
                showFavorites = false
                showSearch = true
            },
            onFeedback: { msg in
                syncSavedToPhone()
                flashToast(msg)
            }
        )
    }

    // MARK: - Màn hình Luôn sáng (Always-On OLED) khi hạ cổ tay: hiển thị tốc độ P.127 động & hướng đi
    private var alwaysOnExploreOLED: some View {
        TimelineView(.periodic(from: .now, by: 2.0)) { _ in
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text("VIỆTĐỒ 3D • LUÔN SÁNG")
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundColor(vnGold)
                }

                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(vnGold)
                    .rotationEffect(.degrees(locationManager.headingDegrees))

                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 28, height: 28)
                        Circle().stroke(Color.red, lineWidth: 3).frame(width: 28, height: 28)
                        Text("\(activeSpeedLimit)")
                            .font(.system(size: activeSpeedLimit >= 100 ? 9 : 11, weight: .heavy))
                            .foregroundColor(.black)
                    }
                    Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(isOverspeed ? .red : .white)
                }

                Text(roadIntelService.roadIntel?.roadName ?? "Nâng cổ tay để xem bản đồ 3D")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    private func checkOverspeedAlert() {
        guard isOverspeed, Date().timeIntervalSince(lastOverspeedAlertTime) > 12 else { return }
        lastOverspeedAlertTime = Date()
        HapticTurnEngine.shared.playOverspeedAlert()
        VietnameseVoiceGuide.shared.speak(
            "Cảnh báo! Vượt quá giới hạn \(activeSpeedLimit) ki lô mét trên giờ. Vui lòng giảm tốc độ."
        )
    }

    private func checkBatteryAndNightTheme() {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        if level >= 0 && level < 0.15 && !isLowBatteryMode {
            isLowBatteryMode = true
            flashToast("⚡ Pin dưới 15%: Bật tiết kiệm pin")
        } else if level >= 0.20 && isLowBatteryMode {
            isLowBatteryMode = false
        }
    }

    private func consumePendingQuickAction() {
        guard let action = UserDefaults.standard.string(forKey: VietDoQuickActionKey.pendingActionDefaultsKey) else { return }
        UserDefaults.standard.removeObject(forKey: VietDoQuickActionKey.pendingActionDefaultsKey)
        switch action {
        case "go_home":
            if let home = savedStore.homePlace { startQuickRoute(to: home) }
        case "go_work":
            if let work = savedStore.workPlace { startQuickRoute(to: work) }
        case "park_here":
            let saved = savedStore.saveParkedLocation(coordinate: locationManager.currentCoordinate)
            UserDefaults.standard.set("🅿️ \(saved.name)", forKey: "vietdo_widget_parked_label")
            syncSavedToPhone()
            flashToast("Đã ghim 🅿️ vị trí đỗ xe")
        default:
            break
        }
    }

    private func handleDeepLink(_ url: URL) {
        switch url.host {
        case "home":
            if let home = savedStore.homePlace { startQuickRoute(to: home) }
        case "work":
            if let work = savedStore.workPlace { startQuickRoute(to: work) }
        case "voice":
            selectedWatchTab = 2
        case "park":
            let saved = savedStore.saveParkedLocation(coordinate: locationManager.currentCoordinate)
            UserDefaults.standard.set("🅿️ \(saved.name)", forKey: "vietdo_widget_parked_label")
            syncSavedToPhone()
            flashToast("Đã ghim 🅿️ vị trí đỗ xe")
        default:
            break
        }
    }

    private func syncSavedToPhone() {
        syncService.syncSavedPlacesTwoWay(
            home: savedStore.homePlace,
            work: savedStore.workPlace,
            favorites: savedStore.favoritePlaces,
            parked: savedStore.parkedLocation
        )
    }

    private func startQuickRoute(to place: VietnamPlace) {
        selectedPlace = place
        mapCenter = place.coordinate
        zoomLevel = 16.0
        flashToast("Đi tới \(place.name)")
    }

    private func flashToast(_ msg: String) {
        withAnimation { watchToast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if watchToast == msg {
                withAnimation { watchToast = nil }
            }
        }
    }
}
