import SwiftUI

/// Shot detect test: live sound and motion levels, a log of every event and whether
/// it paired into a shot, and the thresholds to tune it at the range.
struct ShotTestView: View {
    @ObservedObject var det = ShotDetector.shared

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(det.shots)")
                            .font(Theme.number(44))
                            .foregroundStyle(det.running ? Theme.elevation : .white)
                        Text("SHOTS").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.label)
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Text("sound only \(det.soundOnly)")
                        Text("motion only \(det.motionOnly)")
                    }
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(Theme.label)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack {
                        Button(det.running ? "Stop" : "Start") {
                            det.running ? det.stop() : det.start()
                        }
                        .buttonStyle(PillButtonStyle(color: det.running ? Theme.danger : Theme.elevation))
                        Spacer()
                        Button("Clear") { det.clear() }
                            .buttonStyle(PillButtonStyle(color: Color(white: 0.25), foreground: .white, padding: 12))
                    }
                }
                .listRowBackground(Color.clear)
            } footer: {
                if let e = det.error { Text(e).foregroundStyle(Theme.danger) }
            }

            Section("Live") {
                LevelGraph(title: "Sound",
                           value: String(format: "%.0f dB", det.soundDb),
                           maxText: String(format: "max %.0f", det.maxDb),
                           history: det.soundHistory.map { ($0 + 60) / 60 },
                           threshold: (det.soundThresholdDb + 60) / 60,
                           color: Theme.windage)
                LevelGraph(title: det.motionRateHz > 0 ? "Motion \(Int(det.motionRateHz)) Hz" : "Motion",
                           value: String(format: "%.1f g", det.motionG),
                           maxText: String(format: "max %.1f", det.maxG),
                           history: det.motionHistory.map { $0 / motionScale },
                           threshold: det.motionThresholdG / motionScale,
                           color: Theme.wind)
            }

            Section("Log") {
                if det.log.isEmpty {
                    Text(det.running ? "Listening…" : "Press Start, then shoot (or clap and tap the watch to try it).")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                ForEach(det.log) { e in LogRow(entry: e) }
            }

            Section {
                // A button, not a Picker: a Picker pushes a screen, and leaving this view stops the detector.
                Button {
                    let all = ShotDetector.Mode.allCases
                    det.mode = all[((all.firstIndex(of: det.mode) ?? 0) + 1) % all.count]
                } label: {
                    HStack {
                        Text("Count")
                        Spacer()
                        Text(det.mode.label).foregroundStyle(Theme.wind)
                    }
                }
                StepRow(title: "Sound", value: $det.soundThresholdDb, step: 1, range: -40...0,
                        format: { String(format: "%.0f dB", $0) })
                StepRow(title: "Motion", value: $det.motionThresholdG, step: 0.5, range: 0.5...16,
                        format: { String(format: "%.1f g", $0) })
                StepRow(title: "Pair within", value: $det.windowMs, step: 10, range: 20...200,
                        format: { "\(Int($0)) ms" })
                StepRow(title: "Lockout", value: $det.lockoutS, step: 0.5, range: 0...5,
                        format: { String(format: "%.1f s", $0) })
                Toggle("Tap on shot", isOn: $det.haptic)
            } header: {
                Text("Settings")
            } footer: {
                Text("A shot needs a sound over the Sound level and a jolt over the Motion level within the pair time. A shot from the next bay is loud but doesn't jolt your wrist, so it shows as \"sound only\". Use the max readings after a few shots to set the levels.\n\nLockout: after a shot nothing counts for this long, so the hit on steel and the echo don't add shots (they log as \"after\").\n\nLog: dB, then ms the sound stayed over the level. A sound with no jolt shows ~g, the biggest motion within 0.1 s of it: if your shots show ~1.5g, set Motion just under that.")
            }
        }
        .navigationTitle("Shot detect")
        .onDisappear { det.stop() }
    }

    /// Motion graph full scale: twice the threshold, at least 4 g.
    private var motionScale: Double { max(det.motionThresholdG * 2, 4) }
}

private struct LogRow: View {
    let entry: ShotDetector.Entry

    var body: some View {
        HStack(spacing: 6) {
            Text(String(format: "%.1f", entry.t))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.label)
                .frame(minWidth: 34, alignment: .leading)
            Text(label)
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(entry.counted ? Theme.elevation : Theme.label)
            Spacer(minLength: 2)
            Text(detail)
                .font(.system(size: 11).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private var label: String {
        switch entry.kind {
        case _ where entry.locked: return "after"
        case .both: return entry.counted ? "SHOT" : "both"
        case .sound: return entry.counted ? "SHOT" : "sound"
        case .motion: return entry.counted ? "SHOT" : "motion"
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let d = entry.db { parts.append(String(format: "%.0fdB", d)) }
        if let s = entry.spanMs { parts.append(String(format: "%.0fms", s)) }
        if let g = entry.g { parts.append(String(format: "%.1fg", g)) }
        if let o = entry.offsetMs { parts.append(String(format: "%+.0f", o)) }
        if let n = entry.nearG { parts.append(String(format: "~%.1fg", n)) }
        return parts.joined(separator: " ")
    }
}

/// Scrolling bar graph of the last few seconds, with the trigger level as a line.
private struct LevelGraph: View {
    let title: String
    let value: String
    let maxText: String
    /// 0...1, oldest first.
    let history: [Double]
    let threshold: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).foregroundStyle(Theme.label)
                Spacer()
                Text(value).monospacedDigit()
                Text(maxText).foregroundStyle(Theme.label).monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium))
            Canvas { ctx, size in
                let n = max(history.count, 1)
                let w = size.width / CGFloat(n)
                let thr = min(max(threshold, 0), 1)
                for (i, v) in history.enumerated() {
                    let f = min(max(v, 0), 1)
                    let h = max(size.height * f, 1)
                    let rect = CGRect(x: CGFloat(i) * w, y: size.height - h, width: max(w - 0.5, 0.5), height: h)
                    ctx.fill(Path(rect), with: .color(f >= thr ? Theme.elevation : color.opacity(0.8)))
                }
                let y = size.height * (1 - thr)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(Theme.danger), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .frame(height: 34)
            .background(Color(white: 0.1))
        }
        .padding(.vertical, 2)
    }
}

private struct StepRow: View {
    let title: String
    @Binding var value: Double
    let step: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack {
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Button { value = max(range.lowerBound, value - step) } label: { Image(systemName: "minus") }
                .buttonStyle(.plain)
            Text(format(value)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).frame(minWidth: 50)
            Button { value = min(range.upperBound, value + step) } label: { Image(systemName: "plus") }
                .buttonStyle(.plain)
        }
    }
}
