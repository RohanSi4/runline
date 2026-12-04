import HealthKit
import SwiftUI

@main
struct RunLineApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var planner = PlannerModel()
    @State private var watch = PhoneWatchLink()

    var body: some Scene {
        WindowGroup {
            PlannerScreen()
                .environment(planner)
                .environment(watch)
                .preferredColorScheme(.dark)
                .tint(.runlineLime)
                .task { watch.activate() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// When the watch asks for Health access, iOS may show the prompt here.
    func applicationShouldRequestHealthAuthorization(_ application: UIApplication) {
        HKHealthStore().handleAuthorizationForExtension { _, _ in }
    }
}

extension Color {
    static let runlineCanvas = Color(red: 0x10 / 255, green: 0x17 / 255, blue: 0x13 / 255)
    static let runlinePanel = Color(red: 0x15 / 255, green: 0x1E / 255, blue: 0x19 / 255)
    static let runlineRaised = Color(red: 0x1C / 255, green: 0x27 / 255, blue: 0x20 / 255)
    static let runlineLime = Color(red: 0xD9 / 255, green: 0xF9 / 255, blue: 0x77 / 255)
    static let runlineMuted = Color(red: 0xA6 / 255, green: 0xB2 / 255, blue: 0xA8 / 255)
    static let runlineError = Color(red: 0xFF / 255, green: 0xB2 / 255, blue: 0x9F / 255)
}
