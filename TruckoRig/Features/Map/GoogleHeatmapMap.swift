import CoreLocation
import GoogleMaps
import SwiftUI
import UIKit

/// Starts the Maps SDK once. An empty or rejected key never constructs a `GMSMapView`.
enum GoogleMapsSession {
    private static var ready = false

    static func prepare(apiKey: String) -> Bool {
        if ready { return true }
        guard MapsAPIKey.isConfigured(apiKey) else { return false }
        guard GMSServices.provideAPIKey(apiKey) else { return false }
        ready = true
        return true
    }
}

enum MapsRuntimeKey {
    /// `GMSApiKey` is filled from the `GOOGLE_MAPS_API_KEY` build setting.
    static var current: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String
        return MapsAPIKey.sanitized(raw)
    }
}

/// Rate map: state polygons, camera fitted to the 48 contiguous states, no rotation.
struct GoogleHeatmapMap: UIViewRepresentable {
    var polygons: [PaintedStatePolygon]
    var isDark: Bool
    var onSelect: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    func makeUIView(context: Context) -> HeatmapMapContainer {
        let container = HeatmapMapContainer(isDark: isDark)
        context.coordinator.mapView = container.mapView
        container.mapView.delegate = context.coordinator
        return container
    }

    func updateUIView(_ container: HeatmapMapContainer, context: Context) {
        context.coordinator.onSelect = onSelect
        container.applyDarkStyle(isDark)
        context.coordinator.apply(polygons, on: container.mapView)
    }

    static func dismantleUIView(_ container: HeatmapMapContainer, coordinator: Coordinator) {
        container.mapView.clear()
        container.mapView.delegate = nil
        coordinator.mapView = nil
        coordinator.dropOverlays()
    }

    final class Coordinator: NSObject, GMSMapViewDelegate {
        var onSelect: (String) -> Void
        weak var mapView: GMSMapView?
        /// One overlay per painted polygon, in the order SwiftUI handed them over.
        private var overlays: [GMSPolygon] = []
        private var styles: [String] = []
        /// State codes in order. Same shapes means only colors can have changed.
        private var shapeKey = ""

        init(onSelect: @escaping (String) -> Void) {
            self.onSelect = onSelect
        }

        func dropOverlays() {
            overlays.removeAll()
            styles.removeAll()
            shapeKey = ""
        }

        func apply(_ polygons: [PaintedStatePolygon], on mapView: GMSMapView) {
            let nextShapes = polygons.map(\.stateCode).joined(separator: "|")
            let nextStyles = polygons.map(Self.style)
            if nextShapes == shapeKey, overlays.count == polygons.count {
                // Same states: restyle only the polygons whose fill, stroke or order changed.
                for index in polygons.indices where nextStyles[index] != styles[index] {
                    paint(overlays[index], with: polygons[index])
                }
                styles = nextStyles
                return
            }
            shapeKey = nextShapes
            styles = nextStyles
            mapView.clear()
            overlays = polygons.map { polygon in
                let overlay = GMSPolygon()
                overlay.path = path(polygon.outer)
                if !polygon.holes.isEmpty {
                    overlay.holes = polygon.holes.map(path)
                }
                paint(overlay, with: polygon)
                overlay.isTappable = true
                overlay.userData = polygon.stateCode
                overlay.map = mapView
                return overlay
            }
        }

        private static func style(_ polygon: PaintedStatePolygon) -> String {
            "\(polygon.fillHex):\(polygon.strokeHex):\(polygon.strokeWidth):\(polygon.zIndex)"
        }

        private func paint(_ overlay: GMSPolygon, with polygon: PaintedStatePolygon) {
            overlay.fillColor = Self.color(polygon.fillHex)
            overlay.strokeColor = Self.color(polygon.strokeHex)
            overlay.strokeWidth = polygon.strokeWidth
            overlay.zIndex = Int32(polygon.zIndex)
        }

        func mapView(_ mapView: GMSMapView, didTap overlay: GMSOverlay) {
            guard let code = overlay.userData as? String else { return }
            onSelect(code)
        }

        func mapView(_ mapView: GMSMapView, willMove gesture: Bool) {
            guard gesture else { return }
            scrollView(around: mapView)?.isScrollEnabled = false
        }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            scrollView(around: mapView)?.isScrollEnabled = true
        }

        private func path(_ coordinates: [MapCoordinate]) -> GMSPath {
            let path = GMSMutablePath()
            for coordinate in coordinates {
                path.addLatitude(coordinate.latitude, longitude: coordinate.longitude)
            }
            return path
        }

        private func scrollView(around view: UIView) -> UIScrollView? {
            var current = view.superview
            while let view = current {
                if let scroll = view as? UIScrollView { return scroll }
                current = view.superview
            }
            return nil
        }

