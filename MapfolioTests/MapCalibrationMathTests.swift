import CoreLocation
import MapKit
import UIKit
import XCTest
@testable import Mapfolio

final class MapCalibrationMathTests: XCTestCase {
    private let sampleOrigin = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
    private let sampleImageSize = CGSize(width: 1000, height: 800)

    func testRoughMapPlacementAffineRoundTrip() {
        let placement = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 24.0,
            rotationRadians: .pi / 6
        )

        let transform = placement.affineTransform(imageSize: sampleImageSize)
        XCTAssertTrue(transform.isValid)

        let centerMapPoint = transform.apply(
            imageX: Double(sampleImageSize.width) * 0.5,
            imageY: Double(sampleImageSize.height) * 0.5
        )
        XCTAssertEqual(centerMapPoint.x, placement.centerX, accuracy: 1e-6)
        XCTAssertEqual(centerMapPoint.y, placement.centerY, accuracy: 1e-6)
        XCTAssertEqual(transform.averageMapPointsPerPixel, placement.mapPointsPerPixel, accuracy: 1e-6)
        XCTAssertEqual(transform.rotationDegrees, 30.0, accuracy: 1e-6)

        let testPoints = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: 1000, y: 0),
            CGPoint(x: 1000, y: 800),
            CGPoint(x: 0, y: 800),
            CGPoint(x: 325, y: 610)
        ]
        for pt in testPoints {
            let mapped = transform.apply(pt)
            guard let recovered = transform.inverse(mapped) else {
                XCTFail("Expected inverse to succeed for \(pt)")
                return
            }
            XCTAssertEqual(Double(recovered.x), Double(pt.x), accuracy: 1e-6)
            XCTAssertEqual(Double(recovered.y), Double(pt.y), accuracy: 1e-6)
        }

        // Verify 90-degree clockwise rotation maps top-center to the east of center.
        let rotated90 = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 10.0,
            rotationRadians: .pi / 2
        ).affineTransform(imageSize: sampleImageSize)
        let topCenter = rotated90.apply(imageX: 500, imageY: 0)
        XCTAssertEqual(topCenter.x, sampleOrigin.x + 4000.0, accuracy: 1e-6)
        XCTAssertEqual(topCenter.y, sampleOrigin.y, accuracy: 1e-6)
    }

    func testAffineTransformApplyInverseContainsAndBoundingRect() {
        let transform = MapAffineTransform(
            a: 20.0,
            b: -5.0,
            tx: sampleOrigin.x - 8_000.0,
            c: 4.0,
            d: 22.0,
            ty: sampleOrigin.y - 6_000.0
        )
        XCTAssertTrue(transform.isValid)

        let interior = CGPoint(x: 420, y: 290)
        let mapped = transform.apply(interior)
        let inverse = transform.inverse(mapped)
        XCTAssertNotNil(inverse)
        XCTAssertEqual(Double(inverse?.x ?? -1), Double(interior.x), accuracy: 1e-6)
        XCTAssertEqual(Double(inverse?.y ?? -1), Double(interior.y), accuracy: 1e-6)

        XCTAssertTrue(transform.contains(mapPoint: mapped, imageSize: sampleImageSize))
        let outside = transform.apply(imageX: -5, imageY: 200)
        XCTAssertFalse(transform.contains(mapPoint: outside, imageSize: sampleImageSize))
        XCTAssertTrue(transform.contains(mapPoint: outside, imageSize: sampleImageSize, marginPixels: 10))

        let bounds = transform.boundingMapRect(imageSize: sampleImageSize)
        XCTAssertGreaterThan(bounds.width, 0)
        XCTAssertGreaterThan(bounds.height, 0)
        for corner in transform.corners(imageSize: sampleImageSize) {
            XCTAssertGreaterThanOrEqual(corner.x, bounds.minX - 1e-6)
            XCTAssertLessThanOrEqual(corner.x, bounds.maxX + 1e-6)
            XCTAssertGreaterThanOrEqual(corner.y, bounds.minY - 1e-6)
            XCTAssertLessThanOrEqual(corner.y, bounds.maxY + 1e-6)
        }

        let singular = MapAffineTransform(a: 0, b: 0, tx: 10, c: 0, d: 0, ty: 20)
        XCTAssertFalse(singular.isValid)
        XCTAssertNil(singular.inverse(mapped))
        XCTAssertFalse(singular.contains(mapPoint: mapped, imageSize: sampleImageSize))
    }

    func testSolverZeroPinsReturnsRough() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 20.0,
            rotationRadians: 0.2
        )

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: []
        )

        XCTAssertEqual(result.mode, .rough)
        XCTAssertTrue(result.residuals.isEmpty)
        XCTAssertEqual(result.meanErrorMeters, 0, accuracy: 1e-9)
        XCTAssertEqual(result.transform, rough.affineTransform(imageSize: sampleImageSize))
    }

    func testSolverOnePinReturnsTranslationWithZeroResidual() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 20.0,
            rotationRadians: 0.15
        )
        let base = rough.affineTransform(imageSize: sampleImageSize)
        let pinTarget = MKMapPoint(x: sampleOrigin.x + 1_200, y: sampleOrigin.y - 800)
        let pin = CalibrationControlPoint(
            imageX: 300,
            imageY: 250,
            mapX: pinTarget.x,
            mapY: pinTarget.y
        )

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: [pin]
        )

        XCTAssertEqual(result.mode, .translation)
        XCTAssertEqual(result.residuals.count, 1)
        XCTAssertEqual(result.meanErrorMeters, 0, accuracy: 1e-6)
        XCTAssertEqual(result.residualMeters(for: pin.id) ?? -1, 0, accuracy: 1e-6)
        XCTAssertEqual(result.transform.a, base.a, accuracy: 1e-9)
        XCTAssertEqual(result.transform.b, base.b, accuracy: 1e-9)
        XCTAssertEqual(result.transform.c, base.c, accuracy: 1e-9)
        XCTAssertEqual(result.transform.d, base.d, accuracy: 1e-9)

        let mapped = result.transform.apply(pin.imagePoint)
        XCTAssertEqual(mapped.x, pinTarget.x, accuracy: 1e-6)
        XCTAssertEqual(mapped.y, pinTarget.y, accuracy: 1e-6)
    }

    func testSolverTwoPinsReturnsSimilarityWithZeroResidualAndAccurateScaleRotation() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 15.0,
            rotationRadians: 0
        )
        let expectedScale = 28.0
        let expectedRadians = -Double.pi / 4
        let trueTransform = RoughMapPlacement(
            centerX: sampleOrigin.x + 500,
            centerY: sampleOrigin.y - 400,
            mapPointsPerPixel: expectedScale,
            rotationRadians: expectedRadians
        ).affineTransform(imageSize: sampleImageSize)

        let p1Img = CGPoint(x: 200, y: 200)
        let p2Img = CGPoint(x: 820, y: 610)
        let p1Map = trueTransform.apply(p1Img)
        let p2Map = trueTransform.apply(p2Img)

        let pins = [
            CalibrationControlPoint(imageX: Double(p1Img.x), imageY: Double(p1Img.y), mapX: p1Map.x, mapY: p1Map.y),
            CalibrationControlPoint(imageX: Double(p2Img.x), imageY: Double(p2Img.y), mapX: p2Map.x, mapY: p2Map.y)
        ]

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: pins
        )

        XCTAssertEqual(result.mode, .similarity)
        XCTAssertEqual(result.residuals.count, 2)
        XCTAssertEqual(result.meanErrorMeters, 0, accuracy: 1e-4)
        XCTAssertEqual(result.transform.averageMapPointsPerPixel, expectedScale, accuracy: 1e-6)
        XCTAssertEqual(result.transform.rotationDegrees, -45.0, accuracy: 1e-6)
    }

    func testSolverThreePinsReturnsAffineWithZeroResidual() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 20.0,
            rotationRadians: 0
        )
        let trueAffine = MapAffineTransform(
            a: 22.0,
            b: -3.5,
            tx: sampleOrigin.x - 10_000,
            c: 4.0,
            d: 27.0,
            ty: sampleOrigin.y - 9_000
        )

        let imagePoints = [
            CGPoint(x: 150, y: 180),
            CGPoint(x: 850, y: 220),
            CGPoint(x: 420, y: 710)
        ]
        let pins = imagePoints.map { pt in
            let mp = trueAffine.apply(pt)
            return CalibrationControlPoint(imageX: Double(pt.x), imageY: Double(pt.y), mapX: mp.x, mapY: mp.y)
        }

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: pins
        )

        XCTAssertEqual(result.mode, .affine)
        XCTAssertEqual(result.residuals.count, 3)
        XCTAssertEqual(result.meanErrorMeters, 0, accuracy: 1e-4)
        XCTAssertEqual(result.transform.a, trueAffine.a, accuracy: 1e-6)
        XCTAssertEqual(result.transform.b, trueAffine.b, accuracy: 1e-6)
        XCTAssertEqual(result.transform.c, trueAffine.c, accuracy: 1e-6)
        XCTAssertEqual(result.transform.d, trueAffine.d, accuracy: 1e-6)
        XCTAssertEqual(result.transform.tx, trueAffine.tx, accuracy: 1e-4)
        XCTAssertEqual(result.transform.ty, trueAffine.ty, accuracy: 1e-4)
    }

    func testSolverFourPinsWithPerturbationReportsPositiveResiduals() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 20.0,
            rotationRadians: 0
        )
        let trueAffine = MapAffineTransform(
            a: 20.0,
            b: -2.0,
            tx: sampleOrigin.x - 10_000,
            c: 2.0,
            d: 21.0,
            ty: sampleOrigin.y - 8_000
        )

        let imagePoints = [
            CGPoint(x: 100, y: 100),
            CGPoint(x: 900, y: 100),
            CGPoint(x: 900, y: 700),
            CGPoint(x: 100, y: 700)
        ]
        var pins = imagePoints.map { pt in
            let mp = trueAffine.apply(pt)
            return CalibrationControlPoint(imageX: Double(pt.x), imageY: Double(pt.y), mapX: mp.x, mapY: mp.y)
        }
        // Perturb the fourth pin so an exact 6-DOF affine fit has non-zero residuals.
        pins[3].mapX += 300.0
        pins[3].mapY -= 240.0

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: pins
        )

        XCTAssertEqual(result.mode, .affine)
        XCTAssertEqual(result.residuals.count, 4)
        XCTAssertGreaterThan(result.meanErrorMeters, 1.0)
        for pin in pins {
            let residual = result.residualMeters(for: pin.id)
            XCTAssertNotNil(residual)
            XCTAssertGreaterThan(residual ?? 0, 0)
        }
        let average = result.residuals.reduce(0.0) { $0 + $1.errorMeters } / Double(result.residuals.count)
        XCTAssertEqual(result.meanErrorMeters, average, accuracy: 1e-9)
    }

    func testSolverCollinearThreePinsRejectsAffineAndFallsBackCleanly() {
        let rough = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 20.0,
            rotationRadians: 0
        )
        let linear = RoughMapPlacement(
            centerX: sampleOrigin.x,
            centerY: sampleOrigin.y,
            mapPointsPerPixel: 25.0,
            rotationRadians: 0.1
        ).affineTransform(imageSize: sampleImageSize)

        let collinearPoints = [
            CGPoint(x: 100, y: 300),
            CGPoint(x: 500, y: 300),
            CGPoint(x: 900, y: 300)
        ]
        let pins = collinearPoints.map { pt in
            let mp = linear.apply(pt)
            return CalibrationControlPoint(imageX: Double(pt.x), imageY: Double(pt.y), mapX: mp.x, mapY: mp.y)
        }

        XCTAssertNil(MapCalibrationSolver.fitAffine(controlPoints: pins))

        let result = MapCalibrationSolver.solve(
            imageSize: sampleImageSize,
            rough: rough,
            controlPoints: pins
        )
        XCTAssertEqual(result.mode, .similarity)
        XCTAssertTrue(result.transform.isValid)
        XCTAssertEqual(result.meanErrorMeters, 0, accuracy: 1e-4)
    }

    func testFitAffineRejectsMirrorFlippedThreePins() {
        let mirrored = MapAffineTransform(
            a: -20.0,
            b: 0.0,
            tx: sampleOrigin.x + 10_000,
            c: 0.0,
            d: 20.0,
            ty: sampleOrigin.y - 8_000
        )
        let imagePoints = [
            CGPoint(x: 150, y: 150),
            CGPoint(x: 850, y: 150),
            CGPoint(x: 500, y: 680)
        ]
        let pins = imagePoints.map { pt in
            let mp = mirrored.apply(pt)
            return CalibrationControlPoint(imageX: Double(pt.x), imageY: Double(pt.y), mapX: mp.x, mapY: mp.y)
        }

        XCTAssertNil(MapCalibrationSolver.fitAffine(controlPoints: pins))
    }

    func testImportedMapImageCroppedDimensions() {
        let sample = ImportedMapImageUtilities.makeSampleTestMapImage()
        XCTAssertEqual(sample.size.width, 960, accuracy: 1)
        XCTAssertEqual(sample.size.height, 720, accuracy: 1)

        let halfCrop = ImportedMapImageUtilities.cropped(
            sample,
            normalizedRect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        )
        XCTAssertEqual(halfCrop.size.width, 480, accuracy: 2)
        XCTAssertEqual(halfCrop.size.height, 360, accuracy: 2)

        let asymmetricCrop = ImportedMapImageUtilities.cropped(
            sample,
            normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.25, height: 0.5)
        )
        XCTAssertEqual(asymmetricCrop.size.width, 240, accuracy: 2)
        XCTAssertEqual(asymmetricCrop.size.height, 360, accuracy: 2)

        let fullCrop = ImportedMapImageUtilities.cropped(
            sample,
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        XCTAssertEqual(fullCrop.size.width, 960, accuracy: 2)
        XCTAssertEqual(fullCrop.size.height, 720, accuracy: 2)
    }
}
