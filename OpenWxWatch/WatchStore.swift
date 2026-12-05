import CoreLocation
import Foundation
import WatchConnectivity
import WidgetKit
internal import Combine

/// Where the Watch gets its forecast location.
enum WatchLocationMode: String, CaseIterable, Identifiable {
    case phone, here
    var id: String { rawValue }
    var title: String { self == .phone ? "Same as iPhone" : "Watch Location" }
    var icon: String { self == .phone ? "iphone" : "location.fill" }
}

/// Owns the Watch app's forecast: shows the stored snapshot immediately,
/// accepts pushes from the iPhone, and refreshes from NWS on its own.
@MainActor
final class WatchStore: NSObject, ObservableObject {
    @Published private(set) var snapshot: WidgetSnapshot?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published var locationMode: WatchLocationMode {
        didSet {
            UserDefaults.standard.set(locationMode.rawValue, forKey: "locationMode")
            Task { await refresh(force: true) }
        }
    }

    private let locator = WatchLocator()

    override init() {
        snapshot = SnapshotStore.load()
        locationMode = WatchLocationMode(rawValue: UserDefaults.standard.string(forKey: "locationMode") ?? "") ?? .phone
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var isStale: Bool {
        guard let snapshot else { return true }
        return Date().timeIntervalSince(snapshot.updated) > 15 * 60
    }

    func refreshIfNeeded() async {
        if isStale { await refresh(force: false) }
    }

    func refresh(force: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let coordinate: CLLocationCoordinate2D?
        switch locationMode {
        case .here:
            coordinate = await locator.requestLocation()
                ?? snapshot.flatMap { s in s.latitude.map { CLLocationCoordinate2D(latitude: $0, longitude: s.longitude ?? 0) } }
        case .phone:
            if let lat = snapshot?.latitude, let lon = snapshot?.longitude {
                coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            } else {
                // Nothing from the iPhone yet — fall back to the Watch's own location.
                coordinate = await locator.requestLocation()
            }
        }

        guard let coordinate else {
            errorMessage = "Open OpenWx on your iPhone, or allow location access on your Watch."
            return
        }

        do {
            let fresh = try await NWSLiteClient().fetchSnapshot(
                latitude: coordinate.latitude, longitude: coordinate.longitude, previous: snapshot
            )
            apply(fresh)
            errorMessage = nil
        } catch {
            if snapshot == nil { errorMessage = "Couldn't reach the National Weather Service." }
        }
    }

    fileprivate func apply(_ new: WidgetSnapshot) {
        snapshot = new
        SnapshotStore.save(new)
        WidgetCenter.shared.reloadAllTimelines()
    }

    fileprivate func receive(_ data: Data) {
        guard locationMode == .phone, let incoming = SnapshotStore.decode(data) else { return }
        if let current = snapshot, current.updated > incoming.updated,
           current.latitude == incoming.latitude, current.longitude == incoming.longitude {
            return
        }
        apply(incoming)
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard let data = session.receivedApplicationContext["snapshot"] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext["snapshot"] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["snapshot"] as? Data else { return }
        Task { @MainActor in self.receive(data) }
    }
}

/// One-shot Core Location request wrapped in async/await.
@MainActor
final class WatchLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestLocation() async -> CLLocationCoordinate2D? {
        if continuation != nil { return nil }
        switch manager.authorizationStatus {
        case .denied, .restricted: return nil
        case .notDetermined: manager.requestWhenInUseAuthorization()
        default: break
        }
        // Core Location can stay silent (no fix, simulator without a
        // location) — give up after 15 s instead of spinning forever.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            self?.finish(nil)
        }
        return await withCheckedContinuation { cont in
            continuation = cont
            manager.requestLocation()
        }
    }

    private func finish(_ coordinate: CLLocationCoordinate2D?) {
        continuation?.resume(returning: coordinate)
        continuation = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        Task { @MainActor in self.finish(coordinate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .denied || status == .restricted { self.finish(nil) }
            else if self.continuation != nil, status != .notDetermined { manager.requestLocation() }
        }
    }
}
