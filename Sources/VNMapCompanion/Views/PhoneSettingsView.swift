import SwiftUI
import CoreLocation
import UIKit

/// Màn hình Cài đặt chi tiết cho ứng dụng ViệtĐồ G-Nav trên iPhone:
/// - Cấu hình & kiểm tra kết nối Google Maps Platform (API Key lưu Keychain, Cloud Map ID)
/// - Tùy biến hiển thị bản đồ (Động cơ, kiểu bản đồ, Dark OLED, giao thông, 3D, chủ quyền biển đảo)
/// - Tùy chọn định tuyến thông minh (Xe máy/Ô tô, tránh cao tốc/trạm BOT/phà, đơn vị đo, lệch tuyến)
/// - Giọng nói dẫn đường tiếng Việt/Anh, tốc độ đọc, nghe thử & rung phản hồi
/// - Quản lý Nhà riêng / Cơ quan, đồng bộ tức thì sang Apple Watch, dọn cache & máy chủ nâng cao
struct PhoneSettingsView: View {
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var savedStore: SavedPlacesStore
    @ObservedObject var tileProvider: VietnamTileProvider
    @ObservedObject var sync: WatchSyncService
    @ObservedObject var location: PhoneLocationManager
    @ObservedObject var sdkManager: GoogleMapsSDKManager
    @ObservedObject var downloader: OfflinePackDownloader
    @ObservedObject private var updater = AppUpdateService.shared

    @State private var apiKeyDraft: String = ""
    @State private var mapIDDraft: String = ""
    @State private var revealAPIKey: Bool = false
    @State private var isTestingAPI: Bool = false
    @State private var isSimulatingAlert: Bool = false
    @State private var apiTestStatus: String?
    @State private var apiTestSucceeded: Bool = false

