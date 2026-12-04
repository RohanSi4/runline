import SwiftUI

struct PlannerSheet: View {
    @Environment(PlannerModel.self) private var planner
    @Binding var detent: PresentationDetent

    var body: some View {
        NavigationStack {
            Group {
                if planner.hasResults {
                    ResultsPanel()
                } else {
                    PlanPanel()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .onChange(of: planner.hasResults) { _, hasResults in
            if hasResults { detent = .medium }
        }
    }
}

// MARK: - Plan

private struct PlanPanel: View {
    @Environment(PlannerModel.self) private var planner
    @State private var searching: PlannerModel.Endpoint?

    var body: some View {
        @Bindable var planner = planner
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GenerateButton()

                Picker("Route type", selection: $planner.mode) {
                    Label("Loop", systemImage: "arrow.triangle.2.circlepath").tag(RouteMode.loop)
                    Label("Start → finish", systemImage: "point.topleft.down.to.point.bottomright.curvepath").tag(RouteMode.pointToPoint)
                }
                .pickerStyle(.segmented)

                EndpointRow(title: planner.mode == .loop ? "Start and finish" : "Start", label: planner.startLabel,
                            isSet: planner.start != nil, isActive: planner.mode == .pointToPoint && planner.tapSets == .start,
                            showsLocate: true, onSearch: { searching = .start }, onActivate: { planner.tapSets = .start })
                if planner.mode == .pointToPoint {
                    EndpointRow(title: "Finish", label: planner.finishLabel, isSet: planner.finish != nil,
                                isActive: planner.tapSets == .finish, showsLocate: false,
                                onSearch: { searching = .finish }, onActivate: { planner.tapSets = .finish })
                    Text("Tap the map to set the highlighted point. Start → finish works in Charlottesville.")
                        .font(.footnote).foregroundStyle(Color.runlineMuted)
                } else {
                    Text("Or tap the map to start somewhere else.")
                        .font(.footnote).foregroundStyle(Color.runlineMuted)
                    DistancePicker(distance: $planner.distance)
                }

                FieldGroup("Surface") {
                    Picker("Surface", selection: $planner.surface) {
                        ForEach(Surface.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if planner.mode == .loop {
                    FieldGroup("Hills") {
                        Picker("Hills", selection: $planner.elevation) {
                            ForEach(Elevation.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    FieldGroup("Better starts within a drive") {
                        Picker("Drive", selection: $planner.driveRadius) {
                            Text("Here").tag(0)
                            Text("1 mi").tag(1)
                            Text("3 mi").tag(3)
                            Text("5 mi").tag(5)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .padding(20)
        }
        .sheet(item: $searching) { endpoint in
            PlaceSearchView { place in
                planner.set(endpoint, to: place.point, label: place.name)
                searching = nil
            }
            .presentationDetents([.large])
        }
    }
}

extension PlannerModel.Endpoint: Identifiable {
    var id: Self { self }
}

private struct FieldGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.runlineMuted)
            content
        }
    }
}

private struct GenerateButton: View {
    @Environment(PlannerModel.self) private var planner

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                planner.generate()
            } label: {
                HStack {
                    if planner.isLoading {
                        ProgressView().tint(Color.runlineCanvas)
                        Text("Finding routes…")
                    } else {
                        Text(planner.mode == .loop ? "Find \(PlannerModel.milesText(planner.distance)) mi loops" : "Find routes")
                        Image(systemName: "arrow.right")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .foregroundStyle(Color.runlineCanvas)
            .disabled(!planner.canGenerate)
            .sensoryFeedback(.impact, trigger: planner.isLoading) { _, loading in loading }

            if planner.isLoading {
                Button("Cancel", role: .cancel) { planner.cancel() }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
            }
            if let error = planner.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.runlineError)
            }
        }
    }
}

private struct EndpointRow: View {
    @Environment(PlannerModel.self) private var planner
    var title: String
    var label: String
    var isSet: Bool
    var isActive: Bool
    var showsLocate: Bool
    var onSearch: () -> Void
    var onActivate: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onActivate) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.runlineMuted)
                    Text(label).font(.body.weight(.medium)).foregroundStyle(isSet ? .primary : Color.runlineMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if showsLocate {
                Button {
                    Task { await planner.useCurrentLocation() }
                } label: {
                    if planner.isLocating { ProgressView() } else { Image(systemName: "location.fill") }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Use my location")
            }
            Button(action: onSearch) { Image(systemName: "magnifyingglass") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Search for a place")
        }
        .padding(12)
        .background(Color.runlineRaised.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isActive ? Color.runlineLime : .clear, lineWidth: 1.5))
    }
}

private struct DistancePicker: View {
    @Binding var distance: Double
    private let quick: [Double] = [3, 5, 8, 12]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DISTANCE").font(.caption.weight(.semibold)).foregroundStyle(Color.runlineMuted)
            HStack(alignment: .firstTextBaseline) {
                Text(PlannerModel.milesText(distance))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .contentTransition(.numericText(value: distance))
                Text("miles").foregroundStyle(Color.runlineMuted)
                Spacer()
                Stepper("Distance", value: $distance, in: 1...30, step: 0.5)
                    .labelsHidden()
            }
            HStack {
                ForEach(quick, id: \.self) { value in
                    Button(PlannerModel.milesText(value)) {
                        withAnimation(.snappy) { distance = value }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(distance == value ? .runlineLime : .gray)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: distance)
    }
}

// MARK: - Results

private struct ResultsPanel: View {
    @Environment(PlannerModel.self) private var planner

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(planner.options.count) route\(planner.options.count == 1 ? "" : "s")")
                            .font(.title2.weight(.bold))
                        Text(planner.summary).font(.subheadline).foregroundStyle(Color.runlineMuted)
                    }
                    Spacer()
                    Button("Edit", systemImage: "slider.horizontal.3") { planner.editPlan() }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(planner.options.enumerated()), id: \.element.id) { index, option in
                            RouteCard(index: index, option: option, isSelected: option.id == planner.selected?.id)
                                .onTapGesture { withAnimation(.snappy) { planner.select(option) } }
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: planner.selectedID)

                if let warning = planner.response?.warnings.first {
                    Label(warning, systemImage: "info.circle").font(.footnote).foregroundStyle(Color.runlineMuted)
                }

                if let selected = planner.selected {
                    RouteActions(option: selected)
                    RankBreakdown(option: selected)
                }
            }
            .padding(20)
        }
    }
}

