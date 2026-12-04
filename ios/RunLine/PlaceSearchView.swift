import MapKit
import SwiftUI

struct Place {
    var name: String
    var point: GeoPoint
}

/// Apple Maps place search: on-device suggestions, no geocoding rate limits.
struct PlaceSearchView: View {
    var onPick: (Place) -> Void
    @State private var search = PlaceCompleter()
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Text(error).foregroundStyle(Color.runlineError)
                }
                ForEach(search.results, id: \.self) { result in
                    Button {
                        Task { await pick(result) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title).foregroundStyle(.primary)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .overlay {
                if search.query.isEmpty {
                    ContentUnavailableView("Search for a start", systemImage: "magnifyingglass",
                                           description: Text("A park, a street, a landmark."))
                }
            }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Street or place")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func pick(_ completion: MKLocalSearchCompletion) async {
        do {
            let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start()
            guard let item = response.mapItems.first else {
                error = "Couldn't find that place."
                return
            }
            let coordinate = item.location.coordinate
            onPick(Place(name: completion.title, point: GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)))
        } catch {
            self.error = "Couldn't find that place."
        }
    }
}

@MainActor @Observable
final class PlaceCompleter: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    var query = "" {
        didSet { completer.queryFragment = query }
    }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // MKLocalSearchCompleter calls its delegate on the main thread.
        MainActor.assumeIsolated { self.results = self.completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { self.results = [] }
    }
}
