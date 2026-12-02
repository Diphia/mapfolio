import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct CalibrationCameraRequest: Equatable {
    var nonce: Int = 0
    var mapRect: MKMapRect?
    var centerCoordinate: CLLocationCoordinate2D?
    var spanMeters: CLLocationDistance = 4_000
    var animated: Bool = true

    static func == (lhs: CalibrationCameraRequest, rhs: CalibrationCameraRequest) -> Bool {
        lhs.nonce == rhs.nonce
    }
}

struct CalibrationPinDisplayItem: Equatable {
    let id: UUID
    let index: Int
    let coordinate: CLLocationCoordinate2D
    let residualMeters: Double?
    let hasResiduals: Bool

    static func == (lhs: CalibrationPinDisplayItem, rhs: CalibrationPinDisplayItem) -> Bool {
        lhs.id == rhs.id
            && lhs.index == rhs.index
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
            && lhs.residualMeters == rhs.residualMeters
            && lhs.hasResiduals == rhs.hasResiduals
    }

    var badgeColor: UIColor {
        guard hasResiduals, let meters = residualMeters else {
            return MonolithPalette.uiInk
        }
        if meters < 40 {
            return MonolithPalette.uiAccuracyGood
        } else if meters < 150 {
            return MonolithPalette.uiAccuracyFair
        } else {
            return MonolithPalette.uiAccuracyHigh
        }
    }

    var swiftUIColor: Color {
        Color(uiColor: badgeColor)
    }
}

// MARK: - Hold-to-Peek Eye Button

struct PeekHoldIconButton: UIViewRepresentable {
    let isPeeking: Bool
    let accessibilityLabel: String
    let onPressChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPressChanged: onPressChanged)
    }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.accessibilityIdentifier = "calibration.peek"
        button.accessibilityLabel = accessibilityLabel
        button.layer.cornerRadius = 0
        button.layer.borderWidth = 1
        button.layer.borderColor = MonolithPalette.uiHairline.cgColor
        button.addTarget(context.coordinator, action: #selector(Coordinator.down), for: .touchDown)
        button.addTarget(context.coordinator, action: #selector(Coordinator.up), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        applyState(to: button)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.onPressChanged = onPressChanged
        button.accessibilityLabel = accessibilityLabel
        applyState(to: button)
    }

    private func applyState(to button: UIButton) {
        let symbol = isPeeking ? "eye.slash.fill" : "eye"
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.backgroundColor = isPeeking ? MonolithPalette.uiInk : MonolithPalette.uiSurface
        button.tintColor = isPeeking ? MonolithPalette.uiCanvas : MonolithPalette.uiInk
        button.layer.borderColor = isPeeking ? MonolithPalette.uiInk.cgColor : MonolithPalette.uiHairline.cgColor
    }

    final class Coordinator: NSObject {
        var onPressChanged: (Bool) -> Void
        init(onPressChanged: @escaping (Bool) -> Void) {
            self.onPressChanged = onPressChanged
        }
        @objc func down() { onPressChanged(true) }
        @objc func up() { onPressChanged(false) }
    }
}

// MARK: - Map Canvas + Live Overlay + Crosshair + Direct Sheet Gestures

final class CalibrationPinAnnotation: NSObject, MKAnnotation {
    let pinID: UUID
    let index: Int
    let badgeColor: UIColor
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(item: CalibrationPinDisplayItem) {
        self.pinID = item.id
        self.index = item.index
        self.badgeColor = item.badgeColor
        self.coordinate = item.coordinate
        super.init()
    }
}

