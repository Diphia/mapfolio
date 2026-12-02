import CoreGraphics
import Foundation
import ImageIO
import MapKit
import SQLite3
import UIKit
import UniformTypeIdentifiers

struct SerializedMapRect: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ rect: MKMapRect) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    var mapRect: MKMapRect {
        MKMapRect(x: x, y: y, width: width, height: height)
    }
}

struct UserMapRecord: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var yearNumber: String
    var regionLabel: String
    var createdAt: Date
    var updatedAt: Date
    var imageWidth: Double
    var imageHeight: Double
    var roughPlacement: RoughMapPlacement
    var controlPoints: [CalibrationControlPoint]
    var transform: MapAffineTransform
    var fitMode: CalibrationFitMode
    var bounds: SerializedMapRect
    var minZoom: Int
    var maxZoom: Int
    var calibrationProfile: String
    /// Incrementing revision forces MapCanvas / preview caches to reload after recalibration.
    var revision: Int

    var previewZoom: Int {
        min(maxZoom, max(minZoom, minZoom + 2))
    }
}

struct BakedTileArchiveResult {
    let minZoom: Int
    let maxZoom: Int
    let tileCount: Int
}

enum UserMapTileBakerError: LocalizedError {
    case invalidImage
    case invalidTransform
    case sqliteFailure(String)
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "Unable to decode the selected map image."
        case .invalidTransform:
            return "The map alignment transform is invalid."
        case .sqliteFailure(let message):
            return "Failed to write tile archive: \(message)"
        case .emptyOutput:
            return "No map tiles could be generated for the current alignment."
        }
    }
}

enum UserMapStorageError: LocalizedError {
    case recordNotFound(String)

    var errorDescription: String? {
        switch self {
        case .recordNotFound(let id):
            return "User map record '\(id)' could not be found."
        }
    }
}

enum UserMapTileBaker {
    private static let tileSize = 256
    private static let maxTilesAtMaxZoom = 220
    private static let maxZoomSpan = 6
    private static let parallelBatchSize = 24

    private struct TileJob {
        let zoom: Int
        let x: Int
        let y: Int
        let tileSpan: Double
    }

    private final class ConcurrentTileResults: @unchecked Sendable {
        private let buffer: UnsafeMutableBufferPointer<Data?>
        let count: Int

        init(count: Int) {
            self.count = count
            self.buffer = UnsafeMutableBufferPointer<Data?>.allocate(capacity: count)
            self.buffer.initialize(repeating: nil)
        }

        deinit {
            buffer.deinitialize()
            buffer.deallocate()
        }

        func set(_ data: Data?, at index: Int) {
            buffer[index] = data
        }

        subscript(index: Int) -> Data? {
            buffer[index]
        }
    }

    static func computeZoomRange(
        imageSize: CGSize,
        transform: MapAffineTransform,
        bounds: MKMapRect
    ) -> ClosedRange<Int> {
        let worldWidth = MKMapRect.world.width
        let mpp = transform.averageMapPointsPerPixel
        let nativeZoom = log2(worldWidth / (Double(tileSize) * max(1e-6, mpp)))
        var maxZoom = min(19, max(4, Int(ceil(nativeZoom))))

        while maxZoom > 4 {
            let range = tileIndexBounds(for: bounds, zoom: maxZoom)
            let count = (range.x1 - range.x0 + 1) * (range.y1 - range.y0 + 1)
            if count <= maxTilesAtMaxZoom {
                break
            }
            maxZoom -= 1
        }

        let maxSpan = max(1.0, max(bounds.width, bounds.height))
        let fitZoom = Int(floor(log2(worldWidth / maxSpan)))
        let minZoom = max(2, min(maxZoom, max(maxZoom - maxZoomSpan, fitZoom - 1)))
        return minZoom...maxZoom
    }

    static func tileIndexBounds(for bounds: MKMapRect, zoom: Int) -> (x0: Int, x1: Int, y0: Int, y1: Int) {
        let count = 1 << zoom
        let span = MKMapRect.world.width / Double(count)
        let x0 = max(0, min(count - 1, Int(floor(bounds.minX / span))))
        let x1 = max(x0, min(count - 1, Int(floor((bounds.maxX - 1e-6) / span))))
        let y0 = max(0, min(count - 1, Int(floor(bounds.minY / span))))
        let y1 = max(y0, min(count - 1, Int(floor((bounds.maxY - 1e-6) / span))))
        return (x0, x1, y0, y1)
    }

