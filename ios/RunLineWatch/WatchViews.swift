import MapKit
import SwiftUI

struct WatchRootView: View {
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        switch workout.phase {
        case .idle, .starting:
            HomeView()
        case .running, .paused, .ending:
            RunPager()
        case .ended:
            SummaryView()
        }
    }
}

// MARK: - Home

private struct HomeView: View {
    @Environment(WatchRouteStore.self) private var store
    @Environment(WorkoutManager.self) private var workout
    @State private var path: [RunRoute] = []
    @State private var planningHere = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Button {
                    planningHere = true
                } label: {
                    Label("Loop from here", systemImage: "location.circle.fill")
                        .foregroundStyle(Color.runlineLime)
                }
                if store.routes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "iphone.and.arrow.forward")
                            .font(.title2)
                            .foregroundStyle(Color.runlineLime)
                        Text("Plan a route on your iPhone, then tap Send to Watch.")
                            .font(.footnote)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(store.routes) { route in
                        NavigationLink(value: route) { RouteRow(route: route, isNewest: route.id == store.latest?.id) }
                    }
                    .onDelete { offsets in
                        offsets.map { store.routes[$0] }.forEach(store.remove)
                    }
                }
                if let error = workout.error {
                    Text(error).font(.footnote).foregroundStyle(Color.runlineWarning)
                }
            }
            .navigationTitle("RunLine")
            .navigationDestination(for: RunRoute.self) { RouteDetail(route: $0) }
            .navigationDestination(isPresented: $planningHere) { QuickLoopView(path: $path) }
        }
        .onChange(of: path) { _, newPath in
            // A loop planned here replaces the planner screen in the stack.
            if !newPath.isEmpty { planningHere = false }
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-autoQuickLoop") {
                planningHere = true
                return
            }
            #endif
            await workout.requestPermissions()
        }
    }
}

private struct RouteRow: View {
    var route: RunRoute
    var isNewest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isNewest {
                Text("FROM YOUR IPHONE").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.runlineLime)
            }
            Text(String(format: "%.2f mi", route.distanceMiles))
                .font(.system(.title3, design: .rounded).weight(.bold))
            Text("\(Int(route.elevationGainFeet.rounded())) ft · \(Format.count(route.trafficSignals, "signal"))")
                .font(.footnote)
                .foregroundStyle(Color.runlineMuted)
        }
        .padding(.vertical, 4)
    }
}

private struct RouteDetail: View {
    @Environment(WorkoutManager.self) private var workout
    var route: RunRoute

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                RouteMap(route: route, position: nil, heading: nil, follow: false)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                HStack {
                    Stat(value: String(format: "%.2f", route.distanceMiles), unit: "mi")
                    Stat(value: "\(Int(route.elevationGainFeet.rounded()))", unit: "ft up")
                    Stat(value: "\(route.trafficSignals + route.majorCrossings)", unit: "stops")
                }
                Button {
                    Task { await workout.start(route) }
                } label: {
                    Label(workout.phase == .starting ? "Starting…" : "Start run", systemImage: "figure.run")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .tint(.runlineLime)
                .foregroundStyle(Color.runlineCanvas)
                .disabled(workout.phase == .starting)
                #if DEBUG
                Button {
                    Task { await workout.start(route, replay: true) }
                } label: {
                    Label("Demo replay", systemImage: "play.circle").frame(maxWidth: .infinity)
                }
                Text("Replays a run along this route at 10× speed, with one wrong turn. Not saved to Health.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.runlineMuted)
                #endif
            }
        }
        .navigationTitle(route.name)
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-autoReplay") {
                try? await Task.sleep(for: .seconds(2))
                await workout.start(route, replay: true)
            }
        }
        #endif
    }
}

private struct Stat: View {
    var value: String
    var unit: String

    var body: some View {
        VStack(spacing: 0) {
            Text(value).font(.system(.headline, design: .rounded))
            Text(unit).font(.system(size: 11)).foregroundStyle(Color.runlineMuted)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Run

private struct RunPager: View {
    @Environment(WorkoutManager.self) private var workout
    @State private var page = 1

    var body: some View {
        TabView(selection: $page) {
            ControlsPage().tag(0)
            MetricsPage().tag(1)
            if let route = workout.route {
                RouteMap(route: route, position: workout.position, heading: workout.heading, follow: true)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) { OffRouteBanner() }
                    .tag(2)
            }
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: workout.isOffRoute) { _, off in
            // Leaving the route is when the map matters most.
            if off { withAnimation { page = 2 } }
        }
    }
}

private struct MetricsPage: View {
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 2) {
                OffRouteBanner()
                HStack {
                    if workout.isReplay {
                        Text("REPLAY").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color.runlineCanvas)
                            .padding(.horizontal, 5).background(Color.runlineLime, in: Capsule())
                    }
                    if workout.phase == .paused {
                        Text("PAUSED").font(.system(size: 11, weight: .heavy)).foregroundStyle(.yellow)
                    }
                }
                Text(Format.duration(workout.elapsed(at: context.date)))
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.runlineLime)
                Metric(value: String(format: "%.2f", workout.distanceMeters / Geo.metersPerMile), unit: "MI")
                Metric(value: Format.pace(secondsPerMile: workout.currentPace), unit: "/MI")
                if let remaining = workout.remainingMeters {
                    Text(workout.completedRoute ? "Route complete" : String(format: "%.2f mi to go", remaining / Geo.metersPerMile))
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(workout.completedRoute ? Color.runlineLime : Color.runlineMuted)
                }
                if let bpm = workout.heartRate {
                    Label("\(Int(bpm))", systemImage: "heart.fill").font(.footnote).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Metric: View {
    var value: String
    var unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: 28, weight: .medium, design: .rounded).monospacedDigit())
            Text(unit).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.runlineMuted)
        }
    }
}

