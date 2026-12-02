import SwiftUI
import UIKit

// MARK: - Interactive Monolith Map Border Crop Overlay

struct MapImageCropOverlay: View {
    let image: UIImage
    let reduceMotion: Bool
    let onCancel: () -> Void
    let onApply: (CGRect) -> Void

    @State private var cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var dragStartRect: CGRect?
    @State private var activeDragTarget: CropDragTarget?

    private let minNormalizedSide: CGFloat = 0.12

    private enum CropDragTarget: Equatable {
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
        case interior
    }

    private var isFullFrame: Bool {
        abs(cropRect.minX) < 1e-4
            && abs(cropRect.minY) < 1e-4
            && abs(cropRect.width - 1) < 1e-4
            && abs(cropRect.height - 1) < 1e-4
    }

    private var croppedPixelDimensionsText: String {
        let pixelW = max(1, Int((cropRect.width * image.size.width).rounded()))
        let pixelH = max(1, Int((cropRect.height * image.size.height).rounded()))
        return "\(pixelW) × \(pixelH) px"
    }

    var body: some View {
        ZStack {
            MonolithPalette.canvasDeep
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(height: 1)

                GeometryReader { proxy in
                    let fittedRect = fittedImageRect(in: proxy.size)
                    let boxRect = screenCropRect(in: fittedRect)

                    ZStack(alignment: .topLeading) {
                        Color.clear

                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: fittedRect.width, height: fittedRect.height)
                            .position(x: fittedRect.midX, y: fittedRect.midY)

                        // Semi-opaque dark mask outside the active crop rectangle
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: proxy.size))
                            path.addRect(boxRect)
                        }
                        .fill(Color.black.opacity(0.68), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)

                        // Subtle rule-of-thirds hairline grid
                        Path { path in
                            let thirdW = boxRect.width / 3.0
                            let thirdH = boxRect.height / 3.0

                            for step in 1...2 {
                                let x = boxRect.minX + thirdW * CGFloat(step)
                                path.move(to: CGPoint(x: x, y: boxRect.minY))
                                path.addLine(to: CGPoint(x: x, y: boxRect.maxY))

                                let y = boxRect.minY + thirdH * CGFloat(step)
                                path.move(to: CGPoint(x: boxRect.minX, y: y))
                                path.addLine(to: CGPoint(x: boxRect.maxX, y: y))
                            }
                        }
                        .stroke(MonolithPalette.ink.opacity(0.28), lineWidth: 0.75)
                        .allowsHitTesting(false)

                        // Crisp 1.5pt crop border
                        Path { path in
                            path.addRect(boxRect)
                        }
                        .stroke(MonolithPalette.ink, lineWidth: 1.5)
                        .allowsHitTesting(false)

