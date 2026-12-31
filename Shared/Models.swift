import Foundation

// MARK: - Units

enum AngularUnit: String, Codable, CaseIterable, Identifiable {
    case mil = "MIL"
    case moa = "MOA"
    var id: String { rawValue }
}

enum DistanceUnit: String, Codable, CaseIterable, Identifiable {
    case yards = "yd"
    case meters = "m"
    var id: String { rawValue }
}

enum WindSpeedUnit: String, Codable, CaseIterable, Identifiable {
    case mph = "mph"
    case mps = "m/s"
    var id: String { rawValue }
}

struct UnitSettings: Codable, Equatable {
    var angular: AngularUnit = .mil
    var distance: DistanceUnit = .yards
    var wind: WindSpeedUnit = .mph
}

// MARK: - Wind

/// A wind call: speed, clock direction it comes FROM, and optional gust.
struct WindCall: Codable, Equatable {
    var speed: Double = 0
    var gust: Double? = nil
    /// Clock direction the wind comes from (12 = head, 3 = from the right, 6 = tail, 9 = from the left).
    var clock: Int = 3
    var notes: String = ""
    /// Exact direction it comes from, degrees clockwise from the target line (live wind meter).
    /// nil = use the whole-hour `clock`.
    var degrees: Double? = nil

    var isSet: Bool { speed > 0 || gust != nil || !notes.isEmpty }

    /// Direction for the solver and the dial: the exact angle when known, else the clock hour.
    var angleDeg: Double { degrees ?? Double(clock % 12) * 30 }
}

// MARK: - Dope card content

/// One target (or target array) on a stage.
struct Target: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String = ""
    var distance: Double = 0
    /// Target size in inches (e.g. 12 for a 12" plate); 0 = not set.
    var sizeInches: Double = 0
    /// Elevation dial/hold, in the match's angular unit. Positive = up.
    var elevation: Double = 0
    /// Windage hold, in the match's angular unit. Negative = left, positive = right.
    var windage: Double = 0
    /// Optional per-target wind call; falls back to the stage wind when nil.
    var wind: WindCall? = nil
    var shots: Int = 0
    var position: String = ""
    var notes: String = ""
    /// true = show the typed elevation/windage (e.g. from a Kestrel); false = calculate.
    /// nil (older data): manual if numbers were typed or the rifle has no ballistics.
    var manual: Bool? = nil
    /// Shot angle up/down from level, degrees (calculated dope only).
    var angle: Double? = nil

    func isManual(rifle: RifleProfile) -> Bool {
        if rifle.ballistics == nil { return true }
        return manual ?? (elevation != 0 || windage != 0)
    }
}

/// Haptic/beep alerts while the stage clock runs, in seconds remaining.
struct TimerSettings: Codable, Equatable {
    /// Par / stage time in seconds.
    var parTime: Int = 90
    /// Countdown before the start signal, in seconds (0 = start right away).
    var startDelay: Int = 5
    /// Random extra delay (0...n s) added to the start delay, like a shot timer.
    var randomDelay: Int = 0
    /// Seconds-remaining marks that get a haptic.
    var alerts: [Int] = [60, 30, 10]
    /// Tick every second during the last N seconds.
    var finalCountdown: Int = 5
}

struct Stage: Codable, Identifiable, Equatable {
    var id = UUID()
    var number: Int = 1
    var name: String = ""
    var timer = TimerSettings()
    var wind = WindCall()
    /// Free-text stage brief: positions, sequence, round count, props.
    var brief: String = ""
    var roundCount: Int = 0
    var targets: [Target] = []
}

/// A range/elevation row of a rifle's general dope table.
struct DopeRow: Codable, Identifiable, Equatable {
    var id = UUID()
    var distance: Double = 0
    var elevation: Double = 0
    /// Wind hold for a full-value 10 mph (or 5 m/s) wind.
    var windPerTen: Double = 0
}

