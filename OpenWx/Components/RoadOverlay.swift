import MapKit

/// US interstates and primary highways (Census TIGER, public domain),
/// bundled as `us-primary-roads.bin` and drawn above the radar so you can
/// tell exactly which roads the rain is over — the RadarScope look.
///
/// File format (little endian): "RDS1", u32 line count, then per line
/// u8 class (1 = interstate, 2 = other primary road), u32 point count,
/// and Float32 (lat, lon) pairs.
nonisolated final class RoadNetwork: Sendable {
    struct Line: Sendable {
        let isInterstate: Bool
        let points: [MKMapPoint]
        let bounds: MKMapRect
    }

    static let shared = RoadNetwork()

    let lines: [Line]
    let bounds: MKMapRect

    private init() {
        guard let url = Bundle.main.url(forResource: "us-primary-roads", withExtension: "bin"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            lines = []
            bounds = .null
            return
        }
        let parsed = Self.parse(data)
        lines = parsed
        bounds = parsed.reduce(MKMapRect.null) { $0.union($1.bounds) }
    }

    private static func parse(_ data: Data) -> [Line] {
        data.withUnsafeBytes { raw -> [Line] in
            guard raw.count >= 8,
                  raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self) == 0x3153_4452 // "RDS1"
            else { return [] }

            let count = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)))
            var offset = 8
            var lines: [Line] = []
            lines.reserveCapacity(count)

            for _ in 0..<count {
                guard offset + 5 <= raw.count else { break }
                let cls = raw.load(fromByteOffset: offset, as: UInt8.self)
                let pointCount = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset + 1, as: UInt32.self)))
                offset += 5
                guard offset + pointCount * 8 <= raw.count else { break }

                var points: [MKMapPoint] = []
                points.reserveCapacity(pointCount)
                var minX = Double.infinity, minY = Double.infinity
                var maxX = -Double.infinity, maxY = -Double.infinity
                for i in 0..<pointCount {
                    let base = offset + i * 8
                    let lat = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: base, as: UInt32.self)))
                    let lon = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: base + 4, as: UInt32.self)))
                    let point = MKMapPoint(CLLocationCoordinate2D(latitude: Double(lat), longitude: Double(lon)))
                    points.append(point)
                    minX = min(minX, point.x); maxX = max(maxX, point.x)
                    minY = min(minY, point.y); maxY = max(maxY, point.y)
                }
                offset += pointCount * 8

                lines.append(Line(
                    isInterstate: cls == 1,
                    points: points,
                    bounds: MKMapRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                ))
            }
            return lines
        }
    }
}

final class RoadOverlay: NSObject, MKOverlay {
    nonisolated var coordinate: CLLocationCoordinate2D {
        MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate
    }

    nonisolated var boundingMapRect: MKMapRect {
        let bounds = RoadNetwork.shared.bounds
        return bounds.isNull ? .world : bounds
    }
}

/// Draws roads per map tile on MapKit's background render queues. Only
/// lines whose bounds touch the tile are stroked, with a dark casing under
/// a light line so roads read over both bright storms and the dark map.
nonisolated final class RoadOverlayRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let zoom = log2(Double(zoomScale) * MKMapSize.world.width / 256.0)
        // Zoomed out to most of the country: interstates only.
        let includeHighways = zoom >= 5.5

        // Widths are in screen points; divide by zoomScale for map units.
        let interstateWidth = (zoom >= 8 ? 1.9 : zoom >= 6 ? 1.5 : 1.1) / Double(zoomScale)
        let highwayWidth = (zoom >= 8 ? 1.2 : 0.9) / Double(zoomScale)
        let casing = 1.4 / Double(zoomScale)

        // Pad so strokes that cross a tile edge aren't clipped mid-width.
        let pad = (interstateWidth + casing) * 2
        let queryRect = mapRect.insetBy(dx: -pad, dy: -pad)

        // Skip vertices closer than about half a screen point to the last
        // one drawn: zoomed out, that drops most of the work with no visible
        // change.
        let minStep = 0.5 / Double(zoomScale)
        let minStep2 = minStep * minStep

        let interstates = CGMutablePath()
        let highways = CGMutablePath()
        for line in RoadNetwork.shared.lines where line.bounds.intersects(queryRect) {
            guard line.isInterstate || includeHighways else { continue }
            let path = line.isInterstate ? interstates : highways
            var last = line.points[0]
            path.move(to: point(for: last))
            let lastIndex = line.points.count - 1
            for index in 1...lastIndex {
                let mapPoint = line.points[index]
                let dx = mapPoint.x - last.x, dy = mapPoint.y - last.y
                guard index == lastIndex || dx * dx + dy * dy >= minStep2 else { continue }
                path.addLine(to: point(for: mapPoint))
                last = mapPoint
            }
        }

        context.setLineJoin(.round)
        context.setLineCap(.round)

        // Casing pass.
        context.setStrokeColor(UIColor(white: 0.0, alpha: 0.45).cgColor)
        context.setLineWidth(highwayWidth + casing)
        context.addPath(highways)
        context.strokePath()
        context.setLineWidth(interstateWidth + casing)
        context.addPath(interstates)
        context.strokePath()

        // Road pass.
        context.setStrokeColor(UIColor(white: 0.92, alpha: 0.6).cgColor)
        context.setLineWidth(highwayWidth)
        context.addPath(highways)
        context.strokePath()
        context.setStrokeColor(UIColor(white: 1.0, alpha: 0.85).cgColor)
        context.setLineWidth(interstateWidth)
        context.addPath(interstates)
        context.strokePath()
    }
}
