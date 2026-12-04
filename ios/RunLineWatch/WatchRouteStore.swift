import Foundation
import Observation
import WatchConnectivity
import WatchKit

/// Routes sent from the phone, newest first, kept on the watch so a run can
/// start without the phone nearby.
@MainActor @Observable
final class WatchRouteStore: NSObject {
    private(set) var routes: [RunRoute] = []
    /// Set when a route arrives while the app is open, for a banner.
    var justArrived: RunRoute?

    @ObservationIgnored private let limit = 5
    @ObservationIgnored private let file: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "routes.json")
    }()

    var latest: RunRoute? { routes.first }

    override init() {
        super.init()
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([RunRoute].self, from: data) {
            routes = saved
        }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func add(_ route: RunRoute, announce: Bool) {
        guard !routes.contains(where: { $0.id == route.id }) else { return }
        routes.insert(route, at: 0)
        routes = Array(routes.prefix(limit))
        save()
        if announce {
            justArrived = route
            WKInterfaceDevice.current().play(.notification)
        }
    }

    func remove(_ route: RunRoute) {
        routes.removeAll { $0.id == route.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(routes) {
            try? data.write(to: file, options: .atomic)
        }
    }

    fileprivate func receive(_ payload: [String: Any], announce: Bool) {
        guard let data = payload["route"] as? Data, let route = try? RunRoute.from(data) else { return }
        add(route, announce: announce)
    }
}

extension WatchRouteStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard let data = session.receivedApplicationContext["route"] as? Data else { return }
        Task { @MainActor in self.receive(["route": data], announce: false) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let data = message["route"] as? Data
        replyHandler(["received": data != nil])
        guard let data else { return }
        Task { @MainActor in self.receive(["route": data], announce: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["route"] as? Data else { return }
        Task { @MainActor in self.receive(["route": data], announce: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context["route"] as? Data else { return }
        Task { @MainActor in self.receive(["route": data], announce: true) }
    }
}