    /// Separating Axis Theorem (SAT) intersection test between an axis-aligned tile rect
    /// and a convex quadrilateral in `MKMapPoint` space.
    static func tileIntersectsQuad(tileRect: MKMapRect, quad: [MKMapPoint]) -> Bool {
        guard quad.count == 4 else { return true }

        // Test tile X and Y axes (AABB quick reject).
        var qMinX = quad[0].x
        var qMaxX = quad[0].x
        var qMinY = quad[0].y
        var qMaxY = quad[0].y
        for i in 1..<4 {
            let p = quad[i]
            if p.x < qMinX { qMinX = p.x }
            if p.x > qMaxX { qMaxX = p.x }
            if p.y < qMinY { qMinY = p.y }
            if p.y > qMaxY { qMaxY = p.y }
        }
        if qMaxX < tileRect.minX || tileRect.maxX < qMinX { return false }
        if qMaxY < tileRect.minY || tileRect.maxY < qMinY { return false }

        // Test each quad edge normal.
        let rMinX = tileRect.minX
        let rMaxX = tileRect.maxX
        let rMinY = tileRect.minY
        let rMaxY = tileRect.maxY

        for i in 0..<4 {
            let p0 = quad[i]
            let p1 = quad[(i + 1) % 4]
            let nx = -(p1.y - p0.y)
            let ny = p1.x - p0.x
            if nx == 0 && ny == 0 { continue }

            var quadProjMin = quad[0].x * nx + quad[0].y * ny
            var quadProjMax = quadProjMin
            for j in 1..<4 {
                let proj = quad[j].x * nx + quad[j].y * ny
                if proj < quadProjMin { quadProjMin = proj }
                if proj > quadProjMax { quadProjMax = proj }
            }

            let rectProjMin = min(rMinX * nx, rMaxX * nx) + min(rMinY * ny, rMaxY * ny)
            let rectProjMax = max(rMinX * nx, rMaxX * nx) + max(rMinY * ny, rMaxY * ny)

            if quadProjMax < rectProjMin || rectProjMax < quadProjMin {
                return false
            }
        }

        return true
    }

    static func bake(
        image: UIImage,
        transform: MapAffineTransform,
        to outputURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) throws -> BakedTileArchiveResult {
        guard let cgImage = image.cgImage else {
            throw UserMapTileBakerError.invalidImage
        }
        guard transform.isValid else {
            throw UserMapTileBakerError.invalidTransform
        }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let quad = transform.corners(imageSize: imageSize)
        let bounds = transform.boundingMapRect(imageSize: imageSize)
        let zoomRange = computeZoomRange(imageSize: imageSize, transform: transform, bounds: bounds)

        let worldWidth = MKMapRect.world.width
        var jobs: [TileJob] = []
        for zoom in zoomRange {
            let tileSpan = worldWidth / Double(1 << zoom)
            // Expand by 1 tile pixel so edge anti-aliasing is never clipped by SAT culling.
            let margin = tileSpan / Double(tileSize)
            let range = tileIndexBounds(for: bounds, zoom: zoom)
            for y in range.y0...range.y1 {
                let tileOriginY = Double(y) * tileSpan
                for x in range.x0...range.x1 {
                    let tileOriginX = Double(x) * tileSpan
                    let tileRect = MKMapRect(
                        x: tileOriginX - margin,
                        y: tileOriginY - margin,
                        width: tileSpan + margin * 2,
                        height: tileSpan + margin * 2
                    )
                    if tileIntersectsQuad(tileRect: tileRect, quad: quad) {
                        jobs.append(TileJob(zoom: zoom, x: x, y: y, tileSpan: tileSpan))
                    }
                }
            }
        }

        guard !jobs.isEmpty else {
            throw UserMapTileBakerError.emptyOutput
        }

        let totalCandidates = jobs.count
        let directory = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let tempURL = directory.appendingPathComponent(".\(outputURL.lastPathComponent).tmp-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(
            tempURL.path,
            &db,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE,
            nil
        ) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw UserMapTileBakerError.sqliteFailure("Could not create temporary SQLite file.")
        }

        var closed = false
        defer {
            if !closed { sqlite3_close(db) }
        }

