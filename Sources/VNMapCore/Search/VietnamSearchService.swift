import Foundation
import CoreLocation
import SQLite3

/// Dịch vụ tìm kiếm địa chỉ & POI Việt Nam:
/// Ưu tiên 1: CSDL SQLite FTS5 + R-Tree ngoại tuyến (vn-search.sqlite) < 15 ms.
/// Ưu tiên 2: Địa điểm Việt Nam tích hợp sẵn + Nominatim tiếng Việt (khi online).
public final class VietnamSearchService {
    public static let shared = VietnamSearchService()

    private init() {}

    public var offlineDatabaseURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("OfflinePacks/vn-search.sqlite")
    }

    public func hasOfflineSearchDatabase() -> Bool {
        FileManager.default.fileExists(atPath: offlineDatabaseURL.path)
    }

    public func search(query: String, near location: CLLocationCoordinate2D?) async -> [VietnamPlace] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return VietnamPlace.featuredVietnamPlaces }

        // 1. Tìm kiếm siêu tốc trong CSDL SQLite FTS5 ngoại tuyến (nếu đã đồng bộ)
        let offlineHits = searchSQLiteFTS5(query: trimmed, limit: 15)
        if !offlineHits.isEmpty {
            return sortByDistance(offlineHits, near: location)
        }

        // 2. Lọc nhanh trong danh mục Việt Nam có sẵn (không dấu & có dấu)
        let normalizedQuery = Self.stripVietnamese(trimmed)
        let curatedHits = VietnamPlace.featuredVietnamPlaces.filter { place in
            Self.stripVietnamese(place.name).contains(normalizedQuery) ||
            Self.stripVietnamese(place.address).contains(normalizedQuery) ||
            Self.stripVietnamese(place.category).contains(normalizedQuery)
        }

        // 3. Bổ sung kết quả trực tuyến từ Nominatim Việt Nam (nếu có mạng)
        let onlineHits = await searchOnlineVietnam(query: trimmed, near: location)
        let combined = curatedHits + onlineHits.filter { online in
            !curatedHits.contains(where: { $0.name.lowercased() == online.name.lowercased() })
        }
        return sortByDistance(combined, near: location)
    }

    /// Tìm tiện ích Việt Nam gần vị trí hiện tại (Cây xăng, Trạm sạc, Bệnh viện, ATM, Quán ăn...).
    public func searchNearby(categoryVietnamese: String, near location: CLLocationCoordinate2D) async -> [VietnamPlace] {
        let offline = searchSQLiteNearby(category: categoryVietnamese, near: location, radiusKm: 5.0)
        if !offline.isEmpty {
            return sortByDistance(offline, near: location)
        }
        return await searchOnlineVietnam(query: categoryVietnamese, near: location)
    }

    // MARK: - SQLite FTS5 Offline Query
    private func searchSQLiteFTS5(query: String, limit: Int) -> [VietnamPlace] {
        guard hasOfflineSearchDatabase() else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(offlineDatabaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_close(db) }

        let tokenQuery = Self.stripVietnamese(query)
            .split(separator: " ")
            .map { "\($0)*" }
            .joined(separator: " ")

        let sql = """
        SELECT p.id, p.name_vi, p.category, COALESCE(p.address, ''), p.lat, p.lon
        FROM places_fts f
        JOIN places p ON p.id = f.rowid
        WHERE places_fts MATCH ?
        ORDER BY p.rank DESC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, tokenQuery, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var results: [VietnamPlace] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = String(sqlite3_column_int64(stmt, 0))
            let name = Self.columnString(stmt, 1)
            let cat = Self.columnString(stmt, 2)
            let addr = Self.columnString(stmt, 3)
            let lat = sqlite3_column_double(stmt, 4)
            let lon = sqlite3_column_double(stmt, 5)
            results.append(VietnamPlace(id: "sqlite-\(id)", name: name, category: cat, address: addr, latitude: lat, longitude: lon))
        }
        return results
    }

    private func searchSQLiteNearby(category: String, near location: CLLocationCoordinate2D, radiusKm: Double) -> [VietnamPlace] {
        guard hasOfflineSearchDatabase() else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(offlineDatabaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_close(db) }

        let dLat = radiusKm / 111.0
        let dLon = radiusKm / (111.0 * max(0.2, cos(location.latitude * .pi / 180.0)))

        let sql = """
        SELECT p.id, p.name_vi, p.category, COALESCE(p.address, ''), p.lat, p.lon
        FROM places_rtree r
        JOIN places p ON p.id = r.id
        WHERE r.min_lat >= ? AND r.max_lat <= ?
          AND r.min_lon >= ? AND r.max_lon <= ?
          AND p.category = ?
        LIMIT 20;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_double(stmt, 1, location.latitude - dLat)
        sqlite3_bind_double(stmt, 2, location.latitude + dLat)
        sqlite3_bind_double(stmt, 3, location.longitude - dLon)
        sqlite3_bind_double(stmt, 4, location.longitude + dLon)
        sqlite3_bind_text(stmt, 5, category, -1, SQLITE_TRANSIENT)

        var results: [VietnamPlace] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = String(sqlite3_column_int64(stmt, 0))
            let name = Self.columnString(stmt, 1)
            let cat = Self.columnString(stmt, 2)
            let addr = Self.columnString(stmt, 3)
            let lat = sqlite3_column_double(stmt, 4)
            let lon = sqlite3_column_double(stmt, 5)
            results.append(VietnamPlace(id: "near-\(id)", name: name, category: cat, address: addr, latitude: lat, longitude: lon))
        }
        return results
    }

    private static func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    // MARK: - Online Vietnam Fallback (Nominatim)
    private func searchOnlineVietnam(query: String, near location: CLLocationCoordinate2D?) async -> [VietnamPlace] {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "countrycodes", value: "vn"),
            URLQueryItem(name: "accept-language", value: "vi"),
            URLQueryItem(name: "limit", value: "10")
        ]
        if let loc = location {
            let viewbox = "\(loc.longitude - 0.15),\(loc.latitude + 0.15),\(loc.longitude + 0.15),\(loc.latitude - 0.15)"
            items.append(URLQueryItem(name: "viewbox", value: viewbox))
        }
        components.queryItems = items

        guard let url = components.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("VietDoWatch/1.0 (Vietnam Apple Watch Map)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return arr.compactMap { item in
                guard let latStr = item["lat"] as? String, let lonStr = item["lon"] as? String,
                      let lat = Double(latStr), let lon = Double(lonStr) else { return nil }
                let fullName = (item["display_name"] as? String) ?? query
                let shortName = (item["name"] as? String)?.isEmpty == false
                    ? (item["name"] as! String)
                    : String(fullName.split(separator: ",").first ?? Substring(query))
                return VietnamPlace(
                    id: "nom-\(item["place_id"] ?? UUID().uuidString)",
                    name: shortName,
                    category: (item["type"] as? String)?.capitalized ?? "Địa điểm",
                    address: fullName,
                    latitude: lat,
                    longitude: lon
                )
            }
        } catch {
            return []
        }
    }

    private func sortByDistance(_ places: [VietnamPlace], near location: CLLocationCoordinate2D?) -> [VietnamPlace] {
        guard let loc = location else { return places }
        return places.sorted {
            WebMercator.distanceMeters(from: loc, to: $0.coordinate) <
            WebMercator.distanceMeters(from: loc, to: $1.coordinate)
        }
    }

    public static func stripVietnamese(_ text: String) -> String {
        let replaced = text.replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
        return replaced
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Instant Exact Vietnam Address Autocomplete & Resolution (PointAddress)

    public struct AddressSuggestion: Identifiable, Hashable {
        public let id: String
        public let magicKey: String
        public let primaryText: String
        public let secondaryText: String
        public let fullText: String
        public let isExactAddress: Bool

        public init(id: String, magicKey: String, primaryText: String, secondaryText: String, fullText: String, isExactAddress: Bool) {
            self.id = id
            self.magicKey = magicKey
            self.primaryText = primaryText
            self.secondaryText = secondaryText
            self.fullText = fullText
            self.isExactAddress = isExactAddress
        }
    }

    /// Gợi ý địa chỉ Việt Nam tức thì (~120ms) chính xác tới số nhà, tên đường, phường/xã.
    public func suggestVietnamAddresses(input: String, near location: CLLocationCoordinate2D?) async -> [AddressSuggestion] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        let (normalized, hasExplicitCity) = Self.normalizeVietnamAddressQuery(trimmed)
        var comps = URLComponents(string: "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/suggest")!
        var items = [
            URLQueryItem(name: "f", value: "json"),
            URLQueryItem(name: "text", value: normalized),
            URLQueryItem(name: "countryCode", value: "VNM"),
            URLQueryItem(name: "maxSuggestions", value: "7")
        ]
        if let loc = location, !hasExplicitCity {
            items.append(URLQueryItem(name: "location", value: "\(loc.longitude),\(loc.latitude)"))
        }
        comps.queryItems = items
        guard let url = comps.url else { return [] }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("VietDoWatch/2.2", forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let raw = json["suggestions"] as? [[String: Any]] else { return [] }

            var seen = Set<String>()
            var output: [AddressSuggestion] = []
            for item in raw {
                let rawText = (item["text"] as? String) ?? ""
                let cleaned = Self.cleanAddressLabel(rawText)
                let key = cleaned.lowercased()
                guard !cleaned.isEmpty, !seen.contains(key) else { continue }
                seen.insert(key)
                let magicKey = (item["magicKey"] as? String) ?? ""
                let parts = cleaned.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                let primary = parts.first ?? cleaned
                let secondary = parts.count > 1 ? parts[1] : ""
                let startsWithDigit = primary.first?.isNumber == true
                output.append(AddressSuggestion(
                    id: "arc-\(magicKey.isEmpty ? cleaned : magicKey)",
                    magicKey: magicKey,
                    primaryText: primary,
                    secondaryText: secondary,
                    fullText: cleaned,
                    isExactAddress: startsWithDigit
                ))
            }
            return output
        } catch {
            return []
        }
    }

    /// Giải mã tọa độ chính xác đến số nhà (`PointAddress`) cho một địa chỉ Việt Nam.
    public func resolveVietnamAddress(text: String, magicKey: String? = nil, near location: CLLocationCoordinate2D?) async -> [VietnamPlace] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let (normalized, hasExplicitCity) = Self.normalizeVietnamAddressQuery(trimmed)
        var comps = URLComponents(string: "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates")!
        var items = [
            URLQueryItem(name: "f", value: "json"),
            URLQueryItem(name: "SingleLine", value: (magicKey?.isEmpty == false) ? trimmed : normalized),
            URLQueryItem(name: "countryCode", value: "VNM"),
            URLQueryItem(name: "outFields", value: "Match_addr,Addr_type,PlaceName,StAddr"),
            URLQueryItem(name: "maxLocations", value: "5")
        ]
        if let magicKey, !magicKey.isEmpty {
            items.append(URLQueryItem(name: "magicKey", value: magicKey))
        } else if let loc = location, !hasExplicitCity {
            items.append(URLQueryItem(name: "location", value: "\(loc.longitude),\(loc.latitude)"))
        }
        comps.queryItems = items
        guard let url = comps.url else { return [] }

        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("VietDoWatch/2.2", forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let candidates = json["candidates"] as? [[String: Any]] else { return [] }

            return candidates.enumerated().compactMap { idx, c in
                guard let loc = c["location"] as? [String: Any],
                      let lat = loc["y"] as? Double,
                      let lng = loc["x"] as? Double else { return nil }
                let attrs = c["attributes"] as? [String: Any]
                let rawAddr = (attrs?["Match_addr"] as? String) ?? (c["address"] as? String) ?? trimmed
                let addr = Self.cleanAddressLabel(rawAddr)
                let placeName = ((attrs?["PlaceName"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
                let stAddr = ((attrs?["StAddr"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
                let addrType = (attrs?["Addr_type"] as? String) ?? "Address"
                let fallbackTitle = addr.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? addr
                let title = !placeName.isEmpty ? placeName : (!stAddr.isEmpty ? stAddr : fallbackTitle)
                let cat = addrType == "PointAddress" ? "Số nhà chính xác" : (addrType == "POI" ? "Địa điểm" : "Địa chỉ")
                return VietnamPlace(
                    id: "arc-res-\(idx)-\(String(format: "%.5f-%.5f", lat, lng))",
                    name: title,
                    category: cat,
                    address: addr,
                    latitude: lat,
                    longitude: lng
                )
            }
        } catch {
            return []
        }
    }

    private static func cleanAddressLabel(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [", VNM", ", VN", ", Vietnam", ", Việt Nam"] {
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    private static func normalizeVietnamAddressQuery(_ raw: String) -> (String, Bool) {
        let lower = stripVietnamese(raw)
        let explicitCities = ["ha noi", "hanoi", "ho chi minh", "tphcm", "tp hcm", "sai gon", "da nang", "hai phong", "can tho", "nha trang", "da lat", "hue", "vung tau", "binh duong", "dong nai"]
        let hasCity = explicitCities.contains(where: { lower.contains($0) })

        // Quy đổi địa danh Quận 1..12 sang TP. Hồ Chí Minh phù hợp địa giới 2 cấp mới
        if let regex = try? NSRegularExpression(pattern: ",?\\s*(quận|quan|q\\.?)\\s*(1[0-2]|[1-9])\\b", options: [.caseInsensitive]) {
            let range = NSRange(raw.startIndex..., in: raw)
            if regex.firstMatch(in: raw, range: range) != nil {
                let stripped = regex.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
                return (hasCity ? stripped : "\(stripped), Hồ Chí Minh", true)
            }
        }
        if hasCity { return (raw, true) }
        let hcmDistricts = ["binh thanh", "tan binh", "tan phu", "go vap", "phu nhuan", "thu duc", "binh tan"]
        if hcmDistricts.contains(where: { lower.contains($0) }) {
            return ("\(raw), Hồ Chí Minh", true)
        }
        let hnDistricts = ["hoan kiem", "ba dinh", "dong da", "cau giay", "hai ba trung", "thanh xuan", "tay ho", "hoang mai", "long bien", "nam tu liem", "bac tu liem", "ha dong"]
        if hnDistricts.contains(where: { lower.contains($0) }) {
            return ("\(raw), Hà Nội", true)
        }
        return (raw, false)
    }
}
