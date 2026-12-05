import MapKit
import SwiftUI
import UIKit

/// Animated NEXRAD radar loop over an Apple Maps base layer, centered on the
/// forecast location. Radar comes from Iowa Environmental Mesonet tiles (the
/// same source as the iPhone radar). The Digital Crown is used for paging,
/// so zoom is on the +/− buttons.
struct RadarPage: View {
    let snapshot: WidgetSnapshot

    @State private var zoom = 8
    @State private var frames: [RadarFrame] = []
    @State private var frameIndex = 0
    @State private var isLoading = false
    @State private var failed = false

    /// Tiles are 256 px; drawing them at 128 pt keeps them pixel-sharp on
    /// the Watch's 2× screen.
    static let tileSize: Double = 128
    private static let minZoom = 5
    private static let maxZoom = 9
    private static let offsets = ["m50m", "m40m", "m30m", "m20m", "m10m"]

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = snapshot.latitude, let lon = snapshot.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let coordinate {
                    Map(position: .constant(.region(TileMath.region(center: coordinate, zoom: zoom, size: geo.size))),
                        interactionModes: []) {}
                        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                        .allowsHitTesting(false)
                }

                if frames.indices.contains(frameIndex) {
                    ForEach(frames[frameIndex].tiles) { tile in
                        tileView(tile, in: geo.size)
                    }
                    .opacity(0.7)
                }

                Circle()
                    .fill(.white)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(.blue, lineWidth: 2.5))
                    .shadow(color: .black.opacity(0.5), radius: 2)

                controls
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .task(id: "\(zoom)-\(Int(geo.size.width))x\(Int(geo.size.height))") {
                await load(size: geo.size)
            }
        }
        .ignoresSafeArea()
        .containerBackground(.black, for: .tabView)
        .task {
            // Loop the frames, holding on the latest one a little longer.
            while !Task.isCancelled {
                let holding = frameIndex == frames.count - 1
                try? await Task.sleep(for: .milliseconds(holding ? 1500 : 450))
                if frames.count > 1 { frameIndex = (frameIndex + 1) % frames.count }
            }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 4) {
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(frameLabel)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        if isLoading { ProgressView().frame(width: 12, height: 12).scaleEffect(0.6) }
                    }
                    timeline
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Spacer()

                VStack(spacing: 4) {
                    zoomButton("plus", enabled: zoom < Self.maxZoom) { zoom += 1 }
                    zoomButton("minus", enabled: zoom > Self.minZoom) { zoom -= 1 }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .overlay {
            if failed && frames.isEmpty {
                Text("Radar unavailable")
                    .font(.footnote.weight(.semibold))
                    .padding(8)
                    .background(.black.opacity(0.6), in: Capsule())
            }
        }
    }

    private var timeline: some View {
        HStack(spacing: 2) {
            ForEach(0..<max(frames.count, 1), id: \.self) { i in
                Capsule()
                    .fill(i == frameIndex ? Color.white : Color.white.opacity(0.3))
                    .frame(width: 8, height: 3)
            }
        }
    }

    private func zoomButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.55), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private var frameLabel: String {
        guard frames.indices.contains(frameIndex) else { return "Radar" }
        let minutes = frames[frameIndex].minutesAgo
        guard minutes > 0 else { return "Now" }
        let time = Date().addingTimeInterval(Double(-minutes * 60))
        return time.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Tiles

    /// Places a tile so the forecast location sits at the screen's center.
    private func tileView(_ tile: TileImage, in size: CGSize) -> some View {
        let t = Self.tileSize
        let center = TileMath.point(lat: snapshot.latitude ?? 0, lon: snapshot.longitude ?? 0, zoom: tile.z)
        let x = Double(tile.x) * t - center.x + size.width / 2
        let y = Double(tile.y) * t - center.y + size.height / 2
        return Image(uiImage: tile.image)
            .resizable()
            .interpolation(.none)
            .frame(width: t, height: t)
            .position(x: x + t / 2, y: y + t / 2)
    }

    private func load(size: CGSize) async {
        guard let coordinate, size.width > 0 else { return }
        let z = zoom
        isLoading = true
        failed = false
        defer { isLoading = false }

        let coords = TileMath.covering(lat: coordinate.latitude, lon: coordinate.longitude, zoom: z, viewport: size)

        // Newest frame first so the page fills in right away.
        let latest = await TileLoader.load(layers: ["nexrad-n0q-900913"], coords: coords, z: z)
        guard !Task.isCancelled else { return }
        frames = [RadarFrame(minutesAgo: 0, tiles: latest)]
        frameIndex = 0
        failed = latest.isEmpty

        // Then the older frames for the loop, in parallel.
        let history = await withTaskGroup(of: RadarFrame.self) { group in
            for offset in Self.offsets {
                group.addTask {
                    let tiles = await TileLoader.load(layers: ["nexrad-n0q-900913-\(offset)"], coords: coords, z: z)
                    return RadarFrame(minutesAgo: Int(offset.dropFirst().dropLast()) ?? 0, tiles: tiles)
                }
            }
            var result: [RadarFrame] = []
            for await frame in group where !frame.tiles.isEmpty { result.append(frame) }
            return result
        }
        guard !Task.isCancelled else { return }
        frames = (history + frames).sorted { $0.minutesAgo > $1.minutesAgo }
        frameIndex = frames.count - 1
    }
}

