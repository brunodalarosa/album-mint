import AlbumMintCore
import AppKit
import MapKit
import SwiftUI

public enum AppFocusField: Hashable, Sendable {
    case sidebarPlaceSearch
    case expandedMapSearch
}

extension MKCoordinateRegion {
    static func framing(center: GeoCoordinate, radiusMeters: Double) -> MKCoordinateRegion {
        let clampedRadius = min(max(radiusMeters, PlaceFilter.minRadiusMeters), PlaceFilter.maxRadiusMeters)
        let spanMeters = max(clampedRadius * 3.1, 280.0)
        let latDelta = min(max(spanMeters / 111_320.0, 0.0018), 60.0)
        let cosLat = max(cos(center.latitude * .pi / 180.0), 0.2)
        let lonDelta = min(max(spanMeters / (111_320.0 * cosLat), 0.0018), 60.0)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}

// Maintain a margin around each map so pans can reveal markers before the next
// camera update. Longitude wraps at the antimeridian.
struct MapViewport: Equatable {
    let center: GeoCoordinate
    let latitudeSpan: Double
    let longitudeSpan: Double

    init(_ region: MKCoordinateRegion) {
        center = GeoCoordinate(latitude: region.center.latitude, longitude: region.center.longitude)
        latitudeSpan = region.span.latitudeDelta
        longitudeSpan = region.span.longitudeDelta
    }

    func contains(_ coordinate: GeoCoordinate, margin: Double = 1) -> Bool {
        let delta = abs(coordinate.longitude - center.longitude)
        return abs(coordinate.latitude - center.latitude) <= latitudeSpan * margin &&
            min(delta, 360 - delta) <= longitudeSpan * margin
    }

    func needsUpdate(for next: MapViewport) -> Bool {
        !contains(next.center, margin: 0.22) ||
            next.latitudeSpan > latitudeSpan * 1.4 || next.latitudeSpan < latitudeSpan * 0.7 ||
            next.longitudeSpan > longitudeSpan * 1.4 || next.longitudeSpan < longitudeSpan * 0.7
    }
}

// Attach double-click (drop pin), long-press (drop pin + grow radius), and stationary
// 1:1 pin dragging directly to the underlying MKMapView, plus a live GPU CAShapeLayer
// preview circle so dragging, long-press growth, and slider scrubs never stall MapKit
// overlay rendering or fight SwiftUI Annotation coordinate spaces.
final class MapGestureBridgeView: NSView, NSGestureRecognizerDelegate {
    var onDoubleClick: ((CLLocationCoordinate2D) -> Void)?
    var onPressBegan: ((CLLocationCoordinate2D) -> Void)?
    var onPressEnded: (() -> Void)?
    var onPinDragBegan: (() -> Void)?
    var onPinDragChanged: ((CLLocationCoordinate2D) -> Void)?
    var onPinDragEnded: (() -> Void)?

    var pinCoordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    var radiusMeters: Double = 1000
    var pinHitRadius: CGFloat = 24
    var isPlaceEnabled: Bool = false
    var showLiveCircle: Bool = false
    var circleLineWidth: CGFloat = 2.0
    var isLongPressActive: Bool = false

    private weak var attachedMapView: MKMapView?
    private var doubleClickRecognizer: NSClickGestureRecognizer?
    private var pressRecognizer: NSPressGestureRecognizer?
    private var disabledZoomRecognizers: [NSGestureRecognizer] = []
    private var eventMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var isDraggingPin = false
    private var grabOffset = CGSize.zero
    private var pushedClosedHandCursor = false

    private let liveCircleLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureLiveCircleLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLiveCircleLayer()
    }

    private func configureLiveCircleLayer() {
        wantsLayer = true
        layer?.masksToBounds = true
        liveCircleLayer.opacity = 0
        liveCircleLayer.path = nil
        layer?.addSublayer(liveCircleLayer)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            attachIfNeeded()
            DispatchQueue.main.async { [weak self] in
                self?.attachIfNeeded()
                self?.syncLiveCircle()
            }
        } else {
            detach()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        liveCircleLayer.frame = bounds
        CATransaction.commit()
        attachIfNeeded()
        syncLiveCircle()
    }

