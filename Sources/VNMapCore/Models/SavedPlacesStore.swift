import Foundation
import CoreLocation

/// Thông tin tác giả & phiên bản chính thức của ứng dụng.
public enum AppAuthorInfo {
    public static let appName = "ViệtĐồ G-Nav"
    public static let version = "2.1"
    public static let authorName = "Phạm Ngọc Thanh"
    public static let organization = "Agribank"
    public static let fullCredit = "Phạm Ngọc Thanh — Agribank"
}

/// Lưu trữ Nhà, Cơ quan và Lịch sử 10 địa điểm gần nhất ngay trên Apple Watch & iPhone.
@MainActor
public final class SavedPlacesStore: ObservableObject {
    public static let shared = SavedPlacesStore()

    @Published public var homePlace: VietnamPlace? {
        didSet { savePlace(homePlace, key: homeKey) }
    }
    @Published public var workPlace: VietnamPlace? {
        didSet { savePlace(workPlace, key: workKey) }
    }
    @Published public var recentPlaces: [VietnamPlace] = []

    private let homeKey = "vnmap_saved_home_v2"
    private let workKey = "vnmap_saved_work_v2"
    private let recentsKey = "vnmap_recent_places_v2"

    private init() {
        homePlace = loadPlace(key: homeKey)
        workPlace = loadPlace(key: workKey)
        if let data = UserDefaults.standard.data(forKey: recentsKey),
           let list = try? JSONDecoder().decode([VietnamPlace].self, from: data) {
            recentPlaces = list
        }
    }

    public func addRecent(_ place: VietnamPlace) {
        recentPlaces.removeAll { $0.name.lowercased() == place.name.lowercased() }
        recentPlaces.insert(place, at: 0)
        if recentPlaces.count > 10 {
            recentPlaces = Array(recentPlaces.prefix(10))
        }
        if let data = try? JSONEncoder().encode(recentPlaces) {
            UserDefaults.standard.set(data, forKey: recentsKey)
        }
    }

    public func clearRecents() {
        recentPlaces = []
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }

    public func setHome(coordinate: CLLocationCoordinate2D, address: String = "Vị trí Nhà đã lưu") {
        homePlace = VietnamPlace(
            id: "saved-home",
            name: "Nhà riêng",
            category: "Nhà",
            address: address,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }

    public func setHome(place: VietnamPlace) {
        homePlace = VietnamPlace(
            id: "saved-home",
            name: "Nhà riêng",
            category: "Nhà",
            address: place.address.isEmpty ? place.name : place.address,
            latitude: place.latitude,
            longitude: place.longitude
        )
    }

    public func clearHome() {
        homePlace = nil
    }

    public func setWork(coordinate: CLLocationCoordinate2D, address: String = "Vị trí Cơ quan đã lưu") {
        workPlace = VietnamPlace(
            id: "saved-work",
            name: "Cơ quan",
            category: "Cơ quan",
            address: address,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }

    public func setWork(place: VietnamPlace) {
        workPlace = VietnamPlace(
            id: "saved-work",
            name: "Cơ quan",
            category: "Cơ quan",
            address: place.address.isEmpty ? place.name : place.address,
            latitude: place.latitude,
            longitude: place.longitude
        )
    }

    public func clearWork() {
        workPlace = nil
    }

    private func savePlace(_ place: VietnamPlace?, key: String) {
        if let place, let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func loadPlace(key: String) -> VietnamPlace? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(VietnamPlace.self, from: data)
    }
}
