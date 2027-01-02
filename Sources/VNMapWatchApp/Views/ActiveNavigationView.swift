import SwiftUI
import CoreLocation
import WatchKit

/// Màn hình dẫn đường chuẩn G Navigation Pro (3 trang vuốt ngang cực nhạy + Always-On Display OLED):
/// - Trang 1: Bảng chỉ đường cỡ lớn (Mũi tên + Khoảng cách + Bước tiếp theo + Nút Thoát 44pt siêu nhạy)
/// - Trang 2: Bản đồ trực tiếp + Tuyến đường + Nút Thoát an toàn ở góc trên (không bị mép dưới nuốt cảm ứng)
/// - Trang 3: Toàn bộ danh sách ngã rẽ + Tính lại đường + Đổi phương tiện + Nút KẾT THÚC lớn toàn chiều ngang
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
    @State private var last300mStep: Int = -1
    @State private var last120mStep: Int = -1
    @State private var last35mStep: Int = -1
    @State private var lastRerouteTime: Date = .distantPast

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

    /// Đổi màu mũi tên theo khoảng cách tới ngã rẽ: >250m Xanh ngọc • 80–250m Vàng Đông Sơn • <80m Đỏ Son
    private var maneuverUrgencyColor: Color {
        if distanceToNextTurnMeters < 80 {
            return Color(red: 0.96, green: 0.24, blue: 0.24)
        } else if distanceToNextTurnMeters <= 250 {
            return Color(red: 0.99, green: 0.85, blue: 0.22)
        } else {
            return Color(red: 0.22, green: 0.86, blue: 0.52)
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

    var body: some View {
        Group {
            if isLuminanceReduced || isLowBatteryMode {
                alwaysOnOLEDView
            } else {
                TabView(selection: $selectedPage) {
                    // Trang 0 (mặc định): Bản đồ 3D trực tiếp + Bảng mũi tên rẽ đổi màu theo cự ly
                    unifiedGlance3DPage
                        .tag(0)

                    gNavTurnByTurnPage
                        .tag(1)

                    stepsAndControlsPage
                        .tag(2)
                }
                .tabViewStyle(.page)
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            locationManager.setNavigationBackgroundMode(true)
            WatchAlwaysOnSessionManager.shared.startIfNeeded()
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

    private var turnProximityProgress: Double {
        let clamped = min(max(distanceToNextTurnMeters, 0), 300)
        return 1.0 - (clamped / 300.0)
    }

    // MARK: - Always-On Display & Chế độ Siêu tiết kiệm pin (<15%): nhìn lướt biết ngay hướng rẽ!
    private var alwaysOnOLEDView: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { _ in
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle().fill(isLowBatteryMode ? Color.orange : Color.green).frame(width: 6, height: 6)
                    Text(isLowBatteryMode ? "⚡ TIẾT KIỆM PIN • DẪN ĐƯỜNG" : "DẪN ĐƯỜNG • LUÔN SÁNG")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))
                }

                Image(systemName: activeStep.maneuver.symbolName)
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundColor(maneuverUrgencyColor)

                Text(formatShortDistance(distanceToNextTurnMeters))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundColor(maneuverUrgencyColor)

                // Thanh tiến độ khoảng cách tới ngã rẽ
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule()
                            .fill(maneuverUrgencyColor)
                            .frame(width: max(8, g.size.width * turnProximityProgress))
                    }
                }
                .frame(height: 5)
                .padding(.horizontal, 12)

                Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                HStack(spacing: 6) {
                    Text("P.127: \(activeSpeedLimit)")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(Color(red: 0.96, green: 0.77, blue: 0.19))
                    Text("•")
                        .foregroundColor(.gray)
                    Text("\(Int(locationManager.speedKmh.rounded())) km/h")
                        .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                        .foregroundColor(.cyan)
                    Text("•")
                        .foregroundColor(.gray)
                    Text(currentRoute.formattedDuration)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }

    // MARK: - Trang 0 (Mặc định): Bảng chỉ hướng đổi màu theo cự ly + Bản đồ 3D + Khóa chống bấm nhầm khi đi mưa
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
                // Bảng mũi tên chỉ hướng tương phản cao phía trên (Double Tap = đọc lại chỉ dẫn)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            announceCurrentStep()
                        } label: {
                            Image(systemName: activeStep.maneuver.symbolName)
                                .font(.system(size: 24, weight: .heavy))
                                .foregroundColor(maneuverUrgencyColor)
                                .frame(width: 34, height: 34)
                                .background(Color.black.opacity(0.32))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .modifier(WatchDoubleTapModifier())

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
                            .background(Color.black.opacity(0.4))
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

                    // Thanh tiến độ khoảng cách tới ngã rẽ đổi màu theo cự ly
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
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(maneuverUrgencyColor.opacity(0.8), lineWidth: 1.1))
                .cornerRadius(13)
                .padding(.horizontal, 4)
                .padding(.top, 2)

                Spacer()

                // Dải tốc độ P.127 động + ETA + Nút Chống mưa + Loa ở mép dưới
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
                        .foregroundColor(.white)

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
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.7))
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
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.7))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.86))
                .overlay(Capsule().stroke(Color(red: 0.96, green: 0.77, blue: 0.19).opacity(0.45), lineWidth: 0.8))
                .clipShape(Capsule())
                .padding(.horizontal, 5)
                .padding(.bottom, 5)
            }
            .zIndex(100)
        }
    }

    // MARK: - Trang 1: Màn hình Chỉ đường G Navigation Pro (Siêu rõ, bấm cực nhạy)
    private var gNavTurnByTurnPage: some View {
        VStack(spacing: 5) {
            // Mũi tên + Khoảng cách rẽ siêu lớn
            HStack(spacing: 8) {
                Image(systemName: activeStep.maneuver.symbolName)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundColor(.green)
                    .frame(width: 40, height: 40)
                    .background(Color.green.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 1) {
                    Text(formatShortDistance(distanceToNextTurnMeters))
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text(currentRoute.mode.displayName + (isRerouting ? " • Tính lại..." : ""))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(isRerouting ? .yellow : .cyan)
                }
                Spacer(minLength: 0)
            }

            // Chỉ dẫn chi tiết tiếng Việt
            Text(activeStep.instruction)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Xem trước bước kế tiếp (chuẩn G Navigation)
            if let next = nextStepPreview {
                HStack(spacing: 4) {
                    Text("Tiếp:")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.yellow)
                    Image(systemName: next.maneuver.symbolName)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.yellow)
                    Text(next.streetName.isEmpty ? next.instruction : next.streetName)
                        .font(.system(size: 9.5))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.1))
                .cornerRadius(6)
            }

            // ETA + Tốc độ + Khoảng cách còn lại
            HStack {
                Text(currentRoute.formattedDuration)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.green)
                Text("•")
                    .foregroundColor(.gray)
                Text(formatShortDistance(remainingTotalMeters))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text("\(Int(locationManager.speedKmh)) km/h")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.cyan)
            }

            Spacer(minLength: 2)

            // Hàng 3 nút bấm lớn vùng chạm rộng 38pt (KHÔNG bị bezel nuốt cảm ứng!)
            HStack(spacing: 6) {
                Button {
                    WKInterfaceDevice.current().play(.click)
                    isMuted.toggle()
                    VietnameseVoiceGuide.shared.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(isMuted ? .gray : .blue)

                Button {
                    WKInterfaceDevice.current().play(.click)
                    announceCurrentStep()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(.green)

                Button(role: .destructive) {
                    WKInterfaceDevice.current().play(.failure)
                    stopAndExit()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .heavy))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.black)
    }

    // MARK: - Trang 2: Bản đồ Trực tiếp (Live Map + Nút Thoát 40x40pt an toàn ở góc trên)
    private var liveMapPage: some View {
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
                interactive: true
            )
            .ignoresSafeArea()

            VStack {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: activeStep.maneuver.symbolName)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.green)
                        Text(formatShortDistance(distanceToNextTurnMeters))
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.84))
                    .cornerRadius(10)

                    Spacer()

                    // Nút X lớn 38x38pt đặt ở vùng an toàn phía trên -> bấm phát thoát ngay 100%
                    Button {
                        WKInterfaceDevice.current().play(.failure)
                        stopAndExit()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.red)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)

                Spacer()
            }
            .zIndex(100)
        }
    }

    // MARK: - Trang 3: Toàn bộ danh sách ngã rẽ + Tính lại đường + Nút KẾT THÚC lớn
    private var stepsAndControlsPage: some View {
        List {
            Section {
                Button(role: .destructive) {
                    WKInterfaceDevice.current().play(.failure)
                    stopAndExit()
                } label: {
                    Label("KẾT THÚC DẪN ĐƯỜNG", systemImage: "xmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .listRowBackground(Color.red.opacity(0.88))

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

            Section("Đổi phương tiện nhanh") {
                ForEach(TravelMode.allCases) { mode in
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        recalculateRoute(mode: mode)
                    } label: {
                        HStack {
                            Image(systemName: mode.symbolName)
                                .foregroundColor(mode == currentRoute.mode ? .green : .secondary)
                            Text(mode.displayName)
                                .font(.system(size: 12))
                            Spacer()
                            if mode == currentRoute.mode {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }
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

    // MARK: - Logic bám tuyến & Tự động tính lại đường (Auto Re-route kiểu G Navigation)
    private func handleLocationTick() {
        mapCenter = locationManager.currentCoordinate
        let dist = distanceToNextTurnMeters

        if dist <= 300 && dist > 140 && last300mStep != currentStepIndex {
            last300mStep = currentStepIndex
            VietnameseVoiceGuide.shared.speak("Sau 300 mét, \(activeStep.instruction)")
        }

        if dist <= 120 && last120mStep != currentStepIndex {
            last120mStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            VietnameseVoiceGuide.shared.speak("Sau \(Int(dist)) mét, \(activeStep.instruction)")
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

        // Kiểm tra lệch tuyến theo ngưỡng cài đặt (tối đa tính lại mỗi 25 giây để tiết kiệm pin/mạng)
        let cfg = AppSettingsStore.shared.settings
        if cfg.autoRerouteEnabled && !currentRoute.isOfflineFallback && !isRerouting && Date().timeIntervalSince(lastRerouteTime) > 25 {
            let minDistToPolyline = nearestDistanceToPolyline(from: locationManager.currentCoordinate)
            if minDistToPolyline > max(35.0, cfg.rerouteThresholdMeters) {
                lastRerouteTime = Date()
                VietnameseVoiceGuide.shared.speak("Đang tính lại lộ trình mới")
                recalculateRoute(mode: currentRoute.mode)
            }
        }
    }

    private func nearestDistanceToPolyline(from point: CLLocationCoordinate2D) -> Double {
        guard !currentRoute.polyline.isEmpty else { return 0 }
        var best = Double.greatestFiniteMagnitude
        // Lấy mẫu thưa để giữ CPU thấp trên Apple Watch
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
