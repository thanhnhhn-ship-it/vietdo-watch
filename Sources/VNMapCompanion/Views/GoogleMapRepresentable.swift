import SwiftUI
import CoreLocation
import MapKit
import UIKit
#if canImport(GoogleMaps)
import GoogleMaps
#endif

// MARK: - 1. Google Maps SDK for iOS (GMSMapView)

#if canImport(GoogleMaps)
struct GoogleMapRepresentable: UIViewRepresentable {
    let center: CLLocationCoordinate2D
    let zoom: Double
    let cameraRequestId: Int
    let settings: SyncedAppSettingsPayload
    let cloudMapID: String
    let places: [VietnamPlace]
    let selectedPlace: VietnamPlace?
    let homePlace: VietnamPlace?
    let workPlace: VietnamPlace?
    let activeRoute: ComputedRoute?
    let userLocation: CLLocationCoordinate2D?
    let userHeading: Double
    let isNavigating: Bool

    let onSelectPlace: (VietnamPlace) -> Void
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void
    let onCameraChanged: (CLLocationCoordinate2D, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        options.camera = GMSCameraPosition(
            latitude: center.latitude,
            longitude: center.longitude,
            zoom: Float(zoom)
        )
        let trimmedMapID = cloudMapID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedMapID.isEmpty {
            options.mapID = GMSMapID(identifier: trimmedMapID)
        }
        options.frame = .zero

        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        applyMapConfiguration(to: mapView)
        context.coordinator.lastCameraRequestId = cameraRequestId
        return mapView
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        context.coordinator.parent = self
        applyMapConfiguration(to: mapView)

        // Cập nhật camera khi có lệnh di chuyển rõ ràng hoặc đang bám GPS dẫn đường
        if isNavigating, let userLoc = userLocation {
            let navCamera = GMSCameraPosition(
                target: userLoc,
                zoom: Float(max(zoom, 17.0)),
                bearing: userHeading,
                viewingAngle: 45
            )
            mapView.animate(to: navCamera)
        } else if context.coordinator.lastCameraRequestId != cameraRequestId {
            context.coordinator.lastCameraRequestId = cameraRequestId
            let targetCam = GMSCameraPosition(
                latitude: center.latitude,
                longitude: center.longitude,
                zoom: Float(zoom)
            )
            mapView.animate(to: targetCam)
        }

        // Vẽ lại Markers & Polyline khi dữ liệu thay đổi
        let overlaySignature = makeOverlaySignature()
        if context.coordinator.lastOverlaySignature != overlaySignature {
            context.coordinator.lastOverlaySignature = overlaySignature
            rebuildOverlays(on: mapView, coordinator: context.coordinator)
        }
    }

    private func applyMapConfiguration(to mapView: GMSMapView) {
        switch settings.googleMapType {
        case .normal: mapView.mapType = .normal
        case .satellite: mapView.mapType = .satellite
        case .hybrid: mapView.mapType = .hybrid
        case .terrain: mapView.mapType = .terrain
        }

        switch settings.mapColorScheme {
        case .system: mapView.overrideUserInterfaceStyle = .unspecified
        case .light: mapView.overrideUserInterfaceStyle = .light
        case .dark: mapView.overrideUserInterfaceStyle = .dark
        }

        mapView.isTrafficEnabled = settings.showTrafficLayer
        mapView.isBuildingsEnabled = settings.show3DBuildings
        mapView.isMyLocationEnabled = true
        mapView.settings.compassButton = settings.showCompass
        mapView.settings.myLocationButton = false
        mapView.settings.scrollGestures = true
        mapView.settings.zoomGestures = true
        mapView.settings.tiltGestures = settings.enableTiltRotateGestures
        mapView.settings.rotateGestures = settings.enableTiltRotateGestures
        mapView.padding = UIEdgeInsets(top: 120, left: 0, bottom: 200, right: 0)
    }

