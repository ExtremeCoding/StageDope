import SwiftUI

// MARK: - Match

struct MatchEditor: View {
    @Binding var match: Match
    @EnvironmentObject var store: DataStore

    var body: some View {
        Form {
            Section("Match") {
                TextField("Name", text: $match.name)
                DatePicker("Date", selection: $match.date, displayedComponents: .date)
                TextField("Location", text: $match.location)
                Toggle("Show on Watch", isOn: Binding(
                    get: { store.activeMatch?.id == match.id },
                    set: { if $0 { store.payload.activeMatchID = match.id } }))
            }

            Section {
                Picker("Rifle", selection: Binding<UUID?>(
                    get: { savedRifle?.libraryID },
                    set: { pick($0) })) {
                    if savedRifle == nil {
                        Text(match.rifle == RifleProfile() ? "None" : "\(rifleName(match.rifle)) (this match only)")
                            .tag(UUID?.none)
                    }
                    ForEach(store.rifles, id: \.libraryID) { r in
                        Text(rifleName(r)).tag(r.libraryID)
                    }
                }
                if let id = savedRifle?.libraryID {
                    NavigationLink {
                        SavedRifleEditor(id: id)
                    } label: {
                        LabeledContent("Rifle & Dope Table", value: match.rifle.cartridge)
                    }
                } else {
                    NavigationLink {
                        RifleEditor(rifle: $match.rifle, matchUnits: match.units)
                    } label: {
                        LabeledContent("Rifle & Dope Table",
                                       value: match.rifle.name.isEmpty ? "\(match.rifle.dope.count) rows" : match.rifle.name)
                    }
                    if match.rifle != RifleProfile() {
                        Button("Save to Rifles", systemImage: "square.and.arrow.down") { saveToRifles() }
                    }
                }
            } header: {
                Text("Rifle")
            } footer: {
                if savedRifle != nil {
                    Text("Edits to this rifle update every match that uses it. Units come from the rifle.")
                } else if !store.rifles.isEmpty {
                    Text("Pick one of your saved rifles, or keep a rifle for this match only.")
                }
            }

            Section("Units") {
                if savedRifle != nil {
                    LabeledContent("Angular", value: match.units.angular.rawValue)
                    LabeledContent("Distance", value: match.units.distance.rawValue)
                    LabeledContent("Wind speed", value: match.units.wind.rawValue)
                } else {
                    UnitPickers(units: $match.units)
                }
            }

            Section {
                ForEach($match.stages) { $stage in
                    NavigationLink {
                        StageEditor(stage: $stage, units: match.units, rifle: match.rifle)
                    } label: {
                        HStack {
                            Text("\(stage.number)")
                                .font(.title3.bold().monospacedDigit())
                                .foregroundStyle(PhoneTheme.accent)
                                .frame(minWidth: 28)
                            VStack(alignment: .leading) {
                                Text(stage.name.isEmpty ? "Stage \(stage.number)" : stage.name)
                                Text("Par \(Fmt.clock(Double(stage.timer.parTime))) · \(stage.targets.count) targets")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contextMenu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(stage) }
                    }
                }
                .onDelete { match.stages.remove(atOffsets: $0); renumber() }
                .onMove { match.stages.move(fromOffsets: $0, toOffset: $1); renumber() }

                Button {
                    match.stages.append(Stage(number: match.stages.count + 1, timer: store.payload.defaultTimer))
                } label: {
                    Label("Add Stage", systemImage: "plus")
                }
            } header: {
                Text("Stages")
            }
        }
        .navigationTitle(match.name)
        .toolbar { EditButton() }
    }

    /// The saved rifle this match uses, if it still exists in the Rifles list.
    private var savedRifle: RifleProfile? {
        match.rifle.libraryID.flatMap { store.rifle($0) }
    }

    private func rifleName(_ r: RifleProfile) -> String {
        r.name.isEmpty ? (r.cartridge.isEmpty ? "Unnamed rifle" : r.cartridge) : r.name
    }

    private func pick(_ id: UUID?) {
        guard let id, let r = store.rifle(id) else { return }
        match.rifle = r
        if let u = r.units { match.units = u }
    }

    /// Turn this match's own rifle into a saved one (and link the match to it).
    private func saveToRifles() {
        var r = match.rifle
        r.libraryID = UUID()
        r.units = match.units
        if r.name.isEmpty { r.name = "Rifle" }
        match.rifle = r
        store.saveRifle(r)
    }

    private func renumber() {
        for i in match.stages.indices { match.stages[i].number = i + 1 }
    }

    private func duplicate(_ s: Stage) {
        var c = s
        c.id = UUID()
        c.targets = s.targets.map { var t = $0; t.id = UUID(); return t }
        if let i = match.stages.firstIndex(where: { $0.id == s.id }) {
            match.stages.insert(c, at: i + 1)
        } else {
            match.stages.append(c)
        }
        renumber()
    }
}

// MARK: - Stage

struct StageEditor: View {
    @Binding var stage: Stage
    let units: UnitSettings
    let rifle: RifleProfile

