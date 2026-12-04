import Foundation
import Observation
import WatchConnectivity

/// Sends the chosen route to the watch.
///
/// Three channels, because each covers a gap in the others: `sendMessage`
/// is instant but only while the watch app is open, `transferUserInfo`
/// queues and survives the watch being asleep, and the application context
/// means a watch app opened later still finds the latest route.
@MainActor @Observable
final class PhoneWatchLink: NSObject {
    enum Status: Equatable {
        case idle, sending, delivered, queued
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var isPaired = false
    private(set) var isAppInstalled = false
    private(set) var isReachable = false

    var isSupported: Bool { WCSession.isSupported() }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ route: RunRoute) {
        guard WCSession.isSupported() else { status = .failed("This iPhone has no Apple Watch link."); return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            activate()
            status = .failed("Connecting to your watch. Try again in a moment.")
            return
        }
        guard session.isPaired else { status = .failed("No Apple Watch is paired with this iPhone."); return }
        guard session.isWatchAppInstalled else { status = .failed("Install RunLine on your watch first."); return }
        let data: Data
        do { data = try route.data() } catch { status = .failed("Could not package that route."); return }
        let payload: [String: Any] = ["route": data]
        status = .sending
        try? session.updateApplicationContext(payload)
        if session.isReachable {
            session.sendMessage(payload, replyHandler: { _ in
                Task { @MainActor in self.status = .delivered }
            }, errorHandler: { _ in
                WCSession.default.transferUserInfo(["route": data])
                Task { @MainActor in self.status = .queued }
            })
        } else {
            session.transferUserInfo(payload)
            status = .queued
        }
    }

    func reset() { status = .idle }

    private func refresh(_ state: SessionState) {
        isPaired = state.paired
        isAppInstalled = state.installed
        isReachable = state.reachable
    }
}

struct SessionState: Sendable {
    var paired: Bool
    var installed: Bool
    var reachable: Bool

    init(_ session: WCSession) {
        paired = session.isPaired
        installed = session.isWatchAppInstalled
        reachable = session.isReachable
    }
}

extension PhoneWatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let state = SessionState(session)
        Task { @MainActor in self.refresh(state) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // A different watch was paired; reconnect to it.
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let state = SessionState(session)
        Task { @MainActor in self.refresh(state) }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let state = SessionState(session)
        Task { @MainActor in self.refresh(state) }
    }
}