    private func makeOverlaySignature() -> String {
        let placeIds = places.map(\.id).joined(separator: ",")
        let selectedId = selectedPlace?.id ?? "none"
        let homeId = homePlace.map { "\($0.latitude),\($0.longitude)" } ?? "none"
        let workId = workPlace.map { "\($0.latitude),\($0.longitude)" } ?? "none"
        let routeId = activeRoute?.id ?? "none"
        let mapIdKey = cloudMapID.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(placeIds)|\(selectedId)|\(homeId)|\(workId)|\(routeId)|\(mapIdKey)"
    }

    private func rebuildOverlays(on mapView: GMSMapView, coordinator: Coordinator) {
        mapView.clear()
        coordinator.markerPlaceLookup.removeAll()
        let useAdvanced = !cloudMapID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        func makeMarker(at coord: CLLocationCoordinate2D) -> GMSMarker {
            if useAdvanced {
                return GMSAdvancedMarker(position: coord)
            }
            return GMSMarker(position: coord)
        }

        // Nhà riêng
        if let home = homePlace {
            let marker = makeMarker(at: home.coordinate)
            marker.title = "Nhà riêng"
            marker.snippet = home.address
            marker.icon = GMSMarker.markerImage(with: .systemGreen)
            marker.map = mapView
            coordinator.markerPlaceLookup[ObjectIdentifier(marker)] = home
        }

        // Cơ quan
        if let work = workPlace {
            let marker = makeMarker(at: work.coordinate)
            marker.title = "Cơ quan"
            marker.snippet = work.address
            marker.icon = GMSMarker.markerImage(with: .systemBlue)
            marker.map = mapView
            coordinator.markerPlaceLookup[ObjectIdentifier(marker)] = work
        }

        // Kết quả tìm kiếm / POI quanh đây
        for place in places where place.id != selectedPlace?.id {
            let marker = makeMarker(at: place.coordinate)
            marker.title = place.name
            marker.snippet = place.address.isEmpty ? place.category : place.address
            marker.icon = GMSMarker.markerImage(with: .systemOrange)
            marker.map = mapView
            coordinator.markerPlaceLookup[ObjectIdentifier(marker)] = place
        }

        // Điểm đang chọn
        if let selected = selectedPlace {
            let marker = makeMarker(at: selected.coordinate)
            marker.title = selected.name
            marker.snippet = selected.address.isEmpty ? selected.category : selected.address
            marker.icon = GMSMarker.markerImage(with: .systemRed)
            marker.zIndex = 10
            marker.map = mapView
            coordinator.markerPlaceLookup[ObjectIdentifier(marker)] = selected
        }

        // Tuyến đường đang tính
        if let route = activeRoute, route.polyline.count >= 2 {
            let path = GMSMutablePath()
            var bounds = GMSCoordinateBounds()
            for pt in route.polyline {
                let c = pt.clLocation
                path.add(c)
                bounds = bounds.includingCoordinate(c)
            }

            let casing = GMSPolyline(path: path)
            casing.strokeWidth = 9.0
            casing.strokeColor = UIColor.systemBlue.withAlphaComponent(0.32)
            casing.geodesic = true
            casing.zIndex = 4
            casing.map = mapView

            let line = GMSPolyline(path: path)
            line.strokeWidth = 5.5
            line.strokeColor = UIColor.systemBlue
            line.geodesic = true
            line.zIndex = 5
            line.map = mapView

            if !isNavigating && coordinator.lastFittedRouteId != route.id {
                coordinator.lastFittedRouteId = route.id
                let update = GMSCameraUpdate.fit(bounds, withPadding: 64)
                mapView.animate(with: update)
            }
        }
    }

    final class Coordinator: NSObject, GMSMapViewDelegate {
        var parent: GoogleMapRepresentable
        var lastCameraRequestId: Int = -1
        var lastOverlaySignature: String = ""
        var lastFittedRouteId: String?
        var markerPlaceLookup: [ObjectIdentifier: VietnamPlace] = [:]