    var body: some View {
        Form {
            Section("Stage") {
                Stepper("Stage \(stage.number)", value: $stage.number, in: 1...99)
                TextField("Name (e.g. Barricade, Tank Trap)", text: $stage.name)
                NumberField("Round count", value: Binding(
                    get: { Double(stage.roundCount) }, set: { stage.roundCount = Int($0) }), decimals: false)
            }

            Section("Timer") {
                TimerSettingsEditor(settings: $stage.timer)
            }

            Section {
                WindEditor(wind: $stage.wind, units: units)
            } header: {
                Text("Stage wind call")
            }

            Section("Brief") {
                TextField("Positions, order of fire, props…", text: $stage.brief, axis: .vertical)
                    .lineLimit(3...10)
            }

            Section {
                ForEach($stage.targets) { $target in
                    let i = stage.targets.firstIndex { $0.id == target.id } ?? 0
                    NavigationLink {
                        TargetEditor(target: $target, index: i, units: units, rifle: rifle)
                    } label: {
                        TargetSummary(index: i, target: target, units: units, rifle: rifle, stageWind: stage.wind)
                    }
                }
                .onDelete { stage.targets.remove(atOffsets: $0) }
                .onMove { stage.targets.move(fromOffsets: $0, toOffset: $1) }

                Button {
                    var t = Target()
                    t.shots = 1
                    stage.targets.append(t)
                } label: {
                    Label("Add Target", systemImage: "plus")
                }
            } header: {
                Text("Dope card · \(units.angular.rawValue)")
            }
        }
        .navigationTitle(stage.name.isEmpty ? "Stage \(stage.number)" : stage.name)
        .toolbar { EditButton() }
    }
}

struct TargetSummary: View {
    let index: Int
    let target: Target
    let units: UnitSettings
    let rifle: RifleProfile
    let stageWind: WindCall

    var body: some View {
        let d = DopeCalc.dope(for: target, wind: (target.wind?.isSet ?? false) ? target.wind! : stageWind,
                              match: Match(units: units, rifle: rifle), atmosphere: .standard)
        HStack {
            Text("T\(index + 1)").font(.caption.bold()).foregroundStyle(PhoneTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.name.isEmpty ? "Target" : target.name)
                Text(Fmt.distance(target.distance, unit: units.distance))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.elevation(d.elevation, unit: units.angular))
                    .foregroundStyle(PhoneTheme.elevation)
                Text(Fmt.windage(d.windage, unit: units.angular))
                    .foregroundStyle(PhoneTheme.windage)
            }
            .font(.body.bold().monospacedDigit())
            Text(d.manual ? "MAN" : "CALC")
                .font(.caption2.bold())
                .foregroundStyle(d.manual ? PhoneTheme.accent : .secondary)
                .frame(width: 34)
        }
    }
}

// MARK: - Target

struct TargetEditor: View {
    @Binding var target: Target
    let index: Int
    let units: UnitSettings
    let rifle: RifleProfile

