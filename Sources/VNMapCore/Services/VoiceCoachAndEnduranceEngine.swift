import Foundation
import CoreLocation

// MARK: - 1. Bộ tổng hợp câu lệnh Giọng nói Tiếng Việt 3 cấp độ (ViệtĐồ v8.1)
public enum VietnameseVoiceCoach {
    /// Trả về câu lệnh dẫn đường phù hợp từng cấp độ (`concise` / `detailed` / `camera300`),
    /// trả về `nil` nếu cấp độ `camera300` chọn giữ yên tĩnh cho ngã rẽ thông thường.
    public static func turnPrompt(
        level: VoiceCoachLevel,
        step: RouteStep,
        nextStep: RouteStep?,
        distanceMeters: Double,
        speedLimitKmh: Int,
        mode: TravelMode,
        includeTurnSignal: Bool,
        isManualRepeat: Bool = false
    ) -> String? {
        let roundedDist = roundedSpokenDistance(distanceMeters)
        let shortAction = conciseAction(for: step.maneuver)
        let street = step.streetName.trimmingCharacters(in: .whitespacesAndNewlines)

        switch level {
        case .concise:
            // Cấp 1: Xe máy ngắn gọn (2–4 từ dứt khoát cho tai nghe mũ bảo hiểm)
            if distanceMeters <= 45 {
                return shortAction
            }
            if includeTurnSignal {
                return "\(roundedDist), xi-nhan, \(shortAction.lowercased())."
            }
            return "\(roundedDist), \(shortAction.lowercased())."

        case .detailed:
            // Cấp 2: Ô tô chi tiết (làn đường + tên phố + ngã rẽ kế tiếp + tốc độ P.127)
            let lane = WatchLaneGuide.evaluate(for: step.maneuver, mode: mode)
            var parts: [String] = []
            if distanceMeters > 45 {
                parts.append("Còn \(roundedDist)")
            }
            if !lane.caption.isEmpty {
                parts.append(lane.caption.replacingOccurrences(of: "•", with: ","))
            }
            if !street.isEmpty {
                parts.append("\(shortAction.lowercased()) vào \(street)")
            } else {
                parts.append(step.instruction)
            }
            if let next = nextStep {
                let nextLabel = next.streetName.isEmpty ? conciseAction(for: next.maneuver).lowercased() : "\(conciseAction(for: next.maneuver).lowercased()) vào \(next.streetName)"
                parts.append("sau đó \(nextLabel)")
            }
            if speedLimitKmh > 0 && (mode == .car || mode == .motorbike) {
                parts.append("giới hạn \(speedLimitKmh) ki lô mét trên giờ")
            }
            return parts.joined(separator: ", ") + "."

        case .camera300:
            // Cấp 3: Yên tĩnh đường quen — chỉ đọc khi người dùng bấm đọc lại hoặc sát điểm đến/ngã rẽ gắt (<45m)
            if isManualRepeat {
                return street.isEmpty ? step.instruction : "\(roundedDist), \(shortAction.lowercased()) vào \(street)."
            }
            if step.maneuver == .arrive {
                return "Sắp tới đích \(street)."
            }
            if distanceMeters <= 45 && (step.maneuver == .sharpLeft || step.maneuver == .sharpRight || step.maneuver == .uTurn) {
                return shortAction
            }
            return nil
        }
    }

    /// Tạo câu cảnh báo chủ động trước 300m cho Camera phạt nguội, Biển cấm P.104/P.110a, Biển tốc độ P.127, Ngập úng & Ùn tắc.
    public static func safetyAlertPrompt(
        kind: String,
        title: String,
        distanceMeters: Double,
        speedLimitKmh: Int?,
        level: VoiceCoachLevel
    ) -> String {
        let distText = roundedSpokenDistance(distanceMeters)
        switch kind {
        case "camera":
            if let lim = speedLimitKmh, lim > 0 {
                return level == .concise
                    ? "Camera \(distText), tốc độ \(lim)."
                    : "Cảnh báo! Phía trước \(distText) có camera phạt nguội, tốc độ tối đa \(lim) ki lô mét trên giờ."
            }
            return level == .concise
                ? "Camera phạt nguội \(distText)."
                : "Cảnh báo! Phía trước \(distText) có camera phạt nguội, chú ý tốc độ và tín hiệu đèn."
        case "no_motorbike":
            return level == .concise
                ? "Cấm xe máy phía trước!"
                : "Cảnh báo khẩn! Phía trước \(distText) có biển P 104 cấm xe máy, vui lòng chuyển hướng."
        case "no_bicycle":
            return level == .concise
                ? "Cấm xe đạp phía trước!"
                : "Chú ý! Phía trước \(distText) cấm xe đạp và xe thô sơ, vui lòng đi đường gom."
        case "speed_sign":
            if let lim = speedLimitKmh, lim > 0 {
                return level == .concise
                    ? "Biển \(lim) sau \(distText)."
                    : "Chú ý! Sau \(distText) có biển giới hạn tốc độ \(lim) ki lô mét trên giờ."
            }
            return "Chú ý biển giới hạn tốc độ phía trước \(distText)."
        case "flood":
            return level == .concise
                ? "Ngập nước \(distText)."
                : "Cảnh báo! Cộng đồng vừa báo điểm ngập úng cách \(distText), giảm tốc độ và tránh vùng nước sâu."
        case "traffic_jam":
            return level == .concise
                ? "Ùn tắc \(distText)."
                : "Thông báo! Phía trước \(distText) đang ùn tắc giao thông, cân nhắc chuyển hướng."
        case "railway":
            return "Chú ý giao nhau với đường sắt sau \(distText)."
        case "school_zone":
            return "Khu vực trường học sau \(distText), giảm tốc độ."
        default:
            return "Chú ý \(title) cách \(distText)."
        }
    }

