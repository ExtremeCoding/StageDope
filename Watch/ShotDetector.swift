import Foundation
import AVFoundation
import CoreMotion
import WatchKit
import Combine

/// Detects your own shots from the watch microphone (the bang) plus the accelerometer
/// (the recoil jolt in your wrist). A shot from the next bay is just as loud, but it
/// doesn't jolt your wrist, so "Sound + motion" only counts a bang that comes with a jolt.
///
/// This is the test version: it logs every sound event and every motion event, shows
/// whether they paired up, and lets you tune the thresholds in the field.
///
/// Timing: audio buffers carry a host time and accelerometer samples carry seconds since
/// boot; both run off the same clock (`ProcessInfo.systemUptime`), so events can be
/// paired directly. Audio arrives in ~0.1 s buffers and the accelerometer runs at
/// 100 Hz (the most CMMotionManager gives without a HealthKit workout), so events are
/// held for `settle` seconds before they are paired and logged.
@MainActor
final class ShotDetector: ObservableObject {
    static let shared = ShotDetector()

    enum Mode: String, CaseIterable, Identifiable {
        case both, sound, motion
        var id: String { rawValue }
        var label: String {
            switch self {
            case .both: return "Sound + motion"
            case .sound: return "Sound only"
            case .motion: return "Motion only"
            }
        }
    }

    enum Kind { case both, sound, motion }

    struct Entry: Identifiable {
        let id = UUID()
        /// Seconds since Start.
        let t: Double
        let kind: Kind
        /// Counts as a shot in the current mode.
        var counted: Bool
        let db: Double?
        let g: Double?
        /// Motion time minus sound time, ms.
        let offsetMs: Double?
        /// How long the sound stayed over the threshold, ms (own shot vs. the next bay).
        var spanMs: Double? = nil
        /// For a sound with no jolt: the biggest motion within ±`nearSpan` of it, so a
        /// threshold that is just too high shows up in the log.
        var nearG: Double? = nil
        /// Would have counted, but came inside the lockout after a shot.
        var locked = false
    }

    // MARK: Settings
    @Published var mode: Mode { didSet { save() } }
    /// Sound trigger, dB below full scale (0 = the mic maxed out).
    @Published var soundThresholdDb: Double { didSet { save() } }
    /// Motion trigger, g away from the 1 g of gravity.
    @Published var motionThresholdG: Double { didSet { save() } }
    /// How far apart the bang and the jolt may be and still pair up, ms.
    @Published var windowMs: Double { didSet { save() } }
    @Published var haptic: Bool { didSet { save() } }
    /// After a counted shot, nothing else counts for this long (s): the bullet hitting
    /// steel and the echo off the berm come back 0.5-2.5 s later and are just as loud.
    @Published var lockoutS: Double { didSet { save() } }

    // MARK: State
    @Published private(set) var running = false
    @Published private(set) var error: String?
    @Published private(set) var log: [Entry] = []
    @Published private(set) var shots = 0
    @Published private(set) var soundOnly = 0
    @Published private(set) var motionOnly = 0
    /// Live levels, the peak over the last UI tick.
    @Published private(set) var soundDb: Double = -90
    @Published private(set) var motionG: Double = 0
    /// Highest levels since Start (for setting thresholds).
    @Published private(set) var maxDb: Double = -90
    @Published private(set) var maxG: Double = 0
    /// Last ~4 s of levels, oldest first, one value per UI tick.
    @Published private(set) var soundHistory: [Double] = Array(repeating: -90, count: historyCount)
    @Published private(set) var motionHistory: [Double] = Array(repeating: 0, count: historyCount)

    /// Accelerometer rate in use (800 with a workout session, else 100), 0 = not running.
    @Published private(set) var motionRateHz: Double = 0

    static let historyCount = 80
    static let tick: TimeInterval = 0.05
    /// A new sound event can't start sooner than this after the last one (echoes, baffle ring).
    static let soundRefractory: TimeInterval = 0.4
    /// A new jolt can't start sooner than this after the last one.
    static let motionRefractory: TimeInterval = 0.15
    /// Window searched for the biggest motion around a lone sound.
    static let nearSpan: TimeInterval = 0.1

