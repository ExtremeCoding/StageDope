import Foundation
import Combine

/// Holds the matches/stages on either device and persists them as JSON.
/// The phone is the editor; the watch receives copies over WatchConnectivity.
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published var payload: SyncPayload {
        didSet {
            guard payload != oldValue else { return }
            save()
            onChange?(payload)
        }
    }

    /// Set by the sync layer on the phone so edits go to the watch.
    var onChange: (@MainActor (SyncPayload) -> Void)?

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stagedope.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: url),
           let p = try? Self.decoder.decode(SyncPayload.self, from: data) {
            payload = p
        } else {
            payload = SyncPayload()
        }
    }

    var activeMatch: Match? {
        if let id = payload.activeMatchID, let m = payload.matches.first(where: { $0.id == id }) { return m }
        return payload.matches.first
    }

    /// Replace everything with what the phone sent (watch side). Does not echo back.
    func applyRemote(_ p: SyncPayload) {
        let cb = onChange
        onChange = nil
        if p.updated >= payload.updated || payload.matches.isEmpty { payload = p }
        onChange = cb
    }

    func index(of matchID: UUID) -> Int? {
        payload.matches.firstIndex { $0.id == matchID }
    }

    private func save() {
        do {
            try Self.encoder.encode(payload).write(to: url, options: .atomic)
        } catch {
            print("StageDope save failed: \(error)")
        }
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
