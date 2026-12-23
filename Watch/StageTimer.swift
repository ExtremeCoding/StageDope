import Foundation
import WatchKit
import Combine

/// Countdown stage clock with standby delay, haptic alerts and splits.
/// Times come from wall-clock dates, so the display is right even after the
/// app was briefly suspended; an extended runtime session keeps it alive (and
/// the haptics firing) with the wrist down.
@MainActor
final class StageTimer: NSObject, ObservableObject {
    enum Phase: Equatable { case idle, standby, running, finished }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var now = Date()
    @Published private(set) var splits: [Double] = []

    private(set) var settings = TimerSettings()
    private var standbyEnd = Date()
    private var startTime = Date()
    private var stopTime: Date?
    private var ticker: AnyCancellable?
    private var firedMarks = Set<Int>()
    private var lastStandbyTick = Int.max
    private var runtime: WKExtendedRuntimeSession?

    func configure(_ s: TimerSettings) {
        guard phase == .idle || phase == .finished else { return }
        settings = s
        reset()
    }

    // MARK: Derived values

    var par: Double { Double(max(settings.parTime, 1)) }

    var elapsed: Double {
        switch phase {
        case .idle, .standby: return 0
        case .running: return min(now.timeIntervalSince(startTime), par)
        case .finished: return min((stopTime ?? now).timeIntervalSince(startTime), par)
        }
    }

    var remaining: Double { par - elapsed }

    var standbyRemaining: Double { max(0, standbyEnd.timeIntervalSince(now)) }

    /// 1 → 0 as the stage runs.
    var fractionRemaining: Double { phase == .idle ? 1 : remaining / par }

    var timedOut: Bool { phase == .finished && remaining <= 0.05 }

    // MARK: Controls

    func primaryAction() {
        switch phase {
        case .idle: arm()
        case .standby: reset()
        case .running: stop()
        case .finished: reset()
        }
    }

    func split() {
        guard phase == .running else { return }
        splits.append(elapsed)
        WKInterfaceDevice.current().play(.click)
    }

    func reset() {
        ticker = nil
        stopTime = nil
        splits = []
        firedMarks = []
        lastStandbyTick = .max
        phase = .idle
        endRuntime()
    }

    private func arm() {
        beginRuntime()
        splits = []
        firedMarks = []
        let extra = settings.randomDelay > 0 ? Double.random(in: 0...Double(settings.randomDelay)) : 0
        let delay = Double(max(settings.startDelay, 0)) + extra
        now = Date()
        if delay <= 0 {
            go()
        } else {
            standbyEnd = now.addingTimeInterval(delay)
            lastStandbyTick = Int(delay.rounded(.up)) + 1
            phase = .standby
            WKInterfaceDevice.current().play(.directionUp)
            startTicker()
        }
    }

    private func go() {
        startTime = Date()
        now = startTime
        phase = .running
        WKInterfaceDevice.current().play(.start)
        startTicker()
    }

    private func stop() {
        stopTime = Date()
        now = stopTime!
        phase = .finished
        ticker = nil
        WKInterfaceDevice.current().play(.stop)
        endRuntime()
    }

    private func timeUp() {
        stopTime = startTime.addingTimeInterval(par)
        phase = .finished
        ticker = nil
        WKInterfaceDevice.current().play(.failure)
        // A few more strong taps so it's felt under a sleeve / through recoil.
        Task { @MainActor [weak self] in
            for _ in 1...3 {
                try? await Task.sleep(nanoseconds: 600_000_000)
                WKInterfaceDevice.current().play(.retry)
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            if self?.phase == .finished { self?.endRuntime() }
        }
    }

    private func startTicker() {
        ticker = Timer.publish(every: 0.05, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] d in MainActor.assumeIsolated { self?.tick(d) } }
    }

    private func tick(_ d: Date) {
        now = d
        switch phase {
        case .standby:
            let left = standbyEnd.timeIntervalSince(d)
            if left <= 0 { go(); return }
            let whole = Int(left.rounded(.up))
            if whole < lastStandbyTick {
                lastStandbyTick = whole
                if whole <= 3 { WKInterfaceDevice.current().play(.click) }
            }
        case .running:
            let rem = par - d.timeIntervalSince(startTime)
            if rem <= 0 { timeUp(); return }
            let whole = Int(rem.rounded(.up))  // seconds shown on the clock
            if firedMarks.contains(whole) { return }
            if settings.alerts.contains(whole), whole < settings.parTime {
                firedMarks.insert(whole)
                WKInterfaceDevice.current().play(.notification)
            } else if whole <= settings.finalCountdown, whole < settings.parTime {
                firedMarks.insert(whole)
                WKInterfaceDevice.current().play(.click)
            }
        default:
            break
        }
    }

    // MARK: Background runtime

    private func beginRuntime() {
        guard runtime == nil else { return }
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        s.start()
        runtime = s
    }

    private func endRuntime() {
        runtime?.invalidate()
        runtime = nil
    }
}

extension StageTimer: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in
            if self.runtime === extendedRuntimeSession { self.runtime = nil }
        }
    }
}
