import CoreLocation
import Foundation
import HealthKit
import Observation
import WatchKit

/// Runs a route: an outdoor-run workout session (so GPS and the app keep
/// going with the wrist down), progress along the route, the off-route tap,
/// and on finish a workout with its route saved to Health.
///
/// Replay mode feeds a simulated runner along the route instead of GPS, for
/// showing the app indoors. A replay never writes to Health.
@MainActor @Observable
final class WorkoutManager: NSObject {
    enum Phase: Equatable { case idle, starting, running, paused, ending, ended }

    struct Summary: Equatable {
        var distanceMeters: Double
        var elapsed: TimeInterval
        var savedToHealth: Bool
        var isReplay: Bool
        var completedRoute: Bool
        var saveError: String?
    }

    private(set) var phase: Phase = .idle
    private(set) var route: RunRoute?
    private(set) var isReplay = false
    private(set) var position: GeoPoint?
    private(set) var heading: Double?
    private(set) var offset: Double?
    private(set) var isOffRoute = false
    private(set) var completedRoute = false
    private(set) var heartRate: Double?
    private(set) var summary: Summary?
    var error: String?

    private(set) var gpsDistance: Double = 0
    private(set) var healthDistance: Double = 0
    private(set) var progress: RouteProgress?

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var monitor = OffRouteMonitor()
    @ObservationIgnored private var lastAccepted: CLLocation?
    @ObservationIgnored private var paceSamples: [(time: TimeInterval, meters: Double)] = []
    @ObservationIgnored private var replay: ReplayRunner?
    @ObservationIgnored private var replayClock = ReplayClock()

    var distanceMeters: Double { healthDistance > 0 ? healthDistance : gpsDistance }
    var remainingMeters: Double? { progress?.remaining }

    func elapsed(at date: Date) -> TimeInterval {
        if isReplay { return replayClock.elapsed(at: date) }
        return builder?.elapsedTime(at: date) ?? 0
    }

    /// Seconds per mile over roughly the last 30 seconds of movement.
    var currentPace: Double? {
        guard let last = paceSamples.last,
              let first = paceSamples.first(where: { last.time - $0.time <= 30 }),
              last.meters - first.meters > 15 else { return nil }
        return (last.time - first.time) / ((last.meters - first.meters) / Geo.metersPerMile)
    }

    func averagePace(at date: Date) -> Double? {
        let miles = distanceMeters / Geo.metersPerMile
        return miles > 0.05 ? elapsed(at: date) / miles : nil
    }

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.activityType = .fitness
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    // MARK: Lifecycle

