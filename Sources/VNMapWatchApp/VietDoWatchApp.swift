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
    @State private var zoomLevel: Double = 14.5
    @State private var theme: MapTheme = .vectorNative

    @State private var showSearch = false
    @State private var showLayers = false
    @State private var selectedPlace: VietnamPlace?
    @State private var activeRoute: ComputedRoute?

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
                        interactive: true
                    )
                    .ignoresSafeArea()

                    // Lớp nút điều khiển chuyên nghiệp (vùng chạm chuẩn 38x38pt, nằm hoàn toàn trong vùng an toàn!)
                    VStack {
                        HStack {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                showSearch = true
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                                    .background(Color.black.opacity(0.82))
                                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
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
                                    .frame(width: 38, height: 38)
                                    .background(Color.black.opacity(0.82))
                                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)

                        Spacer()

                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Z\(Int(zoomLevel.rounded())) • \(scaleLabel)")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white)
                                Text("Phạm Ngọc Thanh • Agribank")
                                    .font(.system(size: 7.5, weight: .medium))
                                    .foregroundColor(.green)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.78))
                            .cornerRadius(7)

                            Spacer()

                            Button {
                                WKInterfaceDevice.current().play(.click)
                                if locationManager.hasGPSFix {
                                    mapCenter = locationManager.currentCoordinate
                                    zoomLevel = max(zoomLevel, 15.5)
                                } else {
                                    locationManager.requestPermissionAndStart()
                                }
                            } label: {
                                Image(systemName: locationManager.hasGPSFix ? "location.fill" : "location")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.cyan)
                                    .frame(width: 38, height: 38)
                                    .background(Color.black.opacity(0.82))
                                    .overlay(Circle().stroke(Color.cyan.opacity(0.4), lineWidth: 1))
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
