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

// MARK: - Dope card (range-card style list of the stage's targets)

struct DopeCardPage: View {
    let match: Match
    let stage: Stage
    @ObservedObject var env = EnvironmentManager.shared

    var body: some View {
        let u = match.units
        let stageWind = env.wind(for: stage.id, default: stage.wind)
        ScrollView {
            VStack(spacing: 0) {
                CardHeader(title: "DOPE CARD",
                           lines: [match.rifle.label, "Wind: \(stageWind.short(u.wind))"])
                if stage.targets.isEmpty {
                    Text("No targets on this stage.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 10)
                }
                ForEach(Array(stage.targets.enumerated()), id: \.element.id) { i, t in
                    let w = env.wind(target: t, stage: stage)
                    let d = DopeCalc.dope(for: t, wind: w.call, match: match, atmosphere: env.atmosphere)
                    NavigationLink {
                        TargetPager(match: match, stage: stage, start: i)
                    } label: {
                        RangeRow(distance: t.distance, unit: u, elevation: d.elevation, windage: d.windage,
                                 caption: caption(i, t, manual: d.manual), highlight: i == 0)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
    }

    private func caption(_ i: Int, _ t: Target, manual: Bool) -> String {
        var s = "T\(i + 1)"
        if !t.name.isEmpty { s += " \(t.name)" }
        if manual && match.rifle.ballistics != nil { s += " ·M" }
        return s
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
                        Text("WIND CALL").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.label)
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
                ForEach(Array(stage.targets.enumerated()), id: \.element.id) { i, t in
                    if !t.notes.isEmpty || !t.position.isEmpty || t.shots > 0 {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("T\(i + 1) \(t.name)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.distance)
                            Text([t.shots > 0 ? "\(t.shots) rd" : "", t.sizeInches > 0 ? "\(Fmt.trim(t.sizeInches))\"" : "",
                                  t.position, t.notes].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 12)).foregroundStyle(Theme.label)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
