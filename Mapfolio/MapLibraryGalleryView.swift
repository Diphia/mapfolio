import CoreLocation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MapLibraryGalleryView: View {
    @ObservedObject var store: HistoricalMapLibraryStore
    let calibrationProfile: ShanghaiDisplayProfile
    let defaultCalibrationCoordinate: CLLocationCoordinate2D
    let reduceMotion: Bool
    let onFocusMap: (HistoricalMapArchive) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var inspectedMapID: String?
    @State private var previewsByID: [String: UIImage] = [:]

    @State private var isPhotosPickerPresented = false
    @State private var isFileImporterPresented = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var calibrationDraft: MapCalibrationDraft?
    @State private var showImportFailureAlert = false
    @State private var importFailureTitle = AppText.calibrationImportFailedTitle
    @State private var importFailureMessage = AppText.calibrationImportFailedMessage
    @State private var pendingDeleteMap: HistoricalMapArchive?
    @State private var editingMetadataMap: HistoricalMapArchive?
    @State private var isAboutPresented = false

    private let useSampleImportForUITests = ProcessInfo.processInfo.arguments.contains("-UITestingEnableSampleImport")

    private var inspectedMap: HistoricalMapArchive? {
        guard let inspectedMapID else { return nil }
        return store.catalog.first(where: { $0.id == inspectedMapID })
    }

    var body: some View {
        ZStack {
            MonolithPalette.canvas
                .ignoresSafeArea()

            if let map = inspectedMap {
                detailScreen(for: map)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.985))
                    )
            } else {
                overviewScreen
                    .transition(.opacity)
            }
        }
        .fontDesign(.serif)
        .preferredColorScheme(.dark)
        .tint(MonolithPalette.ink)
        .sensoryFeedback(.selection, trigger: store.layerStateFingerprint)
        .onAppear {
            if store.selectedMapID == nil {
                store.selectMap(store.catalog.first?.id)
            }
            seedCachedPreviews()
        }
        .onChange(of: store.catalog.map(\.id)) { _, ids in
            if let current = inspectedMapID, !ids.contains(current) {
                inspectedMapID = nil
            }
            if let current = store.selectedMapID, !ids.contains(current) {
                store.selectMap(ids.first)
            } else if store.selectedMapID == nil {
                store.selectMap(ids.first)
            }
            seedCachedPreviews()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await loadPickedPhoto(newItem)
            }
        }
        .task(id: store.catalog.map(\.id)) {
            await loadMissingPreviews()
        }
        .photosPicker(
            isPresented: $isPhotosPickerPresented,
            selection: $selectedPhotoItem,
            matching: .images,
            photoLibrary: .shared()
        )
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.image, .pdf]
        ) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $isAboutPresented) {
            MapfolioAboutSheet(reduceMotion: reduceMotion)
        }
        .sheet(item: $editingMetadataMap) { map in
            EditUserMapMetadataSheet(
                map: map,
                reduceMotion: reduceMotion,
                onSave: { title, year, region in
                    _ = try store.updateUserMapMetadata(
                        id: map.id,
                        title: title,
                        yearNumber: year,
                        regionLabel: region
                    )
                }
            )
        }
        .fullScreenCover(item: $calibrationDraft) { draft in
            MapCalibrationView(
                draft: draft,
                defaultRegionCoordinate: defaultCalibrationCoordinate,
                calibrationProfile: calibrationProfile,
                reduceMotion: reduceMotion,
                onSaved: { record in
                    let archive = store.upsertUserMap(record: record)
                    previewsByID.removeValue(forKey: archive.id)
                    inspectedMapID = archive.id
                    Task {
                        if let rendered = await MapSheetPreviewLoader.shared.loadPreview(for: archive) {
                            previewsByID[archive.id] = rendered
                        }
                    }
                }
            )
        }
        .alert(importFailureTitle, isPresented: $showImportFailureAlert) {
            Button(AppText.locationAlertOK, role: .cancel) {}
        } message: {
            Text(importFailureMessage)
        }
        .alert(
            AppText.deleteMapAlertTitle,
            isPresented: Binding(
                get: { pendingDeleteMap != nil },
                set: { if !$0 { pendingDeleteMap = nil } }
            ),
            presenting: pendingDeleteMap
        ) { target in
            Button(AppText.deleteMapTitle, role: .destructive) {
                previewsByID.removeValue(forKey: target.id)
                if inspectedMapID == target.id {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        inspectedMapID = nil
                    }
                }
                store.deleteUserMap(id: target.id)
                pendingDeleteMap = nil
            }
            Button(AppText.cancelLabel, role: .cancel) {
                pendingDeleteMap = nil
            }
        } message: { target in
            Text(AppText.deleteMapAlertMessage(title: target.title))
        }
    }

    // MARK: - Level 1: Full-Screen Overview (Grid & List)

    private var overviewScreen: some View {
        VStack(spacing: 0) {
            overviewHeaderBar

            if store.catalog.isEmpty {
                emptyLibraryView
            } else {
                overviewContent
            }
        }
    }

    private var overviewHeaderBar: some View {
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(AppText.libraryLabel)
                    .font(.footnote.weight(.medium))
                    .tracking(1.4)
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)

                if !store.catalog.isEmpty {
                    Text(String(format: "%02d / %02d", store.enabledCount, store.catalog.count))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(MonolithPalette.inkMuted)
                        .lineLimit(1)
                        .accessibilityLabel(AppText.activeLayersCount(enabled: store.enabledCount, total: store.catalog.count))
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            HStack(spacing: 0) {
                aboutButton

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(width: 1, height: 34)

                importPhotoButton

                if !store.catalog.isEmpty {
                    Rectangle()
                        .fill(MonolithPalette.hairline)
                        .frame(width: 1, height: 34)

                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) {
                            store.toggleOverviewLayout()
                        }
                    } label: {
                        Image(systemName: store.overviewLayout == .grid ? "list.bullet" : "square.grid.2x2")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(MonolithPalette.ink.opacity(0.88))
                            .frame(width: 36, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
                    .accessibilityIdentifier("archive.library.viewToggle")
                    .accessibilityLabel(AppText.overviewLayoutToggleLabel(layout: store.overviewLayout))
                }

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(width: 1, height: 34)

                closeLibraryButton
            }
            .background(MonolithPalette.canvas)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
            )
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var aboutButton: some View {
        Button {
            isAboutPresented = true
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(MonolithPalette.inkSecondary)
                .frame(width: 36, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("archive.library.about")
        .accessibilityLabel(AppText.aboutLabel)
    }

    private var closeLibraryButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MonolithPalette.ink)
                .frame(width: 36, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("archive.library.close")
        .accessibilityLabel(AppText.doneLabel)
    }

    @ViewBuilder
    private var importPhotoButton: some View {
        let iconView = Image(systemName: "plus")
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(MonolithPalette.ink)
            .frame(width: 36, height: 34)
            .contentShape(Rectangle())

        if useSampleImportForUITests {
            Button {
                calibrationDraft = MapCalibrationDraft(
                    image: ImportedMapImageUtilities.makeSampleTestMapImage(),
                    exifCoordinate: CLLocationCoordinate2D(latitude: 31.236, longitude: 121.482),
                    existingRecord: nil
                )
            } label: {
                iconView
            }
            .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
            .accessibilityIdentifier("archive.library.import")
            .accessibilityLabel(AppText.importMapLabel)
        } else {
            Menu {
                Button {
                    isPhotosPickerPresented = true
                } label: {
                    Label(AppText.importFromPhotosTitle, systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("archive.library.import.photos")

                Button {
                    isFileImporterPresented = true
                } label: {
                    Label(AppText.importFromFilesTitle, systemImage: "doc")
                }
                .accessibilityIdentifier("archive.library.import.files")
            } label: {
                iconView
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("archive.library.import")
            .accessibilityLabel(AppText.importMapLabel)
        }
    }

    private var overviewContent: some View {
        GeometryReader { proxy in
            let columnCount = proxy.size.width > 560 ? 3 : 2
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    if !store.hasEnabledOverlay {
                        allDisabledNoticeStrip
                            .transition(.opacity)
                    }

                    if store.overviewLayout == .grid {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(store.catalog) { map in
                                let mapState = store.state(for: map)
                                let isSelected = map.id == store.selectedMapID

                                Button {
                                    openMapDetail(map)
                                } label: {
                                    OverviewGridCard(
                                        map: map,
                                        previewImage: previewsByID[map.id],
                                        displayMode: mapState.displayMode,
                                        isSelected: isSelected
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("archive.library.grid.\(map.id)")
                                .accessibilityLabel(
                                    AppText.gridCardAccessibilityLabel(
                                        displayTitle: map.displayTitle,
                                        modeTitle: mapState.displayMode.title
                                    )
                                )
                            }
                        }
                        .accessibilityIdentifier("archive.library.grid")
                        .transition(.opacity)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(store.catalog) { map in
                                let mapState = store.state(for: map)
                                let isSelected = map.id == store.selectedMapID

                                Button {
                                    openMapDetail(map)
                                } label: {
                                    OverviewListRow(
                                        map: map,
                                        previewImage: previewsByID[map.id],
                                        displayMode: mapState.displayMode,
                                        isSelected: isSelected
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("archive.library.list.\(map.id)")
                                .accessibilityLabel(
                                    AppText.gridCardAccessibilityLabel(
                                        displayTitle: map.displayTitle,
                                        modeTitle: mapState.displayMode.title
                                    )
                                )
                            }
                        }
                        .accessibilityIdentifier("archive.library.list")
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
    }

    // MARK: - Level 2: Single-Map Detail & 3D Inspection

    private func detailScreen(for map: HistoricalMapArchive) -> some View {
        VStack(spacing: 0) {
            detailHeaderBar

            GeometryReader { proxy in
                let isLandscape = proxy.size.width > 560 && proxy.size.height < 540
                let useScrollablePlacard = dynamicTypeSize.isAccessibilitySize || proxy.size.height < 620
                let maxEditorialWidth = min(proxy.size.width, 480)

                if isLandscape {
                    HStack(alignment: .center, spacing: 24) {
                        InteractiveMapSheetStage(
                            map: map,
                            previewImage: previewsByID[map.id],
                            displayMode: store.state(for: map).displayMode,
                            isAvailable: map.bundleURL != nil,
                            reduceMotion: reduceMotion
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .id(map.id)

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 14) {
                                if !store.hasEnabledOverlay {
                                    allDisabledNoticeStrip
                                        .transition(.opacity)
                                }

                                detailPlacard(for: map)
                            }
                            .padding(.vertical, 10)
                            .padding(.trailing, 22)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: min(max(300, proxy.size.width * 0.44), 420))
                    }
                    .padding(.leading, 22)
                } else {
                    VStack(spacing: 0) {
                        if !store.hasEnabledOverlay {
                            allDisabledNoticeStrip
                                .frame(maxWidth: maxEditorialWidth)
                                .padding(.horizontal, 22)
                                .padding(.top, 8)
                                .transition(.opacity)
                        }

                        if useScrollablePlacard {
                            InteractiveMapSheetStage(
                                map: map,
                                previewImage: previewsByID[map.id],
                                displayMode: store.state(for: map).displayMode,
                                isAvailable: map.bundleURL != nil,
                                reduceMotion: reduceMotion
                            )
                            .frame(height: max(180, min(proxy.size.height * 0.36, 280)))
                            .frame(maxWidth: .infinity)
                            .id(map.id)

                            ScrollView(.vertical, showsIndicators: false) {
                                detailPlacard(for: map)
                                    .frame(maxWidth: maxEditorialWidth)
                                    .padding(.horizontal, 22)
                                    .padding(.top, 8)
                                    .padding(.bottom, 26)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        } else {
                            InteractiveMapSheetStage(
                                map: map,
                                previewImage: previewsByID[map.id],
                                displayMode: store.state(for: map).displayMode,
                                isAvailable: map.bundleURL != nil,
                                reduceMotion: reduceMotion
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .id(map.id)

                            detailPlacard(for: map)
                                .frame(maxWidth: maxEditorialWidth)
                                .padding(.horizontal, 22)
                                .padding(.top, 10)
                                .padding(.bottom, 26)
                                .layoutPriority(1)
                        }
                    }
                }
            }
        }
    }

    private var detailHeaderBar: some View {
        HStack(spacing: 12) {
            Button {
                closeMapDetail()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                    Text(AppText.libraryLabel)
                        .font(.footnote.weight(.medium))
                        .tracking(1.0)
                        .lineLimit(1)
                }
                .foregroundStyle(MonolithPalette.inkSecondary)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(MonolithPalette.canvas)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("archive.library.back")
            .accessibilityLabel(AppText.backLabel)

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                closeLibraryButton
            }
            .background(MonolithPalette.canvas)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
            )
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func detailPlacard(for map: HistoricalMapArchive) -> some View {
        let total = store.catalog.count
        let index = store.catalog.firstIndex(where: { $0.id == map.id }) ?? 0
        let rankFromTop = max(1, total - index)

        return EditorialMapPlacard(
            map: map,
            state: store.state(for: map),
            reduceMotion: reduceMotion,
            showLayerOrder: total > 1,
            layerRankFromTop: rankFromTop,
            totalLayers: total,
            canMoveUp: store.canMoveMap(id: map.id, offset: 1),
            canMoveDown: store.canMoveMap(id: map.id, offset: -1),
            onSelectDisplayMode: { mode in
                store.setDisplayMode(mode, for: map.id)
            },
            onFocus: {
                onFocusMap(map)
            },
            onEditInfo: {
                editingMetadataMap = map
            },
            onRecalibrate: {
                startRecalibration(for: map)
            },
            onDelete: {
                pendingDeleteMap = map
            },
            onMoveUp: {
                store.moveMap(id: map.id, offset: 1)
            },
            onMoveDown: {
                store.moveMap(id: map.id, offset: -1)
            },
            onBringToFront: {
                store.bringMapToFront(id: map.id)
            }
        )
        .id(map.id)
    }

    private func openMapDetail(_ map: HistoricalMapArchive) {
        store.selectMap(map.id)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            inspectedMapID = map.id
        }
    }

    private func closeMapDetail() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) {
            inspectedMapID = nil
        }
    }

    // MARK: - Shared Notices & Empty State

    private var allDisabledNoticeStrip: some View {
        HStack(spacing: 10) {
            Text(AppText.modernBasemapOnlyNotice)
                .font(.caption)
                .foregroundStyle(MonolithPalette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if store.hasAnyAvailableMap {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                        store.enableAllAvailableMaps()
                    }
                } label: {
                    Text(AppText.enableAllTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MonolithPalette.ink)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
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
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("archive.library.enableAll")
                .accessibilityLabel(AppText.enableAllAccessibilityLabel)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .background(
            Rectangle()
                .fill(MonolithPalette.surface)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.library.disabledState")
    }

    private var emptyLibraryView: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 24)

            Image(systemName: "map")
                .font(.system(size: 32, weight: .ultraLight))
                .foregroundStyle(MonolithPalette.inkMuted)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(AppText.emptyLibraryTitle)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(MonolithPalette.ink)

                Text(AppText.emptyLibraryMessage)
                    .font(.footnote)
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                store.restoreCatalogDefaults()
            } label: {
                Text(AppText.restoreBuiltInMapsTitle)
                    .font(.subheadline.weight(.semibold))
                    .tracking(1.0)
                    .foregroundStyle(MonolithPalette.inkOnInverted)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 46)
            }
            .buttonStyle(MonolithInvertedButtonStyle(reduceMotion: reduceMotion))
            .padding(.top, 4)
            .accessibilityIdentifier("archive.library.restore")

            Spacer(minLength: 24)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.library.empty")
    }

    // MARK: - Preview & Import Helpers

    private func seedCachedPreviews() {
        for map in store.catalog {
            if previewsByID[map.id] == nil, let cached = MapSheetPreviewLoader.shared.cachedPreview(for: map) {
                previewsByID[map.id] = cached
            }
        }
    }

    private func loadMissingPreviews() async {
        for map in store.catalog {
            if previewsByID[map.id] != nil { continue }
            if let rendered = await MapSheetPreviewLoader.shared.loadPreview(for: map) {
                previewsByID[map.id] = rendered
            }
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem) async {
        defer { selectedPhotoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = ImportedMapImageUtilities.normalizedUprightImage(from: data) else {
            importFailureTitle = AppText.calibrationImportFailedTitle
            importFailureMessage = AppText.calibrationImportFailedMessage
            showImportFailureAlert = true
            return
        }
        let exifCoord = ImportedMapImageUtilities.extractGPSCoordinate(from: data)
        calibrationDraft = MapCalibrationDraft(
            image: image,
            exifCoordinate: exifCoord,
            existingRecord: nil
        )
    }

    private func handleFileImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            Task {
                let loaded = await Task.detached(priority: .userInitiated) { () -> (UIImage, CLLocationCoordinate2D?)? in
                    let didStartAccess = url.startAccessingSecurityScopedResource()
                    defer {
                        if didStartAccess {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    guard let imported = ImportedMapImageUtilities.loadImportedImage(from: url) else {
                        return nil
                    }
                    return (imported.image, imported.exifCoordinate)
                }.value

                guard let (image, exifCoord) = loaded else {
                    importFailureTitle = AppText.importFileFailedTitle
                    importFailureMessage = AppText.importFileFailedMessage
                    showImportFailureAlert = true
                    return
                }

                calibrationDraft = MapCalibrationDraft(
                    image: image,
                    exifCoordinate: exifCoord,
                    existingRecord: nil
                )
            }
        case .failure(let error):
            if (error as? CocoaError)?.code == .userCancelled {
                return
            }
            importFailureTitle = AppText.importFileFailedTitle
            importFailureMessage = AppText.importFileFailedMessage
            showImportFailureAlert = true
        }
    }

    private func startRecalibration(for map: HistoricalMapArchive) {
        guard map.isUserImported,
              let record = store.loadUserRecord(id: map.id),
              let sourceImage = store.loadUserSourceImage(id: map.id) else {
            return
        }
        calibrationDraft = MapCalibrationDraft(
            image: sourceImage,
            exifCoordinate: nil,
            existingRecord: record
        )
    }
}