final class CalibrationCrosshairView: UIView {
    var reticleColor: UIColor = MonolithPalette.uiInk {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let cx = rect.midX
        let cy = rect.midY
        let boxHalf: CGFloat = 15
        let innerGap: CGFloat = 5
        let armLength: CGFloat = 26

        func drawReticle(strokeColor: UIColor, width: CGFloat) {
            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.butt)

            ctx.stroke(CGRect(
                x: cx - boxHalf,
                y: cy - boxHalf,
                width: boxHalf * 2,
                height: boxHalf * 2
            ))

            // 4 sharp arms with clean center gap
            ctx.move(to: CGPoint(x: cx - armLength, y: cy))
            ctx.addLine(to: CGPoint(x: cx - innerGap, y: cy))
            ctx.move(to: CGPoint(x: cx + innerGap, y: cy))
            ctx.addLine(to: CGPoint(x: cx + armLength, y: cy))
            ctx.move(to: CGPoint(x: cx, y: cy - armLength))
            ctx.addLine(to: CGPoint(x: cx, y: cy - innerGap))
            ctx.move(to: CGPoint(x: cx, y: cy + innerGap))
            ctx.addLine(to: CGPoint(x: cx, y: cy + armLength))
            ctx.strokePath()
        }

        // High-contrast dark halo + sharp inner reticle
        drawReticle(strokeColor: UIColor.black.withAlphaComponent(0.78), width: 3.6)
        drawReticle(strokeColor: reticleColor, width: 1.5)

        // Tiny sharp square center pip
        ctx.setFillColor(reticleColor.cgColor)
        ctx.fill(CGRect(x: cx - 1.5, y: cy - 1.5, width: 3, height: 3))
    }
}

final class SheetHitTestGestureView: UIView {
    var shouldClaimPoint: ((CGPoint, UIEvent?) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return false }
        return shouldClaimPoint?(point, event) ?? false
    }
}

final class CalibrationMapViewController: UIViewController, MKMapViewDelegate, UIGestureRecognizerDelegate {
    let mapView = MKMapView()
    let overlayView = CalibrationOverlayLayerView()
    let gestureView = SheetHitTestGestureView()
    let crosshairView = CalibrationCrosshairView()

    var currentImageSize: CGSize = .zero
    var currentTransform = MapAffineTransform(a: 1, b: 0, tx: 0, c: 0, d: 1, ty: 0)
    var currentOpacity: Float = 0.58
    var showBorder = true
    var pendingSourceMapPoint: MKMapPoint?

    var onVisibleRegionChanged: ((MKMapPoint, Double) -> Void)?
    var onRoughGesture: ((Double, Double, Double, Double, MKMapPoint) -> Void)?
    var onSelectPin: ((UUID) -> Void)?

    private var lastCameraNonce = 0
    private var lastPinItems: [CalibrationPinDisplayItem] = []

    private var isSheetInteracting: Bool {
        let activeStates: [UIGestureRecognizer.State] = [.began, .changed]
        return activeStates.contains(panRecognizer.state)
            || activeStates.contains(pinchRecognizer.state)
            || activeStates.contains(rotationRecognizer.state)
    }

    private lazy var panRecognizer: UIPanGestureRecognizer = {
        let r = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        r.maximumNumberOfTouches = 2
        r.delegate = self
        return r
    }()

    private lazy var pinchRecognizer: UIPinchGestureRecognizer = {
        let r = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        r.delegate = self
        return r
    }()

    private lazy var rotationRecognizer: UIRotationGestureRecognizer = {
        let r = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        r.delegate = self
        return r
    }()

