import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct MapCalibrationDraft: Identifiable {
    let id = UUID()
    let image: UIImage
    let exifCoordinate: CLLocationCoordinate2D?
    let existingRecord: UserMapRecord?
}

private enum CalibrationStage: String, CaseIterable {
    case place
    case pins
}

private enum PinPlacementStep: Equatable {
    case browsing
    case pickingSource
    case pickingTarget(imagePoint: CGPoint)
    case repickingTarget(pinID: UUID, imagePoint: CGPoint)
}

private struct SearchPlaceResult: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let locality: String?
}

// MARK: - Main Calibration Studio View

struct MapCalibrationView: View {
    let draft: MapCalibrationDraft
    let defaultRegionCoordinate: CLLocationCoordinate2D
    let calibrationProfile: ShanghaiDisplayProfile
    let reduceMotion: Bool
    let onSaved: (UserMapRecord) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var workingImage: UIImage
    @State private var roughPlacement: RoughMapPlacement
    @State private var controlPoints: [CalibrationControlPoint]
    @State private var pinUndoStack: [[CalibrationControlPoint]] = []
    @State private var stage: CalibrationStage = .place
    @State private var pinStep: PinPlacementStep = .browsing

    @State private var overlayOpacity: Double = 0.58
    @State private var targetGhostOpacity: Double = 0.16
    @State private var isPeekingBasemap = false

    @State private var currentCenterMapPoint: MKMapPoint
    @State private var currentVisibleMapWidth: Double
    @State private var cameraRequest: CalibrationCameraRequest
    @State private var animateNextOverlayUpdate = false

    // Unsaved changes & overlays
    @State private var hasUnsavedChanges = false
    @State private var isDiscardAlertPresented = false
    @State private var isCropOverlayPresented = false

    // Place search state
    @State private var isSearchExpanded = false
    @State private var searchQuery = ""
    @State private var searchResults: [SearchPlaceResult] = []
    @State private var isSearching = false
    @State private var suggestedRegionLabel: String

    // Save sheet state
    private static let minimumRecommendedPins = 3
    private static let maxPinUndoDepth = 20
    @State private var isFewPinsAlertPresented = false
    @State private var isSaveSheetPresented = false
    @State private var mapTitle: String
    @State private var mapYear: String
    @State private var mapRegion: String
    @State private var isSaving = false
    @State private var saveProgress: Double = 0
    @State private var saveErrorMessage: String?

    init(
        draft: MapCalibrationDraft,
        defaultRegionCoordinate: CLLocationCoordinate2D,
        calibrationProfile: ShanghaiDisplayProfile,
        reduceMotion: Bool,
        onSaved: @escaping (UserMapRecord) -> Void
    ) {
        self.draft = draft
        self.defaultRegionCoordinate = defaultRegionCoordinate
        self.calibrationProfile = calibrationProfile
        self.reduceMotion = reduceMotion
        self.onSaved = onSaved

        let normalized = ImportedMapImageUtilities.redrawUpright(draft.image)
        _workingImage = State(initialValue: normalized)

        if let record = draft.existingRecord {
            _roughPlacement = State(initialValue: record.roughPlacement)
            _controlPoints = State(initialValue: record.controlPoints)
            let rect = record.bounds.mapRect
            _currentCenterMapPoint = State(initialValue: MKMapPoint(x: rect.midX, y: rect.midY))
            _currentVisibleMapWidth = State(initialValue: max(4_000, rect.width * 1.45))
            _cameraRequest = State(initialValue: CalibrationCameraRequest(
                nonce: 1,
                mapRect: rect,
                centerCoordinate: nil,
                animated: false
            ))
            _stage = State(initialValue: record.controlPoints.isEmpty ? .place : .pins)
            _mapTitle = State(initialValue: record.title)
            _mapYear = State(initialValue: record.yearNumber == "USER" ? "" : record.yearNumber)
            _mapRegion = State(initialValue: record.regionLabel)
            _suggestedRegionLabel = State(initialValue: record.regionLabel)
        } else {
            let startCoord = draft.exifCoordinate ?? defaultRegionCoordinate
            let startPoint = MKMapPoint(startCoord)
            let pointsPerMeter = MKMapPointsPerMeterAtLatitude(startCoord.latitude)
            let initialVisibleWidth = max(2_000, 4_000 * pointsPerMeter)
            let initialRough = RoughMapPlacement.initial(
                imageSize: normalized.size,
                around: startPoint,
                visibleMapWidth: initialVisibleWidth
            )
            _roughPlacement = State(initialValue: initialRough)
            _controlPoints = State(initialValue: [])
            _currentCenterMapPoint = State(initialValue: startPoint)
            _currentVisibleMapWidth = State(initialValue: initialVisibleWidth)
            _cameraRequest = State(initialValue: CalibrationCameraRequest(
                nonce: 1,
                mapRect: nil,
                centerCoordinate: startCoord,
                spanMeters: 4_000,
                animated: false
            ))
            _mapTitle = State(initialValue: "")
            _mapYear = State(initialValue: "")
            _mapRegion = State(initialValue: "")
            _suggestedRegionLabel = State(initialValue: "")
        }
    }

