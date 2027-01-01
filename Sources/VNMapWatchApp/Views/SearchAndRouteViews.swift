import SwiftUI
import CoreLocation
import WatchKit

/// Màn hình Tìm kiếm kiểu G Navigation: Nhà / Cơ quan 1 chạm + Giọng nói tiếng Việt + Lịch sử gần đây + Tiện ích VN.
struct WatchSearchView: View {
    let userLocation: CLLocationCoordinate2D
    let onSelectPlace: (VietnamPlace) -> Void

    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @State private var query: String = ""
    @State private var results: [VietnamPlace] = VietnamPlace.featuredVietnamPlaces
    @State private var isLoading: Bool = false

    private let quickCategories: [(title: String, icon: String, color: Color)] = [
        ("Cây xăng", "fuelpump.fill", .orange),
        ("Trạm sạc điện", "bolt.car.fill", .green),
        ("Bệnh viện", "cross.case.fill", .red),
        ("Cà phê", "cup.and.saucer.fill", .brown),
        ("ATM", "banknote.fill", .cyan),
        ("Bãi gửi xe", "parkingsign.circle.fill", .blue)
    ]

    var body: some View {
        List {
            Section {
                TextField("Nói hoặc nhập địa chỉ VN...", text: $query)
                    .onSubmit { performSearch() }
            } header: {
                Text("Tìm địa điểm Việt Nam")
            }

            if query.isEmpty {
                // Phím tắt Nhà / Cơ quan chuẩn G Navigation
                Section("Đi nhanh 1 chạm") {
                    HStack(spacing: 6) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            if let home = savedStore.homePlace {
                                onSelectPlace(home)
                            } else {
                                savedStore.setHome(coordinate: userLocation)
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: "house.fill")
                                    .foregroundColor(.green)
                                    .font(.system(size: 16))
                                Text(savedStore.homePlace != nil ? "Về Nhà" : "Lưu Nhà")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.green.opacity(0.18))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            if let work = savedStore.workPlace {
                                onSelectPlace(work)
                            } else {
                                savedStore.setWork(coordinate: userLocation)
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: "building.2.fill")
                                    .foregroundColor(.cyan)
                                    .font(.system(size: 16))
                                Text(savedStore.workPlace != nil ? "Cơ quan" : "Lưu C.Quan")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.cyan.opacity(0.18))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if !savedStore.recentPlaces.isEmpty {
                    Section("Gần đây") {
                        ForEach(savedStore.recentPlaces.prefix(5)) { place in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                onSelectPlace(place)
                            } label: {
                                HStack {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundColor(.yellow)
                                        .font(.system(size: 12))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(place.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                        Text(formatDist(to: place))
                                            .font(.system(size: 10))
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Tiện ích quanh bạn") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(quickCategories, id: \.title) { cat in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                performCategorySearch(cat.title)
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: cat.icon)
                                        .foregroundColor(cat.color)
                                        .font(.system(size: 16))
                                    Text(cat.title)
                                        .font(.system(size: 10, weight: .medium))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.gray.opacity(0.22))
                                .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            Section(isLoading ? "Đang tìm..." : "Địa điểm Việt Nam (\(results.count))") {
                if isLoading {
                    ProgressView()
                } else {
                    ForEach(results) { place in
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            savedStore.addRecent(place)
                            onSelectPlace(place)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                HStack {
                                    Text(place.category)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(.cyan)
                                    Spacer()
                                    Text(formatDist(to: place))
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                if !place.address.isEmpty {
                                    Text(place.address)
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Tìm kiếm")
    }

    private func performSearch() {
        isLoading = true
        Task {
            results = await VietnamSearchService.shared.search(query: query, near: userLocation)
            isLoading = false
        }
    }

    private func performCategorySearch(_ category: String) {
        query = category
        isLoading = true
        Task {
            results = await VietnamSearchService.shared.searchNearby(categoryVietnamese: category, near: userLocation)
            isLoading = false
        }
    }

    private func formatDist(to place: VietnamPlace) -> String {
        let m = WebMercator.distanceMeters(from: userLocation, to: place.coordinate)
        return m >= 1000 ? String(format: "%.1f km", m / 1000.0) : "\(Int(m)) m"
    }
}

/// Màn hình chọn phương tiện (Xe máy / Ô tô / Đi bộ) và xem trước lộ trình Valhalla tiếng Việt.
struct WatchRouteSelectionView: View {
    let origin: CLLocationCoordinate2D
    let destination: VietnamPlace
    let onStartNavigation: (ComputedRoute) -> Void

    @State private var selectedMode: TravelMode = .motorbike
    @State private var route: ComputedRoute?
    @State private var isCalculating: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(destination.name)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(2)

                // Chọn phương tiện: Nút cao 44pt bấm siêu nhạy
                HStack(spacing: 5) {
                    ForEach(TravelMode.allCases) { mode in
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            selectedMode = mode
                            calculateRoute()
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: mode.symbolName)
                                    .font(.system(size: 15))
                                Text(mode.displayName)
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selectedMode == mode ? Color.green : Color.gray.opacity(0.25))
                            .foregroundColor(selectedMode == mode ? .black : .white)
                            .cornerRadius(10)
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(selectedMode.subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)

                if isCalculating {
                    HStack {
                        ProgressView()
                        Text("Đang tính đường...")
                            .font(.system(size: 12))
                    }
                    .padding(.vertical, 8)
                } else if let route {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(route.formattedDuration)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(.green)
                            Spacer()
                            Text(route.formattedDistance(unit: AppSettingsStore.shared.settings.distanceUnit))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.cyan)
                        }
                        if route.isOfflineFallback {
                            Text("Chế độ dẫn hướng ngoại tuyến")
                                .font(.system(size: 10))
                                .foregroundColor(.orange)
                        } else {
                            Text("\(route.steps.count) chỉ dẫn chi tiết tiếng Việt")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(8)
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)

                    Button {
                        WKInterfaceDevice.current().play(.start)
                        SavedPlacesStore.shared.addRecent(destination)
                        onStartNavigation(route)
                    } label: {
                        Label("BẮT ĐẦU ĐI", systemImage: "location.north.fill")
                            .font(.system(size: 14, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Lộ trình")
        .onAppear {
            selectedMode = AppSettingsStore.shared.settings.defaultTravelMode
            calculateRoute()
        }
    }

    private func calculateRoute() {
        isCalculating = true
        Task {
            route = await ValhallaRouteService.shared.computeRoute(
                from: origin,
                to: destination,
                mode: selectedMode,
                settings: AppSettingsStore.shared.settings
            )
            isCalculating = false
        }
    }
}
