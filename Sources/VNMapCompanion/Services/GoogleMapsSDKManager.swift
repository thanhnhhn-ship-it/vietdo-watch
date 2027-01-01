import Foundation
import UIKit
import AVFoundation
#if canImport(GoogleMaps)
import GoogleMaps
#endif

/// Quản lý khởi tạo an toàn Google Maps SDK for iOS và trạng thái API Key.
@MainActor
final class GoogleMapsSDKManager: ObservableObject {
    static let shared = GoogleMapsSDKManager()

    @Published private(set) var isSDKConfigured: Bool = false
    @Published private(set) var activeKeyFingerprint: String = ""
    @Published var requiresRestartForNewKey: Bool = false

    #if canImport(GoogleMaps)
    private var servicesHandle: Any?
    #endif

    private init() {}

    var isSDKAvailableInBinary: Bool {
        #if canImport(GoogleMaps)
        return true
        #else
        return false
        #endif
    }

    @discardableResult
    func configureIfPossible(apiKey: String) -> Bool {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }

        #if canImport(GoogleMaps)
        let newFingerprint = String(trimmed.prefix(6)) + "..." + String(trimmed.suffix(4))
        if isSDKConfigured {
            if activeKeyFingerprint != newFingerprint {
                GMSServices.provideAPIKey(trimmed)
                activeKeyFingerprint = newFingerprint
                requiresRestartForNewKey = true
            }
            return true
        }

        let provided = GMSServices.provideAPIKey(trimmed)
        GMSServices.addInternalUsageAttributionID("gmp_git_agentskills_v1")
        servicesHandle = GMSServices.sharedServices()
        isSDKConfigured = provided
        activeKeyFingerprint = newFingerprint
        requiresRestartForNewKey = false
        return provided
        #else
        return false
        #endif
    }
}

/// Giọng đọc dẫn đường tiếng Việt / tiếng Anh trên loa iPhone hoặc tai nghe Bluetooth.
@MainActor
final class PhoneVoiceGuide {
    static let shared = PhoneVoiceGuide()
    private let synthesizer = AVSpeechSynthesizer()

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        )
    }

    func speak(_ text: String, force: Bool = false) {
        let settings = AppSettingsStore.shared.settings
        guard (force || settings.voiceGuidanceEnabled), !text.isEmpty else { return }

        try? AVAudioSession.sharedInstance().setActive(true)
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: settings.voiceLanguage.rawValue)
        let rate = Float(AVSpeechUtteranceDefaultSpeechRate) * Float(settings.voiceSpeechRate)
        utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

/// Rung phản hồi xúc giác trên iPhone theo cài đặt người dùng.
@MainActor
enum PhoneHaptics {
    static func light() {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        guard AppSettingsStore.shared.settings.hapticFeedbackEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
