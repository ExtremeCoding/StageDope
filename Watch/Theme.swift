import SwiftUI

/// High-contrast, glanceable styling: black background, big rounded digits,
/// one color per kind of number.
enum Theme {
    static let elevation = Color(red: 0.35, green: 0.85, blue: 0.40)   // green
    static let windage = Color(red: 0.30, green: 0.80, blue: 1.00)     // cyan
    static let wind = Color(red: 1.00, green: 0.58, blue: 0.22)        // orange
    static let distance = Color(red: 1.00, green: 0.58, blue: 0.22)    // orange
    static let label = Color(white: 0.6)
    static let card = Color(white: 0.15)
    static let rule = Color(white: 0.25)
    static let danger = Color(red: 1.0, green: 0.30, blue: 0.25)
    static let auto = Color(red: 0.35, green: 0.85, blue: 0.40)

    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct LabeledValue: View {
    let label: String
    let value: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.label)
            Text(value)
                .font(Theme.number(size))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

/// "↑ 2.3 U" in the live-fire style: arrow, big number, letter.
struct DopeNumber: View {
    let parts: (String, String, String)
    let color: Color
    var size: CGFloat = 34

    var body: some View {
        // Large sizes use the rounded face (narrow decimal point) so two columns fit side by side.
        let big = size >= 40
        HStack(alignment: .firstTextBaseline, spacing: big ? 1 : 2) {
            Text(parts.0)
                .font(.system(size: size * (big ? 0.45 : 0.55), weight: .semibold))
                .foregroundStyle(color)
            Text(parts.1)
                .font(big ? Theme.number(size, weight: .bold) : Theme.mono(size, weight: .bold))
                .foregroundStyle(.white)
            Text(parts.2)
                .font(.system(size: size * (big ? 0.42 : 0.5), weight: .bold))
                .foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// Compact "↑7.9ᵁ" used in range card rows.
struct SmallDope: View {
    let parts: (String, String, String)
    let color: Color
    var size: CGFloat = 19

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(parts.0 + parts.1)
                .font(Theme.number(size, weight: .semibold))
            Text(parts.2)
                .font(.system(size: size * 0.5, weight: .bold))
                .baselineOffset(size * 0.35)
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Clock face showing where the wind blows from (12 = toward the target) with its speed.
struct WindDial: View {
    let wind: WindCall
    let unit: WindSpeedUnit
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            Circle().stroke(Theme.rule, lineWidth: 1.5)
            ForEach([12, 3, 6, 9], id: \.self) { h in
                Text("\(h)")
                    .font(.system(size: size * 0.17, weight: .semibold))
                    .foregroundStyle(Theme.label)
                    .offset(x: size * 0.36 * sin(Double(h % 12) * .pi / 6),
                            y: -size * 0.36 * cos(Double(h % 12) * .pi / 6))
            }
            if wind.speed > 0 {
                Image(systemName: "arrow.down")
                    .font(.system(size: size * 0.38, weight: .heavy))
                    .foregroundStyle(Theme.danger)
                    .rotationEffect(.degrees(wind.angleDeg))
            } else {
                Text("calm").font(.system(size: size * 0.2)).foregroundStyle(Theme.label)
            }
        }
        .frame(width: size, height: size)
    }
}

struct WindArrow: View {
    let clock: Int
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: size, weight: .bold))
            .rotationEffect(.degrees(Double(clock % 12) * 30))
            .foregroundStyle(Theme.wind)
    }
}

/// Small capsule button that doesn't fill the screen.
struct PillButtonStyle: ButtonStyle {
    var color: Color
    var foreground: Color = .black
    var padding: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, padding)
            .frame(height: 32)
            .background(color.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
    }
}

/// Segmented countdown bar: segments go dark from the right as time runs out.
struct SegmentBar: View {
    let fraction: Double
    let color: Color
    var segments: Int = 12

    var body: some View {
        let lit = Int((fraction * Double(segments)).rounded(.up))
        HStack(spacing: 2.5) {
            ForEach(0..<segments, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(i < lit ? color : Color(white: 0.2))
            }
        }
        .frame(height: 9)
    }
}

extension WindCall {
    func short(_ unit: WindSpeedUnit) -> String {
        speed > 0 ? "\(Fmt.trim(speed))\(unit.rawValue) @ \(clock):00" : "calm"
    }
}

/// Digital Crown control that moves a value one whole step per crown click.
/// (Binding the crown straight to a value with a large `by:` makes small turns
/// snap back to the old value.) Takes the crown's focus while `enabled`.
struct CrownSteps: ViewModifier {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var enabled = true
    @State private var index: Double = 0
    @FocusState private var focused: Bool

    private var maxIndex: Double { ((range.upperBound - range.lowerBound) / step).rounded(.down) }

    func body(content: Content) -> some View {
        content
            .focusable(enabled)
            .focused($focused)
            .digitalCrownRotation($index, from: 0, through: maxIndex, by: 1,
                                  sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onAppear {
                sync()
                if enabled { focused = true }
            }
            .onChange(of: index) { _, i in
                let v = range.lowerBound + min(max(i.rounded(), 0), maxIndex) * step
                if abs(v - value) > step / 2 { value = v }
            }
            .onChange(of: value) { _, _ in sync() }
            .onChange(of: enabled) { _, e in
                sync()
                focused = e
            }
    }

    private func sync() {
        let i = min(max(((value - range.lowerBound) / step).rounded(), 0), maxIndex)
        if abs(i - index) >= 1 { index = i }
    }
}

extension View {
    func crownSteps(_ value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                    enabled: Bool = true) -> some View {
        modifier(CrownSteps(value: value, range: range, step: step, enabled: enabled))
    }
}
