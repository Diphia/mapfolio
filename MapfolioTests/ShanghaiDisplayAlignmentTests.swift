import CoreLocation
import MapKit
import XCTest
@testable import Mapfolio

final class ShanghaiDisplayAlignmentTests: XCTestCase {
    private let pointsPerProjectedMetre = MKMapRect.world.width / (2 * Double.pi * 6_378_137)

    func testClassifyAllLandmarksSourceAndMainland() {
        XCTAssertEqual(ShanghaiDisplayProfile.landmarks.count, 3)

        for landmark in ShanghaiDisplayProfile.landmarks {
            XCTAssertEqual(
                ShanghaiDisplayProfile.classify(landmark.source, for: landmark),
                .source,
                "Expected source coordinate of \(landmark.query) to classify as .source"
            )
            XCTAssertEqual(
                ShanghaiDisplayProfile.classify(landmark.mainland, for: landmark),
                .mainland,
                "Expected mainland coordinate of \(landmark.query) to classify as .mainland"
            )

            // Small GPS/POI jitter (~15m) should still classify consistently.
            let nudgedSource = CLLocationCoordinate2D(
                latitude: landmark.source.latitude + 0.0001,
                longitude: landmark.source.longitude - 0.0001
            )
            let nudgedMainland = CLLocationCoordinate2D(
                latitude: landmark.mainland.latitude - 0.0001,
                longitude: landmark.mainland.longitude + 0.0001
            )
            XCTAssertEqual(ShanghaiDisplayProfile.classify(nudgedSource, for: landmark), .source)
            XCTAssertEqual(ShanghaiDisplayProfile.classify(nudgedMainland, for: landmark), .mainland)
        }
    }

    func testClassifyFarAndAmbiguousCoordinatesReturnNil() {
        let tokyo = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        for landmark in ShanghaiDisplayProfile.landmarks {
            XCTAssertNil(
                ShanghaiDisplayProfile.classify(tokyo, for: landmark),
                "Far coordinate must return nil for \(landmark.query)"
            )

            let midpoint = CLLocationCoordinate2D(
                latitude: (landmark.source.latitude + landmark.mainland.latitude) * 0.5,
                longitude: (landmark.source.longitude + landmark.mainland.longitude) * 0.5
            )
            XCTAssertNil(
                ShanghaiDisplayProfile.classify(midpoint, for: landmark),
                "Ambiguous midpoint coordinate must return nil for \(landmark.query)"
            )
        }
    }

    func testDisplayOffsetMapPoints() {
        for mapID in ["shanghai1946", "beijing1930", "paris1811", "london1765", "user-custom"] {
            XCTAssertEqual(
                ShanghaiDisplayProfile.source.displayOffsetMapPoints(for: mapID),
                .zero,
                ".source profile must always return zero offset for \(mapID)"
            )
        }

        XCTAssertEqual(ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "paris1811"), .zero)
        XCTAssertEqual(ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "london1765"), .zero)
        XCTAssertEqual(ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "user-custom"), .zero)

        let shanghaiOffset = ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "shanghai1946")
        XCTAssertGreaterThan(shanghaiOffset.x, 0)
        XCTAssertGreaterThan(shanghaiOffset.y, 0)
        XCTAssertEqual(Double(shanghaiOffset.x), 485.0 * pointsPerProjectedMetre, accuracy: 1e-3)
        XCTAssertEqual(Double(shanghaiOffset.y), 300.0 * pointsPerProjectedMetre, accuracy: 1e-3)

        let beijingOffset = ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "beijing1930")
        XCTAssertGreaterThan(beijingOffset.x, 0)
        XCTAssertLessThan(beijingOffset.y, 0)
        XCTAssertEqual(Double(beijingOffset.x), 695.0 * pointsPerProjectedMetre, accuracy: 1e-3)
        XCTAssertEqual(Double(beijingOffset.y), -204.0 * pointsPerProjectedMetre, accuracy: 1e-3)
    }

    func testDisplayBoundsShiftsWithoutMainlandSQLiteOnDisk() {
        // Test bundle contains no *Mainland.sqlite archives, verifying runtime shifting works without them.
        let bundleWithoutMainlandArchives = Bundle(for: ShanghaiDisplayAlignmentTests.self)
        let original = ShanghaiLayer.bounds

        XCTAssertTrue(
            MKMapRectEqualToRect(
                ShanghaiDisplayProfile.source.displayBounds(
                    for: original,
                    mapID: "shanghai1946",
                    bundle: bundleWithoutMainlandArchives
                ),
                original
            )
        )

        let shanghaiOffset = ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "shanghai1946")
        let shiftedShanghai = ShanghaiDisplayProfile.mainland.displayBounds(
            for: original,
            mapID: "shanghai1946",
            bundle: bundleWithoutMainlandArchives
        )
        XCTAssertEqual(shiftedShanghai.origin.x, original.origin.x + Double(shanghaiOffset.x), accuracy: 1e-3)
        XCTAssertEqual(shiftedShanghai.origin.y, original.origin.y + Double(shanghaiOffset.y), accuracy: 1e-3)
        XCTAssertEqual(shiftedShanghai.size.width, original.size.width, accuracy: 1e-6)
        XCTAssertEqual(shiftedShanghai.size.height, original.size.height, accuracy: 1e-6)

        let beijingOffset = ShanghaiDisplayProfile.mainland.displayOffsetMapPoints(for: "beijing1930")
        let shiftedBeijing = ShanghaiDisplayProfile.mainland.displayBounds(
            for: original,
            mapID: "beijing1930",
            bundle: bundleWithoutMainlandArchives
        )
        XCTAssertEqual(shiftedBeijing.origin.x, original.origin.x + Double(beijingOffset.x), accuracy: 1e-3)
        XCTAssertEqual(shiftedBeijing.origin.y, original.origin.y + Double(beijingOffset.y), accuracy: 1e-3)
        XCTAssertEqual(shiftedBeijing.size.width, original.size.width, accuracy: 1e-6)
        XCTAssertEqual(shiftedBeijing.size.height, original.size.height, accuracy: 1e-6)

        for unaffectedID in ["paris1811", "london1765"] {
            let shifted = ShanghaiDisplayProfile.mainland.displayBounds(
                for: original,
                mapID: unaffectedID,
                bundle: bundleWithoutMainlandArchives
            )
            XCTAssertTrue(MKMapRectEqualToRect(shifted, original))
        }
    }

    func testDisplayURLReturnsSourceURL() {
        let shanghaiURL = URL(fileURLWithPath: "/tmp/Shanghai1946.sqlite")
        let beijingURL = URL(fileURLWithPath: "/tmp/Beijing1930.sqlite")

        XCTAssertEqual(ShanghaiDisplayProfile.source.displayURL(for: shanghaiURL), shanghaiURL)
        XCTAssertEqual(ShanghaiDisplayProfile.mainland.displayURL(for: shanghaiURL), shanghaiURL)
        XCTAssertEqual(ShanghaiDisplayProfile.mainland.displayURL(for: beijingURL), beijingURL)
    }
}
