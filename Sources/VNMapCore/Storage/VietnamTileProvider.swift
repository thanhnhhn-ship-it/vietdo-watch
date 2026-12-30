import Foundation
import UIKit
import SQLite3

/// Động cơ cung cấp mảnh bản đồ 3 tầng cho Apple Watch:
/// Tầng 1: RAM Cache (< 30 MB) -> Tầng 2: Offline Disk (PMTiles / MBTiles / Cache) -> Tầng 3: CDN Online + Tự lưu Offline.
@MainActor
public final class VietnamTileProvider: ObservableObject {
    @Published public private(set) var tileRevision: Int = 0
    @Published public private(set) var installedOfflinePacks: [String] = []

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlightKeys = Set<String>()
    private var pmTilesReaders: [PMTilesReader] = []
    private let session: URLSession

    public init() {
        memoryCache.countLimit = 48
        memoryCache.totalCostLimit = 28 * 1024 * 1024 // Giới hạn tối đa 28 MB RAM cho Apple Watch

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.httpAdditionalHeaders = ["User-Agent": "VietDoWatch/1.0 (watchOS; Vietnam Offline Map)"]
        self.session = URLSession(configuration: cfg)

        reloadOfflinePacks()
    }

    public var offlinePacksDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("OfflinePacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public var tileCacheDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = caches.appendingPathComponent("VNTileCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Quét lại toàn bộ gói bản đồ offline đã đồng bộ từ iPhone sang Apple Watch.
    public func reloadOfflinePacks() {
        pmTilesReaders.removeAll()
        var names: [String] = []

        if let urls = try? FileManager.default.contentsOfDirectory(
            at: offlinePacksDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) {
            for url in urls where url.pathExtension.lowercased() == "pmtiles" {
                if let reader = PMTilesReader(fileURL: url) {
                    pmTilesReaders.append(reader)
                    names.append(url.deletingPathExtension().lastPathComponent)
                }
            }
        }
        installedOfflinePacks = names.sorted()
    }

    public func clearDiskCache() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: tileCacheDirectory)
        try? FileManager.default.createDirectory(at: tileCacheDirectory, withIntermediateDirectories: true)
        tileRevision += 1
    }

    public func cachedDiskSizeMB() -> Double {
        let fm = FileManager.default
        var total: Int64 = 0
        for root in [tileCacheDirectory, offlinePacksDirectory] {
            if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let url as URL in enumerator {
                    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                        total += Int64(size)
                    }
                }
            }
        }
        return Double(total) / 1_048_576.0
    }

    /// Lấy ảnh mảnh bản đồ (z, x, y) theo giao diện hiện tại. Nếu chưa có sẵn, tự tải bất đồng bộ và cập nhật Canvas.
    public func tileImage(z: Int, x: Int, y: Int, theme: MapTheme) -> UIImage? {
        let maxIndex = (1 << z) - 1
        guard z >= 0, z <= 19, x >= 0, x <= maxIndex, y >= 0, y <= maxIndex else { return nil }

        let key = "\(theme.rawValue)/\(z)/\(x)/\(y)"
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }

        // Tầng 2A: Kiểm tra PMTiles raster offline (PNG/JPEG/WebP, tileType != 1)
        for reader in pmTilesReaders where reader.header.tileType != 1 {
            if let raw = reader.tileData(z: z, x: x, y: y), let img = UIImage(data: raw) {
                memoryCache.setObject(img, forKey: key as NSString, cost: raw.count)
                return img
            }
        }

        // Tầng 2B: Kiểm tra bộ nhớ đệm đĩa đã lưu tự động
        let diskURL = diskPath(theme: theme, z: z, x: x, y: y)
        if let diskData = try? Data(contentsOf: diskURL), let img = UIImage(data: diskData) {
            memoryCache.setObject(img, forKey: key as NSString, cost: diskData.count)
            return img
        }

        // Tầng 3: Tải mảnh bản đồ từ máy chủ trực tuyến & tự lưu làm cache offline cho lần sau
        if !inFlightKeys.contains(key) {
            inFlightKeys.insert(key)
            Task { [weak self] in
                await self?.fetchAndCacheTile(key: key, theme: theme, z: z, x: x, y: y, diskURL: diskURL)
            }
        }
        return nil
    }

    private func fetchAndCacheTile(key: String, theme: MapTheme, z: Int, x: Int, y: Int, diskURL: URL) async {
        defer { inFlightKeys.remove(key) }
        guard let url = remoteTileURL(theme: theme, z: z, x: x, y: y) else { return }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let image = UIImage(data: data) else {
                return
            }

            let folder = diskURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: diskURL, options: .atomic)

            memoryCache.setObject(image, forKey: key as NSString, cost: data.count)
            tileRevision &+= 1
        } catch {
            // Ngoại tuyến hoàn toàn: giữ im lặng để không làm gián đoạn giao diện
        }
    }

    private func diskPath(theme: MapTheme, z: Int, x: Int, y: Int) -> URL {
        tileCacheDirectory
            .appendingPathComponent(theme.rawValue, isDirectory: true)
            .appendingPathComponent("\(z)", isDirectory: true)
            .appendingPathComponent("\(x)", isDirectory: true)
            .appendingPathComponent("\(y).png")
    }

    private func remoteTileURL(theme: MapTheme, z: Int, x: Int, y: Int) -> URL? {
        switch theme {
        case .darkOLED:
            // Carto Dark Matter @2x: tương phản cực tốt trên màn hình OLED Apple Watch
            let sub = ["a", "b", "c", "d"][(x + y) % 4]
            return URL(string: "https://\(sub).basemaps.cartocdn.com/dark_all/\(z)/\(x)/\(y)@2x.png")
        case .standardDay:
            // OpenStreetMap chuẩn chi tiết từng con đường & ngõ tại Việt Nam
            return URL(string: "https://tile.openstreetmap.org/\(z)/\(x)/\(y).png")
        case .satellite:
            // Ảnh vệ tinh độ phân giải cao Esri World Imagery
            return URL(string: "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/\(z)/\(y)/\(x)")
        }
    }
}
