import Foundation
import Testing

/// Synthetic coordinates only: tracked files must not hold real starts.
private func line(from start: GeoPoint, east meters: Double, steps: Int) -> [GeoPoint] {
    let degrees = meters / (Geo.earthRadius * cos(start.latitude * .pi / 180)) * 180 / .pi
    return (0...steps).map { GeoPoint(latitude: start.latitude, longitude: start.longitude + degrees * Double($0) / Double(steps)) }
}

private func north(_ p: GeoPoint, _ meters: Double) -> GeoPoint {
    GeoPoint(latitude: p.latitude + meters / Geo.earthRadius * 180 / .pi, longitude: p.longitude)
}

@Suite struct PolylineTests {
    @Test func googleReferenceExample() throws {
        // The worked example from Google's polyline documentation.
        let points = [GeoPoint(latitude: 38.5, longitude: -120.2), GeoPoint(latitude: 40.7, longitude: -120.95),
                      GeoPoint(latitude: 43.252, longitude: -126.453)]
        #expect(Polyline.encode(points) == "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
        let decoded = try Polyline.decode("_p~iF~ps|U_ulLnnqC_mqNvxq`@")
        #expect(decoded.count == 3)
        #expect(abs(decoded[2].longitude + 126.453) < 1e-9)
    }

    @Test func precisionSixRoundTrips() throws {
        let points = line(from: GeoPoint(latitude: 10, longitude: 20), east: 1234, steps: 50)
        let decoded = try Polyline.decode(Polyline.encode(points, precision: 6), precision: 6)
        #expect(decoded.count == points.count)
        for (a, b) in zip(points, decoded) { #expect(Geo.distance(a, b) < 0.2) }
    }

    @Test func rejectsGarbage() {
        #expect(throws: Polyline.DecodeError.self) { try Polyline.decode("_p~iF~ps|U_") }
    }
}

@Suite struct GeometryTests {
    let origin = GeoPoint(latitude: 10, longitude: 20)

    @Test func distanceAlongAndOff() throws {
        let track = RouteTrack(line(from: origin, east: 1000, steps: 10))
        #expect(abs(track.length - 1000) < 1)
        let probe = north(line(from: origin, east: 400, steps: 1)[1], 25)
        let fix = try #require(track.locate(probe))
        #expect(abs(fix.offset - 25) < 0.5)
        #expect(abs(fix.along - 400) < 1)
    }

    @Test func loopHintKeepsStartFromSnappingToFinish() throws {
        // Out 500 m east, 100 m north, back west: start and finish 100 m apart.
        let out = line(from: origin, east: 500, steps: 5)
        let back = line(from: north(origin, 100), east: 500, steps: 5).reversed()
        let track = RouteTrack(out + back)
        let nearStart = north(origin, 45)
        // Slightly closer to the finish leg, but the runner just started.
        let fix = try #require(track.locate(north(nearStart, 6), near: 0))
        #expect(fix.along < 100)
    }

    @Test func progressOnlyMovesForward() {
        var progress = RouteProgress(track: RouteTrack(line(from: origin, east: 1000, steps: 20)))
        let points = line(from: origin, east: 1000, steps: 10)
        progress.update(points[5])
        let reached = progress.along
        progress.update(points[3])
        #expect(progress.along == reached)
        #expect(abs(progress.remaining - 500) < 2)
    }

    @Test func simplifyKeepsShape() {
        let straight = line(from: origin, east: 1000, steps: 100)
        let simplified = Simplify.points(straight, tolerance: 2.5)
        #expect(simplified.count == 2)
        let corner = line(from: origin, east: 300, steps: 30) + [north(line(from: origin, east: 300, steps: 1)[1], 300)]
        #expect(Simplify.points(corner, tolerance: 2.5).count == 3)
    }
}

@Suite struct OffRouteMonitorTests {
    @Test func needsTwoFixesToLeaveAndToRejoin() {
        var monitor = OffRouteMonitor()
        #expect(monitor.update(offset: 50, accuracy: 5) == nil)
        #expect(monitor.update(offset: 50, accuracy: 5) == .leftRoute)
        #expect(monitor.update(offset: 50, accuracy: 5) == nil)
        #expect(monitor.update(offset: 25, accuracy: 5) == nil) // between the thresholds: still off
        #expect(monitor.update(offset: 10, accuracy: 5) == nil)
        #expect(monitor.update(offset: 10, accuracy: 5) == .rejoinedRoute)
    }

    @Test func oneNoisyFixDoesNothing() {
        var monitor = OffRouteMonitor()
        #expect(monitor.update(offset: 80, accuracy: 5) == nil)
        #expect(monitor.update(offset: 5, accuracy: 5) == nil)
        #expect(monitor.update(offset: 80, accuracy: 5) == nil)
        #expect(!monitor.isOffRoute)
    }

    @Test func poorAccuracyIsIgnored() {
        var monitor = OffRouteMonitor()
        #expect(monitor.update(offset: 90, accuracy: 120) == nil)
        #expect(monitor.update(offset: 90, accuracy: 120) == nil)
        #expect(!monitor.isOffRoute)
    }
}

@Suite struct ContractTests {
    static let sample = """
    {"mode":"loop","origin":{"latitude":10.0,"longitude":20.0},"discovered_starts":0,"source":"pool","warnings":[],
     "routes":[{"gpx":"<gpx/>","feature":{"type":"Feature","geometry":{"type":"LineString","coordinates":[[20.0,10.0],[20.001,10.0],[20.0,10.0]]},
       "properties":{"route_id":"route-001","score":1.5,"distance_miles":3.02,"elevation_gain_feet":120.4,
       "traffic_signal_events":1,"major_crossing_events":2,"trail_fraction":0.25,"repeated_fraction":0.01,
       "drive_distance_miles":0,"elevation_coverage":1.0,"compactness":0.6,
       "score_components":{"distance":0.2,"traffic_signals":0.5,"major_crossings":0.8},
       "start":{"label":"Start here","kind":"origin","coordinate":{"latitude":10.0,"longitude":20.0},"drive_distance_miles":0}}}}]}
    """