    func attachIfNeeded() {
        guard attachedMapView == nil, bounds.width > 0, bounds.height > 0,
              let mapView = findTargetMapView() else { return }
        attachedMapView = mapView

        for recognizer in mapView.gestureRecognizers {
            if let click = recognizer as? NSClickGestureRecognizer,
               click.numberOfClicksRequired == 2,
               click.buttonMask == 0x1,
               recognizer.isEnabled {
                recognizer.isEnabled = false
                disabledZoomRecognizers.append(recognizer)
            }
        }

        let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleClick(_:)))
        doubleClick.numberOfClicksRequired = 2
        doubleClick.buttonMask = 0x1
        doubleClick.delaysPrimaryMouseButtonEvents = false
        doubleClick.delegate = self
        mapView.addGestureRecognizer(doubleClick)
        doubleClickRecognizer = doubleClick

        let press = NSPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.45
        press.allowableMovement = 5
        press.delaysPrimaryMouseButtonEvents = false
        press.delegate = self
        mapView.addGestureRecognizer(press)
        pressRecognizer = press

        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            self?.handleMonitorEvent(event) ?? event
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cancelActivePinDrag()
            }
        }
        syncLiveCircle()
    }

    func cancelActivePinDrag() {
        guard isDraggingPin else { return }
        isDraggingPin = false
        grabOffset = .zero
        popCursorIfNeeded()
        onPinDragEnded?()
    }

    func detach() {
        cancelActivePinDrag()
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        if let mapView = attachedMapView {
            if let doubleClick = doubleClickRecognizer {
                mapView.removeGestureRecognizer(doubleClick)
            }
            if let press = pressRecognizer {
                mapView.removeGestureRecognizer(press)
            }
            for recognizer in disabledZoomRecognizers {
                recognizer.isEnabled = true
            }
        }
        disabledZoomRecognizers.removeAll()
        doubleClickRecognizer = nil
        pressRecognizer = nil
        attachedMapView = nil
        liveCircleLayer.opacity = 0
        liveCircleLayer.path = nil
    }

    deinit {
        MainActor.assumeIsolated { detach() }
    }

    func syncLiveCircle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard showLiveCircle, let mapView = attachedMapView, bounds.width > 0, bounds.height > 0 else {
            liveCircleLayer.opacity = 0
            liveCircleLayer.path = nil
            return
        }

        let centerInMap = mapView.convert(pinCoordinate, toPointTo: mapView)
        let centerPoint = convert(centerInMap, from: mapView)

        let centerMapPoint = MKMapPoint(pinCoordinate)
        let pointsPerMeter = MKMapPointsPerMeterAtLatitude(pinCoordinate.latitude)
        let radiusMapPoints = radiusMeters * pointsPerMeter

        let northCoord = MKMapPoint(x: centerMapPoint.x, y: centerMapPoint.y - radiusMapPoints).coordinate
        let eastCoord = MKMapPoint(x: centerMapPoint.x + radiusMapPoints, y: centerMapPoint.y).coordinate

        let northPoint = convert(mapView.convert(northCoord, toPointTo: mapView), from: mapView)
        let eastPoint = convert(mapView.convert(eastCoord, toPointTo: mapView), from: mapView)

        let rx = max(hypot(eastPoint.x - centerPoint.x, eastPoint.y - centerPoint.y), 1)
        let ry = max(hypot(northPoint.x - centerPoint.x, northPoint.y - centerPoint.y), 1)
        let ellipseRect = CGRect(
            x: centerPoint.x - rx,
            y: centerPoint.y - ry,
            width: rx * 2,
            height: ry * 2
        )

        let fillColor = isPlaceEnabled
            ? NSColor(MintTheme.circleFill)
            : NSColor(MintTheme.accent.opacity(0.07))
        let strokeColor = isPlaceEnabled
            ? NSColor(MintTheme.circleStroke)
            : NSColor(MintTheme.accent.opacity(0.35))

        liveCircleLayer.frame = bounds
        liveCircleLayer.path = CGPath(ellipseIn: ellipseRect, transform: nil)
        liveCircleLayer.fillColor = fillColor.cgColor
        liveCircleLayer.strokeColor = strokeColor.cgColor
        liveCircleLayer.lineWidth = circleLineWidth
        liveCircleLayer.opacity = 1
    }

    private func pushClosedHandCursor() {
        guard !pushedClosedHandCursor else { return }
        NSCursor.closedHand.push()
        pushedClosedHandCursor = true
    }

    private func popCursorIfNeeded() {
        guard pushedClosedHandCursor else { return }
        NSCursor.pop()
        pushedClosedHandCursor = false
    }

    private func handleMonitorEvent(_ event: NSEvent) -> NSEvent? {
        guard let mapView = attachedMapView, let window = self.window else { return event }

        switch event.type {
        case .leftMouseDown:
            guard event.window === window, event.clickCount == 1, !isLongPressActive else {
                return event
            }
            guard let contentView = window.contentView,
                  let hit = contentView.hitTest(event.locationInWindow),
                  hit === mapView || hit.isDescendant(of: mapView) else {
                return event
            }
            let pointInMap = mapView.convert(event.locationInWindow, from: nil)
            let pinPointInMap = mapView.convert(pinCoordinate, toPointTo: mapView)
            guard hypot(pointInMap.x - pinPointInMap.x, pointInMap.y - pinPointInMap.y) <= pinHitRadius else {
                return event
            }
            grabOffset = CGSize(
                width: pinPointInMap.x - pointInMap.x,
                height: pinPointInMap.y - pointInMap.y
            )
            isDraggingPin = true
            pushClosedHandCursor()
            onPinDragBegan?()
            return nil

        case .leftMouseDragged:
            guard isDraggingPin else { return event }
            let pointInMap = mapView.convert(event.locationInWindow, from: nil)
            let adjustedPoint = CGPoint(
                x: pointInMap.x + grabOffset.width,
                y: pointInMap.y + grabOffset.height
            )
            let clampedPoint = CGPoint(
                x: min(max(adjustedPoint.x, 0), mapView.bounds.width),
                y: min(max(adjustedPoint.y, 0), mapView.bounds.height)
            )
            let newCoord = mapView.convert(clampedPoint, toCoordinateFrom: mapView)
            pinCoordinate = newCoord
            showLiveCircle = true
            isPlaceEnabled = true
            syncLiveCircle()
            onPinDragChanged?(newCoord)
            return nil

        case .leftMouseUp:
            guard isDraggingPin else { return event }
            isDraggingPin = false
            grabOffset = .zero
            popCursorIfNeeded()
            onPinDragEnded?()
            return nil

        default:
            return event
        }
    }

    private func findTargetMapView() -> MKMapView? {
        guard let root = window?.contentView else { return nil }
        let myRectInWindow = convert(bounds, to: nil)
        var best: MKMapView?
        var bestArea: CGFloat = 0

        func walk(_ view: NSView) {
            if let mapView = view as? MKMapView {
                let mapRect = mapView.convert(mapView.bounds, to: nil)
                let intersection = mapRect.intersection(myRectInWindow)
                let area = intersection.isNull ? 0 : intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    best = mapView
                }
            }
            for subview in view.subviews {
                walk(subview)
            }
        }

        walk(root)
        return best
    }

    private func isEligibleMapTarget(at windowPoint: NSPoint, in mapView: MKMapView) -> Bool {
        guard !isDraggingPin,
              let contentView = window?.contentView,
              let windowHit = contentView.hitTest(windowPoint),
              windowHit === mapView || windowHit.isDescendant(of: mapView) else {
            return false
        }

        if windowHit === mapView {
            return true
        }

        // Allow drops directly onto photo cluster annotations (which sit inside MKAnnotationView),
        // while excluding the draggable filter pin itself and built-in controls (zoom stepper, compass, legal).
        var current: NSView? = windowHit
        var hitAnnotationView = false
        while let view = current, view !== mapView {
            if view is MKAnnotationView {
                hitAnnotationView = true
                break
            }
            current = view.superview
        }

        guard hitAnnotationView else { return false }

        let pointInMap = mapView.convert(windowPoint, from: nil)
        let pinPointInMap = mapView.convert(pinCoordinate, toPointTo: mapView)
        return hypot(pointInMap.x - pinPointInMap.x, pointInMap.y - pinPointInMap.y) > pinHitRadius
    }

    func gestureRecognizer(
        _ gestureRecognizer: NSGestureRecognizer,
        shouldAttemptToRecognizeWith event: NSEvent
    ) -> Bool {
        guard let mapView = attachedMapView else { return false }
        return isEligibleMapTarget(at: event.locationInWindow, in: mapView)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard let mapView = attachedMapView else { return false }
        let pointInMap = gestureRecognizer.location(in: mapView)
        let pointInWindow = mapView.convert(pointInMap, to: nil)
        return isEligibleMapTarget(at: pointInWindow, in: mapView)
    }

    func gestureRecognizer(
        _ gestureRecognizer: NSGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
    ) -> Bool {
        if (gestureRecognizer === doubleClickRecognizer && otherGestureRecognizer === pressRecognizer) ||
            (gestureRecognizer === pressRecognizer && otherGestureRecognizer === doubleClickRecognizer) {
            return false
        }
        // Once a long press is actively growing the radius, prevent slight trackpad movement
        // from simultaneously panning the map.
        if gestureRecognizer === pressRecognizer,
           pressRecognizer?.state == .began || pressRecognizer?.state == .changed {
            return false
        }
        return true
    }

    @objc private func handleDoubleClick(_ recognizer: NSClickGestureRecognizer) {
        guard recognizer.state == .ended, let mapView = attachedMapView else { return }
        let point = recognizer.location(in: mapView)
        onDoubleClick?(mapView.convert(point, toCoordinateFrom: mapView))
    }

    @objc private func handlePress(_ recognizer: NSPressGestureRecognizer) {
        guard let mapView = attachedMapView else { return }
        switch recognizer.state {
        case .began:
            let point = recognizer.location(in: mapView)
            onPressBegan?(mapView.convert(point, toCoordinateFrom: mapView))
        case .ended, .cancelled, .failed:
            onPressEnded?()
        default:
            break
        }
    }
}

