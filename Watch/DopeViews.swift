import SwiftUI

// MARK: - Live-fire page (one target, or the free calculator)

/// Big single-distance dope page:
/// rifle / conditions header, distance, velocity-energy-time, ELEV | WIND, wind dial.
struct LiveFireLayout: View {
    let match: Match
    let distance: Double
    let dope: TargetDope
    /// Left circle: e.g. "T2/5" for a stage target, or a crown hint on the calculator.
    let badgeTop: String
    let badgeBottom: String
    let onWindTap: () -> Void
    /// false (Live Dope): no corner circles; ELEV/WIND sit lower and bigger, tap WIND to set wind.
    var showCircles = true
    @ObservedObject var env = EnvironmentManager.shared
    @ObservedObject var calypso = CalypsoManager.shared

    var body: some View {
        if showCircles { standard } else { large }
    }

    /// True when the wind shown comes from the Calypso meter.
    private var liveWind: Bool { calypso.wind(unit: match.units.wind) != nil }

    private var windLine: some View {
        HStack(spacing: 3) {
            if liveWind {
                Circle().fill(calypso.isFresh ? Theme.auto : Theme.wind).frame(width: 6, height: 6)
                Text(calypso.isFresh ? "LIVE" : "LIVE \(Int(calypso.age ?? 0))s")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(calypso.isFresh ? Theme.auto : Theme.wind)
            }
            Text(dope.wind.speed > 0 ? dope.wind.short(match.units.wind) : (liveWind ? "calm" : "tap to set wind"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.wind)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var large: some View {
        let u = match.units
        return VStack(spacing: 2) {
            topSection
            Spacer(minLength: 8)
            HStack(alignment: .top, spacing: 0) {
                column("ELEV", DopeNumber(parts: Fmt.elevParts(dope.elevation, unit: u.angular),
                                          color: Theme.elevation, size: 46), large: true)
                Rectangle().fill(Theme.rule).frame(width: 1, height: 76)
                Button(action: onWindTap) {
                    VStack(spacing: 1) {
                        column("WIND", DopeNumber(parts: Fmt.windParts(dope.windage, unit: u.angular),
                                                  color: Theme.windage, size: 46), large: true)
                        windLine
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
    }

    private var topSection: some View {
        let u = match.units
        return VStack(spacing: 2) {
            header
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(distance > 0 ? Fmt.grouped(distance) : "—")
                    .font(Theme.mono(40, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(u.distance.rawValue.uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.label)
            }
            Text(statsLine)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(dope.manual ? Theme.wind : Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var standard: some View {
        let u = match.units
        return VStack(spacing: 2) {
            header
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(distance > 0 ? Fmt.grouped(distance) : "—")
                    .font(Theme.mono(40, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(u.distance.rawValue.uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.label)
            }
            Text(statsLine)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(dope.manual ? Theme.wind : Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 0) {
                column("ELEV", DopeNumber(parts: Fmt.elevParts(dope.elevation, unit: u.angular), color: Theme.elevation))
                Rectangle().fill(Theme.rule).frame(width: 1, height: 48)
                column("WIND", DopeNumber(parts: Fmt.windParts(dope.windage, unit: u.angular), color: Theme.windage))
            }
            .padding(.top, 2)

            HStack {
                VStack(spacing: 0) {
                    Text(badgeTop).font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.distance)
                    Text(badgeBottom).font(.system(size: 9)).foregroundStyle(Theme.label).lineLimit(1)
                }
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.rule, lineWidth: 1.5))
                Spacer()
                Button(action: onWindTap) {
                    HStack(spacing: 4) {
                        WindDial(wind: dope.wind, unit: u.wind, size: 44)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(dope.wind.speed > 0 ? "\(dope.wind.clock):00" : "")
                                .font(.system(size: 11, weight: .semibold))
                            Text(dope.wind.speed > 0 ? "\(Fmt.trim(dope.wind.speed)) \(u.wind.rawValue)" : (liveWind ? "calm" : "set"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.danger)
                            if liveWind {
                                Text(calypso.isFresh ? "● LIVE" : "● \(Int(calypso.age ?? 0))s")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundStyle(calypso.isFresh ? Theme.auto : Theme.wind)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            if !match.rifle.label.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "scope").font(.system(size: 9))
                    Text(match.rifle.label).underline()
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            HStack(spacing: 5) {
                Text(env.summary.conditions).foregroundStyle(Theme.label)
                Text(env.summary.da).foregroundStyle(Theme.distance)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
        }
    }

    private var statsLine: String {
        if dope.manual { return "MANUAL DOPE" }
        guard let s = dope.solution else { return "" }
        var t = "\(Fmt.grouped(s.velocityFps)) fps  \(Fmt.grouped(s.energyFtLb)) ft-lbs  \(String(format: "%.2f", s.timeOfFlight))s"
        if s.transonic { t = "⚠︎ " + t }
        return t
    }

    private func column<V: View>(_ title: String, _ number: V, large: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: large ? 13 : 11, weight: .semibold)).foregroundStyle(Theme.label)
            number
            Text(match.units.angular.rawValue).font(.system(size: large ? 12 : 10, weight: .semibold)).foregroundStyle(Theme.label)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Free calculator: the Digital Crown sets the distance.
struct LiveDopePage: View {
    let match: Match
    /// True while this page is the one on screen, so it only takes the crown then.
    var isActive = true
    @ObservedObject var env = EnvironmentManager.shared
    @ObservedObject var calypso = CalypsoManager.shared
    @AppStorage("live.distance") private var distance: Double = 500
    @State private var editingWind = false

    var body: some View {
        let wind = calypso.effective(env.wind(for: EnvironmentManager.liveWindKey, default: WindCall(speed: 0, clock: 3)),
                                     unit: match.units.wind)
        let probe = Target(distance: distance, manual: false)
        let dope = DopeCalc.dope(for: probe, wind: wind, match: match, atmosphere: env.atmosphere)
        LiveFireLayout(match: match, distance: distance, dope: dope,
                       badgeTop: "", badgeBottom: "",
                       onWindTap: { editingWind = true }, showCircles: false)
            .crownSteps($distance, in: 25...2500, step: 25, enabled: isActive && !editingWind)
            .sheet(isPresented: $editingWind) {
                WindEditor(key: EnvironmentManager.liveWindKey, original: WindCall(speed: 0, clock: 3),
                           unit: match.units.wind)
            }
    }
}

/// One stage target per vertical page, in the live-fire layout.
struct TargetPager: View {
    let match: Match
    let stage: Stage
    let start: Int
    @ObservedObject var env = EnvironmentManager.shared
    @ObservedObject var calypso = CalypsoManager.shared
    @State private var page = 0
    @State private var windTarget: Target?

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(stage.targets.enumerated()), id: \.element.id) { i, t in
                let w = env.wind(target: t, stage: stage)
                let dope = DopeCalc.dope(for: t, wind: calypso.effective(w.call, unit: match.units.wind),
                                         match: match, atmosphere: env.atmosphere)
                LiveFireLayout(match: match, distance: t.distance, dope: dope,
                               badgeTop: "T\(i + 1)/\(stage.targets.count)",
                               badgeBottom: t.name.isEmpty ? (t.position.isEmpty ? "target" : t.position) : t.name,
                               onWindTap: { windTarget = t })
                    .tag(i)
            }
        }
        .tabViewStyle(.verticalPage)
        .onAppear { page = start }
        .sheet(item: $windTarget) { t in
            let w = env.wind(target: t, stage: stage)
            let original = (t.wind?.isSet ?? false) ? t.wind! : stage.wind
            WindEditor(key: w.key, original: original, unit: match.units.wind)
        }
    }
}

// MARK: - Wind editor

struct WindEditor: View {
    let key: UUID
    /// What the phone set; "Reset" goes back to it.
    let original: WindCall
    let unit: WindSpeedUnit
    @ObservedObject var env = EnvironmentManager.shared
    @ObservedObject var calypso = CalypsoManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var speed: Double = 0
    @State private var clock: Int = 3

    var body: some View {
        if let live = calypso.wind(unit: unit) {
            liveView(live)
        } else {
            typedView
        }
    }

    /// The meter is driving the wind: show it, with a way back to the typed wind.
    private func liveView(_ live: WindCall) -> some View {
        VStack(spacing: 6) {
            Text(calypso.isFresh ? "● LIVE WIND" : "● LIVE WIND (\(Int(calypso.age ?? 0))s old)")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(calypso.isFresh ? Theme.auto : Theme.wind)
            WindDial(wind: WindCall(speed: max(live.speed, 0.1), clock: live.clock, degrees: live.degrees),
                     unit: unit, size: 58)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Fmt.trim(live.speed)).font(Theme.mono(30, weight: .bold))
                Text(unit.rawValue).font(.system(size: 13)).foregroundStyle(Theme.label)
            }
            Text("from \(Int((live.degrees ?? 0).rounded()))° · \(live.clock):00"
                 + (live.gust.map { " · gust \(Fmt.trim($0))" } ?? ""))
                .font(.system(size: 11)).foregroundStyle(Theme.label)
            HStack(spacing: 6) {
                Button("Typed") {
                    calypso.useLive = false
                }
                .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white, padding: 12))
                Button("Done") { dismiss() }
                    .buttonStyle(PillButtonStyle(color: Theme.elevation, padding: 12))
            }
        }
    }

    private var typedView: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button { clock = clock == 1 ? 12 : clock - 1 } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white))
                WindDial(wind: WindCall(speed: max(speed, 0.1), clock: clock), unit: unit, size: 58)
                Button { clock = clock == 12 ? 1 : clock + 1 } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white))
            }
            Text("from \(clock):00")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.label)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Fmt.trim(speed)).font(Theme.mono(36, weight: .bold))
                Text(unit.rawValue).font(.system(size: 13)).foregroundStyle(Theme.label)
            }
            .crownSteps($speed, in: 0...60, step: 0.5)
            HStack(spacing: calypso.enabled ? 4 : 8) {
                Button("Reset") {
                    env.clearWind(for: key)
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white,
                                             padding: calypso.enabled ? 10 : 18))
                if calypso.enabled {
                    // Go back to the meter (only works while it's connected or recently was).
                    Button("Live") { calypso.useLive = true }
                        .buttonStyle(PillButtonStyle(color: calypso.reading != nil ? Theme.auto : Color(white: 0.25),
                                                     foreground: calypso.reading != nil ? .black : Theme.label,
                                                     padding: 10))
                }
                Button("Set") {
                    var w = env.wind(for: key, default: original)
                    w.speed = speed
                    w.clock = clock
                    w.degrees = nil
                    env.setWind(w, for: key)
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(color: Theme.elevation, padding: calypso.enabled ? 10 : 18))
            }
        }
        .onAppear {
            let w = env.wind(for: key, default: original)
            speed = w.speed
            clock = w.clock
        }
    }
}

