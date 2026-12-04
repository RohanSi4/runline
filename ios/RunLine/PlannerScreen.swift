import MapKit
import SwiftUI

struct PlannerScreen: View {
    @Environment(PlannerModel.self) private var planner
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                ForEach(Array(planner.options.enumerated()), id: \.element.id) { index, option in
                    if option.id != planner.selected?.id {
                        MapPolyline(coordinates: option.coordinates.map(\.clCoordinate))
                            .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                }
                if let selected = planner.selected {
                    MapPolyline(coordinates: selected.coordinates.map(\.clCoordinate))
                        .stroke(Color.runlineCanvas, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: selected.coordinates.map(\.clCoordinate))
                        .stroke(Color.runlineLime, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    if let start = selected.metrics.start, selected.metrics.drivesToStart {
                        Annotation(start.label, coordinate: start.coordinate.clCoordinate) {
                            EndpointPin(symbol: "car.fill")
                        }
                    }
                }
                if let start = planner.start {
                    Annotation(planner.mode == .loop ? "Start and finish" : "Start", coordinate: start.clCoordinate) {
                        EndpointPin(symbol: planner.mode == .loop ? "arrow.triangle.2.circlepath" : "figure.run")
                    }
                }
                if planner.mode == .pointToPoint, let finish = planner.finish {
                    Annotation("Finish", coordinate: finish.clCoordinate) {
                        EndpointPin(symbol: "flag.checkered")
                    }
                }
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onTapGesture { location in
                guard let coordinate = proxy.convert(location, from: .local) else { return }
                planner.setFromMap(GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { Header() }
        .sheet(isPresented: .constant(true)) {
            PlannerSheet(detent: $detent)
                .presentationDetents([.height(150), .medium, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationBackground(.ultraThinMaterial)
                .interactiveDismissDisabled()
        }
        .onChange(of: planner.framing) { frame() }
        .task {
            if planner.start == nil { await planner.useCurrentLocation() }
            #if DEBUG
            // Screenshots and UI checks: `-autoPlan` plans as soon as there is a start.
            if ProcessInfo.processInfo.arguments.contains("-autoPlan"), planner.start != nil { planner.generate() }
            #endif
        }
    }

    private func frame() {
        let points: [GeoPoint]
        if let selected = planner.selected {
            points = selected.coordinates
        } else {
            points = [planner.start, planner.mode == .pointToPoint ? planner.finish : nil].compactMap { $0 }
        }
        guard !points.isEmpty else { return }
        withAnimation(.smooth(duration: 0.6)) {
            if points.count == 1 {
                // Center below the start so the pin sits in the half the sheet leaves open.
                var center = points[0].clCoordinate
                center.latitude -= 0.0045
                camera = .region(MKCoordinateRegion(center: center, latitudinalMeters: 2400, longitudinalMeters: 2400))
            } else {
                let rect = MKPolyline(coordinates: points.map(\.clCoordinate), count: points.count).boundingMapRect
                // The sheet covers roughly the bottom half, so frame a rect whose
                // band from 11% to 45% of the height holds the route; MapKit fits the whole rect to the screen.
                let width = max(rect.width, 300) * 1.3
                let routeHeight = max(rect.height, 300) * 1.25
                let height = max(routeHeight / 0.34, width * 2.3)
                let top = rect.minY - (routeHeight - rect.height) / 2 - height * 0.11
                camera = .rect(MKMapRect(x: rect.midX - width / 2, y: top, width: width, height: height))
            }
        }
    }
}

private struct Header: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Color.runlineLime).frame(width: 22, height: 22)
                VStack(spacing: 3) {
                    ForEach(0..<3) { _ in Capsule().fill(Color.runlineCanvas).frame(width: 11, height: 2.5) }
                }
                .rotationEffect(.degrees(-22))
            }
            Text("runline\(Text(".").foregroundStyle(Color.runlineLime))")
                .font(.system(.headline, design: .rounded).weight(.bold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.top, 4)
    }
}

struct EndpointPin: View {
    var symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.runlineCanvas)
            .frame(width: 30, height: 30)
            .background(Color.runlineLime, in: Circle())
            .overlay(Circle().stroke(Color.runlineCanvas, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }
}

extension GeoPoint {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
