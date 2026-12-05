import SwiftUI

/// Vertical pages, turned with the Digital Crown:
/// Now → Hourly → 7-Day → Details → Radar.
struct WatchRootView: View {
    @EnvironmentObject private var store: WatchStore
    #if DEBUG
    // Debug aid: launch with `-startPage 4` to open straight to a page.
    @State private var page = UserDefaults.standard.integer(forKey: "startPage")
    #else
    @State private var page = 0
    #endif
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot = store.snapshot {
                    TabView(selection: $page) {
                        NowPage(snapshot: snapshot).tag(0)
                        HourlyPage(snapshot: snapshot).tag(1)
                        DailyPage(snapshot: snapshot).tag(2)
                        DetailsPage(snapshot: snapshot).tag(3)
                        RadarPage(snapshot: snapshot).tag(4)
                    }
                    .tabViewStyle(.verticalPage)
                } else {
                    EmptyStateView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: store.locationMode.icon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        Button {
                            Task { await store.refresh(force: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                WatchSettingsView()
            }
        }
    }
}

private struct EmptyStateView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        ScrollView {
        VStack(spacing: 8) {
            Image(systemName: "cloud.sun.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 40))
            if store.isLoading {
                ProgressView("Loading forecast…")
            } else {
                Text(store.errorMessage ?? "Fetching your forecast…")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") {
                    Task { await store.refresh(force: true) }
                }
            }
        }
        .padding()
        }
        .containerBackground(
            LinearGradient(colors: WeatherTheme.gradient(for: .partlyCloudy), startPoint: .top, endPoint: .bottom),
            for: .navigation
        )
    }
}

struct WatchSettingsView: View {
    @EnvironmentObject private var store: WatchStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showQuips") private var showQuips = true

    var body: some View {
        List {
            Section("Location") {
                ForEach(WatchLocationMode.allCases) { mode in
                    Button {
                        store.locationMode = mode
                        dismiss()
                    } label: {
                        HStack {
                            Label(mode.title, systemImage: mode.icon)
                            Spacer()
                            if store.locationMode == mode {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            Section {
                Toggle("Personality", isOn: $showQuips)
            } footer: {
                Text("Show a one-line take on the weather under the temperature.")
            }
            if let updated = store.snapshot?.updated {
                Section {
                    LabeledContent("Updated", value: updated.formatted(date: .omitted, time: .shortened))
                    LabeledContent("Source", value: "NWS")
                }
            }
        }
        .navigationTitle("Settings")
    }
}

/// Condition-colored full-screen background used by every page.
struct SkyBackground: ViewModifier {
    let snapshot: WidgetSnapshot

    func body(content: Content) -> some View {
        content.containerBackground(
            LinearGradient(
                colors: WeatherTheme.gradient(for: snapshot.condition).map { $0.opacity(0.9) },
                startPoint: .top, endPoint: .bottom
            ),
            for: .tabView
        )
    }
}

extension View {
    func skyBackground(_ snapshot: WidgetSnapshot) -> some View { modifier(SkyBackground(snapshot: snapshot)) }
}
