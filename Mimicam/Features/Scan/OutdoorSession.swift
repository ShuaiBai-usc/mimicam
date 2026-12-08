// Shared state for an outdoor shoot: set by Scan (Check your light), read by Capture.
// Location is used once, on the device, to compute the sun; it is never stored or sent.
// Owner: P4. Task card: Docs/tasks/P4-07.md
//
// Needs NSLocationWhenInUseUsageDescription in the build settings (asked of P1).
// Without it the permission prompt never appears and the fetch times out after 8 s.

import CoreLocation
import Observation

@Observable
final class OutdoorSession {
    static let shared = OutdoorSession()

    /// True after the user chose Outdoors and checked the light.
    var isOutdoor = false
    private(set) var sun: SunPosition.Reading?
    private(set) var goldenHour: String?
    private(set) var locationUnavailable = false

    private let locator = LocationFetcher()

    @MainActor
    func measure() async {
        locationUnavailable = false
        guard let location = await locator.currentLocation() else {
            locationUnavailable = true
            sun = nil
            goldenHour = nil
            return
        }
        let now = Date()
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        sun = SunPosition.reading(date: now, latitude: latitude, longitude: longitude)
        goldenHour = SunPosition.goldenHourText(date: now, latitude: latitude, longitude: longitude)
    }

    func reset() {
        isOutdoor = false
        sun = nil
        goldenHour = nil
        locationUnavailable = false
    }

    /// The plan adapter clamps lights to the room; outdoors there are no walls.
    static let openAir = RoomScan(size: Vec3(x: 20, y: 10, z: 20), windows: [], walls: [], table: nil)
}

/// One location fix, with an 8 second timeout. Call from the main thread.
final class LocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    @MainActor
    func currentLocation() async -> CLLocation? {
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -600 {
            return recent
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            switch manager.authorizationStatus {
            case .notDetermined:
                manager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
            default:
                finish(nil)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.finish(nil) }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            break
        default:
            finish(nil)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }
}
