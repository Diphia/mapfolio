import SwiftUI

// MARK: - Inline Save Modal Overlay (Keyboard-Safe & No Nested Sheet Presentation)

struct SaveCalibratedMapOverlay: View {
    @Binding var title: String
    @Binding var year: String
    @Binding var region: String
    let fitResult: CalibrationFitResult
    let pinCount: Int
    let isSaving: Bool
    let progress: Double
    let errorMessage: String?
    let onCancel: () -> Void
    let onSave: () -> Void

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case title
        case year
        case region
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture {
                    if focusedField != nil {
                        focusedField = nil
                    } else if !isSaving {
                        onCancel()
                    }
                }

            GeometryReader { proxy in
                let maxFieldsHeight = min(260, max(110, proxy.size.height - 180))

                VStack {
                    Spacer(minLength: 8)

                    VStack(spacing: 0) {
                        // Header
                        HStack(spacing: 12) {
                            Text(AppText.calibrationSaveSheetTitle)
                                .font(.headline.weight(.medium))
                                .foregroundStyle(MonolithPalette.ink)
                            Spacer()
                            if !isSaving {
                                Button {
                                    focusedField = nil
                                    onCancel()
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
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 10)

                        Rectangle()
                            .fill(MonolithPalette.hairline)
                            .frame(height: 1)

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(AppText.calibrationFitSummary(
                                    mode: fitResult.mode,
                                    pinCount: pinCount,
                                    meanErrorMeters: fitResult.meanErrorMeters
                                ))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(MonolithPalette.inkSecondary)

                                VStack(spacing: 12) {
                                    labeledField(
                                        label: AppText.calibrationTitleFieldLabel,
                                        text: $title,
                                        field: .title,
                                        identifier: "calibration.saveSheet.titleField"
                                    )
                                    HStack(spacing: 12) {
                                        labeledField(
                                            label: AppText.calibrationYearFieldLabel,
                                            text: $year,
                                            field: .year,
                                            identifier: "calibration.saveSheet.yearField"
                                        )
                                        .frame(maxWidth: 130)

                                        labeledField(
                                            label: AppText.calibrationRegionFieldLabel,
                                            text: $region,
                                            field: .region,
                                            identifier: "calibration.saveSheet.regionField"
                                        )
                                    }
                                }
                                .disabled(isSaving)

                                if let errorMessage, !errorMessage.isEmpty {
                                    HStack(spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle")
                                            .font(.caption)
                                            .foregroundStyle(MonolithPalette.destructive)
                                        Text(errorMessage)
                                            .font(.caption)
                                            .foregroundStyle(MonolithPalette.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        Rectangle()
                                            .fill(MonolithPalette.destructive.opacity(0.12))
                                            .overlay(
                                                Rectangle()
                                                    .strokeBorder(MonolithPalette.destructive.opacity(0.45), lineWidth: 1)
                                            )
                                    )
                                }

                                if isSaving {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ProgressView(value: progress, total: 1.0)
                                            .tint(MonolithPalette.ink)
                                        Text(AppText.calibrationBakingProgressLabel)
                                            .font(.caption)
                                            .foregroundStyle(MonolithPalette.inkMuted)
                                    }
                                    .padding(.top, 2)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 12)
                        }
                        .frame(maxHeight: maxFieldsHeight)
                        .scrollDismissesKeyboard(.interactively)
                        .scrollBounceBehavior(.basedOnSize)

                        // Always-visible pinned Save button
                        Button {
                            focusedField = nil
                            onSave()
                        } label: {
                            HStack(spacing: 8) {
                                if isSaving {
                                    ProgressView()
                                        .tint(MonolithPalette.inkOnInverted)
                                }
                                Text(AppText.calibrationSaveSheetTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .tracking(0.8)
                            }
                            .foregroundStyle(MonolithPalette.inkOnInverted)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                Rectangle()
                                    .fill(MonolithPalette.ink)
                            )
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .disabled(isSaving)
                        .accessibilityIdentifier("calibration.saveSheet.confirm")
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 18)
                    }
                    .frame(maxWidth: 440)
                    .background(
                        Rectangle()
                            .fill(MonolithPalette.canvas)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.72), radius: 24, y: 10)
                    )
                    .padding(.horizontal, 18)

                    Spacer(minLength: 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .fontDesign(.serif)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(AppText.doneLabel) {
                    focusedField = nil
                }
                .foregroundStyle(MonolithPalette.ink)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func labeledField(
        label: String,
        text: Binding<String>,
        field: Field,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(MonolithPalette.inkMuted)
            TextField("", text: text)
                .font(.subheadline)
                .foregroundStyle(MonolithPalette.ink)
                .submitLabel(.done)
                .focused($focusedField, equals: field)
                .onSubmit {
                    focusedField = nil
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    Rectangle()
                        .fill(MonolithPalette.surface)
                        .overlay(
                            Rectangle()
                                .strokeBorder(
                                    focusedField == field ? MonolithPalette.ink : MonolithPalette.hairlineStrong,
                                    lineWidth: 1
                                )
                        )
                )
                .accessibilityIdentifier(identifier)
        }
    }
}