        init(_ parent: GoogleMapRepresentable) {
            self.parent = parent
        }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            parent.onCameraChanged(position.target, Double(position.zoom))
        }

        func mapView(_ mapView: GMSMapView, didTap marker: GMSMarker) -> Bool {
            if let place = markerPlaceLookup[ObjectIdentifier(marker)] {
                parent.onSelectPlace(place)
                return false
            }
            return false
        }

        func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
            parent.onTapCoordinate(coordinate)
        }

        func mapView(_ mapView: GMSMapView, didLongPressAt coordinate: CLLocationCoordinate2D) {
            parent.onTapCoordinate(coordinate)
        }

        func mapView(_ mapView: GMSMapView, didTapPOIWithPlaceID placeID: String, name: String, location: CLLocationCoordinate2D) {
            let cleanName = name.replacingOccurrences(of: "\n", with: " ")
            let tapped = VietnamPlace(
                id: "gmp-\(placeID)",
                name: cleanName,
                category: "Địa điểm Google Maps",
                address: String(format: "%.5f, %.5f", location.latitude, location.longitude),
                latitude: location.latitude,
                longitude: location.longitude
            )
            parent.onSelectPlace(tapped)
        }
    }
}
#endif

// MARK: - 2. Apple MapKit Native Vector Map cho iPhone (Chạy mượt ngay cả khi chưa nhập Google API Key)

struct PhoneAppleMapView: View {
    let center: CLLocationCoordinate2D
    let zoom: Double
    let cameraRequestId: Int
    let settings: SyncedAppSettingsPayload
    let places: [VietnamPlace]
    let selectedPlace: VietnamPlace?
    let homePlace: VietnamPlace?
    let workPlace: VietnamPlace?
    let activeRoute: ComputedRoute?
    let userLocation: CLLocationCoordinate2D?
    let isNavigating: Bool

    let onSelectPlace: (VietnamPlace) -> Void
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void
    let onCameraChanged: (CLLocationCoordinate2D, Double) -> Void

    @State private var cameraPosition: MapCameraPosition
    @State private var lastFittedRouteId: String?

    init(
        center: CLLocationCoordinate2D,
        zoom: Double,
        cameraRequestId: Int,
        settings: SyncedAppSettingsPayload,
        places: [VietnamPlace],
        selectedPlace: VietnamPlace?,
        homePlace: VietnamPlace?,
        workPlace: VietnamPlace?,
        activeRoute: ComputedRoute?,
        userLocation: CLLocationCoordinate2D?,
        isNavigating: Bool,
        onSelectPlace: @escaping (VietnamPlace) -> Void,
        onTapCoordinate: @escaping (CLLocationCoordinate2D) -> Void,
        onCameraChanged: @escaping (CLLocationCoordinate2D, Double) -> Void
    ) {
        self.center = center
        self.zoom = zoom
        self.cameraRequestId = cameraRequestId
        self.settings = settings
        self.places = places
        self.selectedPlace = selectedPlace
        self.homePlace = homePlace
        self.workPlace = workPlace
        self.activeRoute = activeRoute
        self.userLocation = userLocation
        self.isNavigating = isNavigating
        self.onSelectPlace = onSelectPlace
        self.onTapCoordinate = onTapCoordinate
        self.onCameraChanged = onCameraChanged
        self._cameraPosition = State(
            initialValue: .camera(Self.camera3D(for: center, zoom: zoom, is3D: settings.show3DBuildings, isNavigating: isNavigating))
        )
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                UserAnnotation()

                if let route = activeRoute, route.polyline.count >= 2 {
                    MapPolyline(coordinates: route.polyline.map(\.clLocation))
                        .stroke(Color(red: 0.96, green: 0.77, blue: 0.19).opacity(0.45), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: route.polyline.map(\.clLocation))
                        .stroke(Color(red: 0.78, green: 0.12, blue: 0.12), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }

                if let home = homePlace {
                    Annotation("Nhà riêng", coordinate: home.coordinate) {
                        Button { onSelectPlace(home) } label: {
                            Image(systemName: "house.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white, .green)
                                .shadow(radius: 3)
                        }
                    }
                }

                if let work = workPlace {
                    Annotation("Cơ quan", coordinate: work.coordinate) {
                        Button { onSelectPlace(work) } label: {
                            Image(systemName: "building.2.crop.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white, Color(red: 0.06, green: 0.46, blue: 0.43))
                                .shadow(radius: 3)
                        }
                    }
                }

                ForEach(places) { place in
                    if place.id != selectedPlace?.id {
                        Annotation(place.name, coordinate: place.coordinate) {
                            Button { onSelectPlace(place) } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color.orange)
                                        .frame(width: 24, height: 24)
                                    Image(systemName: "mappin")
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                }
                                .shadow(radius: 2)
                            }
                        }
                    }
                }

                if let selected = selectedPlace {
                    Annotation(selected.name, coordinate: selected.coordinate) {
                        VStack(spacing: 2) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(Color(red: 0.99, green: 0.88, blue: 0.28), Color(red: 0.73, green: 0.11, blue: 0.11))
                                .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
                        }
                    }
                }

