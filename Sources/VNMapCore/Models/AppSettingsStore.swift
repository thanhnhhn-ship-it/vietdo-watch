import Foundation
import Security
import CoreLocation

/// Lựa chọn động cơ hiển thị bản đồ trên iPhone.
public enum MapEngine: String, CaseIterable, Codable, Identifiable {
    case vietdo3D = "vietdo_3d"
    case googleMaps = "google_maps"
    case appleVector = "apple_vector"
    case osmOffline = "osm_offline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vietdo3D: return "ViệtĐồ 3D • Vệ tinh 2026 (Chuẩn Cloud Run)"
        case .googleMaps: return "Google Maps Thông minh"
        case .appleVector: return "Apple MapKit Vector"
        case .osmOffline: return "OSM / Offline PMTiles"
        }
    }

    public var subtitle: String {
        switch self {
        case .vietdo3D: return "Bản sắc Việt 3D, Vệ tinh Copernicus 2026 siêu nét, Smart Junction 67° & Làn đường QCVN 41"
        case .googleMaps: return "Bản đồ Google Maps SDK, giao thông trực tiếp, Places (New) & Routes API"
        case .appleVector: return "Bản đồ vector gốc iOS/watchOS, chạy mượt không cần API Key"
        case .osmOffline: return "Bản đồ mảnh OpenStreetMap & gói bản đồ ngoại tuyến Việt Nam"
        }
    }

    public var symbolName: String {
        switch self {
        case .vietdo3D: return "globe.asia.australia.fill"
        case .googleMaps: return "globe.americas.fill"
        case .appleVector: return "map.fill"
        case .osmOffline: return "internaldrive.fill"
        }
    }
}

/// Kiểu hiển thị lớp nền của Google Maps trên iPhone.
public enum GoogleMapDisplayType: String, CaseIterable, Codable, Identifiable {
    case normal = "normal"
    case satellite = "satellite"
    case hybrid = "hybrid"
    case terrain = "terrain"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .normal: return "Đường phố"
        case .satellite: return "Vệ tinh"
        case .hybrid: return "Kết hợp"
        case .terrain: return "Địa hình"
        }
    }

    public var symbolName: String {
        switch self {
        case .normal: return "road.lanes"
        case .satellite: return "globe.asia.australia.fill"
        case .hybrid: return "square.stack.3d.up.fill"
        case .terrain: return "mountain.2.fill"
        }
    }
}

/// Chế độ màu sắc bản đồ.
public enum MapColorSchemePreference: String, CaseIterable, Codable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Theo hệ thống"
        case .light: return "Sáng ban ngày"
        case .dark: return "Tối OLED"
        }
    }
}

/// Nguồn tính toán tuyến đường dẫn đường.
public enum RoutingProvider: String, CaseIterable, Codable, Identifiable {
    case autoSmart = "auto_smart"
    case googleRoutes = "google_routes"
    case valhallaVN = "valhalla_vn"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .autoSmart: return "Tự động thông minh"
        case .googleRoutes: return "Google Routes API v2"
        case .valhallaVN: return "Valhalla Xe máy VN"
        }
    }

    public var subtitle: String {
        switch self {
        case .autoSmart: return "Ưu tiên Google Routes khi có API Key, tự chuyển Valhalla khi ngoại tuyến"
        case .googleRoutes: return "Tính đường theo kẹt xe trực tiếp, hỗ trợ xe máy (TWO_WHEELER) & ô tô"
        case .valhallaVN: return "Định tuyến tối ưu ngõ nhỏ Việt Nam, hoàn toàn miễn phí"
        }
    }
}

/// Đơn vị đo khoảng cách và tốc độ.
public enum DistanceUnit: String, CaseIterable, Codable, Identifiable {
    case metric = "metric"
    case imperial = "imperial"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .metric: return "Mét / Kilômét (km/h)"
        case .imperial: return "Feet / Dặm (mph)"
        }
    }

    public func formatDistance(meters: Double) -> String {
        switch self {
        case .metric:
            if meters >= 1000 {
                return String(format: "%.1f km", meters / 1000.0)
            }
            return "\(max(1, Int(meters.rounded()))) m"
        case .imperial:
            let feet = meters * 3.28084
            if feet >= 1000 {
                return String(format: "%.1f mi", meters / 1609.344)
            }
            return "\(max(10, Int(feet.rounded()))) ft"
        }
    }

    public func formatSpeed(kmh: Double) -> String {
        switch self {
        case .metric:
            return "\(Int(kmh.rounded())) km/h"
        case .imperial:
            return "\(Int((kmh * 0.621371).rounded())) mph"
        }
    }
}

