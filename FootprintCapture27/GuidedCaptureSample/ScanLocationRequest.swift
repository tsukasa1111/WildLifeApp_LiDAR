import CoreLocation

/// A new delegate for each scan keeps late fixes from a cancelled scan out of the next one.
@MainActor
final class ScanLocationRequest: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let startedAt = Date()
    private var requested = false
    private var onFix: ((CLLocation) -> Void)?

    func start(onFix: @escaping (CLLocation) -> Void) {
        self.onFix = onFix
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            requestIfAuthorized()
        }
    }

    func cancel() {
        onFix = nil
        manager.delegate = nil
        manager.stopUpdatingLocation()
    }

    private func requestIfAuthorized() {
        guard onFix != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requested else { return }
            requested = true
            manager.requestLocation()
        case .notDetermined:
            break
        default:
            cancel()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.requestIfAuthorized() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, let onFix = self.onFix else { return }
            self.cancel()
            if let fix = locations.last(where: {
                $0.timestamp >= self.startedAt && $0.horizontalAccuracy >= 0 && CLLocationCoordinate2DIsValid($0.coordinate)
            }) {
                onFix(fix)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.cancel() }
    }
}
