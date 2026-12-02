import CoreLocation
import MapKit
import SwiftUI
import UIKit

private enum ArchiveTheme {
    static let primaryInk = dynamicColor(
        light: UIColor(white: 0.0, alpha: 0.92),
        dark: UIColor(white: 1.0, alpha: 0.94)
    )

    private static func dynamicColor(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

private struct SafeAreaInsetsKey: PreferenceKey {
    static let defaultValue = EdgeInsets()

    static func reduce(value: inout EdgeInsets, nextValue: () -> EdgeInsets) {
        value = nextValue()
    }
}

private struct MainMapSearchResult: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let spanMeters: CLLocationDistance
}

private extension View {
    @ViewBuilder
    func hiddenMapNavigationBarBackground() -> some View {
        if #available(iOS 18.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        } else {
            toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

private extension ToolbarContent {
    @MainActor
    @ToolbarContentBuilder
    func duoHighPriority() -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            visibilityPriority(.high)
                .axisBehavior(.verticalPreferred)
        } else if #available(iOS 27.0, *) {
            visibilityPriority(.high)
        } else {
            self
        }
    }
}

struct ArchiveScreen: View {
    private static let didSeePeekHintKey = "cc.monism.mapfolio.didSeePeekHint.v1"

    @StateObject private var location = MapLocation()
    @StateObject private var libraryStore = HistoricalMapLibraryStore()
    @StateObject private var shanghaiAlignment = ShanghaiDisplayAlignment()
    @State private var focusRequest = MapFocusRequest()
    @State private var coordinateFocusRequest: MapCoordinateFocusRequest?
    @State private var liveMapCenter: CLLocationCoordinate2D?
    @State private var safeAreaInsets = EdgeInsets()
    @State private var isLibraryPresented = false
    @State private var isPeekingModernMap = false
    @State private var uiTestPeekTriggerCount = 0

    // Main canvas place search state
    @State private var isSearchPresented = false
    @State private var searchQuery = ""
    @State private var searchResults: [MainMapSearchResult] = []
    @State private var isSearching = false
    @State private var hasCompletedSearch = false
    @FocusState private var isSearchFieldFocused: Bool

    // First-launch peek hint state
    @State private var isPeekHintVisible = false

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private let observePeekForUITests = ProcessInfo.processInfo.arguments.contains("-UITestingObservePeek")
    private let suppressPeekHintForUITests: Bool = {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-UITestingResetLibrary")
            || args.contains("-UITestingObservePeek")
            || args.contains("-UITestingEmptyCatalog")
            || args.contains("-UITestingEnableSampleImport")
    }()