/// Ngôn ngữ giọng đọc dẫn đường.
public enum VoiceLanguageOption: String, CaseIterable, Codable, Identifiable {
    case vietnamese = "vi-VN"
    case english = "en-US"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vietnamese: return "Tiếng Việt (vi-VN)"
        case .english: return "English (en-US)"
        }
    }
}

/// 3 cấp độ dẫn đường bằng giọng nói tiếng Việt (v8.1).
public enum VoiceCoachLevel: String, CaseIterable, Codable, Identifiable {
    case concise = "concise"      // Xe máy ngắn gọn (tai nghe mũ bảo hiểm)
    case detailed = "detailed"    // Ô tô chi tiết (làn đường + tên phố + ngã rẽ kế tiếp)
    case camera300 = "camera300"  // Chỉ cảnh báo Camera phạt nguội, tốc độ & nguy hiểm trước 300m

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .concise: return "Xe máy • Ngắn gọn"
        case .detailed: return "Ô tô • Chi tiết làn & đường"
        case .camera300: return "Camera & Biển báo 300m"
        }
    }

    public var shortBadge: String {
        switch self {
        case .concise: return "Ngắn gọn"
        case .detailed: return "Chi tiết"
        case .camera300: return "Cam 300m"
        }
    }

    public var subtitle: String {
        switch self {
        case .concise: return "Câu lệnh 2–4 từ dứt khoát cho tai nghe mũ bảo hiểm xe máy."
        case .detailed: return "Đọc đầy đủ làn đường, tên phố, tốc độ P.127 và ngã rẽ kế tiếp cho ô tô."
        case .camera300: return "Yên tĩnh trên đường quen; chủ động báo Camera AI, biển cấm & ngập trước 300m."
        }
    }

    public var next: VoiceCoachLevel {
        switch self {
        case .concise: return .detailed
        case .detailed: return .camera300
        case .camera300: return .concise
        }
    }
}

/// Gói cấu hình có thể tuần tự hóa để đồng bộ giữa iPhone và Apple Watch.
public struct SyncedAppSettingsPayload: Codable, Equatable {
    public var mapEngine: MapEngine
    public var googleMapType: GoogleMapDisplayType
    public var mapColorScheme: MapColorSchemePreference
    public var showTrafficLayer: Bool
    public var show3DBuildings: Bool
    public var showCompass: Bool
    public var enableTiltRotateGestures: Bool
    public var showSovereigntyLabels: Bool

    public var defaultTravelMode: TravelMode
    public var routingProvider: RoutingProvider
    public var trafficAwareRouting: Bool
    public var avoidTolls: Bool
    public var avoidHighways: Bool
    public var avoidFerries: Bool
    public var distanceUnit: DistanceUnit
    public var autoRerouteEnabled: Bool
    public var rerouteThresholdMeters: Double
    public var keepScreenAwake: Bool
    public var autoSendRouteToWatch: Bool

    public var voiceGuidanceEnabled: Bool
    public var voiceSpeechRate: Double
    public var voiceLanguage: VoiceLanguageOption
    public var voiceCoachLevel: VoiceCoachLevel
    public var enduranceBatteryMode: Bool
    public var hapticFeedbackEnabled: Bool
    public var announceDistanceThresholds: Bool

    public var watchMapTheme: MapTheme
    public var valhallaURLString: String
    public var cdnBaseURLString: String

    public var vietTheme: String
    public var driverName: String
    public var licensePlate: String
    public var showSpeedHud: Bool
    public var showTrafficSignsHud: Bool
    public var speedToleranceKmh: Double