// MARK: - Range card rows

struct RangeRow: View {
    let distance: Double
    let unit: UnitSettings
    let elevation: Double
    let windage: Double
    var caption: String? = nil
    var highlight = false
    var windCaption = "wind"

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(distance > 0 ? Fmt.grouped(distance) : "—")
                    .font(Theme.number(highlight ? 22 : 19, weight: .semibold))
                    .foregroundStyle(highlight ? Theme.distance : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption ?? unit.distance.rawValue)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                SmallDope(parts: Fmt.elevParts(elevation, unit: unit.angular), color: Theme.elevation)
                Text("elev(\(unit.angular.rawValue))").font(.system(size: 9)).foregroundStyle(Theme.label)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 0) {
                SmallDope(parts: Fmt.windParts(windage, unit: unit.angular), color: Theme.windage)
                Text("\(windCaption)(\(unit.angular.rawValue))").font(.system(size: 9)).foregroundStyle(Theme.label)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, highlight ? 6 : 2)
        .background(highlight ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct CardHeader: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 17, weight: .heavy))
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { l in
                Text(l)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Rectangle().fill(Theme.rule).frame(height: 1).padding(.top, 3)
        }
    }
}

/// Rifle range card: calculated when the rifle has bullet data, else the typed dope table.
struct RangeCardPage: View {
    let match: Match
    @ObservedObject var env = EnvironmentManager.shared
    @ObservedObject var calypso = CalypsoManager.shared
    @AppStorage("live.distance") private var liveDistance: Double = 500
    @State private var editingWind = false

