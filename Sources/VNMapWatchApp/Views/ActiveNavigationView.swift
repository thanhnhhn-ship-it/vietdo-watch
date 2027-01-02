import SwiftUI
import CoreLocation
import WatchKit

/// Buồng lái dẫn đường chuyên biệt cho người đi XE MÁY tại Việt Nam (ViệtĐồ Moto HUD v6.5):
/// - Trang 0 (Mặc định): Moto HUD 0.5 giây — Mũi tên KHỔNG LỒ 54pt + Khoảng cách 32pt đổi màu 3 cấp + Nhắc bật xi-nhan + Gợi ý làn đường xe máy + Cảnh báo Camera AI / Cấm xe máy P.104 / Mưa trơn + Chế độ Nắng Gắt Ngoài Trời.
/// - Trang 1: Bản đồ 3D Xe máy tự động thu phóng theo tốc độ (Dynamic Speed Zoom: đi chậm soi rõ ngõ hẻm, đi nhanh mở tầm nhìn xa) + Khóa cảm ứng đi mưa.
/// - Trang 2: Bảng điều khiển cỡ Găng tay (Nắng gắt, Khóa mưa, Loa mũ BH, Tìm nhanh Cây xăng / Sửa xe vá lốp / Ghim đỗ xe, Danh sách ngã rẽ & KẾT THÚC lớn).
@MainActor
struct ActiveNavigationView: View {
    @State private var currentRoute: ComputedRoute
    @ObservedObject var tileProvider: VietnamTileProvider
    @ObservedObject var locationManager: WatchLocationManager
    @ObservedObject private var roadIntelService = WatchRoadIntelService.shared
    let theme: MapTheme
    var isLowBatteryMode: Bool = false
    let onStop: () -> Void

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var selectedPage: Int = 0
    @State private var currentStepIndex: Int = 0
    @State private var zoomLevel: Double = 16.5
    @State private var mapCenter: CLLocationCoordinate2D
    @State private var isMuted: Bool = false
    @State private var isRerouting: Bool = false
    @State private var rainGuardEnabled: Bool = false
    @State private var sunlightHighContrast: Bool = false
    @State private var autoSpeedZoomEnabled: Bool = true
    @State private var rideStartTime: Date = Date()
    @State private var last300mStep: Int = -1
    @State private var last120mStep: Int = -1
    @State private var last35mStep: Int = -1
    @State private var lastRerouteTime: Date = .distantPast
    @State private var lastCameraSpokenId: String = ""
    @State private var lastOverspeedSpokenTime: Date = .distantPast
    @State private var pitStopStatus: String?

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
        return limit > 0 ? limit : 50
    }

    private var isOverspeed: Bool {
        (currentRoute.mode == .car || currentRoute.mode == .motorbike) &&
        Int(locationManager.speedKmh.rounded()) > activeSpeedLimit + 3
    }

    private var isMotorbikeForbidden: Bool {
        (currentRoute.mode == .motorbike || currentRoute.mode == .bicycle) && roadIntelService.isMotorbikeForbiddenHere
    }

    /// Đổi màu mũi tên theo độ gấp khoảng cách: >250m Xanh ngọc • 80–250m Vàng Đông Sơn • <80m Đỏ Son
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

    private var motoLaneHint: String {
        switch activeStep.maneuver {
        case .turnLeft, .sharpLeft, .uTurn:
            return currentRoute.mode == .walking ? "Rẽ trái qua vạch sang đường" : "Áp sát làn trái • Bật xi-nhan trái"
        case .slightLeft:
            return "Giữ phía trái nhánh đường"
        case .turnRight, .sharpRight:
            return currentRoute.mode == .car ? "Chuyển làn phải • Xi-nhan phải" : "Giữ làn phải • Rẽ phải an toàn"
        case .slightRight:
            return "Đi chếch phải theo làn đường"
        case .roundabout:
            return "Vòng xuyến • Giảm tốc nhường xe bên trái"
        case .arrive:
            return "Sắp tới đích • Giảm tốc tấp lề phải"
        default:
            switch currentRoute.mode {
            case .motorbike: return "Đi thẳng làn xe máy bên phải"
            case .car: return "Giữ đúng làn ô tô • Đủ khoảng cách"
            case .bicycle: return "Đi sát lề phải / làn xe đạp"
            case .walking: return "Đi trên vỉa hè & vạch sang đường"
            }
        }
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

    private var distanceToNextTurnMeters: Double {
        let nextIdx = min(currentStepIndex + 1, max(0, currentRoute.steps.count - 1))
        let target = currentRoute.steps.indices.contains(nextIdx)
            ? currentRoute.steps[nextIdx].coordinate
            : currentRoute.destination.coordinate
        return WebMercator.distanceMeters(from: locationManager.currentCoordinate, to: target)
    }

    private var remainingTotalMeters: Double {
        let restSteps = currentRoute.steps.dropFirst(min(currentStepIndex + 1, currentRoute.steps.count))
        let tailMeters = restSteps.reduce(0.0) { $0 + $1.distanceMeters }
        return max(distanceToNextTurnMeters, distanceToNextTurnMeters + tailMeters)
    }

    private var turnProximityProgress: Double {
        let clamped = min(max(distanceToNextTurnMeters, 0), 300)
        return 1.0 - (clamped / 300.0)
    }

    private var needsRestBreak: Bool {
        Date().timeIntervalSince(rideStartTime) >= 90 * 60
    }

    var body: some View {
        Group {
            if isLuminanceReduced || isLowBatteryMode {
                alwaysOnOLEDView
            } else {
                TabView(selection: $selectedPage) {
                    // Trang 0 (Mặc định): Moto HUD 0.5 giây siêu trực quan cho người đi xe máy
                    motoGlanceCockpitPage
                        .tag(0)

                    // Trang 1: Bản đồ 3D trực tiếp tự động zoom theo tốc độ xe máy + Khóa mưa
                    unifiedGlance3DPage
                        .tag(1)

                    // Trang 2: Điều khiển cỡ găng tay + Pit-Stop Xe máy + Danh sách ngã rẽ + Thoát
                    stepsAndControlsPage
                        .tag(2)
                }
                .tabViewStyle(.page)
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            rideStartTime = Date()
            locationManager.setNavigationBackgroundMode(true)
            WatchAlwaysOnSessionManager.shared.startIfNeeded()
            VietnameseVoiceGuide.shared.configureHelmetAudioSession()
            roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate)
            announceCurrentStep()
        }
        .onDisappear {
            locationManager.setNavigationBackgroundMode(false)
            VietnameseVoiceGuide.shared.stop()
        }
        .onChange(of: locationManager.currentCoordinate.latitude) { _, _ in
            handleLocationTick()
            roadIntelService.refreshIfNeeded(at: locationManager.currentCoordinate)
        }
    }

    // MARK: - Always-On Display & Siêu tiết kiệm pin (<15%): nhìn lướt 0.5s khi tay đang cầm ghi-đông!
    private var alwaysOnOLEDView: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { _ in
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill(isLowBatteryMode ? Color.orange : Color.green).frame(width: 6, height: 6)
                    Text(isLowBatteryMode ? "⚡ TIẾT KIỆM PIN • XE MÁY" : "MOTO HUD • LUÔN SÁNG")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))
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

                HStack(spacing: 6) {
                    Text(isMotorbikeForbidden ? "⛔ P.104" : "P.127: \(activeSpeedLimit)")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(isMotorbikeForbidden || isOverspeed ? .red : Color(red: 0.96, green: 0.77, blue: 0.19))
                    Text("•").foregroundColor(.gray)
                    Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundColor(isOverspeed ? .red : .cyan)
                    Text("•").foregroundColor(.gray)
                    Text(currentRoute.formattedDuration)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white.opacity(0.88))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    // MARK: - Trang 0 (Mặc định): Moto HUD 0.5 giây — Tối ưu tuyệt đối cho người lái xe máy!
    private var motoGlanceCockpitPage: some View {
        let bgColor = sunlightHighContrast ? Color(red: 0.98, green: 0.97, blue: 0.92) : Color.black
        let primaryText = sunlightHighContrast ? Color.black : Color.white
        let secondaryText = sunlightHighContrast ? Color(red: 0.22, green: 0.22, blue: 0.24) : Color.white.opacity(0.84)
        let cardBg = sunlightHighContrast ? Color.black.opacity(0.08) : Color.white.opacity(0.11)

        return ZStack {
            bgColor.ignoresSafeArea()

            VStack(spacing: 4) {
                // 1. DẢI CẢNH BÁO THÔNG MINH XE MÁY (P.104 Cấm xe máy / Camera AI / Mưa trơn / Nghỉ ngơi)
                motoSmartAlertBanner

                // 2. KHỐI MŨI TÊN KHỔNG LỒ + KHOẢNG CÁCH SIÊU TO (Nhấn hoặc Double Tap = Đọc lại qua mũ BH)
                Button {
                    WKInterfaceDevice.current().play(.click)
                    announceCurrentStep()
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(maneuverUrgencyColor.opacity(sunlightHighContrast ? 0.16 : 0.22))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(maneuverUrgencyColor, lineWidth: 2)
                                )
                            Image(systemName: activeStep.maneuver.symbolName)
                                .font(.system(size: 38, weight: .black))
                                .foregroundColor(maneuverUrgencyColor)
                        }
                        .frame(width: 56, height: 56)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(formatShortDistance(distanceToNextTurnMeters))
                                .font(.system(size: 29, weight: .black, design: .rounded))
                                .foregroundColor(maneuverUrgencyColor)
                                .minimumScaleFactor(0.75)
                                .lineLimit(1)

                            if shouldShowTurnSignalCue {
                                HStack(spacing: 3) {
                                    Image(systemName: "lightbulb.max.fill")
                                        .font(.system(size: 8.5, weight: .black))
                                    Text("BẬT XI-NHAN")
                                        .font(.system(size: 9, weight: .black))
                                }
                                .foregroundColor(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color(red: 0.99, green: 0.85, blue: 0.22))
                                .clipShape(Capsule())
                            } else {
                                Text(motoLaneHint)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .modifier(WatchDoubleTapModifier())

                // 3. THANH TIẾN ĐỘ ÁP SÁT NGÃ RẼ DÀY 6PT
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(cardBg)
                        Capsule()
                            .fill(maneuverUrgencyColor)
                            .frame(width: max(10, g.size.width * turnProximityProgress))
                    }
                }
                .frame(height: 6)

                // 4. TÊN ĐƯỜNG RẼ IN ĐẬM + NGÃ RẼ KẾ TIẾP
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                        .font(.system(size: 14.5, weight: .heavy))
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

                // 5. THANH CHÂN TRANG TỐC ĐỘ P.127 + KM/H + ETA + NÚT NẮNG GẮT & KHÓA MƯA CỠ LỚN
                HStack(spacing: 4) {
                    // Biển P.127 hoặc P.104 Cấm xe máy
                    ZStack {
                        Circle().fill(Color.white).frame(width: 24, height: 24)
                        Circle().stroke(Color.red, lineWidth: 2.8).frame(width: 24, height: 24)
                        Text(isMotorbikeForbidden ? "CẤM" : "\(activeSpeedLimit)")
                            .font(.system(size: isMotorbikeForbidden ? 6.5 : (activeSpeedLimit >= 100 ? 7.5 : 9.5), weight: .black))
                            .foregroundColor(isMotorbikeForbidden ? .red : .black)
                    }

                    VStack(alignment: .leading, spacing: -1) {
                        Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                            .font(.system(size: 11.5, weight: .black, design: .rounded))
                            .foregroundColor(isOverspeed ? .red : primaryText)
                        Text("\(currentRoute.formattedDuration) • \(formatShortDistance(remainingTotalMeters))")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(secondaryText)
                    }

                    Spacer(minLength: 0)

                    // Nút 1 chạm bật/tắt Chế độ Nắng Gắt (chống lóa ngoài trời)
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        sunlightHighContrast.toggle()
                    } label: {
                        Image(systemName: sunlightHighContrast ? "sun.max.fill" : "moon.stars.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(sunlightHighContrast ? .black : Color(red: 0.99, green: 0.85, blue: 0.22))
                            .frame(width: 28, height: 28)
                            .background(sunlightHighContrast ? Color(red: 0.99, green: 0.85, blue: 0.22) : Color.white.opacity(0.14))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    // Nút chuyển nhanh sang Bản đồ 3D
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        selectedPage = 1
                    } label: {
                        Image(systemName: "map.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color(red: 0.74, green: 0.11, blue: 0.11))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(isOverspeed ? Color.red.opacity(0.28) : cardBg)
                .overlay(
                    Capsule().stroke(isOverspeed ? Color.red : Color.clear, lineWidth: 1.2)
                )
                .clipShape(Capsule())
            }
            .padding(.horizontal, 5)
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private var motoSmartAlertBanner: some View {
        if isMotorbikeForbidden {
            HStack(spacing: 4) {
                Image(systemName: "nosign")
                    .font(.system(size: 10, weight: .black))
                Text("P.104 CẤM XE MÁY • CHUYỂN HƯỚNG!")
                    .font(.system(size: 9, weight: .black))
                    .lineLimit(1)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3.5)
            .padding(.horizontal, 6)
            .background(Color.red)
            .clipShape(Capsule())
        } else if let alertHit = roadIntelService.priorityMotoAlert(from: locationManager.currentCoordinate, maxMeters: 450) {
            let isCameraOrBan = alertHit.alert.kind == "camera" || alertHit.alert.kind == "no_motorbike"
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
            .background(isCameraOrBan ? Color(red: 0.72, green: 0.08, blue: 0.08) : Color(red: 0.12, green: 0.28, blue: 0.56))
            .clipShape(Capsule())
        } else if let w = roadIntelService.weather, w.isRainingOrWet {
            Button {
                WKInterfaceDevice.current().play(.click)
                rainGuardEnabled.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cloud.rain.fill")
                        .font(.system(size: 9.5, weight: .bold))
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
        } else if needsRestBreak {
            HStack(spacing: 4) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 9.5, weight: .bold))
                Text("Đã lái >90p • Nghỉ ngơi 5 phút cho an toàn")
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

    // MARK: - Trang 1: Bản đồ 3D Xe máy tự động zoom theo tốc độ + Khóa chống mưa
    private var unifiedGlance3DPage: some View {
        ZStack {
            WatchMapCanvasView(
                tileProvider: tileProvider,
                center: $mapCenter,
                zoomLevel: $zoomLevel,
                theme: theme,
                userLocation: locationManager.currentCoordinate,
                userHeading: locationManager.headingDegrees,
                routePolyline: currentRoute.polyline,
                destination: currentRoute.destination,
                interactive: !rainGuardEnabled,
                is3DMode: true
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Bảng mũi tên rẽ lớn + Nhắc xi-nhan phía trên bản đồ 3D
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

                        // Chế độ đi mưa: nhấn giữ 0.9s mới thoát để tránh nước mưa/găng tay bấm nhầm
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

                // Dải tốc độ P.127 + Nút Khóa mưa + Loa mũ BH
                HStack(spacing: 4) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 22, height: 22)
                        Circle().stroke(Color.red, lineWidth: 2.5).frame(width: 22, height: 22)
                        Text("\(activeSpeedLimit)")
                            .font(.system(size: activeSpeedLimit >= 100 ? 7.5 : 9, weight: .heavy))
                            .foregroundColor(.black)
                    }

                    Text("\(Int(locationManager.speedKmh.rounded()))")
                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                        .foregroundColor(isOverspeed ? .red : .white)

                    Text("• \(currentRoute.formattedDuration)")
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

    // MARK: - Trang 2: Điều khiển cỡ Găng tay + Pit-Stop Xe máy + Danh sách ngã rẽ + KẾT THÚC lớn
    private var stepsAndControlsPage: some View {
        List {
            Section("Điều khiển nhanh (Cỡ găng tay)") {
                HStack(spacing: 6) {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        sunlightHighContrast.toggle()
                        selectedPage = 0
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: sunlightHighContrast ? "sun.max.fill" : "moon.fill")
                            Text(sunlightHighContrast ? "Nắng: BẬT" : "Nắng gắt")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(sunlightHighContrast ? .yellow : .gray)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        rainGuardEnabled.toggle()
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: rainGuardEnabled ? "drop.fill" : "drop")
                            Text(rainGuardEnabled ? "Mưa: KHÓA" : "Khóa mưa")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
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
                            Text(isMuted ? "Loa: TẮT" : "Loa BH")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.bordered)
                    .tint(isMuted ? .gray : .blue)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        announceCurrentStep()
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.clockwise")
                            Text("Đọc lại")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                }

                Toggle(isOn: $autoSpeedZoomEnabled) {
                    Text("Tự zoom theo tốc độ")
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }

            Section("Trạm dừng xe máy (Pit-Stop)") {
                if let pitStopStatus {
                    Text(pitStopStatus)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.yellow)
                }
                Button {
                    routeToQuickPitStop(query: "Cây xăng")
                } label: {
                    Label("⛽ Tìm Cây xăng gần nhất", systemImage: "fuelpump.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.orange)
                }
                Button {
                    routeToQuickPitStop(query: "Sửa xe máy")
                } label: {
                    Label("🔧 Sửa xe / Vá lốp gần nhất", systemImage: "wrench.and.screwdriver.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.cyan)
                }
                Button {
                    WKInterfaceDevice.current().play(.success)
                    let saved = SavedPlacesStore.shared.saveParkedLocation(coordinate: locationManager.currentCoordinate)
                    pitStopStatus = "Đã ghim 🅿️ \(saved.name)"
                } label: {
                    Label("🅿️ Ghim vị trí đỗ xe ngay", systemImage: "parkingsign.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.blue)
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

    // MARK: - Logic bám tuyến, tự động zoom theo tốc độ xe máy & cảnh báo Camera AI / Quá tốc độ
    private func handleLocationTick() {
        mapCenter = locationManager.currentCoordinate
        let dist = distanceToNextTurnMeters
        let speed = locationManager.speedKmh

        // 1. Tự động thu phóng bản đồ theo tốc độ xe máy (Dynamic Speed-Adaptive Zoom)
        if autoSpeedZoomEnabled {
            let targetZoom: Double
            if dist < 110 || speed < 18 {
                targetZoom = 17.3 // Chậm / gần ngã rẽ: soi rõ hẻm nhỏ
            } else if speed < 45 {
                targetZoom = 16.2 // Nội đô 20-45 km/h
            } else {
                targetZoom = 15.1 // Đại lộ / Quốc lộ >45 km/h: mở rộng tầm nhìn xa
            }
            if abs(zoomLevel - targetZoom) > 0.25 {
                zoomLevel = targetZoom
            }
        }

        // 2. Cảnh báo vượt tốc độ P.127 xe máy
        if isOverspeed && Date().timeIntervalSince(lastOverspeedSpokenTime) > 15 {
            lastOverspeedSpokenTime = Date()
            HapticTurnEngine.shared.playOverspeedAlert()
            VietnameseVoiceGuide.shared.speak("Cảnh báo! Vượt quá giới hạn \(activeSpeedLimit) ki lô mét trên giờ.")
        }

        // 3. Cảnh báo Camera AI phạt nguội / Biển P.104 Cấm xe máy phía trước
        if let hit = roadIntelService.priorityMotoAlert(from: locationManager.currentCoordinate, maxMeters: 350),
           (hit.alert.kind == "camera" || hit.alert.kind == "no_motorbike"),
           lastCameraSpokenId != hit.alert.id {
            lastCameraSpokenId = hit.alert.id
            HapticTurnEngine.shared.playCameraOrDangerAlert()
            if hit.alert.kind == "no_motorbike" {
                VietnameseVoiceGuide.shared.speak("Cảnh báo khẩn! Phía trước có đường cấm xe máy.")
            } else {
                VietnameseVoiceGuide.shared.speak("Chú ý! Phía trước \(Int(hit.distance)) mét có camera phạt nguội. Giữ tốc độ \(activeSpeedLimit).")
            }
        }

        // 4. Rung & Đọc 3 mốc thông minh cho xe máy (300m chuẩn bị làn • 120m bật xi-nhan • 35m rẽ ngay)
        if dist <= 300 && dist > 140 && last300mStep != currentStepIndex {
            last300mStep = currentStepIndex
            VietnameseVoiceGuide.shared.speak("Sau 300 mét, \(activeStep.instruction)")
        }

        if dist <= 120 && last120mStep != currentStepIndex {
            last120mStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            let signalNote = shouldShowTurnSignalCue ? "bật xi-nhan, " : ""
            VietnameseVoiceGuide.shared.speak("Sau \(Int(dist)) mét, \(signalNote)\(activeStep.instruction)")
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

        // 5. Tự động tính lại tuyến đường khi lệch tuyến
        let cfg = AppSettingsStore.shared.settings
        if cfg.autoRerouteEnabled && !currentRoute.isOfflineFallback && !isRerouting && Date().timeIntervalSince(lastRerouteTime) > 25 {
            let minDistToPolyline = nearestDistanceToPolyline(from: locationManager.currentCoordinate)
            if minDistToPolyline > max(35.0, cfg.rerouteThresholdMeters) {
                lastRerouteTime = Date()
                VietnameseVoiceGuide.shared.speak("Đang tính lại lộ trình mới cho xe máy")
                recalculateRoute(mode: currentRoute.mode)
            }
        }
    }

    private func routeToQuickPitStop(query: String) {
        WKInterfaceDevice.current().play(.start)
        pitStopStatus = "Đang tìm \(query)..."
        Task {
            let results = await VietnamSearchService.shared.search(
                query: query,
                near: locationManager.currentCoordinate,
                limit: 3
            )
            if let nearest = results.first {
                pitStopStatus = "Đang dẫn tới \(nearest.name)"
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
                announceCurrentStep()
            } else {
                pitStopStatus = "Không tìm thấy \(query) gần đây"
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
            announceCurrentStep()
        }
    }

    private func announceCurrentStep() {
        HapticTurnEngine.shared.play(for: activeStep.maneuver)
        VietnameseVoiceGuide.shared.speak(activeStep.instruction)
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
