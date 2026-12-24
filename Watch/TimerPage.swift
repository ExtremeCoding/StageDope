import SwiftUI

struct TimerPage: View {
    let settings: TimerSettings
    var title: String = ""
    /// When given (Quick Timer), the Digital Crown sets the par time while idle.
    var parAdjust: Binding<Double>? = nil
    /// Owned by the parent so the clock keeps running while other pages are shown.
    @ObservedObject var timer: StageTimer

    var body: some View {
        VStack(spacing: 5) {
            Spacer(minLength: 0)
            Text(statusText)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(statusColor)
            Text(bigText)
                .font(Theme.number(timer.phase == .standby ? 64 : 54))
                .foregroundStyle(bigColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            SegmentBar(fraction: barFraction, color: barColor)
                .padding(.horizontal, 6)
            Text(subText)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.label)
            Spacer(minLength: 2)
            HStack(spacing: 10) {
                if timer.phase == .running {
                    Button(action: timer.split) {
                        Image(systemName: "flag.fill").font(.system(size: 14, weight: .bold))
                    }
                    .buttonStyle(PillButtonStyle(color: Theme.windage))
                }
                Button(action: timer.primaryAction) {
                    Text(buttonTitle)
                }
                .buttonStyle(PillButtonStyle(color: buttonColor, foreground: buttonForeground))
                .handGestureShortcut(.primaryAction)
            }
        }
        .padding(.bottom, 2)
        .navigationTitle(title)
        .onAppear { timer.configure(settings) }
        .onChange(of: settings) { _, s in timer.configure(s) }
        .modifier(CrownPar(parAdjust: parAdjust, enabled: timer.phase == .idle))
    }

    // MARK: Text & colors

    private var barFraction: Double {
        timer.phase == .standby ? 1 : max(0, min(1, timer.fractionRemaining))
    }

    private var barColor: Color {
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
        case .idle: return "PAR TIME"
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
            if settings.startDelay > 0 {
                return "delay \(settings.startDelay)s" + (settings.randomDelay > 0 ? " +0–\(settings.randomDelay)" : "")
            }
            return "no delay"
        case .standby: return "par \(Fmt.clock(timer.par))"
        case .running:
            if let last = timer.splits.last { return "split \(timer.splits.count)  \(Fmt.clockTenths(last))" }
            return "elapsed \(Fmt.clockTenths(timer.elapsed))"
        case .finished:
            if timer.timedOut { return "par \(Fmt.clock(timer.par))" }
            return "\(Fmt.clockTenths(timer.remaining)) left"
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

    private var buttonColor: Color {
        switch timer.phase {
        case .idle: return Theme.elevation
        case .running: return Theme.danger
        default: return Color(white: 0.3)
        }
    }

    private var buttonForeground: Color {
        timer.phase == .idle ? .black : .white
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
