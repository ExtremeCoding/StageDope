import SwiftUI

/// One stage: swipe/crown vertically between the timer, the dope card and the brief.
struct StageView: View {
    let match: Match
    let stage: Stage
    @State private var page = 0
    @StateObject private var timer = StageTimer()

    var body: some View {
        TabView(selection: $page) {
            TimerPage(settings: stage.timer, title: "Stage \(stage.number)", timer: timer)
                .tag(0)
            DopeCardPage(match: match, stage: stage)
                .tag(1)
            StageBriefPage(match: match, stage: stage)
                .tag(2)
        }
        .tabViewStyle(.verticalPage)
        .navigationTitle(stage.name.isEmpty ? "Stage \(stage.number)" : stage.name)
    }
}

// MARK: - Dope card

struct DopeCardPage: View {
    let match: Match
    let stage: Stage

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                HStack {
                    Text("DOPE · \(match.units.angular.rawValue)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    if stage.wind.isSet {
                        WindArrow(clock: stage.wind.clock, size: 11)
                        Text(Fmt.wind(stage.wind, unit: match.units.wind))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.wind)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                if stage.targets.isEmpty {
                    Text("No targets on this stage.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 10)
                }
                ForEach(Array(stage.targets.enumerated()), id: \.element.id) { i, t in
                    NavigationLink {
                        TargetPager(match: match, stage: stage, start: i)
                    } label: {
                        TargetCard(index: i, target: t, match: match, stageWind: stage.wind)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TargetCard: View {
    let index: Int
    let target: Target
    let match: Match
    let stageWind: WindCall

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("T\(index + 1)")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4)
                    .background(Theme.wind, in: RoundedRectangle(cornerRadius: 3))
                Text(target.name.isEmpty ? "Target" : target.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(Fmt.distance(target.distance, unit: match.units.distance))
                    .font(Theme.number(15))
            }
            HStack(spacing: 8) {
                LabeledValue(label: "ELEV", value: Fmt.elevation(target.elevation, unit: match.units.angular),
                             color: Theme.elevation, size: 22)
                Spacer(minLength: 0)
                LabeledValue(label: "WIND", value: Fmt.windage(target.windage, unit: match.units.angular),
                             color: Theme.windage, size: 22)
            }
            let extras = detailLine
            if !extras.isEmpty {
                Text(extras)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.label)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private var detailLine: String {
        var parts: [String] = []
        if let w = target.wind, w.isSet { parts.append(Fmt.wind(w, unit: match.units.wind)) }
        if target.sizeInches > 0 { parts.append("\(Fmt.trim(target.sizeInches))\"") }
        if target.shots > 0 { parts.append("\(target.shots) rd") }
        if !target.position.isEmpty { parts.append(target.position) }
        return parts.joined(separator: " · ")
    }
}

/// Full-screen, one target per page — biggest possible numbers for a quick glance.
struct TargetPager: View {
    let match: Match
    let stage: Stage
    let start: Int
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(stage.targets.enumerated()), id: \.element.id) { i, t in
                TargetBig(index: i, count: stage.targets.count, target: t, match: match, stageWind: stage.wind)
                    .tag(i)
            }
        }
        .tabViewStyle(.verticalPage)
        .onAppear { page = start }
    }
}

struct TargetBig: View {
    let index: Int
    let count: Int
    let target: Target
    let match: Match
    let stageWind: WindCall

    var body: some View {
        let wind = (target.wind?.isSet ?? false) ? target.wind! : stageWind
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("T\(index + 1)/\(count)")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Theme.wind)
                Text(target.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text(Fmt.distance(target.distance, unit: match.units.distance))
                    .font(Theme.number(17))
            }
            LabeledValue(label: "ELEVATION \(match.units.angular.rawValue)",
                         value: Fmt.elevation(target.elevation, unit: match.units.angular),
                         color: Theme.elevation, size: 44)
            LabeledValue(label: "WINDAGE \(match.units.angular.rawValue)",
                         value: Fmt.windage(target.windage, unit: match.units.angular),
                         color: Theme.windage, size: 38)
            if wind.isSet {
                HStack(spacing: 4) {
                    WindArrow(clock: wind.clock, size: 12)
                    Text(Fmt.wind(wind, unit: match.units.wind))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.wind)
                }
            }
            if !target.notes.isEmpty || !target.position.isEmpty {
                Text([target.position, target.notes].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.label)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Brief

struct StageBriefPage: View {
    let match: Match
    let stage: Stage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    LabeledValue(label: "PAR", value: Fmt.clock(Double(stage.timer.parTime)), color: .white, size: 20)
                    if stage.roundCount > 0 {
                        LabeledValue(label: "ROUNDS", value: "\(stage.roundCount)", color: .white, size: 20)
                    }
                    LabeledValue(label: "TGTS", value: "\(stage.targets.count)", color: .white, size: 20)
                }
                if stage.wind.isSet {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WIND").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.label)
                        HStack(spacing: 6) {
                            WindArrow(clock: stage.wind.clock, size: 18)
                            Text(Fmt.wind(stage.wind, unit: match.units.wind))
                                .font(Theme.number(16))
                                .foregroundStyle(Theme.wind)
                        }
                        if !stage.wind.notes.isEmpty {
                            Text(stage.wind.notes).font(.system(size: 12)).foregroundStyle(Theme.label)
                        }
                    }
                }
                if !stage.brief.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BRIEF").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.label)
                        Text(stage.brief).font(.system(size: 14))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Rifle dope table

struct RifleDopeView: View {
    let match: Match

    var body: some View {
        let u = match.units
        List {
            if !match.rifle.name.isEmpty || !match.rifle.cartridge.isEmpty {
                VStack(alignment: .leading) {
                    Text(match.rifle.name).font(.headline)
                    Text("\(match.rifle.cartridge) · \(Fmt.trim(match.rifle.zero))\(u.distance.rawValue) zero")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text(u.distance.rawValue.uppercased()).frame(maxWidth: .infinity, alignment: .leading)
                Text("ELEV").frame(maxWidth: .infinity, alignment: .trailing)
                Text(u.wind == .mph ? "10MPH" : "5M/S").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.label)
            .listRowBackground(Color.clear)

            ForEach(match.rifle.dope.sorted { $0.distance < $1.distance }) { r in
                HStack {
                    Text(Fmt.trim(r.distance))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Fmt.angle(r.elevation, decimals: u.angular == .mil ? 1 : 2))
                        .foregroundStyle(Theme.elevation)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Fmt.angle(r.windPerTen, decimals: u.angular == .mil ? 1 : 2))
                        .foregroundStyle(Theme.windage)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(Theme.number(17))
            }
        }
        .navigationTitle("Dope \(u.angular.rawValue)")
    }
}
