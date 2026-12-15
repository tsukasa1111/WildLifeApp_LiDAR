import SwiftUI
import MapKit
import CoreLocation

struct LocationMapView: UIViewRepresentable {
    let location: CLLocation

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.isUserInteractionEnabled = true
        mapView.showsUserLocation = false
        mapView.mapType = .standard

        return mapView
    }

    func updateUIView(_ uiView: MKMapView, context: Context) {
        let coordinate = location.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        // SwiftUI may refresh the detail for every progress event. Leave any
        // user panning or zooming intact while the pin hasn't moved.
        if let current = uiView.annotations.first?.coordinate,
           current.latitude == coordinate.latitude, current.longitude == coordinate.longitude {
            return
        }

        let annotation = MKPointAnnotation()
        annotation.coordinate = coordinate
        annotation.title = "スキャン地点"
        annotation.subtitle = "動物痕跡の発見場所"

        uiView.removeAnnotations(uiView.annotations)
        uiView.addAnnotation(annotation)

        let region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 200,
            longitudinalMeters: 200
        )
        guard region.span.latitudeDelta.isFinite, region.span.longitudeDelta.isFinite else { return }
        uiView.setRegion(region, animated: false)
    }
}