    var body: some View {
        let u = match.units
        let wind = calypso.effective(env.wind(for: EnvironmentManager.liveWindKey, default: WindCall(speed: 0, clock: 3)),
                                     unit: u.wind)
        ScrollView {
            VStack(spacing: 0) {
                Button { editingWind = true } label: {
                    CardHeader(title: "RANGE CARD",
                               lines: [match.rifle.label,
                                       match.rifle.ballistics != nil ? "\(calypso.wind(unit: u.wind) != nil ? "● Live wind" : "Wind"): \(wind.short(u.wind))" : "Wind column: per 10 \(u.wind.rawValue)"])
                }
                .buttonStyle(.plain)

                if match.rifle.ballistics != nil {
                    let ds = match.rifle.cardDistances
                    let sols = DopeCalc.solve(rifle: match.rifle, units: u, atmosphere: env.atmosphere,
                                              wind: wind, distances: ds)
                    let nearest = ds.min { abs($0 - liveDistance) < abs($1 - liveDistance) }
                    ForEach(Array(sols.enumerated()), id: \.offset) { i, s in
                        RangeRow(distance: ds[i], unit: u,
                                 elevation: s.elevation(in: u.angular), windage: s.windage(in: u.angular),
                                 highlight: ds[i] == nearest)
                        Divider()
                    }
                } else if match.rifle.dope.isEmpty {
                    Text("Add bullet data or a dope table to this match's rifle in the iPhone app.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
                } else {
                    ForEach(match.rifle.dope.sorted { $0.distance < $1.distance }) { r in
                        RangeRow(distance: r.distance, unit: u, elevation: r.elevation, windage: r.windPerTen,
                                 windCaption: "10")
                        Divider()
                    }
                }
            }
        }
        .sheet(isPresented: $editingWind) {
            WindEditor(key: EnvironmentManager.liveWindKey, original: WindCall(speed: 0, clock: 3), unit: u.wind)
        }
    }
}

// MARK: - Environment

struct EnvironmentPage: View {
    @ObservedObject var env = EnvironmentManager.shared
    @State private var editing: EnvironmentManager.Field?
    @State private var editingMeter = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 2) {
                    Text("ENVIRONMENT").font(.system(size: 17, weight: .heavy))
                    HStack(spacing: 4) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(env.sensorsOn ? Theme.auto : Theme.label)
                        Text("sensors: \(env.sensorsOn ? "ON" : "OFF")").foregroundStyle(Theme.label)
                    }
                    .font(.system(size: 12))
                    Rectangle().fill(Theme.rule).frame(height: 1).padding(.top, 3)
                }

                ForEach(EnvironmentManager.Field.allCases) { f in
                    Button { editing = f } label: {
                        HStack {
                            Text(f.title).foregroundStyle(Theme.label)
                            Spacer()
                            Text(f.format(env.value(f))).monospacedDigit()
                            Text(env.isLive(f) ? "[AUTO]" : "[MAN]")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(env.isLive(f) ? Theme.auto : Theme.wind)
                                .frame(width: 42, alignment: .trailing)
                        }
                        .font(.system(size: 15, weight: .medium))
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }

                HStack {
                    Text("Density Alt").foregroundStyle(Theme.label)
                    Spacer()
                    Text("\(Fmt.grouped(env.atmosphere.densityAltitudeFt)) ft")
                        .foregroundStyle(Theme.distance).monospacedDigit()
                }
                .font(.system(size: 15, weight: .medium))
                .padding(.vertical, 9)
                Divider()

                Button { editingMeter = true } label: { WindMeterRow() }
                    .buttonStyle(.plain)

                VStack(spacing: 4) {
                    if let e = env.lastError {
                        Text(e).foregroundStyle(Theme.wind)
                    } else if let t = env.weatherUpdated {
                        Text("Weather \(t.formatted(.relative(presentation: .named)))").foregroundStyle(Theme.label)
                    }
                    Button("Refresh") { env.refreshNow() }
                        .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white))
                }
                .font(.system(size: 11))
                .padding(.top, 4)
            }
        }
        .sheet(item: $editing) { f in FieldEditor(field: f) }
        .sheet(isPresented: $editingMeter) { NavigationStack { WindMeterPage() } }
    }
}

