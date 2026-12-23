import SwiftUI

/// High-contrast, glanceable dope-card styling: black background,
/// big rounded digits, one color per kind of number.
enum Theme {
    static let elevation = Color(red: 0.35, green: 0.95, blue: 0.45)   // green
    static let windage = Color(red: 0.30, green: 0.80, blue: 1.00)     // cyan
    static let wind = Color(red: 1.00, green: 0.72, blue: 0.20)        // amber
    static let distance = Color.white
    static let label = Color(white: 0.6)
    static let card = Color(white: 0.13)
    static let danger = Color(red: 1.0, green: 0.30, blue: 0.25)

    static func number(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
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

/// Small arrow showing where the wind comes from, on a clock face (12 = toward target).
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