    private var fitResult: CalibrationFitResult {
        MapCalibrationSolver.solve(
            imageSize: workingImage.size,
            rough: roughPlacement,
            controlPoints: controlPoints
        )
    }

    private var effectiveOverlayOpacity: Float {
        if isPeekingBasemap { return 0.0 }
        switch stage {
        case .place:
            return Float(overlayOpacity)
        case .pins:
            switch pinStep {
            case .browsing:
                return Float(overlayOpacity)
            case .pickingSource:
                return 0.88
            case .pickingTarget, .repickingTarget:
                return Float(targetGhostOpacity)
            }
        }
    }

    private var isCrosshairInsideImage: Bool {
        fitResult.transform.contains(
            mapPoint: currentCenterMapPoint,
            imageSize: workingImage.size,
            marginPixels: 6
        )
    }

    private var pendingSourceMapPoint: MKMapPoint? {
        switch pinStep {
        case .pickingTarget(let imagePoint), .repickingTarget(_, let imagePoint):
            return fitResult.transform.apply(imagePoint)
        case .browsing, .pickingSource:
            return nil
        }
    }

    private var pinDisplayItems: [CalibrationPinDisplayItem] {
        let fit = fitResult
        let showResiduals = controlPoints.count >= 4
        return controlPoints.enumerated().map { idx, pt in
            CalibrationPinDisplayItem(
                id: pt.id,
                index: idx + 1,
                coordinate: pt.coordinate,
                residualMeters: fit.residualMeters(for: pt.id),
                hasResiduals: showResiduals
            )
        }
    }

    private var hasRecommendedPins: Bool {
        controlPoints.count >= Self.minimumRecommendedPins
    }

    private var canDragRoughSheet: Bool {
        stage == .place && controlPoints.isEmpty
    }

    private var showCrosshair: Bool {
        stage == .pins && pinStep != .browsing
    }

    private var crosshairColor: UIColor {
        switch pinStep {
        case .pickingTarget, .repickingTarget:
            return UIColor.white
        default:
            return MonolithPalette.uiInk
        }
    }

    private var targetStepBannerText: String {
        if case .repickingTarget(let pinID, _) = pinStep,
           let idx = controlPoints.firstIndex(where: { $0.id == pinID }) {
            return AppText.calibrationRepickTargetBanner(index: idx + 1)
        }
        return AppText.calibrationPickTargetBanner
    }

    private var isRepickingTarget: Bool {
        if case .repickingTarget = pinStep { return true }
        return false
    }

