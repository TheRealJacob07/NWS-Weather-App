import Foundation
import MapKit
internal import Combine

/// How far back the radar time-lapse loop reaches. IEM publishes archived
/// national composite tiles at 5-minute steps for the past 50 minutes
/// (services "nexrad-n0q-900913-m05m" … "-m50m"); the bare service is the
/// live frame. Verified: each step serves a distinct image.
enum RadarLoopDuration: String, CaseIterable, Identifiable {
    case thirtyMinutes
    case fiftyMinutes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thirtyMinutes: return "30 min"
        case .fiftyMinutes: return "50 min"
        }
    }

    /// Minutes-ago offsets ordered oldest → newest. Last entry is 0 ("now").
    var minuteOffsets: [Int] {
        switch self {
        case .thirtyMinutes: return Array(stride(from: 30, through: 0, by: -5))
        case .fiftyMinutes: return Array(stride(from: 50, through: 0, by: -5))
        }
    }
}

/// Fully describes which radar imagery a timeline frame should draw. The
/// national mosaic is addressed by minutes-ago offset; a local frame is a
/// single IEM RIDGE volume scan ("0" timestamp = the live scan).
nonisolated enum RadarFrameSource: Equatable, Sendable {
    case national(minutesAgo: Int)
    /// A national composite pinned to an absolute UTC time (yyyyMMddHHmm).
    /// Its imagery never changes, so it caches on disk for days.
    case nationalScan(timestamp: String)
    case localSite(siteID: String, product: String, timestamp: String)

    /// Stable cache key. National frames and the live local scan are bucketed
    /// to the current 5-minute window (their imagery slides forward in time);
    /// archived local scans carry an absolute timestamp, so they never expire.
    var cacheToken: String {
        switch self {
        case .national(let minutesAgo):
            return "nat/\(RadarTileCache.epoch)/\(minutesAgo)"
        case .nationalScan(let timestamp):
            return "natscan/\(timestamp)"
        case .localSite(let siteID, let product, let timestamp):
            return timestamp == "0"
                ? "loc/\(siteID)/\(product)/0/\(RadarTileCache.epoch)"
                : "loc/\(siteID)/\(product)/\(timestamp)"
        }
    }
}

/// Builds IEM tile URLs for a given loop offset. Offset 0 = live frame.
nonisolated enum RadarTileURL {
    static func make(minutesAgo: Int, z: Int, x: Int, y: Int) -> URL? {
        make(source: .national(minutesAgo: minutesAgo), z: z, x: x, y: y)
    }

    static func make(source: RadarFrameSource, z: Int, x: Int, y: Int) -> URL? {
        switch source {
        case .national(let minutesAgo):
            let service = minutesAgo == 0
                ? "nexrad-n0q-900913"
                : String(format: "nexrad-n0q-900913-m%02dm", minutesAgo)
            return URL(string: "https://mesonet.agron.iastate.edu/cache/tile.py/1.0.0/\(service)/\(z)/\(x)/\(y).png")
        case .nationalScan(let timestamp):
            // Absolute-time composite on the 14-day-cache endpoint: the URL
            // never changes meaning, so URLCache keeps it on disk across
            // launches and a new 5-minute window only fetches one new frame.
            return URL(string: "https://mesonet.agron.iastate.edu/c/tile.py/1.0.0/ridge::USCOMP-N0Q-\(timestamp)/\(z)/\(x)/\(y).png")
        case .localSite(let siteID, let product, let timestamp):
            // Live scan uses the short-cache endpoint; stable archived scans
            // use the 14-day-cache endpoint so the device caches them harder.
            let base = timestamp == "0"
                ? "https://mesonet.agron.iastate.edu/cache/tile.py/1.0.0"
                : "https://mesonet.agron.iastate.edu/c/tile.py/1.0.0"
            let layer = "ridge::\(siteID)-\(product)-\(timestamp)"
            return URL(string: "\(base)/\(layer)/\(z)/\(x)/\(y).png")
        }
    }
}