    override func loadView() {
        view = UIView()
        view.backgroundColor = .black

        mapView.translatesAutoresizingMaskIntoConstraints = false
        mapView.delegate = self
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        mapView.preferredConfiguration = config
        mapView.isPitchEnabled = false
        mapView.isRotateEnabled = false
        mapView.showsCompass = false

        overlayView.translatesAutoresizingMaskIntoConstraints = false

        gestureView.translatesAutoresizingMaskIntoConstraints = false
        gestureView.backgroundColor = .clear
        gestureView.shouldClaimPoint = { [weak self] point, event in
            self?.shouldClaimSheetTouch(at: point, event: event) ?? false
        }
        gestureView.addGestureRecognizer(panRecognizer)
        gestureView.addGestureRecognizer(pinchRecognizer)
        gestureView.addGestureRecognizer(rotationRecognizer)

        crosshairView.translatesAutoresizingMaskIntoConstraints = false
        crosshairView.isHidden = true

        view.addSubview(mapView)
        view.addSubview(overlayView)
        view.addSubview(gestureView)
        view.addSubview(crosshairView)

        NSLayoutConstraint.activate([
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            overlayView.leadingAnchor.constraint(equalTo: mapView.leadingAnchor),
            overlayView.trailingAnchor.constraint(equalTo: mapView.trailingAnchor),
            overlayView.topAnchor.constraint(equalTo: mapView.topAnchor),
            overlayView.bottomAnchor.constraint(equalTo: mapView.bottomAnchor),

            gestureView.leadingAnchor.constraint(equalTo: mapView.leadingAnchor),
            gestureView.trailingAnchor.constraint(equalTo: mapView.trailingAnchor),
            gestureView.topAnchor.constraint(equalTo: mapView.topAnchor),
            gestureView.bottomAnchor.constraint(equalTo: mapView.bottomAnchor),

            crosshairView.centerXAnchor.constraint(equalTo: mapView.centerXAnchor),
            crosshairView.centerYAnchor.constraint(equalTo: mapView.centerYAnchor),
            crosshairView.widthAnchor.constraint(equalToConstant: 64),
            crosshairView.heightAnchor.constraint(equalToConstant: 64)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        syncOverlay(animated: false)
        reportVisibleRegion()
    }

    func applyCameraIfNeeded(_ request: CalibrationCameraRequest) {
        guard request.nonce != lastCameraNonce else { return }
        lastCameraNonce = request.nonce
        if let rect = request.mapRect {
            let padding = UIEdgeInsets(top: 120, left: 32, bottom: 200, right: 32)
            mapView.setVisibleMapRect(rect, edgePadding: padding, animated: request.animated)
        } else if let coord = request.centerCoordinate {
            let region = MKCoordinateRegion(
                center: coord,
                latitudinalMeters: request.spanMeters,
                longitudinalMeters: request.spanMeters
            )
            mapView.setRegion(region, animated: request.animated)
        }
        DispatchQueue.main.async { [weak self] in
            self?.syncOverlay(animated: false)
            self?.reportVisibleRegion()
        }
    }

    func syncOverlay(animated: Bool) {
        overlayView.update(
            on: mapView,
            transform: currentTransform,
            opacity: currentOpacity,
            showBorder: showBorder,
            isInteracting: isSheetInteracting,
            pendingSourceMapPoint: pendingSourceMapPoint,
            animated: animated
        )
    }

    private func shouldClaimSheetTouch(at point: CGPoint, event: UIEvent?) -> Bool {
        // Keep an active multi-touch gesture locked to the sheet even if a second finger drifts slightly outside.
        if isSheetInteracting
            || panRecognizer.numberOfTouches > 0
            || pinchRecognizer.numberOfTouches > 0
            || rotationRecognizer.numberOfTouches > 0 {
            return true
        }

        if let touches = event?.allTouches {
            let activeTouches = touches.filter {
                $0.phase == .began || $0.phase == .moved || $0.phase == .stationary
            }
            if activeTouches.contains(where: { $0.view === gestureView }) {
                return true
            }
            // If the basemap already claimed an active touch, let subsequent fingers go to the basemap too.
            if activeTouches.contains(where: { $0.view != nil && $0.view !== gestureView }) {
                return false
            }
            // If two fingers land simultaneously, route by their midpoint so straddling pinches still grab the sheet.
            if activeTouches.count >= 2 {
                var sumX: CGFloat = 0
                var sumY: CGFloat = 0
                for touch in activeTouches {
                    let loc = touch.location(in: gestureView)
                    sumX += loc.x
                    sumY += loc.y
                }
                let centroid = CGPoint(
                    x: sumX / CGFloat(activeTouches.count),
                    y: sumY / CGFloat(activeTouches.count)
                )
                return isScreenPointInsideSheet(centroid)
            }
        }

        return isScreenPointInsideSheet(point)
    }

    private func isScreenPointInsideSheet(_ point: CGPoint) -> Bool {
        guard currentImageSize.width > 0, currentImageSize.height > 0,
              let projection = CalibrationOverlayLayerView.screenProjection(for: mapView) else {
            return false
        }
        let mapPoint = projection.mapPoint(for: point)
        guard let imagePoint = currentTransform.inverse(mapPoint) else { return false }

        let screenPixelsPerImagePixel = currentTransform.averageMapPointsPerPixel * projection.scaleX
        let minScreenSide = min(Double(currentImageSize.width), Double(currentImageSize.height)) * screenPixelsPerImagePixel
        let screenMargin = max(6.0, (44.0 - minScreenSide) * 0.5)
        let imageMargin = screenMargin / max(1e-6, screenPixelsPerImagePixel)

        return Double(imagePoint.x) >= -imageMargin
            && Double(imagePoint.x) <= Double(currentImageSize.width) + imageMargin
            && Double(imagePoint.y) >= -imageMargin
            && Double(imagePoint.y) <= Double(currentImageSize.height) + imageMargin
    }

    func syncPins(_ items: [CalibrationPinDisplayItem]) {
        guard items != lastPinItems else { return }
        lastPinItems = items
        let existing = mapView.annotations.compactMap { $0 as? CalibrationPinAnnotation }
        mapView.removeAnnotations(existing)
        let annotations = items.map { CalibrationPinAnnotation(item: $0) }
        mapView.addAnnotations(annotations)
    }

    private func reportVisibleRegion() {
        guard let projection = CalibrationOverlayLayerView.screenProjection(for: mapView) else { return }
        let centerScreen = CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY)
        let centerMapPoint = projection.mapPoint(for: centerScreen)
        let visibleWidth = Double(mapView.bounds.width) * projection.mapPointsPerScreenPoint
        onVisibleRegionChanged?(centerMapPoint, visibleWidth)
    }

    // MARK: MKMapViewDelegate

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        syncOverlay(animated: false)
        reportVisibleRegion()
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        guard let pin = annotation as? CalibrationPinAnnotation else { return nil }
        let identifier = "CalibrationPinBadge"
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
            ?? MKAnnotationView(annotation: pin, reuseIdentifier: identifier)
        view.annotation = pin
        view.canShowCallout = false
        view.image = Self.makePinBadgeImage(index: pin.index, fillColor: pin.badgeColor)
        view.centerOffset = .zero
        return view
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        guard let pin = view.annotation as? CalibrationPinAnnotation else { return }
        mapView.deselectAnnotation(pin, animated: false)
        onSelectPin?(pin.pinID)
    }