private struct OffRouteBanner: View {
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        if workout.isOffRoute {
            Label(workout.offset.map { "Off route · \(Int($0)) m" } ?? "Off route", systemImage: "arrow.uturn.left")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.runlineWarning, in: Capsule())
                .transition(.scale.combined(with: .opacity))
        }
    }
}

private struct ControlsPage: View {
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack {
                    Button {
                        workout.end()
                    } label: {
                        Image(systemName: "xmark").font(.title2)
                    }
                    .tint(.red)
                    .disabled(workout.phase == .ending)
                    Text("End").font(.footnote)
                }
                VStack {
                    Button {
                        workout.phase == .paused ? workout.resume() : workout.pause()
                    } label: {
                        Image(systemName: workout.phase == .paused ? "play.fill" : "pause.fill").font(.title2)
                    }
                    .tint(.yellow)
                    Text(workout.phase == .paused ? "Resume" : "Pause").font(.footnote)
                }
            }
            if workout.phase == .ending { ProgressView("Saving…") }
        }
    }
}

// MARK: - Summary

private struct SummaryView: View {
    @Environment(WorkoutManager.self) private var workout

    var body: some View {
        ScrollView {
            if let summary = workout.summary {
                VStack(alignment: .leading, spacing: 6) {
                    Text(summary.completedRoute ? "Route complete" : "Run finished")
                        .font(.headline)
                        .foregroundStyle(Color.runlineLime)
                    Metric(value: String(format: "%.2f", summary.distanceMeters / Geo.metersPerMile), unit: "MI")
                    Metric(value: Format.duration(summary.elapsed), unit: "TIME")
                    let miles = summary.distanceMeters / Geo.metersPerMile
                    Metric(value: Format.pace(secondsPerMile: miles > 0.05 ? summary.elapsed / miles : nil), unit: "/MI AVG")
                    Group {
                        if summary.isReplay {
                            Label("Replay. Not saved to Health.", systemImage: "play.circle")
                        } else if summary.savedToHealth {
                            Label("Saved to Health with your route.", systemImage: "heart.text.square.fill")
                        } else {
                            Label("Couldn't save to Health. \(summary.saveError ?? "")", systemImage: "exclamationmark.triangle")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.runlineMuted)
                    Button("Done") { workout.reset() }
                        .tint(.runlineLime)
                        .padding(.top, 6)
                }
            }
        }
    }
}

// MARK: - Map

struct RouteMap: View {
    var route: RunRoute
    var position: GeoPoint?
    var heading: Double?
    var follow: Bool
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera, interactionModes: follow ? [.zoom] : []) {
            MapPolyline(coordinates: route.points.map(\.clCoordinate))
                .stroke(Color.runlineLime, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let first = route.points.first {
                Annotation("Start", coordinate: first.clCoordinate) {
                    Circle().fill(Color.runlineCanvas).stroke(Color.runlineLime, lineWidth: 2).frame(width: 10, height: 10)
                }
                .annotationTitles(.hidden)
            }
            if let position {
                Annotation("You", coordinate: position.clCoordinate) {
                    ZStack {
                        Circle().fill(.blue).frame(width: 14, height: 14)
                        Circle().stroke(.white, lineWidth: 2.5).frame(width: 14, height: 14)
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .onAppear { reframe() }
        .onChange(of: position) { if follow { reframe() } }
    }

    private func reframe() {
        if follow, let position {
            camera = .camera(MapCamera(centerCoordinate: position.clCoordinate, distance: 500, heading: heading ?? 0))
        } else if route.points.count > 1 {
            let rect = MKPolyline(coordinates: route.points.map(\.clCoordinate), count: route.points.count).boundingMapRect
            camera = .rect(rect.insetBy(dx: -rect.width * 0.15 - 100, dy: -rect.height * 0.15 - 100))
        }
    }
}