    public init(
        mapEngine: MapEngine,
        googleMapType: GoogleMapDisplayType,
        mapColorScheme: MapColorSchemePreference,
        showTrafficLayer: Bool,
        show3DBuildings: Bool,
        showCompass: Bool,
        enableTiltRotateGestures: Bool,
        showSovereigntyLabels: Bool,
        defaultTravelMode: TravelMode,
        routingProvider: RoutingProvider,
        trafficAwareRouting: Bool,
        avoidTolls: Bool,
        avoidHighways: Bool,
        avoidFerries: Bool,
        distanceUnit: DistanceUnit,
        autoRerouteEnabled: Bool,
        rerouteThresholdMeters: Double,
        keepScreenAwake: Bool,
        autoSendRouteToWatch: Bool,
        voiceGuidanceEnabled: Bool,
        voiceSpeechRate: Double,
        voiceLanguage: VoiceLanguageOption,
        voiceCoachLevel: VoiceCoachLevel = .concise,
        enduranceBatteryMode: Bool = false,
        hapticFeedbackEnabled: Bool,
        announceDistanceThresholds: Bool,
        watchMapTheme: MapTheme,
        valhallaURLString: String,
        cdnBaseURLString: String,
        vietTheme: String = "sonmai",
        driverName: String = "Anh Ba Phố Cổ",
        licensePlate: String = "29A-888.88",
        showSpeedHud: Bool = true,
        showTrafficSignsHud: Bool = true,
        speedToleranceKmh: Double = 3.0
    ) {
        self.mapEngine = mapEngine
        self.googleMapType = googleMapType
        self.mapColorScheme = mapColorScheme
        self.showTrafficLayer = showTrafficLayer
        self.show3DBuildings = show3DBuildings
        self.showCompass = showCompass
        self.enableTiltRotateGestures = enableTiltRotateGestures
        self.showSovereigntyLabels = showSovereigntyLabels
        self.defaultTravelMode = defaultTravelMode
        self.routingProvider = routingProvider
        self.trafficAwareRouting = trafficAwareRouting
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
        self.avoidFerries = avoidFerries
        self.distanceUnit = distanceUnit
        self.autoRerouteEnabled = autoRerouteEnabled
        self.rerouteThresholdMeters = rerouteThresholdMeters
        self.keepScreenAwake = keepScreenAwake
        self.autoSendRouteToWatch = autoSendRouteToWatch
        self.voiceGuidanceEnabled = voiceGuidanceEnabled
        self.voiceSpeechRate = voiceSpeechRate
        self.voiceLanguage = voiceLanguage
        self.voiceCoachLevel = voiceCoachLevel
        self.enduranceBatteryMode = enduranceBatteryMode
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.announceDistanceThresholds = announceDistanceThresholds
        self.watchMapTheme = watchMapTheme
        self.valhallaURLString = valhallaURLString
        self.cdnBaseURLString = cdnBaseURLString
        self.vietTheme = vietTheme
        self.driverName = driverName
        self.licensePlate = licensePlate
        self.showSpeedHud = showSpeedHud
        self.showTrafficSignsHud = showTrafficSignsHud
        self.speedToleranceKmh = speedToleranceKmh
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SyncedAppSettingsPayload.default
        mapEngine = try c.decodeIfPresent(MapEngine.self, forKey: .mapEngine) ?? d.mapEngine
        googleMapType = try c.decodeIfPresent(GoogleMapDisplayType.self, forKey: .googleMapType) ?? d.googleMapType
        mapColorScheme = try c.decodeIfPresent(MapColorSchemePreference.self, forKey: .mapColorScheme) ?? d.mapColorScheme
        showTrafficLayer = try c.decodeIfPresent(Bool.self, forKey: .showTrafficLayer) ?? d.showTrafficLayer
        show3DBuildings = try c.decodeIfPresent(Bool.self, forKey: .show3DBuildings) ?? d.show3DBuildings
        showCompass = try c.decodeIfPresent(Bool.self, forKey: .showCompass) ?? d.showCompass
        enableTiltRotateGestures = try c.decodeIfPresent(Bool.self, forKey: .enableTiltRotateGestures) ?? d.enableTiltRotateGestures
        showSovereigntyLabels = try c.decodeIfPresent(Bool.self, forKey: .showSovereigntyLabels) ?? d.showSovereigntyLabels
        defaultTravelMode = try c.decodeIfPresent(TravelMode.self, forKey: .defaultTravelMode) ?? d.defaultTravelMode
        routingProvider = try c.decodeIfPresent(RoutingProvider.self, forKey: .routingProvider) ?? d.routingProvider
        trafficAwareRouting = try c.decodeIfPresent(Bool.self, forKey: .trafficAwareRouting) ?? d.trafficAwareRouting
        avoidTolls = try c.decodeIfPresent(Bool.self, forKey: .avoidTolls) ?? d.avoidTolls
        avoidHighways = try c.decodeIfPresent(Bool.self, forKey: .avoidHighways) ?? d.avoidHighways
        avoidFerries = try c.decodeIfPresent(Bool.self, forKey: .avoidFerries) ?? d.avoidFerries
        distanceUnit = try c.decodeIfPresent(DistanceUnit.self, forKey: .distanceUnit) ?? d.distanceUnit
        autoRerouteEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoRerouteEnabled) ?? d.autoRerouteEnabled
        rerouteThresholdMeters = try c.decodeIfPresent(Double.self, forKey: .rerouteThresholdMeters) ?? d.rerouteThresholdMeters
        keepScreenAwake = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? d.keepScreenAwake
        autoSendRouteToWatch = try c.decodeIfPresent(Bool.self, forKey: .autoSendRouteToWatch) ?? d.autoSendRouteToWatch
        voiceGuidanceEnabled = try c.decodeIfPresent(Bool.self, forKey: .voiceGuidanceEnabled) ?? d.voiceGuidanceEnabled
        voiceSpeechRate = try c.decodeIfPresent(Double.self, forKey: .voiceSpeechRate) ?? d.voiceSpeechRate
        voiceLanguage = try c.decodeIfPresent(VoiceLanguageOption.self, forKey: .voiceLanguage) ?? d.voiceLanguage
        voiceCoachLevel = try c.decodeIfPresent(VoiceCoachLevel.self, forKey: .voiceCoachLevel) ?? d.voiceCoachLevel
        enduranceBatteryMode = try c.decodeIfPresent(Bool.self, forKey: .enduranceBatteryMode) ?? d.enduranceBatteryMode
        hapticFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticFeedbackEnabled) ?? d.hapticFeedbackEnabled
        announceDistanceThresholds = try c.decodeIfPresent(Bool.self, forKey: .announceDistanceThresholds) ?? d.announceDistanceThresholds
        watchMapTheme = try c.decodeIfPresent(MapTheme.self, forKey: .watchMapTheme) ?? d.watchMapTheme
        valhallaURLString = try c.decodeIfPresent(String.self, forKey: .valhallaURLString) ?? d.valhallaURLString
        cdnBaseURLString = try c.decodeIfPresent(String.self, forKey: .cdnBaseURLString) ?? d.cdnBaseURLString
        vietTheme = try c.decodeIfPresent(String.self, forKey: .vietTheme) ?? d.vietTheme
        driverName = try c.decodeIfPresent(String.self, forKey: .driverName) ?? d.driverName
        licensePlate = try c.decodeIfPresent(String.self, forKey: .licensePlate) ?? d.licensePlate
        showSpeedHud = try c.decodeIfPresent(Bool.self, forKey: .showSpeedHud) ?? d.showSpeedHud
        showTrafficSignsHud = try c.decodeIfPresent(Bool.self, forKey: .showTrafficSignsHud) ?? d.showTrafficSignsHud
        speedToleranceKmh = try c.decodeIfPresent(Double.self, forKey: .speedToleranceKmh) ?? d.speedToleranceKmh
    }

    public static let `default` = SyncedAppSettingsPayload(
        mapEngine: .vietdo3D,
        googleMapType: .normal,
        mapColorScheme: .system,
        showTrafficLayer: true,
        show3DBuildings: true,
        showCompass: true,
        enableTiltRotateGestures: true,
        showSovereigntyLabels: true,
        defaultTravelMode: .motorbike,
        routingProvider: .autoSmart,
        trafficAwareRouting: true,
        avoidTolls: false,
        avoidHighways: false,
        avoidFerries: false,
        distanceUnit: .metric,
        autoRerouteEnabled: true,
        rerouteThresholdMeters: 55.0,
        keepScreenAwake: true,
        autoSendRouteToWatch: false,
        voiceGuidanceEnabled: true,
        voiceSpeechRate: 1.04,
        voiceLanguage: .vietnamese,
        voiceCoachLevel: .concise,
        enduranceBatteryMode: false,
        hapticFeedbackEnabled: true,
        announceDistanceThresholds: true,
        watchMapTheme: .vectorNative,
        valhallaURLString: VNMapConfig.defaultValhallaURLString,
        cdnBaseURLString: VNMapConfig.defaultCDNBaseURLString,
        vietTheme: "sonmai",
        driverName: "Anh Ba Phố Cổ",
        licensePlate: "29A-888.88",
        showSpeedHud: true,
        showTrafficSignsHud: true,
        speedToleranceKmh: 3.0
    )
}