                        // 4 sharp L-shaped corner handles
                        cornerHandlesPath(for: boxRect)
                            .stroke(
                                MonolithPalette.ink,
                                style: StrokeStyle(lineWidth: 3.0, lineCap: .square, lineJoin: .miter)
                            )
                            .allowsHitTesting(false)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                handleDragChanged(value, fittedRect: fittedRect, currentBoxRect: boxRect)
                            }
                            .onEnded { _ in
                                dragStartRect = nil
                                activeDragTarget = nil
                            }
                    )
                }

                Rectangle()
                    .fill(MonolithPalette.hairline)
                    .frame(height: 1)

                bottomBar
            }
        }
        .fontDesign(.serif)
        .preferredColorScheme(.dark)
    }

    // MARK: - Chrome

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(AppText.calibrationCropTitle)
                    .font(.headline.weight(.medium))
                    .foregroundStyle(MonolithPalette.ink)
                Text(AppText.calibrationCropHint)
                    .font(.caption)
                    .foregroundStyle(MonolithPalette.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(croppedPixelDimensionsText)
                .font(.caption.monospacedDigit())
                .fontDesign(.default)
                .foregroundStyle(MonolithPalette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Rectangle()
                        .fill(MonolithPalette.surface)
                        .overlay(
                            Rectangle()
                                .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                        )
                )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(MonolithPalette.surfaceDock)
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                onCancel()
            } label: {
                Text(AppText.cancelLabel)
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
            .accessibilityIdentifier("calibration.crop.cancel")

            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
                }
            } label: {
                Text(AppText.calibrationCropResetLabel)
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(isFullFrame ? MonolithPalette.inkMuted : MonolithPalette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(
                        Rectangle()
                            .fill(MonolithPalette.surface)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(
                                        isFullFrame ? MonolithPalette.hairline : MonolithPalette.hairlineStrong,
                                        lineWidth: 1
                                    )
                            )
                    )
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .disabled(isFullFrame)
            .accessibilityIdentifier("calibration.crop.reset")

            Button {
                onApply(cropRect)
            } label: {
                Text(AppText.calibrationCropApplyLabel)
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
            .accessibilityIdentifier("calibration.crop.apply")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(MonolithPalette.surfaceDock)
    }

    // MARK: - Geometry & Drag Handling

    private func fittedImageRect(in container: CGSize) -> CGRect {
        let inset: CGFloat = 24
        let availW = max(1, container.width - inset * 2)
        let availH = max(1, container.height - inset * 2)
        let imgW = max(1, image.size.width)
        let imgH = max(1, image.size.height)
        let scale = min(availW / imgW, availH / imgH)
        let width = imgW * scale
        let height = imgH * scale
        let originX = (container.width - width) * 0.5
        let originY = (container.height - height) * 0.5
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    private func screenCropRect(in fittedRect: CGRect) -> CGRect {
        CGRect(
            x: fittedRect.minX + cropRect.minX * fittedRect.width,
            y: fittedRect.minY + cropRect.minY * fittedRect.height,
            width: cropRect.width * fittedRect.width,
            height: cropRect.height * fittedRect.height
        )
    }

    private func cornerHandlesPath(for rect: CGRect) -> Path {
        let arm = max(8, min(20, min(rect.width, rect.height) * 0.35))
        return Path { path in
            // Top-left
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))

            // Top-right
            path.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))

            // Bottom-left
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - arm))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.maxY))

            // Bottom-right
            path.move(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        }
    }

    private func hitTestTarget(at point: CGPoint, boxRect: CGRect) -> CropDragTarget? {
        let corners: [(CropDragTarget, CGPoint)] = [
            (.topLeft, CGPoint(x: boxRect.minX, y: boxRect.minY)),
            (.topRight, CGPoint(x: boxRect.maxX, y: boxRect.minY)),
            (.bottomLeft, CGPoint(x: boxRect.minX, y: boxRect.maxY)),
            (.bottomRight, CGPoint(x: boxRect.maxX, y: boxRect.maxY))
        ]

        let hitRadius: CGFloat = 34
        var closestTarget: CropDragTarget?
        var closestDistance = hitRadius

        for (target, corner) in corners {
            let distance = hypot(point.x - corner.x, point.y - corner.y)
            if distance <= closestDistance {
                closestDistance = distance
                closestTarget = target
            }
        }
        if let closestTarget {
            return closestTarget
        }

        if boxRect.insetBy(dx: -8, dy: -8).contains(point) {
            return .interior
        }
        return nil
    }

    private func handleDragChanged(
        _ value: DragGesture.Value,
        fittedRect: CGRect,
        currentBoxRect: CGRect
    ) {
        if dragStartRect == nil {
            dragStartRect = cropRect
            activeDragTarget = hitTestTarget(at: value.startLocation, boxRect: currentBoxRect)
        }
        guard let start = dragStartRect, let target = activeDragTarget else { return }

        let dx = value.translation.width / max(1, fittedRect.width)
        let dy = value.translation.height / max(1, fittedRect.height)

        switch target {
        case .topLeft:
            let newMinX = max(0, min(start.maxX - minNormalizedSide, start.minX + dx))
            let newMinY = max(0, min(start.maxY - minNormalizedSide, start.minY + dy))
            cropRect = CGRect(
                x: newMinX,
                y: newMinY,
                width: start.maxX - newMinX,
                height: start.maxY - newMinY
            )
        case .topRight:
            let newMaxX = min(1, max(start.minX + minNormalizedSide, start.maxX + dx))
            let newMinY = max(0, min(start.maxY - minNormalizedSide, start.minY + dy))
            cropRect = CGRect(
                x: start.minX,
                y: newMinY,
                width: newMaxX - start.minX,
                height: start.maxY - newMinY
            )
        case .bottomLeft:
            let newMinX = max(0, min(start.maxX - minNormalizedSide, start.minX + dx))
            let newMaxY = min(1, max(start.minY + minNormalizedSide, start.maxY + dy))
            cropRect = CGRect(
                x: newMinX,
                y: start.minY,
                width: start.maxX - newMinX,
                height: newMaxY - start.minY
            )
        case .bottomRight:
            let newMaxX = min(1, max(start.minX + minNormalizedSide, start.maxX + dx))
            let newMaxY = min(1, max(start.minY + minNormalizedSide, start.maxY + dy))
            cropRect = CGRect(
                x: start.minX,
                y: start.minY,
                width: newMaxX - start.minX,
                height: newMaxY - start.minY
            )
        case .interior:
            let newMinX = max(0, min(1 - start.width, start.minX + dx))
            let newMinY = max(0, min(1 - start.height, start.minY + dy))
            cropRect = CGRect(
                x: newMinX,
                y: newMinY,
                width: start.width,
                height: start.height
            )
        }
    }
}
