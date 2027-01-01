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

    @State private var mapCenter: CLLocationCoordinate2D = WebMercator.defaultCenter
    @State private var zoomLevel: Double = 15.2
    @State private var theme: MapTheme = .vectorNative
    @State private var is3DMode: Bool = true

    @State private var showSearch = false
    @State private var showLayers = false
    @State private var selectedPlace: VietnamPlace?
    @State private var activeRoute: ComputedRoute?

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

                    // Lớp nút điều khiển Bản sắc Việt 3D (vùng chạm chuẩn 38x38pt, nằm gọn trong vùng an toàn Apple Watch)
                    VStack {
                        HStack {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                showSearch = true
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(vnGold)
                                    .frame(width: 36, height: 36)
                                    .background(Color.black.opacity(0.84))
                                    .overlay(Circle().stroke(vnGold.opacity(0.45), lineWidth: 1))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            // Nút 1 chạm chuyển góc nhìn 3D / 2D nổi khối ngay trên Apple Watch
                            Button {
                                WKInterfaceDevice.current().play(.directionUp)
                                is3DMode.toggle()
                            } label: {
                                Text(is3DMode ? "3D" : "2D")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundColor(is3DMode ? vnGold : .white)
                                    .frame(width: 36, height: 30)
                                    .background(is3DMode ? vnCrimson.opacity(0.95) : Color.black.opacity(0.82))
                                    .overlay(Capsule().stroke(vnGold.opacity(is3DMode ? 0.75 : 0.28), lineWidth: 1))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                WKInterfaceDevice.current().play(.click)
                                showLayers = true
                            } label: {
                                Image(systemName: "square.3.layers.3d")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Color.black.opacity(0.84))
                                    .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 1))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)

                        Spacer()

                        HStack(alignment: .bottom) {
                            // Cụm Biển tốc độ P.127 + Đồng hồ tốc độ trực tiếp QCVN 41 trên cổ tay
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
                                        .foregroundColor(.white.opacity(0.75))
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(isOverLimit ? vnCrimson.opacity(0.95) : Color.black.opacity(0.84))
                            .overlay(Capsule().stroke(vnGold.opacity(isOverLimit ? 0.9 : 0.4), lineWidth: 1))
                            .clipShape(Capsule())

                            Spacer()

                            Button {
                                WKInterfaceDevice.current().play(.click)
                                if locationManager.hasGPSFix {
                                    mapCenter = locationManager.currentCoordinate
                                    zoomLevel = max(zoomLevel, 15.8)
                                } else {
                                    locationManager.requestPermissionAndStart()
                                }
                            } label: {
                                Image(systemName: locationManager.hasGPSFix ? "location.fill" : "location")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(vnCrimson.opacity(0.92))
                                    .overlay(Circle().stroke(vnGold.opacity(0.65), lineWidth: 1))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    }
                    .zIndex(100)
                }
            }
            .sheet(isPresented: $showSearch) {
                NavigationStack {
                    WatchSearchView(userLocation: locationManager.currentCoordinate) { place in
                        showSearch = false
                        selectedPlace = place
                        mapCenter = place.coordinate
                        zoomLevel = 15.5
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
                // Chuẩn G Navigation: iPhone gửi lộ trình -> Watch mở dẫn đường Turn-by-Turn ngay lập tức!
                WKInterfaceDevice.current().play(.start)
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

    private var scaleLabel: String {
        let mpp = WebMercator.metersPerPixel(latitude: mapCenter.latitude, zoom: zoomLevel)
        let barMeters = mpp * 40.0
        if barMeters >= 1000 {
            return String(format: "%.0f km", barMeters / 1000.0)
        }
        return "\(max(10, Int(barMeters.rounded()))) m"
    }
}