                if settings.showSovereigntyLabels {
                    ForEach(SovereigntyLabel.vietnamOfficialLabels.filter(\.isArchipelago)) { label in
                        Annotation("", coordinate: label.coordinate) {
                            VStack(spacing: 2) {
                                Circle()
                                    .fill(Color.red)
                                    .overlay(Circle().stroke(Color.yellow, lineWidth: 1.5))
                                    .frame(width: 9, height: 9)
                                Text(label.title)
                                    .font(.caption2.bold())
                                    .foregroundColor(.yellow)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.76))
                                    .cornerRadius(4)
                            }
                        }
                    }
                }
            }
            .mapStyle(resolvedMapStyle)
            .mapControls {
                if settings.showCompass {
                    MapCompass()
                }
                MapScaleView()
            }
            .onTapGesture { screenPoint in
                if let coord = proxy.convert(screenPoint, from: .local) {
                    onTapCoordinate(coord)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                let delta = max(0.0005, context.region.span.latitudeDelta)
                let computedZoom = min(max(log2(360.0 / delta), 4.8), 18.5)
                onCameraChanged(context.region.center, computedZoom)
            }
            .onChange(of: cameraRequestId) { _, _ in
                withAnimation(.easeInOut(duration: 0.42)) {
                    cameraPosition = .camera(Self.camera3D(for: center, zoom: zoom, is3D: settings.show3DBuildings, isNavigating: isNavigating))
                }
            }
            .onChange(of: settings.show3DBuildings) { _, enabled3D in
                withAnimation(.easeInOut(duration: 0.45)) {
                    cameraPosition = .camera(Self.camera3D(for: center, zoom: zoom, is3D: enabled3D, isNavigating: isNavigating))
                }
            }
            .onChange(of: activeRoute?.id) { _, newId in
                guard let route = activeRoute, route.polyline.count >= 2, newId != lastFittedRouteId else { return }
                lastFittedRouteId = newId
                withAnimation(.easeInOut(duration: 0.45)) {
                    cameraPosition = .region(Self.boundingRegion(for: route.polyline))
                }
            }
            .onChange(of: userLocation?.latitude) { _, _ in
                if isNavigating, let loc = userLocation {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        cameraPosition = .camera(Self.camera3D(for: loc, zoom: max(zoom, 17.0), is3D: true, isNavigating: true))
                    }
                }
            }
        }
    }

    private var resolvedMapStyle: MapStyle {
        let elevation: MapStyle.Elevation = settings.show3DBuildings ? .realistic : .flat
        switch settings.googleMapType {
        case .normal:
            return .standard(elevation: elevation, showsTraffic: settings.showTrafficLayer)
        case .satellite:
            return .imagery(elevation: elevation)
        case .hybrid:
            return .hybrid(elevation: elevation, showsTraffic: settings.showTrafficLayer)
        case .terrain:
            return .standard(elevation: .realistic, showsTraffic: settings.showTrafficLayer)
        }
    }

    private static func camera3D(
        for center: CLLocationCoordinate2D,
        zoom: Double,
        is3D: Bool,
        isNavigating: Bool
    ) -> MapCamera {
        let clampedZoom = min(max(zoom, 4.8), 18.5)
        let distance = max(180.0, 48_000_000.0 / pow(2.0, clampedZoom))
        let pitch: Double = is3D ? (isNavigating ? 64.0 : 56.0) : 0.0
        return MapCamera(centerCoordinate: center, distance: distance, heading: 0, pitch: pitch)
    }

    private static func region(for center: CLLocationCoordinate2D, zoom: Double) -> MKCoordinateRegion {
        let delta = max(0.001, 360.0 / pow(2.0, zoom))
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
        )
    }

    private static func boundingRegion(for coords: [RouteCoordinate]) -> MKCoordinateRegion {
        let lats = coords.map(\.lat)
        let lons = coords.map(\.lon)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else {
            return region(for: WebMercator.defaultCenter, zoom: 14)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2.0, longitude: (minLon + maxLon) / 2.0)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.008, (maxLat - minLat) * 1.45),
            longitudeDelta: max(0.008, (maxLon - minLon) * 1.45)
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}

