import SwiftUI
import CoreLocation
import MapKit
import UIKit

/// Bề mặt bản đồ Việt Nam động cơ kép cho Apple Watch:
/// 1. Bản đồ Vector gốc (watchOS 10+ MapKit): Hiển thị tức thì 60fps, đầy đủ đường phố VN, tuyến đường & nhãn Hoàng Sa - Trường Sa.
/// 2. Bản đồ mảnh tùy biến (OSM / Ban đêm OLED / Vệ tinh / Offline PMTiles): Đã tối ưu vẽ lại tức thì trên watchOS.
public struct WatchMapCanvasView: View {
    @ObservedObject var tileProvider: VietnamTileProvider
    @Binding var center: CLLocationCoordinate2D
    @Binding var zoomLevel: Double
    var theme: MapTheme
    var userLocation: CLLocationCoordinate2D?
    var userHeading: Double
    var routePolyline: [RouteCoordinate]
    var breadcrumbTrail: [RouteCoordinate]
    var roadAlerts: [WatchRoadAlert]
    var destination: VietnamPlace?
    var interactive: Bool
    var is3DMode: Bool

    @State private var dragOffset: CGSize = .zero
    @State private var cameraPosition: MapCameraPosition
    @State private var isSyncingFromMap: Bool = false

    public init(
        tileProvider: VietnamTileProvider,
        center: Binding<CLLocationCoordinate2D>,
        zoomLevel: Binding<Double>,
        theme: MapTheme,
        userLocation: CLLocationCoordinate2D? = nil,
        userHeading: Double = 0,
        routePolyline: [RouteCoordinate] = [],
        breadcrumbTrail: [RouteCoordinate] = [],
        roadAlerts: [WatchRoadAlert] = [],
        destination: VietnamPlace? = nil,
        interactive: Bool = true,
        is3DMode: Bool = true
    ) {
        self.tileProvider = tileProvider
        self._center = center
        self._zoomLevel = zoomLevel
        self.theme = theme
        self.userLocation = userLocation
        self.userHeading = userHeading
        self.routePolyline = routePolyline
        self.breadcrumbTrail = breadcrumbTrail
        self.roadAlerts = roadAlerts
        self.destination = destination
        self.interactive = interactive
        self.is3DMode = is3DMode
        self._cameraPosition = State(
            initialValue: .camera(Self.camera3D(for: center.wrappedValue, zoom: zoomLevel.wrappedValue, heading: userHeading, is3D: is3DMode))
        )
    }

    public var body: some View {
        if theme == .vectorNative {
            nativeVectorMapView
        } else {
            customTileMapView
                .rotation3DEffect(
                    .degrees(is3DMode ? 24 : 0),
                    axis: (x: 1, y: 0, z: 0),
                    perspective: 0.55
                )
                .scaleEffect(is3DMode ? 1.16 : 1.0)
                .animation(.easeInOut(duration: 0.32), value: is3DMode)
        }
    }

