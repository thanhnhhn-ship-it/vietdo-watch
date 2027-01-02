import Foundation
import CoreLocation

public enum MapTheme: String, CaseIterable, Codable, Identifiable {
    case vectorNative = "vector_native"
    case standardDay = "standard_day"
    case darkOLED = "dark_oled"
    case satellite = "satellite"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vectorNative: return "Bản đồ Vector"
        case .standardDay: return "Đường phố OSM"
        case .darkOLED: return "Ban đêm OLED"
        case .satellite: return "Vệ tinh"
        }
    }

    public var symbolName: String {
        switch self {
        case .vectorNative: return "map.circle.fill"
        case .standardDay: return "map.fill"
        case .darkOLED: return "moon.stars.fill"
        case .satellite: return "globe.asia.australia.fill"
        }
    }
}

public enum TravelMode: String, CaseIterable, Codable, Identifiable {
    case motorbike = "motor_scooter"
    case car = "auto"
    case bicycle = "bicycle"
    case walking = "pedestrian"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .motorbike: return "Xe máy"
        case .car: return "Ô tô"
        case .bicycle: return "Xe đạp"
        case .walking: return "Đi bộ"
        }
    }

    public var symbolName: String {
        switch self {
        case .motorbike: return "scooter"
        case .car: return "car.fill"
        case .bicycle: return "bicycle"
        case .walking: return "figure.walk"
        }
    }

    public var subtitle: String {
        switch self {
        case .motorbike: return "Tránh cao tốc, cho phép đi ngõ"
        case .car: return "Tránh hẻm hẹp, ưu tiên trục chính"
        case .bicycle: return "Ưu tiên đường bằng, tránh cao tốc"
        case .walking: return "Lối đi bộ, cầu vượt, công viên"
        }
    }
}

public struct VietnamPlace: Identifiable, Codable, Hashable {
    public let id: String
    public let name: String
    public let category: String
    public let address: String
    public let latitude: Double
    public let longitude: Double

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public init(id: String = UUID().uuidString,
                name: String,
                category: String,
                address: String,
                latitude: Double,
                longitude: Double) {
        self.id = id
        self.name = name
        self.category = category
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Danh mục địa điểm nổi bật tại Việt Nam có sẵn ngay khi mở ứng dụng lần đầu.
    public static let featuredVietnamPlaces: [VietnamPlace] = [
        VietnamPlace(id: "hn-hoankiem", name: "Hồ Hoàn Kiếm", category: "Địa danh", address: "Quận Hoàn Kiếm, Hà Nội", latitude: 21.028511, longitude: 105.854166),
        VietnamPlace(id: "hn-noibai", name: "Sân bay Quốc tế Nội Bài", category: "Sân bay", address: "Huyện Sóc Sơn, Hà Nội", latitude: 21.218715, longitude: 105.804171),
        VietnamPlace(id: "hn-mydinh", name: "Bến xe Mỹ Đình", category: "Giao thông", address: "Nam Từ Liêm, Hà Nội", latitude: 21.028320, longitude: 105.778590),
        VietnamPlace(id: "hcm-benthanh", name: "Chợ Bến Thành", category: "Địa danh", address: "Quận 1, TP. Hồ Chí Minh", latitude: 10.772461, longitude: 106.698055),
        VietnamPlace(id: "hcm-tansonnhat", name: "Sân bay Tân Sơn Nhất", category: "Sân bay", address: "Quận Tân Bình, TP. Hồ Chí Minh", latitude: 10.818463, longitude: 106.658825),
        VietnamPlace(id: "dn-caurong", name: "Cầu Rồng Đà Nẵng", category: "Địa danh", address: "Hải Châu, TP. Đà Nẵng", latitude: 16.061100, longitude: 108.227700),
        VietnamPlace(id: "hp-nhahatlon", name: "Nhà hát lớn Hải Phòng", category: "Địa danh", address: "Hồng Bàng, Hải Phòng", latitude: 20.856100, longitude: 106.681900),
        VietnamPlace(id: "ct-benninhkieu", name: "Bến Ninh Kiều", category: "Địa danh", address: "Ninh Kiều, TP. Cần Thơ", latitude: 10.032900, longitude: 105.788200),
        VietnamPlace(id: "hue-dainoi", name: "Đại Nội Huế", category: "Di tích", address: "TP. Huế, Thừa Thiên Huế", latitude: 16.469800, longitude: 107.578400),
        VietnamPlace(id: "nt-quangtruong", name: "Quảng trường 2/4 Nha Trang", category: "Địa danh", address: "TP. Nha Trang, Khánh Hòa", latitude: 12.238800, longitude: 109.196700),
        VietnamPlace(id: "dl-hoxuanhuong", name: "Hồ Xuân Hương Đà Lạt", category: "Địa danh", address: "TP. Đà Lạt, Lâm Đồng", latitude: 11.940400, longitude: 108.445300)
    ]
}

public enum ManeuverKind: String, Codable {
    case depart
    case straight
    case slightRight
    case turnRight
    case sharpRight
    case slightLeft
    case turnLeft
    case sharpLeft
    case uTurn
    case roundabout
    case arrive

