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
        let counted: Bool
        let db: Double?
        let g: Double?
        /// Motion time minus sound time, ms.
        let offsetMs: Double?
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

    static let historyCount = 80
    static let tick: TimeInterval = 0.05
    /// Hold raw events this long before pairing them (audio buffer + accelerometer batch latency).
    static let settle: TimeInterval = 0.5
    /// A new event of the same kind can't start sooner than this after the last one.
    static let refractory: TimeInterval = 0.15

    private let core = DetectorCore()
    private let engine = AVAudioEngine()
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var timer: Timer?
    private var startUptime: TimeInterval = 0
    private var pendingSound: [DetectorCore.Event] = []
    private var pendingMotion: [DetectorCore.Event] = []
    /// Ignore motion until this uptime (our own haptic shakes the watch).
    private var muteMotionUntil: TimeInterval = 0

    private init() {
        let d = UserDefaults.standard
        mode = Mode(rawValue: d.string(forKey: "shot.mode") ?? "") ?? .both
        soundThresholdDb = d.object(forKey: "shot.db") as? Double ?? -3
        motionThresholdG = d.object(forKey: "shot.g") as? Double ?? 2.5
        windowMs = d.object(forKey: "shot.window") as? Double ?? 60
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
        d.set(haptic, forKey: "shot.haptic")
        pushThresholds()
    }

    private func pushThresholds() {
        core.setThresholds(soundLinear: pow(10, soundThresholdDb / 20),
                           motionG: motionThresholdG,
                           refractory: Self.refractory)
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
        motion.stopAccelerometerUpdates()
        RuntimeKeeper.shared.release("shots")
        resolve(flushAll: true)
    }

    func clear() {
        log = []
        shots = 0; soundOnly = 0; motionOnly = 0
        maxDb = -90; maxG = 0
        startUptime = ProcessInfo.processInfo.systemUptime
    }

    private func begin() {
        pushThresholds()
        core.reset()
        pendingSound = []; pendingMotion = []
        clear()

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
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

        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 0.01
            let core = self.core
            motion.startAccelerometerUpdates(to: motionQueue) { data, _ in
                guard let a = data?.acceleration, let ts = data?.timestamp else { return }
                core.process(x: a.x, y: a.y, z: a.z, t: ts)
            }
        } else {
            error = "No accelerometer"
        }

        RuntimeKeeper.shared.acquire("shots")
        running = true
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { _ in
            Task { @MainActor in self.onTick() }
        }
    }

    // MARK: Pairing

    private func onTick() {
        let snap = core.drain()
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
        let cutoff = flushAll ? .infinity : now - Self.settle
        var newEntries: [Entry] = []

        // Sound events old enough that any matching jolt has arrived.
        while let s = pendingSound.first, s.t + window <= cutoff {
            pendingSound.removeFirst()
            if let i = pendingMotion.indices.min(by: { abs(pendingMotion[$0].t - s.t) < abs(pendingMotion[$1].t - s.t) }),
               abs(pendingMotion[i].t - s.t) <= window {
                let m = pendingMotion.remove(at: i)
                newEntries.append(Entry(t: s.t - startUptime, kind: .both, counted: true,
                                        db: db(s.peak), g: m.peak, offsetMs: (m.t - s.t) * 1000))
            } else {
                newEntries.append(Entry(t: s.t - startUptime, kind: .sound, counted: mode == .sound,
                                        db: db(s.peak), g: nil, offsetMs: nil))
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
        for e in newEntries {
            switch e.kind {
            case .both: shots += 1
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
    struct Event { var t: TimeInterval; var peak: Double }
    struct Snapshot {
        var soundPeak: Double
        var motionPeak: Double
        var sound: [Event]
        var motion: [Event]
    }

    private let lock = NSLock()
    private var soundThr = 0.7
    private var motionThr = 2.5
    private var refractory = 0.15

    private var soundPeak = 0.0
    private var motionPeak = 0.0
    private var sound: [Event] = []
    private var motion: [Event] = []
    private var lastSoundT = -Double.infinity
    private var lastMotionT = -Double.infinity
    /// After a trigger, keep raising that event's peak for this long.
    private let peakSpan = 0.03

    func setThresholds(soundLinear: Double, motionG: Double, refractory: Double) {
        lock.lock(); defer { lock.unlock() }
        soundThr = soundLinear
        motionThr = motionG
        self.refractory = refractory
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        soundPeak = 0; motionPeak = 0
        sound = []; motion = []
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
                if t - lastSoundT >= refractory {
                    sound.append(Event(t: t, peak: p))
                    lastSoundT = t
                } else if t - lastSoundT <= peakSpan, let last = sound.indices.last, sound[last].t == lastSoundT {
                    sound[last].peak = max(sound[last].peak, p)
                }
            }
            i = end
        }
    }

    func process(x: Double, y: Double, z: Double, t: TimeInterval) {
        let dev = abs((x * x + y * y + z * z).squareRoot() - 1)
        lock.lock(); defer { lock.unlock() }
        motionPeak = max(motionPeak, dev)
        if dev >= motionThr {
            if t - lastMotionT >= refractory {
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
        let s = Snapshot(soundPeak: soundPeak, motionPeak: motionPeak, sound: sound, motion: motion)
        soundPeak = 0; motionPeak = 0
        sound = []; motion = []
        return s
    }
}