    var body: some View {
        ZStack {
            CalibrationMapCanvas(
                image: workingImage,
                transform: fitResult.transform,
                opacity: effectiveOverlayOpacity,
                showBorder: stage == .place || pinStep == .pickingSource,
                isSheetGestureEnabled: canDragRoughSheet,
                showCrosshair: showCrosshair,
                crosshairColor: crosshairColor,
                pendingSourceMapPoint: pendingSourceMapPoint,
                pins: stage == .pins ? pinDisplayItems : [],
                cameraRequest: cameraRequest,
                animateOverlay: animateNextOverlayUpdate && !reduceMotion,
                onVisibleRegionChanged: { centerPoint, visibleWidth in
                    currentCenterMapPoint = centerPoint
                    currentVisibleMapWidth = visibleWidth
                },
                onRoughGesture: { deltaMapX, deltaMapY, scaleFactor, rotationDelta, focalMapPoint in
                    applyRoughGesture(
                        deltaMapX: deltaMapX,
                        deltaMapY: deltaMapY,
                        scaleFactor: scaleFactor,
                        rotationDelta: rotationDelta,
                        focalMapPoint: focalMapPoint
                    )
                },
                onConsumedOverlayAnimation: {
                    animateNextOverlayUpdate = false
                },
                onSelectPin: { pinID in
                    guard pinStep == .browsing,
                          let pt = controlPoints.first(where: { $0.id == pinID }) else { return }
                    focusOnCoordinate(pt.coordinate)
                }
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topChrome
                if isSearchExpanded {
                    searchPanel
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    statusBar
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                }

                Spacer(minLength: 16)

                bottomDock
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            if isCropOverlayPresented {
                MapImageCropOverlay(
                    image: workingImage,
                    reduceMotion: reduceMotion,
                    onCancel: {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            isCropOverlayPresented = false
                        }
                    },
                    onApply: { normalizedRect in
                        applyCrop(normalizedRect: normalizedRect)
                    }
                )
                .transition(.opacity)
                .zIndex(12)
            }

            if isSaveSheetPresented {
                SaveCalibratedMapOverlay(
                    title: $mapTitle,
                    year: $mapYear,
                    region: $mapRegion,
                    fitResult: fitResult,
                    pinCount: controlPoints.count,
                    isSaving: isSaving,
                    progress: saveProgress,
                    errorMessage: saveErrorMessage,
                    onCancel: {
                        guard !isSaving else { return }
                        saveErrorMessage = nil
                        isSaveSheetPresented = false
                    },
                    onSave: {
                        performSave()
                    }
                )
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .fontDesign(.serif)
        .preferredColorScheme(.dark)
        .tint(MonolithPalette.ink)
        .task {
            if suggestedRegionLabel.isEmpty {
                await reverseGeocodeCurrentCenter()
            }
        }
        .alert(AppText.calibrationFewPinsAlertTitle, isPresented: $isFewPinsAlertPresented) {
            Button(AppText.calibrationFewPinsContinueTitle(pinCount: controlPoints.count), role: .cancel) {
                isSearchExpanded = false
                pinStep = .browsing
                stage = .pins
            }
            Button(AppText.calibrationFewPinsSaveAnywayTitle) {
                prepareAndPresentSaveSheet()
            }
        } message: {
            Text(AppText.calibrationFewPinsAlertMessage(
                pinCount: controlPoints.count,
                minimumRecommended: Self.minimumRecommendedPins
            ))
        }
        .alert(AppText.calibrationDiscardAlertTitle, isPresented: $isDiscardAlertPresented) {
            Button(AppText.calibrationDiscardKeepEditingTitle, role: .cancel) {}
            Button(AppText.calibrationDiscardConfirmTitle, role: .destructive) {
                dismiss()
            }
        } message: {
            Text(AppText.calibrationDiscardAlertMessage)
        }
    }

    // MARK: - Top Bar & Search

    private var topChrome: some View {
        HStack(spacing: 8) {
            Button {
                if hasUnsavedChanges {
                    isDiscardAlertPresented = true
                } else {
                    dismiss()
                }
            } label: {
                Text(AppText.cancelLabel)
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(MonolithPalette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 38)
                    .background(
                        Rectangle()
                            .fill(MonolithPalette.surfaceDock)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityIdentifier("calibration.cancel")

            Spacer(minLength: 8)

            // 2-stage switcher
            HStack(spacing: 0) {
                stageTabButton(
                    title: AppText.calibrationStagePlaceTitle,
                    isSelected: stage == .place,
                    identifier: "calibration.stage.place"
                ) {
                    pinStep = .browsing
                    stage = .place
                }

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(width: 1, height: 36)

                stageTabButton(
                    title: AppText.calibrationStagePinsTitle(count: controlPoints.count),
                    isSelected: stage == .pins,
                    identifier: "calibration.stage.pins"
                ) {
                    isSearchExpanded = false
                    stage = .pins
                }
            }
            .background(
                Rectangle()
                    .fill(MonolithPalette.surfaceDock)
                    .overlay(
                        Rectangle()
                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                    )
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func stageTabButton(
        title: String,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isSelected ? MonolithPalette.ink : MonolithPalette.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(
                    ZStack(alignment: .bottom) {
                        Rectangle()
                            .fill(isSelected ? MonolithPalette.surfaceElevated : Color.clear)
                        if isSelected {
                            Rectangle()
                                .fill(MonolithPalette.ink)
                                .frame(height: 1.5)
                        }
                    }
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    isSearchExpanded = true
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.regular))
                        .foregroundStyle(MonolithPalette.inkSecondary)

                    Text(statusPillText)
                        .font(.caption.weight(.regular).monospacedDigit())
                        .foregroundStyle(MonolithPalette.ink.opacity(0.92))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(
                    Rectangle()
                        .fill(MonolithPalette.surfaceDock)
                        .overlay(
                            Rectangle()
                                .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .accessibilityIdentifier("calibration.searchToggle")

            Spacer(minLength: 0)
        }
    }

    private var statusPillText: String {
        if stage == .place {
            return suggestedRegionLabel.isEmpty
                ? AppText.calibrationSearchPlaceholder
                : suggestedRegionLabel
        }
        let fit = fitResult
        return AppText.calibrationFitSummary(
            mode: fit.mode,
            pinCount: controlPoints.count,
            meanErrorMeters: fit.meanErrorMeters
        )
    }

    private var searchPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(MonolithPalette.inkSecondary)

                TextField(AppText.calibrationSearchPlaceholder, text: $searchQuery)
                    .font(.subheadline)
                    .foregroundStyle(MonolithPalette.ink)
                    .submitLabel(.search)
                    .onSubmit {
                        Task { await runPlaceSearch() }
                    }
                    .accessibilityIdentifier("calibration.searchField")

                if isSearching {
                    ProgressView()
                        .scaleEffect(0.75)
                }

                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        isSearchExpanded = false
                        searchResults = []
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MonolithPalette.inkMuted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if !searchResults.isEmpty {
                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(height: 1)

                VStack(spacing: 0) {
                    ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, item in
                        Button {
                            selectSearchResult(item)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin")
                                    .font(.caption)
                                    .foregroundStyle(MonolithPalette.inkSecondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(MonolithPalette.ink)
                                        .lineLimit(1)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(MonolithPalette.inkMuted)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < searchResults.count - 1 {
                            Rectangle()
                                .fill(MonolithPalette.hairlineSubtle)
                                .frame(height: 1)
                        }
                    }
                }
            }
        }
        .background(
            Rectangle()
                .fill(MonolithPalette.surfaceOverlay)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                )
        )
    }

    // MARK: - Bottom Dock

    @ViewBuilder
    private var bottomDock: some View {
        switch stage {
        case .place:
            stage1BottomDock
        case .pins:
            stage2BottomDock
        }
    }

    private var stage1BottomDock: some View {
        VStack(spacing: 10) {
            if !controlPoints.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "pin")
                        .font(.caption)
                        .foregroundStyle(MonolithPalette.inkSecondary)
                    Text(AppText.calibrationPinsLockNotice)
                        .font(.caption)
                        .foregroundStyle(MonolithPalette.ink.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        clearAllPins()
                    } label: {
                        Text(AppText.calibrationResetPinsTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(MonolithPalette.destructive)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.destructive.opacity(0.10))
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.destructive.opacity(0.45), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                }
            } else {
                Text(AppText.calibrationStage1Hint)
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if controlPoints.isEmpty {
                HStack(spacing: 8) {
                    Button {
                        bringSheetToCurrentCenter()
                    } label: {
                        Label(AppText.calibrationCenterSheetHere, systemImage: "scope")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 38)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surfaceElevated)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.centerHere")

                    Button {
                        rotateImage90Clockwise()
                    } label: {
                        Label(AppText.calibrationRotate90Label, systemImage: "rotate.right")
                            .font(.caption.weight(.regular))
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 38)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surface)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.rotate90")

                    Button {
                        isSearchExpanded = false
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            isCropOverlayPresented = true
                        }
                    } label: {
                        Label(AppText.calibrationCropLabel, systemImage: "crop")
                            .font(.caption.weight(.regular))
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 38)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surface)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.crop")

                    Spacer(minLength: 0)
                }
            }

            // Opacity + Hold-to-Peek row
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkMuted)

                Slider(value: $overlayOpacity, in: 0.15...1.0)
                    .tint(MonolithPalette.ink)

                PeekHoldIconButton(
                    isPeeking: isPeekingBasemap,
                    accessibilityLabel: AppText.calibrationPeekHoldLabel
                ) { pressing in
                    isPeekingBasemap = pressing
                }
                .frame(width: 40, height: 40)
            }

