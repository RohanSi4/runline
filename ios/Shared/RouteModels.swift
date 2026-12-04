import Foundation

/// The `/api/routes` contract, mirrored from `src/runline/api.py`.
/// Keys are spelled out instead of using a snake-case strategy because that
/// strategy would also rewrite the keys of `score_components`.

enum Surface: String, Codable, CaseIterable, Sendable, Identifiable {
    case road, mixed, trail
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Elevation: String, Codable, CaseIterable, Sendable, Identifiable {
    case flat, balanced, hilly
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum RouteMode: String, Codable, Sendable {
    case loop
    case pointToPoint = "point_to_point"
}

struct GeoPoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
}

struct RouteRequest: Encodable, Sendable {
    var mode: RouteMode = .loop
    var start: GeoPoint
    var destination: GeoPoint?
    var distanceMiles: Double?
    var driveRadiusMiles: Int = 0
    var surface: Surface = .mixed
    var elevation: Elevation = .balanced
    var resultCount: Int = 3

    enum CodingKeys: String, CodingKey {
        case mode, latitude, longitude, destination, surface, elevation
        case distanceMiles = "distance_miles"
        case driveRadiusMiles = "drive_radius_miles"
        case resultCount = "result_count"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mode, forKey: .mode)
        try container.encode(start.latitude, forKey: .latitude)
        try container.encode(start.longitude, forKey: .longitude)
        try container.encode(surface, forKey: .surface)
        try container.encode(resultCount, forKey: .resultCount)
        switch mode {
        case .loop:
            // The API rejects loops without a distance.
            try container.encode(distanceMiles ?? 3, forKey: .distanceMiles)
            try container.encode(driveRadiusMiles, forKey: .driveRadiusMiles)
            try container.encode(elevation, forKey: .elevation)
        case .pointToPoint:
            // Distance, drive radius and hills are loop-only; sending them is a 422.
            try container.encodeIfPresent(destination, forKey: .destination)
        }
    }
}

struct RouteResponse: Decodable, Sendable {
    var mode: RouteMode
    var origin: GeoPoint
    var destination: GeoPoint?
    var source: String
    var warnings: [String]
    var routes: [RouteOption]
}

struct RouteOption: Decodable, Identifiable, Sendable {
    var feature: RouteFeature
    var gpx: String
    var id: String { feature.properties.routeID }
    var metrics: RouteMetrics { feature.properties }
    var coordinates: [GeoPoint] {
        feature.geometry.coordinates.compactMap { pair in
            pair.count >= 2 ? GeoPoint(latitude: pair[1], longitude: pair[0]) : nil
        }
    }
}

struct RouteFeature: Decodable, Sendable {
    var properties: RouteMetrics
    var geometry: LineString
}

struct LineString: Decodable, Sendable {
    var coordinates: [[Double]]
}

struct RouteStart: Decodable, Sendable, Hashable {
    var label: String
    var kind: String
    var coordinate: GeoPoint
    var driveDistanceMiles: Double

    enum CodingKeys: String, CodingKey {
        case label, kind, coordinate
        case driveDistanceMiles = "drive_distance_miles"
    }
}

struct RouteMetrics: Decodable, Sendable {
    var routeID: String
    var score: Double?
    var distanceMiles: Double
    var elevationGainFeet: Double
    var trafficSignalEvents: Int
    var majorCrossingEvents: Int
    var trailFraction: Double
    var repeatedFraction: Double
    var driveDistanceMiles: Double?
    var elevationCoverage: Double?
    var compactness: Double?
    var scoreComponents: [String: Double]?
    var start: RouteStart?

    enum CodingKeys: String, CodingKey {
        case score, compactness, start
        case routeID = "route_id"
        case distanceMiles = "distance_miles"
        case elevationGainFeet = "elevation_gain_feet"
        case trafficSignalEvents = "traffic_signal_events"
        case majorCrossingEvents = "major_crossing_events"
        case trailFraction = "trail_fraction"
        case repeatedFraction = "repeated_fraction"
        case driveDistanceMiles = "drive_distance_miles"
        case elevationCoverage = "elevation_coverage"
        case scoreComponents = "score_components"
    }

    var drivesToStart: Bool { (driveDistanceMiles ?? 0) > 0 }
    var hasElevation: Bool { (elevationCoverage ?? 1) >= 0.95 }
}

/// One factor of a route's ranking score, labeled the way the web app labels it.
struct ScorePart: Identifiable, Sendable {
    var key: String
    var label: String
    var measure: String
    var points: Double
    var id: String { key }

    static func parts(for metrics: RouteMetrics, target: Double?) -> [ScorePart] {
        guard let components = metrics.scoreComponents else { return [] }
        let order: [(String, String)] = [
            ("distance", "Distance"),
            ("traffic_signals", "Traffic signals"),
            ("major_crossings", "Major-road crossings"),
            ("surface", "Surface"),
            ("elevation", "Hills"),
            ("repeated_segments", "Repeated distance"),
            ("shape", "Shape"),
            ("driving", "Driving to the start"),
        ]
        return order.compactMap { key, label in
            guard let points = components[key], points.isFinite else { return nil }
            return ScorePart(key: key, label: label, measure: measure(key, metrics, target), points: points)
        }
        .sorted { $0.points > $1.points }
    }

    private static func measure(_ key: String, _ m: RouteMetrics, _ target: Double?) -> String {
        switch key {
        case "distance":
            if let target { return Format.offTarget(m.distanceMiles, target: target) }
            return Format.miles(m.distanceMiles)
        case "traffic_signals": return Format.count(m.trafficSignalEvents, "signal")
        case "major_crossings": return Format.count(m.majorCrossingEvents, "crossing")
        case "surface": return "\(Int((m.trailFraction * 100).rounded()))% trail"
        case "elevation": return m.hasElevation ? "\(Int(m.elevationGainFeet.rounded())) ft climb" : "no elevation data"
        case "repeated_segments": return "\(Int((m.repeatedFraction * 100).rounded()))% repeated"
        case "shape": return m.compactness.map { String(format: "roundness %.2f", $0) } ?? "not measured"
        case "driving": return m.drivesToStart ? String(format: "%.1f mi drive", m.driveDistanceMiles ?? 0) : "start here"
        default: return ""
        }
    }
}

enum Format {
    static func miles(_ value: Double) -> String { String(format: "%.2f mi", value) }

    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    static func offTarget(_ miles: Double, target: Double) -> String {
        let delta = miles - target
        if abs(delta) < 0.005 { return "on target" }
        return String(format: "%.2f mi %@", abs(delta), delta > 0 ? "over" : "under")
    }

    /// Seconds per mile as m:ss, or a dash when there is not enough to say.
    static func pace(secondsPerMile: Double?) -> String {
        guard let s = secondsPerMile, s.isFinite, s > 0, s < 60 * 60 else { return "--:--" }
        let total = Int(s.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
