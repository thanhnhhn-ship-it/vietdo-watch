import SwiftUI
import CoreLocation
import UIKit

/// Bề mặt bản đồ Việt Nam tương tác 60fps bằng SwiftUI Canvas + Digital Crown Zoom + kéo thả tự do.
public struct WatchMapCanvasView: View {
    @ObservedObject var tileProvider: VietnamTileProvider
    @Binding var center: CLLocationCoordinate2D
    @Binding var zoomLevel: Double
    var theme: MapTheme
    var userLocation: CLLocationCoordinate2D?
    var userHeading: Double
    var routePolyline: [RouteCoordinate]
    var destination: VietnamPlace?
    var interactive: Bool

    @State private var dragOffset: CGSize = .zero

    public init(
        tileProvider: VietnamTileProvider,
        center: Binding<CLLocationCoordinate2D>,
        zoomLevel: Binding<Double>,
        theme: MapTheme,
        userLocation: CLLocationCoordinate2D? = nil,
        userHeading: Double = 0,
        routePolyline: [RouteCoordinate] = [],
        destination: VietnamPlace? = nil,
        interactive: Bool = true
    ) {
        self.tileProvider = tileProvider
        self._center = center
        self._zoomLevel = zoomLevel
        self.theme = theme
        self.userLocation = userLocation
        self.userHeading = userHeading
        self.routePolyline = routePolyline
        self.destination = destination
        self.interactive = interactive
    }

    public var body: some View {
        let _ = tileProvider.tileRevision // Buộc Canvas vẽ lại mỗi khi mảnh bản đồ mới tải xong

        Canvas { context, size in
            let clampedZoom = min(max(zoomLevel, 4.5), 18.0)
            let tileZ = Int(floor(clampedZoom))
            let scaleFactor = pow(2.0, clampedZoom - Double(tileZ))
            let renderedTileSize = WebMercator.tileSize * scaleFactor

            let centerWorld = WebMercator.worldPoint(for: center, zoom: clampedZoom)
            let originX = Double(centerWorld.x) - Double(size.width) / 2.0 - Double(dragOffset.width)
            let originY = Double(centerWorld.y) - Double(size.height) / 2.0 - Double(dragOffset.height)

            // 1. Nền bản đồ tiết kiệm pin OLED
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(theme == .standardDay ? Color(white: 0.92) : Color.black)
            )

            // 2. Vẽ lưới mảnh bản đồ (Tiles) cắt đúng khung hình Watch
            let minTX = Int(floor(originX / renderedTileSize))
            let maxTX = Int(floor((originX + Double(size.width)) / renderedTileSize))
            let minTY = Int(floor(originY / renderedTileSize))
            let maxTY = Int(floor((originY + Double(size.height)) / renderedTileSize))

            for tx in minTX...maxTX {
                for ty in minTY...maxTY {
                    let rect = CGRect(
                        x: Double(tx) * renderedTileSize - originX,
                        y: Double(ty) * renderedTileSize - originY,
                        width: renderedTileSize + 0.6,
                        height: renderedTileSize + 0.6
                    )
                    if let uiImage = tileProvider.tileImage(z: tileZ, x: tx, y: ty, theme: theme) {
                        context.draw(Image(uiImage: uiImage), in: rect)
                    } else {
                        // Lưới mờ giữ nhịp thị giác trong khi tải tile
                        context.stroke(Path(rect), with: .color(Color.gray.opacity(0.15)), lineWidth: 0.5)
                    }
                }
            }

            func screenPoint(for coord: CLLocationCoordinate2D) -> CGPoint {
                let wp = WebMercator.worldPoint(for: coord, zoom: clampedZoom)
                return CGPoint(x: Double(wp.x) - originX, y: Double(wp.y) - originY)
            }

            // 3. Lớp nhãn chủ quyền Biển Đảo Việt Nam (Hoàng Sa, Trường Sa, Biển Đông)
            for label in SovereigntyLabel.vietnamOfficialLabels {
                guard clampedZoom >= label.minZoom && clampedZoom <= label.maxZoom else { continue }
                let pt = screenPoint(for: label.coordinate)
                guard pt.x >= -60 && pt.x <= size.width + 60 && pt.y >= -30 && pt.y <= size.height + 30 else { continue }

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

            // 4. Vẽ tuyến đường dẫn đường (Polyline)
            if routePolyline.count >= 2 {
                var path = Path()
                for (index, rc) in routePolyline.enumerated() {
                    let p = screenPoint(for: rc.clLocation)
                    if index == 0 {
                        path.move(to: p)
                    } else {
                        path.addLine(to: p)
                    }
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

            // 5. Ghim điểm đến (Đỏ nổi bật)
            if let dest = destination {
                let p = screenPoint(for: dest.coordinate)
                let pinRect = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                context.fill(Path(ellipseIn: pinRect), with: .color(.red))
                context.stroke(Path(ellipseIn: pinRect), with: .color(.white), lineWidth: 2)
            }

            // 6. Chấm GPS người dùng + chùm hướng di chuyển
            if let userLoc = userLocation {
                let p = screenPoint(for: userLoc)
                let pulseRect = CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)
                context.fill(Path(ellipseIn: pulseRect), with: .color(Color.blue.opacity(0.28)))

                let dotRect = CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)
                context.fill(Path(ellipseIn: dotRect), with: .color(Color.blue))
                context.stroke(Path(ellipseIn: dotRect), with: .color(Color.white), lineWidth: 2)
            }
        }
        .gesture(
            DragGesture()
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
