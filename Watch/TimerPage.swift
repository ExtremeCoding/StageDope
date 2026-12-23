import SwiftUI

struct TimerPage: View {
    let settings: TimerSettings
    var title: String = ""
    /// When given (Quick Timer), the Digital Crown sets the par time while idle.
    var parAdjust: Binding<Double>? = nil
    /// Owned by the parent so the clock keeps running while other pages are shown.
    @ObservedObject var timer: StageTimer

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(Color(white: 0.2), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: ringFraction)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: ringFraction)
                VStack(spacing: 0) {
                    Text(statusText)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(statusColor)
                    Text(bigText)
                        .font(Theme.number(40))
                        .foregroundStyle(bigColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(subText)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.label)
                }
                .padding(.horizontal, 10)
            }
            .padding(.horizontal, 8)

            HStack(spacing: 6) {
                if timer.phase == .running {
                    Button {
                        timer.split()
                    } label: {
                        Image(systemName: "flag.fill")
                    }
                    .tint(Theme.windage)
                    .frame(width: 52)
                }
                Button(action: timer.primaryAction) {
                    Text(buttonTitle).font(.system(size: 17, weight: .bold))
                }
                .tint(buttonTint)
                .handGestureShortcut(.primaryAction)
            }
            .buttonStyle(.borderedProminent)
        }
        .navigationTitle(title)
        .onAppear { timer.configure(settings) }
        .onChange(of: settings) { _, s in timer.configure(s) }
        .modifier(CrownPar(parAdjust: parAdjust, enabled: timer.phase == .idle))
    }

    // MARK: Text & colors

    private var ringFraction: Double {
        timer.phase == .standby ? 1 : max(0, min(1, timer.fractionRemaining))
    }

    private var ringColor: Color {
        switch timer.phase {
        case .standby: return Theme.wind
        case .finished: return timer.timedOut ? Theme.danger : Theme.label
        default:
            if timer.remaining <= 5 { return Theme.danger }
            if timer.remaining <= 10 { return Theme.wind }
            return Theme.elevation
        }
    }

    private var statusText: String {
        switch timer.phase {
        case .idle: return "PAR"
        case .standby: return "STANDBY"
        case .running: return "REMAINING"
        case .finished: return timer.timedOut ? "TIME" : "STOPPED"
        }
    }

    private var statusColor: Color {
        switch timer.phase {
        case .standby: return Theme.wind
        case .finished: return timer.timedOut ? Theme.danger : Theme.label
        default: return Theme.label
        }
    }

    private var bigText: String {
        switch timer.phase {
        case .idle: return Fmt.clock(timer.par)
        case .standby: return String(Int(timer.standbyRemaining.rounded(.up)))
        case .running: return timer.remaining < 10 ? Fmt.clockTenths(timer.remaining) : Fmt.clock(timer.remaining.rounded(.up))
        case .finished: return Fmt.clockTenths(timer.elapsed)
        }
    }

    private var bigColor: Color {
        switch timer.phase {
        case .standby: return Theme.wind
        case .running: return timer.remaining <= 5 ? Theme.danger : (timer.remaining <= 10 ? Theme.wind : .white)
        case .finished: return timer.timedOut ? Theme.danger : .white
        default: return .white
        }
    }

    private var subText: String {
        switch timer.phase {
        case .idle:
            return settings.startDelay > 0 ? "delay \(settings.startDelay)s" + (settings.randomDelay > 0 ? "+\(settings.randomDelay)" : "") : "no delay"
        case .standby: return "par \(Fmt.clock(timer.par))"
        case .running:
            if let last = timer.splits.last { return "split \(timer.splits.count): \(Fmt.clockTenths(last))" }
            return "elapsed \(Fmt.clockTenths(timer.elapsed))"
        case .finished:
            if timer.timedOut { return "par \(Fmt.clock(timer.par))" }
            return "left \(Fmt.clockTenths(timer.remaining))"
        }
    }

    private var buttonTitle: String {
        switch timer.phase {
        case .idle: return "Start"
        case .standby: return "Cancel"
        case .running: return "Stop"
        case .finished: return "Reset"
        }
    }

    private var buttonTint: Color {
        switch timer.phase {
        case .idle: return Theme.elevation.opacity(0.8)
        case .standby: return .gray
        case .running: return Theme.danger
        case .finished: return .gray
        }
    }
}

private struct CrownPar: ViewModifier {
    let parAdjust: Binding<Double>?
    let enabled: Bool

    func body(content: Content) -> some View {
        if let parAdjust, enabled {
            content
                .focusable()
                .digitalCrownRotation(parAdjust, from: 10, through: 900, by: 5,
                                      sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        } else {
            content
        }
    }
}