private struct MapGestureOverlay: NSViewRepresentable {
    let pinCoordinate: CLLocationCoordinate2D
    let radiusMeters: Double
    let pinHitRadius: CGFloat
    let isPlaceEnabled: Bool
    let showLiveCircle: Bool
    let circleLineWidth: CGFloat
    let isLongPressActive: Bool
    let cameraSyncToken: Int
    let onDoubleClick: (CLLocationCoordinate2D) -> Void
    let onPressBegan: (CLLocationCoordinate2D) -> Void
    let onPressEnded: () -> Void
    let onPinDragBegan: () -> Void
    let onPinDragChanged: (CLLocationCoordinate2D) -> Void
    let onPinDragEnded: () -> Void

    func makeNSView(context: Context) -> MapGestureBridgeView {
        MapGestureBridgeView()
    }

    func updateNSView(_ view: MapGestureBridgeView, context: Context) {
        _ = cameraSyncToken
        view.pinCoordinate = pinCoordinate
        view.radiusMeters = radiusMeters
        view.pinHitRadius = pinHitRadius
        view.isPlaceEnabled = isPlaceEnabled
        view.showLiveCircle = showLiveCircle
        view.circleLineWidth = circleLineWidth
        view.isLongPressActive = isLongPressActive
        view.onDoubleClick = onDoubleClick
        view.onPressBegan = onPressBegan
        view.onPressEnded = onPressEnded
        view.onPinDragBegan = onPinDragBegan
        view.onPinDragChanged = onPinDragChanged
        view.onPinDragEnded = onPinDragEnded
        view.attachIfNeeded()
        view.syncLiveCircle()
    }

