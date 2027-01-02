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

struct WatchRootView: View {
    @StateObject private var tileProvider = VietnamTileProvider()
    @StateObject private var locationManager = WatchLocationManager()
    @StateObject private var syncService = WatchSyncService.shared
    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @ObservedObject private var settingsStore = AppSettingsStore.shared
    @ObservedObject private var alwaysOn = WatchAlwaysOnSessionManager.shared
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var mapCenter: CLLocationCoordinate2D = WebMercator.defaultCenter
    @State private var zoomLevel: Double = 15.6
    @State private var theme: MapTheme = .vectorNative
    @State private var is3DMode: Bool = true

    @State private var showVoice = false
    @State private var showFavorites = false
    @State private var showSearch = false
    @State private var showLayers = false
    @State private var selectedPlace: VietnamPlace?
    @State private var activeRoute: ComputedRoute?
    @State private var watchToast: String?

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    var body: some View {
        NavigationStack {
            ZStack {
                if let route = activeRoute {
                    ActiveNavigationView(
                        route: route,
                        tileProvider: tileProvider,
                        locationManager: locationManager,
                        theme: theme,
                        onStop: {
                            activeRoute = nil
                        }
                    )
                    .transition(.opacity)
                } else if isLuminanceReduced {
                    alwaysOnExploreOLED
                } else {
                    WatchMapCanvasView(
                        tileProvider: tileProvider,
                        center: $mapCenter,
                        zoomLevel: $zoomLevel,
                        theme: theme,
                        userLocation: locationManager.hasGPSFix ? locationManager.currentCoordinate : nil,
                        userHeading: locationManager.headingDegrees,
                        destination: selectedPlace,
                        interactive: true,
                        is3DMode: is3DMode
                    )
                    .ignoresSafeArea()

                    // Lớp điều khiển Apple Watch 3D Bản sắc Việt: Ra lệnh giọng nói • Điểm hay đến ★ • 3D/2D • Luôn sáng • Tốc độ P.127
                    VStack(spacing: 0) {
                        HStack(spacing: 4) {
                            // 1 chạm: Ra lệnh giọng nói tiếng Việt
                            Button {
                                WKInterfaceDevice.current().play(.start)
                                showVoice = true
                            } label: {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(vnCrimson)
                                    .overlay(Circle().stroke(vnGold, lineWidth: 1.4))
                                    .clipShape(Circle())
                                    .shadow(color: vnCrimson.opacity(0.55), radius: 4)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            // Nút chuyển 3D/2D + Chấm xanh Luôn sáng
                            Button {
                                WKInterfaceDevice.current().play(.directionUp)
                                is3DMode.toggle()
                            } label: {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(alwaysOn.keepAwakeEnabled ? Color.green : Color.gray)
                                        .frame(width: 5, height: 5)
                                    Text(is3DMode ? "3D" : "2D")
                                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                                        .foregroundColor(is3DMode ? vnGold : .white)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .background(Color.black.opacity(0.84))
                                .overlay(Capsule().stroke(vnGold.opacity(is3DMode ? 0.7 : 0.25), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            // 1 chạm: Điểm hay đến (Nhà / Cơ quan / Yêu thích + Lưu nhanh)
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                showFavorites = true
                            } label: {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(vnGold)
                                    .frame(width: 36, height: 36)
                                    .background(Color.black.opacity(0.86))
                                    .overlay(Circle().stroke(vnGold.opacity(0.6), lineWidth: 1.2))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)

                        if let toast = watchToast {
                            Text(toast)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(vnGold)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.88))
                                .overlay(Capsule().stroke(vnGold.opacity(0.5), lineWidth: 0.8))
                                .clipShape(Capsule())
                                .padding(.top, 4)
                                .transition(.opacity)
                        }

                        Spacer()

                        HStack(alignment: .bottom, spacing: 5) {
                            // Cụm Biển tốc độ P.127 + Đồng hồ tốc độ trực tiếp QCVN 41
                            let currentSpeed = Int(locationManager.speedKmh.rounded())
                            let isOverLimit = currentSpeed > 53
                            HStack(spacing: 5) {
                                ZStack {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 24, height: 24)
                                    Circle()
                                        .stroke(Color(red: 0.85, green: 0.12, blue: 0.09), lineWidth: 2.8)
                                        .frame(width: 24, height: 24)
                                    Text("50")
                                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                                        .foregroundColor(.black)
                                }

                                VStack(alignment: .leading, spacing: 0) {
                                    Text("\(currentSpeed)")
                                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                                        .foregroundColor(isOverLimit ? vnGold : .white)
                                    Text("km/h")
                                        .font(.system(size: 7.5, weight: .bold))
                                        .foregroundColor(.white.opacity(0.78))
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(isOverLimit ? vnCrimson.opacity(0.95) : Color.black.opacity(0.86))
                            .overlay(Capsule().stroke(vnGold.opacity(isOverLimit ? 0.9 : 0.45), lineWidth: 1))
                            .clipShape(Capsule())

                            Spacer()

                            // Nút Lớp bản đồ / Tìm kiếm nhanh
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                showLayers = true
                            } label: {
                                Image(systemName: "square.3.layers.3d")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Color.black.opacity(0.85))
                                    .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 1))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)

                            // Nút Về vị trí GPS hiện tại
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                if locationManager.hasGPSFix {
                                    mapCenter = locationManager.currentCoordinate
                                    zoomLevel = max(zoomLevel, 16.0)
                                } else {
                                    locationManager.requestPermissionAndStart()
                                }
                            } label: {
                                Image(systemName: locationManager.hasGPSFix ? "location.fill" : "location")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 34, height: 34)
                                    .background(vnCrimson.opacity(0.94))
                                    .overlay(Circle().stroke(vnGold.opacity(0.7), lineWidth: 1))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    }
                    .zIndex(100)
                }
            }
            .sheet(isPresented: $showVoice) {
                NavigationStack {
                    WatchVoiceCommandView(
                        userLocation: locationManager.currentCoordinate,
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
                            flashToast("Đã lưu ★ \(place.name)")
                        }
                    )
                }
            }
            .sheet(isPresented: $showFavorites) {
                NavigationStack {
                    WatchSavedPlacesView(
                        userLocation: locationManager.currentCoordinate,
                        onSelectPlace: { place in
                            showFavorites = false
                            selectedPlace = place
                            mapCenter = place.coordinate
                            zoomLevel = 16.0
                        },
                        onOpenSearch: {
                            showFavorites = false
                            showSearch = true
                        },
                        onFeedback: { msg in
                            flashToast(msg)
                        }
                    )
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
        .onAppear {
            theme = settingsStore.settings.watchMapTheme
            locationManager.requestPermissionAndStart()
            alwaysOn.startIfNeeded()
            let provider = tileProvider
            syncService.onOfflinePackInstalled = { [weak provider] in
                provider?.reloadOfflinePacks()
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

    // MARK: - Màn hình Luôn sáng (Always-On OLED) khi hạ cổ tay: nhìn 0,5 giây biết ngay tốc độ & hướng đi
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
                        Text("50")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundColor(.black)
                    }
                    Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                }

                Text("Nâng cổ tay để xem bản đồ 3D")
                    .font(.system(size: 10))
                    .foregroundColor(.gray)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    private func startQuickRoute(to place: VietnamPlace) {
        selectedPlace = place
        mapCenter = place.coordinate
        zoomLevel = 16.0
        flashToast("Đi tới \(place.name)")
    }

    private func flashToast(_ msg: String) {
        withAnimation { watchToast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            if watchToast == msg {
                withAnimation { watchToast = nil }
            }
        }
    }
}
