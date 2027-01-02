import SwiftUI
import CoreLocation
import UIKit

/// Màn hình bản đồ thông minh toàn màn hình trên iPhone (Google Maps SDK / Apple MapKit / OSM Offline)
/// tích hợp tìm kiếm gợi ý thông minh, tính đường trực tiếp, dẫn đường Turn-by-Turn trên iPhone và phát lộ trình sang Apple Watch.
@MainActor
struct PhoneMapView: View {
    @ObservedObject var location: PhoneLocationManager
    @ObservedObject var tileProvider: VietnamTileProvider
    @ObservedObject var sync: WatchSyncService
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var savedStore: SavedPlacesStore
    @ObservedObject var sdkManager: GoogleMapsSDKManager

    @Binding var selectedTab: Int
    @Binding var sharedRoute: ComputedRoute?

    @State private var mapCenter: CLLocationCoordinate2D = WebMercator.defaultCenter
    @State private var mapZoom: Double = 14.5
    @State private var cameraRequestId: Int = 0
    @State private var didAutoCenterOnGPS: Bool = false

    @State private var searchText: String = ""
    @State private var isSearchFocused: Bool = false
    @State private var autocompleteSuggestions: [GooglePlaceSuggestion] = []
    @State private var vnSuggestions: [VietnamSearchService.AddressSuggestion] = []
    @State private var searchSessionToken: String = UUID().uuidString
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var isSearching: Bool = false
    @State private var searchResultPlaces: [VietnamPlace] = []

    @State private var selectedPlace: VietnamPlace?
    @State private var selectedMode: TravelMode = .motorbike
    @State private var activeRoute: ComputedRoute?
    @State private var isCalculatingRoute: Bool = false
    @State private var apiAlertMessage: String?
    @State private var showLayersSheet: Bool = false
    @State private var showStepsSheet: Bool = false

    // VietDo 3D WebGL (Cloud Run Live Engine) State
    @State private var is3DWebLoading: Bool = true
    @State private var is3DWebLoadFailed: Bool = false
    @State private var web3DReloadTrigger: Int = 0

    // Live iPhone Navigation State
    @State private var isNavigatingOnPhone: Bool = false
    @State private var currentStepIndex: Int = 0
    @State private var isVoiceMuted: Bool = false
    @State private var isRerouting: Bool = false
    @State private var last300mStep: Int = -1
    @State private var last120mStep: Int = -1
    @State private var last35mStep: Int = -1
    @State private var lastRerouteTime: Date = .distantPast
    @State private var toastMessage: String?

    private let quickCategories: [(title: String, icon: String, color: Color)] = [
        ("Cây xăng", "fuelpump.fill", .orange),
        ("Trạm sạc điện", "bolt.car.fill", .green),
        ("Bệnh viện", "cross.case.fill", .red),
        ("Cà phê", "cup.and.saucer.fill", .brown),
        ("ATM", "banknote.fill", .cyan),
        ("Bãi gửi xe", "parkingsign.circle.fill", .blue),
        ("Nhà hàng", "fork.knife", .pink)
    ]

    private var cfg: SyncedAppSettingsPayload { settingsStore.settings }

    private var canRenderGoogleMapsSDK: Bool {
        cfg.mapEngine == .googleMaps &&
        sdkManager.isSDKAvailableInBinary &&
        settingsStore.hasGoogleMapsAPIKey &&
        sdkManager.isSDKConfigured
    }

