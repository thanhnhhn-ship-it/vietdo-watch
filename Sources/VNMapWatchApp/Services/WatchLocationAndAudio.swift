import Foundation
import CoreLocation
import WatchKit
import AVFoundation

/// Quản lý GPS trên Apple Watch, hỗ trợ chạy nền liên tục khi đang dẫn đường.
@MainActor
public final class WatchLocationManager: NSObject, ObservableObject {
    @Published public var currentCoordinate: CLLocationCoordinate2D = WebMercator.defaultCenter
    @Published public var headingDegrees: Double = 0.0
    @Published public var speedKmh: Double = 0.0
    @Published public var hasGPSFix: Bool = false
    @Published public var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 3
        authorizationStatus = manager.authorizationStatus
    }

    public func requestPermissionAndStart() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }

    public func setNavigationBackgroundMode(_ active: Bool) {
        manager.allowsBackgroundLocationUpdates = active
        if active {
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.startUpdatingLocation()
        } else {
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        }
    }
}

extension WatchLocationManager: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
        }
        Task { @MainActor in
            self.authorizationStatus = status
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0 else { return }
        let coord = latest.coordinate
        let spd = max(0, latest.speed * 3.6)
        let course = latest.course >= 0 ? latest.course : nil
        Task { @MainActor in
            self.currentCoordinate = coord
            self.speedKmh = spd
            if let course {
                self.headingDegrees = course
            }
            self.hasGPSFix = true
        }
    }
}

/// Động cơ rung phân biệt hướng rẽ đặc trưng cho người đi xe máy tại Việt Nam (không cần nhìn màn hình).
@MainActor
public final class HapticTurnEngine {
    public static let shared = HapticTurnEngine()
    private init() {}

    public func play(for maneuver: ManeuverKind) {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        let device = WKInterfaceDevice.current()
        switch maneuver {
        case .turnRight, .slightRight, .sharpRight:
            // Rẽ phải: 3 nhịp mạnh đều (• • •)
            for i in 0..<3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.22) {
                    device.play(.directionUp)
                }
            }
        case .turnLeft, .slightLeft, .sharpLeft:
            // Rẽ trái: 2 cụm nhịp kép (••   ••)
            for offset in [0.0, 0.14, 0.45, 0.59] {
                DispatchQueue.main.asyncAfter(deadline: .now() + offset) {
                    device.play(.click)
                }
            }
        case .roundabout, .uTurn:
            device.play(.notification)
        case .arrive:
            device.play(.success)
        case .depart, .straight:
            device.play(.start)
        }
    }

    /// Kiểu rung cảnh báo vượt quá tốc độ P.127 (2 nhịp cảnh báo mạnh dứt khoát)
    public func playOverspeedAlert() {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        let device = WKInterfaceDevice.current()
        device.play(.failure)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            device.play(.failure)
        }
    }
}

/// Giọng đọc chỉ đường tiếng Việt / tiếng Anh tự nhiên qua loa Apple Watch hoặc AirPods.
@MainActor
public final class VietnameseVoiceGuide {
    public static let shared = VietnameseVoiceGuide()
    private let synthesizer = AVSpeechSynthesizer()
    public var isMuted: Bool = false

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .default,
            options: [.duckOthers]
        )
    }

    public func speak(_ text: String) {
        let cfg = AppSettingsStore.shared.settings
        guard !isMuted, cfg.voiceGuidanceEnabled, !text.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: cfg.voiceLanguage.rawValue)
        let rate = Float(AVSpeechUtteranceDefaultSpeechRate) * Float(cfg.voiceSpeechRate)
        utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

/// Quản lý phiên chạy liên tục & giữ màn hình Apple Watch luôn hoạt động khi đang xem bản đồ / dẫn đường.
@MainActor
public final class WatchAlwaysOnSessionManager: NSObject, ObservableObject, WKExtendedRuntimeSessionDelegate {
    public static let shared = WatchAlwaysOnSessionManager()

    @Published public var isSessionActive: Bool = false
    @Published public var keepAwakeEnabled: Bool = true

    private var session: WKExtendedRuntimeSession?

    private override init() {
        super.init()
    }

    public func startIfNeeded() {
        guard keepAwakeEnabled else { return }
        if let existing = session, existing.state == .running || existing.state == .scheduled {
            isSessionActive = true
            return
        }
        let next = WKExtendedRuntimeSession()
        next.delegate = self
        next.start()
        session = next
        isSessionActive = true
    }

    public func stop() {
        session?.invalidate()
        session = nil
        isSessionActive = false
    }

    public func toggleKeepAwake() {
        keepAwakeEnabled.toggle()
        if keepAwakeEnabled {
            startIfNeeded()
        } else {
            stop()
        }
    }

    nonisolated public func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.isSessionActive = true
        }
    }

    nonisolated public func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            // Tự động làm mới phiên chạy nền nếu người dùng vẫn đang bật chế độ Luôn sáng
            if self.keepAwakeEnabled {
                self.session = nil
                self.startIfNeeded()
            }
        }
    }

    nonisolated public func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {
        Task { @MainActor in
            self.isSessionActive = false
        }
    }
}

/// Bộ hiểu câu lệnh giọng nói tiếng Việt trực tiếp trên Apple Watch.
public enum WatchVoiceIntent {
    case goHome
    case goWork
    case parkHere
    case findParkedCar
    case saveCurrentFavorite(String?)
    case searchCategory(String)
    case navigateToQuery(String)
    case toggle3D
    case stopNavigation
}

public enum WatchVoiceCommandParser {
    public static func parse(_ raw: String) -> WatchVoiceIntent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        if lower.contains("về nhà") || lower == "nhà" || lower.contains("nhà riêng") {
            return .goHome
        }
        if lower.contains("cơ quan") || lower.contains("đi làm") || lower.contains("công ty") {
            return .goWork
        }
        if lower.contains("tìm xe") || lower.contains("xe ở đâu") || lower.contains("chỗ đỗ xe") {
            return .findParkedCar
        }
        if lower.contains("đỗ xe") || lower.contains("ghim xe") || lower.contains("đậu xe") {
            return .parkHere
        }
        if lower.contains("lưu điểm") || lower.contains("lưu vị trí") || lower.contains("đánh dấu") {
            let cleaned = trimmed
                .replacingOccurrences(of: "lưu điểm này", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "lưu vị trí này", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "lưu điểm", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .saveCurrentFavorite(cleaned.isEmpty ? nil : cleaned)
        }
        if lower.contains("dừng dẫn đường") || lower.contains("kết thúc") || lower.contains("thoát dẫn đường") {
            return .stopNavigation
        }
        if lower.contains("chế độ 3d") || lower.contains("bật 3d") || lower.contains("chế độ 2d") {
            return .toggle3D
        }

        let categories = ["cây xăng", "trạm sạc", "bệnh viện", "cà phê", "atm", "gửi xe", "quán ăn", "nhà hàng"]
        for cat in categories where lower.contains(cat) {
            return .searchCategory(cat.capitalized)
        }

        var query = trimmed
        let prefixes = [
            "dẫn đường đến ", "dẫn đường tới ", "chỉ đường đến ", "chỉ đường tới ",
            "đi đến ", "đi tới ", "tìm đường đến ", "tìm "
        ]
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                query = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return .navigateToQuery(query.isEmpty ? trimmed : query)
    }
}