    /// Hold raw events this long before pairing them: audio buffer latency, plus the ~1 s
    /// batches the 800 Hz accelerometer arrives in.
    private var settle: TimeInterval { highRateActive ? 1.6 : 0.5 }

    private let core = DetectorCore()
    private let engine = AVAudioEngine()
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var highRate: HighRateMotion?
    private var highRateActive = false
    private var timer: Timer?
    private var startUptime: TimeInterval = 0
    private var pendingSound: [DetectorCore.Event] = []
    private var pendingMotion: [DetectorCore.Event] = []
    /// Last few seconds of raw motion (uptime, g off 1 g), for `nearG`.
    private var recentMotion: [DetectorCore.Sample] = []
    /// Ignore motion until this uptime (our own haptic shakes the watch).
    private var muteMotionUntil: TimeInterval = 0
    /// Time (since Start) of the last counted shot, for the lockout.
    private var lastCountedT = -Double.infinity

    private init() {
        let d = UserDefaults.standard
        mode = Mode(rawValue: d.string(forKey: "shot.mode") ?? "") ?? .both
        soundThresholdDb = d.object(forKey: "shot.db") as? Double ?? -3
        motionThresholdG = d.object(forKey: "shot.g") as? Double ?? 2.5
        windowMs = d.object(forKey: "shot.window") as? Double ?? 60
        lockoutS = d.object(forKey: "shot.lockout") as? Double ?? 2.5
        haptic = d.object(forKey: "shot.haptic") as? Bool ?? true
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.qualityOfService = .userInteractive
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(mode.rawValue, forKey: "shot.mode")
        d.set(soundThresholdDb, forKey: "shot.db")
        d.set(motionThresholdG, forKey: "shot.g")
        d.set(windowMs, forKey: "shot.window")
        d.set(lockoutS, forKey: "shot.lockout")
        d.set(haptic, forKey: "shot.haptic")
        pushThresholds()
    }

    private func pushThresholds() {
        core.setThresholds(soundLinear: pow(10, soundThresholdDb / 20),
                           motionG: motionThresholdG,
                           soundRefractory: Self.soundRefractory,
                           motionRefractory: Self.motionRefractory)
    }

    // MARK: Start / stop

    func start() {
        guard !running else { return }
        error = nil
        AVAudioApplication.requestRecordPermission { granted in
            Task { @MainActor in
                if granted { self.begin() } else { self.error = "Microphone not allowed. Turn it on in the Watch app › Privacy." }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        timer?.invalidate()
        timer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false)
        stopMotion()
        resolve(flushAll: true)
        recentMotion = []
    }

    private func stopMotion() {
        motion.stopAccelerometerUpdates()
        highRate?.stop()
        highRate = nil
        highRateActive = false
        motionRateHz = 0
        RuntimeKeeper.shared.release("shots")
    }

    func clear() {
        log = []
        shots = 0; soundOnly = 0; motionOnly = 0
        maxDb = -90; maxG = 0
        lastCountedT = -.infinity
        startUptime = ProcessInfo.processInfo.systemUptime
    }

    private func begin() {
        pushThresholds()
        core.reset()
        pendingSound = []; pendingMotion = []
        clear()

        do {
            let session = AVAudioSession.sharedInstance()
            // .measurement turns off the automatic gain and voice processing, so a bang
            // reads the same every time instead of the gain pumping after each shot.
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                error = "No microphone input"
                return
            }
            let core = self.core
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, when in
                core.process(buffer: buffer, when: when)
            }
            engine.prepare()
            try engine.start()
        } catch {
            self.error = "Mic: \(error.localizedDescription)"
            engine.inputNode.removeTap(onBus: 0)
            return
        }

        if HighRateMotion.isSupported {
            startHighRate()
        } else {
            startLowRate()
        }

