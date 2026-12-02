import CoreGraphics
import Foundation
import ImageIO
import MapKit
import SQLite3
import UniformTypeIdentifiers

enum ShanghaiLayer {
    static let source = URL(string: "https://purl.stanford.edu/df634mk1844")!
    static let bounds: MKMapRect = {
        let northwest = MKMapPoint(CLLocationCoordinate2D(latitude: 31.2965, longitude: 121.3882))
        let southeast = MKMapPoint(CLLocationCoordinate2D(latitude: 31.1850, longitude: 121.5514))
        return MKMapRect(x: northwest.x, y: northwest.y,
                         width: southeast.x - northwest.x, height: southeast.y - northwest.y)
    }()
}

typealias ShanghaiTileOverlay = TileArchiveOverlay

/// Renders pre-baked XYZ tiles from a local SQLite archive with optional runtime
/// overzoom and sub-tile display offset compositing (for mainland basemap alignment).
final class TileArchiveOverlay: MKTileOverlay {
    private static let defaultMaxStoredZoom = 17
    private static let defaultMinimumZoom = 10

    let offsetMapPoints: CGPoint

    private let archive: URL
    private let coverage: MKMapRect
    private let minStoredZoom: Int
    private let maxStoredZoom: Int
    private let hasOffset: Bool
    private let dbQueue = DispatchQueue(label: "cc.monism.mapfolio.tiles.db", qos: .userInitiated)
    private let renderQueue = DispatchQueue(
        label: "cc.monism.mapfolio.tiles.render",
        qos: .userInitiated,
        attributes: .concurrent
    )
    // SQLite connection and prepared statement are accessed exclusively on dbQueue.
    private var database: OpaquePointer?
    private var statement: OpaquePointer?

    init(
        archive: URL,
        bounds: MKMapRect = ShanghaiLayer.bounds,
        offsetMapPoints: CGPoint = .zero
    ) {
        self.archive = archive
        self.coverage = bounds
        self.offsetMapPoints = offsetMapPoints
        self.hasOffset = abs(offsetMapPoints.x) > 1e-3 || abs(offsetMapPoints.y) > 1e-3
        let range = Self.storedZoomRange(in: archive)
        self.minStoredZoom = range.lowerBound
        self.maxStoredZoom = range.upperBound
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = minStoredZoom
        maximumZ = min(21, maxStoredZoom + 4)
        canReplaceMapContent = false
        isGeometryFlipped = false
    }

    override var boundingMapRect: MKMapRect { coverage }
    override var coordinate: CLLocationCoordinate2D {
        MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate
    }

    override func loadTile(
        at path: MKTileOverlayPath,
        result: @escaping (Data?, (any Error)?) -> Void
    ) {
        dbQueue.async {
            guard (self.minStoredZoom...self.maximumZ).contains(path.z),
                  path.x >= 0, path.y >= 0 else {
                result(nil, nil)
                return
            }

            if !self.hasOffset {
                let extra = max(0, path.z - self.maxStoredZoom)
                guard let data = self.tile(z: path.z - extra, x: path.x >> extra, y: path.y >> extra) else {
                    result(nil, nil)
                    return
                }
                if extra == 0 {
                    result(data, nil)
                } else {
                    self.renderQueue.async {
                        result(Self.overzoom(data, x: path.x, y: path.y, steps: extra), nil)
                    }
                }
                return
            }

            let displaySpan = MKMapRect.world.width / Double(1 << path.z)
            // Snap the display offset to whole pixels at this zoom level so internal source-tile
            // joins and cross-tile boundaries stay razor-sharp with zero subpixel alpha seams.
            let snappedOffsetX = (Double(self.offsetMapPoints.x) / displaySpan * 256.0).rounded() / 256.0 * displaySpan
            let snappedOffsetY = (Double(self.offsetMapPoints.y) / displaySpan * 256.0).rounded() / 256.0 * displaySpan
            let srcMinX = Double(path.x) * displaySpan - snappedOffsetX
            let srcMinY = Double(path.y) * displaySpan - snappedOffsetY
            let srcMaxX = srcMinX + displaySpan
            let srcMaxY = srcMinY + displaySpan

            let srcZ = min(path.z, self.maxStoredZoom)
            let srcGridCount = 1 << srcZ
            let srcSpan = MKMapRect.world.width / Double(srcGridCount)

            let sx0 = max(0, Int(floor(srcMinX / srcSpan)))
            let sx1 = min(srcGridCount - 1, Int(floor((srcMaxX - 1e-6) / srcSpan)))
            let sy0 = max(0, Int(floor(srcMinY / srcSpan)))
            let sy1 = min(srcGridCount - 1, Int(floor((srcMaxY - 1e-6) / srcSpan)))
            guard sx0 <= sx1, sy0 <= sy1 else {
                result(nil, nil)
                return
            }

            var fetched: [(sx: Int, sy: Int, data: Data)] = []
            fetched.reserveCapacity((sx1 - sx0 + 1) * (sy1 - sy0 + 1))
            for sy in sy0...sy1 {
                for sx in sx0...sx1 {
                    if let blob = self.tile(z: srcZ, x: sx, y: sy) {
                        fetched.append((sx: sx, sy: sy, data: blob))
                    }
                }
            }

            guard !fetched.isEmpty else {
                result(nil, nil)
                return
            }

            let tilesToComposite = fetched
            self.renderQueue.async {
                let png = Self.compositeOffsetTile(
                    tiles: tilesToComposite,
                    srcSpan: srcSpan,
                    srcMinX: srcMinX,
                    srcMinY: srcMinY,
                    displaySpan: displaySpan
                )
                result(png, nil)
            }
        }
    }

