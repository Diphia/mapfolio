import SwiftUI
import UIKit

// MARK: - Interactive 3D Tilt Inspection Stage (Finite Rubber-Banded Tilt)

struct InteractiveMapSheetStage: View {
    let map: HistoricalMapArchive
    let previewImage: UIImage?
    let displayMode: HistoricalLayerDisplayMode
    let isAvailable: Bool
    let reduceMotion: Bool

    @State private var dragTranslation: CGSize = .zero
    @State private var isDragging = false
    @State private var tiltInteractionCount = 0

    private var isHidden: Bool {
        displayMode == .hidden || !isAvailable
    }

    private var isTranslucent: Bool {
        displayMode == .translucent && isAvailable
    }

    private var sheetAspectRatio: CGFloat {
        guard let image = previewImage, image.size.height > 0 else {
            return 1.408
        }
        return max(0.68, min(1.85, image.size.width / image.size.height))
    }

    private var restPitch: Double {
        isHidden ? 24.0 : 15.0
    }

    private var restYaw: Double {
        isHidden ? -4.0 : -6.0
    }

    private var restRoll: Double {
        -1.6
    }

    private var dragPitchDelta: Double {
        let maxDelta = reduceMotion ? 16.0 : 38.0
        return maxDelta * tanh(Double(-dragTranslation.height) / 145.0)
    }

    private var dragYawDelta: Double {
        let maxDelta = reduceMotion ? 18.0 : 44.0
        return maxDelta * tanh(Double(dragTranslation.width) / 145.0)
    }

    private var effectivePitch: Double {
        max(-46.0, min(56.0, restPitch + dragPitchDelta))
    }

    private var effectiveYaw: Double {
        max(-48.0, min(48.0, restYaw + dragYawDelta))
    }

    private var effectiveRoll: Double {
        isDragging ? 0.0 : restRoll
    }

    private var combinedRotationAngle: Double {
        hypot(effectivePitch, effectiveYaw)
    }