    static func dismantleNSView(_ view: MapGestureBridgeView, coordinator: ()) {
        view.detach()
    }
}

struct PlaceMapSurface: View {
    @Bindable var viewModel: AppViewModel
    let coordinateSpaceName: String
    let isMiniMap: Bool

    @State private var cameraPosition: MapCameraPosition
    @State private var isDraggingPin = false
    @State private var viewport: MapViewport
    @State private var visibleClusters: [MapCluster] = []
    @State private var cameraSyncToken = 0
    @State private var growthTask: Task<Void, Never>?

    init(viewModel: AppViewModel, coordinateSpaceName: String, isMiniMap: Bool) {
        self.viewModel = viewModel
        self.coordinateSpaceName = coordinateSpaceName
        self.isMiniMap = isMiniMap
        let initialRegion = MKCoordinateRegion.framing(
            center: viewModel.placeCenter,
            radiusMeters: viewModel.placeRadiusMeters
        )
        self._cameraPosition = State(initialValue: .region(initialRegion))
        self._viewport = State(initialValue: MapViewport(initialRegion))
    }

    private var centerCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: viewModel.placeCenter.latitude,
            longitude: viewModel.placeCenter.longitude
        )
    }

    private var usesLivePreviewCircle: Bool {
        isDraggingPin || growthTask != nil || viewModel.isAdjustingPlace
    }

    private func refreshVisibleClusters() {
        visibleClusters = viewModel.mapClusters.filter { viewport.contains($0.coordinate) }
    }

    private func beginPress(at coordinate: GeoCoordinate) {
        guard !isDraggingPin else { return }
        growthTask?.cancel()
        viewModel.previewPlacePin(at: coordinate)
        let initial = viewModel.placeRadiusMeters
        growthTask = Task { @MainActor in
            let start = ContinuousClock.now
            while !Task.isCancelled && viewModel.isAdjustingPlace {
                let elapsed = start.duration(to: .now).components
                let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                let meters = PlaceFilter.radius(holding: initial, elapsed: seconds)
                if meters != viewModel.placeRadiusMeters { viewModel.previewRadius(meters) }
                if meters >= PlaceFilter.maxRadiusMeters { break }
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            }
        }
    }

    private func endPress() {
        guard let growthTask else { return }
        growthTask.cancel()
        self.growthTask = nil
        viewModel.finishMapEdit()
    }

    var body: some View {
        Map(position: $cameraPosition, interactionModes: .all) {
            if !usesLivePreviewCircle {
                MapCircle(center: centerCoordinate, radius: viewModel.placeRadiusMeters)
                    .foregroundStyle(
                        viewModel.isPlaceEnabled
                            ? MintTheme.circleFill
                            : MintTheme.accent.opacity(0.07)
                    )
                    .stroke(
                        viewModel.isPlaceEnabled
                            ? MintTheme.circleStroke
                            : MintTheme.accent.opacity(0.35),
                        lineWidth: isMiniMap ? 1.5 : 2.0
                    )
            }

            ForEach(visibleClusters) { cluster in
                Annotation(
                    "",
                    coordinate: CLLocationCoordinate2D(
                        latitude: cluster.coordinate.latitude,
                        longitude: cluster.coordinate.longitude
                    ),
                    anchor: .center
                ) {
                    ClusterDotView(cluster: cluster, isMiniMap: isMiniMap)
                        .allowsHitTesting(false)
                }
            }

            Annotation(L10n.text("Filter Center"), coordinate: centerCoordinate, anchor: .center) {
                DraggableMintPin(
                    isDragging: isDraggingPin || growthTask != nil,
                    isMiniMap: isMiniMap,
                    liveRadiusText: growthTask != nil
                        ? MintFormatting.radiusLabel(meters: viewModel.placeRadiusMeters)
                        : nil
                )
            }
        }
        .coordinateSpace(.named(coordinateSpaceName))
        .overlay {
            MapGestureOverlay(
                pinCoordinate: centerCoordinate,
                radiusMeters: viewModel.placeRadiusMeters,
                pinHitRadius: isMiniMap ? 20 : 26,
                isPlaceEnabled: viewModel.isPlaceEnabled,
                showLiveCircle: usesLivePreviewCircle,
                circleLineWidth: isMiniMap ? 1.5 : 2.0,
                isLongPressActive: growthTask != nil,
                cameraSyncToken: cameraSyncToken,
                onDoubleClick: { coord in
                    viewModel.movePlacePin(
                        to: GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
                    )
                },
                onPressBegan: { coord in
                    beginPress(at: GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude))
                },
                onPressEnded: endPress,
                onPinDragBegan: {
                    isDraggingPin = true
                },
                onPinDragChanged: { coord in
                    viewModel.previewPlacePin(
                        at: GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
                    )
                },
                onPinDragEnded: {
                    if isDraggingPin {
                        isDraggingPin = false
                        viewModel.finishMapEdit()
                    }
                }
            )
        }
        .onDisappear {
            endPress()
            if isDraggingPin {
                isDraggingPin = false
                viewModel.finishMapEdit()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            endPress()
            if isDraggingPin {
                isDraggingPin = false
                viewModel.finishMapEdit()
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            if !isMiniMap {
                MapCompass()
                MapScaleView()
                MapZoomStepper()
            }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            if usesLivePreviewCircle {
                cameraSyncToken &+= 1
            }
            let next = MapViewport(context.region)
            if viewport.needsUpdate(for: next) {
                viewport = next
                refreshVisibleClusters()
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            viewport = MapViewport(context.region)
            refreshVisibleClusters()
            if usesLivePreviewCircle {
                cameraSyncToken &+= 1
            }
            if isMiniMap != viewModel.isMapExpanded {
                viewModel.updateMapSpanDegrees(context.region.span.latitudeDelta)
            }
        }
        .onChange(of: viewModel.mapClusters) { _, _ in
            refreshVisibleClusters()
        }
        .onChange(of: viewModel.isMapExpanded) { _, expanded in
            if isMiniMap && !expanded { viewModel.updateMapSpanDegrees(viewport.latitudeSpan) }
        }
        .onChange(of: viewModel.mapCameraZoomTrigger) { _, _ in
            let targetRegion = MKCoordinateRegion.framing(
                center: viewModel.placeCenter,
                radiusMeters: viewModel.placeRadiusMeters
            )
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = .region(targetRegion)
            }
        }
        .onAppear {
            let initialRegion = MKCoordinateRegion.framing(
                center: viewModel.placeCenter,
                radiusMeters: viewModel.placeRadiusMeters
            )
            cameraPosition = .region(initialRegion)
            viewport = MapViewport(initialRegion)
            refreshVisibleClusters()
        }
    }
}