    func requestPermissions() async {
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let read: Set<HKObjectType> = [
            HKQuantityType(.distanceWalkingRunning), HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType(),
        ]
        try? await healthStore.requestAuthorization(toShare: share, read: read)
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func start(_ route: RunRoute, replay: Bool = false) async {
        guard phase == .idle || phase == .ended else { return }
        reset()
        self.route = route
        self.isReplay = replay
        progress = RouteProgress(track: RouteTrack(route.points))
        phase = .starting
        if replay {
            replayClock.start(at: .now)
            let runner = ReplayRunner(route: route) { [weak self] location in
                self?.process(location)
            }
            self.replay = runner
            runner.start()
            phase = .running
            WKInterfaceDevice.current().play(.start)
            return
        }
        do {
            await requestPermissions()
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .running
            configuration.locationType = .outdoor
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            self.routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            locationManager.startUpdatingLocation()
            phase = .running
            WKInterfaceDevice.current().play(.start)
        } catch {
            self.error = "Couldn't start the workout: \(error.localizedDescription)"
            phase = .idle
        }
    }

    func pause() {
        guard phase == .running else { return }
        if isReplay {
            replay?.pause()
            replayClock.pause(at: .now)
            phase = .paused
        } else {
            session?.pause()
        }
    }

    func resume() {
        guard phase == .paused else { return }
        if isReplay {
            replay?.resume()
            replayClock.resume(at: .now)
            phase = .running
        } else {
            session?.resume()
        }
    }

    func end() {
        guard phase == .running || phase == .paused else { return }
        phase = .ending
        locationManager.stopUpdatingLocation()
        if isReplay {
            replay?.stop()
            let now = Date()
            replayClock.pause(at: now)
            summary = Summary(distanceMeters: distanceMeters, elapsed: replayClock.elapsed(at: now), savedToHealth: false,
                              isReplay: true, completedRoute: completedRoute)
            phase = .ended
            WKInterfaceDevice.current().play(.stop)
        } else {
            session?.end()
        }
    }

    func reset() {
        replay?.stop()
        replay = nil
        replayClock = ReplayClock()
        session = nil
        builder = nil
        routeBuilder = nil
        route = nil
        isReplay = false
        position = nil
        heading = nil
        offset = nil
        isOffRoute = false
        completedRoute = false
        heartRate = nil
        gpsDistance = 0
        healthDistance = 0
        progress = nil
        monitor = OffRouteMonitor()
        lastAccepted = nil
        paceSamples = []
        summary = nil
        error = nil
        phase = .idle
    }

    private func finishSession(at date: Date) async {
        guard let builder else { return }
        var saved = false
        var saveError: String?
        do {
            try await builder.endCollection(at: date)
            if let route {
                try await builder.addMetadata(["RunLineRoute": route.name])
            }
            if let workout = try await builder.finishWorkout() {
                if let routeBuilder {
                    _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
                }
                saved = true
            }
        } catch {
            saveError = error.localizedDescription
        }
        summary = Summary(distanceMeters: distanceMeters, elapsed: builder.elapsedTime(at: date), savedToHealth: saved,
                          isReplay: false, completedRoute: completedRoute, saveError: saveError)
        phase = .ended
        WKInterfaceDevice.current().play(.stop)
    }

    // MARK: Locations

    /// Everything a GPS fix (or a replayed one) changes.
    private func process(_ location: CLLocation, simulatedTime: TimeInterval? = nil) {
        guard phase == .running else { return }
        let accuracy = location.horizontalAccuracy
        guard accuracy >= 0, accuracy <= 50 else { return }
        let point = GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        if let last = lastAccepted {
            let step = location.distance(from: last)
            // Ignore jitter while standing; a step over 100 m in one fix is a jump, not running.
            if step >= 2, step < 100 { gpsDistance += step }
        }
        lastAccepted = location
        position = point
        if location.course >= 0 { heading = location.course }
        let time = isReplay ? replayClock.elapsed(at: .now) : location.timestamp.timeIntervalSinceReferenceDate
        paceSamples.append((time, distanceMeters))
        paceSamples.removeAll { time - $0.time > 45 }

        guard var progress else { return }
        let fix = progress.update(point)
        self.progress = progress
        offset = fix?.offset
        if let fix, let event = monitor.update(offset: fix.offset, accuracy: accuracy) {
            switch event {
            case .leftRoute:
                isOffRoute = true
                WKInterfaceDevice.current().play(.failure)
            case .rejoinedRoute:
                isOffRoute = false
                WKInterfaceDevice.current().play(.success)
            }
        }
        if !completedRoute, progress.fraction > 0.97, progress.remaining < 80 {
            completedRoute = true
            WKInterfaceDevice.current().play(.notification)
        }
    }
}

extension WorkoutManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fresh = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 50 && abs($0.timestamp.timeIntervalSinceNow) < 10 }
        guard !fresh.isEmpty else { return }
        Task { @MainActor in
            guard !self.isReplay, self.phase == .running else { return }
            try? await self.routeBuilder?.insertRouteData(fresh)
            for location in fresh { self.process(location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            switch toState {
            case .running:
                if self.phase == .paused { self.phase = .running }
            case .paused:
                if self.phase == .running { self.phase = .paused }
            case .ended:
                await self.finishSession(at: date)
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.error = message }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let distance = workoutBuilder.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?.doubleValue(for: .meter())
        let heartRate = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?
            .mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in
            if let distance { self.healthDistance = distance }
            if let heartRate { self.heartRate = heartRate }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

// MARK: - Replay

/// Elapsed time for a replay, which runs `speed` times faster than real time
/// so a whole loop fits in a couple of minutes at a booth while the pace on
/// screen still reads like a real run.
struct ReplayClock {
    static let speed = 10.0
    private var startedAt: Date?
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0

    mutating func start(at date: Date) { startedAt = date }
    mutating func pause(at date: Date) { if pausedAt == nil { pausedAt = date } }

    mutating func resume(at date: Date) {
        if let pausedAt { pausedTotal += date.timeIntervalSince(pausedAt) }
        pausedAt = nil
    }

    func elapsed(at date: Date) -> TimeInterval {
        guard let startedAt else { return 0 }
        let end = pausedAt ?? date
        return max(0, end.timeIntervalSince(startedAt) - pausedTotal) * Self.speed
    }
}

/// Moves a simulated runner along the route at an 8:30 mile, with one
/// detour about a third of the way in so the off-route tap can be shown.
@MainActor
final class ReplayRunner {
    private let track: RouteTrack
    private let emit: (CLLocation) -> Void
    private var timer: Timer?
    private var along: Double = 0
    private var isPaused = false
    /// Meters per simulated second at an 8:30 mile.
    private let speed = Geo.metersPerMile / 510
    private let tick: TimeInterval = 0.5
    private let detour: ClosedRange<Double>

    init(route: RunRoute, emit: @escaping (CLLocation) -> Void) {
        track = RouteTrack(route.points)
        self.emit = emit
        let length = track.length
        detour = (length * 0.33)...(length * 0.33 + min(320, length * 0.1))
    }

    func start() {
        emitPosition()
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
    }

    func pause() { isPaused = true }
    func resume() { isPaused = false }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func step() {
        guard !isPaused else { return }
        along = min(track.length, along + speed * tick * ReplayClock.speed)
        emitPosition()
        if along >= track.length { stop() }
    }

    private func emitPosition() {
        guard let (point, bearing) = pointAt(along) else { return }
        var coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        if detour.contains(along) {
            // Step 60 m to the right of the route, as if a turn was missed.
            let right = (bearing + 90) * .pi / 180
            coordinate.latitude += 60 * cos(right) / Geo.earthRadius * 180 / .pi
            coordinate.longitude += 60 * sin(right) / (Geo.earthRadius * cos(point.latitude * .pi / 180)) * 180 / .pi
        }
        emit(CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                        course: bearing, speed: speed, timestamp: .now))
    }

    private func pointAt(_ meters: Double) -> (GeoPoint, Double)? {
        let points = track.points, cumulative = track.cumulative
        guard points.count >= 2 else { return nil }
        var i = 0
        while i < points.count - 2, cumulative[i + 1] < meters { i += 1 }
        let a = points[i], b = points[i + 1]
        let span = cumulative[i + 1] - cumulative[i]
        let t = span > 0 ? min(1, max(0, (meters - cumulative[i]) / span)) : 0
        let point = GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * t,
                             longitude: a.longitude + (b.longitude - a.longitude) * t)
        let y = sin((b.longitude - a.longitude) * .pi / 180) * cos(b.latitude * .pi / 180)
        let x = cos(a.latitude * .pi / 180) * sin(b.latitude * .pi / 180)
            - sin(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * cos((b.longitude - a.longitude) * .pi / 180)
        let bearing = (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return (point, bearing)
    }
}