    @Test func decodesTheLiveShape() throws {
        let response = try JSONDecoder().decode(RouteResponse.self, from: Data(Self.sample.utf8))
        let route = try #require(response.routes.first)
        #expect(route.metrics.routeID == "route-001")
        #expect(route.coordinates.first == GeoPoint(latitude: 10, longitude: 20))
        // Score component keys keep their snake_case names.
        #expect(route.metrics.scoreComponents?["major_crossings"] == 0.8)
        let parts = ScorePart.parts(for: route.metrics, target: 3)
        #expect(parts.map(\.key) == ["major_crossings", "traffic_signals", "distance"])
        #expect(parts.last?.measure == "0.02 mi over")
    }

    @Test func loopRequestEncoding() throws {
        let request = RouteRequest(start: GeoPoint(latitude: 10, longitude: 20), distanceMiles: 5, driveRadiusMiles: 1,
                                   surface: .trail, elevation: .hilly)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(json["mode"] as? String == "loop")
        #expect(json["distance_miles"] as? Double == 5)
        #expect(json["drive_radius_miles"] as? Int == 1)
        #expect(json["elevation"] as? String == "hilly")
        #expect(json["destination"] == nil)
    }

    @Test func pointToPointOmitsLoopOnlyFields() throws {
        let request = RouteRequest(mode: .pointToPoint, start: GeoPoint(latitude: 10, longitude: 20),
                                   destination: GeoPoint(latitude: 10.01, longitude: 20), distanceMiles: 5,
                                   driveRadiusMiles: 3, elevation: .hilly)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(json["distance_miles"] == nil)
        #expect(json["drive_radius_miles"] == nil)
        #expect(json["elevation"] == nil)
        #expect((json["destination"] as? [String: Any])?["latitude"] as? Double == 10.01)
    }

    @Test func errorDetailForms() {
        #expect(RouteAPI.detail(from: Data(#"{"detail":"No viable loops found."}"#.utf8)) == "No viable loops found.")
        #expect(RouteAPI.detail(from: Data(#"{"detail":[{"msg":"Value error, choose a finish location"}]}"#.utf8))
                == "choose a finish location")
    }
}

@Suite struct TransferTests {
    @Test func runRouteRoundTrips() throws {
        let points = line(from: GeoPoint(latitude: 10, longitude: 20), east: 800, steps: 40)
        let route = RunRoute(id: "a", name: "3.0 mi loop", points: points, distanceMiles: 3, elevationGainFeet: 100,
                             trafficSignals: 1, majorCrossings: 0, isLoop: true, createdAt: Date(timeIntervalSince1970: 0))
        let decoded = try RunRoute.from(route.data())
        #expect(decoded.points.count == points.count)
        #expect(decoded.name == route.name)
        #expect(Geo.distance(decoded.points.last!, points.last!) < 0.2)
    }

    @Test func shareFragmentRoundTripsAndIsURLSafe() throws {
        let start = GeoPoint(latitude: 10, longitude: 20)
        let points = line(from: start, east: 600, steps: 30) + [north(line(from: start, east: 600, steps: 1)[1], 400), north(start, 400), start]
        let fragment = RouteShareLink.fragment(.init(points: points, distanceMiles: 1.24, elevationGainFeet: 88,
                                                      trafficSignals: 2, majorCrossings: 1, trailPercent: 40))
        #expect(fragment.allSatisfy { $0.isLetter || $0.isNumber || "=.-_".contains($0) })
        let parsed = try #require(RouteShareLink.parse(fragment: fragment))
        #expect(parsed.distanceMiles == 1.24)
        #expect(parsed.trafficSignals == 2)
        #expect(parsed.points.count == 5) // the 30-step straight leg collapses to its ends
        #expect(Geo.distance(parsed.points[0], start) < 1)
    }

    /// The same loop and string as `sharedFixture` in tests/share_link.mjs, so
    /// a link made on the phone opens on the web and the other way round.
    @Test func matchesTheWebEncoder() throws {
        let loop = [(10.0, 20.0), (10, 20.004), (10.001, 20.004), (10.002, 20.004), (10.003, 20.004), (10.003, 20), (10, 20)]
            .map { GeoPoint(latitude: $0.0, longitude: $0.1) }
        let fixture = "route=1.124.88.2.1.40.gkh9Bgoi6DAgZ4SAA_Y3SA"
        let fragment = RouteShareLink.fragment(.init(points: loop, distanceMiles: 1.24, elevationGainFeet: 88,
                                                      trafficSignals: 2, majorCrossings: 1, trailPercent: 40))
        #expect(fragment == fixture)
        let parsed = try #require(RouteShareLink.parse(fragment: fixture))
        #expect(parsed.points.count == 5)
        #expect(parsed.points.first == parsed.points.last)
    }

    @Test func rejectsForeignFragments() {
        #expect(RouteShareLink.parse(fragment: "route=2.1.2.3.4.5.abc") == nil)
        #expect(RouteShareLink.parse(fragment: "top") == nil)
        #expect(RouteShareLink.parse(fragment: "route=1.1.2.3.4.5.a!b") == nil)
    }
}