private struct ClusterDotView: View {
    let cluster: MapCluster
    let isMiniMap: Bool

    var body: some View {
        let fill: Color = cluster.isInsideRadius ? MintTheme.accent : MintTheme.dotOutside
        if cluster.count > 1 {
            Text("\(cluster.count)")
                .font(.system(size: isMiniMap ? 9 : 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, isMiniMap ? 5 : 7)
                .padding(.vertical, isMiniMap ? 2 : 3)
                .background(fill, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.85), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
        } else {
            Circle()
                .fill(fill)
                .frame(width: isMiniMap ? 7 : 10, height: isMiniMap ? 7 : 10)
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(0.9), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
        }
    }
}

private struct DraggableMintPin: View {
    let isDragging: Bool
    let isMiniMap: Bool
    let liveRadiusText: String?

    var body: some View {
        let size: CGFloat = isMiniMap ? 24 : 32
        ZStack {
            Circle()
                .fill(MintTheme.accent.opacity(isDragging ? 0.32 : 0.18))
                .frame(width: size + 12, height: size + 12)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [MintTheme.freshMint, MintTheme.accent, MintTheme.deepMint],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .strokeBorder(.white, lineWidth: isMiniMap ? 2 : 2.5)
                )
            Image(systemName: "leaf.fill")
                .font(.system(size: isMiniMap ? 10 : 14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .overlay(alignment: .top) {
            if let liveRadiusText {
                Text(liveRadiusText)
                    .font(.system(size: isMiniMap ? 10 : 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: Capsule())
                    .offset(y: isMiniMap ? -26 : -32)
                    .allowsHitTesting(false)
                    .fixedSize()
            }
        }
        .scaleEffect(isDragging ? 1.15 : 1.0)
        .shadow(color: .black.opacity(0.32), radius: isDragging ? 8 : 4, y: isDragging ? 4 : 2)
        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isDragging)
        .contentShape(Circle())
        .help(L10n.text("Drag the pin or double-click to move it. Press and hold to grow the radius."))
    }
}

struct ExpandedMapView: View {
    @Bindable var viewModel: AppViewModel
    @Bindable var placeSearch: PlaceSearchModel
    @FocusState.Binding var focusedField: AppFocusField?

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { PlaceFilter.sliderValue(forRadius: viewModel.placeRadiusMeters) },
            set: { newValue in
                viewModel.previewRadius(PlaceFilter.radius(forSliderValue: newValue))
                viewModel.finishMapEdit()
            }
        )
    }