        try execSQL(db, """
            CREATE TABLE tiles (
                z INTEGER NOT NULL,
                x INTEGER NOT NULL,
                y INTEGER NOT NULL,
                data BLOB NOT NULL,
                PRIMARY KEY (z, x, y)
            ) WITHOUT ROWID;
            PRAGMA user_version = 1;
            PRAGMA synchronous = OFF;
            PRAGMA journal_mode = MEMORY;
            BEGIN TRANSACTION;
            """)

        var insertStmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "INSERT INTO tiles (z, x, y, data) VALUES (?, ?, ?, ?)",
            -1,
            &insertStmt,
            nil
        ) == SQLITE_OK, let insertStmt else {
            throw UserMapTileBakerError.sqliteFailure("Could not prepare INSERT statement.")
        }
        defer { sqlite3_finalize(insertStmt) }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var processed = 0
        var writtenCount = 0

        for batchStart in stride(from: 0, to: totalCandidates, by: parallelBatchSize) {
            let batchEnd = min(batchStart + parallelBatchSize, totalCandidates)
            let batchCount = batchEnd - batchStart
            let batchJobs = Array(jobs[batchStart..<batchEnd])
            let batchResults = ConcurrentTileResults(count: batchCount)

            DispatchQueue.concurrentPerform(iterations: batchCount) { localIndex in
                let job = batchJobs[localIndex]
                let data = renderTile(
                    job: job,
                    cgImage: cgImage,
                    imageSize: imageSize,
                    transform: transform,
                    colorSpace: colorSpace
                )
                batchResults.set(data, at: localIndex)
            }

            for localIndex in 0..<batchCount {
                guard let data = batchResults[localIndex] else { continue }
                let job = batchJobs[localIndex]
                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)
                sqlite3_bind_int(insertStmt, 1, Int32(job.zoom))
                sqlite3_bind_int(insertStmt, 2, Int32(job.x))
                sqlite3_bind_int(insertStmt, 3, Int32(job.y))
                _ = data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(insertStmt, 4, bytes.baseAddress, Int32(data.count), transient)
                }
                guard sqlite3_step(insertStmt) == SQLITE_DONE else {
                    throw UserMapTileBakerError.sqliteFailure("Failed inserting tile (\(job.zoom),\(job.x),\(job.y)).")
                }
                writtenCount += 1
            }

            processed += batchCount
            onProgress?(Double(processed) / Double(totalCandidates))
        }

        try execSQL(db, "COMMIT;")
        guard writtenCount > 0 else {
            throw UserMapTileBakerError.emptyOutput
        }

        sqlite3_close(db)
        closed = true

        if FileManager.default.fileExists(atPath: outputURL.path) {
            _ = try FileManager.default.replaceItemAt(outputURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: outputURL)
        }

        var excludedURL = outputURL
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? excludedURL.setResourceValues(resourceValues)

        return BakedTileArchiveResult(
            minZoom: zoomRange.lowerBound,
            maxZoom: zoomRange.upperBound,
            tileCount: writtenCount
        )
    }

    private static func renderTile(
        job: TileJob,
        cgImage: CGImage,
        imageSize: CGSize,
        transform: MapAffineTransform,
        colorSpace: CGColorSpace
    ) -> Data? {
        let bytesPerRow = tileSize * 4
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let tileOriginX = Double(job.x) * job.tileSpan
        let tileOriginY = Double(job.y) * job.tileSpan
        let scale = Double(tileSize) / job.tileSpan

        return autoreleasepool {
            var buffer = [UInt8](repeating: 0, count: tileSize * bytesPerRow)
            return buffer.withUnsafeMutableBytes { rawBuffer in
                guard let baseAddress = rawBuffer.baseAddress,
                      let context = CGContext(
                          data: baseAddress,
                          width: tileSize,
                          height: tileSize,
                          bitsPerComponent: 8,
                          bytesPerRow: bytesPerRow,
                          space: colorSpace,
                          bitmapInfo: bitmapInfo
                      ) else {
                    return nil
                }

                context.interpolationQuality = .high
                // Flip raw bottom-up bitmap context into top-down XYZ tile coordinates.
                context.translateBy(x: 0, y: CGFloat(tileSize))
                context.scaleBy(x: 1, y: -1)

                let tileTransform = transform.cgTransform(
                    originX: tileOriginX,
                    originY: tileOriginY,
                    scale: scale
                )
                context.concatenate(tileTransform)

                // Counter-flip CGImage drawing inside image space.
                context.translateBy(x: 0, y: imageSize.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(cgImage, in: CGRect(origin: .zero, size: imageSize))

                let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)
                var anyNonZeroAlpha = false
                var allOpaqueAlpha = true
                let pixelCount = tileSize * tileSize
                for idx in 0..<pixelCount {
                    let alpha = ptr[idx * 4 + 3]
                    if alpha != 0 { anyNonZeroAlpha = true }
                    if alpha != 255 { allOpaqueAlpha = false }
                    if anyNonZeroAlpha && !allOpaqueAlpha { break }
                }

                guard anyNonZeroAlpha, let tileCGImage = context.makeImage() else {
                    return nil
                }

                return encodeTile(tileCGImage, opaque: allOpaqueAlpha)
            }
        }
    }

    private static func execSQL(_ db: OpaquePointer, _ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorPointer) != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? "SQLite error"
            if let errorPointer { sqlite3_free(errorPointer) }
            throw UserMapTileBakerError.sqliteFailure(message)
        }
    }

    private static func encodeTile(_ image: CGImage, opaque: Bool) -> Data? {
        let output = NSMutableData()
        let typeIdentifier = (opaque ? UTType.jpeg : UTType.png).identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(output, typeIdentifier, 1, nil) else {
            return nil
        }
        if opaque {
            let properties: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.85
            ]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        } else {
            CGImageDestinationAddImage(destination, image, nil)
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

final class UserMapStorage {
    static let shared = UserMapStorage()

    private let rootDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(rootDirectory: URL? = nil) {
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            let fileManager = FileManager.default
            let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            let newRoot = base
                .appendingPathComponent("cc.monism.mapfolio", isDirectory: true)
                .appendingPathComponent("UserMaps", isDirectory: true)
            let legacyRoot = base
                .appendingPathComponent("cc.monism.antiquemaps", isDirectory: true)
                .appendingPathComponent("UserMaps", isDirectory: true)

            if !fileManager.fileExists(atPath: newRoot.path),
               fileManager.fileExists(atPath: legacyRoot.path) {
                try? fileManager.createDirectory(
                    at: newRoot.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? fileManager.moveItem(at: legacyRoot, to: newRoot)
            }

            self.rootDirectory = newRoot
        }
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    func mapDirectory(for id: String) -> URL {
        rootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    func metadataURL(for id: String) -> URL {
        mapDirectory(for: id).appendingPathComponent("metadata.json")
    }

    func sourceImageURL(for id: String) -> URL {
        mapDirectory(for: id).appendingPathComponent("source.jpg")
    }

    func previewImageURL(for id: String) -> URL {
        mapDirectory(for: id).appendingPathComponent("preview.jpg")
    }

    func tilesURL(for id: String, revision: Int) -> URL {
        mapDirectory(for: id).appendingPathComponent("tiles-r\(revision).sqlite")
    }

    func loadAllRecords() -> [UserMapRecord] {
        guard FileManager.default.fileExists(atPath: rootDirectory.path),
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: rootDirectory,
                  includingPropertiesForKeys: [.isDirectoryKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var records: [UserMapRecord] = []
        for entry in entries {
            let metaURL = entry.appendingPathComponent("metadata.json")
            guard let data = try? Data(contentsOf: metaURL),
                  let record = try? decoder.decode(UserMapRecord.self, from: data) else {
                continue
            }
            let tiles = tilesURL(for: record.id, revision: record.revision)
            guard FileManager.default.fileExists(atPath: tiles.path) else { continue }
            records.append(record)
        }
        return records.sorted { $0.createdAt > $1.createdAt }
    }

    func loadRecord(id: String) -> UserMapRecord? {
        let metaURL = metadataURL(for: id)
        guard let data = try? Data(contentsOf: metaURL),
              let record = try? decoder.decode(UserMapRecord.self, from: data) else {
            return nil
        }
        return record
    }

    func loadSourceImage(id: String) -> UIImage? {
        let url = sourceImageURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return ImportedMapImageUtilities.normalizedUprightImage(from: data)
    }

    func makeArchive(from record: UserMapRecord) -> HistoricalMapArchive {
        let tiles = tilesURL(for: record.id, revision: record.revision)
        let preview = previewImageURL(for: record.id)
        let trimmedYear = record.yearNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let yearNumber = trimmedYear.isEmpty ? "USER" : trimmedYear
        let region = record.regionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return HistoricalMapArchive(
            id: record.id,
            title: record.title,
            yearLabel: yearNumber,
            yearNumber: yearNumber,
            displayTitle: trimmedYear.isEmpty ? record.title : "\(yearNumber) \(record.title)",
            layerTitle: record.title,
            regionLabel: region,
            sourceShort: "Imported from Photos",
            sourceCompact: "Imported from Photos",
            sourceAttribution: "Photos Library",
            resourceName: "",
            resourceExtension: "sqlite",
            previewZoom: record.previewZoom,
            previewDeskewDegrees: 0,
            bounds: record.bounds.mapRect,
            sourceURL: nil,
            defaultState: HistoricalMapLayerState(isEnabled: true, opacity: .translucent),
            fileURL: tiles,
            previewImageURL: FileManager.default.fileExists(atPath: preview.path) ? preview : nil,
            isUserImported: true,
            controlPointCount: record.controlPoints.count
        )
    }

    func updateMetadata(
        id: String,
        title: String,
        yearNumber: String,
        regionLabel: String
    ) throws -> UserMapRecord {
        guard var record = loadRecord(id: id) else {
            throw UserMapStorageError.recordNotFound(id)
        }
        record.title = title
        record.yearNumber = yearNumber
        record.regionLabel = regionLabel
        record.updatedAt = Date()

        let encoded = try encoder.encode(record)
        try encoded.write(to: metadataURL(for: id), options: .atomic)
        return record
    }

    func saveMap(
        existingRecord: UserMapRecord?,
        image: UIImage,
        title: String,
        yearNumber: String,
        regionLabel: String,
        roughPlacement: RoughMapPlacement,
        controlPoints: [CalibrationControlPoint],
        fitResult: CalibrationFitResult,
        calibrationProfile: ShanghaiDisplayProfile,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) throws -> UserMapRecord {
        let upright = ImportedMapImageUtilities.redrawUpright(image)
        let id = existingRecord?.id ?? "user-\(UUID().uuidString.lowercased())"
        let revision = (existingRecord?.revision ?? 0) + 1
        let now = Date()

        let dir = mapDirectory(for: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Persist normalized source image for future recalibration (kept backed up).
        let srcURL = sourceImageURL(for: id)
        if let jpegData = upright.jpegData(compressionQuality: 0.90) {
            try jpegData.write(to: srcURL, options: .atomic)
        }

        // Persist crisp upright preview for 2.5D gallery stage (derived artifact: excluded from backup).
        let previewImage = ImportedMapImageUtilities.redrawUpright(upright, maxDimension: 1200)
        let prevURL = previewImageURL(for: id)
        if let prevData = previewImage.jpegData(compressionQuality: 0.85) {
            try prevData.write(to: prevURL, options: .atomic)
            Self.excludeFromBackup(prevURL)
        }

        let targetTilesURL = tilesURL(for: id, revision: revision)
        let bakeResult = try UserMapTileBaker.bake(
            image: upright,
            transform: fitResult.transform,
            to: targetTilesURL,
            onProgress: onProgress
        )
        Self.excludeFromBackup(targetTilesURL)

        let bounds = fitResult.transform.boundingMapRect(imageSize: upright.size)
        let record = UserMapRecord(
            id: id,
            title: title,
            yearNumber: yearNumber,
            regionLabel: regionLabel,
            createdAt: existingRecord?.createdAt ?? now,
            updatedAt: now,
            imageWidth: Double(upright.size.width),
            imageHeight: Double(upright.size.height),
            roughPlacement: roughPlacement,
            controlPoints: controlPoints,
            transform: fitResult.transform,
            fitMode: fitResult.mode,
            bounds: SerializedMapRect(bounds),
            minZoom: bakeResult.minZoom,
            maxZoom: bakeResult.maxZoom,
            calibrationProfile: calibrationProfile.rawValue,
            revision: revision
        )

        let encoded = try encoder.encode(record)
        try encoded.write(to: metadataURL(for: id), options: .atomic)

        // Clean up previous revision SQLite file after new metadata is committed.
        if let prevRev = existingRecord?.revision, prevRev != revision {
            let oldTiles = tilesURL(for: id, revision: prevRev)
            try? FileManager.default.removeItem(at: oldTiles)
        }

        return record
    }

    func deleteMap(id: String) {
        let dir = mapDirectory(for: id)
        try? FileManager.default.removeItem(at: dir)
    }

    func deleteAllUserMaps() {
        try? FileManager.default.removeItem(at: rootDirectory)
    }

    private static func excludeFromBackup(_ url: URL) {
        var resourceURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? resourceURL.setResourceValues(values)
    }
}