private struct RouteCard: View {
    @Environment(PlannerModel.self) private var planner
    var index: Int
    var option: RouteOption
    var isSelected: Bool

    var body: some View {
        let m = option.metrics
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Option \(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(Color.runlineMuted)
                Spacer()
                if index == 0 { Text("BEST").font(.caption2.weight(.heavy)).foregroundStyle(Color.runlineLime) }
            }
            Text(String(format: "%.2f mi", m.distanceMiles))
                .font(.system(.title, design: .rounded).weight(.bold))
            if let target = planner.target {
                Text(Format.offTarget(m.distanceMiles, target: target)).font(.caption).foregroundStyle(Color.runlineMuted)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow { Image(systemName: "mountain.2"); Text(m.hasElevation ? "\(Int(m.elevationGainFeet.rounded())) ft" : "–") }
                GridRow { Image(systemName: "light.beacon.max"); Text(Format.count(m.trafficSignalEvents, "signal")) }
                GridRow { Image(systemName: "road.lanes"); Text(Format.count(m.majorCrossingEvents, "crossing")) }
                GridRow { Image(systemName: "leaf"); Text("\(Int((m.trailFraction * 100).rounded()))% trail") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if m.drivesToStart, let start = m.start {
                Label(String(format: "%@ · %.1f mi drive", start.label, start.driveDistanceMiles), systemImage: "car.fill")
                    .font(.caption)
                    .foregroundStyle(Color.runlineLime)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(width: 190, alignment: .leading)
        .background(Color.runlineRaised, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(isSelected ? Color.runlineLime : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RouteActions: View {
    @Environment(PlannerModel.self) private var planner
    @Environment(PhoneWatchLink.self) private var watch
    var option: RouteOption

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                watch.send(planner.runRoute(for: option))
            } label: {
                Label(sendTitle, systemImage: "applewatch.radiowaves.left.and.right")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .foregroundStyle(Color.runlineCanvas)
            .sensoryFeedback(.success, trigger: watch.status) { _, status in status == .delivered || status == .queued }

            if let note = statusNote {
                Text(note.text).font(.footnote).foregroundStyle(note.isError ? Color.runlineError : Color.runlineMuted)
            }

            HStack(spacing: 10) {
                ShareLink(item: RouteShareLink.url(for: option.metrics, points: option.coordinates),
                          subject: Text("A RunLine route"),
                          message: Text(String(format: "%.1f mi on RunLine", option.metrics.distanceMiles))) {
                    Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                if let file = planner.gpxFile(for: option) {
                    ShareLink(item: file) {
                        Label("GPX", systemImage: "arrow.down.doc").frame(maxWidth: .infinity)
                    }
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .onChange(of: option.id) { watch.reset() }
    }

    private var sendTitle: String {
        switch watch.status {
        case .sending: "Sending…"
        case .delivered: "On your watch"
        case .queued: "Sent to Watch"
        default: "Send to Watch"
        }
    }

    private var statusNote: (text: String, isError: Bool)? {
        switch watch.status {
        case .delivered: ("Open RunLine on your watch and tap Start.", false)
        case .queued: ("It will be on your watch the next time RunLine opens there.", false)
        case .failed(let message): (message, true)
        default: nil
        }
    }
}

private struct RankBreakdown: View {
    @Environment(PlannerModel.self) private var planner
    var option: RouteOption

    var body: some View {
        let parts = ScorePart.parts(for: option.metrics, target: planner.target)
        if !parts.isEmpty, let score = option.metrics.score {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(parts) { part in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(part.label).font(.subheadline)
                                Text(part.measure).font(.caption).foregroundStyle(Color.runlineMuted)
                            }
                            Spacer()
                            Text(String(format: "%.2f", part.points)).font(.subheadline.monospacedDigit().weight(.semibold))
                        }
                    }
                    Text("Points per factor; lower ranks higher. Routes close to your distance come first, then routes that don't double back.")
                        .font(.caption)
                        .foregroundStyle(Color.runlineMuted)
                }
                .padding(.top, 8)
            } label: {
                HStack {
                    Text("Why this rank").font(.headline)
                    Spacer()
                    Text(String(format: "score %.2f", score)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.runlineMuted)
                }
            }
            .padding(14)
            .background(Color.runlineRaised.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