    private static func makePinBadgeImage(index: Int, fillColor: UIColor) -> UIImage {
        let size = CGSize(width: 26, height: 26)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let rect = CGRect(x: 2, y: 2, width: 22, height: 22)
            let path = UIBezierPath(rect: rect)
            fillColor.setFill()
            path.fill()
            MonolithPalette.uiCanvas.setStroke()
            path.lineWidth = 1.8
            path.stroke()

            let text = "\(index)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
                .foregroundColor: MonolithPalette.uiCanvas
            ]
            let textSize = text.size(withAttributes: attrs)
            let textRect = CGRect(
                x: (size.width - textSize.width) * 0.5,
                y: (size.height - textSize.height) * 0.5,
                width: textSize.width,
                height: textSize.height
            )
            text.draw(in: textRect, withAttributes: attrs)
        }
    }

    // MARK: Stage 1 Sheet Gestures

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            syncOverlay(animated: false)
        case .changed:
            guard let projection = CalibrationOverlayLayerView.screenProjection(for: mapView) else { return }
            let translation = recognizer.translation(in: gestureView)
            recognizer.setTranslation(.zero, in: gestureView)

            let deltaMapX = Double(translation.x) / projection.scaleX
            let deltaMapY = Double(translation.y) / projection.scaleY
            let focal = projection.mapPoint(for: recognizer.location(in: gestureView))
            onRoughGesture?(deltaMapX, deltaMapY, 1.0, 0.0, focal)
        case .ended, .cancelled, .failed:
            syncOverlay(animated: false)
        default:
            break
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            syncOverlay(animated: false)
        case .changed:
            guard let projection = CalibrationOverlayLayerView.screenProjection(for: mapView) else { return }
            let scale = Double(recognizer.scale)
            recognizer.scale = 1.0
            let focal = projection.mapPoint(for: recognizer.location(in: gestureView))
            onRoughGesture?(0, 0, scale, 0.0, focal)
        case .ended, .cancelled, .failed:
            syncOverlay(animated: false)
        default:
            break
        }
    }

    @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
        switch recognizer.state {
        case .began:
            syncOverlay(animated: false)
        case .changed:
            guard let projection = CalibrationOverlayLayerView.screenProjection(for: mapView) else { return }
            let rotation = Double(recognizer.rotation)
            recognizer.rotation = 0.0
            let focal = projection.mapPoint(for: recognizer.location(in: gestureView))
            onRoughGesture?(0, 0, 1.0, rotation, focal)
        case .ended, .cancelled, .failed:
            syncOverlay(animated: false)
        default:
            break
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let ours: [UIGestureRecognizer] = [panRecognizer, pinchRecognizer, rotationRecognizer]
        return ours.contains(gestureRecognizer) && ours.contains(otherGestureRecognizer)
    }
}

