import SwiftUI

@main
struct StageDopePhoneApp: App {
    @StateObject private var store = DataStore.shared
    private let debouncer = Debouncer(delay: 0.8)

    init() {
        DataStore.shared.migrateRifles()   // first run with the Rifles list: collect rifles from matches
        SyncManager.shared.start()
        let d = debouncer
        DataStore.shared.onChange = { payload in
            d.run { SyncManager.shared.push(payload) }
        }
    }

    var body: some Scene {
        WindowGroup {
            MatchesView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(PhoneTheme.accent)
        }
    }
}

/// Coalesces rapid edits (typing) into one watch update.
@MainActor
final class Debouncer {
    private let delay: TimeInterval
    private var task: Task<Void, Never>?

    init(delay: TimeInterval) { self.delay = delay }

    func run(_ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            action()
        }
    }
}

enum PhoneTheme {
    static let accent = Color(red: 1.00, green: 0.72, blue: 0.20)
    static let elevation = Color(red: 0.35, green: 0.95, blue: 0.45)
    static let windage = Color(red: 0.30, green: 0.80, blue: 1.00)
}
