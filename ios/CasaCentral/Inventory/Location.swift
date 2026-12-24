import CoreLocation
import SwiftUI

@MainActor @Observable final class LocationRequest: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var result: CLLocation?
    var problem: String?
    var pending = false

    func request() {
        pending = true
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            locate()
        }
    }

    private func locate() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        case .denied, .restricted:
            problem = "Allow location access in Settings to save coordinates."
            pending = false
        default: break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.pending { self.locate() } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            self.result = locations.last
            self.pending = false
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.problem = error.localizedDescription
            self.pending = false
        }
    }
}

struct LocationSection: View {
    @Bindable var request: LocationRequest

    var body: some View {
        Section("Coordinates · Optional") {
            if let location = request.result {
                let pair = "\(location.coordinate.latitude),\(location.coordinate.longitude)"
                if let url = URL(string: "https://maps.apple.com/?ll=\(pair)") {
                    Link("Open in Maps", destination: url)
                }
                Text(pair).font(.caption).foregroundStyle(.secondary)
                Button("Remove Coordinates", role: .destructive) { request.result = nil }
            } else {
                Button("Use Current Location", systemImage: "location") { request.request() }
                    .disabled(request.pending)
            }
        }
        .problem($request.problem)
    }
}
