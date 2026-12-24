import Foundation
import WatchKit

/// One shared extended runtime session for the whole app. An app can only run one
/// session at a time, so the stage timer and the Calypso wind link both ask for it
/// here instead of starting their own (a second start would knock the first out).
/// A session can only start while the app is on screen; it then keeps the app
/// running with the wrist down until every holder lets go or it expires (~1 h).
@MainActor
final class RuntimeKeeper: NSObject {
    static let shared = RuntimeKeeper()

    private var holders = Set<String>()
    private var session: WKExtendedRuntimeSession?

    func acquire(_ holder: String) {
        holders.insert(holder)
        startIfNeeded()
    }

    func release(_ holder: String) {
        holders.remove(holder)
        if holders.isEmpty {
            session?.invalidate()
            session = nil
        }
    }

    /// Call when the app comes back on screen: restarts an expired session if someone still wants it.
    func resume() { startIfNeeded() }

    private func startIfNeeded() {
        guard !holders.isEmpty else { return }
        if let s = session, s.state == .running || s.state == .scheduled || s.state == .notStarted { return }
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        s.start()
        session = s
    }
}

extension RuntimeKeeper: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in
            if self.session === extendedRuntimeSession { self.session = nil }
        }
    }
}