    @State private var valhallaURLDraft: String = ""
    @State private var cdnURLDraft: String = ""
    @State private var cacheSizeMB: Double = 0.0
    @State private var showResetConfirm: Bool = false
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            Form {
                // 0. Cập nhật ứng dụng trực tiếp trên iPhone qua BariStore (Miễn phí $0, không cần cắm PC)
                Section {
                    HStack {
                        Label("Phiên bản đang cài", systemImage: updater.hasUpdateAvailable ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                            .foregroundColor(updater.hasUpdateAvailable ? .green : .blue)
                        Spacer()
                        Text("v\(updater.currentVersion) (Build \(updater.currentBuild))")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                    }

                    Text(updater.statusMessage)
                        .font(.caption)
                        .foregroundColor(updater.hasUpdateAvailable ? .green : .secondary)

                    if let rel = updater.latestRelease, !rel.releaseNotes.isEmpty {
                        Text(rel.releaseNotes)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(5)
                    }

                    HStack(spacing: 10) {
                        Button {
                            PhoneHaptics.light()
                            Task { await updater.checkForUpdates(silent: false) }
                        } label: {
                            if updater.isChecking {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label("Kiểm tra mới", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(updater.isChecking)

                        Button {
                            PhoneHaptics.success()
                            updater.openInstallInBariStore()
                        } label: {
                            Label(updater.hasUpdateAvailable ? "Cập nhật qua BariStore" : "Cài qua BariStore", systemImage: "arrow.down.app.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }

                    Button {
                        PhoneHaptics.light()
                        updater.openAddSourceInBariStore()
                    } label: {
                        Label(
                            updater.isBariStoreInstalled ? "Thêm nguồn ViệtĐồ vào BariStore (1 chạm)" : "Thêm nguồn vào BariStore (1 chạm)",
                            systemImage: "plus.app.fill"
                        )
                        .font(.caption.weight(.semibold))
                    }

                    HStack(spacing: 12) {
                        Button {
                            PhoneHaptics.light()
                            updater.copyBariStoreSourceURL()
                        } label: {
                            Label("Sao chép link nguồn BariStore", systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        Spacer()
                        Link(destination: AppUpdateService.githubReleasesPageURL) {
                            Label("Mở GitHub Releases", systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }
                } header: {
                    Text("Cập nhật Ứng dụng qua BariStore (Miễn phí • Không cần PC)")
                } footer: {
                    Text("Cài BariStore trên iPhone để cài đặt & cập nhật trực tiếp mà không cần máy tính. Thêm nguồn ViệtĐồ 1 lần, mỗi khi có bản mới chỉ cần mở BariStore bấm Cập nhật ngay (hỗ trợ Apple ID miễn phí 0đ, tối ưu 2 App ID iPhone & Apple Watch).")
                }

                // 1. Cá nhân hóa Bản sắc Việt
                Section("Cá nhân hóa Bản sắc Việt") {
                    Picker("Chủ đề bản sắc", selection: $settingsStore.settings.vietTheme) {
                        Text("Sơn Mài Hoàng Thành (Đỏ vàng son)").tag("sonmai")
                        Text("Ngọc Bích Hạ Long (Xanh ngọc)").tag("ngocbich")
                        Text("Đêm Phố Cổ (OLED tối giản)").tag("pho-co")
                    }

                    HStack {
                        Text("Tên người lái")
                        Spacer()
                        TextField("Tên tài xế", text: $settingsStore.settings.driverName)
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Biển số xe")
                        Spacer()
                        TextField("Biển số xe", text: $settingsStore.settings.licensePlate)
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(.secondary)
                    }
                }

                // 2. Cảnh báo Tốc độ & Biển báo QCVN 41
                Section {
                    Toggle("Đồng hồ tốc độ HUD & biển P.127", isOn: $settingsStore.settings.showSpeedHud)
                    Toggle("Cảnh báo Camera phạt nguội & Biển báo AI", isOn: $settingsStore.settings.showTrafficSignsHud)

                    Picker("Dung sai tốc độ cảnh báo", selection: $settingsStore.settings.speedToleranceKmh) {
                        Text("Chuẩn xác (+0 km/h)").tag(0.0)
                        Text("Thực tế (+3 km/h)").tag(3.0)
                        Text("Linh hoạt (+5 km/h)").tag(5.0)
                    }

                    Button {
                        PhoneHaptics.warning()
                        isSimulatingAlert = true
                        Task {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            isSimulatingAlert = false
                        }
                    } label: {
                        HStack {
                            Label(isSimulatingAlert ? "Đang phát cảnh báo thử nghiệm..." : "Nghe thử âm báo & rung vượt tốc", systemImage: "speaker.wave.3.fill")
                            Spacer()
                            if isSimulatingAlert {
                                ProgressView()
                            }
                        }
                    }
                } header: {
                    Text("Cảnh báo Tốc độ & Biển báo QCVN 41")
                } footer: {
                    Text("Tự động nhận diện biển P.127, biển khu đông dân cư R.420/R.421 và camera giám sát tốc độ chuẩn quy chuẩn kỹ thuật quốc gia QCVN 41:2019/BGTVT.")
                }

                // 3. Cấu hình Google Maps Platform
                Section {
                    HStack {
                        Label("Trạng thái SDK", systemImage: sdkManager.isSDKConfigured ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(sdkManager.isSDKConfigured ? .green : .orange)
                        Spacer()
                        Text(sdkManager.isSDKConfigured ? "Đã kích hoạt" : (settingsStore.hasGoogleMapsAPIKey ? "Sẵn sàng" : "Chưa có Key"))
                            .font(.caption.bold())
                            .foregroundColor(sdkManager.isSDKConfigured ? .green : .orange)
                    }

                    HStack(spacing: 8) {
                        Group {
                            if revealAPIKey {
                                TextField("Nhập Google Maps API Key (lưu Keychain)...", text: $apiKeyDraft)
                            } else {
                                SecureField("Nhập Google Maps API Key (lưu Keychain)...", text: $apiKeyDraft)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline)

                        Button {
                            revealAPIKey.toggle()
                        } label: {
                            Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    TextField("Cloud Map ID (tùy chọn cho Advanced Markers)", text: $mapIDDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline)

                    HStack(spacing: 10) {
                        Button {
                            saveGoogleMapsCredentials()
                        } label: {
                            Label("Lưu Key", systemImage: "key.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)

                        Button {
                            testGoogleMapsAPIKey()
                        } label: {
                            if isTestingAPI {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label("Kiểm tra", systemImage: "network")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isTestingAPI)
                    }

                    if let apiTestStatus {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: apiTestSucceeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundColor(apiTestSucceeded ? .green : .red)
                            Text(apiTestStatus)
                                .font(.caption)
                                .foregroundColor(apiTestSucceeded ? .green : .red)
                        }
                    }

                    if let url = URL(string: "https://console.cloud.google.com/google/maps-apis/credentials?utm_campaign=gmp_git_agentskills_v1&utm_source=antigravity") {
                        Link(destination: url) {
                            Label("Mở Google Cloud Console để tạo/giới hạn Key", systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }
                } header: {
                    Text("Google Maps Platform")
                } footer: {
                    Text("Khóa API được mã hóa an toàn trong iOS Keychain, không lưu cứng trong mã nguồn. Hãy giới hạn Key theo iOS Bundle ID: com.vietdowatch.app và chỉ bật Maps SDK for iOS, Places API (New), Routes API.")
                }

                // 4. Hiển thị & Lớp Bản đồ
                Section("Hiển thị & Lớp Bản đồ") {
                    Picker("Động cơ bản đồ iPhone", selection: $settingsStore.settings.mapEngine) {
                        ForEach(MapEngine.allCases) { engine in
                            Label(engine.displayName, systemImage: engine.symbolName).tag(engine)
                        }
                    }

                    NavigationLink {
                        PhoneOfflinePacksView(downloader: downloader)
                    } label: {
                        HStack {
                            Label("Bản đồ offline Việt Nam", systemImage: "arrow.down.circle.fill")
                                .foregroundColor(.green)
                            Spacer()
                            if let count = downloader.manifest?.packs.count, count > 0 {
                                Text("\(count) gói khả dụng")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Picker("Kiểu nền Google Maps", selection: $settingsStore.settings.googleMapType) {
                        ForEach(GoogleMapDisplayType.allCases) { type in
                            Label(type.displayName, systemImage: type.symbolName).tag(type)
                        }
                    }

                    Picker("Chế độ màu bản đồ", selection: $settingsStore.settings.mapColorScheme) {
                        ForEach(MapColorSchemePreference.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }

                    Picker("Kiểu bản đồ mặc định trên Watch", selection: $settingsStore.settings.watchMapTheme) {
                        ForEach(MapTheme.allCases) { theme in
                            Label(theme.displayName, systemImage: theme.symbolName).tag(theme)
                        }
                    }

                    Toggle("Hiển thị giao thông trực tiếp (Traffic)", isOn: $settingsStore.settings.showTrafficLayer)
                    Toggle("Hiển thị tòa nhà 3D", isOn: $settingsStore.settings.show3DBuildings)
                    Toggle("Hiển thị la bàn trên bản đồ", isOn: $settingsStore.settings.showCompass)
                    Toggle("Cử chỉ xoay & nghiêng 3D", isOn: $settingsStore.settings.enableTiltRotateGestures)
                    Toggle("Luôn hiển thị nhãn Hoàng Sa & Trường Sa (VN)", isOn: $settingsStore.settings.showSovereigntyLabels)
                }

                // 3. Định tuyến & Dẫn đường Thông minh
                Section {
                    Picker("Phương tiện mặc định", selection: $settingsStore.settings.defaultTravelMode) {
                        ForEach(TravelMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.symbolName).tag(mode)
                        }
                    }

                    Picker("Nguồn định tuyến", selection: $settingsStore.settings.routingProvider) {
                        ForEach(RoutingProvider.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }

                    Toggle("Tính đường theo kẹt xe trực tiếp", isOn: $settingsStore.settings.trafficAwareRouting)
                    Toggle("Tránh đường cao tốc (ưu tiên xe máy)", isOn: $settingsStore.settings.avoidHighways)
                    Toggle("Tránh trạm thu phí (BOT)", isOn: $settingsStore.settings.avoidTolls)
                    Toggle("Tránh tuyến phà", isOn: $settingsStore.settings.avoidFerries)

                    Picker("Đơn vị khoảng cách & tốc độ", selection: $settingsStore.settings.distanceUnit) {
                        ForEach(DistanceUnit.allCases) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }

                    Toggle("Tự động tính lại đường khi lệch tuyến", isOn: $settingsStore.settings.autoRerouteEnabled)

                    if settingsStore.settings.autoRerouteEnabled {
                        Picker("Ngưỡng phát hiện lệch tuyến", selection: $settingsStore.settings.rerouteThresholdMeters) {
                            Text("Nhạy (35 m)").tag(35.0)
                            Text("Cân bằng (55 m)").tag(55.0)
                            Text("Rộng (80 m)").tag(80.0)
                        }
                    }

                    Toggle("Giữ màn hình luôn sáng khi dẫn đường", isOn: $settingsStore.settings.keepScreenAwake)
                    Toggle("Tự động phát lộ trình sang Apple Watch", isOn: $settingsStore.settings.autoSendRouteToWatch)
                } header: {
                    Text("Định tuyến & Dẫn đường Thông minh")
                } footer: {
                    Text(settingsStore.settings.routingProvider.subtitle)
                }

                // 4. Giọng nói 3 cấp độ & Chế độ Đi phượt tiết kiệm pin (v8.1)
                Section {
                    Toggle("Đọc chỉ đường bằng giọng nói", isOn: $settingsStore.settings.voiceGuidanceEnabled)

                    Picker("Cấp độ giọng nói tiếng Việt", selection: $settingsStore.settings.voiceCoachLevel) {
                        ForEach(VoiceCoachLevel.allCases) { lvl in
                            Text(lvl.displayName).tag(lvl)
                        }
                    }

                    Text(settingsStore.settings.voiceCoachLevel.subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Picker("Ngôn ngữ chỉ đường", selection: $settingsStore.settings.voiceLanguage) {
                        ForEach(VoiceLanguageOption.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Tốc độ giọng đọc")
                            Spacer()
                            Text(String(format: "%.2fx", settingsStore.settings.voiceSpeechRate))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settingsStore.settings.voiceSpeechRate, in: 0.85...1.25, step: 0.05)
                    }

                    Toggle("Nhắc trước 300m / 120m / 35m", isOn: $settingsStore.settings.announceDistanceThresholds)
                    Toggle("Phản hồi rung báo rẽ (iPhone & Watch)", isOn: $settingsStore.settings.hapticFeedbackEnabled)
                    Toggle("Chế độ Đi phượt tiết kiệm pin (Endurance)", isOn: $settingsStore.settings.enduranceBatteryMode)

                    Button {
                        PhoneHaptics.medium()
                        let sample: String
                        if settingsStore.settings.voiceLanguage == .english {
                            sample = "In 100 meters, turn right onto Dinh Tien Hoang Street."
                        } else {
                            switch settingsStore.settings.voiceCoachLevel {
                            case .concise:
                                sample = "100 mét, xi-nhan, rẽ phải."
                            case .detailed:
                                sample = "Còn 200 mét, đi vào làn phải để rẽ phải vào đường Đinh Tiên Hoàng, sau đó đi thẳng, giới hạn 50 ki lô mét trên giờ."
                            case .camera300:
                                sample = "Cảnh báo! Phía trước 300 mét có camera phạt nguội, tốc độ tối đa 50 ki lô mét trên giờ."
                            }
                        }
                        PhoneVoiceGuide.shared.speak(sample, force: true)
                    } label: {
                        Label("Nghe thử cấp độ giọng nói đang chọn", systemImage: "speaker.wave.3.fill")
                    }
                } header: {
                    Text("Giọng nói 3 Cấp độ & Pin Phượt v8.1")
                } footer: {
                    Text("Chế độ Đi phượt tự giảm lọc GPS trên đường thẳng (>250m trước ngã rẽ) và tự tăng lại độ chính xác cao khi gần ngã rẽ, kéo dài gấp đôi thời lượng pin Apple Watch.")
                }

                // 5. Địa điểm Cá nhân & Đồng bộ Apple Watch
                Section("Địa điểm Cá nhân & Đồng bộ Watch") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Nhà riêng", systemImage: "house.fill")
                                .foregroundColor(.green)
                            Spacer()
                            if let home = savedStore.homePlace {
                                Text(home.address)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("Chưa lưu")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        HStack(spacing: 12) {
                            Button("Đặt theo GPS hiện tại") {
                                PhoneHaptics.success()
                                savedStore.setHome(
                                    coordinate: location.currentCoordinate,
                                    address: String(format: "%.5f, %.5f", location.currentCoordinate.latitude, location.currentCoordinate.longitude)
                                )
                                statusBanner = "Đã lưu Nhà riêng theo tọa độ GPS hiện tại."
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)

                            if savedStore.homePlace != nil {
                                Button("Xóa", role: .destructive) {
                                    savedStore.clearHome()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Cơ quan", systemImage: "building.2.fill")
                                .foregroundColor(.blue)
                            Spacer()
                            if let work = savedStore.workPlace {
                                Text(work.address)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("Chưa lưu")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        HStack(spacing: 12) {
                            Button("Đặt theo GPS hiện tại") {
                                PhoneHaptics.success()
                                savedStore.setWork(
                                    coordinate: location.currentCoordinate,
                                    address: String(format: "%.5f, %.5f", location.currentCoordinate.latitude, location.currentCoordinate.longitude)
                                )
                                statusBanner = "Đã lưu Cơ quan theo tọa độ GPS hiện tại."
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)

                            if savedStore.workPlace != nil {
                                Button("Xóa", role: .destructive) {
                                    savedStore.clearWork()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                    Button {
                        PhoneHaptics.success()
                        sync.sendSettingsToWatch(
                            settingsStore.settings,
                            home: savedStore.homePlace,
                            work: savedStore.workPlace
                        )
                        statusBanner = "Đã gửi toàn bộ cài đặt & địa điểm sang Apple Watch."
                    } label: {
                        Label("Đồng bộ Cài đặt & Địa điểm sang Apple Watch", systemImage: "applewatch.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                    }

                    Text("Trạng thái Watch: \(sync.lastSyncMessage)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // 6. Bộ nhớ đệm & Máy chủ Nâng cao
                Section("Bộ nhớ, Lịch sử & Máy chủ Nâng cao") {
                    HStack {
                        Label("Bộ nhớ đệm bản đồ Offline", systemImage: "internaldrive")
                        Spacer()
                        Text(String(format: "%.1f MB", cacheSizeMB))
                            .foregroundColor(.secondary)
                    }

                    Button(role: .destructive) {
                        tileProvider.clearDiskCache()
                        cacheSizeMB = tileProvider.cachedDiskSizeMB()
                        statusBanner = "Đã dọn sạch bộ nhớ đệm mảnh bản đồ."
                    } label: {
                        Label("Xóa bộ nhớ đệm bản đồ", systemImage: "trash")
                    }

                    Button(role: .destructive) {
                        savedStore.clearRecents()
                        statusBanner = "Đã xóa lịch sử \(savedStore.recentPlaces.count) địa điểm gần đây."
                    } label: {
                        Label("Xóa lịch sử tìm kiếm (\(savedStore.recentPlaces.count))", systemImage: "clock.arrow.circlepath")
                    }
                    .disabled(savedStore.recentPlaces.isEmpty)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Máy chủ Định tuyến Valhalla (VN)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField(VNMapConfig.defaultValhallaURLString, text: $valhallaURLDraft)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.subheadline)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kho gói bản đồ Offline (Cloudflare R2)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField(VNMapConfig.defaultCDNBaseURLString, text: $cdnURLDraft)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.subheadline)
                    }

                    HStack(spacing: 10) {
                        Button("Lưu URL máy chủ") {
                            settingsStore.settings.valhallaURLString = valhallaURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            settingsStore.settings.cdnBaseURLString = cdnURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            PhoneHaptics.success()
                            statusBanner = "Đã lưu cấu hình máy chủ Valhalla & R2."
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Mặc định") {
                            valhallaURLDraft = VNMapConfig.defaultValhallaURLString
                            cdnURLDraft = VNMapConfig.defaultCDNBaseURLString
                            settingsStore.settings.valhallaURLString = valhallaURLDraft
                            settingsStore.settings.cdnBaseURLString = cdnURLDraft
                            statusBanner = "Đã khôi phục URL máy chủ mặc định."
                        }
                        .buttonStyle(.bordered)
                    }

                    Button(role: .destructive) {
                        showResetConfirm = true
                    } label: {
                        Label("Đặt lại toàn bộ cài đặt về mặc định", systemImage: "arrow.counterclockwise")
                    }
                }

                // 7. Giới thiệu & Bản quyền
                Section("Giới thiệu & Bản quyền") {
                    LabeledContent("Ứng dụng", value: "\(AppAuthorInfo.appName) v\(AppAuthorInfo.version)")
                    LabeledContent("Tác giả", value: AppAuthorInfo.authorName)
                    LabeledContent("Đơn vị", value: AppAuthorInfo.organization)
                    LabeledContent("Chủ quyền biển đảo", value: "Hoàng Sa & Trường Sa (VN)")

                    Link("Bản đồ 3D Bản sắc Việt & Smart Junction (vietdo-map.cloud.run)", destination: URL(string: "https://vietdo-map.cloud.run")!)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.red)

                    if let gmpTerms = URL(string: "https://cloud.google.com/maps-platform/terms?utm_campaign=gmp_git_agentskills_v1") {
                        Link("Điều khoản Google Maps Platform", destination: gmpTerms)
                            .font(.caption)
                    }
                    if let endUserTerms = URL(string: "https://maps.google.com/help/terms_maps/?utm_campaign=gmp_git_agentskills_v1") {
                        Link("Google Maps End User Terms of Service", destination: endUserTerms)
                            .font(.caption)
                    }
                    if let privacyURL = URL(string: "https://policies.google.com/privacy?utm_campaign=gmp_git_agentskills_v1") {
                        Link("Chính sách quyền riêng tư của Google", destination: privacyURL)
                            .font(.caption)
                    }
                }

                if let statusBanner {
                    Section {
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
            }
            .navigationTitle("Cài đặt chi tiết")
            .onAppear {
                apiKeyDraft = settingsStore.googleMapsAPIKey
                mapIDDraft = settingsStore.googleMapsMapID
                valhallaURLDraft = settingsStore.settings.valhallaURLString
                cdnURLDraft = settingsStore.settings.cdnBaseURLString
                cacheSizeMB = tileProvider.cachedDiskSizeMB()
            }
            .confirmationDialog(
                "Đặt lại toàn bộ cài đặt về mặc định?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Đặt lại (giữ nguyên API Key)", role: .destructive) {
                    settingsStore.resetToDefaults(clearAPIKey: false)
                    valhallaURLDraft = settingsStore.settings.valhallaURLString
                    cdnURLDraft = settingsStore.settings.cdnBaseURLString
                    statusBanner = "Đã khôi phục toàn bộ cài đặt mặc định."
                }
                Button("Đặt lại cả API Key", role: .destructive) {
                    settingsStore.resetToDefaults(clearAPIKey: true)
                    apiKeyDraft = ""
                    mapIDDraft = ""
                    valhallaURLDraft = settingsStore.settings.valhallaURLString
                    cdnURLDraft = settingsStore.settings.cdnBaseURLString
                    statusBanner = "Đã xóa sạch cấu hình và API Key."
                }
                Button("Hủy", role: .cancel) {}
            }
        }
    }

    private func saveGoogleMapsCredentials() {
        let trimmedKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMapID = mapIDDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        settingsStore.googleMapsAPIKey = trimmedKey
        settingsStore.googleMapsMapID = trimmedMapID

        if !trimmedKey.isEmpty {
            let ok = sdkManager.configureIfPossible(apiKey: trimmedKey)
            PhoneHaptics.success()
            apiTestSucceeded = ok
            apiTestStatus = ok
                ? "Đã lưu Key vào Keychain và kích hoạt Google Maps SDK."
                : "Đã lưu Key vào Keychain."
        } else {
            apiTestSucceeded = false
            apiTestStatus = "Đã xóa Google Maps API Key khỏi Keychain."
        }
    }

    private func testGoogleMapsAPIKey() {
        let candidate = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? settingsStore.effectiveGoogleMapsAPIKey
            : apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !candidate.isEmpty else {
            apiTestSucceeded = false
            apiTestStatus = "Vui lòng nhập Google Maps API Key trước khi kiểm tra."
            return
        }

        isTestingAPI = true
        apiTestStatus = nil
        Task {
            let result = await GooglePlacesService.shared.verifyAPIKey(candidate)
            isTestingAPI = false
            switch result {
            case .success(let message):
                apiTestSucceeded = true
                apiTestStatus = message
                PhoneHaptics.success()
            case .failure(let error):
                apiTestSucceeded = false
                apiTestStatus = error.localizedDescription
                PhoneHaptics.warning()
            }
        }
    }
}
