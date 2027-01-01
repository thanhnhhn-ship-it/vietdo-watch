import Foundation
import Security
import CoreLocation

/// Lựa chọn động cơ hiển thị bản đồ trên iPhone.
public enum MapEngine: String, CaseIterable, Codable, Identifiable {
    case googleMaps = "google_maps"
    case appleVector = "apple_vector"
    case osmOffline = "osm_offline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .googleMaps: return "Google Maps Thông minh"
        case .appleVector: return "Apple MapKit Vector"
        case .osmOffline: return "OSM / Offline PMTiles"
        }
    }

    public var subtitle: String {
        switch self {
        case .googleMaps: return "Bản đồ Google Maps SDK, giao thông trực tiếp, Places (New) & Routes API"
        case .appleVector: return "Bản đồ vector gốc iOS/watchOS, chạy mượt không cần API Key"
        case .osmOffline: return "Bản đồ mảnh OpenStreetMap & gói bản đồ ngoại tuyến Việt Nam"
        }
    }

    public var symbolName: String {
        switch self {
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
    public var hapticFeedbackEnabled: Bool
    public var announceDistanceThresholds: Bool

    public var watchMapTheme: MapTheme
    public var valhallaURLString: String
    public var cdnBaseURLString: String

    public static let `default` = SyncedAppSettingsPayload(
        mapEngine: .appleVector,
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
        hapticFeedbackEnabled: true,
        announceDistanceThresholds: true,
        watchMapTheme: .vectorNative,
        valhallaURLString: VNMapConfig.defaultValhallaURLString,
        cdnBaseURLString: VNMapConfig.defaultCDNBaseURLString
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
