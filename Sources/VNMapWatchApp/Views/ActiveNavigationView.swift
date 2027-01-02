import SwiftUI
import CoreLocation
import WatchKit

/// Buồng lái Dẫn đường WatchOS Ultra Pro v8.0 — Hội tụ tinh hoa Apple Maps, WorkOutDoors, Garmin ClimbPro, Beeline Moto II & VietMap Live:
/// - Trang 0 (Mặc định): Ultra Glance HUD 0.4s (Mũi tên đổi màu 3 cấp, Nhắc bật xi-nhan, Sơ đồ 3 làn đường, Độ cao/Độ dốc ClimbPro, Cảnh báo P.104/P.110a/Camera AI/Ngập/Mưa, Giờ đến, Chế độ Nắng Gắt).
/// - Trang 1: Bản đồ 3D trực tiếp + Tự zoom theo tốc độ + Xoay Digital Crown thủ công + Vệt Backtrack + Ghim QCVN 41 + Khóa mưa.
/// - Trang 2: La bàn dẫn đường kiểu Beeline Moto II tối giản + Máy tính hành trình Garmin (Tốc độ TB/Max, Quãng đường, Độ dốc/Calo/Bước chân, Giờ đến) + Nút Backtrack quay lại đường cũ ngoại tuyến.
/// - Trang 3: Bảng điều khiển cỡ găng tay + Báo cáo cộng đồng 1 chạm từ cổ tay (Camera/Ngập/Ùn tắc) + Pit-Stop Xe máy/Ô tô + Đổi 4 phương tiện + Danh sách ngã rẽ + KẾT THÚC.
@MainActor
struct ActiveNavigationView: View {
    @State private var currentRoute: ComputedRoute
    @ObservedObject var tileProvider: VietnamTileProvider
    @ObservedObject var locationManager: WatchLocationManager
    @ObservedObject private var roadIntelService = WatchRoadIntelService.shared
    @StateObject private var breadcrumbRecorder = WatchBreadcrumbRecorder()
    @StateObject private var tripComputer = WatchTripComputer()
    let theme: MapTheme
    var isLowBatteryMode: Bool = false
    let onStop: () -> Void

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var selectedPage: Int = 0
    @State private var currentStepIndex: Int = 0
    @State private var zoomLevel: Double = 16.4
    @State private var crownZoomOverrideUntil: Date = .distantPast
    @State private var mapCenter: CLLocationCoordinate2D
    @State private var isMuted: Bool = false
    @State private var isRerouting: Bool = false
    @State private var rainGuardEnabled: Bool = false
    @State private var sunlightHighContrast: Bool = false
    @State private var autoSpeedZoomEnabled: Bool = true
    @State private var voiceCoachLevel: VoiceCoachLevel = AppSettingsStore.shared.settings.voiceCoachLevel
    @State private var enduranceMode: Bool = AppSettingsStore.shared.settings.enduranceBatteryMode
    @State private var lastRoadIntelRefresh: Date = .distantPast
    @State private var last300mStep: Int = -1
    @State private var last120mStep: Int = -1
    @State private var last35mStep: Int = -1
    @State private var lastRerouteTime: Date = .distantPast
    @State private var lastCameraSpokenId: String = ""
    @State private var lastOverspeedSpokenTime: Date = .distantPast
    @State private var actionFeedback: String?

    init(
        route: ComputedRoute,
        tileProvider: VietnamTileProvider,
        locationManager: WatchLocationManager,
        theme: MapTheme,
        isLowBatteryMode: Bool = false,
        onStop: @escaping () -> Void
    ) {
        self._currentRoute = State(initialValue: route)
        self.tileProvider = tileProvider
        self.locationManager = locationManager
        self.theme = theme
        self.isLowBatteryMode = isLowBatteryMode
        self.onStop = onStop
        self._mapCenter = State(initialValue: locationManager.currentCoordinate)
    }

    private var activeSpeedLimit: Int {
        let limit = roadIntelService.effectiveSpeedLimit(for: currentRoute.mode)
        return limit > 0 ? limit : (currentRoute.mode == .car || currentRoute.mode == .motorbike ? 50 : 0)
    }

    private var isOverspeed: Bool {
        (currentRoute.mode == .car || currentRoute.mode == .motorbike) &&
        activeSpeedLimit > 0 &&
        Int(locationManager.speedKmh.rounded()) > activeSpeedLimit + 3
    }

    private var isVehicleForbidden: Bool {
        (currentRoute.mode == .motorbike || currentRoute.mode == .bicycle) && roadIntelService.isMotorbikeForbiddenHere
    }

    private var maneuverUrgencyColor: Color {
        if distanceToNextTurnMeters < 80 {
            return sunlightHighContrast ? Color(red: 0.82, green: 0.08, blue: 0.08) : Color(red: 0.98, green: 0.25, blue: 0.25)
        } else if distanceToNextTurnMeters <= 250 {
            return sunlightHighContrast ? Color(red: 0.78, green: 0.48, blue: 0.0) : Color(red: 0.99, green: 0.85, blue: 0.22)
        } else {
            return sunlightHighContrast ? Color(red: 0.05, green: 0.52, blue: 0.24) : Color(red: 0.22, green: 0.88, blue: 0.52)
        }
    }

    private var shouldShowTurnSignalCue: Bool {
        guard (currentRoute.mode == .motorbike || currentRoute.mode == .car), distanceToNextTurnMeters <= 140 else { return false }
        switch activeStep.maneuver {
        case .turnLeft, .slightLeft, .sharpLeft, .turnRight, .slightRight, .sharpRight, .uTurn:
            return true
        default:
            return false
        }
    }

    private var laneGuide: WatchLaneGuide {
        WatchLaneGuide.evaluate(for: activeStep.maneuver, mode: currentRoute.mode)
    }

