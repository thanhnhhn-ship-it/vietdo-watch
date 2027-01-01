import Foundation
import WatchConnectivity
import CryptoKit

/// Quản lý đồng bộ hai chiều kiểu G Navigation giữa iPhone Companion và Apple Watch:
/// - Gửi nhanh điểm đến (VietnamPlace) hoặc trọn bộ lộ trình đã tính sẵn (ComputedRoute) để Watch mở dẫn đường tức thì.
/// - Chuyển gói bản đồ Offline PMTiles / SQLite qua Wi-Fi cục bộ kèm xác thực SHA-256.
@MainActor
public final class WatchSyncService: NSObject, ObservableObject {
    public static let shared = WatchSyncService()

    @Published public private(set) var isReachable: Bool = false
    @Published public private(set) var receivedDestination: VietnamPlace?
    @Published public private(set) var receivedRoute: ComputedRoute?
    @Published public private(set) var lastSyncMessage: String = "Sẵn sàng đồng bộ"
    @Published public private(set) var activeTransferProgress: Double = 0.0

    public var onOfflinePackInstalled: (() -> Void)?

    private override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    /// iPhone -> Apple Watch: Gửi ngay một địa điểm Việt Nam để xem trên đồng hồ.
    public func sendDestinationToWatch(_ place: VietnamPlace) {
        guard WCSession.isSupported() else { return }
        guard let encoded = try? JSONEncoder().encode(place) else { return }
        let payload: [String: Any] = ["destination_json": encoded]
        deliverPayload(payload, successText: "Đã gửi \"\(place.name)\" sang Apple Watch")
    }

    /// iPhone -> Apple Watch (chuẩn G Navigation): Gửi trọn bộ lộ trình Turn-by-Turn để Watch bắt đầu dẫn đường ngay lập tức!
    public func sendRouteToWatch(_ route: ComputedRoute) {
        guard WCSession.isSupported() else { return }
        guard let encoded = try? JSONEncoder().encode(route) else { return }
        let payload: [String: Any] = ["route_json": encoded]
        deliverPayload(payload, successText: "Đã phát lộ trình \"\(route.destination.name)\" sang Apple Watch")
    }

    /// iPhone -> Apple Watch: Đồng bộ toàn bộ cài đặt chi tiết cùng vị trí Nhà & Cơ quan sang Watch.
    public func sendSettingsToWatch(
        _ settings: SyncedAppSettingsPayload,
        home: VietnamPlace?,
        work: VietnamPlace?
    ) {
        guard WCSession.isSupported() else { return }
        var payload: [String: Any] = [:]
        if let settingsData = try? JSONEncoder().encode(settings) {
            payload["settings_json"] = settingsData
        }
        if let home, let homeData = try? JSONEncoder().encode(home) {
            payload["home_json"] = homeData
        }
        if let work, let workData = try? JSONEncoder().encode(work) {
            payload["work_json"] = workData
        }
        guard !payload.isEmpty else { return }
        deliverPayload(payload, successText: "Đã đồng bộ Cài đặt & Địa điểm sang Apple Watch")
    }

    private func deliverPayload(_ payload: [String: Any], successText: String) {
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(payload, replyHandler: { [weak self] _ in
                Task { @MainActor in
                    self?.lastSyncMessage = successText
                }
            }, errorHandler: { [weak self] _ in
                try? WCSession.default.updateApplicationContext(payload)
                Task { @MainActor in
                    self?.lastSyncMessage = "Đã xếp hàng đồng bộ khi Watch sáng màn hình"
                }
            })
        } else {
            try? WCSession.default.updateApplicationContext(payload)
            lastSyncMessage = "Đã gửi nền — mở ViệtĐồ trên Watch để nhận ngay"
        }
    }

    /// iPhone -> Apple Watch: Chuyển tệp bản đồ offline kèm mã kiểm tra SHA-256.
    public func transferOfflinePack(fileURL: URL, packId: String, sha256: String) {
        guard WCSession.isSupported() else { return }
        let metadata: [String: Any] = [
            "pack_id": packId,
            "file_name": fileURL.lastPathComponent,
            "sha256": sha256
        ]
        WCSession.default.transferFile(fileURL, metadata: metadata)
        lastSyncMessage = "Đang đẩy gói \(packId) sang Apple Watch qua Wi-Fi..."
    }

    nonisolated public static func sha256Hex(of fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension WatchSyncService: WCSessionDelegate {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            self.isReachable = session.isReachable
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.isReachable = session.isReachable
        }
    }

    #if os(iOS)
    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    nonisolated public func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        handleIncomingPayload(message)
        replyHandler(["status": "ok"])
    }

    nonisolated public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handleIncomingPayload(applicationContext)
    }

    nonisolated public func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let fileName = (file.metadata?["file_name"] as? String) ?? file.fileURL.lastPathComponent
        let expectedHash = file.metadata?["sha256"] as? String

        if let expectedHash, !expectedHash.isEmpty {
            let actualHash = Self.sha256Hex(of: file.fileURL)
            if actualHash != expectedHash {
                Task { @MainActor in
                    self.lastSyncMessage = "Lỗi kiểm tra toàn vẹn SHA-256 cho \(fileName)"
                }
                return
            }
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let packsDir = docs.appendingPathComponent("OfflinePacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: packsDir, withIntermediateDirectories: true)
        let targetURL = packsDir.appendingPathComponent(fileName)

        do {
            if FileManager.default.fileExists(atPath: targetURL.path) {
                try FileManager.default.removeItem(at: targetURL)
            }
            try FileManager.default.moveItem(at: file.fileURL, to: targetURL)
            Task { @MainActor in
                self.lastSyncMessage = "Đã cài gói ngoại tuyến: \(fileName)"
                self.onOfflinePackInstalled?()
            }
        } catch {
            Task { @MainActor in
                self.lastSyncMessage = "Lỗi lưu gói \(fileName): \(error.localizedDescription)"
            }
        }
    }

    nonisolated private func handleIncomingPayload(_ payload: [String: Any]) {
        if let settingsData = payload["settings_json"] as? Data,
           let incomingSettings = try? JSONDecoder().decode(SyncedAppSettingsPayload.self, from: settingsData) {
            let homePlace = (payload["home_json"] as? Data).flatMap { try? JSONDecoder().decode(VietnamPlace.self, from: $0) }
            let workPlace = (payload["work_json"] as? Data).flatMap { try? JSONDecoder().decode(VietnamPlace.self, from: $0) }
            Task { @MainActor in
                AppSettingsStore.shared.applySyncedPayload(incomingSettings)
                if let homePlace { SavedPlacesStore.shared.homePlace = homePlace }
                if let workPlace { SavedPlacesStore.shared.workPlace = workPlace }
                self.lastSyncMessage = "Đã nhận đồng bộ cài đặt mới từ iPhone"
            }
        }

        if let routeData = payload["route_json"] as? Data,
           let route = try? JSONDecoder().decode(ComputedRoute.self, from: routeData) {
            Task { @MainActor in
                self.receivedRoute = route
                self.lastSyncMessage = "Nhận lộ trình dẫn đường từ iPhone: \(route.destination.name)"
            }
            return
        }
        if let data = payload["destination_json"] as? Data,
           let place = try? JSONDecoder().decode(VietnamPlace.self, from: data) {
            Task { @MainActor in
                self.receivedDestination = place
                self.lastSyncMessage = "Nhận điểm đến từ iPhone: \(place.name)"
            }
        }
    }
}
