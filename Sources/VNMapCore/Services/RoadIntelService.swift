import Foundation
import CoreLocation

/// Biển báo giao thông QCVN 41:2019/BGTVT trả về từ máy chủ ViệtĐồ.
public struct WatchRoadAlert: Identifiable, Codable, Equatable {
    public let id: String
    public let kind: String
    public let signCode: String
    public let title: String
    public let subtitle: String?
    public let speedLimitKmh: Int?
    public let lat: Double
    public let lng: Double

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
}

/// Thông tin tuyến đường và giới hạn tốc độ theo Thông tư 38/2019/TT-BGTVT.
public struct WatchRoadSpeedIntel: Codable, Equatable {
    public let roadName: String
    public let roadClass: String
    public let roadClassLabel: String
    public let speedLimitKmh: Int
    public let motorbikeLimitKmh: Int
    public let carLimitKmh: Int
    public let isExplicitTag: Bool
    public let isExpressway: Bool
}

private struct RoadIntelAPIResponse: Codable {
    let roadIntel: WatchRoadSpeedIntel?
    let roadAlerts: [WatchRoadAlert]?
}

/// Dịch vụ cập nhật động giới hạn tốc độ P.127 & biển báo QCVN 41 cho Apple Watch & iPhone (có bộ nhớ đệm 250m tiết kiệm pin).
@MainActor
public final class WatchRoadIntelService: ObservableObject {
    public static let shared = WatchRoadIntelService()

    @Published public private(set) var roadIntel: WatchRoadSpeedIntel?
    @Published public private(set) var roadAlerts: [WatchRoadAlert] = []
    @Published public private(set) var isLoading: Bool = false

    private var lastFetchedCoord: CLLocationCoordinate2D?
    private var lastFetchDate: Date = .distantPast
    private let endpointBase = "https://vietdo-map.cloud.run"

    private init() {}

    public func effectiveSpeedLimit(for mode: TravelMode) -> Int {
        guard let intel = roadIntel else { return 50 }
        switch mode {
        case .motorbike:
            return intel.isExpressway ? 0 : max(20, intel.motorbikeLimitKmh)
        case .car:
            return max(20, intel.carLimitKmh)
        case .walking:
            return 0
        }
    }

    public func nearestAlert(from coord: CLLocationCoordinate2D, maxMeters: Double = 900) -> (alert: WatchRoadAlert, distance: Double)? {
        var best: (WatchRoadAlert, Double)?
        for alert in roadAlerts {
            let d = WebMercator.distanceMeters(from: coord, to: alert.coordinate)
            guard d <= maxMeters else { continue }
            if best == nil || d < best!.1 {
                best = (alert, d)
            }
        }
        return best
    }

    public func refreshIfNeeded(at coord: CLLocationCoordinate2D, force: Bool = false) {
        if !force, let prev = lastFetchedCoord {
            let moved = WebMercator.distanceMeters(from: prev, to: coord)
            let age = Date().timeIntervalSince(lastFetchDate)
            if moved < 250 && age < 90 {
                return
            }
        }

        lastFetchedCoord = coord
        lastFetchDate = Date()

        guard var comps = URLComponents(string: "\(endpointBase)/api/road-intel") else { return }
        comps.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.6f", coord.latitude)),
            URLQueryItem(name: "lng", value: String(format: "%.6f", coord.longitude))
        ]
        guard let url = comps.url else { return }

        isLoading = true
        Task {
            defer { isLoading = false }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.0)
            req.setValue("VietDoWatch/6.0", forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
                let decoded = try JSONDecoder().decode(RoadIntelAPIResponse.self, from: data)
                if let intel = decoded.roadIntel {
                    self.roadIntel = intel
                }
                if let alerts = decoded.roadAlerts {
                    self.roadAlerts = alerts
                }
            } catch {
                // Giữ dữ liệu hiện tại nếu mất kết nối tạm thời
            }
        }
    }
}