struct CalibrationMapCanvas: UIViewControllerRepresentable {
    let image: UIImage
    let transform: MapAffineTransform
    let opacity: Float
    let showBorder: Bool
    let isSheetGestureEnabled: Bool
    let showCrosshair: Bool
    let crosshairColor: UIColor
    let pendingSourceMapPoint: MKMapPoint?
    let pins: [CalibrationPinDisplayItem]
    let cameraRequest: CalibrationCameraRequest
    let animateOverlay: Bool
    let onVisibleRegionChanged: (MKMapPoint, Double) -> Void
    let onRoughGesture: (Double, Double, Double, Double, MKMapPoint) -> Void
    let onConsumedOverlayAnimation: () -> Void
    var onSelectPin: ((UUID) -> Void)? = nil

    func makeUIViewController(context: Context) -> CalibrationMapViewController {
        let controller = CalibrationMapViewController()
        controller.currentImageSize = image.size
        controller.overlayView.setImage(image)
        controller.onVisibleRegionChanged = onVisibleRegionChanged
        controller.onRoughGesture = onRoughGesture
        controller.onSelectPin = onSelectPin
        return controller
    }

    func updateUIViewController(_ controller: CalibrationMapViewController, context: Context) {
        controller.onVisibleRegionChanged = onVisibleRegionChanged
        controller.onRoughGesture = onRoughGesture
        controller.onSelectPin = onSelectPin
        controller.currentImageSize = image.size
        controller.overlayView.setImage(image)
        controller.currentTransform = transform
        controller.currentOpacity = opacity
        controller.showBorder = showBorder
        controller.pendingSourceMapPoint = pendingSourceMapPoint
        controller.gestureView.isUserInteractionEnabled = isSheetGestureEnabled
        controller.crosshairView.isHidden = !showCrosshair
        controller.crosshairView.reticleColor = crosshairColor

        controller.applyCameraIfNeeded(cameraRequest)
        controller.syncOverlay(animated: animateOverlay)
        controller.syncPins(pins)

        if animateOverlay {
            DispatchQueue.main.async {
                onConsumedOverlayAnimation()
            }
        }
    }
}