        private static func color(_ hex: String) -> UIColor {
            var value: UInt64 = 0
            Scanner(string: hex).scanHexInt64(&value)
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        }
    }
}

/// Map plus the zoom buttons Android gets from `isZoomControlsEnabled`.
final class HeatmapMapContainer: UIView {
    let mapView: GMSMapView
    private var isDark: Bool
    /// Size the CONUS camera was last fitted to; refit when the card changes size.
    private var fittedSize: CGSize = .zero

    init(isDark: Bool) {
        let options = GMSMapViewOptions()
        options.camera = GMSCameraPosition(
            latitude: MapCamera.latitude,
            longitude: MapCamera.longitude,
            zoom: 3
        )
        let mapView = GMSMapView(options: options)
        self.mapView = mapView
        self.isDark = isDark
        super.init(frame: .zero)
        mapView.settings.zoomGestures = true
        mapView.settings.scrollGestures = true
        mapView.settings.rotateGestures = false
        mapView.settings.tiltGestures = false
        mapView.settings.compassButton = true
        mapView.settings.myLocationButton = false
        mapView.isMyLocationEnabled = false
        applyStyle(isDark)
        mapView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mapView)

        let zoomIn = zoomButton(title: "+", label: String(localized: "map.zoom.in"), delta: 1)
        let zoomOut = zoomButton(title: "−", label: String(localized: "map.zoom.out"), delta: -1)
        let stack = UIStackView(arrangedSubviews: [zoomIn, zoomOut])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            mapView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mapView.topAnchor.constraint(equalTo: topAnchor),
            mapView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != fittedSize else { return }
        fittedSize = bounds.size
        fitContiguousStates()
    }

    /// WA/CA to ME/FL fully visible: SW (24.4, −125.0) to NE (49.5, −66.5), 12pt padding.
    private func fitContiguousStates() {
        let southWest = CLLocationCoordinate2D(
            latitude: RateMapEngine.conusSouthWest.latitude,
            longitude: RateMapEngine.conusSouthWest.longitude
        )
        let northEast = CLLocationCoordinate2D(
            latitude: RateMapEngine.conusNorthEast.latitude,
            longitude: RateMapEngine.conusNorthEast.longitude
        )
        let bounds = GMSCoordinateBounds(coordinate: southWest, coordinate: northEast)
        mapView.moveCamera(GMSCameraUpdate.fit(bounds, withPadding: CGFloat(RateMapEngine.cameraPaddingPoints)))
    }

    func applyDarkStyle(_ isDark: Bool) {
        guard isDark != self.isDark else { return }
        self.isDark = isDark
        applyStyle(isDark)
    }

    private func applyStyle(_ isDark: Bool) {
        let json = isDark ? Self.darkMapStyle : Self.mapStyle
        if let style = try? GMSMapStyle(jsonString: json) {
            mapView.mapStyle = style
        }
    }

    private func zoomButton(title: String, label: String, delta: Float) -> UIButton {
        let button = MapZoomButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 22, weight: .medium)
        button.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.92)
        button.layer.cornerRadius = 8
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 36).isActive = true
        button.heightAnchor.constraint(equalToConstant: 36).isActive = true
        button.addAction(UIAction { [weak self] _ in
            guard let map = self?.mapView else { return }
            map.animate(toZoom: map.camera.zoom + delta)
        }, for: .touchUpInside)
        return button
    }

    /// Same style Android applies: no POI labels, no transit, flat water and land.
    private static let mapStyle = """
    [
      {"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]},
      {"featureType":"transit","stylers":[{"visibility":"off"}]},
      {"featureType":"water","elementType":"geometry.fill","stylers":[{"color":"#d3d3d3"}]},
      {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"color":"#f5f5f5"}]}
    ]
    """

    /// Midnight cabin: land `#1f2a37`, water `#0f172a`, matching the Android dark map.
    private static let darkMapStyle = """
    [
      {"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]},
      {"featureType":"transit","stylers":[{"visibility":"off"}]},
      {"featureType":"water","elementType":"geometry.fill","stylers":[{"color":"#0f172a"}]},
      {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"color":"#1f2a37"}]},
      {"elementType":"labels.text.fill","stylers":[{"color":"#cbd5e1"}]},
      {"elementType":"labels.text.stroke","stylers":[{"color":"#0f172a"}]}
    ]
    """
}

/// The drawn control stays 36pt. Touches outside that square still count out to 44pt.
private final class MapZoomButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let horizontal = max(44 - bounds.width, 0)
        let vertical = max(44 - bounds.height, 0)
        return bounds.insetBy(dx: -horizontal / 2, dy: -vertical / 2).contains(point)
    }
}