    private var activeStep: RouteStep {
        guard !currentRoute.steps.isEmpty else {
            return RouteStep(
                instruction: "Đi tới \(currentRoute.destination.name)",
                streetName: currentRoute.destination.name,
                distanceMeters: currentRoute.totalDistanceMeters,
                durationSeconds: currentRoute.totalDurationSeconds,
                maneuver: .straight,
                latitude: currentRoute.destination.latitude,
                longitude: currentRoute.destination.longitude
            )
        }
        return currentRoute.steps[min(currentStepIndex, currentRoute.steps.count - 1)]
    }

    private var nextStepPreview: RouteStep? {
        let nextIdx = currentStepIndex + 1
        guard currentRoute.steps.indices.contains(nextIdx) else { return nil }
        return currentRoute.steps[nextIdx]
    }

    private var targetTurnCoordinate: CLLocationCoordinate2D {
        let nextIdx = min(currentStepIndex + 1, max(0, currentRoute.steps.count - 1))
        return currentRoute.steps.indices.contains(nextIdx)
            ? currentRoute.steps[nextIdx].coordinate
            : currentRoute.destination.coordinate
    }

    private var distanceToNextTurnMeters: Double {
        WebMercator.distanceMeters(from: locationManager.currentCoordinate, to: targetTurnCoordinate)
    }

    private var remainingTotalMeters: Double {
        let restSteps = currentRoute.steps.dropFirst(min(currentStepIndex + 1, currentRoute.steps.count))
        let tailMeters = restSteps.reduce(0.0) { $0 + $1.distanceMeters }
        return max(distanceToNextTurnMeters, distanceToNextTurnMeters + tailMeters)
    }

    private var remainingDurationSeconds: Double {
        let restSteps = currentRoute.steps.dropFirst(min(currentStepIndex + 1, currentRoute.steps.count))
        let tailSecs = restSteps.reduce(0.0) { $0 + $1.durationSeconds }
        return max(30, tailSecs + activeStep.durationSeconds * min(1.0, distanceToNextTurnMeters / max(30, activeStep.distanceMeters)))
    }

    private var turnProximityProgress: Double {
        let clamped = min(max(distanceToNextTurnMeters, 0), 300)
        return 1.0 - (clamped / 300.0)
    }

    private var needsRestBreak: Bool {
        tripComputer.elapsedSeconds >= 90 * 60
    }