    public static func overspeedPrompt(currentKmh: Int, limitKmh: Int, level: VoiceCoachLevel) -> String {
        switch level {
        case .concise:
            return "Quá tốc độ \(limitKmh)!"
        case .detailed, .camera300:
            return "Cảnh báo! Bạn đang đi \(currentKmh) ki lô mét trên giờ, vượt giới hạn \(limitKmh). Vui lòng giảm tốc độ."
        }
    }

    public static func conciseAction(for maneuver: ManeuverKind) -> String {
        switch maneuver {
        case .turnLeft: return "Rẽ trái"
        case .slightLeft: return "Chếch trái"
        case .sharpLeft: return "Rẽ ngoặt trái"
        case .turnRight: return "Rẽ phải"
        case .slightRight: return "Chếch phải"
        case .sharpRight: return "Rẽ ngoặt phải"
        case .uTurn: return "Quay đầu"
        case .roundabout: return "Vào vòng xuyến"
        case .arrive: return "Tới đích"
        case .depart, .straight: return "Đi thẳng"
        }
    }

    public static func roundedSpokenDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f cây số", meters / 1000.0)
        }
        let rounded = max(20, Int((meters / 10.0).rounded()) * 10)
        return "\(rounded) mét"
    }
}

// MARK: - 2. Bộ điều phối Chế độ Đi phượt Tiết kiệm pin (Endurance Battery Saver v8.1)
public struct EnduranceGPSProfile: Equatable {
    public let useBestForNavigation: Bool
    public let distanceFilterMeters: CLLocationDistance
    public let roadIntelRefreshSeconds: TimeInterval
    public let pause3DCanvasIdle: Bool
    public let label: String

    public static let normal = EnduranceGPSProfile(
        useBestForNavigation: true,
        distanceFilterMeters: 3.0,
        roadIntelRefreshSeconds: 25.0,
        pause3DCanvasIdle: false,
        label: "Hiệu năng tối đa"
    )
}

public enum EndurancePowerController {
    /// Tự động điều chỉnh tần số GPS thông minh khi bật Chế độ Đi phượt dài ngày:
    /// - Trên đường thẳng xa ngã rẽ (>250m): giảm lọc GPS 25–40m & tắt dựng 3D nền để tiết kiệm ~55% pin.
    /// - Khi áp sát ngã rẽ (<250m): tự động tăng trở lại `BestForNavigation` (4m) để không bao giờ rẽ nhầm!
    public static func evaluate(
        enduranceEnabled: Bool,
        distanceToNextTurnMeters: Double,
        speedKmh: Double,
        batteryPercent: Int
    ) -> EnduranceGPSProfile {
        let effectiveEndurance = enduranceEnabled || (batteryPercent > 0 && batteryPercent <= 18)
        guard effectiveEndurance else { return .normal }

        if distanceToNextTurnMeters <= 250 {
            return EnduranceGPSProfile(
                useBestForNavigation: true,
                distanceFilterMeters: 4.0,
                roadIntelRefreshSeconds: 60.0,
                pause3DCanvasIdle: false,
                label: "Phượt • Tăng nét gần ngã rẽ"
            )
        }
        let filter: CLLocationDistance = speedKmh >= 45 ? 40.0 : 22.0
        return EnduranceGPSProfile(
            useBestForNavigation: false,
            distanceFilterMeters: filter,
            roadIntelRefreshSeconds: 95.0,
            pause3DCanvasIdle: true,
            label: "Phượt • Siêu tiết kiệm pin"
        )
    }

    /// Ước tính số giờ dẫn đường còn lại của Apple Watch theo phần trăm pin & chế độ.
    public static func estimatedRemainingHours(batteryPercent: Int, enduranceEnabled: Bool) -> Double {
        let pct = Double(max(5, min(100, batteryPercent))) / 100.0
        let fullChargeHours = enduranceEnabled ? 11.5 : 5.2
        return (pct * fullChargeHours * 10.0).rounded() / 10.0
    }
}