    // MARK: - Động cơ 1: Bản đồ Vector 3D gốc watchOS 10+ (Tòa nhà 3D nổi khối, Vệt Backtrack & Biển báo QCVN 41)
    private var nativeVectorMapView: some View {
        Map(position: $cameraPosition) {
            UserAnnotation()

            // Vệt hành trình Backtrack đã đi (Xanh ngọc nổi bật kiểu WorkOutDoors / Apple Watch Ultra)
            if breadcrumbTrail.count >= 2 {
                MapPolyline(coordinates: breadcrumbTrail.map(\.clLocation))
                    .stroke(Color(red: 0.16, green: 0.88, blue: 0.58).opacity(0.85), lineWidth: 3.5)
            }

            if routePolyline.count >= 2 {
                MapPolyline(coordinates: routePolyline.map(\.clLocation))
                    .stroke(Color(red: 0.96, green: 0.77, blue: 0.19).opacity(0.45), lineWidth: 8.5)
                MapPolyline(coordinates: routePolyline.map(\.clLocation))
                    .stroke(Color(red: 0.82, green: 0.14, blue: 0.14), lineWidth: 4.5)
            }

            // Các điểm Camera AI / Biển báo nguy hiểm QCVN 41 gần nhất (giới hạn 8 điểm để giữ 60fps trên Watch)
            ForEach(Array(roadAlerts.prefix(8))) { alert in
                Annotation("", coordinate: alert.coordinate) {
                    Text(alert.signCode)
                        .font(.system(size: 7.5, weight: .black))
                        .foregroundColor(alert.kind == "camera" || alert.kind == "no_motorbike" ? .yellow : .black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(alert.kind == "camera" || alert.kind == "no_motorbike" ? Color.red : Color.yellow)
                        .clipShape(Capsule())
                }
            }

            if let dest = destination {
                Annotation(dest.name, coordinate: dest.coordinate) {
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.76, green: 0.11, blue: 0.11))
                            .frame(width: 17, height: 17)
                        Circle()
                            .stroke(Color(red: 0.99, green: 0.88, blue: 0.28), lineWidth: 2)
                            .frame(width: 17, height: 17)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
                }
            }

            // Nhãn chủ quyền Quần đảo Hoàng Sa & Quần đảo Trường Sa (Việt Nam)
            ForEach(SovereigntyLabel.vietnamOfficialLabels.filter(\.isArchipelago)) { label in
                Annotation("", coordinate: label.coordinate) {
                    VStack(spacing: 1) {
                        Circle()
                            .fill(Color.red)
                            .overlay(Circle().stroke(Color.yellow, lineWidth: 1))
                            .frame(width: 7, height: 7)
                        Text(label.title)
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.yellow)
                            .padding(.horizontal, 3)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(3)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: is3DMode ? .realistic : .flat))
        .onMapCameraChange(frequency: .onEnd) { context in
            isSyncingFromMap = true
            center = context.region.center
            let delta = max(0.0005, context.region.span.latitudeDelta)
            zoomLevel = min(max(log2(360.0 / delta), 4.8), 18.0)
            DispatchQueue.main.async { isSyncingFromMap = false }
        }
        .onChange(of: center.latitude) { _, _ in
            guard !isSyncingFromMap else { return }
            cameraPosition = .camera(Self.camera3D(for: center, zoom: zoomLevel, heading: userHeading, is3D: is3DMode))
        }
        .onChange(of: center.longitude) { _, _ in
            guard !isSyncingFromMap else { return }
            cameraPosition = .camera(Self.camera3D(for: center, zoom: zoomLevel, heading: userHeading, is3D: is3DMode))
        }
        .onChange(of: zoomLevel) { _, newZoom in
            guard !isSyncingFromMap else { return }
            cameraPosition = .camera(Self.camera3D(for: center, zoom: newZoom, heading: userHeading, is3D: is3DMode))
        }
        .onChange(of: is3DMode) { _, new3D in
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = .camera(Self.camera3D(for: center, zoom: zoomLevel, heading: userHeading, is3D: new3D))
            }
        }
    }

    private static func camera3D(
        for center: CLLocationCoordinate2D,
        zoom: Double,
        heading: Double,
        is3D: Bool
    ) -> MapCamera {
        let clampedZoom = min(max(zoom, 4.8), 18.0)
        let distance = max(160.0, 46_000_000.0 / pow(2.0, clampedZoom))
        return MapCamera(
            centerCoordinate: center,
            distance: distance,
            heading: is3D ? heading : 0,
            pitch: is3D ? 56.0 : 0.0
        )
    }

    // MARK: - Động cơ 2: Bản đồ Mảnh Tùy Biến (OSM / Ban đêm OLED / Vệ tinh / Offline PMTiles)
    private var customTileMapView: some View {
        GeometryReader { geo in
            let revision = tileProvider.tileRevision
            let size = geo.size

            ZStack {
                Canvas { context, canvasSize in
                    // BẮT BUỘC đọc revision bên trong closure để SwiftUI watchOS vẽ lại ngay khi tile tải xong
                    _ = revision

                    let clampedZoom = min(max(zoomLevel, 4.8), 18.0)
                    let tileZ = Int(floor(clampedZoom))
                    let scaleFactor = pow(2.0, clampedZoom - Double(tileZ))
                    let renderedTileSize = WebMercator.tileSize * scaleFactor

                    let centerWorld = WebMercator.worldPoint(for: center, zoom: clampedZoom)
                    let originX = Double(centerWorld.x) - Double(canvasSize.width) / 2.0 - Double(dragOffset.width)
                    let originY = Double(centerWorld.y) - Double(canvasSize.height) / 2.0 - Double(dragOffset.height)

                    context.fill(
                        Path(CGRect(origin: .zero, size: canvasSize)),
                        with: .color(theme == .standardDay ? Color(white: 0.90) : Color.black)
                    )

                    let minTX = Int(floor(originX / renderedTileSize))
                    let maxTX = Int(floor((originX + Double(canvasSize.width)) / renderedTileSize))
                    let minTY = Int(floor(originY / renderedTileSize))
                    let maxTY = Int(floor((originY + Double(canvasSize.height)) / renderedTileSize))

                    for tx in minTX...maxTX {
                        for ty in minTY...maxTY {
                            let rect = CGRect(
                                x: Double(tx) * renderedTileSize - originX,
                                y: Double(ty) * renderedTileSize - originY,
                                width: renderedTileSize + 0.6,
                                height: renderedTileSize + 0.6
                            )
                            if let uiImage = tileProvider.cachedTileImage(z: tileZ, x: tx, y: ty, theme: theme) {
                                context.draw(Image(uiImage: uiImage), in: rect)
                            } else {
                                context.stroke(Path(rect), with: .color(Color.gray.opacity(0.22)), lineWidth: 0.5)
                            }
                        }
                    }

                    func screenPoint(for coord: CLLocationCoordinate2D) -> CGPoint {
                        let wp = WebMercator.worldPoint(for: coord, zoom: clampedZoom)
                        return CGPoint(x: Double(wp.x) - originX, y: Double(wp.y) - originY)
                    }

                    // Nhãn chủ quyền Biển Đảo Việt Nam
                    for label in SovereigntyLabel.vietnamOfficialLabels {
                        guard clampedZoom >= label.minZoom && clampedZoom <= label.maxZoom else { continue }
                        let pt = screenPoint(for: label.coordinate)
                        guard pt.x >= -60 && pt.x <= canvasSize.width + 60 && pt.y >= -30 && pt.y <= canvasSize.height + 30 else { continue }

                        if label.isArchipelago {
                            let dotRect = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                            context.fill(Path(ellipseIn: dotRect), with: .color(.red))
                            context.stroke(Path(ellipseIn: dotRect), with: .color(.yellow), lineWidth: 1)
                        }

                        let textColor: Color = theme == .standardDay
                            ? (label.isArchipelago ? Color(red: 0.72, green: 0.05, blue: 0.05) : Color.blue.opacity(0.75))
                            : (label.isArchipelago ? Color.yellow : Color.cyan.opacity(0.7))

                        let titleText = Text(label.title)
                            .font(.system(size: label.isArchipelago ? 9.5 : 10, weight: .bold))
                            .foregroundColor(textColor)
                        context.draw(titleText, at: CGPoint(x: pt.x, y: pt.y + (label.isArchipelago ? 11 : 0)))

                        if !label.subtitle.isEmpty {
                            let subText = Text(label.subtitle)
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(textColor.opacity(0.9))
                            context.draw(subText, at: CGPoint(x: pt.x, y: pt.y + 20))
                        }
                    }

                    // Tuyến đường dẫn đường (Polyline)
                    if routePolyline.count >= 2 {
                        var path = Path()
                        for (index, rc) in routePolyline.enumerated() {
                            let p = screenPoint(for: rc.clLocation)
                            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        context.stroke(
                            path,
                            with: .color(Color.blue.opacity(0.35)),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)
                        )
                        context.stroke(
                            path,
                            with: .color(Color.cyan),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Ghim điểm đến
                    if let dest = destination {
                        let p = screenPoint(for: dest.coordinate)
                        let pinRect = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                        context.fill(Path(ellipseIn: pinRect), with: .color(.red))
                        context.stroke(Path(ellipseIn: pinRect), with: .color(.white), lineWidth: 2)
                    }

                    // Vị trí GPS người dùng
                    if let userLoc = userLocation {
                        let p = screenPoint(for: userLoc)
                        let pulseRect = CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)
                        context.fill(Path(ellipseIn: pulseRect), with: .color(Color.blue.opacity(0.28)))

                        let dotRect = CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)
                        context.fill(Path(ellipseIn: dotRect), with: .color(Color.blue))
                        context.stroke(Path(ellipseIn: dotRect), with: .color(Color.white), lineWidth: 2)
                    }
                }
                .id(revision)

                if tileProvider.isLoadingTiles {
                    VStack {
                        Spacer()
                        Text("Đang tải bản đồ...")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(6)
                            .padding(.bottom, 26)
                    }
                }
            }
            .onAppear { triggerPrefetch(canvasSize: size) }
            .onChange(of: center.latitude) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: center.longitude) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: zoomLevel) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: theme) { _, _ in triggerPrefetch(canvasSize: size) }
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { value in
                        guard interactive else { return }
                        dragOffset = value.translation
                    }
                    .onEnded { value in
                        guard interactive else { return }
                        let currentWorld = WebMercator.worldPoint(for: center, zoom: zoomLevel)
                        let newWorld = CGPoint(
                            x: currentWorld.x - value.translation.width,
                            y: currentWorld.y - value.translation.height
                        )
                        center = WebMercator.coordinate(for: newWorld, zoom: zoomLevel)
                        dragOffset = .zero
                        triggerPrefetch(canvasSize: size)
                    }
            )
            .focusable(interactive)
            .digitalCrownRotation(
                $zoomLevel,
                from: 4.8,
                through: 18.0,
                by: 0.25,
                sensitivity: .medium,
                isContinuous: false,
                isHapticFeedbackEnabled: true
            )
        }
    }

    private func triggerPrefetch(canvasSize: CGSize) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        let clampedZoom = min(max(zoomLevel, 4.8), 18.0)
        let tileZ = Int(floor(clampedZoom))
        let scaleFactor = pow(2.0, clampedZoom - Double(tileZ))
        let renderedTileSize = WebMercator.tileSize * scaleFactor

        let centerWorld = WebMercator.worldPoint(for: center, zoom: clampedZoom)
        let originX = Double(centerWorld.x) - Double(canvasSize.width) / 2.0
        let originY = Double(centerWorld.y) - Double(canvasSize.height) / 2.0

        let minTX = Int(floor(originX / renderedTileSize)) - 1
        let maxTX = Int(floor((originX + Double(canvasSize.width)) / renderedTileSize)) + 1
        let minTY = Int(floor(originY / renderedTileSize)) - 1
        let maxTY = Int(floor((originY + Double(canvasSize.height)) / renderedTileSize)) + 1

        tileProvider.prefetchTiles(z: tileZ, minX: minTX, maxX: maxTX, minY: minTY, maxY: maxTY, theme: theme)
    }

    private static func region(for center: CLLocationCoordinate2D, zoom: Double) -> MKCoordinateRegion {
        let delta = max(0.001, 360.0 / pow(2.0, zoom))
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
        )
    }
}