    var body: some View {
        Form {
            Section("Target") {
                TextField("Name (e.g. Small Plate)", text: $target.name)
                NumberField("Distance (\(units.distance.rawValue))", value: $target.distance, decimals: false)
                NumberField("Size (in)", value: $target.sizeInches)
                NumberField("Shots", value: Binding(
                    get: { Double(target.shots) }, set: { target.shots = Int($0) }), decimals: false)
                TextField("Position (prone, barricade L…)", text: $target.position)
            }

            Section {
                if rifle.ballistics != nil {
                    Picker("Dope", selection: Binding(
                        get: { target.isManual(rifle: rifle) },
                        set: { target.manual = $0 })) {
                        Text("Calculate").tag(false)
                        Text("Manual").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if target.isManual(rifle: rifle) {
                    SignedField(title: "Elevation", value: $target.elevation, negative: "D", positive: "U",
                                color: PhoneTheme.elevation)
                    SignedField(title: "Windage", value: $target.windage, negative: "L", positive: "R",
                                color: PhoneTheme.windage)
                } else {
                    NumberField("Shot angle (°, + up)", value: Binding(
                        get: { target.angle ?? 0 }, set: { target.angle = $0 == 0 ? nil : $0 }))
                }
            } header: {
                Text("Dope · \(units.angular.rawValue)")
            } footer: {
                Text(rifle.ballistics == nil
                     ? "Enter what your Kestrel gives you; it's shown as-is on the watch. Add bullet data to the match's rifle to have the watch calculate dope."
                     : "Calculate: the watch solves it live from its weather data and the wind you set. Manual: your typed (Kestrel) numbers are shown as-is.")
            }

            Section {
                Toggle("Own wind call", isOn: Binding(
                    get: { target.wind != nil },
                    set: { target.wind = $0 ? (target.wind ?? WindCall()) : nil }))
                if target.wind != nil {
                    WindEditor(wind: Binding(get: { target.wind ?? WindCall() }, set: { target.wind = $0 }),
                               units: units)
                }
            } header: {
                Text("Wind")
            } footer: {
                Text("Off: the stage wind call is used.")
            }

            Section("Notes") {
                TextField("Notes", text: $target.notes, axis: .vertical).lineLimit(2...6)
            }
        }
        .navigationTitle("T\(index + 1) \(target.name)")
    }
}

// MARK: - Rifle

struct RifleEditor: View {
    @Binding var rifle: RifleProfile
    /// A match's units for a this-match-only rifle; nil = a saved rifle, whose own units are edited here.
    var matchUnits: UnitSettings? = nil

    private var units: UnitSettings { matchUnits ?? rifle.units ?? UnitSettings() }
    private var unitsBinding: Binding<UnitSettings> {
        Binding(get: { rifle.units ?? UnitSettings() }, set: { rifle.units = $0 })
    }

    var body: some View {
        Form {
            Section("Rifle") {
                TextField("Name", text: $rifle.name)
                TextField("Cartridge / load", text: $rifle.cartridge)
                NumberField("Zero (\(units.distance.rawValue))", value: $rifle.zero, decimals: false)
                TextField("Notes", text: $rifle.notes, axis: .vertical)
            }

            if matchUnits == nil {
                Section {
                    UnitPickers(units: unitsBinding)
                } header: {
                    Text("Units")
                } footer: {
                    Text("The dope table and range card are in these units. A match that uses this rifle uses them too.")
                }
            }

            Section {
                Toggle("Ballistics calculator", isOn: Binding(
                    get: { rifle.ballistics != nil },
                    set: { rifle.ballistics = $0 ? (rifle.ballistics ?? Ballistics()) : nil }))
                if rifle.ballistics != nil {
                    BallisticsEditor(b: Binding(get: { rifle.ballistics ?? Ballistics() },
                                                set: { rifle.ballistics = $0 }))
                }
            } header: {
                Text("Bullet data")
            } footer: {
                Text("With bullet data, the watch calculates dope for each target and the range card from live pressure, temperature and humidity. Twist, length and diameter are only needed for spin drift.")
            }

            if rifle.ballistics != nil {
                Section("Watch range card (\(units.distance.rawValue))") {
                    NumberField("From", value: Binding(get: { rifle.cardStart ?? 100 }, set: { rifle.cardStart = $0 }), decimals: false)
                    NumberField("To", value: Binding(get: { rifle.cardEnd ?? 1000 }, set: { rifle.cardEnd = $0 }), decimals: false)
                    NumberField("Step", value: Binding(get: { rifle.cardStep ?? 50 }, set: { rifle.cardStep = $0 }), decimals: false)
                }
            }

            Section {
                HStack {
                    Text(units.distance.rawValue).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Elev").frame(maxWidth: .infinity, alignment: .leading)
                    Text(units.wind == .mph ? "10 mph" : "5 m/s").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption.bold())
                .foregroundStyle(.secondary)

                ForEach($rifle.dope) { $row in
                    HStack {
                        CompactNumber(value: $row.distance, decimals: false)
                        CompactNumber(value: $row.elevation).foregroundStyle(PhoneTheme.elevation)
                        CompactNumber(value: $row.windPerTen).foregroundStyle(PhoneTheme.windage)
                    }
                }
                .onDelete { rifle.dope.remove(atOffsets: $0) }

                Button {
                    let next = (rifle.dope.map(\.distance).max() ?? 0) + 100
                    rifle.dope.append(DopeRow(distance: next))
                } label: {
                    Label("Add Row", systemImage: "plus")
                }
                if rifle.dope.count > 1 {
                    Button("Sort by distance") { rifle.dope.sort { $0.distance < $1.distance } }
                }
            } header: {
                Text("Dope table · \(units.angular.rawValue)")
            } footer: {
                Text("Typed dope table, shown as the watch range card when the ballistics calculator is off.")
            }
        }
        .navigationTitle(rifle.name.isEmpty ? "Rifle" : rifle.name)
    }
}

/// Edits a rifle in the Rifles list; every change is copied into the matches that use it.
struct SavedRifleEditor: View {
    @EnvironmentObject var store: DataStore
    let id: UUID

    var body: some View {
        RifleEditor(rifle: Binding(
            get: { store.rifle(id) ?? RifleProfile(libraryID: id) },
            set: { r in if store.rifle(id) != nil { store.saveRifle(r) } }))
    }
}

struct UnitPickers: View {
    @Binding var units: UnitSettings

    var body: some View {
        Picker("Angular", selection: $units.angular) {
            ForEach(AngularUnit.allCases) { Text($0.rawValue).tag($0) }
        }
        Picker("Distance", selection: $units.distance) {
            ForEach(DistanceUnit.allCases) { Text($0.rawValue).tag($0) }
        }
        Picker("Wind speed", selection: $units.wind) {
            ForEach(WindSpeedUnit.allCases) { Text($0.rawValue).tag($0) }
        }
    }
}

/// The Rifles list (from the main screen).
struct RiflesView: View {
    @EnvironmentObject var store: DataStore

    var body: some View {
        List {
            Section {
                ForEach(store.rifles, id: \.libraryID) { r in
                    if let id = r.libraryID {
                        NavigationLink {
                            SavedRifleEditor(id: id)
                        } label: {
                            RifleRow(rifle: r, matches: store.matchCount(using: id))
                        }
                    }
                }
                .onDelete { store.deleteRifles(at: $0) }
                .onMove { store.moveRifles(from: $0, to: $1) }

                Button {
                    store.addRifle(units: store.rifles.last?.units ?? UnitSettings())
                } label: {
                    Label("Add Rifle", systemImage: "plus")
                }
            } footer: {
                Text("Pick a rifle in each match. Changing a rifle here updates every match that uses it. Deleting one leaves a copy in those matches.")
            }
        }
        .navigationTitle("Rifles")
        .toolbar { EditButton() }
    }
}

struct RifleRow: View {
    let rifle: RifleProfile
    let matches: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rifle.name.isEmpty ? "Unnamed rifle" : rifle.name).font(.headline)
            Text([rifle.cartridge,
                  rifle.ballistics != nil ? "calculator" : "\(rifle.dope.count) dope rows",
                  matches == 1 ? "1 match" : "\(matches) matches"]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct BallisticsEditor: View {
    @Binding var b: Ballistics
    @State private var picking = false

    private var picked: BulletSpec? { BulletLibrary.find(b.bulletName) }

    var body: some View {
        Button {
            picking = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(picked.map { "\($0.maker) \($0.name)" } ?? "Choose from bullet library")
                        .foregroundStyle(picked == nil ? Color.accentColor : .primary)
                    if let p = picked {
                        Text(bulletNote(p)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "books.vertical").foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $picking) {
            BulletPicker(current: picked, diameterHint: b.bulletDiameter) { apply($0) }
        }

        Picker("Drag model", selection: Binding(
            get: { b.dragModel },
            set: { m in
                b.dragModel = m
                // A library bullet: switch to the maker's BC for that model.
                if let p = picked, let bc = p.bc(m) { b.bc = bc }
            })) {
            ForEach(DragModel.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        NumberField("BC (\(b.dragModel.rawValue))", value: $b.bc, decimals: true, places: 3)
        NumberField("Muzzle velocity (fps)", value: $b.muzzleVelocity, decimals: false)
        NumberField("Bullet weight (gr)", value: $b.bulletWeight, decimals: true)
        NumberField("Sight height (in)", value: $b.sightHeight)
        NumberField("Twist (in/turn, 0 = off)", value: $b.twistRate)
        Toggle("Right-hand twist", isOn: $b.rightTwist)
        NumberField("Bullet length (in)", value: $b.bulletLength, decimals: true, places: 3)
        NumberField("Bullet diameter (in)", value: $b.bulletDiameter, decimals: true, places: 3)
    }

    /// Fill in everything the maker publishes. Muzzle velocity, sight height and twist are the rifle's.
    private func apply(_ p: BulletSpec) {
        b.bulletName = p.id
        if p.g7 == nil { b.dragModel = .g1 }
        b.bc = p.bc(b.dragModel) ?? p.g1
        b.bulletWeight = p.weight
        b.bulletDiameter = p.diameter
        b.bulletLength = p.length ?? 0
    }

    private func bulletNote(_ p: BulletSpec) -> String {
        var s = ["G1 \(String(format: "%.3f", p.g1))"]
        if let g7 = p.g7 { s.append("G7 \(String(format: "%.3f", g7))") }
        s.append(p.length.map { String(format: "%.3f\" long", $0) } ?? "length not published")
        if let t = p.minTwist { s.append("min twist \(t)") }
        return s.joined(separator: " · ")
    }
}

/// Searchable list of library bullets, grouped by caliber.
struct BulletPicker: View {
    let current: BulletSpec?
    let diameterHint: Double
    let onPick: (BulletSpec) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var maker = "All"

    private var makers: [String] { ["All"] + Array(Set(BulletLibrary.all.map(\.maker))).sorted() }

    private func matches(_ s: BulletSpec) -> Bool {
        if maker != "All" && s.maker != maker { return false }
        let words = search.lowercased().split(separator: " ")
        let text = "\(s.maker) \(s.name) \(s.caliber) \(Fmt.trim(s.weight))gr".lowercased()
        return words.allSatisfy { text.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Maker", selection: $maker) {
                    ForEach(makers, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                ForEach(orderedDiameters, id: \.self) { d in
                    let rows = BulletLibrary.all.filter { $0.diameter == d && matches($0) }
                        .sorted { ($0.weight, $0.maker, $0.name) < ($1.weight, $1.maker, $1.name) }
                    if !rows.isEmpty {
                        Section(rows[0].caliber) {
                            ForEach(rows) { s in
                                Button {
                                    onPick(s)
                                    dismiss()
                                } label: {
                                    BulletRow(spec: s, selected: s == current)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "6.5 140, LRHT, ELD…")
            .navigationTitle("Bullets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }

    /// The rifle's current caliber first, then the rest in order.
    private var orderedDiameters: [Double] {
        let all = BulletLibrary.diameters
        guard let near = all.min(by: { abs($0 - diameterHint) < abs($1 - diameterHint) }),
              abs(near - diameterHint) < 0.004 else { return all }
        return [near] + all.filter { $0 != near }
    }
}

struct BulletRow: View {
    let spec: BulletSpec
    let selected: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(spec.maker) \(spec.name)")
                Text([String(format: "G1 %.3f", spec.g1),
                      spec.g7.map { String(format: "G7 %.3f", $0) },
                      spec.length.map { String(format: "%.3f\"", $0) },
                      spec.minTwist.map { "twist \($0)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
        }
    }
}

// MARK: - Shared pieces

struct TimerSettingsEditor: View {
    @Binding var settings: TimerSettings
    @State private var alertsText = ""

    var body: some View {
        Group {
            Stepper(value: $settings.parTime, in: 5...1800, step: 5) {
                LabeledContent("Par time", value: Fmt.clock(Double(settings.parTime)))
            }
            Stepper(value: $settings.startDelay, in: 0...30) {
                LabeledContent("Start delay", value: "\(settings.startDelay) s")
            }
            Stepper(value: $settings.randomDelay, in: 0...10) {
                LabeledContent("Random extra delay", value: settings.randomDelay == 0 ? "Off" : "0–\(settings.randomDelay) s")
            }
            Stepper(value: $settings.finalCountdown, in: 0...15) {
                LabeledContent("Final countdown taps", value: settings.finalCountdown == 0 ? "Off" : "last \(settings.finalCountdown) s")
            }
            LabeledContent("Alerts at (s left)") {
                TextField("60, 30, 10", text: $alertsText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numbersAndPunctuation)
                    .onSubmit(commitAlerts)
            }
        }
        .onAppear { alertsText = settings.alerts.map(String.init).joined(separator: ", ") }
        .onChange(of: alertsText) { _, _ in commitAlerts() }
    }

    private func commitAlerts() {
        let nums = alertsText.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.filter { $0 > 0 }
        let v = Array(Set(nums)).sorted(by: >)
        if v != settings.alerts { settings.alerts = v }
    }
}

struct WindEditor: View {
    @Binding var wind: WindCall
    let units: UnitSettings

    var body: some View {
        NumberField("Speed (\(units.wind.rawValue))", value: $wind.speed)
        NumberField("Gust (\(units.wind.rawValue))", value: Binding(
            get: { wind.gust ?? 0 }, set: { wind.gust = $0 > 0 ? $0 : nil }))
        Picker("From (clock)", selection: $wind.clock) {
            ForEach(1...12, id: \.self) { h in
                Text("\(h):00 " + clockHint(h)).tag(h)
            }
        }
        TextField("Wind notes (mirage, flags…)", text: $wind.notes)
    }

    private func clockHint(_ h: Int) -> String {
        switch h {
        case 12: return "head"
        case 3: return "full R"
        case 6: return "tail"
        case 9: return "full L"
        default: return ""
        }
    }
}

/// Decimal number entry that keeps its text while editing.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    var decimals = true
    var places = 2

    init(_ title: String, value: Binding<Double>, decimals: Bool = true, places: Int = 2) {
        self.title = title
        self._value = value
        self.decimals = decimals
        self.places = places
    }

    var body: some View {
        LabeledContent(title) {
            CompactNumber(value: $value, decimals: decimals, places: places)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct CompactNumber: View {
    @Binding var value: Double
    var decimals = true
    var places = 2

    var body: some View {
        TextField("0", value: $value, format: .number.precision(.fractionLength(0...(decimals ? places : 0))))
            .keyboardType(decimals ? .decimalPad : .numberPad)
            .font(.body.monospacedDigit())
    }
}

/// A magnitude plus a direction toggle (U/D, L/R), since the decimal pad has no minus key.
struct SignedField: View {
    let title: String
    @Binding var value: Double
    let negative: String
    let positive: String
    let color: Color
    @State private var isNegative = false

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker(title, selection: $isNegative) {
                Text(positive).tag(false)
                Text(negative).tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 90)
            TextField("0.0", value: Binding(
                get: { abs(value) },
                set: { value = isNegative ? -abs($0) : abs($0) }),
                      format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color)
                .frame(width: 80)
        }
        .onAppear { isNegative = value < 0 }
        .onChange(of: isNegative) { _, neg in value = neg ? -abs(value) : abs(value) }
    }
}
