import CoreLocation
internal import Combine

@MainActor
final class SimpleLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    @Published var coordinate: CLLocationCoordinate2D?
    @Published var latitude: Double?
    @Published var longitude: Double?
    @Published var statusMessage = "Press the button to get your location."

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func getLocation() {
        // Note: deliberately not calling CLLocationManager.locationServicesEnabled()
        // here — it blocks the main thread (UI-unresponsiveness warning). If
        // services are off, authorization callbacks/didFailWithError handle it.
        let status = manager.authorizationStatus
        if status == .notDetermined {
            statusMessage = "Requesting location permission..."
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways {
            requestLocation()
        } else {
            statusMessage = "Location access is unavailable. Enable permission in Settings."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            requestLocation()
        } else if status == .denied || status == .restricted {
            coordinate = nil
            latitude = nil
            longitude = nil
            statusMessage = "Location permission denied or restricted."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // The last entry is the most recent fix.
        guard let location = locations.last else { return }
        update(with: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        coordinate = nil
        latitude = nil
        longitude = nil
        statusMessage = "Unable to get location: \(error.localizedDescription)"
    }

    private func requestLocation() {
        statusMessage = "Getting your location..."
        // Show a recent cached fix immediately, but only if it's fresh —
        // the system can hand back a location that's hours old.
        if let existingLocation = manager.location,
           abs(existingLocation.timestamp.timeIntervalSinceNow) < 5 * 60 {
            update(with: existingLocation)
            return
        }

        manager.requestLocation()
    }

    private func update(with location: CLLocation) {
        coordinate = location.coordinate
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        statusMessage = "Location loaded."
    }
}
