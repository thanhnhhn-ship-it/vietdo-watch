import Foundation
import CoreLocation

// MARK: - 1. Sơ đồ 3 làn đường trực quan (Học hỏi từ Apple Maps & VietMap Live)
public struct WatchLaneGuide: Equatable {
    public let leftActive: Bool
    public let centerActive: Bool
    public let rightActive: Bool
    public let caption: String

    public static func evaluate(for maneuver: ManeuverKind, mode: TravelMode) -> WatchLaneGuide {
        switch maneuver {
        case .turnLeft, .sharpLeft, .uTurn:
            return WatchLaneGuide(leftActive: true, centerActive: false, rightActive: false, caption: "Làn trái • Xi-nhan trái")
        case .slightLeft:
            return WatchLaneGuide(leftActive: true, centerActive: true, rightActive: false, caption: "Giữ nhánh trái")
        case .turnRight, .sharpRight:
            return WatchLaneGuide(leftActive: false, centerActive: false, rightActive: true, caption: mode == .car ? "Làn phải • Xi-nhan phải" : "Làn xe máy phải")
        case .slightRight:
            return WatchLaneGuide(leftActive: false, centerActive: true, rightActive: true, caption: "Chếch làn phải")
        case .roundabout:
            return WatchLaneGuide(leftActive: false, centerActive: true, rightActive: false, caption: "Vào vòng xuyến • Giảm tốc")
        case .arrive:
            return WatchLaneGuide(leftActive: false, centerActive: false, rightActive: true, caption: "Tấp lề phải • Sắp tới đích")
        default:
            switch mode {
            case .car:
                return WatchLaneGuide(leftActive: false, centerActive: true, rightActive: false, caption: "Đi thẳng làn ô tô")
            case .motorbike:
                return WatchLaneGuide(leftActive: false, centerActive: false, rightActive: true, caption: "Đi thẳng làn xe máy")
            case .bicycle:
                return WatchLaneGuide(leftActive: false, centerActive: false, rightActive: true, caption: "Đi sát lề phải / làn xe đạp")
            case .walking:
                return WatchLaneGuide(leftActive: false, centerActive: false, rightActive: true, caption: "Đi vỉa hè & vạch sang đường")
            }
        }
    }
}

