import CoreGraphics
import CoreLocation
import MapKit
import SwiftUI

@MainActor
final class MapLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    @Published private(set) var recenter = 0
    @Published var showSettings = false

    private let manager = CLLocationManager()
    private var locatingAfterPermission = false

    override init() {
        super.init()
        status = manager.authorizationStatus
        manager.delegate = self
    }

    var authorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    func locate() {
        switch manager.authorizationStatus {
        case .notDetermined:
            locatingAfterPermission = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            recenter += 1
        default:
            showSettings = true
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.refreshAuthorization() }
    }

    private func refreshAuthorization() {
        status = manager.authorizationStatus
        if locatingAfterPermission && status != .notDetermined {
            locatingAfterPermission = false
            if authorized { recenter += 1 }
        }
    }
}

struct MapFocusRequest: Equatable {
    var nonce: Int = 0
    var bounds: MKMapRect = ShanghaiLayer.bounds

    static func == (lhs: MapFocusRequest, rhs: MapFocusRequest) -> Bool {
        lhs.nonce == rhs.nonce && MKMapRectEqualToRect(lhs.bounds, rhs.bounds)
    }
}

struct MapCoordinateFocusRequest: Equatable {
    var nonce: Int = 0
    var coordinate: CLLocationCoordinate2D
    var spanMeters: CLLocationDistance = 2_000

    static func == (lhs: MapCoordinateFocusRequest, rhs: MapCoordinateFocusRequest) -> Bool {
        lhs.nonce == rhs.nonce
    }
}

final class HistoryMapView: MKMapView {
    var defaultFocusBounds: MKMapRect = ShanghaiLayer.bounds
    private var hasInitialCamera = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !hasInitialCamera, bounds.width >= 100, bounds.height >= 100 else { return }
        hasInitialCamera = true
        focus(on: defaultFocusBounds, animated: false)
    }

    func focus(on mapRect: MKMapRect, animated: Bool) {
        setUserTrackingMode(.none, animated: false)
        let insets = safeAreaInsets
        let padding = UIEdgeInsets(
            top: max(20, insets.top + 12),
            left: max(20, insets.left + 16),
            bottom: max(24, insets.bottom + 16),
            right: max(20, insets.right + 16)
        )
        setVisibleMapRect(mapRect, edgePadding: padding, animated: animated)
    }

    func focus(on coordinate: CLLocationCoordinate2D, spanMeters: CLLocationDistance, animated: Bool) {
        setUserTrackingMode(.none, animated: false)
        let region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: spanMeters,
            longitudinalMeters: spanMeters
        )
        setRegion(region, animated: animated)
    }
}

final class HistoryMapViewController: UIViewController, UIGestureRecognizerDelegate {
    let mapView = HistoryMapView()
    var onPeekPressChanged: ((Bool) -> Void)?
    var isPeekEnabled = true {
        didSet {
            guard isPeekEnabled != oldValue else { return }
            peekLongPressRecognizer.isEnabled = isPeekEnabled
            if !isPeekEnabled && isHoldingPeek {
                isHoldingPeek = false
                onPeekPressChanged?(false)
            }
        }
    }

