import AppIntents
import Foundation
import WidgetKit

/// Timeline helper used by every widget: read the stored snapshot, and if
/// it's older than `maxAge` (and we know where to look), fetch a fresh one
/// straight from NWS so widgets stay current even when the app isn't opened.
nonisolated enum SnapshotLoader {
    static let maxAge: TimeInterval = 20 * 60
    static let refreshInterval: TimeInterval = 30 * 60

    static func current() async -> WidgetSnapshot? {
        let stored = SnapshotStore.load()
        if let stored, Date().timeIntervalSince(stored.updated) < maxAge {
            return stored
        }
        guard let stored, let lat = stored.latitude, let lon = stored.longitude else { return stored }
        do {
            let fresh = try await NWSLiteClient().fetchSnapshot(latitude: lat, longitude: lon, previous: stored)
            SnapshotStore.save(fresh)
            return fresh
        } catch {
            return stored
        }
    }

    static var nextRefresh: Date { Date().addingTimeInterval(refreshInterval) }
}

/// The single entry type shared by all OpenWx widgets.
struct WeatherEntry<Configuration: Sendable>: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let configuration: Configuration
    var isPlaceholder = false

    /// Snapshot to draw — the sample data when nothing has been saved yet.
    var data: WidgetSnapshot { snapshot ?? .placeholder }
    var isEmpty: Bool { snapshot == nil && !isPlaceholder }
}

/// Intents list the preset configurations watchOS offers (the Watch has no
/// widget-editing UI, so it shows these instead).
protocol RecommendableIntent: WidgetConfigurationIntent {
    static var recommended: [(intent: Self, description: String)] { get }
}

extension RecommendableIntent {
    static var recommended: [(intent: Self, description: String)] { [(Self(), "OpenWx")] }
}

/// Generic provider: every widget differs only in its configuration intent.
struct WeatherProvider<Intent: RecommendableIntent>: AppIntentTimelineProvider {
    typealias Entry = WeatherEntry<Intent>

    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), snapshot: .placeholder, configuration: Intent(), isPlaceholder: true)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> Entry {
        if context.isPreview {
            return Entry(date: Date(), snapshot: SnapshotStore.load() ?? .placeholder, configuration: configuration, isPlaceholder: true)
        }
        return Entry(date: Date(), snapshot: await SnapshotLoader.current(), configuration: configuration)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<Entry> {
        let entry = Entry(date: Date(), snapshot: await SnapshotLoader.current(), configuration: configuration)
        return Timeline(entries: [entry], policy: .after(SnapshotLoader.nextRefresh))
    }

    func recommendations() -> [AppIntentRecommendation<Intent>] {
        Intent.recommended.map { AppIntentRecommendation(intent: $0.intent, description: $0.description) }
    }
}
