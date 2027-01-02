import Foundation
import CoreLocation

/// Dịch vụ định tuyến Valhalla tối ưu riêng cho Xe máy, Ô tô và Đi bộ tại Việt Nam.
/// Tự sinh chỉ dẫn Turn-by-Turn tiếng Việt (vi-VN) và có cơ chế dự phòng ngoại tuyến.
public final class ValhallaRouteService {
    public static let shared = ValhallaRouteService()
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: cfg)
    }

    public func computeRoute(
        from origin: CLLocationCoordinate2D,
        to destination: VietnamPlace,
        mode: TravelMode,
        settings: SyncedAppSettingsPayload? = nil
    ) async -> ComputedRoute {
        let endpoint = VNMapConfig.valhallaBaseURL.appendingPathComponent("route")

        let avoidHighways = settings?.avoidHighways ?? false
        let avoidTolls = settings?.avoidTolls ?? false
        let avoidFerries = settings?.avoidFerries ?? false
        let language = settings?.voiceLanguage.rawValue ?? "vi-VN"
        let units = (settings?.distanceUnit ?? .metric) == .metric ? "kilometers" : "miles"

        var costingOptions: [String: Any] = [:]
        switch mode {
        case .motorbike:
            costingOptions["motor_scooter"] = [
                "top_speed": 50,
                "use_primary": avoidHighways ? 0.35 : 0.65,
                "use_hills": 0.5,
                "use_tolls": avoidTolls ? 0.0 : 0.5,
                "use_ferry": avoidFerries ? 0.0 : 0.5,
                "shortest": false
            ]
        case .car:
            costingOptions["auto"] = [
                "use_highways": avoidHighways ? 0.0 : 0.85,
                "use_tolls": avoidTolls ? 0.0 : 0.5,
                "use_ferry": avoidFerries ? 0.0 : 0.5,
                "alley_factor": 5.0
            ]
        case .bicycle:
            costingOptions["bicycle"] = [
                "bicycle_type": "Hybrid",
                "cycling_speed": 17,
                "use_roads": 0.32,
                "use_hills": 0.25,
                "avoid_bad_surfaces": 0.65,
                "use_ferry": avoidFerries ? 0.0 : 0.5
            ]
        case .walking:
            costingOptions["pedestrian"] = [
                "walking_speed": 4.8,
                "use_ferry": avoidFerries ? 0.0 : 0.5
            ]
        }

        let payload: [String: Any] = [
            "locations": [
                ["lat": origin.latitude, "lon": origin.longitude],
                ["lat": destination.latitude, "lon": destination.longitude, "name": destination.name]
            ],
            "costing": mode.rawValue,
            "costing_options": costingOptions,
            "directions_options": [
                "units": units,
                "language": language
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let parsed = Self.parseValhallaResponse(data: data, destination: destination, mode: mode) {
                return parsed
            }
        } catch {
            // Tiếp tục thử OSRM miễn phí (hỗ trợ xuyên Việt >500km)
        }

        if let osrmRoute = await computeOSRMFallbackRoute(from: origin, to: destination, mode: mode) {
            return osrmRoute
        }
        return Self.offlineFallbackRoute(from: origin, to: destination, mode: mode)
    }

    /// Dự phòng trực tuyến miễn phí qua OSRM (hỗ trợ lộ trình xuyên Việt không cần API Key).
    private func computeOSRMFallbackRoute(
        from origin: CLLocationCoordinate2D,
        to destination: VietnamPlace,
        mode: TravelMode
    ) async -> ComputedRoute? {
        let profile: String = {
            switch mode {
            case .walking: return "foot"
            case .bicycle: return "bike"
            case .car, .motorbike: return "driving"
            }
        }()
        let urlStr = "https://router.project-osrm.org/route/v1/\(profile)/\(origin.longitude),\(origin.latitude);\(destination.longitude),\(destination.latitude)?overview=full&geometries=polyline&steps=true"
        guard let url = URL(string: urlStr) else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("VietDoWatch/2.4", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = json["routes"] as? [[String: Any]],
                  let firstRoute = routes.first,
                  let geometry = firstRoute["geometry"] as? String else {
                return nil
            }
            let polyline = Self.decodePolyline5(geometry)
            guard !polyline.isEmpty else { return nil }

            let totalDist = (firstRoute["distance"] as? Double) ?? 0
            let rawDuration = (firstRoute["duration"] as? Double) ?? 0
            let totalDuration = (mode == .motorbike) ? rawDuration * 1.12 : rawDuration

            var steps: [RouteStep] = []
            if let legs = firstRoute["legs"] as? [[String: Any]] {
                for leg in legs {
                    guard let legSteps = leg["steps"] as? [[String: Any]] else { continue }
                    for st in legSteps {
                        let maneuver = st["maneuver"] as? [String: Any]
                        let type = (maneuver?["type"] as? String) ?? ""
                        let modifier = (maneuver?["modifier"] as? String) ?? ""
                        let loc = maneuver?["location"] as? [Double]
                        let streetName = (st["name"] as? String) ?? ""
                        let stepDist = (st["distance"] as? Double) ?? 0
                        let stepDur = (st["duration"] as? Double) ?? 0

                        let instruction = Self.vietnameseOSRMInstruction(
                            type: type,
                            modifier: modifier,
                            street: streetName
                        )
                        let kind = Self.mapOSRMManeuver(type: type, modifier: modifier)
                        let lat = (loc?.count ?? 0) >= 2 ? loc![1] : destination.latitude
                        let lon = (loc?.count ?? 0) >= 2 ? loc![0] : destination.longitude

                        steps.append(RouteStep(
                            instruction: instruction,
                            streetName: streetName,
                            distanceMeters: stepDist,
                            durationSeconds: stepDur,
                            maneuver: kind,
                            latitude: lat,
                            longitude: lon
                        ))
                    }
                }
            }

            return ComputedRoute(
                destination: destination,
                mode: mode,
                totalDistanceMeters: totalDist,
                totalDurationSeconds: totalDuration,
                polyline: polyline,
                steps: steps,
                isOfflineFallback: false
            )
        } catch {
            return nil
        }
    }

    private static func vietnameseOSRMInstruction(type: String, modifier: String, street: String) -> String {
        let onRoad = street.isEmpty ? "" : " vào \(street)"
        switch type {
        case "depart":
            return "Xuất phát\(onRoad)"
        case "arrive":
            return "Đã tới điểm đến"
        case "roundabout", "rotary":
            return "Đi vào vòng xuyến\(onRoad)"
        default:
            break
        }
        switch modifier {
        case "left": return "Rẽ trái\(onRoad)"
        case "sharp left": return "Rẽ ngoặt trái\(onRoad)"
        case "slight left": return "Chếch sang trái\(onRoad)"
        case "right": return "Rẽ phải\(onRoad)"
        case "sharp right": return "Rẽ ngoặt phải\(onRoad)"
        case "slight right": return "Chếch sang phải\(onRoad)"
        case "uturn": return "Quay đầu\(onRoad)"
        default: return street.isEmpty ? "Đi thẳng" : "Đi thẳng theo \(street)"
        }
    }

    private static func mapOSRMManeuver(type: String, modifier: String) -> ManeuverKind {
        if type == "depart" { return .depart }
        if type == "arrive" { return .arrive }
        if type == "roundabout" || type == "rotary" { return .roundabout }
        switch modifier {
        case "left": return .turnLeft
        case "sharp left": return .sharpLeft
        case "slight left": return .slightLeft
        case "right": return .turnRight
        case "sharp right": return .sharpRight
        case "slight right": return .slightRight
        case "uturn": return .uTurn
        default: return .straight
        }
    }

    /// Giải mã chuỗi Polyline5 chuẩn của OSRM (độ chính xác 1e-5 độ).
    public static func decodePolyline5(_ encoded: String) -> [RouteCoordinate] {
        var coords: [RouteCoordinate] = []
        let bytes = Array(encoded.utf8)
        var index = 0
        var lat = 0
        var lon = 0

        while index < bytes.count {
            var shift = 0
            var result = 0
            var b = 0
            repeat {
                guard index < bytes.count else { break }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
            } while b >= 0x20
            lat += ((result & 1) != 0) ? ~(result >> 1) : (result >> 1)

            shift = 0
            result = 0
            repeat {
                guard index < bytes.count else { break }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
            } while b >= 0x20
            lon += ((result & 1) != 0) ? ~(result >> 1) : (result >> 1)

            coords.append(RouteCoordinate(lat: Double(lat) / 1e5, lon: Double(lon) / 1e5))
        }
        return coords
    }

    private static func parseValhallaResponse(
        data: Data,
        destination: VietnamPlace,
        mode: TravelMode
    ) -> ComputedRoute? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let trip = json["trip"] as? [String: Any],
              let legs = trip["legs"] as? [[String: Any]],
              let firstLeg = legs.first,
              let shape = firstLeg["shape"] as? String,
              let maneuvers = firstLeg["maneuvers"] as? [[String: Any]] else {
            return nil
        }

        let polyline = decodePolyline6(shape)
        guard !polyline.isEmpty else { return nil }

        let summary = trip["summary"] as? [String: Any]
        let totalKm = (summary?["length"] as? Double) ?? 0
        let totalSec = (summary?["time"] as? Double) ?? 0

        let steps: [RouteStep] = maneuvers.compactMap { m in
            let instruction = (m["instruction"] as? String) ?? "Đi tiếp"
            let streets = (m["street_names"] as? [String]) ?? []
            let streetName = streets.first ?? ""
            let lengthKm = (m["length"] as? Double) ?? 0
            let timeSec = (m["time"] as? Double) ?? 0
            let typeCode = (m["type"] as? Int) ?? 8
            let beginIndex = min((m["begin_shape_index"] as? Int) ?? 0, polyline.count - 1)
            let pt = polyline[beginIndex]

            return RouteStep(
                instruction: instruction,
                streetName: streetName,
                distanceMeters: lengthKm * 1000.0,
                durationSeconds: timeSec,
                maneuver: mapValhallaManeuver(typeCode),
                latitude: pt.lat,
                longitude: pt.lon
            )
        }

        return ComputedRoute(
            destination: destination,
            mode: mode,
            totalDistanceMeters: totalKm * 1000.0,
            totalDurationSeconds: totalSec,
            polyline: polyline,
            steps: steps,
            isOfflineFallback: false
        )
    }

    /// Dự phòng ngoại tuyến khi đồng hồ mất hoàn toàn kết nối mạng và chưa tải tuyến trước đó.
    private static func offlineFallbackRoute(
        from origin: CLLocationCoordinate2D,
        to destination: VietnamPlace,
        mode: TravelMode
    ) -> ComputedRoute {
        let dist = WebMercator.distanceMeters(from: origin, to: destination.coordinate)
        let avgSpeedMps: Double = {
            switch mode {
            case .motorbike: return 8.3 // ~30 km/h đô thị VN
            case .car: return 7.5       // ~27 km/h
            case .bicycle: return 4.7   // ~17 km/h
            case .walking: return 1.35  // ~4.8 km/h
            }
        }()
        let duration = max(60.0, dist / avgSpeedMps)
        let pts = [
            RouteCoordinate(lat: origin.latitude, lon: origin.longitude),
            RouteCoordinate(lat: destination.latitude, lon: destination.longitude)
        ]
        let steps = [
            RouteStep(
                instruction: "Đi theo hướng dẫn la bàn tới \(destination.name) (Ngoại tuyến)",
                streetName: destination.address,
                distanceMeters: dist,
                durationSeconds: duration,
                maneuver: .depart,
                latitude: origin.latitude,
                longitude: origin.longitude
            ),
            RouteStep(
                instruction: "Bạn đã tới \(destination.name)",
                streetName: destination.name,
                distanceMeters: 0,
                durationSeconds: 0,
                maneuver: .arrive,
                latitude: destination.latitude,
                longitude: destination.longitude
            )
        ]
        return ComputedRoute(
            destination: destination,
            mode: mode,
            totalDistanceMeters: dist,
            totalDurationSeconds: duration,
            polyline: pts,
            steps: steps,
            isOfflineFallback: true
        )
    }

    /// Giải mã chuỗi Polyline6 chuẩn của Valhalla (độ chính xác 1e-6 độ).
    public static func decodePolyline6(_ encoded: String) -> [RouteCoordinate] {
        var coords: [RouteCoordinate] = []
        let bytes = Array(encoded.utf8)
        var index = 0
        var lat = 0
        var lon = 0

        while index < bytes.count {
            var shift = 0
            var result = 0
            var b = 0
            repeat {
                guard index < bytes.count else { break }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
            } while b >= 0x20
            lat += ((result & 1) != 0) ? ~(result >> 1) : (result >> 1)

            shift = 0
            result = 0
            repeat {
                guard index < bytes.count else { break }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
            } while b >= 0x20
            lon += ((result & 1) != 0) ? ~(result >> 1) : (result >> 1)

            coords.append(RouteCoordinate(lat: Double(lat) / 1e6, lon: Double(lon) / 1e6))
        }
        return coords
    }

    private static func mapValhallaManeuver(_ code: Int) -> ManeuverKind {
        switch code {
        case 1, 2, 3: return .depart
        case 4, 5, 6: return .arrive
        case 9: return .slightRight
        case 10: return .turnRight
        case 11: return .sharpRight
        case 12, 13: return .uTurn
        case 14: return .sharpLeft
        case 15: return .turnLeft
        case 16: return .slightLeft
        case 26, 27: return .roundabout
        default: return .straight
        }
    }
}