    private var desiredSafeAreaInsets: UIEdgeInsets = .zero
    private var isHoldingPeek = false
    private lazy var peekLongPressRecognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handlePeekLongPress(_:))
        )
        recognizer.minimumPressDuration = 0.25
        recognizer.allowableMovement = 12
        recognizer.numberOfTouchesRequired = 1
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()

    override func loadView() {
        view = UIView()
        view.backgroundColor = .systemBackground
        mapView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mapView)
        NSLayoutConstraint.activate([
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        peekLongPressRecognizer.isEnabled = isPeekEnabled
        mapView.addGestureRecognizer(peekLongPressRecognizer)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isHoldingPeek {
            isHoldingPeek = false
            onPeekPressChanged?(false)
        }
    }

    @objc private func handlePeekLongPress(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            guard isPeekEnabled, !isHoldingPeek else { return }
            isHoldingPeek = true
            onPeekPressChanged?(true)
        case .ended, .cancelled, .failed:
            guard isHoldingPeek else { return }
            isHoldingPeek = false
            onPeekPressChanged?(false)
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === peekLongPressRecognizer else { return true }
        guard isPeekEnabled else { return false }
        var candidate = touch.view
        while let current = candidate {
            if current is UIControl || current is UINavigationBar {
                return false
            }
            if current === mapView {
                break
            }
            candidate = current.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === peekLongPressRecognizer else { return false }
        if otherGestureRecognizer is UIPanGestureRecognizer
            || otherGestureRecognizer is UIPinchGestureRecognizer
            || otherGestureRecognizer is UITapGestureRecognizer
            || otherGestureRecognizer is UIRotationGestureRecognizer {
            return false
        }
        return true
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        recomputeAdditionalSafeAreaInsets()
    }

    func applyDesiredSafeAreaInsets(_ desired: UIEdgeInsets) {
        desiredSafeAreaInsets = desired
        recomputeAdditionalSafeAreaInsets()
    }

    private func recomputeAdditionalSafeAreaInsets() {
        let current = view.safeAreaInsets
        let existingAdditional = additionalSafeAreaInsets
        let inherited = UIEdgeInsets(
            top: max(0, current.top - existingAdditional.top),
            left: max(0, current.left - existingAdditional.left),
            bottom: max(0, current.bottom - existingAdditional.bottom),
            right: max(0, current.right - existingAdditional.right)
        )
        let needed = UIEdgeInsets(
            top: max(0, desiredSafeAreaInsets.top - inherited.top),
            left: max(0, desiredSafeAreaInsets.left - inherited.left),
            bottom: max(0, desiredSafeAreaInsets.bottom - inherited.bottom),
            right: max(0, desiredSafeAreaInsets.right - inherited.right)
        )
        if abs(needed.top - existingAdditional.top) > 0.5 ||
            abs(needed.left - existingAdditional.left) > 0.5 ||
            abs(needed.bottom - existingAdditional.bottom) > 0.5 ||
            abs(needed.right - existingAdditional.right) > 0.5 {
            additionalSafeAreaInsets = needed
        }
    }
}

struct MapCanvas: UIViewControllerRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let layers: [HistoricalMapLayerConfig]
    var hideOverlays: Bool = false
    var defaultBounds: MKMapRect = ShanghaiLayer.bounds
    var safeAreaInsets: EdgeInsets = EdgeInsets()
    var showLocation: Bool
    var recenter: Int
    var focusRequest: MapFocusRequest
    var coordinateFocusRequest: MapCoordinateFocusRequest? = nil
    var isPeekEnabled: Bool = true
    var onPeekPressChanged: ((Bool) -> Void)? = nil
    var onVisibleCenterChanged: ((CLLocationCoordinate2D) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            initialFocusNonce: focusRequest.nonce,
            initialCoordinateFocusNonce: coordinateFocusRequest?.nonce ?? 0
        )
    }

    private static let structuralPointOfInterestFilter: MKPointOfInterestFilter = {
        var categories: [MKPointOfInterestCategory] = [
            .publicTransport,
            .airport,
            .park,
            .nationalPark,
            .museum,
            .library,
            .theater,
            .university,
            .school,
            .hospital,
            .stadium,
            .zoo,
            .aquarium,
            .amusementPark
        ]
        if #available(iOS 18.0, *) {
            categories.append(contentsOf: [
                .landmark,
                .nationalMonument,
                .castle,
                .fortress,
                .conventionCenter
            ])
        }
        return MKPointOfInterestFilter(including: categories)
    }()

    func makeUIViewController(context: Context) -> HistoryMapViewController {
        let controller = HistoryMapViewController()
        let map = controller.mapView
        map.delegate = context.coordinator
        map.defaultFocusBounds = defaultBounds
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = Self.structuralPointOfInterestFilter
        map.preferredConfiguration = configuration
        map.pointOfInterestFilter = Self.structuralPointOfInterestFilter
        // Keep the historical and modern maps aligned north-up when comparing streets.
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        controller.isPeekEnabled = isPeekEnabled
        controller.onPeekPressChanged = onPeekPressChanged
        context.coordinator.onVisibleCenterChanged = onVisibleCenterChanged
        controller.applyDesiredSafeAreaInsets(uiEdgeInsets(from: safeAreaInsets))
        context.coordinator.syncOverlays(on: map, layers: layers, hideOverlays: hideOverlays)
        return controller
    }

    func updateUIViewController(_ controller: HistoryMapViewController, context: Context) {
        let coordinator = context.coordinator
        let map = controller.mapView
        map.defaultFocusBounds = defaultBounds
        controller.isPeekEnabled = isPeekEnabled
        controller.onPeekPressChanged = onPeekPressChanged
        coordinator.onVisibleCenterChanged = onVisibleCenterChanged
        controller.applyDesiredSafeAreaInsets(uiEdgeInsets(from: safeAreaInsets))
        coordinator.syncOverlays(on: map, layers: layers, hideOverlays: hideOverlays)

        if map.showsUserLocation != showLocation {
            map.showsUserLocation = showLocation
        }

        if coordinator.lastFocusNonce != focusRequest.nonce {
            coordinator.lastFocusNonce = focusRequest.nonce
            map.focus(on: focusRequest.bounds, animated: !reduceMotion)
        }

        if let coordinateRequest = coordinateFocusRequest,
           coordinator.lastCoordinateFocusNonce != coordinateRequest.nonce {
            coordinator.lastCoordinateFocusNonce = coordinateRequest.nonce
            map.focus(
                on: coordinateRequest.coordinate,
                spanMeters: coordinateRequest.spanMeters,
                animated: !reduceMotion
            )
        }

        if coordinator.recenter != recenter {
            coordinator.recenter = recenter
            map.setUserTrackingMode(.follow, animated: !reduceMotion)
        }
    }

    private func uiEdgeInsets(from insets: EdgeInsets) -> UIEdgeInsets {
        UIEdgeInsets(
            top: insets.top,
            left: insets.leading,
            bottom: insets.bottom,
            right: insets.trailing
        )
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        private struct ActiveOverlayEntry {
            let url: URL
            let bounds: MKMapRect
            let offsetMapPoints: CGPoint
            let overlay: TileArchiveOverlay

            func matches(_ layer: HistoricalMapLayerConfig) -> Bool {
                url == layer.archiveURL &&
                MKMapRectEqualToRect(bounds, layer.bounds) &&
                offsetMapPoints == layer.offsetMapPoints
            }
        }

        private var overlaysByID: [String: ActiveOverlayEntry] = [:]
        private var alphaByOverlay: [ObjectIdentifier: CGFloat] = [:]
        var recenter = 0
        var lastFocusNonce: Int
        var lastCoordinateFocusNonce: Int
        var onVisibleCenterChanged: ((CLLocationCoordinate2D) -> Void)?

        init(initialFocusNonce: Int, initialCoordinateFocusNonce: Int) {
            self.lastFocusNonce = initialFocusNonce
            self.lastCoordinateFocusNonce = initialCoordinateFocusNonce
        }

        func syncOverlays(on map: MKMapView, layers: [HistoricalMapLayerConfig], hideOverlays: Bool) {
            let desiredByID = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })

            for (id, entry) in overlaysByID {
                guard let target = desiredByID[id], entry.matches(target) else {
                    map.removeOverlay(entry.overlay)
                    alphaByOverlay.removeValue(forKey: ObjectIdentifier(entry.overlay))
                    overlaysByID.removeValue(forKey: id)
                    continue
                }
            }

            let orderedOverlays = layers.map { layer -> TileArchiveOverlay in
                let overlay: TileArchiveOverlay
                if let existing = overlaysByID[layer.id], existing.matches(layer) {
                    overlay = existing.overlay
                } else {
                    overlay = TileArchiveOverlay(
                        archive: layer.archiveURL,
                        bounds: layer.bounds,
                        offsetMapPoints: layer.offsetMapPoints
                    )
                    overlaysByID[layer.id] = ActiveOverlayEntry(
                        url: layer.archiveURL,
                        bounds: layer.bounds,
                        offsetMapPoints: layer.offsetMapPoints,
                        overlay: overlay
                    )
                }

                let targetAlpha = hideOverlays ? 0.0 : CGFloat(layer.opacity)
                alphaByOverlay[ObjectIdentifier(overlay)] = targetAlpha
                if let renderer = map.renderer(for: overlay), abs(renderer.alpha - targetAlpha) > 0.001 {
                    renderer.alpha = targetAlpha
                }
                return overlay
            }

            let installed = map.overlays.compactMap { $0 as? TileArchiveOverlay }
            if !orderedOverlays.starts(with: installed, by: { $0 === $1 }) {
                map.removeOverlays(installed)
                map.addOverlays(orderedOverlays, level: .aboveLabels)
            } else {
                map.addOverlays(Array(orderedOverlays.dropFirst(installed.count)), level: .aboveLabels)
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            let center = mapView.centerCoordinate
            guard CLLocationCoordinate2DIsValid(center) else { return }
            onVisibleCenterChanged?(center)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let center = mapView.centerCoordinate
            guard CLLocationCoordinate2DIsValid(center) else { return }
            onVisibleCenterChanged?(center)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let tiles = overlay as? MKTileOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
            renderer.alpha = alphaByOverlay[ObjectIdentifier(tiles)] ?? 1.0
            return renderer
        }
    }
}