/// In-memory tile store shared by the timeline overlay and the cache
/// warmer, so each frame is fetched from the network once per 5-minute
/// window and every replay of the loop is instant.
nonisolated final class RadarTileCache: @unchecked Sendable {
    static let shared = RadarTileCache()

    private let cache = NSCache<NSString, NSData>()

    private init() {
        // Headroom for several loops at multiple zooms across both the
        // national mosaic and a local single-site site, so replays and
        // scope switches stay on cached tiles instead of the network.
        cache.countLimit = 2400
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    /// The IEM "-mXXm" services slide forward in time, so cached entries
    /// are bucketed to the 5-minute window they were fetched in and age
    /// out automatically when the window advances.
    static var epoch: Int {
        Int(Date().timeIntervalSince1970) / 300
    }

    // MARK: - Frame-source keyed access (national + local timeline)

    private func key(token: String, z: Int, x: Int, y: Int) -> NSString {
        "\(token)/\(z)/\(x)/\(y)" as NSString
    }

    func data(source: RadarFrameSource, z: Int, x: Int, y: Int) -> Data? {
        cache.object(forKey: key(token: source.cacheToken, z: z, x: x, y: y)) as Data?
    }

    func store(_ data: Data, source: RadarFrameSource, z: Int, x: Int, y: Int) {
        cache.setObject(
            data as NSData,
            forKey: key(token: source.cacheToken, z: z, x: x, y: y),
            cost: data.count
        )
    }

    // MARK: - Minutes-ago access (national composite tap inspector)

    func data(minutesAgo: Int, z: Int, x: Int, y: Int) -> Data? {
        data(source: .national(minutesAgo: minutesAgo), z: z, x: x, y: y)
    }

    func store(_ data: Data, minutesAgo: Int, z: Int, x: Int, y: Int) {
        store(data, source: .national(minutesAgo: minutesAgo), z: z, x: x, y: y)
    }
}

/// Drives the always-visible radar timeline. Frames are addressed by
/// minutes-ago offset; tiles stream in on demand at whatever zoom MapKit
/// requests, backed by RadarTileCache.
@MainActor
final class RadarTimelineController: ObservableObject {
    @Published private(set) var frames: [Int] = RadarLoopDuration.thirtyMinutes.minuteOffsets
    @Published var position: Int = RadarLoopDuration.thirtyMinutes.minuteOffsets.count - 1
    @Published var isPlaying = false
    @Published var loopDuration: RadarLoopDuration = .thirtyMinutes {
        didSet { rebuildFrames() }
    }
    @Published var playbackSpeed: Double = 1.0 {
        didSet { if isPlaying { scheduleTimer() } }
    }
    /// Bumped when local volume-scan timestamps resolve, so SwiftUI re-reads
    /// `currentSource` and the map swaps the single-site frame in.
    @Published private(set) var localScansVersion = 0

    /// Valid time of the newest national composite. Once known, national
    /// loop frames are addressed by absolute timestamp instead of the
    /// sliding "minutes ago" services.
    @Published private(set) var nationalValidTime: Date?

    private var animationTimer: Timer?
    private let frameInterval: TimeInterval = 0.55
    private var validTimeTask: Task<Void, Never>?
    private var validTimeCheckedAt: Date = .distantPast

    // MARK: - Scope / local-site state
    //
    // The scrubber axis stays a list of minutes-ago offsets for both scopes.
    // In local scope each offset is resolved to a single-site IEM RIDGE
    // volume-scan timestamp so the loop animates the local radar instead of
    // the national mosaic.
    private var scope: RadarScope = .national
    private var localSiteID: String?
    private var localProduct: String = "N0B"
    private var localTimestamps: [Int: String] = [:]
    private var scanLoadTask: Task<Void, Never>?

    /// Point RadarView calls whenever the scope, active site, or product
    /// changes. Reloads the local volume-scan timestamps when needed.
    func configure(scope: RadarScope, siteID: String?, product: String) {
        let changed = scope != self.scope
            || siteID != localSiteID
            || product != localProduct
        self.scope = scope
        self.localSiteID = siteID
        self.localProduct = product
        guard changed else { return }
        if scope == .local, siteID != nil {
            loadLocalScans()
        } else {
            scanLoadTask?.cancel()
            localTimestamps = [:]
        }
    }

    /// The imagery source for a given scrubber offset.
    func source(forOffset offset: Int) -> RadarFrameSource {
        if scope == .local, let siteID = localSiteID {
            let timestamp = offset == 0 ? "0" : (localTimestamps[offset] ?? "0")
            return .localSite(siteID: siteID, product: localProduct, timestamp: timestamp)
        }
        if let nationalValidTime {
            let frameTime = nationalValidTime.addingTimeInterval(-Double(offset) * 60)
            return .nationalScan(timestamp: Self.scanTimestampFormatter.string(from: frameTime))
        }
        return .national(minutesAgo: offset)
    }

    /// Every loop frame's imagery, oldest → newest. The map keeps one layer
    /// per frame so playback only flips visibility between ready layers.
    var allSources: [RadarFrameSource] {
        frames.map { source(forOffset: $0) }
    }

    /// Source for the frame currently under the scrubber.
    var currentSource: RadarFrameSource { source(forOffset: minutesAgo) }

    /// Minutes-ago offset for the current scrubber position.
    var minutesAgo: Int {
        frames.indices.contains(position) ? frames[position] : 0
    }

    /// True when parked on the newest frame and paused — the map shows the
    /// live, full-quality WMS product instead of the loop frame.
    var isLive: Bool {
        position == frames.count - 1 && !isPlaying
    }

    var currentFrameLabel: String {
        let ago = minutesAgo
        if ago == 0 { return isPlaying ? "Now" : "Live" }
        return "\(ago) min ago"
    }

    // MARK: - Playback

    func play(visibleMapRect: MKMapRect, zoom: Int) {
        guard !isPlaying else { return }
        refreshNationalValidTimeIfNeeded()
        if position == frames.count - 1 { position = 0 }
        isPlaying = true
        scheduleTimer()
    }

    /// All mutators dedupe their @Published writes: the scrubber's drag
    /// gesture calls pause()/seek() on every tick, and redundant
    /// objectWillChange storms make glassEffect update multiple times per
    /// frame — which crashes the Metal renderer (MTLStoreActionMultisampleResolve
    /// assertion). Only publish when state actually changes.
    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        animationTimer?.invalidate()
        animationTimer = nil
    }

    func seek(to index: Int) {
        let clamped = max(0, min(index, frames.count - 1))
        guard clamped != position else { return }
        position = clamped
    }

    func backToLive() {
        pause()
        let live = frames.count - 1
        guard position != live else { return }
        position = live
    }

    /// Called on every map move and scrub. Frame tiles themselves are
    /// loaded by the map's per-frame layers; this just keeps the frame
    /// timestamps current.
    func prepare(visibleMapRect: MKMapRect, zoom: Int) {
        refreshNationalValidTimeIfNeeded()
    }

    /// Looks up the newest national composite time (IEM publishes it every
    /// 5 minutes). Throttled so map pans don't spam the endpoint.
    private func refreshNationalValidTimeIfNeeded() {
        guard validTimeTask == nil,
              Date().timeIntervalSince(validTimeCheckedAt) > 90 else { return }
        validTimeCheckedAt = Date()
        validTimeTask = Task { @MainActor [weak self] in
            defer { self?.validTimeTask = nil }
            guard let url = URL(string: "https://mesonet.agron.iastate.edu/data/gis/images/4326/USCOMP/n0q_0.json"),
                  let (data, response) = try? await NetworkSessions.api.data(
                      for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
                  ),
                  let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode,
                  let payload = try? JSONDecoder().decode(CompositeMetadata.self, from: data),
                  let valid = ISO8601DateFormatter().date(from: payload.meta.valid) else { return }
            guard let self, self.nationalValidTime != valid else { return }
            self.nationalValidTime = valid
        }
    }

    private func advance() {
        guard !frames.isEmpty else { return }
        position = (position + 1) % frames.count
    }

    private func rebuildFrames() {
        let wasLive = isLive
        pause()
        frames = loopDuration.minuteOffsets
        position = wasLive ? frames.count - 1 : 0
        // The loop window changed, so the local timestamp map must be rebuilt.
        if scope == .local, localSiteID != nil { loadLocalScans() }
    }

    // MARK: - Local single-site volume scans

    /// IEM's list service emits and accepts minute-resolution UTC stamps with
    /// no seconds ("2026-06-24T16:03Z"), which ISO8601DateFormatter rejects —
    /// so parse and format with an explicit UTC pattern.
    private static let scanQueryFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm'Z'"
        return formatter
    }()

    private static let scanTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMddHHmm"
        return formatter
    }()

    /// Fetches the recent volume-scan times for the active site/product and
    /// maps each loop offset to the nearest available scan, so a local loop
    /// animates real single-site frames.
    private func loadLocalScans() {
        guard let siteID = localSiteID else { return }
        let product = localProduct
        let offsets = frames.filter { $0 > 0 }
        let windowMinutes = (offsets.max() ?? 30) + 10

        scanLoadTask?.cancel()
        scanLoadTask = Task { [weak self] in
            let now = Date()
            let start = now.addingTimeInterval(-Double(windowMinutes) * 60)
            let startText = Self.scanQueryFormatter.string(from: start)
            let endText = Self.scanQueryFormatter.string(from: now)
            var components = URLComponents(string: "https://mesonet.agron.iastate.edu/json/radar.py")!
            components.queryItems = [
                URLQueryItem(name: "operation", value: "list"),
                URLQueryItem(name: "radar", value: siteID),
                URLQueryItem(name: "product", value: product),
                URLQueryItem(name: "start", value: startText),
                URLQueryItem(name: "end", value: endText)
            ]
            guard let url = components.url,
                  let (data, response) = try? await NetworkSessions.api.data(for: URLRequest(url: url)),
                  let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode,
                  let payload = try? JSONDecoder().decode(RadarScanList.self, from: data) else {
                return
            }

            let scans: [(date: Date, stamp: String)] = payload.scans.compactMap { scan in
                guard let date = Self.scanQueryFormatter.date(from: scan.ts) else { return nil }
                return (date, Self.scanTimestampFormatter.string(from: date))
            }
            guard !scans.isEmpty, !Task.isCancelled else { return }

            var mapping: [Int: String] = [:]
            for offset in offsets {
                let target = now.addingTimeInterval(-Double(offset) * 60)
                if let nearest = scans.min(by: {
                    abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
                }) {
                    mapping[offset] = nearest.stamp
                }
            }

            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.localTimestamps = mapping
                self.localScansVersion &+= 1   // nudge SwiftUI to re-read currentSource
            }
        }
    }

    private func scheduleTimer() {
        animationTimer?.invalidate()
        let interval = frameInterval / max(0.5, playbackSpeed)
        animationTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.advance() }
        }
    }

    deinit {
        animationTimer?.invalidate()
        validTimeTask?.cancel()
        scanLoadTask?.cancel()
    }
}

/// IEM `json/radar.py?operation=list` response: `{"scans": [{"ts": "...Z"}]}`.
private struct RadarScanList: Decodable {
    struct Scan: Decodable { let ts: String }
    let scans: [Scan]
}

/// IEM composite metadata: `{"meta": {"valid": "2026-12-04T22:45:00Z", ...}}`.
private struct CompositeMetadata: Decodable {
    struct Meta: Decodable { let valid: String }
    let meta: Meta
}
