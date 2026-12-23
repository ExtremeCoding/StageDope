import Foundation
import WatchConnectivity

/// Phone → watch sync over WatchConnectivity.
/// The phone pushes the whole payload as application context (latest state wins,
/// delivered even when the watch app isn't running). Large payloads go as a file.
/// The watch can ask for a fresh copy when the phone is reachable.
final class SyncManager: NSObject, WCSessionDelegate {
    static let shared = SyncManager()

    private static let contextKey = "payload"
    private static let requestKey = "request"
    private static let maxContextBytes = 60_000

    /// Watch: last time data arrived from the phone. Phone: last time data was sent.
    @MainActor static var lastSync: Date? {
        get { UserDefaults.standard.object(forKey: "lastSync") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "lastSync") }
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Phone side

    #if os(iOS)
    @MainActor
    func push(_ payload: SyncPayload) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        var p = payload
        p.updated = Date()
        guard let data = try? DataStore.encoder.encode(p) else { return }
        do {
            if data.count <= Self.maxContextBytes {
                try session.updateApplicationContext([Self.contextKey: data])
            } else {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("stagedope-\(UUID().uuidString).json")
                try data.write(to: url)
                session.transferFile(url, metadata: nil)
            }
            Self.lastSync = Date()
        } catch {
            print("StageDope sync failed: \(error)")
        }
    }

    var watchStatus: String {
        let s = WCSession.default
        guard WCSession.isSupported() else { return "Watch not supported" }
        if s.activationState != .activated { return "Connecting…" }
        if !s.isPaired { return "No Apple Watch paired" }
        if !s.isWatchAppInstalled { return "StageDope not installed on watch" }
        return s.isReachable ? "Watch connected" : "Watch will update when nearby"
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        guard message[Self.requestKey] != nil else { replyHandler([:]); return }
        Task { @MainActor in
            var p = DataStore.shared.payload
            p.updated = Date()
            let data = (try? DataStore.encoder.encode(p)) ?? Data()
            replyHandler([Self.contextKey: data])
        }
    }
    #endif

    // MARK: Watch side

    #if os(watchOS)
    /// Ask the phone for the latest data (only works while it's reachable).
    func requestSync() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([Self.requestKey: true], replyHandler: { [weak self] reply in
            self?.receive(reply[Self.contextKey] as? Data)
        }, errorHandler: { print("StageDope sync request failed: \($0)") })
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext[Self.contextKey] as? Data)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        receive(try? Data(contentsOf: file.fileURL))
    }

    private func receive(_ data: Data?) {
        guard let data, let p = try? DataStore.decoder.decode(SyncPayload.self, from: data) else { return }
        Task { @MainActor in
            DataStore.shared.applyRemote(p)
            Self.lastSync = Date()
        }
    }
    #endif

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        #if os(watchOS)
        if activationState == .activated {
            receive(session.receivedApplicationContext[Self.contextKey] as? Data)
            requestSync()
        }
        #else
        if activationState == .activated {
            Task { @MainActor in self.push(DataStore.shared.payload) }
        }
        #endif
    }
}
