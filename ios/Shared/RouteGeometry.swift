import Foundation

enum Geo {
    static let earthRadius = 6_371_008.8
    static let metersPerMile = 1609.344

    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let dφ = φ2 - φ1, dλ = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    static func length(_ points: [GeoPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }
}

/// Where a position falls relative to a route.
struct RouteFix: Equatable, Sendable {
    /// Meters from the nearest point of the route.
    var offset: Double
    /// Meters along the route to that nearest point.
    var along: Double
    var segment: Int
}

/// A route prepared for fast "how far off am I, and how far along" queries.
struct RouteTrack: Sendable {
    let points: [GeoPoint]
    /// Cumulative meters at each point.
    let cumulative: [Double]
    var length: Double { cumulative.last ?? 0 }

    init(_ points: [GeoPoint]) {
        self.points = points
        var running = 0.0
        var cumulative = [0.0]
        cumulative.reserveCapacity(points.count)
        for (a, b) in zip(points, points.dropFirst()) {
            running += Geo.distance(a, b)
            cumulative.append(running)
        }
        self.cumulative = points.isEmpty ? [] : cumulative
    }

    /// Nearest point of the route to `p`. When `near` (meters along) is given,
    /// segments within the window around it win over farther ones at the same
    /// offset. A loop starts and finishes at the same spot, so without that
    /// the first fix after the start could jump to the finish.
    func locate(_ p: GeoPoint, near hint: Double? = nil, window: ClosedRange<Double> = -150...600) -> RouteFix? {
        guard points.count >= 2 else { return nil }
        var best: RouteFix?
        var bestCost = Double.infinity
        let cosLat = cos(p.latitude * .pi / 180)
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            // Local equirectangular meters around p: plenty at route scale.
            let ax = (a.longitude - p.longitude) * cosLat, ay = a.latitude - p.latitude
            let bx = (b.longitude - p.longitude) * cosLat, by = b.latitude - p.latitude
            let dx = bx - ax, dy = by - ay
            let lengthSquared = dx * dx + dy * dy
            var t = lengthSquared > 0 ? -(ax * dx + ay * dy) / lengthSquared : 0
            t = min(1, max(0, t))
            let cx = ax + t * dx, cy = ay + t * dy
            let offset = sqrt(cx * cx + cy * cy) * .pi / 180 * Geo.earthRadius
            let along = cumulative[i] + t * (cumulative[i + 1] - cumulative[i])
            var cost = offset
            if let hint, !window.contains(along - hint) {
                // Out-of-window matches must be clearly closer to win.
                cost += 60
            }
            if cost < bestCost {
                bestCost = cost
                best = RouteFix(offset: offset, along: along, segment: i)
            }
        }
        return best
    }
}

/// Decides when a runner has left the route and when they are back, with
/// hysteresis so a single noisy fix never buzzes the wrist.
struct OffRouteMonitor: Sendable {
    enum Event: Equatable, Sendable { case leftRoute, rejoinedRoute }

    var leaveMeters: Double = 35
    var rejoinMeters: Double = 20
    var fixesToLeave = 2
    var fixesToRejoin = 2
    /// Fixes worse than this say nothing either way.
    var maxAccuracy: Double = 40

    private(set) var isOffRoute = false
    private var streak = 0

    init() {}

    mutating func update(offset: Double, accuracy: Double) -> Event? {
        guard accuracy >= 0, accuracy <= maxAccuracy else { return nil }
        if isOffRoute {
            streak = offset <= rejoinMeters ? streak + 1 : 0
            if streak >= fixesToRejoin {
                isOffRoute = false
                streak = 0
                return .rejoinedRoute
            }
        } else {
            streak = offset > leaveMeters ? streak + 1 : 0
            if streak >= fixesToLeave {
                isOffRoute = true
                streak = 0
                return .leftRoute
            }
        }
        return nil
    }
}

/// Progress along a route that only moves forward, so GPS jitter on a
/// switchback never shows the runner going backwards.
struct RouteProgress: Sendable {
    let track: RouteTrack
    private(set) var along: Double = 0
    private(set) var lastFix: RouteFix?

    init(track: RouteTrack) { self.track = track }

    var remaining: Double { max(0, track.length - along) }
    var fraction: Double { track.length > 0 ? min(1, along / track.length) : 0 }

    @discardableResult
    mutating func update(_ p: GeoPoint, onRouteWithin limit: Double = 35) -> RouteFix? {
        guard let fix = track.locate(p, near: along) else { return nil }
        lastFix = fix
        if fix.offset <= limit, fix.along > along, fix.along - along < 800 {
            along = fix.along
        }
        return fix
    }
}

/// Douglas-Peucker simplification in meters, used to keep share links short.
enum Simplify {
    static func points(_ points: [GeoPoint], tolerance: Double) -> [GeoPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            let track = RouteTrack([points[first], points[last]])
            var index = first, worst = 0.0
            for i in (first + 1)..<last {
                let d = track.locate(points[i])?.offset ?? 0
                if d > worst { worst = d; index = i }
            }
            if worst > tolerance {
                keep[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return zip(points, keep).compactMap { $1 ? $0 : nil }
    }
}