    private static func storedZoomRange(in archive: URL) -> ClosedRange<Int> {
        var db: OpaquePointer?
        guard sqlite3_open_v2(archive.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return defaultMinimumZoom...defaultMaxStoredZoom
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT MIN(z), MAX(z) FROM tiles", -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            return defaultMinimumZoom...defaultMaxStoredZoom
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW,
              sqlite3_column_type(stmt, 0) != SQLITE_NULL,
              sqlite3_column_type(stmt, 1) != SQLITE_NULL else {
            return defaultMinimumZoom...defaultMaxStoredZoom
        }
        let minZ = max(0, Int(sqlite3_column_int(stmt, 0)))
        let maxZ = max(minZ, Int(sqlite3_column_int(stmt, 1)))
        return minZ...maxZ
    }

    deinit {
        // Pending dbQueue work holds self until its last SQLite operation has completed.
        if let statement { sqlite3_finalize(statement) }
        if let database { sqlite3_close(database) }
    }

    private func tile(z: Int, x: Int, y: Int) -> Data? {
        if statement == nil {
            var db: OpaquePointer?
            guard sqlite3_open_v2(archive.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                if let db { sqlite3_close(db) }
                return nil
            }
            var query: OpaquePointer?
            guard sqlite3_prepare_v2(
                db,
                "SELECT data FROM tiles WHERE z=? AND x=? AND y=?",
                -1,
                &query,
                nil
            ) == SQLITE_OK else {
                sqlite3_close(db)
                return nil
            }
            database = db
            statement = query
        }
        guard let statement else { return nil }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }
        sqlite3_bind_int(statement, 1, Int32(z))
        sqlite3_bind_int(statement, 2, Int32(x))
        sqlite3_bind_int(statement, 3, Int32(y))
        guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else {
            return nil
        }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    }

    private static func overzoom(_ data: Data, x: Int, y: Int, steps: Int) -> Data? {
        guard steps > 0, steps <= 7 else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let factor = 1 << steps
        let w = image.width / factor
        let h = image.height / factor
        guard w > 0, h > 0 else { return nil }
        let rect = CGRect(x: (x % factor) * w, y: (y % factor) * h, width: w, height: h)
        guard let part = image.cropping(to: rect),
              let context = CGContext(
                  data: nil,
                  width: 256,
                  height: 256,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(part, in: CGRect(x: 0, y: 0, width: 256, height: 256))
        let buffer = NSMutableData()
        guard let output = context.makeImage(),
              let encoder = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(encoder, output, nil)
        return CGImageDestinationFinalize(encoder) ? buffer as Data : nil
    }

    private static func compositeOffsetTile(
        tiles: [(sx: Int, sy: Int, data: Data)],
        srcSpan: Double,
        srcMinX: Double,
        srcMinY: Double,
        displaySpan: Double
    ) -> Data? {
        let size = 256
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        let tileDrawSize = ((srcSpan / displaySpan) * Double(size)).rounded()

        return pixels.withUnsafeMutableBytes { rawBuffer -> Data? in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: size,
                      height: size,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return nil
            }

            context.interpolationQuality = .medium
            var drewAny = false
            for entry in tiles {
                guard let source = CGImageSourceCreateWithData(entry.data as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    continue
                }
                let left = ((Double(entry.sx) * srcSpan - srcMinX) / displaySpan * Double(size)).rounded()
                let top = ((Double(entry.sy) * srcSpan - srcMinY) / displaySpan * Double(size)).rounded()
                let bottomY = Double(size) - (top + tileDrawSize)
                context.draw(
                    cgImage,
                    in: CGRect(x: left, y: bottomY, width: tileDrawSize, height: tileDrawSize)
                )
                drewAny = true
            }

            guard drewAny else { return nil }

            let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)
            var hasContent = false
            let pixelCount = size * size
            for idx in 0..<pixelCount {
                if ptr[idx * 4 + 3] != 0 {
                    hasContent = true
                    break
                }
            }
            guard hasContent, let output = context.makeImage() else { return nil }

            let buffer = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(
                buffer,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else {
                return nil
            }
            CGImageDestinationAddImage(encoder, output, nil)
            return CGImageDestinationFinalize(encoder) ? buffer as Data : nil
        }
    }
}
