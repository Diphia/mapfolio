import CoreLocation
import MapKit
import SQLite3
import UIKit
import XCTest
@testable import Mapfolio

final class UserMapTileBakerTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MapfolioTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try super.tearDownWithError()
    }

    func testComputeZoomRangeAndTileIndexBounds() {
        let imageSize = CGSize(width: 960, height: 720)
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
        let placement = RoughMapPlacement.initial(
            imageSize: imageSize,
            around: center,
            visibleMapWidth: 40_000
        )
        let transform = placement.affineTransform(imageSize: imageSize)
        let bounds = transform.boundingMapRect(imageSize: imageSize)

        let zoomRange = UserMapTileBaker.computeZoomRange(
            imageSize: imageSize,
            transform: transform,
            bounds: bounds
        )

        XCTAssertGreaterThanOrEqual(zoomRange.lowerBound, 2)
        XCTAssertLessThanOrEqual(zoomRange.upperBound, 19)
        XCTAssertLessThanOrEqual(zoomRange.lowerBound, zoomRange.upperBound)

        let maxZoom = zoomRange.upperBound
        let indexBounds = UserMapTileBaker.tileIndexBounds(for: bounds, zoom: maxZoom)
        let maxTileIndex = (1 << maxZoom) - 1
        XCTAssertGreaterThanOrEqual(indexBounds.x0, 0)
        XCTAssertLessThanOrEqual(indexBounds.x0, indexBounds.x1)
        XCTAssertLessThanOrEqual(indexBounds.x1, maxTileIndex)
        XCTAssertGreaterThanOrEqual(indexBounds.y0, 0)
        XCTAssertLessThanOrEqual(indexBounds.y0, indexBounds.y1)
        XCTAssertLessThanOrEqual(indexBounds.y1, maxTileIndex)

        let tileGridCount = (indexBounds.x1 - indexBounds.x0 + 1) * (indexBounds.y1 - indexBounds.y0 + 1)
        XCTAssertLessThanOrEqual(tileGridCount, 220)
    }

    func testBakeSampleTestMapImageWritesValidSQLite() throws {
        let sampleImage = ImportedMapImageUtilities.makeSampleTestMapImage()
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
        let placement = RoughMapPlacement(
            centerX: center.x,
            centerY: center.y,
            mapPointsPerPixel: 40.0,
            rotationRadians: 0
        )
        let transform = placement.affineTransform(imageSize: sampleImage.size)
        let outputURL = tempDirectory.appendingPathComponent("baked-sample.sqlite")

        let result = try UserMapTileBaker.bake(
            image: sampleImage,
            transform: transform,
            to: outputURL
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
        XCTAssertGreaterThan(result.tileCount, 0)
        XCTAssertLessThanOrEqual(result.minZoom, result.maxZoom)

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(outputURL.path, &db, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { if let db { sqlite3_close(db) } }

        var stmt: OpaquePointer?
        XCTAssertEqual(
            sqlite3_prepare_v2(db, "SELECT COUNT(*), MIN(z), MAX(z) FROM tiles", -1, &stmt, nil),
            SQLITE_OK
        )
        defer { if let stmt { sqlite3_finalize(stmt) } }

        XCTAssertEqual(sqlite3_step(stmt), SQLITE_ROW)
        XCTAssertEqual(Int(sqlite3_column_int(stmt, 0)), result.tileCount)
        XCTAssertGreaterThanOrEqual(Int(sqlite3_column_int(stmt, 1)), result.minZoom)
        XCTAssertLessThanOrEqual(Int(sqlite3_column_int(stmt, 2)), result.maxZoom)
    }

    func testUserMapStorageSaveLoadUpdateMetadataAndBackupExclusion() throws {
        let storage = UserMapStorage(rootDirectory: tempDirectory.appendingPathComponent("UserMaps", isDirectory: true))
        let sampleImage = ImportedMapImageUtilities.makeSampleTestMapImage()
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
        let placement = RoughMapPlacement(
            centerX: center.x,
            centerY: center.y,
            mapPointsPerPixel: 60.0,
            rotationRadians: 0
        )
        let fit = MapCalibrationSolver.solve(
            imageSize: sampleImage.size,
            rough: placement,
            controlPoints: []
        )

        let saved = try storage.saveMap(
            existingRecord: nil,
            image: sampleImage,
            title: "Original Park Plan",
            yearNumber: "1924",
            regionLabel: "Shanghai",
            roughPlacement: placement,
            controlPoints: [],
            fitResult: fit,
            calibrationProfile: .source
        )

        XCTAssertEqual(saved.revision, 1)
        XCTAssertEqual(storage.loadRecord(id: saved.id), saved)

        let tilesURL = storage.tilesURL(for: saved.id, revision: saved.revision)
        let previewURL = storage.previewImageURL(for: saved.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tilesURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: previewURL.path))

        let tilesBackupValues = try tilesURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(tilesBackupValues.isExcludedFromBackup, true)
        let previewBackupValues = try previewURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(previewBackupValues.isExcludedFromBackup, true)

        let updated = try storage.updateMetadata(
            id: saved.id,
            title: "Renamed Park Plan",
            yearNumber: "1926",
            regionLabel: "Jing'an"
        )

        XCTAssertEqual(updated.id, saved.id)
        XCTAssertEqual(updated.revision, saved.revision, "Metadata update must not trigger a tile re-bake.")
        XCTAssertEqual(updated.title, "Renamed Park Plan")
        XCTAssertEqual(updated.yearNumber, "1926")
        XCTAssertEqual(updated.regionLabel, "Jing'an")
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.tilesURL(for: saved.id, revision: 1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.tilesURL(for: saved.id, revision: 2).path))

        let reloaded = storage.loadRecord(id: saved.id)
        XCTAssertEqual(reloaded?.title, "Renamed Park Plan")
        XCTAssertEqual(reloaded?.yearNumber, "1926")
        XCTAssertEqual(reloaded?.regionLabel, "Jing'an")
        XCTAssertEqual(reloaded?.revision, 1)
    }

    func testTileArchiveOverlayMaximumZCappedByStoredZoomPlusFour() throws {
        // Bake a wide-extent map so its stored maxZoom is well below 17 (e.g. zoom ~9).
        let sampleImage = ImportedMapImageUtilities.makeSampleTestMapImage()
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
        let widePlacement = RoughMapPlacement(
            centerX: center.x,
            centerY: center.y,
            mapPointsPerPixel: 4_000.0,
            rotationRadians: 0
        )
        let wideTransform = widePlacement.affineTransform(imageSize: sampleImage.size)
        let lowZoomURL = tempDirectory.appendingPathComponent("low-zoom.sqlite")

        let bakeResult = try UserMapTileBaker.bake(
            image: sampleImage,
            transform: wideTransform,
            to: lowZoomURL
        )
        XCTAssertLessThan(bakeResult.maxZoom, 15, "Test archive should have a low maxStoredZoom.")

        let lowZoomOverlay = TileArchiveOverlay(
            archive: lowZoomURL,
            bounds: wideTransform.boundingMapRect(imageSize: sampleImage.size),
            offsetMapPoints: CGPoint(x: 12, y: -8)
        )
        XCTAssertEqual(lowZoomOverlay.maximumZ, min(21, bakeResult.maxZoom + 4))
        XCTAssertNotEqual(lowZoomOverlay.maximumZ, 21)

        // Verify high stored zoom (e.g. z = 19) is still capped at 21.
        let highZoomURL = tempDirectory.appendingPathComponent("high-zoom.sqlite")
        try writeSyntheticTileSQLite(at: highZoomURL, zooms: [15, 19])
        let highZoomOverlay = TileArchiveOverlay(archive: highZoomURL, bounds: ShanghaiLayer.bounds)
        XCTAssertEqual(highZoomOverlay.minimumZ, 15)
        XCTAssertEqual(highZoomOverlay.maximumZ, 21)
    }

    private func writeSyntheticTileSQLite(at url: URL, zooms: [Int]) throws {
        var db: OpaquePointer?
        XCTAssertEqual(
            sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil),
            SQLITE_OK
        )
        defer { if let db { sqlite3_close(db) } }

        let createSQL = """
            CREATE TABLE tiles (
                z INTEGER NOT NULL,
                x INTEGER NOT NULL,
                y INTEGER NOT NULL,
                data BLOB NOT NULL,
                PRIMARY KEY (z, x, y)
            ) WITHOUT ROWID;
            """
        XCTAssertEqual(sqlite3_exec(db, createSQL, nil, nil, nil), SQLITE_OK)

        var stmt: OpaquePointer?
        XCTAssertEqual(
            sqlite3_prepare_v2(db, "INSERT INTO tiles (z, x, y, data) VALUES (?, ?, ?, ?)", -1, &stmt, nil),
            SQLITE_OK
        )
        defer { if let stmt { sqlite3_finalize(stmt) } }

        let payload = Data([0x00])
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for z in zooms {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_int(stmt, 1, Int32(z))
            sqlite3_bind_int(stmt, 2, 0)
            sqlite3_bind_int(stmt, 3, 0)
            _ = payload.withUnsafeBytes { bytes in
                sqlite3_bind_blob(stmt, 4, bytes.baseAddress, Int32(payload.count), transient)
            }
            XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        }
    }
}