struct RadarFrame {
    let minutesAgo: Int
    let tiles: [TileImage]
}

struct TileImage: Identifiable {
    let layer: String
    let x: Int
    let y: Int
    let z: Int
    let image: UIImage
    var id: String { "\(layer)/\(z)/\(x)/\(y)" }
}

enum TileMath {
    /// Web Mercator position in points (tiles drawn at `RadarPage.tileSize`).
    static func point(lat: Double, lon: Double, zoom: Int) -> CGPoint {
        let scale = RadarPage.tileSize * pow(2, Double(zoom))
        let x = (lon + 180) / 360 * scale
        let latRad = lat * .pi / 180
        let y = (1 - log(tan(latRad) + 1 / cos(latRad)) / .pi) / 2 * scale
        return CGPoint(x: x, y: y)
    }

    static func coordinate(x: Double, y: Double, zoom: Int) -> CLLocationCoordinate2D {
        let scale = RadarPage.tileSize * pow(2, Double(zoom))
        let lon = x / scale * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * y / scale))) * 180 / .pi
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// The map region that exactly matches the radar tiles drawn in `size`,
    /// so the Apple Maps base layer lines up with the radar.
    static func region(center: CLLocationCoordinate2D, zoom: Int, size: CGSize) -> MKCoordinateRegion {
        let c = point(lat: center.latitude, lon: center.longitude, zoom: zoom)
        let topLeft = coordinate(x: c.x - size.width / 2, y: c.y - size.height / 2, zoom: zoom)
        let bottomRight = coordinate(x: c.x + size.width / 2, y: c.y + size.height / 2, zoom: zoom)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: topLeft.latitude - bottomRight.latitude,
                longitudeDelta: bottomRight.longitude - topLeft.longitude
            )
        )
    }

    static func covering(lat: Double, lon: Double, zoom: Int, viewport: CGSize) -> [(x: Int, y: Int)] {
        let t = RadarPage.tileSize
        let center = point(lat: lat, lon: lon, zoom: zoom)
        let minX = Int(floor((center.x - viewport.width / 2) / t))
        let maxX = Int(floor((center.x + viewport.width / 2) / t))
        let minY = Int(floor((center.y - viewport.height / 2) / t))
        let maxY = Int(floor((center.y + viewport.height / 2) / t))
        var result: [(Int, Int)] = []
        for x in minX...maxX { for y in minY...maxY { result.append((x, y)) } }
        return result
    }
}

enum TileLoader {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 6 * 1024 * 1024, diskCapacity: 20 * 1024 * 1024)
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "OpenWx (weather.jacobseastrunk.com)"]
        return URLSession(configuration: config)
    }()

    static func load(layers: [String], coords: [(x: Int, y: Int)], z: Int) async -> [TileImage] {
        await withTaskGroup(of: TileImage?.self) { group in
            for layer in layers {
                for c in coords {
                    group.addTask {
                        // Radar frames are on the cached path; boundary layers only on /c/.
                        let path = layer.hasPrefix("nexrad") ? "cache" : "c"
                        let urlString = "https://mesonet.agron.iastate.edu/\(path)/tile.py/1.0.0/\(layer)/\(z)/\(c.x)/\(c.y).png"
                        guard let url = URL(string: urlString),
                              let (data, _) = try? await session.data(from: url),
                              let image = UIImage(data: data) else { return nil }
                        return TileImage(layer: layer, x: c.x, y: c.y, z: z, image: image)
                    }
                }
            }
            var tiles: [TileImage] = []
            for await tile in group { if let tile { tiles.append(tile) } }
            return tiles
        }
    }
}
