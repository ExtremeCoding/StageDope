import SwiftUI

/// Row on the Environment page: meter status at a glance; tap for settings.
struct WindMeterRow: View {
    @ObservedObject var calypso = CalypsoManager.shared
    @ObservedObject var store = DataStore.shared

    var body: some View {
        HStack {
            Text("Wind meter").foregroundStyle(Theme.label)
            Spacer()
            Text(summary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(calypso.status == .live && calypso.isFresh ? Theme.auto : .white)
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.vertical, 9)
    }

    private var summary: String {
        guard calypso.enabled else { return "Off" }
        if calypso.status == .live, let r = calypso.reading {
            let unit = store.activeMatch?.units.wind ?? .mph
            let k = unit == .mph ? 2.236936 : 1
            return calypso.isFresh ? String(format: "%.1f %@ %03.0f°", r.speedMps * k, unit.rawValue, r.directionDeg) : "No data"
        }
        return calypso.status.label
    }
}

/// Calypso settings, live readout and a raw-data view for checking the protocol in the field.
struct WindMeterPage: View {
    @ObservedObject var calypso = CalypsoManager.shared
    @ObservedObject var store = DataStore.shared

    var body: some View {
        List {
            Section {
                Toggle("Calypso meter", isOn: $calypso.enabled)
                if calypso.enabled {
                    HStack {
                        Text("Status").foregroundStyle(Theme.label)
                        Spacer()
                        Text(calypso.status.label)
                            .foregroundStyle(calypso.status == .live ? Theme.auto : Theme.wind)
                    }
                    if let n = calypso.deviceName {
                        HStack {
                            Text("Meter").foregroundStyle(Theme.label)
                            Spacer()
                            Text(n).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                    if let b = calypso.reading?.battery {
                        HStack {
                            Text("Battery").foregroundStyle(Theme.label)
                            Spacer()
                            Text("\(b)%")
                        }
                    }
                }
            } footer: {
                if calypso.enabled && calypso.status != .live {
                    Text("Close Anemotracker or the AB app on your phone: the meter takes one connection at a time.")
                }
            }

            if calypso.enabled {
                Section("Live") {
                    if let r = calypso.reading {
                        let unit = store.activeMatch?.units.wind ?? .mph
                        let w = calypso.wind(unit: unit)
                        let k = unit == .mph ? 2.236936 : 1
                        HStack {
                            WindDial(wind: WindCall(speed: max(r.speedMps * k, 0.1), clock: w?.clock ?? 12,
                                                    degrees: w?.degrees ?? r.directionDeg),
                                     unit: unit, size: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: "%.1f %@", r.speedMps * k, unit.rawValue))
                                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                                Text(String(format: "from %.0f° · gust %.1f", w?.degrees ?? r.directionDeg,
                                            r.gustMps * k))
                                    .foregroundStyle(Theme.label)
                                Text(calypso.isFresh ? "updated now" : "\(Int(calypso.age ?? 0))s old")
                                    .foregroundStyle(calypso.isFresh ? Theme.auto : Theme.wind)
                            }
                            .font(.system(size: 12).monospacedDigit())
                        }
                    } else {
                        Text("No readings yet").foregroundStyle(.secondary)
                    }
                    Toggle("Use for dope", isOn: $calypso.useLive)
                }

                Section {
                    Toggle("Mark faces me", isOn: $calypso.reversed)
                    HStack {
                        Text("Average")
                        Spacer()
                        Button { calypso.window = max(1, calypso.window - 1) } label: { Image(systemName: "minus") }
                            .buttonStyle(.plain)
                        Text("\(Int(calypso.window))s").monospacedDigit().frame(minWidth: 30)
                        Button { calypso.window = min(30, calypso.window + 1) } label: { Image(systemName: "plus") }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("Setup")
                } footer: {
                    Text("Point the mark on the meter's base at the target. Turn on \"Mark faces me\" if it's mounted the other way round.")
                }

                Section("Nearby") {
                    ForEach(calypso.nearby) { d in
                        Button { calypso.choose(d.id) } label: {
                            HStack {
                                Text(d.name).lineLimit(1)
                                Spacer()
                                Text("\(d.rssi)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if calypso.nearby.isEmpty {
                        Text("Nothing found yet").foregroundStyle(.secondary)
                    }
                    Button("Forget meter", role: .destructive) { calypso.forget() }
                }

                Section("Raw data") {
                    Text(calypso.lastRaw.isEmpty ? "—" : calypso.lastRaw)
                        .font(.system(size: 11, design: .monospaced))
                    Text("\(calypso.rawCount) packets").font(.caption2).foregroundStyle(.secondary)
                    ForEach(calypso.info.sorted(by: { $0.key < $1.key }), id: \.key) { item in
                        HStack {
                            Text(item.key).foregroundStyle(Theme.label)
                            Spacer()
                            Text(item.value).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .font(.system(size: 12))
                    }
                    ForEach(calypso.otherRaw.sorted(by: { $0.key < $1.key }), id: \.key) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.key).font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.label)
                            Text(item.value).font(.system(size: 11, design: .monospaced))
                        }
                    }
                    ForEach(calypso.gatt, id: \.self) { g in
                        Text(g).font(.system(size: 9, design: .monospaced))
                    }
                }
            }
        }
        .navigationTitle("Wind meter")
    }
}
