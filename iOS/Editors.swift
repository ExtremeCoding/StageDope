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

            Section("Units") {
                Picker("Angular", selection: $match.units.angular) {
                    ForEach(AngularUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Distance", selection: $match.units.distance) {
                    ForEach(DistanceUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Wind speed", selection: $match.units.wind) {
                    ForEach(WindSpeedUnit.allCases) { Text($0.rawValue).tag($0) }
                }
            }

            Section {
                NavigationLink {
                    RifleEditor(rifle: $match.rifle, units: match.units)
                } label: {
                    LabeledContent("Rifle & Dope Table",
                                   value: match.rifle.name.isEmpty ? "\(match.rifle.dope.count) rows" : match.rifle.name)
                }
            }

            Section {
                ForEach($match.stages) { $stage in
                    NavigationLink {
                        StageEditor(stage: $stage, units: match.units)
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
                        TargetEditor(target: $target, index: i, units: units)
                    } label: {
                        TargetSummary(index: i, target: target, units: units)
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

    var body: some View {
        HStack {
            Text("T\(index + 1)").font(.caption.bold()).foregroundStyle(PhoneTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.name.isEmpty ? "Target" : target.name)
                Text(Fmt.distance(target.distance, unit: units.distance))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.elevation(target.elevation, unit: units.angular))
                    .foregroundStyle(PhoneTheme.elevation)
                Text(Fmt.windage(target.windage, unit: units.angular))
                    .foregroundStyle(PhoneTheme.windage)
            }
            .font(.body.bold().monospacedDigit())
        }
    }
}

// MARK: - Target

struct TargetEditor: View {
    @Binding var target: Target
    let index: Int
    let units: UnitSettings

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
                SignedField(title: "Elevation", value: $target.elevation, negative: "D", positive: "U",
                            color: PhoneTheme.elevation)
                SignedField(title: "Windage", value: $target.windage, negative: "L", positive: "R",
                            color: PhoneTheme.windage)
            } header: {
                Text("Dope · \(units.angular.rawValue)")
            } footer: {
                Text("Enter what your Kestrel gives you; it's shown as-is on the watch.")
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
    let units: UnitSettings

    var body: some View {
        Form {
            Section("Rifle") {
                TextField("Name", text: $rifle.name)
                TextField("Cartridge / load", text: $rifle.cartridge)
                NumberField("Zero (\(units.distance.rawValue))", value: $rifle.zero, decimals: false)
                TextField("Notes", text: $rifle.notes, axis: .vertical)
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
                Text("A general range card for this rifle, shown on the watch under Rifle Dope.")
            }
        }
        .navigationTitle("Rifle")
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

    init(_ title: String, value: Binding<Double>, decimals: Bool = true) {
        self.title = title
        self._value = value
        self.decimals = decimals
    }

    var body: some View {
        LabeledContent(title) {
            CompactNumber(value: $value, decimals: decimals)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct CompactNumber: View {
    @Binding var value: Double
    var decimals = true

    var body: some View {
        TextField("0", value: $value, format: .number.precision(.fractionLength(0...(decimals ? 2 : 0))))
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