struct FieldEditor: View {
    let field: EnvironmentManager.Field
    @ObservedObject var env = EnvironmentManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double = 0
    @State private var auto = true

    var body: some View {
        VStack(spacing: 8) {
            Text(field.title.uppercased()).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.label)
            Toggle("Auto", isOn: $auto)
            Text(field.format(auto ? env.value(field) : value))
                .font(Theme.mono(26, weight: .bold))
                .foregroundStyle(auto ? Theme.label : .white)
                .crownSteps($value, in: field.range, step: field.step, enabled: !auto)
            Text(auto ? (hasAutoSource ? "from \(source)" : "no sensor data yet") : "turn the crown")
                .font(.system(size: 11)).foregroundStyle(Theme.label)
            Button("Done") {
                env.useAuto[field] = auto
                if !auto { env.manual[field] = value }
                dismiss()
            }
            .buttonStyle(PillButtonStyle(color: Theme.elevation))
        }
        .onAppear {
            auto = env.useAuto[field] ?? true
            value = env.value(field)
        }
    }

    private var hasAutoSource: Bool { env.auto[field] != nil }

    private var source: String {
        switch field {
        case .pressure: return "barometer"
        case .altitude: return "altimeter"
        case .temp, .humidity: return "local weather"
        }
    }
}
