import Foundation
import CoreLocation
import CoreGraphics

/// Hệ tọa độ Web Mercator (EPSG:3857) và ranh giới lãnh thổ Việt Nam chuẩn hóa.
public enum WebMercator {
    public static let tileSize: Double = 256.0
    public static let earthRadiusMeters: Double = 6_371_000.0

    /// Khung bao toàn bộ lãnh thổ Việt Nam bao gồm Quần đảo Hoàng Sa & Quần đảo Trường Sa.
    public static let vietnamMinLat: Double = 7.50
    public static let vietnamMaxLat: Double = 23.45
    public static let vietnamMinLon: Double = 102.10
    public static let vietnamMaxLon: Double = 117.85

    /// Tọa độ mặc định: Hồ Hoàn Kiếm, Hà Nội.
    public static let defaultCenter = CLLocationCoordinate2D(latitude: 21.028511, longitude: 105.854166)

    public static func worldPoint(for coordinate: CLLocationCoordinate2D, zoom: Double) -> CGPoint {
        let clampedLat = min(max(coordinate.latitude, -85.05112878), 85.05112878)
        let scale = pow(2.0, zoom) * tileSize
        let x = (coordinate.longitude + 180.0) / 360.0 * scale
        let latRad = clampedLat * .pi / 180.0
        let y = (1.0 - log(tan(latRad) + 1.0 / cos(latRad)) / .pi) / 2.0 * scale
        return CGPoint(x: x, y: y)
    }

    public static func coordinate(for worldPoint: CGPoint, zoom: Double) -> CLLocationCoordinate2D {
        let scale = pow(2.0, zoom) * tileSize
        let lon = (Double(worldPoint.x) / scale) * 360.0 - 180.0
        let n = .pi - 2.0 * .pi * Double(worldPoint.y) / scale
        let lat = 180.0 / .pi * atan(0.5 * (exp(n) - exp(-n)))
        return CLLocationCoordinate2D(
            latitude: min(max(lat, -85.05112878), 85.05112878),
            longitude: min(max(lon, -180.0), 180.0)
        )
    }

    /// Khoảng cách Haversine tính theo mét.
    public static func distanceMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let h = sin(dLat / 2) * sin(dLat / 2) +
                cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2.0 * earthRadiusMeters * asin(min(1.0, sqrt(h)))
    }

    /// Góc phương vị (0..360 độ) từ điểm A tới điểm B.
    public static func bearingDegrees(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    /// Quy đổi mét trên mỗi pixel tại vĩ độ và mức zoom hiện tại (dùng vẽ thước tỉ lệ bản đồ).
    public static func metersPerPixel(latitude: Double, zoom: Double) -> Double {
        let latRad = latitude * .pi / 180.0
        return (156543.03392 * cos(latRad)) / pow(2.0, zoom)
    }
}

/// Nhãn địa danh chủ quyền biển đảo Việt Nam luôn được hiển thị chuẩn xác trên mọi lớp bản đồ.
public struct SovereigntyLabel: Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let coordinate: CLLocationCoordinate2D
    public let minZoom: Double
    public let maxZoom: Double
    public let isArchipelago: Bool

    public static let vietnamOfficialLabels: [SovereigntyLabel] = [
        SovereigntyLabel(
            id: "hoang-sa",
            title: "Quần đảo Hoàng Sa",
            subtitle: "(Việt Nam)",
            coordinate: CLLocationCoordinate2D(latitude: 16.5333, longitude: 111.6167),
            minZoom: 4.0,
            maxZoom: 13.5,
            isArchipelago: true
        ),
        SovereigntyLabel(
            id: "truong-sa",
            title: "Quần đảo Trường Sa",
            subtitle: "(Việt Nam)",
            coordinate: CLLocationCoordinate2D(latitude: 9.9000, longitude: 114.2000),
            minZoom: 4.0,
            maxZoom: 13.5,
            isArchipelago: true
        ),
        SovereigntyLabel(
            id: "bien-dong",
            title: "BIỂN ĐÔNG",
            subtitle: "",
            coordinate: CLLocationCoordinate2D(latitude: 13.8000, longitude: 112.9000),
            minZoom: 4.0,
            maxZoom: 9.5,
            isArchipelago: false
        )
    ]
}
