import SwiftUI
import CoreLocation

/// Màn hình dẫn đường Turn-by-Turn trực tiếp trên cổ tay:
/// - Tự động phát nhịp rung (Taptic Engine) + giọng nói tiếng Việt trước ngã rẽ 150m & 35m.
/// - Khi hạ cổ tay (Always-On Display), tự chuyển sang nền đen OLED tối giản siêu tiết kiệm pin.
struct ActiveNavigationView: View {
    let route: ComputedRoute
    @ObservedObject var tileProvider: VietnamTileProvider
    @ObservedObject var locationManager: WatchLocationManager
    let theme: MapTheme
    let onStop: () -> Void

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var currentStepIndex: Int = 0
    @State private var zoomLevel: Double = 16.5
    @State private var mapCenter: CLLocationCoordinate2D
    @State private var isMuted: Bool = false
    @State private var lastAnnouncedStep: Int = -1
    @State private var lastFinalAlertStep: Int = -1

    init(
        route: ComputedRoute,
        tileProvider: VietnamTileProvider,
        locationManager: WatchLocationManager,
        theme: MapTheme,
        onStop: @escaping () -> Void
    ) {
        self.route = route
        self.tileProvider = tileProvider
        self.locationManager = locationManager
        self.theme = theme
        self.onStop = onStop
        self._mapCenter = State(initialValue: locationManager.currentCoordinate)
    }

    private var activeStep: RouteStep {
        guard !route.steps.isEmpty else {
            return RouteStep(
                instruction: "Đi tới \(route.destination.name)",
                streetName: route.destination.name,
                distanceMeters: route.totalDistanceMeters,
                durationSeconds: route.totalDurationSeconds,
                maneuver: .straight,
                latitude: route.destination.latitude,
                longitude: route.destination.longitude
            )
        }
        return route.steps[min(currentStepIndex, route.steps.count - 1)]
    }

    private var distanceToNextTurnMeters: Double {
        let nextIndex = min(currentStepIndex + 1, max(0, route.steps.count - 1))
        let target = route.steps.indices.contains(nextIndex)
            ? route.steps[nextIndex].coordinate
            : route.destination.coordinate
        return WebMercator.distanceMeters(from: locationManager.currentCoordinate, to: target)
    }

    var body: some View {
        ZStack {
            if isLuminanceReduced {
                // Chế độ Always-On Display (khi hạ cổ tay lái xe): Đen tuyệt đối OLED, cỡ chữ lớn dễ liếc 1 giây
                VStack(spacing: 6) {
                    Image(systemName: activeStep.maneuver.symbolName)
                        .font(.system(size: 42, weight: .bold))
                        .foregroundColor(.white)
                    Text(formatShortDistance(distanceToNextTurnMeters))
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .foregroundColor(.green)
                    Text(activeStep.streetName.isEmpty ? activeStep.instruction : activeStep.streetName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
            } else {
                // Chế độ Dẫn đường trực tiếp đầy đủ
                WatchMapCanvasView(
                    tileProvider: tileProvider,
                    center: $mapCenter,
                    zoomLevel: $zoomLevel,
                    theme: theme,
                    userLocation: locationManager.currentCoordinate,
                    userHeading: locationManager.headingDegrees,
                    routePolyline: route.polyline,
                    destination: route.destination,
                    interactive: true
                )
                .ignoresSafeArea()

                VStack {
                    // Thẻ chỉ dẫn ngã rẽ trên đỉnh
                    HStack(spacing: 8) {
                        Image(systemName: activeStep.maneuver.symbolName)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(formatShortDistance(distanceToNextTurnMeters))
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                            Text(activeStep.instruction)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.84))
                    .cornerRadius(12)
                    .padding(.horizontal, 4)

                    Spacer()

                    // Thanh điều khiển đáy: Tốc độ / ETA / Loa / Đọc lại / Kết thúc
                    HStack(spacing: 6) {
                        Button {
                            isMuted.toggle()
                            VietnameseVoiceGuide.shared.isMuted = isMuted
                        } label: {
                            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 12))
                                .padding(7)
                                .background(Color.black.opacity(0.8))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            announceCurrentStep()
                        } label: {
                            VStack(spacing: 0) {
                                Text(route.formattedDuration)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.green)
                                Text("\(Int(locationManager.speedKmh)) km/h")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.8))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)

                        Button {
                            stopAndExit()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .padding(7)
                                .background(Color.red.opacity(0.9))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 2)
                }
            }
        }
        .onAppear {
            locationManager.setNavigationBackgroundMode(true)
            announceCurrentStep()
        }
        .onDisappear {
            locationManager.setNavigationBackgroundMode(false)
            VietnameseVoiceGuide.shared.stop()
        }
        .onChange(of: locationManager.currentCoordinate.latitude) { _, _ in
            handleLocationTick()
        }
    }

    private func handleLocationTick() {
        mapCenter = locationManager.currentCoordinate
        let dist = distanceToNextTurnMeters

        if dist <= 150 && lastAnnouncedStep != currentStepIndex {
            lastAnnouncedStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            VietnameseVoiceGuide.shared.speak("Sau \(Int(dist)) mét, \(activeStep.instruction)")
        }

        if dist <= 35 && lastFinalAlertStep != currentStepIndex {
            lastFinalAlertStep = currentStepIndex
            HapticTurnEngine.shared.play(for: activeStep.maneuver)
            if currentStepIndex + 1 < route.steps.count {
                currentStepIndex += 1
                announceCurrentStep()
            }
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
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        let rounded = max(10, Int((meters / 10.0).rounded()) * 10)
        return "\(rounded) m"
    }
}
