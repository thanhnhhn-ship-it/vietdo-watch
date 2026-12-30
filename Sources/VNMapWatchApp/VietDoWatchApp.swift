import SwiftUI
import CoreLocation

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
                        onStop: { activeRoute = nil }
                    )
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

                    // Lớp điều khiển nổi tối giản chuẩn Apple Watch
                    VStack {
                        HStack {
                            Button {
                                showSearch = true
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(Color.black.opacity(0.75))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                showLayers = true
                            } label: {
                                Image(systemName: "square.3.layers.3d")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(Color.black.opacity(0.75))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)

                        Spacer()

                        HStack(alignment: .bottom) {
                            Text("Z\(Int(zoomLevel.rounded())) • \(scaleLabel)")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.7))
                                .cornerRadius(6)

                            Spacer()

                            Button {
                                if locationManager.hasGPSFix {
                                    mapCenter = locationManager.currentCoordinate
                                    zoomLevel = max(zoomLevel, 15.5)
                                } else {
                                    locationManager.requestPermissionAndStart()
                                }
                            } label: {
                                Image(systemName: locationManager.hasGPSFix ? "location.fill" : "location")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.cyan)
                                    .padding(8)
                                    .background(Color.black.opacity(0.78))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)
                    }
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
                    OfflineAndLayersView(theme: $theme, tileProvider: tileProvider) { coord, zoom in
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
            locationManager.requestPermissionAndStart()
            let provider = tileProvider
            syncService.onOfflinePackInstalled = { [weak provider] in
                provider?.reloadOfflinePacks()
            }
        }
        .onChange(of: syncService.receivedDestination) { _, newPlace in
            if let place = newPlace {
                selectedPlace = place
                mapCenter = place.coordinate
            }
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