    private var combinedRotationAxis: (x: CGFloat, y: CGFloat, z: CGFloat) {
        let magnitude = combinedRotationAngle
        guard magnitude > 0.001 else {
            return (x: 1, y: 0, z: 0)
        }
        return (
            x: CGFloat(effectivePitch / magnitude),
            y: CGFloat(effectiveYaw / magnitude),
            z: 0
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let maxW = max(156, proxy.size.width - 68)
            let maxH = max(124, proxy.size.height - 64)
            let fittedWidth = min(maxW, maxH * sheetAspectRatio)
            let fittedHeight = fittedWidth / sheetAspectRatio

            let pitchRad = effectivePitch * .pi / 180.0
            let yawRad = effectiveYaw * .pi / 180.0
            let maxEdgeX = CGFloat(-sin(yawRad) * 7.0)
            let maxEdgeY = CGFloat(sin(pitchRad) * 7.5)

            let sheenShiftX = CGFloat(sin(yawRad) * 0.55)
            let sheenShiftY = CGFloat(-sin(pitchRad) * 0.45)

            let shadowX = CGFloat(-sin(yawRad) * 20.0)
            let shadowY = CGFloat((isDragging ? 24.0 : 16.0) + sin(pitchRad) * 12.0)

            let activeScale: CGFloat = {
                if isDragging {
                    return isHidden ? 0.98 : 1.035
                }
                return isHidden ? 0.93 : 1.0
            }()

            ZStack {
                ZStack {
                    // Multi-ply antique paper thickness edges reacting to 3D angle
                    Rectangle()
                        .fill(isHidden ? MonolithPalette.paperEdgeDim : MonolithPalette.paperEdgeDeep)
                        .frame(width: fittedWidth, height: fittedHeight)
                        .offset(x: maxEdgeX, y: maxEdgeY)

                    Rectangle()
                        .fill(isHidden ? MonolithPalette.paperEdgeDim.opacity(0.88) : MonolithPalette.paperEdgeTop.opacity(0.82))
                        .frame(width: fittedWidth, height: fittedHeight)
                        .offset(x: maxEdgeX * 0.62, y: maxEdgeY * 0.62)

                    Rectangle()
                        .fill(isHidden ? MonolithPalette.paperEdgeDim.opacity(0.76) : MonolithPalette.paperEdgeTop)
                        .frame(width: fittedWidth, height: fittedHeight)
                        .offset(x: maxEdgeX * 0.30, y: maxEdgeY * 0.30)

                    // Front archival map face
                    ZStack {
                        ModernGridUnderlay()
                            .scaleEffect(1.06)
                            .offset(
                                x: CGFloat(-sin(yawRad) * 4.5),
                                y: CGFloat(sin(pitchRad) * 4.5)
                            )
                            .opacity(isTranslucent ? 1.0 : 0.0)

                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: fittedWidth, height: fittedHeight)
                                .opacity(isTranslucent ? 0.78 : 1.0)
                        } else {
                            placeholderParchment
                        }

                        // Dynamic directional paper sheen that glides as the sheet tilts
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(isDragging ? 0.22 : 0.12), location: 0.0),
                                .init(color: Color.white.opacity(isDragging ? 0.06 : 0.02), location: 0.28),
                                .init(color: Color.clear, location: 0.52),
                                .init(color: Color.black.opacity(isDragging ? 0.22 : 0.16), location: 1.0)
                            ],
                            startPoint: UnitPoint(x: 0.15 + sheenShiftX, y: 0.08 + sheenShiftY),
                            endPoint: UnitPoint(x: 0.85 + sheenShiftX, y: 0.92 + sheenShiftY)
                        )
                        .blendMode(.overlay)
                    }
                    .frame(width: fittedWidth, height: fittedHeight)
                    .background(MonolithPalette.paperBase)
                    .clipped()
                    .overlay(
                        Rectangle()
                            .strokeBorder(
                                MonolithPalette.ink.opacity(isHidden ? 0.09 : (isDragging ? 0.32 : 0.22)),
                                lineWidth: 0.5
                            )
                    )
                }
                .shadow(
                    color: .black.opacity(isHidden ? 0.48 : (isDragging ? 0.88 : 0.80)),
                    radius: isHidden ? 12 : (isDragging ? 30 : 22),
                    x: shadowX,
                    y: isHidden ? 10 : shadowY
                )
                .shadow(
                    color: .black.opacity(isHidden ? 0.28 : 0.48),
                    radius: 7,
                    x: shadowX * 0.3,
                    y: 6
                )
                .saturation(isHidden ? 0.42 : 1.02)
                .brightness(isHidden ? -0.22 : 0.0)
                .rotation3DEffect(
                    .degrees(combinedRotationAngle),
                    axis: combinedRotationAxis,
                    anchor: .center,
                    anchorZ: 0,
                    perspective: 0.46
                )
                .rotationEffect(.degrees(effectiveRoll))
                .scaleEffect(activeScale)
                .offset(y: isHidden ? 8 : (isDragging ? -4 : 0))
                .animation(
                    reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82),
                    value: displayMode
                )

                VStack {
                    Spacer()
                    Text(AppText.tiltStageHint)
                        .font(.caption2)
                        .tracking(0.9)
                        .foregroundStyle(MonolithPalette.inkFaint)
                        .opacity(isDragging ? 0.0 : 0.82)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isDragging)
                        .padding(.bottom, 4)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .local)
                    .onChanged { value in
                        if !isDragging {
                            tiltInteractionCount += 1
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                                isDragging = true
                            }
                        }
                        dragTranslation = value.translation
                    }
                    .onEnded { _ in
                        withAnimation(
                            reduceMotion
                                ? .easeOut(duration: 0.15)
                                : .spring(response: 0.56, dampingFraction: 0.72)
                        ) {
                            dragTranslation = .zero
                            isDragging = false
                        }
                    }
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            AppText.previewAccessibilityLabel(
                displayTitle: map.displayTitle,
                modeTitle: displayMode.title
            )
        )
        .accessibilityValue("interactions:\(tiltInteractionCount)")
        .accessibilityHint(AppText.tiltStageHint)
        .accessibilityIdentifier("archive.library.\(map.id).preview")
    }

    private var placeholderParchment: some View {
        ZStack {
            MonolithPalette.paperBase
            Rectangle()
                .strokeBorder(Color(red: 0.35, green: 0.28, blue: 0.18).opacity(0.28), lineWidth: 1)
                .padding(10)
            Text(map.yearNumber)
                .font(.title2.weight(.medium))
                .foregroundStyle(Color(red: 0.30, green: 0.24, blue: 0.15).opacity(0.55))
        }
    }
}

struct ModernGridUnderlay: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.075, green: 0.078, blue: 0.086)))

            var grid = Path()
            let rows = 5
            let cols = 5
            for idx in 1..<rows {
                let y = size.height * CGFloat(idx) / CGFloat(rows)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            for idx in 1..<cols {
                let x = size.width * CGFloat(idx) / CGFloat(cols)
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)

            var river = Path()
            river.move(to: CGPoint(x: size.width, y: size.height * 0.34))
            river.addCurve(
                to: CGPoint(x: size.width * 0.70, y: size.height),
                control1: CGPoint(x: size.width * 0.76, y: size.height * 0.39),
                control2: CGPoint(x: size.width * 0.64, y: size.height * 0.72)
            )
            context.stroke(
                river,
                with: .color(Color(red: 0.16, green: 0.22, blue: 0.27)),
                style: StrokeStyle(lineWidth: size.width * 0.085, lineCap: .butt)
            )

            var creek = Path()
            creek.move(to: CGPoint(x: 0, y: size.height * 0.50))
            creek.addQuadCurve(
                to: CGPoint(x: size.width * 0.67, y: size.height * 0.50),
                control: CGPoint(x: size.width * 0.38, y: size.height * 0.44)
            )
            context.stroke(
                creek,
                with: .color(Color(red: 0.13, green: 0.18, blue: 0.22)),
                style: StrokeStyle(lineWidth: max(4, size.width * 0.025), lineCap: .butt)
            )
        }
    }
}