    var body: some View {
        NavigationStack {
            ZStack {
                MapCanvas(
                    layers: libraryStore.activeLayers(shanghaiProfile: shanghaiAlignment.profile),
                    hideOverlays: isPeekingModernMap,
                    defaultBounds: libraryStore.defaultFocusBounds(shanghaiProfile: shanghaiAlignment.profile),
                    safeAreaInsets: safeAreaInsets,
                    showLocation: location.authorized,
                    recenter: location.recenter,
                    focusRequest: focusRequest,
                    coordinateFocusRequest: coordinateFocusRequest,
                    isPeekEnabled: libraryStore.hasEnabledOverlay && !isSearchPresented,
                    onPeekPressChanged: { pressing in
                        let nextPeeking = pressing && libraryStore.hasEnabledOverlay
                        if nextPeeking && !isPeekingModernMap {
                            uiTestPeekTriggerCount += 1
                            dismissPeekHintAndPersist()
                        }
                        isPeekingModernMap = nextPeeking
                    },
                    onVisibleCenterChanged: { center in
                        updateLiveMapCenter(center)
                    }
                )
                .ignoresSafeArea()

                if isSearchPresented {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeSearchOverlay()
                        }

                    VStack(spacing: 0) {
                        floatingSearchOverlay
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .frame(maxWidth: 460)
                        Spacer(minLength: 0)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if isPeekHintVisible && libraryStore.hasEnabledOverlay && !isSearchPresented {
                    VStack {
                        Spacer(minLength: 0)
                        firstLaunchPeekHintPill
                            .padding(.horizontal, 20)
                            .padding(.bottom, 16)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                if observePeekForUITests {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("archive.peek.state")
                        .accessibilityValue("count:\(uiTestPeekTriggerCount),peeking:\(isPeekingModernMap)")
                }

                GeometryReader { proxy in
                    Color.clear
                        .allowsHitTesting(false)
                        .preference(key: SafeAreaInsetsKey.self, value: proxy.safeAreaInsets)
                }
                .allowsHitTesting(false)
            }
            .onPreferenceChange(SafeAreaInsetsKey.self) { safeAreaInsets = $0 }
            .navigationBarTitleDisplayMode(.inline)
            .hiddenMapNavigationBarBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        toggleSearchOverlay()
                    } label: {
                        Label(
                            isSearchPresented ? AppText.closeSearchLabel : AppText.searchLabel,
                            systemImage: isSearchPresented ? "xmark" : "magnifyingglass"
                        )
                    }
                    .accessibilityIdentifier("archive.search")
                    .accessibilityLabel(isSearchPresented ? AppText.closeSearchLabel : AppText.searchLabel)
                    .accessibilityHint(AppText.searchHint)
                }
                .duoHighPriority()

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        closeSearchOverlay()
                        isLibraryPresented = true
                    } label: {
                        Label(AppText.libraryLabel, systemImage: "square.3.layers.3d")
                    }
                    .accessibilityIdentifier("archive.library")
                    .accessibilityLabel(AppText.libraryLabel)
                    .accessibilityHint(AppText.libraryHint)
                }
                .duoHighPriority()

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        location.locate()
                    } label: {
                        Label(AppText.locateLabel, systemImage: location.authorized ? "location.fill" : "location")
                    }
                    .accessibilityIdentifier("archive.locate")
                    .accessibilityLabel(AppText.locateLabel)
                    .accessibilityHint(AppText.locateHint)
                }
                .duoHighPriority()
            }
        }
        .tint(ArchiveTheme.primaryInk)
        .onChange(of: isLibraryPresented) { _, presented in
            if presented {
                isPeekingModernMap = false
                closeSearchOverlay()
            }
        }
        .onChange(of: libraryStore.hasEnabledOverlay) { _, enabled in
            if !enabled {
                isPeekingModernMap = false
                isPeekHintVisible = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                isPeekingModernMap = false
            } else {
                Task {
                    await shanghaiAlignment.resolve()
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isPeekingModernMap)
        .task {
            await shanghaiAlignment.resolve()
        }
        .task(id: libraryStore.hasEnabledOverlay) {
            await presentFirstLaunchPeekHintIfNeeded()
        }
        .task(id: searchQuery) {
            guard isSearchPresented else { return }
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                searchResults = []
                hasCompletedSearch = false
                isSearching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await runPlaceSearch(query: trimmed)
        }
        .task(id: libraryStore.catalog.map(\.id)) {
            for map in libraryStore.catalog {
                _ = await MapSheetPreviewLoader.shared.loadPreview(for: map)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: focusRequest.nonce)
        .fullScreenCover(isPresented: $isLibraryPresented) {
            MapLibraryGalleryView(
                store: libraryStore,
                calibrationProfile: shanghaiAlignment.profile,
                defaultCalibrationCoordinate: liveMapCenter ?? MKMapPoint(
                    x: focusRequest.bounds.midX,
                    y: focusRequest.bounds.midY
                ).coordinate,
                reduceMotion: reduceMotion,
                onFocusMap: { map in
                    libraryStore.ensureEnabled(for: map.id)
                    focusRequest = MapFocusRequest(
                        nonce: focusRequest.nonce + 1,
                        bounds: shanghaiAlignment.profile.displayBounds(for: map.bounds, mapID: map.id)
                    )
                    isLibraryPresented = false
                }
            )
        }
        .alert(AppText.locationAlertTitle, isPresented: $location.showSettings) {
            if location.status == .denied {
                Button(AppText.locationAlertOpenSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }
            Button(AppText.locationAlertOK, role: .cancel) {}
        } message: {
            Text(AppText.locationAlertMessage)
        }
    }

    // MARK: - Floating Place Search Overlay

    private var floatingSearchOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(MonolithPalette.inkSecondary)

                TextField(
                    "",
                    text: $searchQuery,
                    prompt: Text(AppText.searchPlaceholder).foregroundStyle(MonolithPalette.inkMuted)
                )
                .font(.subheadline)
                .foregroundStyle(MonolithPalette.ink)
                .submitLabel(.search)
                .focused($isSearchFieldFocused)
                .onSubmit {
                    let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Task {
                        await runPlaceSearch(query: trimmed)
                    }
                }
                .accessibilityIdentifier("archive.search.field")

                if isSearching {
                    ProgressView()
                        .tint(MonolithPalette.inkSecondary)
                        .scaleEffect(0.75)
                } else if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        searchResults = []
                        hasCompletedSearch = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(MonolithPalette.inkMuted)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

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
            } else if hasCompletedSearch && !isSearching && !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(height: 1)

                Text(AppText.searchNoResults)
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
            }
        }
        .fontDesign(.serif)
        .environment(\.colorScheme, .dark)
        .background(
            Rectangle()
                .fill(MonolithPalette.surfaceOverlay)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }

    // MARK: - First-Launch Peek Hint Pill

    private var firstLaunchPeekHintPill: some View {
        Button {
            dismissPeekHintAndPersist()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "hand.tap")
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .accessibilityHidden(true)

                Text(AppText.firstLaunchPeekHint)
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Rectangle()
                    .fill(MonolithPalette.surfaceOverlay)
                    .overlay(
                        Rectangle()
                            .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.42), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
        .fontDesign(.serif)
        .accessibilityIdentifier("archive.peekHint")
        .accessibilityLabel(AppText.firstLaunchPeekHint)
        .accessibilityHint(AppText.firstLaunchPeekHintDismissLabel)
    }

    // MARK: - Helpers

    private func updateLiveMapCenter(_ center: CLLocationCoordinate2D) {
        if let existing = liveMapCenter {
            let latDelta = abs(existing.latitude - center.latitude)
            let lonDelta = abs(existing.longitude - center.longitude)
            guard latDelta > 0.0002 || lonDelta > 0.0002 else { return }
        }
        liveMapCenter = center
    }

    private func toggleSearchOverlay() {
        if isSearchPresented {
            closeSearchOverlay()
        } else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
                isSearchPresented = true
            }
            isSearchFieldFocused = true
        }
    }

    private func closeSearchOverlay() {
        isSearchFieldFocused = false
        guard isSearchPresented else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            isSearchPresented = false
            searchResults = []
            hasCompletedSearch = false
            isSearching = false
        }
    }

    private func runPlaceSearch(query: String) async {
        isSearching = true
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let center = liveMapCenter, CLLocationCoordinate2DIsValid(center) {
            request.region = MKCoordinateRegion(
                center: center,
                latitudinalMeters: 50_000,
                longitudinalMeters: 50_000
            )
        }

        guard let response = try? await MKLocalSearch(request: request).start(),
              !Task.isCancelled else {
            return
        }

        let mapped: [MainMapSearchResult] = response.mapItems.prefix(5).map { item in
            let coord: CLLocationCoordinate2D
            if #available(iOS 26.0, *) {
                coord = item.location.coordinate
            } else {
                coord = item.placemark.coordinate
            }
            let subtitle = [
                item.placemark.locality,
                item.placemark.administrativeArea,
                item.placemark.country
            ]
            .compactMap { $0 }
            .joined(separator: ", ")
            let span: CLLocationDistance = item.pointOfInterestCategory != nil ? 1_400 : 2_400
            return MainMapSearchResult(
                title: item.name ?? query,
                subtitle: subtitle,
                coordinate: coord,
                spanMeters: span
            )
        }

        searchResults = mapped
        hasCompletedSearch = true
    }

    private func selectSearchResult(_ item: MainMapSearchResult) {
        let nextNonce = (coordinateFocusRequest?.nonce ?? 0) + 1
        coordinateFocusRequest = MapCoordinateFocusRequest(
            nonce: nextNonce,
            coordinate: item.coordinate,
            spanMeters: item.spanMeters
        )
        searchQuery = item.title
        closeSearchOverlay()
    }

    private func presentFirstLaunchPeekHintIfNeeded() async {
        guard !suppressPeekHintForUITests,
              libraryStore.hasEnabledOverlay,
              !UserDefaults.standard.bool(forKey: Self.didSeePeekHintKey) else {
            return
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            isPeekHintVisible = true
        }
        try? await Task.sleep(for: .seconds(6))
        guard !Task.isCancelled, isPeekHintVisible else { return }
        dismissPeekHintAndPersist()
    }

    private func dismissPeekHintAndPersist() {
        UserDefaults.standard.set(true, forKey: Self.didSeePeekHintKey)
        guard isPeekHintVisible else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
            isPeekHintVisible = false
        }
    }
}