    var body: some View {
        ZStack {
            // 1. Nền Bản đồ Toàn Màn Hình
            mapSurfaceView
                .ignoresSafeArea(edges: .top)

            // 2. Lớp Giao diện Nổi (Dẫn đường Trực tiếp HOẶC Tìm kiếm & Khám phá HOẶC ViệtĐồ 3D)
            if isNavigatingOnPhone, let route = activeRoute {
                livePhoneNavigationOverlay(route: route)
            } else if cfg.mapEngine == .vietdo3D {
                vietdo3DControlsOverlay
            } else {
                exploreOverlay
            }

            // 3. Toast thông báo nhanh
            if let toast = toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .shadow(radius: 6)
                        .padding(.bottom, selectedPlace != nil ? 250 : 28)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showLayersSheet) {
            PhoneMapLayersSheet(
                settingsStore: settingsStore,
                sdkManager: sdkManager,
                onJumpTo: { coord, zoom in
                    moveCamera(to: coord, zoom: zoom)
                    showLayersSheet = false
                },
                onOpenSettings: {
                    showLayersSheet = false
                    selectedTab = 3
                }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showStepsSheet) {
            if let route = activeRoute {
                NavigationStack {
                    PhoneRouteStepsListView(route: route, unit: cfg.distanceUnit)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Đóng") { showStepsSheet = false }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .onAppear {
            location.start()
            selectedMode = cfg.defaultTravelMode
            if settingsStore.hasGoogleMapsAPIKey {
                sdkManager.configureIfPossible(apiKey: settingsStore.effectiveGoogleMapsAPIKey)
            }
            if location.hasFix && !didAutoCenterOnGPS {
                didAutoCenterOnGPS = true
                moveCamera(to: location.currentCoordinate, zoom: 15.0)
            }
        }
        .onChange(of: location.hasFix) { _, hasFix in
            if hasFix && !didAutoCenterOnGPS {
                didAutoCenterOnGPS = true
                moveCamera(to: location.currentCoordinate, zoom: 15.5)
            }
        }
        .onChange(of: location.currentCoordinate.latitude) { _, _ in
            if isNavigatingOnPhone {
                handlePhoneNavigationTick()
            }
        }
        .onChange(of: sharedRoute?.id) { _, _ in
            if let ext = sharedRoute, ext.id != activeRoute?.id {
                selectedPlace = ext.destination
                selectedMode = ext.mode
                activeRoute = ext
                moveCamera(to: ext.destination.coordinate, zoom: 15.0)
            }
        }
        .onDisappear {
            if isNavigatingOnPhone {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
    }

    // MARK: - Map Surface Selector

    @ViewBuilder
    private var mapSurfaceView: some View {
        switch cfg.mapEngine {
        case .vietdo3D:
            VietDo3DWebView(
                url: URL(string: "https://vietdo-map.cloud.run")!,
                isLoading: $is3DWebLoading,
                loadFailed: $is3DWebLoadFailed,
                reloadTrigger: web3DReloadTrigger
            )

        case .googleMaps:
            #if canImport(GoogleMaps)
            if canRenderGoogleMapsSDK {
                GoogleMapRepresentable(
                    center: mapCenter,
                    zoom: mapZoom,
                    cameraRequestId: cameraRequestId,
                    settings: cfg,
                    cloudMapID: settingsStore.effectiveGoogleMapsMapID,
                    places: searchResultPlaces,
                    selectedPlace: selectedPlace,
                    homePlace: savedStore.homePlace,
                    workPlace: savedStore.workPlace,
                    activeRoute: activeRoute,
                    userLocation: location.hasFix ? location.currentCoordinate : nil,
                    userHeading: location.headingDegrees,
                    isNavigating: isNavigatingOnPhone,
                    onSelectPlace: { place in
                        selectPlaceAndComputeRoute(place)
                    },
                    onTapCoordinate: { coord in
                        handleMapTap(at: coord)
                    },
                    onCameraChanged: { coord, z in
                        mapCenter = coord
                        mapZoom = z
                    }
                )
            } else {
                appleFallbackMapSurface
            }
            #else
            appleFallbackMapSurface
            #endif

        case .appleVector:
            appleFallbackMapSurface

        case .osmOffline:
            PhoneOSMCanvasMapView(
                tileProvider: tileProvider,
                center: $mapCenter,
                zoom: $mapZoom,
                settings: cfg,
                selectedPlace: selectedPlace,
                activeRoute: activeRoute,
                userLocation: location.hasFix ? location.currentCoordinate : nil,
                onTapCoordinate: { coord in
                    handleMapTap(at: coord)
                }
            )
        }
    }

    private var appleFallbackMapSurface: some View {
        PhoneAppleMapView(
            center: mapCenter,
            zoom: mapZoom,
            cameraRequestId: cameraRequestId,
            settings: cfg,
            places: searchResultPlaces,
            selectedPlace: selectedPlace,
            homePlace: savedStore.homePlace,
            workPlace: savedStore.workPlace,
            activeRoute: activeRoute,
            userLocation: location.hasFix ? location.currentCoordinate : nil,
            isNavigating: isNavigatingOnPhone,
            onSelectPlace: { place in
                selectPlaceAndComputeRoute(place)
            },
            onTapCoordinate: { coord in
                handleMapTap(at: coord)
            },
            onCameraChanged: { coord, z in
                mapCenter = coord
                mapZoom = z
            }
        )
    }

    // MARK: - Explore Overlay (Search + Alerts + Quick Chips + Controls + Bottom Sheet)

    private var exploreOverlay: some View {
        VStack(spacing: 8) {
            // Thanh tìm kiếm nổi
            searchBarView
                .padding(.horizontal, 12)
                .padding(.top, 6)

            // Banner cảnh báo trạng thái Google Maps API (nếu chưa có API Key hoặc gặp lỗi API)
            if let banner = activeAlertBannerText {
                alertBannerView(message: banner)
                    .padding(.horizontal, 12)
            }

            // Danh sách gợi ý tự động (Google Places Autocomplete / Địa điểm Việt Nam)
            if isSearchFocused {
                searchDropdownPanel
                    .padding(.horizontal, 12)
            } else {
                // Dải nút danh mục nhanh quanh đây
                quickCategoryChipsRow
            }

            Spacer(minLength: 0)

            // Cụm nút điều khiển nổi bên phải
            HStack(alignment: .bottom) {
                // Nhãn trạng thái động cơ bản đồ & Watch
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(canRenderGoogleMapsSDK ? Color.green : Color.blue)
                            .frame(width: 7, height: 7)
                        Text(activeEngineShortLabel)
                            .font(.caption2.bold())
                    }
                    HStack(spacing: 4) {
                        Image(systemName: sync.isReachable ? "applewatch.radiowaves.left.and.right" : "applewatch")
                            .font(.caption2)
                            .foregroundColor(sync.isReachable ? .green : .orange)
                        Text(sync.isReachable ? "Watch sẵn sàng" : "Watch chờ đồng bộ")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                Spacer()

                floatingMapControlsStack
            }
            .padding(.horizontal, 12)
            .padding(.bottom, selectedPlace == nil ? 12 : 4)

            // Thẻ chi tiết địa điểm & lộ trình ở đáy màn hình
            if let place = selectedPlace {
                placeAndRouteCard(for: place)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var activeEngineShortLabel: String {
        switch cfg.mapEngine {
        case .vietdo3D:
            return "ViệtĐồ 3D • Cloud Run"
        case .googleMaps:
            if canRenderGoogleMapsSDK {
                return "Google Maps • \(cfg.googleMapType.displayName)"
            }
            return "Bản đồ Miễn phí VN"
        case .appleVector:
            return "Apple MapKit VN"
        case .osmOffline:
            return "OSM Thời gian thực"
        }
    }

    // MARK: - Lớp điều khiển nổi cho Bản đồ ViệtĐồ 3D WebGL (Cloud Run)

    private var vietdo3DControlsOverlay: some View {
        VStack(spacing: 8) {
            // Khi đang tải hoặc tải thất bại
            if is3DWebLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(.orange)
                        .scaleEffect(0.8)
                    Text("Đang tải ViệtĐồ 3D & Vệ tinh 2026...")
                        .font(.caption2.bold())
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if is3DWebLoadFailed {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundColor(.orange)
                        Text("Không kết nối được Cloud Run. Vui lòng kiểm tra mạng.")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.primary)
                    }
                    HStack(spacing: 8) {
                        Button("Thử lại") {
                            PhoneHaptics.light()
                            web3DReloadTrigger += 1
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)

                        Button("Apple MapKit") {
                            PhoneHaptics.light()
                            settingsStore.settings.mapEngine = .appleVector
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)

                        Button("OSM Offline") {
                            PhoneHaptics.light()
                            settingsStore.settings.mapEngine = .osmOffline
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                    }
                }
                .padding(12)
                .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            Spacer()

            // Cụm nút nổi tối giản góc dưới bên phải để đổi lớp hoặc tải lại
            HStack(alignment: .bottom) {
                // Badge trạng thái đồng bộ Watch & Cloud Run
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text("Cloud Run • Vệ tinh 2026")
                            .font(.caption2.bold())
                    }
                    HStack(spacing: 4) {
                        Image(systemName: sync.isReachable ? "applewatch.radiowaves.left.and.right" : "applewatch")
                            .font(.caption2)
                            .foregroundColor(sync.isReachable ? .green : .orange)
                        Text(sync.isReachable ? "Watch sẵn sàng" : "Watch chờ đồng bộ")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                Spacer()

                VStack(spacing: 10) {
                    // Nút làm mới Cloud Run
                    Button {
                        PhoneHaptics.light()
                        web3DReloadTrigger += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                            .frame(width: 44, height: 44)
                            .background(.ultraThickMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                    }
                    .accessibilityLabel("Tải lại bản đồ ViệtĐồ 3D")

                    // Nút đổi lớp / động cơ bản đồ
                    Button {
                        PhoneHaptics.light()
                        showLayersSheet = true
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.primary)
                            .frame(width: 44, height: 44)
                            .background(.ultraThickMaterial, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                    }
                    .accessibilityLabel("Chọn động cơ hoặc lớp bản đồ")
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
    }

    private var activeAlertBannerText: String? {
        if let apiAlertMessage, !apiAlertMessage.isEmpty {
            return apiAlertMessage
        }
        if cfg.mapEngine == .googleMaps && sdkManager.requiresRestartForNewKey {
            return "Bạn vừa cập nhật Google Maps API Key mới. Khởi động lại ứng dụng để Google Maps SDK áp dụng khóa mới."
        }
        return nil
    }

    private func alertBannerView(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.subheadline)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if !settingsStore.hasGoogleMapsAPIKey {
                        Button("Nhập API Key") {
                            selectedTab = 3
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .controlSize(.mini)
                    }

                    if cfg.mapEngine == .googleMaps && !settingsStore.hasGoogleMapsAPIKey {
                        Button("Chuyển MapKit") {
                            settingsStore.settings.mapEngine = .appleVector
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    if apiAlertMessage != nil {
                        Button("Đóng") {
                            apiAlertMessage = nil
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.orange.opacity(0.6), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var searchBarView: some View {
        HStack(spacing: 10) {
            Image(systemName: isSearching ? "hourglass" : "magnifyingglass")
                .foregroundColor(.blue)
                .font(.system(size: 16, weight: .semibold))

            TextField("Tìm địa chỉ, quán ăn, ngõ phố Việt Nam...", text: $searchText, onEditingChanged: { editing in
                withAnimation(.easeInOut(duration: 0.2)) {
                    isSearchFocused = editing
                }
            })
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit {
                performFullSearch()
            }
            .onChange(of: searchText) { _, newValue in
                scheduleAutocomplete(for: newValue)
            }

            if !searchText.isEmpty || isSearchFocused {
                Button {
                    searchText = ""
                    autocompleteSuggestions = []
                    isSearchFocused = false
                    dismissKeyboard()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            } else {
                Button {
                    PhoneHaptics.light()
                    showLayersSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundColor(.primary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.ultraThickMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
    }

    private var quickCategoryChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Phím tắt Nhà riêng
                Button {
                    PhoneHaptics.light()
                    if let home = savedStore.homePlace {
                        selectPlaceAndComputeRoute(home)
                    } else {
                        savedStore.setHome(coordinate: location.currentCoordinate)
                        showToast("Đã lưu vị trí hiện tại làm Nhà riêng")
                    }
                } label: {
                    Label(savedStore.homePlace != nil ? "Nhà riêng" : "Lưu Nhà", systemImage: "house.fill")
                        .font(.caption.bold())
                        .foregroundColor(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThickMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.green.opacity(0.45), lineWidth: 1))
                }

                // Phím tắt Cơ quan
                Button {
                    PhoneHaptics.light()
                    if let work = savedStore.workPlace {
                        selectPlaceAndComputeRoute(work)
                    } else {
                        savedStore.setWork(coordinate: location.currentCoordinate)
                        showToast("Đã lưu vị trí hiện tại làm Cơ quan")
                    }
                } label: {
                    Label(savedStore.workPlace != nil ? "Cơ quan" : "Lưu C.Quan", systemImage: "building.2.fill")
                        .font(.caption.bold())
                        .foregroundColor(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThickMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.blue.opacity(0.45), lineWidth: 1))
                }

                // Các danh mục tiện ích quanh đây
                ForEach(quickCategories, id: \.title) { cat in
                    Button {
                        PhoneHaptics.light()
                        performNearbySearch(category: cat.title)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: cat.icon)
                                .foregroundColor(cat.color)
                                .font(.caption)
                            Text(cat.title)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThickMaterial, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
        }
    }

    private var searchDropdownPanel: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Đang tìm địa điểm...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(14)
                }

                // Gợi ý Google Places Autocomplete (New)
                if !autocompleteSuggestions.isEmpty {
                    Text("Gợi ý thông minh Google Places")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    ForEach(autocompleteSuggestions) { suggestion in
                        Button {
                            selectGoogleSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundColor(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.primaryText)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    if !suggestion.secondaryText.isEmpty {
                                        Text(suggestion.secondaryText)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if let dist = suggestion.distanceMeters {
                                    Text(cfg.distanceUnit.formatDistance(meters: Double(dist)))
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        Divider().padding(.leading, 40)
                    }
                }

                // Gợi ý tức thì địa chỉ Việt Nam chính xác đến số nhà (miễn phí, không cần API Key)
                if !vnSuggestions.isEmpty {
                    Text("Gợi ý địa chỉ đến chính xác (\(vnSuggestions.count))")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    ForEach(vnSuggestions) { item in
                        Button {
                            selectVietnamSuggestion(item)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundColor(item.isExactAddress ? .green : .red)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.primaryText)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        if item.isExactAddress {
                                            Text("Số nhà")
                                                .font(.caption2.bold())
                                                .foregroundColor(.green)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.green.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    if !item.secondaryText.isEmpty {
                                        Text(item.secondaryText)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        Divider().padding(.leading, 40)
                    }
                }

                // Gần đây & Địa điểm nổi bật khi ô tìm kiếm trống hoặc kết quả cục bộ
                let displayedPlaces: [VietnamPlace] = {
                    if !searchResultPlaces.isEmpty {
                        return searchResultPlaces
                    }
                    if searchText.isEmpty {
                        return savedStore.recentPlaces.isEmpty ? VietnamPlace.featuredVietnamPlaces : savedStore.recentPlaces
                    }
                    return []
                }()

                if !displayedPlaces.isEmpty {
                    Text(searchText.isEmpty ? (savedStore.recentPlaces.isEmpty ? "Địa điểm nổi bật Việt Nam" : "Tìm kiếm gần đây") : "Kết quả tìm kiếm")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    ForEach(displayedPlaces.prefix(8)) { place in
                        Button {
                            isSearchFocused = false
                            dismissKeyboard()
                            selectPlaceAndComputeRoute(place)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "location.circle.fill")
                                    .foregroundColor(.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(place.address.isEmpty ? place.category : place.address)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(distanceLabel(to: place.coordinate))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        Divider().padding(.leading, 40)
                    }
                }
            }
        }
        .frame(maxHeight: 320)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private var floatingMapControlsStack: some View {
        VStack(spacing: 10) {
            // Chuyển sang Bản đồ 3D Bản sắc Việt & Vệ tinh 2026 (Cloud Run)
            Button {
                PhoneHaptics.medium()
                withAnimation {
                    settingsStore.settings.mapEngine = .vietdo3D
                }
            } label: {
                VStack(spacing: 1) {
                    Text("3D")
                        .font(.system(size: 13, weight: .black))
                        .foregroundColor(.white)
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                }
                .frame(width: 44, height: 44)
                .background(Color(red: 0.72, green: 0.11, blue: 0.11), in: Circle())
                .shadow(color: Color.red.opacity(0.35), radius: 5, y: 2)
            }
            .accessibilityLabel("Chuyển sang Bản đồ 3D Bản sắc Việt & Vệ tinh 2026")

            // Chọn lớp bản đồ & động cơ
            Button {
                PhoneHaptics.light()
                showLayersSheet = true
            } label: {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 44, height: 44)
                    .background(.ultraThickMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
            }

            // Phóng to / Thu nhỏ nhanh
            VStack(spacing: 0) {
                Button {
                    PhoneHaptics.light()
                    moveCamera(to: mapCenter, zoom: min(mapZoom + 1.2, 18.5))
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 44, height: 38)
                }
                Divider().frame(width: 26)
                Button {
                    PhoneHaptics.light()
                    moveCamera(to: mapCenter, zoom: max(mapZoom - 1.2, 4.8))
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 44, height: 38)
                }
            }
            .background(.ultraThickMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)

            // Cập nhật độ chính xác bản đồ theo thời gian thực (1 chạm)
            Button {
                PhoneHaptics.medium()
                location.start()
                tileProvider.clearDiskCache()
                if location.hasFix {
                    moveCamera(to: location.currentCoordinate, zoom: max(mapZoom, 15.8))
                }
                if let place = selectedPlace {
                    computeRoute(to: place)
                }
                showToast("Đã cập nhật GPS & làm mới bản đồ thời gian thực")
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.green, in: Circle())
                    .shadow(color: Color.green.opacity(0.35), radius: 5, y: 2)
            }
            .accessibilityLabel("Cập nhật độ chính xác bản đồ thời gian thực")

            // Về vị trí GPS hiện tại
            Button {
                PhoneHaptics.medium()
                if location.hasFix {
                    moveCamera(to: location.currentCoordinate, zoom: max(mapZoom, 15.8))
                } else {
                    location.start()
                    showToast("Đang định vị GPS trên iPhone...")
                }
            } label: {
                Image(systemName: location.hasFix ? "location.fill" : "location")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.blue)
                    .frame(width: 44, height: 44)
                    .background(.ultraThickMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
            }
        }
    }

    // MARK: - Bottom Place & Route Card

    private func placeAndRouteCard(for place: VietnamPlace) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(place.address.isEmpty ? place.category : place.address)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button {
                    PhoneHaptics.light()
                    withAnimation {
                        selectedPlace = nil
                        activeRoute = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }

            // Bộ chọn phương tiện dẫn đường
            Picker("Phương tiện", selection: $selectedMode) {
                ForEach(TravelMode.allCases) { mode in
                    Label(mode.displayName, systemImage: mode.symbolName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedMode) { _, _ in
                computeRoute(to: place)
            }

            // Tóm tắt tuyến đường
            if isCalculatingRoute {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Đang tính lộ trình thông minh...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
            } else if let route = activeRoute {
                HStack(alignment: .center, spacing: 10) {
                    Text(route.formattedDuration)
                        .font(.title2.bold())
                        .foregroundColor(.green)

                    Text("(\(route.formattedDistance(unit: cfg.distanceUnit)))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)

                    Spacer()

                    Button {
                        showStepsSheet = true
                    } label: {
                        Label("\(route.steps.count) bước", systemImage: "list.bullet")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Image(systemName: route.providerName.contains("Google") ? "sparkles" : "map")
                        .font(.caption2)
                        .foregroundColor(.blue)
                    Text("Nguồn: \(route.providerName)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    if cfg.avoidHighways {
                        Text("• Tránh cao tốc")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                    if cfg.avoidTolls {
                        Text("• Tránh trạm BOT")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                }

                // Cảnh báo bắt buộc của Google Routes API cho chế độ TWO_WHEELER và WALK (Beta)
                if route.hasBetaModeWarning {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.orange)
                            .font(.caption2)
                        Text("Lưu ý: Tuyến đường \(route.mode.displayName) trên Google Routes đang ở giai đoạn beta — luôn quan sát biển báo & lối đi thực tế.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(6)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            // Hàng nút hành động chính
            HStack(spacing: 8) {
                Button {
                    if let route = activeRoute {
                        startPhoneNavigation(with: route)
                    } else {
                        computeRoute(to: place)
                    }
                } label: {
                    Label("Dẫn đường", systemImage: "location.north.fill")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(isCalculatingRoute)

                Button {
                    if let route = activeRoute {
                        PhoneHaptics.success()
                        sync.sendRouteToWatch(route)
                        showToast("Đã phát lộ trình sang Apple Watch")
                    } else {
                        sync.sendDestinationToWatch(place)
                        showToast("Đã gửi điểm đến sang Apple Watch")
                    }
                } label: {
                    Label("Phát Watch", systemImage: "applewatch.radiowaves.left.and.right")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(isCalculatingRoute)
            }

            // Hàng tiện ích nhanh phụ
            HStack(spacing: 12) {
                Button {
                    PhoneHaptics.success()
                    savedStore.setHome(place: place)
                    showToast("Đã lưu \"\(place.name)\" làm Nhà riêng")
                } label: {
                    Label("Lưu Nhà", systemImage: "house")
                        .font(.caption.weight(.semibold))
                }

                Button {
                    PhoneHaptics.success()
                    savedStore.setWork(place: place)
                    showToast("Đã lưu \"\(place.name)\" làm Cơ quan")
                } label: {
                    Label("Lưu C.Quan", systemImage: "building.2")
                        .font(.caption.weight(.semibold))
                }

                Spacer()

                Button {
                    openInExternalGoogleMaps(place: place)
                } label: {
                    Label("App Google Maps", systemImage: "arrow.up.right.square")
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundColor(.blue)
        }
        .padding(14)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
    }

    // MARK: - Live iPhone Turn-by-Turn Navigation HUD

    private func livePhoneNavigationOverlay(route: ComputedRoute) -> some View {
        let step = activeNavigationStep(for: route)
        let nextStep = nextNavigationStep(for: route)
        let distToTurn = distanceToNextTurnMeters(for: route)
        let remainingDist = remainingRouteMeters(for: route)

        return VStack(spacing: 0) {
            // Bảng chỉ dẫn ngã rẽ cỡ lớn phía trên
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Image(systemName: step.maneuver.symbolName)
                        .font(.system(size: 36, weight: .heavy))
                        .foregroundColor(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(cfg.distanceUnit.formatDistance(meters: distToTurn))
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                        Text(step.instruction)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white.opacity(0.95))
                            .lineLimit(2)
                    }
                    Spacer()
                }

                if let next = nextStep {
                    HStack(spacing: 6) {
                        Text("Tiếp theo:")
                            .font(.caption.bold())
                            .foregroundColor(.yellow)
                        Image(systemName: next.maneuver.symbolName)
                            .font(.caption.bold())
                            .foregroundColor(.yellow)
                        Text(next.streetName.isEmpty ? next.instruction : next.streetName)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                }

                if isRerouting {
                    HStack(spacing: 6) {
                        ProgressView().tint(.white)
                        Text("Đang tự động tính lại đường...")
                            .font(.caption.bold())
                            .foregroundColor(.yellow)
                    }
                }
            }
            .padding(14)
            .background(Color(red: 0.05, green: 0.48, blue: 0.28), in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .padding(.horizontal, 12)
            .padding(.top, 8)

            Spacer()

            // Thanh điều khiển dẫn đường phía dưới
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(route.formattedDuration)
                            .font(.title2.bold())
                            .foregroundColor(.green)
                        Text("\(cfg.distanceUnit.formatDistance(meters: remainingDist)) • \(route.destination.name)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(cfg.distanceUnit.formatSpeed(kmh: location.speedKmh))
                            .font(.headline.monospacedDigit())
                            .foregroundColor(.blue)
                        Text(route.mode.displayName)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        PhoneHaptics.light()
                        isVoiceMuted.toggle()
                        if isVoiceMuted { PhoneVoiceGuide.shared.stop() }
                    } label: {
                        Image(systemName: isVoiceMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)
                    .tint(isVoiceMuted ? .gray : .blue)

                    Button {
                        PhoneHaptics.light()
                        if !isVoiceMuted {
                            PhoneVoiceGuide.shared.speak(step.instruction, force: true)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)

                    Button {
                        PhoneHaptics.success()
                        sync.sendRouteToWatch(route)
                        showToast("Đã đẩy lộ trình sang Apple Watch")
                    } label: {
                        Image(systemName: "applewatch.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)
                    .tint(.cyan)

                    Button {
                        showStepsSheet = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        stopPhoneNavigation()
                    } label: {
                        Text("Thoát")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .padding(14)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Search, Route & Navigation Actions

    private func scheduleAutocomplete(for input: String) {
        searchDebounceTask?.cancel()
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            autocompleteSuggestions = []
            vnSuggestions = []
            searchResultPlaces = []
            return
        }

        // Debounce nhanh cho gợi ý tức thì trên mọi chế độ bản đồ
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }

            let apiKey = settingsStore.effectiveGoogleMapsAPIKey
            if cfg.mapEngine == .googleMaps && !apiKey.isEmpty {
                do {
                    let suggestions = try await GooglePlacesService.shared.autocomplete(
                        input: trimmed,
                        near: location.currentCoordinate,
                        sessionToken: searchSessionToken,
                        languageCode: cfg.voiceLanguage == .vietnamese ? "vi" : "en",
                        apiKey: apiKey
                    )
                    guard !Task.isCancelled else { return }
                    if !suggestions.isEmpty {
                        autocompleteSuggestions = suggestions
                        vnSuggestions = []
                        apiAlertMessage = nil
                        return
                    }
                } catch let err as GoogleMapsAPIError {
                    guard !Task.isCancelled else { return }
                    autocompleteSuggestions = []
                    apiAlertMessage = err.localizedDescription
                } catch {
                    guard !Task.isCancelled else { return }
                    autocompleteSuggestions = []
                }
            } else {
                autocompleteSuggestions = []
            }

            let instantHits = await VietnamSearchService.shared.suggestVietnamAddresses(
                input: trimmed,
                near: location.currentCoordinate
            )
            guard !Task.isCancelled else { return }
            vnSuggestions = instantHits
        }
    }

    private func selectVietnamSuggestion(_ suggestion: VietnamSearchService.AddressSuggestion) {
        isSearchFocused = false
        dismissKeyboard()
        isSearching = true
        searchText = suggestion.fullText

        Task {
            let hits = await VietnamSearchService.shared.resolveVietnamAddress(
                text: suggestion.fullText,
                magicKey: suggestion.magicKey,
                near: location.currentCoordinate
            )
            isSearching = false
            vnSuggestions = []
            if let best = hits.first {
                searchResultPlaces = hits
                searchText = best.address.isEmpty ? best.name : best.address
                selectPlaceAndComputeRoute(best)
                moveCamera(to: best.coordinate, zoom: 17.0)
            } else {
                showToast("Không định vị được tọa độ địa chỉ này")
            }
        }
    }

    private func selectGoogleSuggestion(_ suggestion: GooglePlaceSuggestion) {
        isSearchFocused = false
        dismissKeyboard()
        isSearching = true
        let tokenUsed = searchSessionToken
        searchSessionToken = UUID().uuidString

        Task {
            do {
                let place = try await GooglePlacesService.shared.fetchPlaceDetails(
                    placeId: suggestion.placeId,
                    sessionToken: tokenUsed,
                    languageCode: cfg.voiceLanguage == .vietnamese ? "vi" : "en",
                    apiKey: settingsStore.effectiveGoogleMapsAPIKey
                )
                isSearching = false
                searchText = place.name
                autocompleteSuggestions = []
                selectPlaceAndComputeRoute(place)
                moveCamera(to: place.coordinate, zoom: 17.0)
            } catch let err as GoogleMapsAPIError {
                isSearching = false
                apiAlertMessage = err.localizedDescription
            } catch {
                isSearching = false
                apiAlertMessage = "Không tải được chi tiết địa điểm: \(error.localizedDescription)"
            }
        }
    }

    private func performFullSearch() {
        isSearchFocused = false
        dismissKeyboard()
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        Task {
            let apiKey = settingsStore.effectiveGoogleMapsAPIKey
            if cfg.mapEngine == .googleMaps && !apiKey.isEmpty {
                do {
                    let hits = try await GooglePlacesService.shared.searchText(
                        query: trimmed,
                        near: location.currentCoordinate,
                        languageCode: cfg.voiceLanguage == .vietnamese ? "vi" : "en",
                        apiKey: apiKey
                    )
                    searchResultPlaces = hits
                    apiAlertMessage = nil
                    if let first = hits.first {
                        selectPlaceAndComputeRoute(first)
                        moveCamera(to: first.coordinate, zoom: 17.0)
                    } else {
                        showToast("Không tìm thấy địa điểm khớp từ khóa")
                    }
                    isSearching = false
                    return
                } catch let err as GoogleMapsAPIError {
                    apiAlertMessage = err.localizedDescription
                } catch {
                    apiAlertMessage = "Lỗi tìm kiếm Google Places: \(error.localizedDescription)"
                }
            }

            let exactHits = await VietnamSearchService.shared.resolveVietnamAddress(
                text: trimmed,
                near: location.currentCoordinate
            )
            if let best = exactHits.first {
                searchResultPlaces = exactHits
                vnSuggestions = []
                selectPlaceAndComputeRoute(best)
                moveCamera(to: best.coordinate, zoom: 17.0)
                isSearching = false
                return
            }

            let hits = await VietnamSearchService.shared.search(query: trimmed, near: location.currentCoordinate)
            searchResultPlaces = hits
            if let first = hits.first {
                selectPlaceAndComputeRoute(first)
            } else {
                showToast("Không tìm thấy địa điểm phù hợp")
            }
            isSearching = false
        }
    }

    private func performNearbySearch(category: String) {
        isSearching = true
        searchText = category
        Task {
            let apiKey = settingsStore.effectiveGoogleMapsAPIKey
            if cfg.mapEngine == .googleMaps && !apiKey.isEmpty {
                do {
                    let hits = try await GooglePlacesService.shared.searchNearby(
                        categoryVietnamese: category,
                        near: location.currentCoordinate,
                        radiusMeters: 5000,
                        languageCode: cfg.voiceLanguage == .vietnamese ? "vi" : "en",
                        apiKey: apiKey
                    )
                    searchResultPlaces = hits
                    apiAlertMessage = nil
                    if let first = hits.first {
                        selectPlaceAndComputeRoute(first)
                    } else {
                        showToast("Không có \(category) trong bán kính 5 km")
                    }
                    isSearching = false
                    return
                } catch let err as GoogleMapsAPIError {
                    apiAlertMessage = err.localizedDescription
                } catch {
                    apiAlertMessage = "Lỗi tìm kiếm quanh đây: \(error.localizedDescription)"
                }
            }

            let hits = await VietnamSearchService.shared.searchNearby(
                categoryVietnamese: category,
                near: location.currentCoordinate
            )
            searchResultPlaces = hits
            if let first = hits.first {
                selectPlaceAndComputeRoute(first)
            } else {
                showToast("Không tìm thấy \(category) gần bạn")
            }
            isSearching = false
        }
    }

    private func handleMapTap(at coordinate: CLLocationCoordinate2D) {
        guard !isNavigatingOnPhone else { return }
        if isSearchFocused {
            isSearchFocused = false
            dismissKeyboard()
            return
        }
        PhoneHaptics.light()
        let dropped = VietnamPlace(
            id: "pin-\(String(format: "%.5f-%.5f", coordinate.latitude, coordinate.longitude))",
            name: "Điểm ghim trên bản đồ",
            category: "Tọa độ đã chọn",
            address: String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        selectPlaceAndComputeRoute(dropped)
    }

    private func selectPlaceAndComputeRoute(_ place: VietnamPlace) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            selectedPlace = place
        }
        savedStore.addRecent(place)
        moveCamera(to: place.coordinate, zoom: max(mapZoom, 15.0))
        computeRoute(to: place)
    }

    private func computeRoute(to place: VietnamPlace) {
        isCalculatingRoute = true
        Task {
            let outcome = await SmartRouteEngine.shared.computeRoute(
                from: location.currentCoordinate,
                to: place,
                mode: selectedMode
            )
            activeRoute = outcome.route
            sharedRoute = outcome.route
            if let warn = outcome.warningBannerMessage {
                apiAlertMessage = warn
            }
            isCalculatingRoute = false
        }
    }

    private func startPhoneNavigation(with route: ComputedRoute) {
        PhoneHaptics.success()
        currentStepIndex = 0
        last300mStep = -1
        last120mStep = -1
        last35mStep = -1
        isVoiceMuted = !cfg.voiceGuidanceEnabled
        isNavigatingOnPhone = true
        UIApplication.shared.isIdleTimerDisabled = cfg.keepScreenAwake

        if cfg.autoSendRouteToWatch {
            sync.sendRouteToWatch(route)
        }

        let step = activeNavigationStep(for: route)
        if !isVoiceMuted {
            PhoneVoiceGuide.shared.speak("Bắt đầu dẫn đường tới \(route.destination.name). \(step.instruction)")
        }
        moveCamera(to: location.currentCoordinate, zoom: 17.2)
    }

    private func stopPhoneNavigation() {
        PhoneHaptics.warning()
        isNavigatingOnPhone = false
        UIApplication.shared.isIdleTimerDisabled = false
        PhoneVoiceGuide.shared.stop()
    }

    private func activeNavigationStep(for route: ComputedRoute) -> RouteStep {
        guard !route.steps.isEmpty else {
            return RouteStep(
                instruction: "Đi tới \(route.destination.name)",
                streetName: route.destination.name,
                distanceMeters: route.totalDistanceMeters,
                durationSeconds: route.totalDurationSeconds,
                maneuver: .straight,
                latitude: route.destination.latitude,
                longitude: route.destination.longitude
            )
        }
        return route.steps[min(currentStepIndex, route.steps.count - 1)]
    }

    private func nextNavigationStep(for route: ComputedRoute) -> RouteStep? {
        let next = currentStepIndex + 1
        guard route.steps.indices.contains(next) else { return nil }
        return route.steps[next]
    }

    private func distanceToNextTurnMeters(for route: ComputedRoute) -> Double {
        let nextIdx = min(currentStepIndex + 1, max(0, route.steps.count - 1))
        let target = route.steps.indices.contains(nextIdx)
            ? route.steps[nextIdx].coordinate
            : route.destination.coordinate
        return WebMercator.distanceMeters(from: location.currentCoordinate, to: target)
    }

    private func remainingRouteMeters(for route: ComputedRoute) -> Double {
        let distNext = distanceToNextTurnMeters(for: route)
        let tail = route.steps.dropFirst(min(currentStepIndex + 1, route.steps.count)).reduce(0.0) { $0 + $1.distanceMeters }
        return max(distNext, distNext + tail)
    }

    private func handlePhoneNavigationTick() {
        guard let route = activeRoute else { return }
        let dist = distanceToNextTurnMeters(for: route)
        let step = activeNavigationStep(for: route)

        if cfg.announceDistanceThresholds && !isVoiceMuted {
            if dist <= 300 && dist > 120 && last300mStep != currentStepIndex {
                last300mStep = currentStepIndex
                PhoneVoiceGuide.shared.speak("Còn 300 mét, \(step.instruction)")
            } else if dist <= 120 && dist > 35 && last120mStep != currentStepIndex {
                last120mStep = currentStepIndex
                PhoneHaptics.light()
                PhoneVoiceGuide.shared.speak("Còn 100 mét, \(step.instruction)")
            } else if dist <= 35 && last35mStep != currentStepIndex {
                last35mStep = currentStepIndex
                PhoneHaptics.medium()
                PhoneVoiceGuide.shared.speak(step.instruction)
            }
        }

        if dist < 24 && currentStepIndex < route.steps.count - 1 {
            currentStepIndex += 1
        } else if currentStepIndex == route.steps.count - 1 && dist < 25 {
            PhoneHaptics.success()
            if !isVoiceMuted {
                PhoneVoiceGuide.shared.speak("Bạn đã đến \(route.destination.name)")
            }
            stopPhoneNavigation()
            showToast("Bạn đã đến \(route.destination.name)")
            return
        }

        // Tự động tính lại đường khi lệch khỏi tuyến vượt ngưỡng cấu hình
        if cfg.autoRerouteEnabled && !isRerouting && !route.polyline.isEmpty && Date().timeIntervalSince(lastRerouteTime) > 15 {
            let minDist = route.polyline.reduce(Double.greatestFiniteMagnitude) { best, pt in
                min(best, WebMercator.distanceMeters(from: location.currentCoordinate, to: pt.clLocation))
            }
            if minDist > cfg.rerouteThresholdMeters {
                isRerouting = true
                lastRerouteTime = Date()
                Task {
                    let outcome = await SmartRouteEngine.shared.computeRoute(
                        from: location.currentCoordinate,
                        to: route.destination,
                        mode: route.mode
                    )
                    activeRoute = outcome.route
                    sharedRoute = outcome.route
                    currentStepIndex = 0
                    isRerouting = false
                    if !isVoiceMuted {
                        PhoneVoiceGuide.shared.speak("Đã tính lại tuyến đường mới")
                    }
                }
            }
        }
    }

    private func moveCamera(to coord: CLLocationCoordinate2D, zoom: Double) {
        mapCenter = coord
        mapZoom = zoom
        cameraRequestId &+= 1
    }

    private func distanceLabel(to coord: CLLocationCoordinate2D) -> String {
        let meters = WebMercator.distanceMeters(from: location.currentCoordinate, to: coord)
        return cfg.distanceUnit.formatDistance(meters: meters)
    }

    private func openInExternalGoogleMaps(place: VietnamPlace) {
        let modeParam: String = {
            switch selectedMode {
            case .motorbike: return "two-wheeler"
            case .car: return "driving"
            case .bicycle: return "bicycling"
            case .walking: return "walking"
            }
        }()
        let webMode: String = {
            switch selectedMode {
            case .walking: return "walking"
            case .bicycle: return "bicycling"
            default: return "driving"
            }
        }()
        let appURLString = "comgooglemaps://?daddr=\(place.latitude),\(place.longitude)&directionsmode=\(modeParam)"
        let webURLString = "https://www.google.com/maps/dir/?api=1&destination=\(place.latitude),\(place.longitude)&travelmode=\(webMode)"
        if let appURL = URL(string: appURLString), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: webURLString) {
            UIApplication.shared.open(webURL)
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toastMessage = message }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if toastMessage == message {
                withAnimation { toastMessage = nil }
            }
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - Sheet chọn nhanh lớp bản đồ ngay trên màn hình Bản đồ iPhone

struct PhoneMapLayersSheet: View {
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var sdkManager: GoogleMapsSDKManager
    let onJumpTo: (CLLocationCoordinate2D, Double) -> Void
    let onOpenSettings: () -> Void

    private let quickRegions: [(name: String, lat: Double, lon: Double, zoom: Double)] = [
        ("Toàn Việt Nam (Hoàng Sa - Trường Sa)", 15.8, 108.5, 5.4),
        ("TP. Hà Nội", 21.0285, 105.8542, 14.5),
        ("TP. Đà Nẵng", 16.0544, 108.2022, 14.0),
        ("TP. Hồ Chí Minh", 10.7769, 106.7009, 14.5),
        ("TP. Cần Thơ", 10.0452, 105.7469, 14.0)
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Động cơ Bản đồ") {
                    ForEach(MapEngine.allCases) { engine in
                        Button {
                            PhoneHaptics.light()
                            settingsStore.settings.mapEngine = engine
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: engine.symbolName)
                                    .foregroundColor(settingsStore.settings.mapEngine == engine ? .blue : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(engine.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text(engine.subtitle)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if settingsStore.settings.mapEngine == engine {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                    }

                    if settingsStore.settings.mapEngine == .googleMaps && !settingsStore.hasGoogleMapsAPIKey {
                        Button {
                            onOpenSettings()
                        } label: {
                            Label("Nhập Google Maps API Key trong Cài đặt", systemImage: "key.fill")
                                .foregroundColor(.orange)
                        }
                    }
                }

                Section("Kiểu hiển thị Bản đồ") {
                    Picker("Kiểu nền", selection: $settingsStore.settings.googleMapType) {
                        ForEach(GoogleMapDisplayType.allCases) { style in
                            Label(style.displayName, systemImage: style.symbolName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Màu giao diện bản đồ", selection: $settingsStore.settings.mapColorScheme) {
                        ForEach(MapColorSchemePreference.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                }

                Section("Lớp thông minh") {
                    Toggle("Giao thông trực tiếp (Traffic)", isOn: $settingsStore.settings.showTrafficLayer)
                    Toggle("Tòa nhà 3D", isOn: $settingsStore.settings.show3DBuildings)
                    Toggle("La bàn bản đồ", isOn: $settingsStore.settings.showCompass)
                    Toggle("Nhãn Hoàng Sa & Trường Sa (VN)", isOn: $settingsStore.settings.showSovereigntyLabels)
                }

                Section("Xem nhanh khu vực Việt Nam") {
                    ForEach(quickRegions, id: \.name) { reg in
                        Button {
                            PhoneHaptics.light()
                            onJumpTo(CLLocationCoordinate2D(latitude: reg.lat, longitude: reg.lon), reg.zoom)
                        } label: {
                            Label(reg.name, systemImage: "mappin.and.ellipse")
                        }
                    }
                }
            }
            .navigationTitle("Lớp bản đồ")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Danh sách chi tiết từng ngã rẽ trên iPhone

struct PhoneRouteStepsListView: View {
    let route: ComputedRoute
    let unit: DistanceUnit

    var body: some View {
        List {
            Section {
                HStack {
                    Label(route.mode.displayName, systemImage: route.mode.symbolName)
                        .font(.subheadline.bold())
                    Spacer()
                    Text("\(route.formattedDuration) • \(route.formattedDistance(unit: unit))")
                        .font(.subheadline.bold())
                        .foregroundColor(.green)
                }
            } header: {
                Text("Lộ trình tới \(route.destination.name)")
            }

            Section("Chỉ dẫn từng ngã rẽ (\(route.steps.count) bước)") {
                ForEach(Array(route.steps.enumerated()), id: \.element.id) { idx, step in
                    HStack(spacing: 12) {
                        Image(systemName: step.maneuver.symbolName)
                            .font(.headline)
                            .foregroundColor(.blue)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(idx + 1). \(step.instruction)")
                                .font(.subheadline.weight(.medium))
                            if step.distanceMeters > 0 {
                                Text(unit.formatDistance(meters: step.distanceMeters))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("Chi tiết ngã rẽ")
        .navigationBarTitleDisplayMode(.inline)
    }
}
