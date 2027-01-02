import Foundation
import CoreLocation

/// Lỗi có cấu trúc từ Google Maps Platform để hiển thị trực tiếp lên banner cảnh báo giao diện.
public enum GoogleMapsAPIError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidRequest(String)
    case permissionDenied(String)
    case quotaExceeded(String)
    case networkFailure(String)
    case emptyResult

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Chưa cấu hình Google Maps API Key. Vào Cài đặt để nhập khóa API hoặc chuyển sang Apple MapKit."
        case .invalidRequest(let detail):
            return "Yêu cầu Google Maps không hợp lệ (HTTP 400): \(detail)"
        case .permissionDenied(let detail):
            return "Google Maps API Key bị từ chối hoặc chưa bật API (HTTP 403): \(detail)"
        case .quotaExceeded(let detail):
            return "Đã vượt hạn mức Google Maps API (HTTP 429): \(detail)"
        case .networkFailure(let detail):
            return "Không thể kết nối Google Maps: \(detail)"
        case .emptyResult:
            return "Không tìm thấy kết quả phù hợp từ Google Maps."
        }
    }
}

/// Gợi ý địa điểm thời gian thực từ Places API (New) Autocomplete.
public struct GooglePlaceSuggestion: Identifiable, Hashable {
    public let id: String
    public let placeId: String
    public let primaryText: String
    public let secondaryText: String
    public let fullText: String
    public let distanceMeters: Int?

    public init(placeId: String, primaryText: String, secondaryText: String, fullText: String, distanceMeters: Int?) {
        self.id = placeId
        self.placeId = placeId
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.fullText = fullText
        self.distanceMeters = distanceMeters
    }
}

/// Dịch vụ tìm kiếm địa điểm thông minh sử dụng Google Maps Platform Places API (New).
public final class GooglePlacesService {
    public static let shared = GooglePlacesService()

