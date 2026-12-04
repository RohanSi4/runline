import Foundation

/// A route the runner chose: what the phone sends to the watch and what the
/// watch keeps for the next run. Coordinates travel as an encoded polyline.
struct RunRoute: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var points: [GeoPoint]
    var distanceMiles: Double
    var elevationGainFeet: Double
    var trafficSignals: Int
    var majorCrossings: Int
    var isLoop: Bool
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, polyline, distanceMiles, elevationGainFeet, trafficSignals, majorCrossings, isLoop, createdAt
    }

    init(id: String, name: String, points: [GeoPoint], distanceMiles: Double, elevationGainFeet: Double,
         trafficSignals: Int, majorCrossings: Int, isLoop: Bool, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.points = points
        self.distanceMiles = distanceMiles
        self.elevationGainFeet = elevationGainFeet
        self.trafficSignals = trafficSignals
        self.majorCrossings = majorCrossings
        self.isLoop = isLoop
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        points = try Polyline.decode(c.decode(String.self, forKey: .polyline), precision: 6)
        distanceMiles = try c.decode(Double.self, forKey: .distanceMiles)
        elevationGainFeet = try c.decode(Double.self, forKey: .elevationGainFeet)
        trafficSignals = try c.decode(Int.self, forKey: .trafficSignals)
        majorCrossings = try c.decode(Int.self, forKey: .majorCrossings)
        isLoop = try c.decode(Bool.self, forKey: .isLoop)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(Polyline.encode(points, precision: 6), forKey: .polyline)
        try c.encode(distanceMiles, forKey: .distanceMiles)
        try c.encode(elevationGainFeet, forKey: .elevationGainFeet)
        try c.encode(trafficSignals, forKey: .trafficSignals)
        try c.encode(majorCrossings, forKey: .majorCrossings)
        try c.encode(isLoop, forKey: .isLoop)
        try c.encode(createdAt, forKey: .createdAt)
    }

    init(option: RouteOption, mode: RouteMode, name: String) {
        let m = option.metrics
        self.init(id: m.routeID + "-" + UUID().uuidString.prefix(8), name: name, points: option.coordinates,
                  distanceMiles: m.distanceMiles, elevationGainFeet: m.elevationGainFeet,
                  trafficSignals: m.trafficSignalEvents, majorCrossings: m.majorCrossingEvents,
                  isLoop: mode == .loop)
    }

    func data() throws -> Data { try JSONEncoder().encode(self) }
    static func from(_ data: Data) throws -> RunRoute { try JSONDecoder().decode(RunRoute.self, from: data) }
}

/// Google's encoded polyline algorithm.
enum Polyline {
    struct DecodeError: Error {}

    static func encode(_ points: [GeoPoint], precision: Int = 5) -> String {
        let factor = pow(10, Double(precision))
        var output = ""
        var lastLat = 0, lastLon = 0
        for p in points {
            let lat = Int((p.latitude * factor).rounded()), lon = Int((p.longitude * factor).rounded())
            append(lat - lastLat, to: &output)
            append(lon - lastLon, to: &output)
            lastLat = lat
            lastLon = lon
        }
        return output
    }

    static func decode(_ string: String, precision: Int = 5) throws -> [GeoPoint] {
        let factor = pow(10, Double(precision))
        let bytes = Array(string.utf8)
        var index = 0, lat = 0, lon = 0
        var points: [GeoPoint] = []
        func next() throws -> Int {
            var result = 0, shift = 0
            while true {
                guard index < bytes.count else { throw DecodeError() }
                let value = Int(bytes[index]) - 63
                index += 1
                guard (0..<64).contains(value) else { throw DecodeError() }
                result |= (value & 0x1F) << shift
                shift += 5
                if value < 0x20 { break }
                guard shift < 64 else { throw DecodeError() }
            }
            return (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
        }
        while index < bytes.count {
            lat += try next()
            lon += try next()
            points.append(GeoPoint(latitude: Double(lat) / factor, longitude: Double(lon) / factor))
        }
        return points
    }

    private static func append(_ value: Int, to output: inout String) {
        var v = value < 0 ? ~(value << 1) : (value << 1)
        while v >= 0x20 {
            output.unicodeScalars.append(UnicodeScalar(UInt8((0x20 | (v & 0x1F)) + 63)))
            v >>= 5
        }
        output.unicodeScalars.append(UnicodeScalar(UInt8(v + 63)))
    }
}

/// Share links carry the route itself in the URL fragment, so opening one
/// shows the identical route with no server state, and the fragment never
/// reaches the server. Format (version 1):
///
///     #route=1.<miles*100>.<gain ft>.<signals>.<crossings>.<trail %>.<path>
///
/// `<path>` is a precision-5 polyline whose characters (ASCII 63-126, exactly
/// 64 values) are mapped one to one onto the base64url alphabet, so it needs
/// no percent-encoding. `web/app.js` reads and writes the same format.
enum RouteShareLink {
    static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    struct Shared: Equatable, Sendable {
        var points: [GeoPoint]
        var distanceMiles: Double
        var elevationGainFeet: Int
        var trafficSignals: Int
        var majorCrossings: Int
        var trailPercent: Int
    }

    static func url(for metrics: RouteMetrics, points: [GeoPoint], base: URL = RouteAPI.publicBase) -> URL {
        let fragment = fragment(Shared(
            points: points,
            distanceMiles: metrics.distanceMiles,
            elevationGainFeet: Int(metrics.elevationGainFeet.rounded()),
            trafficSignals: metrics.trafficSignalEvents,
            majorCrossings: metrics.majorCrossingEvents,
            trailPercent: Int((metrics.trailFraction * 100).rounded())))
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.path = "/"
        components.fragment = fragment
        return components.url!
    }

    static func fragment(_ shared: Shared) -> String {
        // About 2.5 m of simplification: invisible on a map, and the link
        // stays short enough for a QR code a phone can scan off a screen.
        let simplified = Simplify.points(shared.points, tolerance: 2.5)
        let path = String(decoding: Polyline.encode(simplified).utf8.map { alphabet[Int($0) - 63] }, as: UTF8.self)
        let fields = [
            "1",
            String(Int((shared.distanceMiles * 100).rounded())),
            String(shared.elevationGainFeet),
            String(shared.trafficSignals),
            String(shared.majorCrossings),
            String(shared.trailPercent),
            path,
        ]
        return "route=" + fields.joined(separator: ".")
    }

    static func parse(fragment: String) -> Shared? {
        guard fragment.hasPrefix("route=") else { return nil }
        let fields = fragment.dropFirst("route=".count).split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 7, fields[0] == "1",
              let hundredths = Int(fields[1]), let gain = Int(fields[2]), let signals = Int(fields[3]),
              let crossings = Int(fields[4]), let trail = Int(fields[5]) else { return nil }
        var lookup = [UInt8: UInt8]()
        for (i, c) in alphabet.enumerated() { lookup[c] = UInt8(i + 63) }
        var raw = [UInt8]()
        for c in fields[6].utf8 {
            guard let mapped = lookup[c] else { return nil }
            raw.append(mapped)
        }
        guard let points = try? Polyline.decode(String(decoding: raw, as: UTF8.self)), points.count >= 2 else { return nil }
        return Shared(points: points, distanceMiles: Double(hundredths) / 100, elevationGainFeet: gain,
                      trafficSignals: signals, majorCrossings: crossings, trailPercent: trail)
    }
}
