import SwiftUI

struct MatchesView: View {
    @EnvironmentObject var store: DataStore
    @State private var showSettings = false
    @State private var status = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($store.payload.matches) { $match in
                        NavigationLink {
                            MatchEditor(match: $match)
                        } label: {
                            MatchRow(match: match, active: match.id == store.activeMatch?.id)
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                store.payload.activeMatchID = match.id
                            } label: {
                                Label("On Watch", systemImage: "applewatch")
                            }
                            .tint(PhoneTheme.accent)
                        }
                        .contextMenu {
                            Button("Show on Watch", systemImage: "applewatch") {
                                store.payload.activeMatchID = match.id
                            }
                            Button("Duplicate", systemImage: "plus.square.on.square") {
                                duplicate(match)
                            }
                        }
                    }
                    .onDelete { store.payload.matches.remove(atOffsets: $0) }
                    .onMove { store.payload.matches.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Matches")
                } footer: {
                    Text("The starred match is the one shown on the watch. Swipe right on a match to choose it.")
                }

                Section {
                    NavigationLink {
                        RiflesView()
                    } label: {
                        LabeledContent {
                            Text("\(store.rifles.count)")
                        } label: {
                            Label("Rifles", systemImage: "scope")
                        }
                    }
                }

                Section {
                    HStack {
                        Image(systemName: "applewatch")
                        Text(status)
                        Spacer()
                        Button("Sync Now") {
                            SyncManager.shared.push(store.payload)
                            status = SyncManager.shared.watchStatus
                        }
                    }
                    .font(.footnote)
                }
            }
            .navigationTitle("StageDope")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    EditButton()
                    Button { addMatch() } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onAppear { status = SyncManager.shared.watchStatus }
            .overlay {
                if store.payload.matches.isEmpty {
                    ContentUnavailableView {
                        Label("No Matches", systemImage: "scope")
                    } description: {
                        Text("Add a match, then its stages, targets and dope. It shows up on your watch automatically.")
                    } actions: {
                        Button("Add Match") { addMatch() }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private func addMatch() {
        var m = Match()
        m.stages = [Stage(number: 1, name: "", timer: store.payload.defaultTimer)]
        // Start with the rifle of the match on the watch, else the first saved rifle.
        let current = store.activeMatch?.rifle.libraryID.flatMap { store.rifle($0) }
        if let r = current ?? store.rifles.first {
            m.rifle = r
            if let u = r.units { m.units = u }
        }
        store.payload.matches.insert(m, at: 0)
        if store.payload.activeMatchID == nil { store.payload.activeMatchID = m.id }
    }

    private func duplicate(_ m: Match) {
        var copy = m
        copy.id = UUID()
        copy.name += " copy"
        copy.stages = m.stages.map { s in
            var s = s
            s.id = UUID()
            s.targets = s.targets.map { var t = $0; t.id = UUID(); return t }
            return s
        }
        if m.rifle.libraryID == nil {   // a saved rifle stays shared; a this-match-only one is copied
            copy.rifle.dope = m.rifle.dope.map { var r = $0; r.id = UUID(); return r }
        }
        store.payload.matches.insert(copy, at: 0)
    }
}

struct MatchRow: View {
    let match: Match
    let active: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.name).font(.headline)
                Text("\(match.date.formatted(date: .abbreviated, time: .omitted)) · \(match.stages.count) stages"
                     + (match.location.isEmpty ? "" : " · \(match.location)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if active {
                Image(systemName: "star.fill").foregroundStyle(PhoneTheme.accent)
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: DataStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TimerSettingsEditor(settings: $store.payload.defaultTimer)
                } header: {
                    Text("Default stage timer")
                } footer: {
                    Text("New stages and the watch's Quick Timer start with these settings.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