// MARK: - 3. Bản đồ Mảnh OSM / Offline PMTiles cho iPhone

struct PhoneOSMCanvasMapView: View {
    @ObservedObject var tileProvider: VietnamTileProvider
    @Binding var center: CLLocationCoordinate2D
    @Binding var zoom: Double
    let settings: SyncedAppSettingsPayload
    let selectedPlace: VietnamPlace?
    let activeRoute: ComputedRoute?
    let userLocation: CLLocationCoordinate2D?
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var pinchStartZoom: Double?

    private var tileTheme: MapTheme {
        switch settings.googleMapType {
        case .satellite, .hybrid:
            return .satellite
        case .normal, .terrain:
            return settings.mapColorScheme == .dark ? .darkOLED : .standardDay
        }
    }

    var body: some View {
        GeometryReader { geo in
            let revision = tileProvider.tileRevision
            let size = geo.size

            ZStack {
                Canvas { context, canvasSize in
                    _ = revision
                    let clampedZoom = min(max(zoom, 4.8), 18.0)
                    let tileZ = Int(floor(clampedZoom))
                    let scaleFactor = pow(2.0, clampedZoom - Double(tileZ))
                    let renderedTileSize = WebMercator.tileSize * scaleFactor

                    let centerWorld = WebMercator.worldPoint(for: center, zoom: clampedZoom)
                    let originX = Double(centerWorld.x) - Double(canvasSize.width) / 2.0 - Double(dragOffset.width)
                    let originY = Double(centerWorld.y) - Double(canvasSize.height) / 2.0 - Double(dragOffset.height)

                    context.fill(
                        Path(CGRect(origin: .zero, size: canvasSize)),
                        with: .color(tileTheme == .standardDay ? Color(white: 0.92) : Color.black)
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
                            if let uiImage = tileProvider.cachedTileImage(z: tileZ, x: tx, y: ty, theme: tileTheme) {
                                context.draw(Image(uiImage: uiImage), in: rect)
                            } else {
                                context.stroke(Path(rect), with: .color(Color.gray.opacity(0.2)), lineWidth: 0.5)
                            }
                        }
                    }

                    func screenPoint(for coord: CLLocationCoordinate2D) -> CGPoint {
                        let wp = WebMercator.worldPoint(for: coord, zoom: clampedZoom)
                        return CGPoint(x: Double(wp.x) - originX, y: Double(wp.y) - originY)
                    }

                    if settings.showSovereigntyLabels {
                        for label in SovereigntyLabel.vietnamOfficialLabels {
                            guard clampedZoom >= label.minZoom && clampedZoom <= label.maxZoom else { continue }
                            let pt = screenPoint(for: label.coordinate)
                            if label.isArchipelago {
                                let dotRect = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                                context.fill(Path(ellipseIn: dotRect), with: .color(.red))
                                context.stroke(Path(ellipseIn: dotRect), with: .color(.yellow), lineWidth: 1.5)
                            }
                            let textColor: Color = tileTheme == .standardDay
                                ? (label.isArchipelago ? Color(red: 0.72, green: 0.05, blue: 0.05) : Color.blue.opacity(0.75))
                                : (label.isArchipelago ? Color.yellow : Color.cyan.opacity(0.8))
                            let titleText = Text(label.title).font(.caption.bold()).foregroundColor(textColor)
                            context.draw(titleText, at: CGPoint(x: pt.x, y: pt.y + (label.isArchipelago ? 14 : 0)))
                        }
                    }

                    if let route = activeRoute, route.polyline.count >= 2 {
                        var path = Path()
                        for (index, rc) in route.polyline.enumerated() {
                            let p = screenPoint(for: rc.clLocation)
                            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        context.stroke(path, with: .color(Color.blue.opacity(0.35)), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                        context.stroke(path, with: .color(Color.blue), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }

                    if let dest = selectedPlace {
                        let p = screenPoint(for: dest.coordinate)
                        let pinRect = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)
                        context.fill(Path(ellipseIn: pinRect), with: .color(.red))
                        context.stroke(Path(ellipseIn: pinRect), with: .color(.white), lineWidth: 2.5)
                    }

                    if let userLoc = userLocation {
                        let p = screenPoint(for: userLoc)
                        let pulseRect = CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)
                        context.fill(Path(ellipseIn: pulseRect), with: .color(Color.blue.opacity(0.25)))
                        let dotRect = CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)
                        context.fill(Path(ellipseIn: dotRect), with: .color(Color.blue))
                        context.stroke(Path(ellipseIn: dotRect), with: .color(Color.white), lineWidth: 2.5)
                    }
                }
                .id(revision)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let clampedZoom = min(max(zoom, 4.8), 18.0)
                let centerWorld = WebMercator.worldPoint(for: center, zoom: clampedZoom)
                let originX = Double(centerWorld.x) - Double(size.width) / 2.0
                let originY = Double(centerWorld.y) - Double(size.height) / 2.0
                let tappedWorld = CGPoint(x: originX + Double(location.x), y: originY + Double(location.y))
                onTapCoordinate(WebMercator.coordinate(for: tappedWorld, zoom: clampedZoom))
            }
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        dragOffset = value.translation
                    }
                    .onEnded { value in
                        let currentWorld = WebMercator.worldPoint(for: center, zoom: zoom)
                        let newWorld = CGPoint(
                            x: currentWorld.x - value.translation.width,
                            y: currentWorld.y - value.translation.height
                        )
                        center = WebMercator.coordinate(for: newWorld, zoom: zoom)
                        dragOffset = .zero
                        triggerPrefetch(canvasSize: size)
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { scale in
                        if pinchStartZoom == nil { pinchStartZoom = zoom }
                        if let base = pinchStartZoom {
                            zoom = min(max(base + log2(Double(scale)), 4.8), 18.0)
                        }
                    }
                    .onEnded { _ in
                        pinchStartZoom = nil
                        triggerPrefetch(canvasSize: size)
                    }
            )
            .onAppear { triggerPrefetch(canvasSize: size) }
            .onChange(of: center.latitude) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: center.longitude) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: zoom) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: settings.googleMapType) { _, _ in triggerPrefetch(canvasSize: size) }
            .onChange(of: settings.mapColorScheme) { _, _ in triggerPrefetch(canvasSize: size) }
        }
    }

    private func triggerPrefetch(canvasSize: CGSize) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        let clampedZoom = min(max(zoom, 4.8), 18.0)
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

        tileProvider.prefetchTiles(z: tileZ, minX: minTX, maxX: maxTX, minY: minTY, maxY: maxTY, theme: tileTheme)
    }
}