    var body: some View {
        Group {
            if isLuminanceReduced || isLowBatteryMode {
                alwaysOnOLEDView
            } else {
                TabView(selection: $selectedPage) {
                    // Trang 0 (Mặc định): Ultra Glance HUD 0.4s — Làn đường, Xi-nhan, Độ dốc, Cảnh báo thông minh
                    ultraGlanceHUDPage
                        .tag(0)

                    // Trang 1: Bản đồ 3D + Digital Crown Zoom + Vệt Backtrack + Biển báo QCVN 41
                    live3DMapPage
                        .tag(1)

                    // Trang 2: La bàn Beeline Moto II + Máy tính hành trình Garmin + Backtrack ngoại tuyến
                    beelineCompassAndTelemetryPage
                        .tag(2)

                    // Trang 3: Điều khiển cỡ găng tay + Báo cáo cộng đồng từ cổ tay + Pit-Stop + Thoát
                    gloveCommandDeckPage
                        .tag(3)
                }
                .tabViewStyle(.page)
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            tripComputer.startNewTrip()
            breadcrumbRecorder.reset()
            breadcrumbRecorder.record(locationManager.currentCoordinate)
            let initialProfile = EndurancePowerController.evaluate(
                enduranceEnabled: enduranceMode,
                distanceToNextTurnMeters: distanceToNextTurnMeters,
                speedKmh: locationManager.speedKmh,
                batteryPercent: locationManager.batteryPercent
            )
            locationManager.applyEnduranceProfile(initialProfile)
            locationManager.setNavigationBackgroundMode(true)
            WatchAlwaysOnSessionManager.shared.startIfNeeded()
            VietnameseVoiceGuide.shared.configureHelmetAudioSession()
            lastRoadIntelRefresh = Date()
            roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate)
            announceCurrentStep(manual: true)
        }
        .onDisappear {
            locationManager.setNavigationBackgroundMode(false)
            VietnameseVoiceGuide.shared.stop()
        }
        .onChange(of: locationManager.currentCoordinate.latitude) { _, _ in
            handleLocationTick()
            let profile = EndurancePowerController.evaluate(
                enduranceEnabled: enduranceMode,
                distanceToNextTurnMeters: distanceToNextTurnMeters,
                speedKmh: locationManager.speedKmh,
                batteryPercent: locationManager.batteryPercent
            )
            locationManager.applyEnduranceProfile(profile)
            if Date().timeIntervalSince(lastRoadIntelRefresh) >= profile.roadIntelRefreshSeconds {
                lastRoadIntelRefresh = Date()
                roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate)
            }
        }
    }

    // MARK: - Always-On OLED & Tiết kiệm pin (<15% / Chế độ Phượt): nhìn lướt 0.4s
    private var alwaysOnOLEDView: some View {
        let estHours = EndurancePowerController.estimatedRemainingHours(
            batteryPercent: locationManager.batteryPercent,
            enduranceEnabled: enduranceMode || isLowBatteryMode
        )
        return TimelineView(.periodic(from: .now, by: enduranceMode ? 3.0 : 1.0)) { _ in
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill((isLowBatteryMode || enduranceMode) ? Color.orange : Color.green).frame(width: 6, height: 6)
                    Text((isLowBatteryMode || enduranceMode)
                        ? String(format: "🔋 PHƯỢT %d%% (~%.1fh) • %@", locationManager.batteryPercent, estHours, voiceCoachLevel.shortBadge.uppercased())
                        : "VIỆTĐỒ ULTRA v8.1 • \(voiceCoachLevel.shortBadge.uppercased())")
                        .font(.system(size: 8.2, weight: .heavy))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))
                        .lineLimit(1)
                }

                Image(systemName: activeStep.maneuver.symbolName)
                    .font(.system(size: 56, weight: .heavy))
                    .foregroundColor(maneuverUrgencyColor)

                Text(formatShortDistance(distanceToNextTurnMeters))
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundColor(maneuverUrgencyColor)

                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule()
                            .fill(maneuverUrgencyColor)
                            .frame(width: max(8, g.size.width * turnProximityProgress))
                    }
                }
                .frame(height: 6)
                .padding(.horizontal, 10)

                Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                    .font(.system(size: 13.5, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                HStack(spacing: 5) {
                    Text(isVehicleForbidden ? "⛔ CẤM" : (activeSpeedLimit > 0 ? "P.127: \(activeSpeedLimit)" : currentRoute.mode.displayName))
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(isVehicleForbidden || isOverspeed ? .red : Color(red: 0.96, green: 0.77, blue: 0.19))
                    Text("•").foregroundColor(.gray)
                    Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                        .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                        .foregroundColor(isOverspeed ? .red : .cyan)
                    Text("•").foregroundColor(.gray)
                    Text(WatchTripComputer.arrivalClockString(remainingSeconds: remainingDurationSeconds))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    // MARK: - Trang 0: Ultra Glance HUD 0.4s (Sơ đồ 3 làn đường • Độ dốc ClimbPro • Giờ đến • Chế độ Nắng gắt)
    private var ultraGlanceHUDPage: some View {
        let bgColor = sunlightHighContrast ? Color(red: 0.98, green: 0.97, blue: 0.92) : Color.black
        let primaryText = sunlightHighContrast ? Color.black : Color.white
        let secondaryText = sunlightHighContrast ? Color(red: 0.22, green: 0.22, blue: 0.24) : Color.white.opacity(0.84)
        let cardBg = sunlightHighContrast ? Color.black.opacity(0.08) : Color.white.opacity(0.11)

        return ZStack {
            bgColor.ignoresSafeArea()

            VStack(spacing: 4) {
                // 1. DẢI CẢNH BÁO THÔNG MINH (P.104 / P.110a / Camera AI / Ngập / Mưa / Độ dốc ClimbPro)
                smartAlertOrClimbRibbon

                // 2. KHỐI MŨI TÊN KHỔNG LỒ + KHOẢNG CÁCH + SƠ ĐỒ 3 LÀN ĐƯỜNG TRỰC QUAN (Double Tap = Đọc lại)
                Button {
                    WKInterfaceDevice.current().play(.click)
                    announceCurrentStep()
                } label: {
                    HStack(spacing: 7) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(maneuverUrgencyColor.opacity(sunlightHighContrast ? 0.16 : 0.22))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(maneuverUrgencyColor, lineWidth: 2))
                            Image(systemName: activeStep.maneuver.symbolName)
                                .font(.system(size: 36, weight: .black))
                                .foregroundColor(maneuverUrgencyColor)
                        }
                        .frame(width: 54, height: 54)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(formatShortDistance(distanceToNextTurnMeters))
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .foregroundColor(maneuverUrgencyColor)
                                .minimumScaleFactor(0.75)
                                .lineLimit(1)

                            if shouldShowTurnSignalCue {
                                HStack(spacing: 3) {
                                    Image(systemName: "lightbulb.max.fill").font(.system(size: 8.5, weight: .black))
                                    Text("BẬT XI-NHAN").font(.system(size: 9, weight: .black))
                                }
                                .foregroundColor(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color(red: 0.99, green: 0.85, blue: 0.22))
                                .clipShape(Capsule())
                            } else {
                                // Sơ đồ 3 làn đường trực quan kiểu Apple Maps / VietMap Live
                                HStack(spacing: 4) {
                                    laneChevron(symbol: "arrow.up.left", active: laneGuide.leftActive)
                                    laneChevron(symbol: "arrow.up", active: laneGuide.centerActive)
                                    laneChevron(symbol: "arrow.up.right", active: laneGuide.rightActive)
                                    Text(laneGuide.caption)
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundColor(secondaryText)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .modifier(WatchDoubleTapModifier())

                // 3. THANH TIẾN ĐỘ ÁP SÁT NGÃ RẼ 6PT
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(cardBg)
                        Capsule()
                            .fill(maneuverUrgencyColor)
                            .frame(width: max(10, g.size.width * turnProximityProgress))
                    }
                }
                .frame(height: 5.5)

                // 4. TÊN ĐƯỜNG RẼ IN ĐẬM + NGÃ RẼ KẾ TIẾP
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundColor(primaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let next = nextStepPreview {
                        HStack(spacing: 4) {
                            Text("Tiếp:")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundColor(sunlightHighContrast ? Color(red: 0.72, green: 0.1, blue: 0.1) : Color(red: 0.99, green: 0.85, blue: 0.22))
                            Image(systemName: next.maneuver.symbolName)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(primaryText)
                            Text(next.streetName.isEmpty ? next.instruction : next.streetName)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(secondaryText)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(cardBg)
                .cornerRadius(9)

                Spacer(minLength: 0)

                // 5. THANH CHÂN TRANG TỐC ĐỘ P.127 + GIỜ ĐẾN (ETA) + NÚT NẮNG GẮT & BẢN ĐỒ 3D
                HStack(spacing: 4) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 24, height: 24)
                        Circle().stroke(Color.red, lineWidth: 2.8).frame(width: 24, height: 24)
                        Text(isVehicleForbidden ? "CẤM" : (activeSpeedLimit > 0 ? "\(activeSpeedLimit)" : currentRoute.mode == .bicycle ? "ĐẠP" : "BỘ"))
                            .font(.system(size: isVehicleForbidden || activeSpeedLimit == 0 ? 6.5 : (activeSpeedLimit >= 100 ? 7.5 : 9.5), weight: .black))
                            .foregroundColor(isVehicleForbidden ? .red : .black)
                    }

                    VStack(alignment: .leading, spacing: -1) {
                        Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                            .font(.system(size: 11.5, weight: .black, design: .rounded))
                            .foregroundColor(isOverspeed ? .red : primaryText)
                        Text("Đến \(WatchTripComputer.arrivalClockString(remainingSeconds: remainingDurationSeconds)) • \(formatShortDistance(remainingTotalMeters))")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(secondaryText)
                    }

                    Spacer(minLength: 0)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        sunlightHighContrast.toggle()
                    } label: {
                        Image(systemName: sunlightHighContrast ? "sun.max.fill" : "moon.stars.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(sunlightHighContrast ? .black : Color(red: 0.99, green: 0.85, blue: 0.22))
                            .frame(width: 27, height: 27)
                            .background(sunlightHighContrast ? Color(red: 0.99, green: 0.85, blue: 0.22) : Color.white.opacity(0.14))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        selectedPage = 1
                    } label: {
                        Image(systemName: "map.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 27, height: 27)
                            .background(Color(red: 0.74, green: 0.11, blue: 0.11))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(isOverspeed ? Color.red.opacity(0.28) : cardBg)
                .overlay(Capsule().stroke(isOverspeed ? Color.red : Color.clear, lineWidth: 1.2))
                .clipShape(Capsule())
            }
            .padding(.horizontal, 5)
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    private func laneChevron(symbol: String, active: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9.5, weight: .black))
            .foregroundColor(active ? maneuverUrgencyColor : Color.gray.opacity(0.45))
    }

    @ViewBuilder
    private var smartAlertOrClimbRibbon: some View {
        if isVehicleForbidden {
            HStack(spacing: 4) {
                Image(systemName: "nosign").font(.system(size: 10, weight: .black))
                Text(currentRoute.mode == .bicycle ? "P.110a CẤM XE ĐẠP • ĐI ĐƯỜNG GOM!" : "P.104 CẤM XE MÁY • CHUYỂN HƯỚNG!")
                    .font(.system(size: 8.8, weight: .black))
                    .lineLimit(1)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3.5)
            .padding(.horizontal, 6)
            .background(Color.red)
            .clipShape(Capsule())
        } else if let alertHit = roadIntelService.priorityMotoAlert(from: locationManager.currentCoordinate, maxMeters: 450) {
            let isHigh = ["camera", "no_motorbike", "no_bicycle", "flood", "traffic_jam"].contains(alertHit.alert.kind)
            HStack(spacing: 4) {
                Text(alertHit.alert.signCode)
                    .font(.system(size: 8.5, weight: .black))
                    .foregroundColor(.black)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color(red: 0.99, green: 0.85, blue: 0.22))
                    .cornerRadius(4)
                Text("\(Int(alertHit.distance))m • \(alertHit.alert.title)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isHigh ? Color(red: 0.72, green: 0.08, blue: 0.08) : Color(red: 0.12, green: 0.28, blue: 0.56))
            .clipShape(Capsule())
        } else if let w = roadIntelService.weather, w.isRainingOrWet {
            Button {
                WKInterfaceDevice.current().play(.click)
                rainGuardEnabled.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cloud.rain.fill").font(.system(size: 9.5, weight: .bold))
                    Text("\(w.label) • \(rainGuardEnabled ? "Đã khóa mưa" : "Chạm khóa mưa")")
                        .font(.system(size: 9, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .background(Color(red: 0.05, green: 0.42, blue: 0.58))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        } else if abs(tripComputer.gradePercent) >= 3.0 {
            // Cảnh báo độ dốc ClimbPro mini cho xe máy/xe đạp leo đèo
            HStack(spacing: 4) {
                Image(systemName: tripComputer.gradePercent > 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 9.5, weight: .black))
                Text(String(format: "⛰️ %+.0fm • Độ dốc %.0f%%", tripComputer.elevationMeters, tripComputer.gradePercent))
                    .font(.system(size: 9, weight: .heavy))
                    .lineLimit(1)
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(Color(red: 0.99, green: 0.85, blue: 0.22))
            .clipShape(Capsule())
        } else if needsRestBreak {
            HStack(spacing: 4) {
                Image(systemName: "cup.and.saucer.fill").font(.system(size: 9.5, weight: .bold))
                Text("Đã lái >90p • Nghỉ 5 phút cho an toàn")
                    .font(.system(size: 8.5, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(Color.orange)
            .clipShape(Capsule())
        }
    }

    // MARK: - Trang 1: Bản đồ 3D trực tiếp + Digital Crown Smart Zoom + Vệt Backtrack + Ghim QCVN 41
    private var live3DMapPage: some View {
        ZStack {
            WatchMapCanvasView(
                tileProvider: tileProvider,
                center: $mapCenter,
                zoomLevel: $zoomLevel,
                theme: theme,
                userLocation: locationManager.currentCoordinate,
                userHeading: locationManager.headingDegrees,
                routePolyline: currentRoute.polyline,
                breadcrumbTrail: breadcrumbRecorder.points,
                roadAlerts: roadIntelService.roadAlerts,
                destination: currentRoute.destination,
                interactive: !rainGuardEnabled,
                is3DMode: true
            )
            .focusable(true)
            .digitalCrownRotation(
                $zoomLevel,
                from: 12.5,
                through: 18.0,
                by: 0.35,
                sensitivity: .medium,
                isContinuous: false,
                isHapticFeedbackEnabled: true
            )
            .onChange(of: zoomLevel) { _, _ in
                crownZoomOverrideUntil = Date().addingTimeInterval(8.0)
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            selectedPage = 0
                        } label: {
                            Image(systemName: activeStep.maneuver.symbolName)
                                .font(.system(size: 24, weight: .heavy))
                                .foregroundColor(maneuverUrgencyColor)
                                .frame(width: 34, height: 34)
                                .background(Color.black.opacity(0.32))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 0) {
                            Text(formatShortDistance(distanceToNextTurnMeters))
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                            Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.95))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)

                        Image(systemName: rainGuardEnabled ? "lock.fill" : "xmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.black.opacity(0.42))
                            .clipShape(Circle())
                            .onTapGesture {
                                if !rainGuardEnabled {
                                    WKInterfaceDevice.current().play(.failure)
                                    stopAndExit()
                                } else {
                                    WKInterfaceDevice.current().play(.retry)
                                }
                            }
                            .onLongPressGesture(minimumDuration: 0.9) {
                                WKInterfaceDevice.current().play(.failure)
                                stopAndExit()
                            }
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule()
                                .fill(maneuverUrgencyColor)
                                .frame(width: max(8, g.size.width * turnProximityProgress))
                        }
                    }
                    .frame(height: 3.5)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.52, green: 0.08, blue: 0.08), Color(red: 0.76, green: 0.12, blue: 0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(maneuverUrgencyColor.opacity(0.85), lineWidth: 1.2))
                .cornerRadius(13)
                .padding(.horizontal, 4)
                .padding(.top, 2)

                Spacer()

                HStack(spacing: 4) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 22, height: 22)
                        Circle().stroke(Color.red, lineWidth: 2.5).frame(width: 22, height: 22)
                        Text(activeSpeedLimit > 0 ? "\(activeSpeedLimit)" : "VN")
                            .font(.system(size: activeSpeedLimit >= 100 ? 7.5 : 9, weight: .heavy))
                            .foregroundColor(.black)
                    }

                    Text("\(Int(locationManager.speedKmh.rounded()))")
                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                        .foregroundColor(isOverspeed ? .red : .white)

                    Text("• \(WatchTripComputer.arrivalClockString(remainingSeconds: remainingDurationSeconds))")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))

                    Spacer()

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        rainGuardEnabled.toggle()
                    } label: {
                        Image(systemName: rainGuardEnabled ? "drop.fill" : "drop")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(rainGuardEnabled ? .cyan : .white.opacity(0.8))
                            .frame(width: 26, height: 26)
                            .background(Color.black.opacity(0.72))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        isMuted.toggle()
                        VietnameseVoiceGuide.shared.isMuted = isMuted
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.black.opacity(0.72))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.88))
                .overlay(Capsule().stroke(Color(red: 0.96, green: 0.77, blue: 0.19).opacity(0.45), lineWidth: 0.8))
                .clipShape(Capsule())
                .padding(.horizontal, 5)
                .padding(.bottom, 5)
            }
            .zIndex(100)
        }
    }

    // MARK: - Trang 2: La bàn Beeline Moto II tối giản + Máy tính hành trình Garmin + Backtrack ngoại tuyến
    private var beelineCompassAndTelemetryPage: some View {
        let targetBearing = WatchBearingMath.bearingDegrees(from: locationManager.currentCoordinate, to: targetTurnCoordinate)
        let arrowAngle = WatchBearingMath.relativeArrowDegrees(targetBearing: targetBearing, currentHeading: locationManager.headingDegrees)

        return ScrollView {
            VStack(spacing: 7) {
                Text("LA BÀN BEELINE • HÀNH TRÌNH")
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))

                // Vòng la bàn Beeline Moto II tối giản — nhìn 0.3s biết ngay hướng tới đích
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 5)
                        .frame(width: 96, height: 96)
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0.08, turnProximityProgress)))
                        .stroke(maneuverUrgencyColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 96, height: 96)

                    Image(systemName: "location.north.fill")
                        .font(.system(size: 38, weight: .black))
                        .foregroundColor(maneuverUrgencyColor)
                        .rotationEffect(.degrees(arrowAngle))
                        .animation(.easeOut(duration: 0.25), value: arrowAngle)

                    VStack {
                        Spacer()
                        Text(formatShortDistance(distanceToNextTurnMeters))
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.black.opacity(0.85))
                            .clipShape(Capsule())
                    }
                    .frame(height: 100)
                }

                // Lưới 4 ô thông số hành trình chuẩn Garmin Epix Pro
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    telemetryTile(
                        title: "TB / MAX",
                        value: "\(Int(tripComputer.averageSpeedKmh.rounded()))/\(Int(tripComputer.maxSpeedKmh.rounded()))",
                        unit: "km/h",
                        color: .cyan
                    )
                    telemetryTile(
                        title: "ĐÃ ĐI",
                        value: formatShortDistance(tripComputer.distanceMeters),
                        unit: "Đến \(WatchTripComputer.arrivalClockString(remainingSeconds: remainingDurationSeconds))",
                        color: .green
                    )
                    telemetryTile(
                        title: currentRoute.mode == .walking ? "BƯỚC CHÂN" : "ĐỘ CAO / DỐC",
                        value: currentRoute.mode == .walking
                            ? "\(tripComputer.estimatedSteps)"
                            : String(format: "+%.0fm", tripComputer.elevationMeters),
                        unit: currentRoute.mode == .walking
                            ? "\(tripComputer.estimatedCalories(for: .walking)) kcal"
                            : String(format: "Dốc %.0f%%", tripComputer.gradePercent),
                        color: Color(red: 0.99, green: 0.85, blue: 0.22)
                    )
                    telemetryTile(
                        title: currentRoute.mode == .bicycle ? "CALO ĐẠP" : "VẾT GPS",
                        value: currentRoute.mode == .bicycle
                            ? "\(tripComputer.estimatedCalories(for: .bicycle))"
                            : "\(breadcrumbRecorder.points.count)",
                        unit: currentRoute.mode == .bicycle ? "kcal" : "điểm Backtrack",
                        color: .orange
                    )
                }

                // Nút Backtrack 1 chạm quay lại chính xác đường cũ (100% ngoại tuyến)
                Button {
                    if let backRoute = breadcrumbRecorder.buildBacktrackRoute(mode: currentRoute.mode) {
                        WKInterfaceDevice.current().play(.success)
                        currentRoute = backRoute
                        currentStepIndex = 0
                        selectedPage = 1
                        VietnameseVoiceGuide.shared.speak("Bắt đầu chế độ Backtrack quay lại điểm xuất phát.")
                    } else {
                        WKInterfaceDevice.current().play(.retry)
                        actionFeedback = "Cần di chuyển thêm để ghi vết Backtrack"
                    }
                } label: {
                    Label("Quay lại đường cũ (Backtrack)", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 10.5, weight: .heavy))
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.08, green: 0.56, blue: 0.36))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .background(Color.black)
    }

    private func telemetryTile(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 7.5, weight: .heavy))
                .foregroundColor(.gray)
            Text(value)
                .font(.system(size: 13.5, weight: .black, design: .rounded))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(unit)
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.09))
        .cornerRadius(9)
    }

    // MARK: - Trang 3: Điều khiển cỡ găng tay + Báo cáo cộng đồng từ cổ tay + Pit-Stop + Đổi 4 phương tiện
    private var gloveCommandDeckPage: some View {
        List {
            Section("Báo cáo cộng đồng 1 chạm") {
                if let actionFeedback {
                    Text(actionFeedback)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.yellow)
                }
                HStack(spacing: 5) {
                    wristReportButton(title: "Camera", icon: "camera.metering.spot", kind: "camera", tint: .blue)
                    wristReportButton(title: "Ngập", icon: "water.waves", kind: "flood", tint: .cyan)
                    wristReportButton(title: "Ùn tắc", icon: "car.2.fill", kind: "traffic_jam", tint: .red)
                }
            }

            Section("Điều khiển nhanh (Cỡ găng tay)") {
                HStack(spacing: 6) {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        sunlightHighContrast.toggle()
                        selectedPage = 0
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: sunlightHighContrast ? "sun.max.fill" : "moon.fill")
                            Text(sunlightHighContrast ? "Nắng: BẬT" : "Nắng gắt").font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(sunlightHighContrast ? .yellow : .gray)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        rainGuardEnabled.toggle()
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: rainGuardEnabled ? "drop.fill" : "drop")
                            Text(rainGuardEnabled ? "Mưa: KHÓA" : "Khóa mưa").font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(rainGuardEnabled ? .cyan : .gray)
                }

                HStack(spacing: 6) {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        isMuted.toggle()
                        VietnameseVoiceGuide.shared.isMuted = isMuted
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            Text(isMuted ? "Loa: TẮT" : "Loa BH").font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .tint(isMuted ? .gray : .blue)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        announceCurrentStep(manual: true)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.clockwise")
                            Text("Đọc lại").font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                }

                // Chuyển nhanh 3 cấp độ giọng nói tiếng Việt (Ngắn gọn / Chi tiết / Camera 300m)
                Button {
                    WKInterfaceDevice.current().play(.directionUp)
                    voiceCoachLevel = voiceCoachLevel.next
                    AppSettingsStore.shared.settings.voiceCoachLevel = voiceCoachLevel
                    actionFeedback = "Giọng nói: \(voiceCoachLevel.displayName)"
                    VietnameseVoiceGuide.shared.speak("Chế độ giọng nói \(voiceCoachLevel.displayName).")
                } label: {
                    HStack {
                        Image(systemName: "waveform.circle.fill").foregroundColor(.yellow)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Giọng nói 3 cấp").font(.system(size: 10.5, weight: .bold))
                            Text(voiceCoachLevel.displayName)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(.yellow)
                        }
                        Spacer()
                        Text("Đổi").font(.system(size: 9.5, weight: .heavy)).foregroundColor(.cyan)
                    }
                }

                // Chế độ Đi phượt tiết kiệm pin dài ngày (Endurance Battery Saver)
                Toggle(isOn: Binding(
                    get: { enduranceMode },
                    set: { newVal in
                        enduranceMode = newVal
                        AppSettingsStore.shared.settings.enduranceBatteryMode = newVal
                        let profile = EndurancePowerController.evaluate(
                            enduranceEnabled: newVal,
                            distanceToNextTurnMeters: distanceToNextTurnMeters,
                            speedKmh: locationManager.speedKmh,
                            batteryPercent: locationManager.batteryPercent
                        )
                        locationManager.applyEnduranceProfile(profile)
                        let hrs = EndurancePowerController.estimatedRemainingHours(
                            batteryPercent: locationManager.batteryPercent,
                            enduranceEnabled: newVal
                        )
                        actionFeedback = newVal
                            ? String(format: "🔋 Bật Phượt: ~%.1f giờ pin", hrs)
                            : "⚡ Tắt tiết kiệm pin • 100% GPS"
                    }
                )) {
                    let hrs = EndurancePowerController.estimatedRemainingHours(
                        batteryPercent: locationManager.batteryPercent,
                        enduranceEnabled: enduranceMode
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("🔋 Phượt tiết kiệm pin").font(.system(size: 11, weight: .bold))
                        Text(String(format: "Pin %d%% • Ước tính ~%.1f giờ", locationManager.batteryPercent, hrs))
                            .font(.system(size: 9))
                            .foregroundColor(enduranceMode ? .green : .secondary)
                    }
                }

                Toggle(isOn: $autoSpeedZoomEnabled) {
                    Text("Tự zoom theo tốc độ").font(.system(size: 11.5, weight: .semibold))
                }
            }

            Section("Trạm dừng nhanh (Pit-Stop)") {
                Button {
                    routeToQuickPitStop(query: "Cây xăng")
                } label: {
                    Label("⛽ Cây xăng gần nhất", systemImage: "fuelpump.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.orange)
                }
                Button {
                    routeToQuickPitStop(query: "Sửa xe máy")
                } label: {
                    Label("🔧 Sửa xe / Vá lốp", systemImage: "wrench.and.screwdriver.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.cyan)
                }
                Button {
                    WKInterfaceDevice.current().play(.success)
                    let saved = SavedPlacesStore.shared.saveParkedLocation(coordinate: locationManager.currentCoordinate)
                    actionFeedback = "Đã ghim 🅿️ \(saved.name)"
                } label: {
                    Label("🅿️ Ghim vị trí đỗ xe", systemImage: "parkingsign.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.blue)
                }
            }

            Section("Đổi 4 phương tiện nhanh") {
                ForEach(TravelMode.allCases) { mode in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        recalculateRoute(mode: mode)
                    } label: {
                        HStack {
                            Image(systemName: mode.symbolName)
                                .foregroundColor(mode == currentRoute.mode ? .green : .secondary)
                            Text(mode.displayName).font(.system(size: 12, weight: .semibold))
                            Spacer()
                            if mode == currentRoute.mode {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                            }
                        }
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    WKInterfaceDevice.current().play(.failure)
                    stopAndExit()
                } label: {
                    Label("KẾT THÚC DẪN ĐƯỜNG", systemImage: "xmark.circle.fill")
                        .font(.system(size: 13, weight: .heavy))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .listRowBackground(Color.red.opacity(0.9))

                Button {
                    WKInterfaceDevice.current().play(.click)
                    recalculateRoute(mode: currentRoute.mode)
                } label: {
                    Label(isRerouting ? "Đang tính lại..." : "Tính lại lộ trình", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 12, weight: .semibold))
                }
                .disabled(isRerouting)
            } header: {
                Text(currentRoute.destination.name)
            }

            Section("Các ngã rẽ sắp tới (\(currentRoute.steps.count))") {
                ForEach(Array(currentRoute.steps.enumerated()), id: \.element.id) { idx, step in
                    HStack(spacing: 8) {
                        Image(systemName: step.maneuver.symbolName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(idx == currentStepIndex ? .green : .cyan)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.instruction)
                                .font(.system(size: 11.5, weight: idx == currentStepIndex ? .bold : .regular))
                                .foregroundColor(idx < currentStepIndex ? .secondary : .white)
                                .lineLimit(2)
                            if step.distanceMeters > 0 {
                                Text(formatShortDistance(step.distanceMeters))
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func wristReportButton(title: String, icon: String, kind: String, tint: Color) -> some View {
        Button {
            WKInterfaceDevice.current().play(.start)
            actionFeedback = "Đang gửi \(title)..."
            let coord = locationManager.currentCoordinate
            Task {
                let msg = await WatchCommunityReportService.shared.submitReport(kind: kind, at: coord)
                actionFeedback = msg
                WKInterfaceDevice.current().play(.success)
                roadIntelService.refreshIfNeeded(at: coord, force: true)
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(title).font(.system(size: 8.5, weight: .heavy))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(.borderedProminent)
        .tint(tint)
    }

    // MARK: - Logic bám tuyến, Backtrack, TripComputer, Auto Speed Zoom & Cảnh báo thời gian thực
    private func handleLocationTick() {
        let coord = locationManager.currentCoordinate
        mapCenter = coord
        breadcrumbRecorder.record(coord)
        tripComputer.update(coordinate: coord, speedKmh: locationManager.speedKmh, altitudeMeters: locationManager.altitudeMeters)

        let dist = distanceToNextTurnMeters
        let speed = locationManager.speedKmh

        // 1. Tự động thu phóng theo tốc độ (tôn trọng xoay Digital Crown thủ công trong 8 giây)
        if autoSpeedZoomEnabled && Date() > crownZoomOverrideUntil {
            let targetZoom: Double
            if dist < 110 || speed < 18 {
                targetZoom = 17.3
            } else if speed < 45 {
                targetZoom = 16.2
            } else {
                targetZoom = 15.1
            }
            if abs(zoomLevel - targetZoom) > 0.25 {
                zoomLevel = targetZoom
            }
        }

        // 2. Cảnh báo vượt tốc độ P.127 theo cấp độ giọng nói
        if isOverspeed && Date().timeIntervalSince(lastOverspeedSpokenTime) > 15 {
            lastOverspeedSpokenTime = Date()
            HapticTurnEngine.shared.playOverspeedAlert()
            let prompt = VietnameseVoiceCoach.overspeedPrompt(
                currentKmh: Int(locationManager.speedKmh.rounded()),
                limitKmh: activeSpeedLimit,
                level: voiceCoachLevel
            )
            VietnameseVoiceGuide.shared.speak(prompt)
        }

        // 3. Cảnh báo chủ động trước 300m: Camera AI / P.127 / P.104 / P.110a / Ngập úng / Ùn tắc / Đường sắt
        let safetyKinds: Set<String> = voiceCoachLevel == .camera300
            ? ["camera", "speed_sign", "no_motorbike", "no_bicycle", "flood", "traffic_jam", "railway", "school_zone"]
            : ["camera", "no_motorbike", "no_bicycle", "flood", "traffic_jam"]
        if let hit = roadIntelService.priorityMotoAlert(from: coord, maxMeters: 320),
           safetyKinds.contains(hit.alert.kind),
           lastCameraSpokenId != hit.alert.id {
            lastCameraSpokenId = hit.alert.id
            HapticTurnEngine.shared.playCameraOrDangerAlert()
            let msg = VietnameseVoiceCoach.safetyAlertPrompt(
                kind: hit.alert.kind,
                title: hit.alert.title,
                distanceMeters: hit.distance,
                speedLimitKmh: hit.alert.speedLimitKmh,
                level: voiceCoachLevel
            )
            VietnameseVoiceGuide.shared.speak(msg)
        }

        // 4. Rung & Đọc 3 mốc thông minh theo 3 cấp độ giọng nói (300m • 120m bật xi-nhan • 35m rẽ ngay)
        if dist <= 300 && dist > 140 && last300mStep != currentStepIndex {
            last300mStep = currentStepIndex
            if let text = VietnameseVoiceCoach.turnPrompt(
                level: voiceCoachLevel,
                step: activeStep,
                nextStep: nextStepPreview,
                distanceMeters: 300,
                speedLimitKmh: activeSpeedLimit,
                mode: currentRoute.mode,
                includeTurnSignal: false
            ) {
                VietnameseVoiceGuide.shared.speak(text)
            }
        }

        if dist <= 120 && last120mStep != currentStepIndex {
            last120mStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            if let text = VietnameseVoiceCoach.turnPrompt(
                level: voiceCoachLevel,
                step: activeStep,
                nextStep: nextStepPreview,
                distanceMeters: dist,
                speedLimitKmh: activeSpeedLimit,
                mode: currentRoute.mode,
                includeTurnSignal: shouldShowTurnSignalCue
            ) {
                VietnameseVoiceGuide.shared.speak(text)
            }
        }

        if dist <= 35 && last35mStep != currentStepIndex {
            last35mStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            if currentStepIndex + 1 < currentRoute.steps.count {
                currentStepIndex += 1
                announceCurrentStep()
            } else {
                HapticTurnEngine.shared.play(for: .arrive)
                VietnameseVoiceGuide.shared.speak("Bạn đã đến \(currentRoute.destination.name)")
            }
            return
        }

        // 5. Tự động tính lại tuyến khi lệch đường
        let cfg = AppSettingsStore.shared.settings
        if cfg.autoRerouteEnabled && !currentRoute.isOfflineFallback && !isRerouting && Date().timeIntervalSince(lastRerouteTime) > 25 {
            let minDistToPolyline = nearestDistanceToPolyline(from: coord)
            if minDistToPolyline > max(35.0, cfg.rerouteThresholdMeters) {
                lastRerouteTime = Date()
                VietnameseVoiceGuide.shared.speak("Đang tính lại lộ trình mới")
                recalculateRoute(mode: currentRoute.mode)
            }
        }
    }

    private func routeToQuickPitStop(query: String) {
        WKInterfaceDevice.current().play(.start)
        actionFeedback = "Đang tìm \(query)..."
        Task {
            let results = await VietnamSearchService.shared.search(
                query: query,
                near: locationManager.currentCoordinate,
                limit: 3
            )
            if let nearest = results.first {
                actionFeedback = "Đang dẫn tới \(nearest.name)"
                let updated = await ValhallaRouteService.shared.computeRoute(
                    from: locationManager.currentCoordinate,
                    to: nearest,
                    mode: currentRoute.mode,
                    settings: AppSettingsStore.shared.settings
                )
                currentRoute = updated
                currentStepIndex = 0
                last300mStep = -1
                last120mStep = -1
                last35mStep = -1
                selectedPage = 0
                announceCurrentStep(manual: true)
            } else {
                actionFeedback = "Không tìm thấy \(query) gần đây"
            }
        }
    }

    private func nearestDistanceToPolyline(from point: CLLocationCoordinate2D) -> Double {
        guard !currentRoute.polyline.isEmpty else { return 0 }
        var best = Double.greatestFiniteMagnitude
        let strideStep = max(1, currentRoute.polyline.count / 60)
        var i = 0
        while i < currentRoute.polyline.count {
            let d = WebMercator.distanceMeters(from: point, to: currentRoute.polyline[i].clLocation)
            if d < best { best = d }
            i += strideStep
        }
        return best
    }

    private func recalculateRoute(mode: TravelMode) {
        isRerouting = true
        Task {
            let updated = await ValhallaRouteService.shared.computeRoute(
                from: locationManager.currentCoordinate,
                to: currentRoute.destination,
                mode: mode,
                settings: AppSettingsStore.shared.settings
            )
            currentRoute = updated
            currentStepIndex = 0
            last300mStep = -1
            last120mStep = -1
            last35mStep = -1
            isRerouting = false
            announceCurrentStep(manual: true)
        }
    }

    private func announceCurrentStep(manual: Bool = false) {
        HapticTurnEngine.shared.play(for: activeStep.maneuver)
        if let text = VietnameseVoiceCoach.turnPrompt(
            level: voiceCoachLevel,
            step: activeStep,
            nextStep: nextStepPreview,
            distanceMeters: distanceToNextTurnMeters,
            speedLimitKmh: activeSpeedLimit,
            mode: currentRoute.mode,
            includeTurnSignal: shouldShowTurnSignalCue,
            isManualRepeat: manual
        ) {
            VietnameseVoiceGuide.shared.speak(text)
        }
    }

    private func stopAndExit() {
        locationManager.setNavigationBackgroundMode(false)
        VietnameseVoiceGuide.shared.stop()
        onStop()
    }

    private func formatShortDistance(_ meters: Double) -> String {
        let unit = AppSettingsStore.shared.settings.distanceUnit
        if unit == .imperial {
            return unit.formatDistance(meters: meters)
        }
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        let rounded = max(10, Int((meters / 10.0).rounded()) * 10)
        return "\(rounded) m"
    }
}
