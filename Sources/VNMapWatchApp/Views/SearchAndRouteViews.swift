import SwiftUI
import CoreLocation
import WatchKit

/// Màn hình Ra lệnh Giọng nói tiếng Việt trực tiếp trên Apple Watch:
/// Nói tự nhiên ("Về nhà", "Đến cơ quan", "Tìm cây xăng", "Lưu điểm này", "Dẫn đường đến Hồ Hoàn Kiếm").
struct WatchVoiceCommandView: View {
    let userLocation: CLLocationCoordinate2D
    let onSelectPlace: (VietnamPlace) -> Void
    let onToggle3D: () -> Void
    let onSavedFavorite: (VietnamPlace) -> Void

    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @State private var spokenText: String = ""
    @State private var statusText: String = "Chạm ô micro bên dưới và nói tiếng Việt"
    @State private var isProcessing: Bool = false

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    private let sampleCommands: [(label: String, command: String, icon: String)] = [
        ("Về Nhà ngay", "Về nhà", "house.fill"),
        ("Đến Cơ quan", "Đến cơ quan", "building.2.fill"),
        ("Tìm Cây xăng gần nhất", "Tìm cây xăng", "fuelpump.fill"),
        ("Lưu vị trí này ★", "Lưu điểm này", "star.circle.fill")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(vnGold)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Trợ lý Giọng nói")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundColor(.white)
                        Text("Nói tiếng Việt trên Watch")
                            .font(.system(size: 9.5))
                            .foregroundColor(vnGold)
                    }
                    Spacer()
                }
                .padding(8)
                .background(vnCrimson.opacity(0.32))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(vnGold.opacity(0.45), lineWidth: 1))
                .cornerRadius(12)

                // Ô nhập liệu mặc định kích hoạt Micro Đọc chính tả (Dictation) trên watchOS
                TextField("🎙️ Nói lệnh hoặc địa chỉ...", text: $spokenText)
                    .onSubmit {
                        executeVoiceCommand(spokenText)
                    }

                if isProcessing {
                    HStack(spacing: 6) {
                        ProgressView()
                        Text("Đang thực hiện lệnh...")
                            .font(.system(size: 11))
                    }
                } else {
                    Text(statusText)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }

                // Lệnh nhanh 1 chạm không cần gõ
                VStack(spacing: 5) {
                    ForEach(sampleCommands, id: \.command) { item in
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            executeVoiceCommand(item.command)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(vnGold)
                                    .frame(width: 20)
                                Text(item.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(Color.gray.opacity(0.24))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Ra lệnh 🎙️")
    }

    private func executeVoiceCommand(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let intent = WatchVoiceCommandParser.parse(trimmed)
        switch intent {
        case .goHome:
            if let home = savedStore.homePlace {
                VietnameseVoiceGuide.shared.speak("Đang dẫn đường về nhà riêng.")
                onSelectPlace(home)
            } else {
                savedStore.setHome(coordinate: userLocation)
                statusText = "Đã lưu vị trí hiện tại làm Nhà riêng."
                VietnameseVoiceGuide.shared.speak("Đã lưu vị trí hiện tại làm nhà riêng.")
            }

        case .goWork:
            if let work = savedStore.workPlace {
                VietnameseVoiceGuide.shared.speak("Đang dẫn đường tới cơ quan.")
                onSelectPlace(work)
            } else {
                savedStore.setWork(coordinate: userLocation)
                statusText = "Đã lưu vị trí hiện tại làm Cơ quan."
                VietnameseVoiceGuide.shared.speak("Đã lưu vị trí hiện tại làm cơ quan.")
            }

        case .parkHere:
            let saved = savedStore.saveParkedLocation(coordinate: userLocation)
            UserDefaults.standard.set("🅿️ \(saved.name)", forKey: "vietdo_widget_parked_label")
            WKInterfaceDevice.current().play(.success)
            VietnameseVoiceGuide.shared.speak("Đã ghim vị trí đỗ xe hiện tại.")
            onSavedFavorite(saved)

        case .findParkedCar:
            if let parked = savedStore.parkedLocation {
                VietnameseVoiceGuide.shared.speak("Đang dẫn đường quay lại chỗ đỗ xe.")
                onSelectPlace(parked)
            } else {
                statusText = "Chưa có vị trí đỗ xe nào được ghim."
                VietnameseVoiceGuide.shared.speak("Bạn chưa ghim vị trí đỗ xe.")
            }

        case .saveCurrentFavorite(let label):
            let saved = savedStore.saveCurrentAsFavorite(coordinate: userLocation, label: label)
            WKInterfaceDevice.current().play(.success)
            VietnameseVoiceGuide.shared.speak("Đã lưu \(saved.name) vào danh sách điểm hay đến.")
            onSavedFavorite(saved)

        case .toggle3D:
            onToggle3D()

        case .stopNavigation:
            statusText = "Bạn hiện chưa ở trong phiên dẫn đường."

        case .searchCategory(let cat):
            isProcessing = true
            statusText = "Đang tìm \(cat) gần bạn..."
            Task {
                let hits = await VietnamSearchService.shared.searchNearby(categoryVietnamese: cat, near: userLocation)
                isProcessing = false
                if let first = hits.first {
                    VietnameseVoiceGuide.shared.speak("Đã tìm thấy \(first.name). Bắt đầu lộ trình.")
                    onSelectPlace(first)
                } else {
                    statusText = "Không tìm thấy \(cat) quanh đây."
                }
            }

        case .navigateToQuery(let q):
            isProcessing = true
            statusText = "Đang tìm \"\(q)\"..."
            Task {
                let hits = await VietnamSearchService.shared.search(query: q, near: userLocation)
                isProcessing = false
                if let first = hits.first {
                    VietnameseVoiceGuide.shared.speak("Dẫn đường đến \(first.name).")
                    onSelectPlace(first)
                } else {
                    statusText = "Không tìm thấy \"\(q)\". Hãy nói rõ tên đường."
                }
            }
        }
    }
}

/// Màn hình Điểm Hay Đến (Nhà riêng, Cơ quan, Đỗ xe 🅿️, Yêu thích ★, Vị trí khẩn cấp & Luôn sáng).
struct WatchSavedPlacesView: View {
    let userLocation: CLLocationCoordinate2D
    let onSelectPlace: (VietnamPlace) -> Void
    let onOpenSearch: () -> Void
    let onFeedback: (String) -> Void

    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @ObservedObject private var alwaysOn = WatchAlwaysOnSessionManager.shared
    @State private var newLabel: String = ""

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    var body: some View {
        List {
            Section("Đi nhanh 1 chạm") {
                HStack(spacing: 6) {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        if let home = savedStore.homePlace {
                            onSelectPlace(home)
                        } else {
                            savedStore.setHome(coordinate: userLocation)
                            onFeedback("Đã lưu Nhà riêng")
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "house.fill")
                                .foregroundColor(.green)
                                .font(.system(size: 16))
                            Text(savedStore.homePlace != nil ? "Về Nhà" : "Lưu Nhà")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.green.opacity(0.2))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        if let work = savedStore.workPlace {
                            onSelectPlace(work)
                        } else {
                            savedStore.setWork(coordinate: userLocation)
                            onFeedback("Đã lưu Cơ quan")
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "building.2.fill")
                                .foregroundColor(.cyan)
                                .font(.system(size: 16))
                            Text(savedStore.workPlace != nil ? "Cơ quan" : "Lưu C.Quan")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.cyan.opacity(0.2))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Button {
                    WKInterfaceDevice.current().play(.click)
                    onOpenSearch()
                } label: {
                    Label("Tìm địa chỉ mới...", systemImage: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(vnGold)
                }
            }

            Section("Đỗ xe 🅿️ & Tìm xe") {
                Button {
                    WKInterfaceDevice.current().play(.success)
                    let saved = savedStore.saveParkedLocation(coordinate: userLocation)
                    UserDefaults.standard.set("🅿️ \(saved.name)", forKey: "vietdo_widget_parked_label")
                    onFeedback("Đã ghim 🅿️ vị trí đỗ xe")
                } label: {
                    Label("Ghim vị trí đỗ xe tại đây", systemImage: "parkingsign.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(vnGold)
                }

                if let parked = savedStore.parkedLocation {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        onSelectPlace(parked)
                    } label: {
                        HStack {
                            Image(systemName: "figure.walk.circle.fill")
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Tìm xe: \(parked.name)")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .lineLimit(1)
                                Text(formatDist(to: parked))
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Lưu vị trí hiện tại ★") {
                TextField("Tên gợi nhớ (VD: Trường con)...", text: $newLabel)
                Button {
                    WKInterfaceDevice.current().play(.success)
                    let saved = savedStore.saveCurrentAsFavorite(coordinate: userLocation, label: newLabel)
                    newLabel = ""
                    onFeedback("Đã lưu ★ \(saved.name)")
                } label: {
                    Label("Lưu ngay vị trí đang đứng", systemImage: "star.badge.plus.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                }
                .listRowBackground(vnCrimson.opacity(0.85))
            }

            if !savedStore.favoritePlaces.isEmpty {
                Section("Điểm hay đến (\(savedStore.favoritePlaces.count))") {
                    ForEach(savedStore.favoritePlaces) { place in
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            onSelectPlace(place)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "star.fill")
                                    .foregroundColor(vnGold)
                                    .font(.system(size: 12))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(place.name)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .lineLimit(1)
                                    Text(formatDist(to: place))
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            savedStore.removeFavorite(savedStore.favoritePlaces[idx])
                        }
                    }
                }
            }

            Section("Vị trí Khẩn cấp (WGS-84)") {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: "%.5f°N, %.5f°E", userLocation.latitude, userLocation.longitude))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(vnGold)
                    Text("Đọc nhanh tọa độ này cho cứu hộ / người thân khi cần hỗ trợ.")
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary)
                }
            }

            Section("Màn hình Apple Watch") {
                Toggle(isOn: Binding(
                    get: { alwaysOn.keepAwakeEnabled },
                    set: { enabled in
                        alwaysOn.keepAwakeEnabled = enabled
                        if enabled { alwaysOn.startIfNeeded() } else { alwaysOn.stop() }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Luôn chạy & sáng")
                            .font(.system(size: 12, weight: .bold))
                        Text("Hiển thị đường liên tục khi lái xe")
                            .font(.system(size: 9.5))
                            .foregroundColor(.secondary)
                    }
                }
                .tint(.green)
            }
        }
        .navigationTitle("Hay đến ★")
    }

    private func formatDist(to place: VietnamPlace) -> String {
        let m = WebMercator.distanceMeters(from: userLocation, to: place.coordinate)
        return m >= 1000 ? String(format: "%.1f km", m / 1000.0) : "\(Int(m)) m"
    }
}

/// Màn hình Tìm kiếm kiểu ViệtĐồ: Nhà / Cơ quan 1 chạm + Giọng nói tiếng Việt + Lịch sử gần đây + Tiện ích VN.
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
                if !savedStore.favoritePlaces.isEmpty {
                    Section("Điểm hay đến ★") {
                        ForEach(savedStore.favoritePlaces.prefix(4)) { place in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                onSelectPlace(place)
                            } label: {
                                HStack {
                                    Image(systemName: "star.fill")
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

/// Màn hình chọn phương tiện (Xe máy / Ô tô / Đi bộ), Ghim điểm hay đến ★ và xem trước lộ trình Valhalla tiếng Việt.
struct WatchRouteSelectionView: View {
    let origin: CLLocationCoordinate2D
    let destination: VietnamPlace
    let onStartNavigation: (ComputedRoute) -> Void

    @ObservedObject private var savedStore = SavedPlacesStore.shared
    @State private var selectedMode: TravelMode = .motorbike
    @State private var route: ComputedRoute?
    @State private var isCalculating: Bool = false

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 6) {
                    Text(destination.name)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        WKInterfaceDevice.current().play(.success)
                        savedStore.toggleFavorite(destination)
                    } label: {
                        Image(systemName: savedStore.isFavorite(destination) ? "star.fill" : "star")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(vnGold)
                            .frame(width: 32, height: 32)
                            .background(Color.gray.opacity(0.24))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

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
                            .background(selectedMode == mode ? vnCrimson : Color.gray.opacity(0.25))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(selectedMode == mode ? vnGold : Color.clear, lineWidth: 1)
                            )
                            .foregroundColor(.white)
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
                                .foregroundColor(vnGold)
                            Spacer()
                            Text(route.formattedDistance(unit: AppSettingsStore.shared.settings.distanceUnit))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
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
                    .background(Color.gray.opacity(0.22))
                    .cornerRadius(10)

                    Button {
                        WKInterfaceDevice.current().play(.start)
                        SavedPlacesStore.shared.addRecent(destination)
                        onStartNavigation(route)
                    } label: {
                        Label("BẮT ĐẦU ĐI 3D", systemImage: "location.north.fill")
                            .font(.system(size: 13.5, weight: .heavy))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(vnCrimson)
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