    public var symbolName: String {
        switch self {
        case .depart, .straight: return "arrow.up"
        case .slightRight: return "arrow.up.right"
        case .turnRight, .sharpRight: return "arrow.turn.up.right"
        case .slightLeft: return "arrow.up.left"
        case .turnLeft, .sharpLeft: return "arrow.turn.up.left"
        case .uTurn: return "arrow.uturn.down"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .arrive: return "flag.checkered"
        }
    }
}

public struct RouteStep: Identifiable, Codable {
    public let id: String
    public let instruction: String
    public let streetName: String
    public let distanceMeters: Double
    public let durationSeconds: Double
    public let maneuver: ManeuverKind
    public let latitude: Double
    public let longitude: Double

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public init(id: String = UUID().uuidString,
                instruction: String,
                streetName: String,
                distanceMeters: Double,
                durationSeconds: Double,
                maneuver: ManeuverKind,
                latitude: Double,
                longitude: Double) {
        self.id = id
        self.instruction = instruction
        self.streetName = streetName
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.maneuver = maneuver
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct RouteCoordinate: Codable {
    public let lat: Double
    public let lon: Double

    public var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public struct ComputedRoute: Codable, Identifiable, Equatable {
    public static func == (lhs: ComputedRoute, rhs: ComputedRoute) -> Bool {
        lhs.id == rhs.id
    }
    public let id: String
    public let destination: VietnamPlace
    public let mode: TravelMode
    public let totalDistanceMeters: Double
    public let totalDurationSeconds: Double
    public let polyline: [RouteCoordinate]
    public let steps: [RouteStep]
    public let isOfflineFallback: Bool
    public let providerName: String
    public let hasBetaModeWarning: Bool

    public var formattedDistance: String {
        formattedDistance(unit: .metric)
    }

    public func formattedDistance(unit: DistanceUnit) -> String {
        unit.formatDistance(meters: totalDistanceMeters)
    }

    public var formattedDuration: String {
        let mins = max(1, Int((totalDurationSeconds / 60.0).rounded()))
        if mins >= 60 {
            return "\(mins / 60)g \(mins % 60)p"
        }
        return "\(mins) phút"
    }

    public init(id: String = UUID().uuidString,
                destination: VietnamPlace,
                mode: TravelMode,
                totalDistanceMeters: Double,
                totalDurationSeconds: Double,
                polyline: [RouteCoordinate],
                steps: [RouteStep],
                isOfflineFallback: Bool = false,
                providerName: String = "Valhalla VN",
                hasBetaModeWarning: Bool = false) {
        self.id = id
        self.destination = destination
        self.mode = mode
        self.totalDistanceMeters = totalDistanceMeters
        self.totalDurationSeconds = totalDurationSeconds
        self.polyline = polyline
        self.steps = steps
        self.isOfflineFallback = isOfflineFallback
        self.providerName = providerName
        self.hasBetaModeWarning = hasBetaModeWarning
    }

    enum CodingKeys: String, CodingKey {
        case id, destination, mode, totalDistanceMeters, totalDurationSeconds, polyline, steps, isOfflineFallback, providerName, hasBetaModeWarning
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        destination = try c.decode(VietnamPlace.self, forKey: .destination)
        mode = try c.decode(TravelMode.self, forKey: .mode)
        totalDistanceMeters = try c.decode(Double.self, forKey: .totalDistanceMeters)
        totalDurationSeconds = try c.decode(Double.self, forKey: .totalDurationSeconds)
        polyline = try c.decode([RouteCoordinate].self, forKey: .polyline)
        steps = try c.decode([RouteStep].self, forKey: .steps)
        isOfflineFallback = try c.decodeIfPresent(Bool.self, forKey: .isOfflineFallback) ?? false
        providerName = try c.decodeIfPresent(String.self, forKey: .providerName) ?? "Valhalla VN"
        hasBetaModeWarning = try c.decodeIfPresent(Bool.self, forKey: .hasBetaModeWarning) ?? false
    }
}

public struct OfflinePackInfo: Identifiable, Codable {
    public let id: String
    public let file: String
    public let sizeBytes: Int64
    public let sha256: String

    enum CodingKeys: String, CodingKey {
        case id, file, sha256
        case sizeBytes = "size_bytes"
    }

    public var displayTitle: String {
        switch id {
        case "vn-full": return "Toàn quốc Việt Nam"
        case "vn-north": return "Miền Bắc"
        case "vn-central": return "Miền Trung & Hải đảo"
        case "vn-south": return "Miền Nam"
        case "vn-hanoi": return "TP. Hà Nội"
        case "vn-hcm": return "TP. Hồ Chí Minh"
        case "vn-search": return "CSDL Tìm kiếm Tiếng Việt"
        case "vn-routing-valhalla": return "Đồ thị Xe máy / Ô tô (Valhalla)"
        default: return id
        }
    }

    public var formattedSize: String {
        let mb = Double(sizeBytes) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }
}

public struct OfflineManifest: Codable {
    public let version: String
    public let minWatchOS: String
    public let sovereigntyVerified: Bool
    public let packs: [OfflinePackInfo]

    enum CodingKeys: String, CodingKey {
        case version, packs
        case minWatchOS = "min_watchos"
        case sovereigntyVerified = "sovereignty_verified"
    }
}

public enum VNMapConfig {
    public static let defaultCDNBaseURLString = "https://pub-vietdowatch.r2.dev/latest"
    public static let defaultValhallaURLString = "https://valhalla1.openstreetmap.de"

    /// Đổi sang URL Cloudflare R2 của bạn sau khi chạy vnmap-pipeline.
    public static var cdnBaseURL: URL {
        let saved = UserDefaults.standard.string(forKey: "vnmap_cdn_base_url")
        return URL(string: saved ?? defaultCDNBaseURLString) ?? URL(string: defaultCDNBaseURLString)!
    }

    /// Máy chủ Valhalla: mặc định dùng public FOSSGIS Valhalla để chạy thử ngay lập tức;
    /// đổi sang VPS Valhalla Việt Nam của riêng bạn trong cài đặt iPhone.
    public static var valhallaBaseURL: URL {
        let saved = UserDefaults.standard.string(forKey: "vnmap_valhalla_url")
        return URL(string: saved ?? defaultValhallaURLString) ?? URL(string: defaultValhallaURLString)!
    }
}
