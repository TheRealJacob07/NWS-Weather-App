import SwiftUI
import WatchKit
import WidgetKit

@main
struct OpenWxWatchApp: App {
    @StateObject private var store = WatchStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .task { await store.refreshIfNeeded() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await store.refreshIfNeeded() }
                    } else if phase == .background {
                        scheduleBackgroundRefresh()
                    }
                }
        }
        .backgroundTask(.appRefresh("forecast")) {
            if let s = SnapshotStore.load(), let lat = s.latitude, let lon = s.longitude,
               let fresh = try? await NWSLiteClient().fetchSnapshot(latitude: lat, longitude: lon, previous: s) {
                SnapshotStore.save(fresh)
                WidgetCenter.shared.reloadAllTimelines()
            }
            await scheduleBackgroundRefresh()
        }
    }
}

/// Ask watchOS to wake the app in ~30 minutes to keep complications fresh.
@MainActor
func scheduleBackgroundRefresh() {
    WKApplication.shared().scheduleBackgroundRefresh(
        withPreferredDate: Date().addingTimeInterval(30 * 60),
        userInfo: "forecast" as NSString
    ) { _ in }
}