// MARK: - 2. Toán học La bàn Beeline Moto II (Mũi tên chỉ hướng tối giản, không rối mắt)
public enum WatchBearingMath {
    /// Tính góc phương vị (0° = Bắc, 90° = Đông, 180° = Nam, 270° = Tây) từ điểm A tới điểm B.
    public static func bearingDegrees(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let lat1 = from.latitude * .pi / 180.0
        let lat2 = to.latitude * .pi / 180.0
        let dLon = (to.longitude - from.longitude) * .pi / 180.0
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180.0 / .pi
        return (deg + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    /// Góc quay tương đối so với hướng đang di chuyển hiện tại (dùng cho kim la bàn Beeline).
    public static func relativeArrowDegrees(targetBearing: Double, currentHeading: Double) -> Double {
        let diff = (targetBearing - currentHeading).truncatingRemainder(dividingBy: 360.0)
        return diff < 0 ? diff + 360.0 : diff
    }
}

// MARK: - 3. Bộ ghi vết hành trình & Quay lại đường cũ Backtrack 100% ngoại tuyến (Apple Watch Ultra / WorkOutDoors)
@MainActor
public final class WatchBreadcrumbRecorder: ObservableObject {
    @Published public private(set) var points: [RouteCoordinate] = []
    @Published public var isRecording: Bool = true

    private let maxPoints = 600

    public init() {}

    public func reset() {
        points.removeAll()
    }

    public func record(_ coord: CLLocationCoordinate2D) {
        guard isRecording else { return }
        if let last = points.last {
            let moved = WebMercator.distanceMeters(from: last.clLocation, to: coord)
            guard moved >= 14.0 else { return }
        }
        points.append(RouteCoordinate(lat: coord.latitude, lon: coord.longitude))
        if points.count > maxPoints {
            points.removeFirst(points.count - maxPoints)
        }
    }

    /// Tạo lộ trình Backtrack đảo ngược chính xác con đường vừa đi (hoạt động ngay cả khi mất mạng 100%).
    public func buildBacktrackRoute(mode: TravelMode) -> ComputedRoute? {
        guard points.count >= 2, let startPt = points.first else { return nil }
        let reversedPts = Array(points.reversed())
        var totalMeters = 0.0
        for i in 1..<reversedPts.count {
            totalMeters += WebMercator.distanceMeters(from: reversedPts[i - 1].clLocation, to: reversedPts[i].clLocation)
        }
        let speedMps: Double = {
            switch mode {
            case .car: return 8.0
            case .motorbike: return 7.5
            case .bicycle: return 4.5
            case .walking: return 1.35
            }
        }()
        let duration = max(60.0, totalMeters / speedMps)
        let originPlace = VietnamPlace(
            name: "Điểm xuất phát (Backtrack)",
            category: "Backtrack",
            address: "Quay lại chính xác vết GPS đã đi",
            latitude: startPt.lat,
            longitude: startPt.lon
        )
        let steps: [RouteStep] = [
            RouteStep(
                instruction: "Quay đầu đi ngược theo vệt xanh về điểm xuất phát",
                streetName: "Lộ trình Backtrack ngoại tuyến",
                distanceMeters: totalMeters,
                durationSeconds: duration,
                maneuver: .uTurn,
                latitude: reversedPts[0].lat,
                longitude: reversedPts[0].lon
            ),
            RouteStep(
                instruction: "Đã về tới điểm xuất phát an toàn",
                streetName: "Điểm xuất phát",
                distanceMeters: 0,
                durationSeconds: 0,
                maneuver: .arrive,
                latitude: startPt.lat,
                longitude: startPt.lon
            )
        ]
        return ComputedRoute(
            destination: originPlace,
            mode: mode,
            totalDistanceMeters: totalMeters,
            totalDurationSeconds: duration,
            polyline: reversedPts,
            steps: steps,
            isOfflineFallback: true
        )
    }
}

// MARK: - 4. Máy tính Hành trình & Độ dốc ClimbPro mini (Garmin Epix Pro / Komoot)
@MainActor
public final class WatchTripComputer: ObservableObject {
    @Published public private(set) var distanceMeters: Double = 0
    @Published public private(set) var maxSpeedKmh: Double = 0
    @Published public private(set) var elevationMeters: Double = 0
    @Published public private(set) var gradePercent: Double = 0
    @Published public private(set) var elevationGainMeters: Double = 0

    public private(set) var startTime: Date = Date()
    private var lastCoord: CLLocationCoordinate2D?
    private var lastAltitude: Double?

    public init() {}

    public func startNewTrip() {
        startTime = Date()
        distanceMeters = 0
        maxSpeedKmh = 0
        gradePercent = 0
        elevationGainMeters = 0
        lastCoord = nil
        lastAltitude = nil
    }

    public func update(coordinate: CLLocationCoordinate2D, speedKmh: Double, altitudeMeters: Double) {
        if speedKmh > maxSpeedKmh && speedKmh < 180 {
            maxSpeedKmh = speedKmh
        }
        elevationMeters = altitudeMeters

        if let prev = lastCoord {
            let moved = WebMercator.distanceMeters(from: prev, to: coordinate)
            if moved >= 3.0 && moved < 250.0 {
                distanceMeters += moved
                if let prevAlt = lastAltitude {
                    let deltaAlt = altitudeMeters - prevAlt
                    if deltaAlt > 0.6 && deltaAlt < 30.0 {
                        elevationGainMeters += deltaAlt
                    }
                    if moved >= 12.0 {
                        let rawGrade = (deltaAlt / moved) * 100.0
                        gradePercent = min(max(rawGrade, -25.0), 25.0)
                    }
                }
                lastCoord = coordinate
                lastAltitude = altitudeMeters
            }
        } else {
            lastCoord = coordinate
            lastAltitude = altitudeMeters
        }
    }

    public var elapsedSeconds: TimeInterval {
        max(1, Date().timeIntervalSince(startTime))
    }

    public var averageSpeedKmh: Double {
        (distanceMeters / 1000.0) / (elapsedSeconds / 3600.0)
    }

    public func estimatedCalories(for mode: TravelMode) -> Int {
        let km = distanceMeters / 1000.0
        switch mode {
        case .walking: return max(1, Int((km * 58.0).rounded()))
        case .bicycle: return max(1, Int((km * 34.0).rounded()))
        case .motorbike: return max(1, Int((km * 6.0).rounded()))
        case .car: return 0
        }
    }

    public var estimatedSteps: Int {
        Int((distanceMeters * 1.32).rounded())
    }

    public static func arrivalClockString(remainingSeconds: Double) -> String {
        let etaDate = Date().addingTimeInterval(max(30, remainingSeconds))
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: etaDate)
    }
}

// MARK: - 5. Dịch vụ Báo cáo Cộng đồng 1 chạm ngay từ Apple Watch (Waze / VietMap Live)
@MainActor
public final class WatchCommunityReportService {
    public static let shared = WatchCommunityReportService()
    private let endpoint = "https://vietdo-map.cloud.run/api/community-reports"

    private init() {}

    public func submitReport(kind: String, at coord: CLLocationCoordinate2D, note: String? = nil) async -> String {
        guard let url = URL(string: endpoint) else { return "Lỗi địa chỉ máy chủ" }
        var body: [String: Any] = [
            "kind": kind,
            "lat": coord.latitude,
            "lng": coord.longitude
        ]
        if let note, !note.isEmpty {
            body["note"] = note
        }
        var req = URLRequest(url: url, timeoutInterval: 6.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("VietDoWatch/8.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return "Đã chia sẻ cộng đồng!"
            }
            return "Không gửi được lúc này"
        } catch {
            return "Mất mạng — thử lại sau"
        }
    }
}
