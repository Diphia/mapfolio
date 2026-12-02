import SwiftUI
import UIKit

// MARK: - Minimal Monochrome Editorial Placard (B3 Full Serif)

struct EditorialMapPlacard: View {
    let map: HistoricalMapArchive
    let state: HistoricalMapLayerState
    let reduceMotion: Bool
    let showLayerOrder: Bool
    let layerRankFromTop: Int
    let totalLayers: Int
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onSelectDisplayMode: (HistoricalLayerDisplayMode) -> Void
    let onFocus: () -> Void
    let onEditInfo: () -> Void
    let onRecalibrate: () -> Void
    let onDelete: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onBringToFront: () -> Void

    @Namespace private var modeHighlightNamespace

    private var isAvailable: Bool { map.bundleURL != nil }
    private var activeMode: HistoricalLayerDisplayMode {
        isAvailable ? state.displayMode : .hidden
    }

    private var inlineYearTag: String? {
        let trimmed = map.yearNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "USER" else { return nil }
        return trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    titleWithInlineYear
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)

                    Spacer(minLength: 6)

                    trailingMetadataAction
                }

                if !isAvailable {
                    Label(AppText.missingLocalArchiveWarning(yearLabel: map.yearLabel), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(MonolithPalette.inkSecondary)
                }
            }

            triStateControl

            if showLayerOrder {
                layerOrderRow
            }

            Button(action: onFocus) {
                Text(AppText.viewMapSheetTitle)
                    .font(.subheadline.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(MonolithPalette.inkOnInverted)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .padding(.horizontal, 16)
            }
            .buttonStyle(MonolithInvertedButtonStyle(reduceMotion: reduceMotion))
            .accessibilityIdentifier("archive.library.\(map.id).focus")
            .accessibilityLabel(AppText.viewMapSheetAccessibilityLabel(displayTitle: map.displayTitle))
            .accessibilityHint(AppText.viewMapSheetAccessibilityHint(regionLabel: map.regionLabel))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.library.row.\(map.id)")
    }

    @ViewBuilder
    private var titleWithInlineYear: some View {
        let titleView = Text(map.title)
            .font(.title2.weight(.medium))
            .tracking(0.4)
            .foregroundStyle(MonolithPalette.ink)
            .fixedSize(horizontal: false, vertical: true)

        if let year = inlineYearTag {
            let yearView = Text(year)
                .font(.subheadline.weight(.regular).monospacedDigit())
                .tracking(0.8)
                .foregroundStyle(MonolithPalette.inkMuted)
                .fixedSize(horizontal: true, vertical: false)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    titleView
                        .fixedSize(horizontal: true, vertical: false)
                    yearView
                }

                VStack(alignment: .leading, spacing: 3) {
                    titleView
                    yearView
                }
            }
        } else {
            titleView
        }
    }

    @ViewBuilder
    private var trailingMetadataAction: some View {
        if map.isUserImported {
            HStack(spacing: 2) {
                Button(action: onEditInfo) {
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(MonolithPalette.inkSecondary)
                        .frame(minWidth: 36, minHeight: 44, alignment: .center)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("archive.library.\(map.id).editInfo")
                .accessibilityLabel(AppText.editInfoTitle)

                Button(action: onRecalibrate) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(MonolithPalette.inkSecondary)
                        .frame(minWidth: 36, minHeight: 44, alignment: .center)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("archive.library.\(map.id).recalibrate")
                .accessibilityLabel(AppText.recalibrateTitle)

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(MonolithPalette.destructive.opacity(0.85))
                        .frame(minWidth: 36, minHeight: 44, alignment: .center)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("archive.library.\(map.id).delete")
                .accessibilityLabel(AppText.deleteMapTitle)
            }
        } else if let sourceURL = map.sourceURL {
            Link(destination: sourceURL) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("archive.library.\(map.id).source")
            .accessibilityLabel(AppText.archiveSourceAccessibilityLabel(displayTitle: map.displayTitle))
        }
    }

    private var triStateControl: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(height: 1)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(HistoricalLayerDisplayMode.allCases) { mode in
                        triStateButton(for: mode)
                    }
                }

                VStack(spacing: 0) {
                    ForEach(HistoricalLayerDisplayMode.allCases) { mode in
                        triStateButton(for: mode)
                    }
                }
            }

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.library.\(map.id).opacityMode")
    }

    private var layerOrderRow: some View {
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(AppText.layerOrderLabel)
                    .font(.caption)
                    .tracking(0.5)
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .lineLimit(1)

                Text(AppText.layerOrderRank(fromTop: layerRankFromTop, total: totalLayers))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            HStack(spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        onMoveUp()
                    }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(canMoveUp ? MonolithPalette.ink : MonolithPalette.inkFaint)
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
                .disabled(!canMoveUp)
                .accessibilityIdentifier("archive.library.\(map.id).moveUp")
                .accessibilityLabel(AppText.layerOrderMoveUpLabel)
                .accessibilityHint(AppText.layerOrderMoveUpHint)

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(width: 1, height: 32)

                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        onMoveDown()
                    }
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(canMoveDown ? MonolithPalette.ink : MonolithPalette.inkFaint)
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
                .disabled(!canMoveDown)
                .accessibilityIdentifier("archive.library.\(map.id).moveDown")
                .accessibilityLabel(AppText.layerOrderMoveDownLabel)
                .accessibilityHint(AppText.layerOrderMoveDownHint)

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(width: 1, height: 32)

                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        onBringToFront()
                    }
                } label: {
                    Image(systemName: "arrow.up.to.line")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(canMoveUp ? MonolithPalette.ink : MonolithPalette.inkFaint)
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MonolithSegmentCellButtonStyle(reduceMotion: reduceMotion))
                .disabled(!canMoveUp)
                .accessibilityIdentifier("archive.library.\(map.id).bringToFront")
                .accessibilityLabel(AppText.layerOrderBringToFrontLabel)
            }
            .background(MonolithPalette.surface)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
            )
        }
    }

    private func triStateButton(for mode: HistoricalLayerDisplayMode) -> some View {
        let isSelected = activeMode == mode

        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) {
                onSelectDisplayMode(mode)
            }
        } label: {
            Text(mode.title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .tracking(0.5)
                .foregroundStyle(labelColor(isSelected: isSelected))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 8)
                .background {
                    if isSelected {
                        ZStack(alignment: .bottom) {
                            Rectangle()
                                .fill(MonolithPalette.surfaceElevated)
                            Rectangle()
                                .fill(MonolithPalette.ink)
                                .frame(height: 1.5)
                        }
                        .matchedGeometryEffect(id: "activeModeHighlight", in: modeHighlightNamespace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .accessibilityIdentifier(mode.accessibilityIdentifier(for: map.id))
        .accessibilityLabel(
            AppText.triStateAccessibilityLabel(
                displayTitle: map.displayTitle,
                modeTitle: mode.title
            )
        )
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func labelColor(isSelected: Bool) -> Color {
        guard isAvailable else { return MonolithPalette.inkFaint }
        return isSelected ? MonolithPalette.ink : MonolithPalette.inkMuted
    }
}

// MARK: - Edit User Map Metadata Sheet (Instant, No Tile Re-baking)

struct EditUserMapMetadataSheet: View {
    let map: HistoricalMapArchive
    let reduceMotion: Bool
    let onSave: (String, String, String) throws -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var titleText: String
    @State private var yearText: String
    @State private var regionText: String
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case title
        case year
        case region
    }

    init(
        map: HistoricalMapArchive,
        reduceMotion: Bool,
        onSave: @escaping (String, String, String) throws -> Void
    ) {
        self.map = map
        self.reduceMotion = reduceMotion
        self.onSave = onSave
        _titleText = State(initialValue: map.title)
        _yearText = State(initialValue: map.yearNumber == "USER" ? "" : map.yearNumber)
        _regionText = State(initialValue: map.regionLabel)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(AppText.editInfoSheetTitle)
                    .font(.headline.weight(.medium))
                    .foregroundStyle(MonolithPalette.ink)

                Spacer(minLength: 8)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(MonolithPalette.ink)
                        .frame(width: 34, height: 34)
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
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
                .accessibilityIdentifier("archive.library.editInfo.cancel")
                .accessibilityLabel(AppText.cancelLabel)
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    metadataField(
                        label: AppText.calibrationTitleFieldLabel,
                        text: $titleText,
                        placeholder: AppText.userMapDefaultTitle,
                        field: .title,
                        identifier: "archive.library.editInfo.titleField"
                    )

                    metadataField(
                        label: AppText.calibrationYearFieldLabel,
                        text: $yearText,
                        placeholder: "1946",
                        field: .year,
                        identifier: "archive.library.editInfo.yearField"
                    )

                    metadataField(
                        label: AppText.calibrationRegionFieldLabel,
                        text: $regionText,
                        placeholder: AppText.userMapDefaultRegion,
                        field: .region,
                        identifier: "archive.library.editInfo.regionField"
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(MonolithPalette.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(height: 1)

            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Text(AppText.cancelLabel)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(MonolithPalette.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(MonolithOutlineButtonStyle(reduceMotion: reduceMotion))

                Button {
                    commitSave()
                } label: {
                    Text(AppText.saveLabel)
                        .font(.subheadline.weight(.semibold))
                        .tracking(1.0)
                        .foregroundStyle(MonolithPalette.inkOnInverted)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(MonolithInvertedButtonStyle(reduceMotion: reduceMotion))
                .accessibilityIdentifier("archive.library.editInfo.save")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .background(MonolithPalette.canvas.ignoresSafeArea())
        .fontDesign(.serif)
        .preferredColorScheme(.dark)
        .tint(MonolithPalette.ink)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            focusedField = .title
        }
    }

    private func metadataField(
        label: String,
        text: Binding<String>,
        placeholder: String,
        field: Field,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .tracking(0.6)
                .foregroundStyle(MonolithPalette.inkSecondary)

            TextField(
                "",
                text: text,
                prompt: Text(placeholder).foregroundStyle(MonolithPalette.inkFaint)
            )
            .font(.subheadline)
            .foregroundStyle(MonolithPalette.ink)
            .focused($focusedField, equals: field)
            .submitLabel(field == .region ? .done : .next)
            .onSubmit {
                switch field {
                case .title:
                    focusedField = .year
                case .year:
                    focusedField = .region
                case .region:
                    commitSave()
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                Rectangle()
                    .fill(MonolithPalette.surface)
                    .overlay(
                        Rectangle()
                            .strokeBorder(
                                focusedField == field ? MonolithPalette.ink.opacity(0.65) : MonolithPalette.hairlineStrong,
                                lineWidth: 1
                            )
                    )
            )
            .accessibilityIdentifier(identifier)
        }
    }

    private func commitSave() {
        let trimmedTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? AppText.userMapDefaultTitle : trimmedTitle
        let finalYear = yearText.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalRegion = regionText.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try onSave(finalTitle, finalYear, finalRegion)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Overview Grid Card (Sharp 0pt Monochrome)

struct OverviewGridCard: View {
    let map: HistoricalMapArchive
    let previewImage: UIImage?
    let displayMode: HistoricalLayerDisplayMode
    let isSelected: Bool

    private var isHidden: Bool { displayMode == .hidden }

    private var inlineYearTag: String? {
        let trimmed = map.yearNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "USER" else { return nil }
        return trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                MonolithPalette.canvasDeep

                Group {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Rectangle()
                            .fill(MonolithPalette.paperBase)
                            .aspectRatio(1.4, contentMode: .fit)
                    }
                }
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.ink.opacity(isHidden ? 0.08 : 0.18), lineWidth: 0.5)
                )
                .padding(16)
                .shadow(color: .black.opacity(0.68), radius: 10, x: -2, y: 8)
                .saturation(isHidden ? 0.42 : 1.0)
                .brightness(isHidden ? -0.20 : 0.0)
                .rotationEffect(.degrees(-5))
                .rotation3DEffect(.degrees(28), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            }
            .frame(height: 118)
            .clipped()

            Rectangle()
                .fill(MonolithPalette.hairlineSubtle)
                .frame(height: 1)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(map.title)
                        .font(.subheadline.weight(isHidden ? .regular : .medium))
                        .foregroundStyle(isHidden ? MonolithPalette.inkSecondary : MonolithPalette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if let year = inlineYearTag {
                        Text(year)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(MonolithPalette.inkMuted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(map.title)
                        .font(.caption.weight(isHidden ? .regular : .medium))
                        .foregroundStyle(isHidden ? MonolithPalette.inkSecondary : MonolithPalette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let year = inlineYearTag {
                        Text(year)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(MonolithPalette.inkMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) {
                if !isHidden {
                    Rectangle()
                        .fill(MonolithPalette.ink.opacity(displayMode == .opaque ? 0.92 : 0.45))
                        .frame(height: 1.5)
                }
            }
        }
        .background(MonolithPalette.surface)
        .overlay(
            Rectangle()
                .strokeBorder(
                    isSelected ? MonolithPalette.hairlineStrong : MonolithPalette.hairline,
                    lineWidth: 1
                )
        )
    }
}

// MARK: - Overview List Row (Sharp 0pt Editorial Row)

struct OverviewListRow: View {
    let map: HistoricalMapArchive
    let previewImage: UIImage?
    let displayMode: HistoricalLayerDisplayMode
    let isSelected: Bool

    private var isHidden: Bool { displayMode == .hidden }

    private var secondaryAttribution: String {
        map.isUserImported ? map.displayAttribution : map.sourceCompact
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                MonolithPalette.canvasDeep

                Group {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Rectangle()
                            .fill(MonolithPalette.paperBase)
                            .aspectRatio(1.4, contentMode: .fit)
                    }
                }
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.ink.opacity(isHidden ? 0.08 : 0.18), lineWidth: 0.5)
                )
                .padding(6)
                .shadow(color: .black.opacity(0.55), radius: 5, x: -1, y: 4)
                .saturation(isHidden ? 0.42 : 1.0)
                .brightness(isHidden ? -0.20 : 0.0)
            }
            .frame(width: 72, height: 58)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairlineSubtle, lineWidth: 1)
            )
            .clipped()

            VStack(alignment: .leading, spacing: 4) {
                Text(map.title)
                    .font(.subheadline.weight(isHidden ? .regular : .medium))
                    .foregroundStyle(isHidden ? MonolithPalette.inkSecondary : MonolithPalette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(alignment: .center, spacing: 8) {
                    Text(map.kickerText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(MonolithPalette.inkSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    statusBadge
                }

                Text(secondaryAttribution)
                    .font(.caption2)
                    .foregroundStyle(MonolithPalette.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MonolithPalette.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(minHeight: 78)
        .background(MonolithPalette.surface)
        .overlay(alignment: .bottom) {
            if !isHidden {
                Rectangle()
                    .fill(MonolithPalette.ink.opacity(displayMode == .opaque ? 0.92 : 0.45))
                    .frame(height: 1.5)
            }
        }
        .overlay(
            Rectangle()
                .strokeBorder(
                    isSelected ? MonolithPalette.hairlineStrong : MonolithPalette.hairline,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(statusIndicatorColor)
                .frame(width: 4, height: 10)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: isHidden ? 0.75 : 0)
                )

            Text(displayMode.title)
                .font(.caption2.weight(isHidden ? .regular : .medium))
                .tracking(0.3)
                .foregroundStyle(statusTextColor)
                .lineLimit(1)
        }
    }

    private var statusIndicatorColor: Color {
        switch displayMode {
        case .hidden:
            return Color.clear
        case .translucent:
            return MonolithPalette.ink.opacity(0.48)
        case .opaque:
            return MonolithPalette.ink
        }
    }

    private var statusTextColor: Color {
        switch displayMode {
        case .hidden:
            return MonolithPalette.inkMuted
        case .translucent:
            return MonolithPalette.inkSecondary
        case .opaque:
            return MonolithPalette.ink
        }
    }
}