    var body: some View {
        ZStack {
            PlaceMapSurface(
                viewModel: viewModel,
                coordinateSpaceName: "AlbumMintExpandedMap",
                isMiniMap: false
            )
            .ignoresSafeArea()

            VStack {
                topFloatingControls
                Spacer()
                bottomFloatingControls
                    .padding(.horizontal, 84)
            }
            .padding(18)
        }
    }

    private var topFloatingControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField(L10n.text("Search city, landmark, or address…"), text: $placeSearch.query)
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .expandedMapSearch)
                            .onSubmit {
                                placeSearch.submitQuery { coord, label in
                                    viewModel.selectSearchedPlace(coordinate: coord, label: label)
                                }
                            }
                        if placeSearch.isSearching {
                            ProgressView()
                                .controlSize(.small)
                        } else if !placeSearch.query.isEmpty {
                            Button {
                                placeSearch.query = ""
                                placeSearch.clearSuggestions()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text("Clear search"))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minWidth: 280, maxWidth: 380)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.selectedPlaceLabel)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("\(MintTheme.formattedCoordinate(viewModel.placeCenter)) · \(MintFormatting.radiusLabel(meters: viewModel.placeRadiusMeters))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if !placeSearch.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(placeSearch.suggestions.enumerated()), id: \.offset) { index, suggestion in
                        Button {
                            focusedField = nil
                            placeSearch.selectCompletion(suggestion) { coord, label in
                                viewModel.selectSearchedPlace(coordinate: coord, label: label)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundStyle(MintTheme.accent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(suggestion.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < placeSearch.suggestions.count - 1 {
                            Divider().padding(.leading, 34)
                        }
                    }
                }
                .frame(maxWidth: 380)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let searchError = placeSearch.searchError {
                Text(searchError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottomFloatingControls: some View {
        GlassEffectContainer(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    radiusControls
                    resultsControls
                }
                .fixedSize(horizontal: true, vertical: false)

                VStack(spacing: 10) {
                    radiusControls
                    resultsControls
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private var radiusControls: some View {
        HStack(spacing: 8) {
            ForEach(PlaceFilter.presetRadiiMeters, id: \.self) { meters in
                let isSelected = abs(viewModel.placeRadiusMeters - meters) < 5
                Button(MintFormatting.radiusLabel(meters: meters)) {
                    viewModel.applyPlaceRadiusPreset(meters)
                }
                .buttonStyle(.glass)
                .tint(isSelected ? MintTheme.accent : nil)
            }
            Text(L10n.text("Radius"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Slider(value: sliderBinding, in: 0...1) { Text(L10n.text("Radius")) }
                .labelsHidden()
                .frame(width: 140)
                .tint(MintTheme.accent)
            Text(MintFormatting.radiusLabel(meters: viewModel.placeRadiusMeters))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
        }
    }

    private var resultsControls: some View {
        HStack(spacing: 14) {
            if viewModel.missingGPSCount > 0 {
                Text(L10n.text("\(viewModel.missingGPSCount) no GPS"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(viewModel.isAdjustingPlace || viewModel.isEvaluating ?
                   L10n.text("View grid →") : L10n.text("View results (\(viewModel.finalCount)) →")) {
                viewModel.isMapExpanded = false
            }
            .buttonStyle(.glassProminent)
            .tint(MintTheme.accent)
        }
    }
}