        running = true
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { _ in
            Task { @MainActor in self.onTick() }
        }
    }

    /// 800 Hz through a workout session; falls back to 100 Hz if that can't start.
    private func startHighRate() {
        let hr = HighRateMotion()
        let core = self.core
        hr.onSample = { x, y, z, t in core.process(x: x, y: y, z: z, t: t) }
        hr.onStarted = { rate in
            Task { @MainActor in
                guard self.running, self.highRate === hr else { return }
                self.highRateActive = true
                self.motionRateHz = rate
            }
        }
        hr.onFailed = { message in
            Task { @MainActor in
                guard self.running, self.highRate === hr else { return }
                hr.stop()
                self.highRate = nil
                self.highRateActive = false
                self.error = message + " (using 100 Hz)"
                self.startLowRate()
            }
        }
        highRate = hr
        hr.start()
    }

    private func startLowRate() {
        guard motion.isAccelerometerAvailable else {
            error = "No accelerometer"
            return
        }
        motion.accelerometerUpdateInterval = 0.01
        let core = self.core
        motion.startAccelerometerUpdates(to: motionQueue) { data, _ in
            guard let a = data?.acceleration, let ts = data?.timestamp else { return }
            core.process(x: a.x, y: a.y, z: a.z, t: ts)
        }
        motionRateHz = 100
        // A workout session keeps the app running on its own; this is only needed without one.
        RuntimeKeeper.shared.acquire("shots")
    }

    // MARK: Pairing

    private func onTick() {
        let snap = core.drain()
        recentMotion += snap.samples
        if let last = recentMotion.last?.t, let first = recentMotion.first?.t, last - first > 5 {
            recentMotion.removeFirst(recentMotion.firstIndex { $0.t >= last - 4 } ?? 0)
        }
        soundDb = snap.soundPeak > 0 ? max(20 * log10(snap.soundPeak), -90) : -90
        motionG = snap.motionPeak
        maxDb = max(maxDb, soundDb)
        maxG = max(maxG, motionG)
        soundHistory.removeFirst(); soundHistory.append(soundDb)
        motionHistory.removeFirst(); motionHistory.append(motionG)

        pendingSound += snap.sound
        pendingMotion += snap.motion.filter { $0.t >= muteMotionUntil }
        resolve(flushAll: false)
    }

    private func resolve(flushAll: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let window = windowMs / 1000
        let cutoff = flushAll ? .infinity : now - settle
        var newEntries: [Entry] = []

        // Sound events old enough that any matching jolt has arrived.
        while let s = pendingSound.first, s.t + window <= cutoff {
            pendingSound.removeFirst()
            if let i = pendingMotion.indices.min(by: { abs(pendingMotion[$0].t - s.t) < abs(pendingMotion[$1].t - s.t) }),
               abs(pendingMotion[i].t - s.t) <= window {
                let m = pendingMotion.remove(at: i)
                newEntries.append(Entry(t: s.t - startUptime, kind: .both, counted: true,
                                        db: db(s.peak), g: m.peak, offsetMs: (m.t - s.t) * 1000,
                                        spanMs: s.spanMs))
            } else {
                let near = recentMotion.lazy
                    .filter { abs($0.t - s.t) <= Self.nearSpan }
                    .map(\.g).max()
                newEntries.append(Entry(t: s.t - startUptime, kind: .sound, counted: mode == .sound,
                                        db: db(s.peak), g: nil, offsetMs: nil,
                                        spanMs: s.spanMs, nearG: near))
            }
        }
        // Jolts with no bang close enough.
        while let m = pendingMotion.first, m.t + window <= cutoff,
              !pendingSound.contains(where: { abs($0.t - m.t) <= window }) {
            pendingMotion.removeFirst()
            newEntries.append(Entry(t: m.t - startUptime, kind: .motion, counted: mode == .motion,
                                    db: nil, g: m.peak, offsetMs: nil))
        }

        guard !newEntries.isEmpty else { return }
        newEntries.sort { $0.t < $1.t }
        // Anything inside the lockout after a counted shot is a hit or an echo: tag it,
        // even if it wouldn't have counted anyway, so the log shows what it was.
        for i in newEntries.indices {
            if newEntries[i].t - lastCountedT < lockoutS {
                newEntries[i].counted = false
                newEntries[i].locked = true
            } else if newEntries[i].counted {
                lastCountedT = newEntries[i].t
            }
        }
        for e in newEntries {
            switch e.kind {
            case .both: if e.counted { shots += 1 }
            case .sound: soundOnly += 1; if e.counted { shots += 1 }
            case .motion: motionOnly += 1; if e.counted { shots += 1 }
            }
        }
        log.insert(contentsOf: newEntries.reversed(), at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }

        if haptic, running, newEntries.contains(where: { $0.counted }) {
            WKInterfaceDevice.current().play(.click)
            muteMotionUntil = now + 0.3
        }
    }

    private func db(_ linear: Double) -> Double { linear > 0 ? 20 * log10(linear) : -90 }
}