    private let session: URLSession
    private let solutionID = "gmp_git_agentskills_v1"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: cfg)
    }

    /// Gợi ý gõ nhanh Autocomplete (New) kèm `sessionToken` tối ưu chi phí.
    public func autocomplete(
        input: String,
        near origin: CLLocationCoordinate2D?,
        sessionToken: String,
        languageCode: String = "vi",
        apiKey: String
    ) async throws -> [GooglePlaceSuggestion] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GoogleMapsAPIError.missingAPIKey }

        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        guard let url = URL(string: "https://places.googleapis.com/v1/places:autocomplete") else {
            throw GoogleMapsAPIError.invalidRequest("URL không hợp lệ")
        }

        var body: [String: Any] = [
            "input": trimmed,
            "sessionToken": sessionToken,
            "languageCode": languageCode
        ]

        if let origin {
            body["origin"] = [
                "latitude": origin.latitude,
                "longitude": origin.longitude
            ]
            body["locationBias"] = [
                "circle": [
                    "center": [
                        "latitude": origin.latitude,
                        "longitude": origin.longitude
                    ],
                    "radius": 25000.0
                ]
            ]
        }

        var req = makeAuthorizedRequest(
            url: url,
            method: "POST",
            apiKey: key,
            fieldMask: "suggestions.placePrediction.placeId,suggestions.placePrediction.text.text,suggestions.placePrediction.structuredFormat,suggestions.placePrediction.distanceMeters"
        )
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeValidated(req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let suggestions = json["suggestions"] as? [[String: Any]] else {
            return []
        }

        return suggestions.compactMap { item in
            guard let pred = item["placePrediction"] as? [String: Any],
                  let placeId = pred["placeId"] as? String else { return nil }
            let fullText = (pred["text"] as? [String: Any])?["text"] as? String ?? ""
            let structured = pred["structuredFormat"] as? [String: Any]
            let mainText = (structured?["mainText"] as? [String: Any])?["text"] as? String ?? fullText
            let secondaryText = (structured?["secondaryText"] as? [String: Any])?["text"] as? String ?? ""
            let dist = pred["distanceMeters"] as? Int
            return GooglePlaceSuggestion(
                placeId: placeId,
                primaryText: mainText,
                secondaryText: secondaryText,
                fullText: fullText,
                distanceMeters: dist
            )
        }
    }

    /// Lấy tọa độ và thông tin địa điểm từ Place ID (Places API New - Pro SKU FieldMask).
    public func fetchPlaceDetails(
        placeId: String,
        sessionToken: String?,
        languageCode: String = "vi",
        apiKey: String
    ) async throws -> VietnamPlace {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GoogleMapsAPIError.missingAPIKey }

        var comps = URLComponents(string: "https://places.googleapis.com/v1/places/\(placeId)")
        var queryItems = [URLQueryItem(name: "languageCode", value: languageCode)]
        if let sessionToken, !sessionToken.isEmpty {
            queryItems.append(URLQueryItem(name: "sessionToken", value: sessionToken))
        }
        comps?.queryItems = queryItems
        guard let url = comps?.url else {
            throw GoogleMapsAPIError.invalidRequest("Place ID không hợp lệ")
        }

        let req = makeAuthorizedRequest(
            url: url,
            method: "GET",
            apiKey: key,
            fieldMask: "id,displayName,formattedAddress,location,primaryTypeDisplayName"
        )
        let data = try await executeValidated(req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let place = parsePlaceObject(json) else {
            throw GoogleMapsAPIError.emptyResult
        }
        return place
    }

    /// Tìm kiếm địa điểm bằng từ khóa qua Places API (New) `places:searchText`.
    public func searchText(
        query: String,
        near origin: CLLocationCoordinate2D?,
        languageCode: String = "vi",
        apiKey: String
    ) async throws -> [VietnamPlace] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GoogleMapsAPIError.missingAPIKey }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        guard let url = URL(string: "https://places.googleapis.com/v1/places:searchText") else {
            throw GoogleMapsAPIError.invalidRequest("URL không hợp lệ")
        }

        var body: [String: Any] = [
            "textQuery": trimmed,
            "languageCode": languageCode,
            "maxResultCount": 12
        ]

        if let origin {
            body["locationBias"] = [
                "circle": [
                    "center": [
                        "latitude": origin.latitude,
                        "longitude": origin.longitude
                    ],
                    "radius": 25000.0
                ]
            ]
        }

        var req = makeAuthorizedRequest(
            url: url,
            method: "POST",
            apiKey: key,
            fieldMask: "places.id,places.displayName,places.formattedAddress,places.location,places.primaryTypeDisplayName"
        )
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeValidated(req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let places = json["places"] as? [[String: Any]] else {
            return []
        }
        return places.compactMap(parsePlaceObject)
    }

    /// Tìm tiện ích quanh vị trí hiện tại bằng Places API (New) `places:searchNearby`.
    public func searchNearby(
        categoryVietnamese: String,
        near origin: CLLocationCoordinate2D,
        radiusMeters: Double = 5000.0,
        languageCode: String = "vi",
        apiKey: String
    ) async throws -> [VietnamPlace] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GoogleMapsAPIError.missingAPIKey }

        let mappedTypes = Self.googlePlaceTypes(for: categoryVietnamese)
        if mappedTypes.isEmpty {
            return try await searchText(query: categoryVietnamese, near: origin, languageCode: languageCode, apiKey: key)
        }

        guard let url = URL(string: "https://places.googleapis.com/v1/places:searchNearby") else {
            throw GoogleMapsAPIError.invalidRequest("URL không hợp lệ")
        }

        let body: [String: Any] = [
            "includedTypes": mappedTypes,
            "maxResultCount": 12,
            "rankPreference": "DISTANCE",
            "languageCode": languageCode,
            "locationRestriction": [
                "circle": [
                    "center": [
                        "latitude": origin.latitude,
                        "longitude": origin.longitude
                    ],
                    "radius": min(max(radiusMeters, 500.0), 50000.0)
                ]
            ]
        ]

        var req = makeAuthorizedRequest(
            url: url,
            method: "POST",
            apiKey: key,
            fieldMask: "places.id,places.displayName,places.formattedAddress,places.location,places.primaryTypeDisplayName"
        )
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeValidated(req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let places = json["places"] as? [[String: Any]] else {
            return []
        }
        return places.compactMap(parsePlaceObject)
    }

    /// Kiểm tra nhanh tính hợp lệ của Google Maps API Key trong màn hình Cài đặt.
    public func verifyAPIKey(_ apiKey: String) async -> Result<String, GoogleMapsAPIError> {
        do {
            let results = try await autocomplete(
                input: "Hoan Kiem",
                near: WebMercator.defaultCenter,
                sessionToken: UUID().uuidString,
                languageCode: "vi",
                apiKey: apiKey
            )
            return .success("Kết nối Places API (New) thành công (\(results.count) gợi ý).")
        } catch let apiError as GoogleMapsAPIError {
            return .failure(apiError)
        } catch {
            return .failure(.networkFailure(error.localizedDescription))
        }
    }

    private func parsePlaceObject(_ item: [String: Any]) -> VietnamPlace? {
        guard let location = item["location"] as? [String: Any],
              let lat = location["latitude"] as? Double,
              let lng = location["longitude"] as? Double else {
            return nil
        }
        let id = (item["id"] as? String) ?? UUID().uuidString
        let name = (item["displayName"] as? [String: Any])?["text"] as? String ?? "Địa điểm Google Maps"
        let address = (item["formattedAddress"] as? String) ?? ""
        let category = (item["primaryTypeDisplayName"] as? [String: Any])?["text"] as? String ?? "Google Maps"
        return VietnamPlace(
            id: "gmp-\(id)",
            name: name,
            category: category,
            address: address,
            latitude: lat,
            longitude: lng
        )
    }

    private func makeAuthorizedRequest(url: URL, method: String, apiKey: String, fieldMask: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue(fieldMask, forHTTPHeaderField: "X-Goog-FieldMask")
        req.setValue(solutionID, forHTTPHeaderField: "X-Goog-Maps-Solution-ID")
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            req.setValue(bundleId, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        }
        return req
    }

    private func executeValidated(_ req: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw GoogleMapsAPIError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GoogleMapsAPIError.networkFailure("Phản hồi HTTP không hợp lệ")
        }

        if (200..<300).contains(http.statusCode) {
            return data
        }

        let serverMessage = Self.extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
        switch http.statusCode {
        case 400:
            throw GoogleMapsAPIError.invalidRequest(serverMessage)
        case 401, 403:
            throw GoogleMapsAPIError.permissionDenied(serverMessage)
        case 429:
            throw GoogleMapsAPIError.quotaExceeded(serverMessage)
        default:
            throw GoogleMapsAPIError.networkFailure("HTTP \(http.statusCode): \(serverMessage)")
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let err = json["error"] as? [String: Any],
              let msg = err["message"] as? String else {
            return nil
        }
        return msg
    }

    private static func googlePlaceTypes(for vietnameseCategory: String) -> [String] {
        let normalized = VietnamSearchService.stripVietnamese(vietnameseCategory)
        if normalized.contains("cay xang") || normalized.contains("xang") { return ["gas_station"] }
        if normalized.contains("tram sac") || normalized.contains("sac dien") { return ["electric_vehicle_charging_station"] }
        if normalized.contains("benh vien") { return ["hospital"] }
        if normalized.contains("nha thuoc") { return ["pharmacy"] }
        if normalized.contains("ca phe") || normalized.contains("cafe") { return ["cafe"] }
        if normalized.contains("atm") || normalized.contains("ngan hang") { return ["atm", "bank"] }
        if normalized.contains("gui xe") || normalized.contains("bai xe") { return ["parking"] }
        if normalized.contains("quan an") || normalized.contains("nha hang") { return ["restaurant"] }
        return []
    }
}