struct RifleProfile: Codable, Equatable {
    /// Which rifle in the phone's Rifles list this is (nil = typed into one match only).
    var libraryID: UUID? = nil
    /// Units its zero, dope table and range card are written in; a match that uses the rifle takes these.
    var units: UnitSettings? = nil
    var name: String = ""
    var cartridge: String = ""
    var zero: Double = 100
    var notes: String = ""
    var dope: [DopeRow] = []
    /// Bullet data for the solver; nil = no calculator, use typed dope only.
    var ballistics: Ballistics? = nil
    /// Watch range card distances (match distance unit).
    var cardStart: Double? = nil
    var cardEnd: Double? = nil
    var cardStep: Double? = nil

    var label: String {
        [name, cartridge].filter { !$0.isEmpty }.joined(separator: " : ")
    }

    var cardDistances: [Double] {
        let a = cardStart ?? 100, b = cardEnd ?? 1000, st = max(cardStep ?? 50, 5)
        guard b >= a else { return [a] }
        return Array(stride(from: a, through: b, by: st))
    }
}

struct Match: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String = "New Match"
    var date: Date = Date()
    var location: String = ""
    var units = UnitSettings()
    var rifle = RifleProfile()
    var stages: [Stage] = []
}

/// Everything the phone sends to the watch.
struct SyncPayload: Codable, Equatable {
    var matches: [Match] = []
    var activeMatchID: UUID? = nil
    /// The phone's saved rifles. Optional so older saved data still loads.
    var rifles: [RifleProfile]? = nil
    var defaultTimer = TimerSettings()
    var updated: Date = Date()
}

// MARK: - Formatting

enum Fmt {
    static func angle(_ v: Double, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", abs(v))
    }

    /// "U 4.2" / "D 0.3"
    static func elevation(_ v: Double, unit: AngularUnit) -> String {
        guard v.isFinite else { return "—" }
        let d = unit == .mil ? 1 : 2
        if v == 0 { return "0" }
        return (v > 0 ? "U " : "D ") + angle(v, decimals: d)
    }

    /// "L 0.4" / "R 1.1"
    static func windage(_ v: Double, unit: AngularUnit) -> String {
        guard v.isFinite else { return "—" }
        let d = unit == .mil ? 1 : 2
        if v == 0 { return "0" }
        return (v < 0 ? "L " : "R ") + angle(v, decimals: d)
    }

    static func distance(_ v: Double, unit: DistanceUnit) -> String {
        v == 0 ? "—" : "\(Int(v.rounded()))\(unit.rawValue)"
    }

    static func wind(_ w: WindCall, unit: WindSpeedUnit) -> String {
        var s = "\(trim(w.speed))"
        if let g = w.gust, g > 0 { s += "–\(trim(g))" }
        return "\(s) \(unit.rawValue) @ \(w.clock):00"
    }

    /// Arrow + magnitude + letter pieces for dope display, e.g. ("↑", "2.3", "U").
    static func elevParts(_ v: Double, unit: AngularUnit) -> (String, String, String) {
        guard v.isFinite else { return ("", "—", "") }
        let d = unit == .mil ? 1 : 2
        if abs(v) < 0.05 { return ("", "0", "") }
        return v > 0 ? ("↑", angle(v, decimals: d), "U") : ("↓", angle(v, decimals: d), "D")
    }

    static func windParts(_ v: Double, unit: AngularUnit) -> (String, String, String) {
        guard v.isFinite else { return ("", "—", "") }
        let d = unit == .mil ? 1 : 2
        if abs(v) < 0.05 { return ("", "0", "") }
        return v < 0 ? ("←", angle(v, decimals: d), "L") : ("→", angle(v, decimals: d), "R")
    }

    static func grouped(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? String(Int(v))
    }

    static func clock(_ seconds: Double) -> String {
        let t = max(0, seconds)
        let m = Int(t) / 60
        let s = Int(t) % 60
        return String(format: "%d:%02d", m, s)
    }

    static func clockTenths(_ seconds: Double) -> String {
        let t = max(0, seconds)
        let m = Int(t) / 60
        let s = t - Double(m * 60)
        return String(format: "%d:%04.1f", m, s)
    }

    static func trim(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