            // Primary progression + secondary early save row
            HStack(spacing: 8) {
                Button {
                    requestSave()
                } label: {
                    Text(AppText.saveLabel)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(MonolithPalette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .background(
                            Rectangle()
                                .fill(MonolithPalette.surfaceElevated)
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityIdentifier("calibration.earlySave")

                Button {
                    isSearchExpanded = false
                    pinStep = .browsing
                    stage = .pins
                } label: {
                    HStack(spacing: 6) {
                        Text(
                            controlPoints.isEmpty
                                ? AppText.calibrationNextPinsTitle
                                : AppText.calibrationContinueToPinsTitle(count: controlPoints.count)
                        )
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(MonolithPalette.inkOnInverted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        Rectangle()
                            .fill(MonolithPalette.ink)
                    )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityIdentifier("calibration.nextPins")
            }
        }
        .padding(14)
        .background(dockBackground)
    }

    @ViewBuilder
    private var stage2BottomDock: some View {
        switch pinStep {
        case .browsing:
            stage2BrowsingDock
        case .pickingSource:
            stage2PickingSourceDock
        case .pickingTarget, .repickingTarget:
            stage2PickingTargetDock
        }
    }

    private var stage2BrowsingDock: some View {
        VStack(spacing: 10) {
            if !pinDisplayItems.isEmpty || !pinUndoStack.isEmpty {
                HStack(spacing: 8) {
                    if !pinDisplayItems.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(pinDisplayItems, id: \.id) { item in
                                    pinChip(for: item)
                                }
                            }
                        }
                    } else {
                        Spacer(minLength: 0)
                    }

                    if !pinUndoStack.isEmpty {
                        Button {
                            undoLastPinChange()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 11, weight: .medium))
                                Text(AppText.calibrationUndoPinLabel)
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surfaceElevated)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("calibration.undoPin")
                    }
                }
            }

