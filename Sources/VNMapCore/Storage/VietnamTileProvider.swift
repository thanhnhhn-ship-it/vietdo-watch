import Foundation
import UIKit

/// Động cơ cung cấp mảnh bản đồ 3 tầng cho Apple Watch (đã tối ưu cho watchOS Bluetooth/Wi-Fi proxy):
/// Tầng 1: RAM Cache (< 28 MB) -> Tầng 2: Offline Disk (PMTiles / Cache) -> Tầng 3: Đa nguồn CDN dự phòng + Tự lưu Offline.
@MainActor
public final class VietnamTileProvider: ObservableObject {
    @Published public private(set) var tileRevision: Int = 0
    @Published public private(set) var installedOfflinePacks: [String] = []
    @Published public private(set) var isLoadingTiles: Bool = false

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlightKeys = Set<String>()
    private var pmTilesReaders: [PMTilesReader] = []
    private let session: URLSession

    public init() {
        memoryCache.countLimit = 64
        memoryCache.totalCostLimit = 28 * 1024 * 1024

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 45
        cfg.waitsForConnectivity = true
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Apple Watch; watchOS 10.0) VietDoWatch/1.1"
        ]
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
        tileRevision &+= 1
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

    /// Đọc ảnh mảnh bản đồ có sẵn trong RAM / Offline Disk (KHÔNG gây side-effect khi SwiftUI đang vẽ).
    public func cachedTileImage(z: Int, x: Int, y: Int, theme: MapTheme) -> UIImage? {
        let maxIndex = (1 << z) - 1
        guard z >= 0, z <= 19, x >= 0, x <= maxIndex, y >= 0, y <= maxIndex else { return nil }

        let key = "\(theme.rawValue)/\(z)/\(x)/\(y)"
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }

        // Tầng 2A: PMTiles raster offline
        for reader in pmTilesReaders where reader.header.tileType != 1 {
            if let raw = reader.tileData(z: z, x: x, y: y), let img = UIImage(data: raw) {
                memoryCache.setObject(img, forKey: key as NSString, cost: raw.count)
                return img
            }
        }

        // Tầng 2B: Bộ nhớ đệm đĩa đã lưu tự động
        let diskURL = diskPath(theme: theme, z: z, x: x, y: y)
        if let diskData = try? Data(contentsOf: diskURL), let img = UIImage(data: diskData) {
            memoryCache.setObject(img, forKey: key as NSString, cost: diskData.count)
            return img
        }

        return nil
    }

    /// Tải trước toàn bộ các mảnh bản đồ trong khung hình Apple Watch (gọi ngoài vòng vẽ Canvas).
    public func prefetchTiles(z: Int, minX: Int, maxX: Int, minY: Int, maxY: Int, theme: MapTheme) {
        guard theme != .vectorNative else { return }
        let maxIndex = (1 << z) - 1
        let clampedMinX = max(0, minX)
        let clampedMaxX = min(maxIndex, maxX)
        let clampedMinY = max(0, minY)
        let clampedMaxY = min(maxIndex, maxY)
        guard clampedMinX <= clampedMaxX, clampedMinY <= clampedMaxY else { return }

        for tx in clampedMinX...clampedMaxX {
            for ty in clampedMinY...clampedMaxY {
                if cachedTileImage(z: z, x: tx, y: ty, theme: theme) != nil {
                    continue
                }
                let key = "\(theme.rawValue)/\(z)/\(tx)/\(ty)"
                if !inFlightKeys.contains(key) {
                    inFlightKeys.insert(key)
                    isLoadingTiles = true
                    let diskURL = diskPath(theme: theme, z: z, x: tx, y: ty)
                    Task { [weak self] in
                        await self?.fetchAndCacheTile(key: key, theme: theme, z: z, x: tx, y: ty, diskURL: diskURL)
                    }
                }
            }
        }
    }

    private func fetchAndCacheTile(key: String, theme: MapTheme, z: Int, x: Int, y: Int, diskURL: URL) async {
        defer {
            inFlightKeys.remove(key)
            isLoadingTiles = !inFlightKeys.isEmpty
        }

        for url in remoteTileURLs(theme: theme, z: z, x: x, y: y) {
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let image = UIImage(data: data) else {
                    continue
                }

                let folder = diskURL.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: diskURL, options: .atomic)

                memoryCache.setObject(image, forKey: key as NSString, cost: data.count)
                tileRevision &+= 1
                return
            } catch {
                continue
            }
        }
    }

    private func diskPath(theme: MapTheme, z: Int, x: Int, y: Int) -> URL {
        tileCacheDirectory
            .appendingPathComponent(theme.rawValue, isDirectory: true)
            .appendingPathComponent("\(z)", isDirectory: true)
            .appendingPathComponent("\(x)", isDirectory: true)
            .appendingPathComponent("\(y).png")
    }

    /// Danh sách CDN dự phòng tự động chuyển đổi nếu 1 máy chủ bị chậm/chặn trên Apple Watch.
    private func remoteTileURLs(theme: MapTheme, z: Int, x: Int, y: Int) -> [URL] {
        switch theme {
        case .vectorNative:
            return []
        case .darkOLED:
            return [
                URL(string: "https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/\(z)/\(y)/\(x)"),
                URL(string: "https://tile.openstreetmap.org/\(z)/\(x)/\(y).png")
            ].compactMap { $0 }
        case .standardDay:
            return [
                URL(string: "https://tile.openstreetmap.org/\(z)/\(x)/\(y).png"),
                URL(string: "https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/\(z)/\(y)/\(x)")
            ].compactMap { $0 }
        case .satellite:
            return [
                URL(string: "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/\(z)/\(y)/\(x)"),
                URL(string: "https://wayback.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/WMTS/1.0.0/default028mm/MapServer/tile/12718/\(z)/\(y)/\(x)")
            ].compactMap { $0 }
        }
    }
}
