import SwiftUI

/// Plan a loop from where you stand, on the watch alone: pick a distance,
/// RunLine returns its best loop, and it is ready to start.
struct QuickLoopView: View {
    @Environment(WatchRouteStore.self) private var store
    @State private var planner = QuickLoopPlanner()
    @State private var miles = 3.0
    @Binding var path: [RunRoute]

    private let choices: [Double] = [2, 3, 4, 5, 6, 8, 10]

    var body: some View {
        VStack(spacing: 8) {
            Picker("Distance", selection: $miles) {
                ForEach(choices, id: \.self) { value in
                    Text("\(Int(value)) mi").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 70)

            Button {
                Task { await plan() }
            } label: {
                if planner.isPlanning {
                    HStack { ProgressView(); Text("Finding…") }
                } else {
                    Label("Find a loop", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .tint(.runlineLime)
            .disabled(planner.isPlanning)

            if let error = planner.error {
                Text(error).font(.system(size: 12)).foregroundStyle(Color.runlineWarning)
            }
        }
        .navigationTitle("Loop from here")
        .task {
            #if DEBUG
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-autoQuickLoop"),
               let value = ProcessInfo.processInfo.arguments.dropFirst(index + 1).first.flatMap(Double.init) {
                miles = value
                await plan()
            }
            #endif
        }
    }

    private func plan() async {
        if let route = await planner.plan(miles: miles) {
            store.add(route, announce: false)
            path.append(route)
        }
    }
}

@MainActor @Observable
final class QuickLoopPlanner {
    private(set) var isPlanning = false
    private(set) var error: String?
    @ObservationIgnored private let location = LocationProvider()
    @ObservationIgnored private let api = RouteAPI()

    func plan(miles: Double) async -> RunRoute? {
        isPlanning = true
        error = nil
        defer { isPlanning = false }
        do {
            let fix = try await location.current()
            let start = GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
            let response = try await api.plan(RouteRequest(start: start, distanceMiles: miles, resultCount: 1))
            guard let best = response.routes.first else {
                error = "No loop found here."
                return nil
            }
            return RunRoute(option: best, mode: .loop, name: String(format: "%.1f mi loop", best.metrics.distanceMiles))
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}