            if !hasRecommendedPins {
                Text(AppText.calibrationRecommendedPinsHint(
                    currentCount: controlPoints.count,
                    minimumRecommended: Self.minimumRecommendedPins
                ))
                .font(.caption.monospacedDigit())
                .foregroundStyle(MonolithPalette.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("calibration.pinsRecommendationHint")
            }

            // Compact Stage 2 opacity slider row
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkMuted)

                Slider(value: $overlayOpacity, in: 0.15...1.0)
                    .tint(MonolithPalette.ink)
            }

            HStack(spacing: 8) {
                if !hasRecommendedPins {
                    Button {
                        requestSave()
                    } label: {
                        Text(AppText.saveLabel)
                            .font(.subheadline.weight(.regular))
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surfaceElevated)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.earlySave")

                    Button {
                        isSearchExpanded = false
                        pinStep = .pickingSource
                    } label: {
                        Label(AppText.calibrationAddAnotherPinTitle, systemImage: "plus.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .tracking(0.6)
                            .foregroundStyle(MonolithPalette.inkOnInverted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.ink)
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.addPin")
                } else {
                    Button {
                        isSearchExpanded = false
                        pinStep = .pickingSource
                    } label: {
                        Label(AppText.calibrationAddAnotherPinTitle, systemImage: "plus.viewfinder")
                            .font(.subheadline.weight(.regular))
                            .foregroundStyle(MonolithPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.surfaceElevated)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.addPin")

                    Button {
                        requestSave()
                    } label: {
                        Text(AppText.calibrationFinishAndSaveTitle)
                            .font(.subheadline.weight(.semibold))
                            .tracking(0.6)
                            .foregroundStyle(MonolithPalette.inkOnInverted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.ink)
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("calibration.finishSave")
                }

                PeekHoldIconButton(
                    isPeeking: isPeekingBasemap,
                    accessibilityLabel: AppText.calibrationPeekHoldLabel
                ) { pressing in
                    isPeekingBasemap = pressing
                }
                .frame(width: 46, height: 46)
            }
        }
        .padding(14)
        .background(dockBackground)
    }

    private func pinChip(for item: CalibrationPinDisplayItem) -> some View {
        HStack(spacing: 0) {
            Button {
                focusOnCoordinate(item.coordinate)
            } label: {
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(item.swiftUIColor)
                        .frame(width: 6, height: 6)
                    Text("#\(item.index)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .fontDesign(.default)
                        .foregroundStyle(MonolithPalette.ink)
                    if item.hasResiduals, let err = item.residualMeters {
                        Text("±\(Int(err.rounded()))m")
                            .font(.caption2.monospacedDigit())
                            .fontDesign(.default)
                            .foregroundStyle(MonolithPalette.inkSecondary)
                    }
                }
                .padding(.leading, 9)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(width: 1, height: 16)

            Button {
                beginRepickingTarget(for: item.id)
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppText.calibrationRetargetPinAccessibilityLabel(index: item.index))
            .accessibilityIdentifier("calibration.pin.\(item.index).retarget")

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(width: 1, height: 16)

            Button {
                deletePin(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .frame(width: 26, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("calibration.pin.\(item.index).delete")
        }
        .background(
            Rectangle()
                .fill(MonolithPalette.surfaceElevated)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                )
        )
    }

    private var stage2PickingSourceDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isCrosshairInsideImage ? "scope" : "exclamationmark.triangle")
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(isCrosshairInsideImage ? MonolithPalette.ink : MonolithPalette.accuracyFair)

                Text(isCrosshairInsideImage ? AppText.calibrationPickSourceBanner : AppText.calibrationPickSourceOutsideHint)
                    .font(.caption.weight(.regular))
                    .foregroundStyle(MonolithPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button {
                    pinStep = .browsing
                } label: {
                    Text(AppText.cancelLabel)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(MonolithPalette.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(
                            Rectangle()
                                .fill(MonolithPalette.surfaceElevated)
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())

                Button {
                    lockSourcePointAtCrosshair()
                } label: {
                    Label(AppText.calibrationLockMapPointTitle, systemImage: "pin")
                        .font(.subheadline.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(
                            isCrosshairInsideImage
                                ? MonolithPalette.inkOnInverted
                                : MonolithPalette.inkMuted
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            Rectangle()
                                .fill(
                                    isCrosshairInsideImage
                                        ? MonolithPalette.ink
                                        : MonolithPalette.surfaceElevated
                                )
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(
                                            isCrosshairInsideImage ? Color.clear : MonolithPalette.hairline,
                                            lineWidth: 1
                                        )
                                )
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .disabled(!isCrosshairInsideImage)
                .accessibilityIdentifier("calibration.lockSource")
            }
        }
        .padding(14)
        .background(dockBackground)
    }

    private var stage2PickingTargetDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(MonolithPalette.ink)

                Text(targetStepBannerText)
                    .font(.caption.weight(.regular))
                    .foregroundStyle(MonolithPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Button {
                    // Cycle ghost visibility: 16% -> 0% -> 42%
                    if targetGhostOpacity > 0.3 {
                        targetGhostOpacity = 0.0
                    } else if targetGhostOpacity < 0.05 {
                        targetGhostOpacity = 0.16
                    } else {
                        targetGhostOpacity = 0.42
                    }
                } label: {
                    Image(systemName: targetGhostOpacity < 0.05 ? "eye.slash" : "eye")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MonolithPalette.ink)
                        .frame(width: 36, height: 36)
                        .background(
                            Rectangle()
                                .fill(MonolithPalette.surfaceElevated)
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityLabel(AppText.calibrationGhostToggleLabel)
            }

            HStack(spacing: 8) {
                Button {
                    pinStep = isRepickingTarget ? .browsing : .pickingSource
                } label: {
                    Text(isRepickingTarget ? AppText.cancelLabel : AppText.backLabel)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(MonolithPalette.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(
                            Rectangle()
                                .fill(MonolithPalette.surfaceElevated)
                                .overlay(
                                    Rectangle()
                                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityIdentifier("calibration.backStep")

                Button {
                    commitTargetPointAtCrosshair()
                } label: {
                    Text(AppText.calibrationMatchHereTitle)
                        .font(.subheadline.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(MonolithPalette.inkOnInverted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            Rectangle()
                                .fill(MonolithPalette.ink)
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityIdentifier("calibration.matchTarget")
            }
        }
        .padding(14)
        .background(dockBackground)
    }

    private var dockBackground: some View {
        Rectangle()
            .fill(MonolithPalette.surfaceDock)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }

    // MARK: - Actions & Math Updates

    private func applyRoughGesture(
        deltaMapX: Double,
        deltaMapY: Double,
        scaleFactor: Double,
        rotationDelta: Double,
        focalMapPoint: MKMapPoint
    ) {
        guard controlPoints.isEmpty else { return }

        var next = roughPlacement
        // Translate first
        next.centerX += deltaMapX
        next.centerY += deltaMapY

        // Apply scale & rotation around the focal point so the map feels anchored under the user's fingers
        if abs(scaleFactor - 1.0) > 1e-5 || abs(rotationDelta) > 1e-5 {
            let clampedScale = max(0.02, min(50.0, scaleFactor))
            let newMpp = max(0.05, min(500_000.0, next.mapPointsPerPixel * clampedScale))
            let effectiveScale = newMpp / max(1e-9, next.mapPointsPerPixel)

            let vx = next.centerX - focalMapPoint.x
            let vy = next.centerY - focalMapPoint.y
            let cosR = cos(rotationDelta)
            let sinR = sin(rotationDelta)
            let rvx = (vx * cosR - vy * sinR) * effectiveScale
            let rvy = (vx * sinR + vy * cosR) * effectiveScale

            next.centerX = focalMapPoint.x + rvx
            next.centerY = focalMapPoint.y + rvy
            next.mapPointsPerPixel = newMpp
            next.rotationRadians += rotationDelta
        }

        roughPlacement = next
        hasUnsavedChanges = true
    }

    private func bringSheetToCurrentCenter() {
        guard controlPoints.isEmpty else { return }
        animateNextOverlayUpdate = true
        roughPlacement = RoughMapPlacement.initial(
            imageSize: workingImage.size,
            around: currentCenterMapPoint,
            visibleMapWidth: currentVisibleMapWidth
        )
        hasUnsavedChanges = true
    }

    private func rotateImage90Clockwise() {
        guard controlPoints.isEmpty else { return }
        workingImage = ImportedMapImageUtilities.rotatedClockwise90(workingImage)
        hasUnsavedChanges = true
    }

    private func applyCrop(normalizedRect: CGRect) {
        guard controlPoints.isEmpty else {
            isCropOverlayPresented = false
            return
        }
        let oldSize = workingImage.size
        let oldTransform = roughPlacement.affineTransform(imageSize: oldSize)

        let clampedRect = normalizedRect.standardized
        let minX = max(0, min(1, clampedRect.minX))
        let minY = max(0, min(1, clampedRect.minY))
        let maxX = max(0, min(1, clampedRect.maxX))
        let maxY = max(0, min(1, clampedRect.maxY))
        let midX = (minX + maxX) * 0.5
        let midY = (minY + maxY) * 0.5

        let cropped = ImportedMapImageUtilities.cropped(workingImage, normalizedRect: normalizedRect)
        if cropped.size.width > 0, cropped.size.height > 0 {
            let cropCenterInOldPx = CGPoint(x: midX * oldSize.width, y: midY * oldSize.height)
            let newCenter = oldTransform.apply(cropCenterInOldPx)
            workingImage = cropped
            roughPlacement.centerX = newCenter.x
            roughPlacement.centerY = newCenter.y
            hasUnsavedChanges = true
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            isCropOverlayPresented = false
        }
    }

    private func pushPinUndoSnapshot() {
        pinUndoStack.append(controlPoints)
        if pinUndoStack.count > Self.maxPinUndoDepth {
            pinUndoStack.removeFirst(pinUndoStack.count - Self.maxPinUndoDepth)
        }
    }

    private func undoLastPinChange() {
        guard let previous = pinUndoStack.popLast() else { return }
        animateNextOverlayUpdate = true
        controlPoints = previous
        pinStep = .browsing
        hasUnsavedChanges = true
    }

    private func lockSourcePointAtCrosshair() {
        guard let imagePoint = fitResult.transform.inverse(currentCenterMapPoint) else { return }
        let clampedX = max(0, min(Double(workingImage.size.width), Double(imagePoint.x)))
        let clampedY = max(0, min(Double(workingImage.size.height), Double(imagePoint.y)))
        pinStep = .pickingTarget(imagePoint: CGPoint(x: clampedX, y: clampedY))
    }

    private func beginRepickingTarget(for pinID: UUID) {
        guard let pt = controlPoints.first(where: { $0.id == pinID }) else { return }
        isSearchExpanded = false
        focusOnCoordinate(pt.coordinate)
        pinStep = .repickingTarget(pinID: pt.id, imagePoint: pt.imagePoint)
    }

    private func commitTargetPointAtCrosshair() {
        switch pinStep {
        case .pickingTarget(let imagePoint):
            pushPinUndoSnapshot()
            let newPin = CalibrationControlPoint(
                imageX: Double(imagePoint.x),
                imageY: Double(imagePoint.y),
                mapX: currentCenterMapPoint.x,
                mapY: currentCenterMapPoint.y
            )
            animateNextOverlayUpdate = true
            controlPoints.append(newPin)
            hasUnsavedChanges = true
            pinStep = .browsing

        case .repickingTarget(let pinID, let imagePoint):
            guard let idx = controlPoints.firstIndex(where: { $0.id == pinID }) else {
                pinStep = .browsing
                return
            }
            pushPinUndoSnapshot()
            controlPoints[idx] = CalibrationControlPoint(
                id: pinID,
                imageX: Double(imagePoint.x),
                imageY: Double(imagePoint.y),
                mapX: currentCenterMapPoint.x,
                mapY: currentCenterMapPoint.y
            )
            animateNextOverlayUpdate = true
            hasUnsavedChanges = true
            pinStep = .browsing

        case .browsing, .pickingSource:
            break
        }
    }

    private func deletePin(id: UUID) {
        guard controlPoints.contains(where: { $0.id == id }) else { return }
        pushPinUndoSnapshot()
        animateNextOverlayUpdate = true
        controlPoints.removeAll { $0.id == id }
        hasUnsavedChanges = true
    }

    private func clearAllPins() {
        guard !controlPoints.isEmpty else { return }
        pushPinUndoSnapshot()
        // Capture current fitted center/scale/rotation back into roughPlacement so clearing pins doesn't jump wildly.
        let currentTransform = fitResult.transform
        let centerPx = CGPoint(x: workingImage.size.width * 0.5, y: workingImage.size.height * 0.5)
        let centerMp = currentTransform.apply(centerPx)
        roughPlacement = RoughMapPlacement(
            centerX: centerMp.x,
            centerY: centerMp.y,
            mapPointsPerPixel: currentTransform.averageMapPointsPerPixel,
            rotationRadians: atan2(currentTransform.c, currentTransform.a)
        )
        animateNextOverlayUpdate = true
        controlPoints.removeAll()
        pinStep = .browsing
        hasUnsavedChanges = true
    }

    private func focusOnCoordinate(_ coordinate: CLLocationCoordinate2D) {
        cameraRequest = CalibrationCameraRequest(
            nonce: cameraRequest.nonce + 1,
            mapRect: nil,
            centerCoordinate: coordinate,
            spanMeters: 1_200,
            animated: !reduceMotion
        )
    }

    private func runPlaceSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let response = try? await MKLocalSearch(request: request).start() {
            searchResults = response.mapItems.prefix(5).map { item in
                let coord: CLLocationCoordinate2D
                if #available(iOS 26.0, *) {
                    coord = item.location.coordinate
                } else {
                    coord = item.placemark.coordinate
                }
                let subtitle = [item.placemark.locality, item.placemark.administrativeArea, item.placemark.country]
                    .compactMap { $0 }
                    .joined(separator: ", ")
                return SearchPlaceResult(
                    title: item.name ?? query,
                    subtitle: subtitle,
                    coordinate: coord,
                    locality: item.placemark.locality ?? item.name
                )
            }
        }
    }

    private func selectSearchResult(_ item: SearchPlaceResult) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            isSearchExpanded = false
            searchResults = []
        }
        suggestedRegionLabel = item.locality ?? item.title

        let targetPoint = MKMapPoint(item.coordinate)
        let pointsPerMeter = MKMapPointsPerMeterAtLatitude(item.coordinate.latitude)
        let spanMeters: CLLocationDistance = 4_000
        let targetVisibleWidth = max(2_000, spanMeters * pointsPerMeter)

        if controlPoints.isEmpty {
            animateNextOverlayUpdate = true
            roughPlacement = RoughMapPlacement.initial(
                imageSize: workingImage.size,
                around: targetPoint,
                visibleMapWidth: targetVisibleWidth
            )
            hasUnsavedChanges = true
        }

        cameraRequest = CalibrationCameraRequest(
            nonce: cameraRequest.nonce + 1,
            mapRect: nil,
            centerCoordinate: item.coordinate,
            spanMeters: spanMeters,
            animated: !reduceMotion
        )
    }

    private func reverseGeocodeCurrentCenter() async {
        let coord = currentCenterMapPoint.coordinate
        guard CLLocationCoordinate2DIsValid(coord) else { return }
        let geocoder = CLGeocoder()
        if let placemarks = try? await geocoder.reverseGeocodeLocation(
            CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        ), let first = placemarks.first {
            let label = first.locality ?? first.subAdministrativeArea ?? first.administrativeArea
            if let label, !label.isEmpty, suggestedRegionLabel.isEmpty {
                suggestedRegionLabel = label
            }
        }
    }

    private func requestSave() {
        isSearchExpanded = false
        pinStep = .browsing
        if hasRecommendedPins {
            prepareAndPresentSaveSheet()
        } else {
            isFewPinsAlertPresented = true
        }
    }

    private func prepareAndPresentSaveSheet() {
        isSearchExpanded = false
        pinStep = .browsing
        saveErrorMessage = nil
        if mapTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !suggestedRegionLabel.isEmpty {
                mapTitle = suggestedRegionLabel
            } else {
                mapTitle = AppText.userMapDefaultTitle
            }
        }
        if mapRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            mapRegion = suggestedRegionLabel.isEmpty ? AppText.userMapDefaultRegion : suggestedRegionLabel
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            isSaveSheetPresented = true
        }
    }

    private func performSave() {
        guard !isSaving else { return }
        saveErrorMessage = nil
        let finalTitle = mapTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppText.userMapDefaultTitle
            : mapTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalYear = mapYear.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalRegion = mapRegion.trimmingCharacters(in: .whitespacesAndNewlines)

        let imageSnapshot = workingImage
        let roughSnapshot = roughPlacement
        let pinsSnapshot = controlPoints
        let fitSnapshot = fitResult
        let existingSnapshot = draft.existingRecord
        let profileSnapshot = calibrationProfile

        isSaving = true
        saveProgress = 0.05

        Task.detached(priority: .userInitiated) {
            do {
                let record = try UserMapStorage.shared.saveMap(
                    existingRecord: existingSnapshot,
                    image: imageSnapshot,
                    title: finalTitle,
                    yearNumber: finalYear,
                    regionLabel: finalRegion,
                    roughPlacement: roughSnapshot,
                    controlPoints: pinsSnapshot,
                    fitResult: fitSnapshot,
                    calibrationProfile: profileSnapshot,
                    onProgress: { progress in
                        Task { @MainActor in
                            saveProgress = progress
                        }
                    }
                )
                await MainActor.run {
                    isSaving = false
                    isSaveSheetPresented = false
                    onSaved(record)
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    saveErrorMessage = error.localizedDescription
                }
            }
        }
    }
}
