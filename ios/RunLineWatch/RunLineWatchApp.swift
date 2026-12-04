import CoreLocation
import SwiftUI

@main
struct RunLineWatchApp: App {
    @State private var store = WatchRouteStore()
    @State private var workout = WorkoutManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(store)
                .environment(workout)
                .tint(.runlineLime)
                .task { store.activate() }
        }
    }
}

extension Color {
    static let runlineLime = Color(red: 0xD9 / 255, green: 0xF9 / 255, blue: 0x77 / 255)
    static let runlineCanvas = Color(red: 0x10 / 255, green: 0x17 / 255, blue: 0x13 / 255)
    static let runlineMuted = Color(red: 0xA6 / 255, green: 0xB2 / 255, blue: 0xA8 / 255)
    static let runlineWarning = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x6B / 255)
}

extension GeoPoint {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

