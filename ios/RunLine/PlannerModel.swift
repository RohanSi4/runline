import CoreLocation
import Foundation
import Observation

@MainActor @Observable
final class PlannerModel {
    enum Endpoint { case start, finish }

    // Request
    var mode: RouteMode = .loop
    var start: GeoPoint?
    var startLabel = "Choose a start"
    var finish: GeoPoint?
    var finishLabel = "Choose a finish"
    /// Which endpoint a map tap sets in start → finish mode.
    var tapSets: Endpoint = .start
    var distance: Double = 5
    var surface: Surface = .mixed
    var elevation: Elevation = .balanced
    var driveRadius = 0

    // Result
    private(set) var response: RouteResponse?
    private(set) var request: RouteRequest?
    var selectedID: String?
    private(set) var isLoading = false
    private(set) var isLocating = false
    var error: String?
    /// Bumped whenever the map should re-frame (new start, new results, new selection).
    private(set) var framing = 0

    @ObservationIgnored private let api = RouteAPI()
    @ObservationIgnored private let location = LocationProvider()
    @ObservationIgnored private var planTask: Task<Void, Never>?

    var options: [RouteOption] { response?.routes ?? [] }
    var hasResults: Bool { !options.isEmpty }
    var selected: RouteOption? { options.first { $0.id == selectedID } ?? options.first }
    var selectedIndex: Int { selected.flatMap { s in options.firstIndex { $0.id == s.id } } ?? 0 }
    /// The loop distance the results were asked for, for "0.05 mi over".
    var target: Double? { request?.mode == .loop ? request?.distanceMiles : nil }

    var canGenerate: Bool {
        guard start != nil, !isLoading else { return false }
        return mode == .loop || finish != nil
    }

    var summary: String {
        guard let request else { return "" }
        if request.mode == .pointToPoint { return "Start → finish · \(request.surface.label)" }
        return "\(Self.milesText(request.distanceMiles ?? distance)) mi · \(request.surface.label) · \(request.elevation.label)"
    }

    static func milesText(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    func useCurrentLocation() async {
        isLocating = true
        defer { isLocating = false }
        do {
            let fix = try await location.current()
            set(.start, to: GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude), label: "Current location")
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setFromMap(_ point: GeoPoint) {
        guard !hasResults else { return }
        let endpoint: Endpoint = mode == .loop ? .start : tapSets
        set(endpoint, to: point, label: "Dropped pin")
        if mode == .pointToPoint, endpoint == .start, finish == nil { tapSets = .finish }
    }

    func set(_ endpoint: Endpoint, to point: GeoPoint, label: String) {
        switch endpoint {
        case .start:
            start = point
            startLabel = label
        case .finish:
            finish = point
            finishLabel = label
        }
        error = nil
        framing += 1
    }

    func generate() {
        guard let start, canGenerate else { return }
        let request = RouteRequest(
            mode: mode, start: start, destination: mode == .pointToPoint ? finish : nil,
            distanceMiles: mode == .loop ? distance : nil,
            driveRadiusMiles: mode == .loop ? driveRadius : 0,
            surface: surface, elevation: mode == .loop ? elevation : .balanced)
        planTask?.cancel()
        isLoading = true
        error = nil
        planTask = Task {
            defer { if !Task.isCancelled { isLoading = false } }
            do {
                let response = try await api.plan(request)
                guard !Task.isCancelled else { return }
                self.request = request
                self.response = response
                self.selectedID = response.routes.first?.id
                self.framing += 1
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
    }

    func cancel() {
        planTask?.cancel()
        planTask = nil
        isLoading = false
    }

    func select(_ option: RouteOption) {
        selectedID = option.id
        framing += 1
    }

    func editPlan() {
        response = nil
        selectedID = nil
        framing += 1
    }

    func runRoute(for option: RouteOption) -> RunRoute {
        let mode = request?.mode ?? .loop
        let miles = String(format: "%.1f", option.metrics.distanceMiles)
        let name = mode == .loop ? "\(miles) mi loop" : "\(miles) mi run"
        return RunRoute(option: option, mode: mode, name: name)
    }

    /// The selected route as a GPX file in a temporary folder, for sharing.
    func gpxFile(for option: RouteOption) -> URL? {
        let name = String(format: "RunLine %.1f mi.gpx", option.metrics.distanceMiles)
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        do {
            try Data(option.gpx.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
