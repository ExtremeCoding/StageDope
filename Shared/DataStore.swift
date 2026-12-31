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

    // MARK: Rifles

    var rifles: [RifleProfile] { payload.rifles ?? [] }

    func rifle(_ id: UUID) -> RifleProfile? { rifles.first { $0.libraryID == id } }

    /// Save a rifle in the list and copy it (and its units) into every match that uses it.
    func saveRifle(_ r: RifleProfile) {
        guard let id = r.libraryID else { return }
        var p = payload
        var lib = p.rifles ?? []
        if let i = lib.firstIndex(where: { $0.libraryID == id }) { lib[i] = r } else { lib.append(r) }
        p.rifles = lib
        for i in p.matches.indices where p.matches[i].rifle.libraryID == id {
            p.matches[i].rifle = r
            if let u = r.units { p.matches[i].units = u }
        }
        payload = p
    }

    @discardableResult
    func addRifle(units: UnitSettings = UnitSettings()) -> UUID {
        let id = UUID()
        saveRifle(RifleProfile(libraryID: id, units: units, name: "New Rifle"))
        return id
    }

    /// Remove from the list. Matches that used it keep their copy, as a this-match-only rifle.
    func deleteRifles(at offsets: IndexSet) {
        var p = payload
        var lib = p.rifles ?? []
        let gone = Set(offsets.compactMap { lib[$0].libraryID })
        lib.remove(atOffsets: offsets)
        p.rifles = lib
        for i in p.matches.indices where p.matches[i].rifle.libraryID.map(gone.contains) == true {
            p.matches[i].rifle.libraryID = nil
        }
        payload = p
    }

    func moveRifles(from: IndexSet, to: Int) {
        var lib = rifles
        lib.move(fromOffsets: from, toOffset: to)
        payload.rifles = lib
    }

    func matchCount(using id: UUID) -> Int {
        payload.matches.filter { $0.rifle.libraryID == id }.count
    }

    /// First launch with the Rifles list: build it from the rifles already typed into matches
    /// (one entry per distinct rifle) and link those matches to it. Phone only.
    func migrateRifles() {
        guard payload.rifles == nil else { return }
        var p = payload
        var lib: [RifleProfile] = []
        for i in p.matches.indices {
            var r = p.matches[i].rifle
            guard r.libraryID == nil, r != RifleProfile() else { continue }
            r.units = p.matches[i].units
            if let same = lib.first(where: { var a = $0; a.libraryID = nil; return a == r }) {
                p.matches[i].rifle = same
            } else {
                r.libraryID = UUID()
                lib.append(r)
                p.matches[i].rifle = r
            }
        }
        p.rifles = lib
        payload = p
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