/// Runs on the audio and motion threads; everything inside is guarded by one lock.
final class DetectorCore: @unchecked Sendable {
    struct Event {
        var t: TimeInterval
        var peak: Double
        /// Sound only: ms over the threshold in the `spanWindow` after the trigger.
        var spanMs: Double? = nil
    }
    struct Sample { var t: TimeInterval; var g: Double }
    struct Snapshot {
        var soundPeak: Double
        var motionPeak: Double
        var sound: [Event]
        var motion: [Event]
        var samples: [Sample]
    }

    private let lock = NSLock()
    private var soundThr = 0.7
    private var motionThr = 2.5
    private var soundRefractory = 0.4
    private var motionRefractory = 0.15

    private var soundPeak = 0.0
    private var motionPeak = 0.0
    private var sound: [Event] = []
    private var motion: [Event] = []
    private var samples: [Sample] = []
    private var lastSoundT = -Double.infinity
    private var lastMotionT = -Double.infinity
    /// After a trigger, keep raising that event's peak for this long.
    private let peakSpan = 0.03
    /// How long after a sound trigger its time over the threshold is counted.
    private let spanWindow = 0.1

    func setThresholds(soundLinear: Double, motionG: Double, soundRefractory: Double, motionRefractory: Double) {
        lock.lock(); defer { lock.unlock() }
        soundThr = soundLinear
        motionThr = motionG
        self.soundRefractory = soundRefractory
        self.motionRefractory = motionRefractory
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        soundPeak = 0; motionPeak = 0
        sound = []; motion = []; samples = []
        lastSoundT = -.infinity; lastMotionT = -.infinity
    }

    func process(buffer: AVAudioPCMBuffer, when: AVAudioTime) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        let rate = buffer.format.sampleRate
        guard n > 0, rate > 0 else { return }
        let duration = Double(n) / rate
        let t0 = when.isHostTimeValid
            ? AVAudioTime.seconds(forHostTime: when.hostTime)
            : ProcessInfo.processInfo.systemUptime - duration
        let block = max(Int(rate / 1000), 1)   // 1 ms blocks

        lock.lock(); defer { lock.unlock() }
        var i = 0
        while i < n {
            let end = min(i + block, n)
            var peak: Float = 0
            for k in i..<end { peak = max(peak, abs(data[k])) }
            let p = Double(peak)
            let t = t0 + Double(i) / rate
            soundPeak = max(soundPeak, p)
            if p >= soundThr {
                let blockMs = Double(end - i) / rate * 1000
                if t - lastSoundT >= soundRefractory {
                    sound.append(Event(t: t, peak: p, spanMs: blockMs))
                    lastSoundT = t
                } else if let last = sound.indices.last, sound[last].t == lastSoundT {
                    if t - lastSoundT <= peakSpan { sound[last].peak = max(sound[last].peak, p) }
                    if t - lastSoundT <= spanWindow { sound[last].spanMs = (sound[last].spanMs ?? 0) + blockMs }
                }
            }
            i = end
        }
    }

    func process(x: Double, y: Double, z: Double, t: TimeInterval) {
        let dev = abs((x * x + y * y + z * z).squareRoot() - 1)
        lock.lock(); defer { lock.unlock() }
        motionPeak = max(motionPeak, dev)
        samples.append(Sample(t: t, g: dev))
        if dev >= motionThr {
            if t - lastMotionT >= motionRefractory {
                motion.append(Event(t: t, peak: dev))
                lastMotionT = t
            } else if t - lastMotionT <= peakSpan, let last = motion.indices.last, motion[last].t == lastMotionT {
                motion[last].peak = max(motion[last].peak, dev)
            }
        }
    }

    /// Hands over everything since the last call and starts a fresh level window.
    func drain() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        let s = Snapshot(soundPeak: soundPeak, motionPeak: motionPeak, sound: sound, motion: motion, samples: samples)
        soundPeak = 0; motionPeak = 0
        sound = []; motion = []; samples = []
        return s
    }
}