/// Dịch vụ tính toán lộ trình thông minh sử dụng Google Maps Platform Routes API v2 (`computeRoutes`).
public final class GoogleRoutesService {
    public static let shared = GoogleRoutesService()

    private let session: URLSession
    private let solutionID = "gmp_git_agentskills_v1"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: cfg)
    }

    public func computeRoute(
        from origin: CLLocationCoordinate2D,
        to destination: VietnamPlace,
        mode: TravelMode,
        settings: SyncedAppSettingsPayload,
        apiKey: String
    ) async throws -> ComputedRoute {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GoogleMapsAPIError.missingAPIKey }

        guard let url = URL(string: "https://routes.googleapis.com/directions/v2:computeRoutes") else {
            throw GoogleMapsAPIError.invalidRequest("URL Routes API không hợp lệ")
        }

        let googleTravelMode: String = {
            switch mode {
            case .motorbike: return "TWO_WHEELER"
            case .car: return "DRIVE"
            case .bicycle: return "BICYCLE"
            case .walking: return "WALK"
            }
        }()

        var body: [String: Any] = [
            "origin": [
                "location": [
                    "latLng": [
                        "latitude": origin.latitude,
                        "longitude": origin.longitude
                    ]
                ]
            ],
            "destination": [
                "location": [
                    "latLng": [
                        "latitude": destination.latitude,
                        "longitude": destination.longitude
                    ]
                ]
            ],
            "travelMode": googleTravelMode,
            "computeAlternativeRoutes": false,
            "languageCode": settings.voiceLanguage.rawValue,
            "units": settings.distanceUnit == .metric ? "METRIC" : "IMPERIAL"
        ]

        // Lưu ý bắt buộc của Routes API v2: chỉ DRIVE và TWO_WHEELER hỗ trợ routingPreference và routeModifiers.
        if mode == .car || mode == .motorbike {
            body["routingPreference"] = settings.trafficAwareRouting ? "TRAFFIC_AWARE" : "TRAFFIC_UNAWARE"
            body["routeModifiers"] = [
                "avoidTolls": settings.avoidTolls,
                "avoidHighways": settings.avoidHighways,
                "avoidFerries": settings.avoidFerries
            ]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue(solutionID, forHTTPHeaderField: "X-Goog-Maps-Solution-ID")
        req.setValue(
            "routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline,routes.legs.steps.navigationInstruction,routes.legs.steps.distanceMeters,routes.legs.steps.staticDuration,routes.legs.steps.startLocation",
            forHTTPHeaderField: "X-Goog-FieldMask"
        )
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            req.setValue(bundleId, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw GoogleMapsAPIError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GoogleMapsAPIError.networkFailure("Phản hồi HTTP không hợp lệ")
        }

        guard (200..<300).contains(http.statusCode) else {
            let msg = Self.extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            switch http.statusCode {
            case 400: throw GoogleMapsAPIError.invalidRequest(msg)
            case 401, 403: throw GoogleMapsAPIError.permissionDenied(msg)
            case 429: throw GoogleMapsAPIError.quotaExceeded(msg)
            default: throw GoogleMapsAPIError.networkFailure("HTTP \(http.statusCode): \(msg)")
            }
        }

        guard let parsed = Self.parseRoutesResponse(data: data, destination: destination, mode: mode) else {
            throw GoogleMapsAPIError.emptyResult
        }
        return parsed
    }

    private static func parseRoutesResponse(
        data: Data,
        destination: VietnamPlace,
        mode: TravelMode
    ) -> ComputedRoute? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let routes = json["routes"] as? [[String: Any]],
              let firstRoute = routes.first else {
            return nil
        }

        let totalDistance = Double((firstRoute["distanceMeters"] as? Int) ?? 0)
        let durationStr = (firstRoute["duration"] as? String) ?? "60s"
        let totalDuration = parseGoogleDurationSeconds(durationStr)

        let encodedPolyline = (firstRoute["polyline"] as? [String: Any])?["encodedPolyline"] as? String ?? ""
        let polyline = decodePolyline5(encodedPolyline)
        guard !polyline.isEmpty else { return nil }

        let legs = (firstRoute["legs"] as? [[String: Any]]) ?? []
        let rawSteps = (legs.first?["steps"] as? [[String: Any]]) ?? []

        let steps: [RouteStep] = rawSteps.compactMap { s in
            let nav = s["navigationInstruction"] as? [String: Any]
            let instruction = (nav?["instructions"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Đi tiếp"
            let maneuverStr = (nav?["maneuver"] as? String) ?? "STRAIGHT"
            let stepDist = Double((s["distanceMeters"] as? Int) ?? 0)
            let stepDur = parseGoogleDurationSeconds((s["staticDuration"] as? String) ?? "0s")
            let startLatLng = (s["startLocation"] as? [String: Any])?["latLng"] as? [String: Any]
            let lat = (startLatLng?["latitude"] as? Double) ?? destination.latitude
            let lng = (startLatLng?["longitude"] as? Double) ?? destination.longitude

            return RouteStep(
                instruction: instruction.isEmpty ? "Đi tiếp theo tuyến đường" : instruction,
                streetName: "",
                distanceMeters: stepDist,
                durationSeconds: stepDur,
                maneuver: mapGoogleManeuver(maneuverStr),
                latitude: lat,
                longitude: lng
            )
        }

        let finalSteps: [RouteStep] = steps.isEmpty ? [
            RouteStep(
                instruction: "Đi tới \(destination.name)",
                streetName: destination.address,
                distanceMeters: totalDistance,
                durationSeconds: totalDuration,
                maneuver: .depart,
                latitude: polyline.first?.lat ?? destination.latitude,
                longitude: polyline.first?.lon ?? destination.longitude
            ),
            RouteStep(
                instruction: "Bạn đã đến \(destination.name)",
                streetName: destination.name,
                distanceMeters: 0,
                durationSeconds: 0,
                maneuver: .arrive,
                latitude: destination.latitude,
                longitude: destination.longitude
            )
        ] : steps

        return ComputedRoute(
            destination: destination,
            mode: mode,
            totalDistanceMeters: totalDistance,
            totalDurationSeconds: totalDuration,
            polyline: polyline,
            steps: finalSteps,
            isOfflineFallback: false,
            providerName: "Google Routes API",
            hasBetaModeWarning: (mode == .motorbike || mode == .walking)
        )
    }

    /// Giải mã chuỗi Google Encoded Polyline5 (độ chính xác 1e-5 độ) của Routes API v2.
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

    private static func parseGoogleDurationSeconds(_ value: String) -> Double {
        let stripped = value.replacingOccurrences(of: "s", with: "")
        return Double(stripped) ?? 60.0
    }

    private static func mapGoogleManeuver(_ maneuver: String) -> ManeuverKind {
        switch maneuver {
        case "DEPART": return .depart
        case "TURN_SLIGHT_RIGHT", "RAMP_RIGHT", "FORK_RIGHT", "MERGE": return .slightRight
        case "TURN_RIGHT": return .turnRight
        case "TURN_SHARP_RIGHT": return .sharpRight
        case "TURN_SLIGHT_LEFT", "RAMP_LEFT", "FORK_LEFT": return .slightLeft
        case "TURN_LEFT": return .turnLeft
        case "TURN_SHARP_LEFT": return .sharpLeft
        case "UTURN_LEFT", "UTURN_RIGHT": return .uTurn
        case "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT": return .roundabout
        default: return .straight
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let err = json["error"] as? [String: Any],
              let msg = err["message"] as? String else {
            return nil
        }
        return msg
    }
}

/// Bộ điều phối định tuyến hợp nhất giữa Google Routes API v2 và Valhalla Việt Nam.
public struct SmartRouteOutcome {
    public let route: ComputedRoute
    public let warningBannerMessage: String?

    public init(route: ComputedRoute, warningBannerMessage: String? = nil) {
        self.route = route
        self.warningBannerMessage = warningBannerMessage
    }
}

public final class SmartRouteEngine {
    public static let shared = SmartRouteEngine()
    private init() {}

    @MainActor
    public func computeRoute(
        from origin: CLLocationCoordinate2D,
        to destination: VietnamPlace,
        mode: TravelMode
    ) async -> SmartRouteOutcome {
        let store = AppSettingsStore.shared
        let cfg = store.settings
        let apiKey = store.effectiveGoogleMapsAPIKey

        let shouldTryGoogle: Bool = {
            switch cfg.routingProvider {
            case .googleRoutes:
                return true
            case .valhallaVN:
                return false
            case .autoSmart:
                return cfg.mapEngine == .googleMaps && !apiKey.isEmpty
            }
        }()

        if shouldTryGoogle {
            do {
                let route = try await GoogleRoutesService.shared.computeRoute(
                    from: origin,
                    to: destination,
                    mode: mode,
                    settings: cfg,
                    apiKey: apiKey
                )
                return SmartRouteOutcome(route: route, warningBannerMessage: nil)
            } catch let apiError as GoogleMapsAPIError {
                let fallback = await ValhallaRouteService.shared.computeRoute(
                    from: origin,
                    to: destination,
                    mode: mode,
                    settings: cfg
                )
                return SmartRouteOutcome(
                    route: fallback,
                    warningBannerMessage: "\(apiError.localizedDescription) Đã chuyển sang định tuyến dự phòng \(fallback.providerName)."
                )
            } catch {
                let fallback = await ValhallaRouteService.shared.computeRoute(
                    from: origin,
                    to: destination,
                    mode: mode,
                    settings: cfg
                )
                return SmartRouteOutcome(
                    route: fallback,
                    warningBannerMessage: "Không kết nối được Google Routes API. Đang dùng \(fallback.providerName)."
                )
            }
        }

        let valhallaRoute = await ValhallaRouteService.shared.computeRoute(
            from: origin,
            to: destination,
            mode: mode,
            settings: cfg
        )
        return SmartRouteOutcome(route: valhallaRoute, warningBannerMessage: nil)
    }
}
