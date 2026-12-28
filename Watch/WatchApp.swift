import SwiftUI

@main
struct StageDopeWatchApp: App {
    @StateObject private var store = DataStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() { SyncManager.shared.start() }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        SyncManager.shared.requestSync()
                        EnvironmentManager.shared.refreshWeatherIfStale()
                        CalypsoManager.shared.resume()
                        RuntimeKeeper.shared.resume()
                    }
                }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var store: DataStore
    @ObservedObject var env = EnvironmentManager.shared
    @State private var page = 0

    var body: some View {
        NavigationStack {
            TabView(selection: $page) {
                StagesList().tag(0)
                if let match = store.activeMatch {
                    if match.rifle.ballistics != nil {
                        LiveDopePage(match: match, isActive: page == 1).tag(1)
                    }
                    RangeCardPage(match: match).tag(2)
                }
                EnvironmentPage().tag(3)
            }
            .tabViewStyle(.page)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case let .stage(mid, sid):
                    if let m = store.payload.matches.first(where: { $0.id == mid }),
                       let s = m.stages.first(where: { $0.id == sid }) {
                        StageView(match: m, stage: s)
                    }
                case .quickTimer:
                    QuickTimerView(defaults: store.payload.defaultTimer)
                case .matches:
                    MatchPickerView()
                case .shotTest:
                    ShotTestView()
                }
            }
        }
        .onAppear {
            env.start()
            CalypsoManager.shared.resume()
        }
    }
}

struct StagesList: View {
    @EnvironmentObject var store: DataStore

    var body: some View {
        List {
            if let match = store.activeMatch {
                Section {
                    ForEach(match.stages) { stage in
                        NavigationLink(value: Route.stage(match.id, stage.id)) {
                            StageRow(stage: stage)
                        }
                    }
                    if match.stages.isEmpty {
                        Text("No stages yet").foregroundStyle(.secondary)
                    }
                } header: {
                    Text(match.name)
                }
            } else {
                Text("Build matches and dope cards in the StageDope app on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            NavigationLink(value: Route.quickTimer) {
                Label("Quick Timer", systemImage: "stopwatch")
            }

            NavigationLink(value: Route.shotTest) {
                Label("Shot Detect", systemImage: "waveform")
            }

            if store.payload.matches.count > 1 {
                NavigationLink(value: Route.matches) {
                    Label("Matches", systemImage: "list.bullet")
                }
            }

            if let last = SyncManager.lastSync {
                Text("Synced \(last.formatted(.relative(presentation: .named)))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("StageDope")
    }
}

enum Route: Hashable {
    case stage(UUID, UUID)
    case quickTimer
    case matches
    case shotTest
}

struct StageRow: View {
    let stage: Stage

    var body: some View {
        HStack {
            Text("\(stage.number)")
                .font(Theme.number(20))
                .foregroundStyle(Theme.wind)
                .frame(minWidth: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(stage.name.isEmpty ? "Stage \(stage.number)" : stage.name)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text("\(Fmt.clock(Double(stage.timer.parTime))) · \(stage.targets.count) tgt")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label)
            }
        }
    }
}

struct MatchPickerView: View {
    @EnvironmentObject var store: DataStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(store.payload.matches) { m in
            Button {
                // Local choice only; the phone's next sync sets it again.
                store.payload.activeMatchID = m.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(m.name).font(.headline)
                        Text(m.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if m.id == store.activeMatch?.id {
                        Image(systemName: "checkmark").foregroundStyle(Theme.elevation)
                    }
                }
            }
        }
        .navigationTitle("Matches")
    }
}

struct QuickTimerView: View {
    let defaults: TimerSettings
    @State private var par: Double = 90
    @StateObject private var timer = StageTimer()

    var body: some View {
        TimerPage(settings: { var s = defaults; s.parTime = Int(par); return s }(),
                  title: "Quick", parAdjust: $par, timer: timer)
            .onAppear { par = Double(defaults.parTime) }
    }
}
