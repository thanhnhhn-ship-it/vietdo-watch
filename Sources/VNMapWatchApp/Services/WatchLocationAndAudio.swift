import Foundation
import CoreLocation
import WatchKit
import AVFoundation

/// Quản lý GPS & la bàn trên Apple Watch, hỗ trợ chạy nền liên tục khi đang dẫn đường.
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
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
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
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0 else { return }
        let coord = latest.coordinate
        let spd = max(0, latest.speed * 3.6)
        Task { @MainActor in
            self.currentCoordinate = coord
            self.speedKmh = spd
            self.hasGPSFix = true
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let hdg = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            self.headingDegrees = hdg
        }
    }
}

/// Động cơ rung phân biệt hướng rẽ đặc trưng cho người đi xe máy tại Việt Nam (không cần nhìn màn hình).
public final class HapticTurnEngine {
    public static let shared = HapticTurnEngine()
    private init() {}

    public func play(for maneuver: ManeuverKind) {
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
}

/// Giọng đọc chỉ đường tiếng Việt tự nhiên qua loa Apple Watch hoặc AirPods.
public final class VietnameseVoiceGuide {
    public static let shared = VietnameseVoiceGuide()
    private let synthesizer = AVSpeechSynthesizer()
    public var isMuted: Bool = false

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers]
        )
    }

    public func speak(_ text: String) {
        guard !isMuted, !text.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