/// Lưu trữ khóa API an toàn bằng iOS/watchOS Keychain (không bao giờ hardcode API Key trong mã nguồn).
public enum KeychainHelper {
    private static let service = "com.vietdowatch.secure"

    public static func save(_ value: String, account: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        delete(account: account)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Kho lưu trữ cài đặt chi tiết cho toàn ứng dụng ViệtĐồ G-Nav (iPhone + Apple Watch).
@MainActor
public final class AppSettingsStore: ObservableObject {
    public static let shared = AppSettingsStore()

    private let payloadStorageKey = "vnmap_app_settings_payload_v21"
    private let apiKeyAccount = "google_maps_api_key"
    private let mapIdAccount = "google_maps_cloud_map_id"

    @Published public var settings: SyncedAppSettingsPayload {
        didSet {
            persistPayload()
        }
    }

    @Published public var googleMapsAPIKey: String {
        didSet {
            KeychainHelper.save(googleMapsAPIKey, account: apiKeyAccount)
        }
    }

    @Published public var googleMapsMapID: String {
        didSet {
            KeychainHelper.save(googleMapsMapID, account: mapIdAccount)
        }
    }

    public var effectiveGoogleMapsAPIKey: String {
        let userKey = googleMapsAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !userKey.isEmpty {
            return userKey
        }
        if let infoKey = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String {
            let trimmed = infoKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return ""
    }

    public var hasGoogleMapsAPIKey: Bool {
        !effectiveGoogleMapsAPIKey.isEmpty
    }

    public var effectiveGoogleMapsMapID: String {
        googleMapsMapID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: payloadStorageKey),
           let decoded = try? JSONDecoder().decode(SyncedAppSettingsPayload.self, from: data) {
            self.settings = decoded
        } else {
            var initial = SyncedAppSettingsPayload.default
            if let legacyValhalla = UserDefaults.standard.string(forKey: "vnmap_valhalla_url"), !legacyValhalla.isEmpty {
                initial.valhallaURLString = legacyValhalla
            }
            if let legacyCDN = UserDefaults.standard.string(forKey: "vnmap_cdn_base_url"), !legacyCDN.isEmpty {
                initial.cdnBaseURLString = legacyCDN
            }
            self.settings = initial
        }

        self.googleMapsAPIKey = KeychainHelper.load(account: apiKeyAccount) ?? ""
        self.googleMapsMapID = KeychainHelper.load(account: mapIdAccount) ?? ""
        syncLegacyDefaults()
    }

    private func persistPayload() {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: payloadStorageKey)
        }
        syncLegacyDefaults()
    }

    private func syncLegacyDefaults() {
        UserDefaults.standard.set(settings.valhallaURLString, forKey: "vnmap_valhalla_url")
        UserDefaults.standard.set(settings.cdnBaseURLString, forKey: "vnmap_cdn_base_url")
    }

    public func applySyncedPayload(_ incoming: SyncedAppSettingsPayload) {
        self.settings = incoming
    }

    public func resetToDefaults(clearAPIKey: Bool = false) {
        settings = .default
        if clearAPIKey {
            googleMapsAPIKey = ""
            googleMapsMapID = ""
        }
    }
}
