import Foundation

// MARK: - Inputs

enum DragModel: String, Codable, CaseIterable, Identifiable {
    case g1 = "G1"
    case g7 = "G7"
    var id: String { rawValue }
}

/// Bullet/rifle data for the solver. Imperial units, as printed on boxes and in load books.
struct Ballistics: Codable, Equatable {
    var dragModel: DragModel = .g7
    var bc: Double = 0.243
    /// Muzzle velocity, fps.
    var muzzleVelocity: Double = 2650
    /// Bullet weight, grains.
    var bulletWeight: Double = 168
    /// Center of bore to center of scope, inches.
    var sightHeight: Double = 1.75
    /// Inches per turn; 0 = skip spin drift.
    var twistRate: Double = 0
    var rightTwist: Bool = true
    /// Bullet length and diameter, inches (for spin drift; both needed).
    var bulletLength: Double = 0
    var bulletDiameter: Double = 0.308
    /// The bullet picked from the phone's library (BulletSpec.id), if any.
    var bulletName: String? = nil
}

/// Air at the firing point. Pressure is STATION pressure (what the barometer reads
/// where you stand), not the sea-level-corrected number from a weather report.
struct Atmosphere: Equatable {
    var tempF: Double = 59
    var pressureInHg: Double = 29.92
    var humidity: Double = 0     // percent

    static let standard = Atmosphere()

    var tempK: Double { (tempF - 32) * 5 / 9 + 273.15 }

    /// Air density, kg/m³ (dry air + water vapor).
    var density: Double {
        let tc = tempK - 273.15
        let p = pressureInHg * 3386.389
        let psat = 610.78 * pow(10, 7.5 * tc / (tc + 237.3))
        let pv = max(0, min(100, humidity)) / 100 * psat
        return (p - pv) / (287.058 * tempK) + pv / (461.495 * tempK)
    }

    /// Speed of sound, m/s.
    var speedOfSound: Double { sqrt(1.4 * 287.058 * tempK) }

    /// Density altitude, feet.
    var densityAltitudeFt: Double {
        44330.8 * (1 - pow(density / 1.225, 0.234969)) * 3.28084
    }
}

// MARK: - Output

struct DopeSolution: Equatable {
    var distanceYards: Double
    /// Radians. Positive = dial/hold up.
    var elevation: Double
    /// Radians. Positive = dial/hold right.
    var windage: Double
    var velocityFps: Double
    var energyFtLb: Double
    var timeOfFlight: Double
    /// True when the bullet went subsonic before this distance.
    var transonic: Bool

    func elevation(in unit: AngularUnit) -> Double { Self.convert(elevation, unit) }
    func windage(in unit: AngularUnit) -> Double { Self.convert(windage, unit) }

    static func convert(_ rad: Double, _ unit: AngularUnit) -> Double {
        unit == .mil ? rad * 1000 : rad * 3437.747
    }
}

// MARK: - Solver

/// Point-mass trajectory solver using the standard G1/G7 drag tables.
enum Solver {
    private static let g = 9.80665

    /// - Parameters:
    ///   - zeroYards: zero distance (in yards).
    ///   - windSpeedMph: full wind speed; direction from `windAngleDeg` (0 = headwind, 90 = from the right).
    ///   - angleDeg: shot angle up/down from level.
    static func solve(_ b: Ballistics, zeroYards: Double, atmosphere: Atmosphere,
                      windSpeedMph: Double, windAngleDeg: Double, angleDeg: Double = 0,
                      distancesYards: [Double]) -> [DopeSolution] {
        guard b.bc > 0, b.muzzleVelocity > 0, !distancesYards.isEmpty else { return [] }
        let zeroM = max(zeroYards, 10) * 0.9144
        let launch = zeroAngle(b, zeroM: zeroM, atmosphere: atmosphere)
        let theta = windAngleDeg * .pi / 180
        let w = windSpeedMph * 0.44704
        // Air velocity (where the air is moving to): x downrange, z to the right.
        let wind = (x: -w * cos(theta), z: -w * sin(theta))
        let targets = distancesYards.map { $0 * 0.9144 }
        let samples = fly(b, launch: launch, atmosphere: atmosphere, wind: wind,
                          angle: angleDeg * .pi / 180, stops: targets)
        let sg = stability(b, atmosphere: atmosphere)
        return zip(distancesYards, samples).map { yd, s in
            var z = s.z
            if let sg, s.t > 0 {
                let drift = 1.25 * (sg + 1.2) * pow(s.t, 1.83) * 0.0254   // Litz, inches → m
                z += b.rightTwist ? drift : -drift
            }
            let x = max(s.x, 0.01)
            let vFps = s.v / 0.3048
            return DopeSolution(
                distanceYards: yd,
                elevation: -atan2(s.y, x),
                windage: -atan2(z, x),
                velocityFps: vFps,
                energyFtLb: b.bulletWeight * vFps * vFps / 450_240,
                timeOfFlight: s.t,
                transonic: s.minMach < 1.0)
        }
    }

    // MARK: Internals

    private struct Sample { var x, y, z, v, t, minMach: Double }

    /// Bore angle that puts the bullet on the line of sight at the zero distance.
    private static func zeroAngle(_ b: Ballistics, zeroM: Double, atmosphere: Atmosphere) -> Double {
        var a = (b.sightHeight * 0.0254) / zeroM
        for _ in 0..<8 {
            guard let s = fly(b, launch: a, atmosphere: atmosphere, wind: (0, 0), angle: 0, stops: [zeroM]).first
            else { break }
            let err = s.y
            if abs(err) < 0.00005 { break }
            a -= err / zeroM
        }
        return a
    }

    private static func fly(_ b: Ballistics, launch: Double, atmosphere: Atmosphere,
                            wind: (x: Double, z: Double), angle: Double, stops: [Double]) -> [Sample] {
        let order = stops.enumerated().sorted { $0.element < $1.element }
        var out = [Sample?](repeating: nil, count: stops.count)
        let rho = atmosphere.density
        let c = atmosphere.speedOfSound
        let k = rho * .pi / (8 * b.bc * 703.0696)   // drag factor: a = k·Cd·v²
        let table = b.dragModel == .g1 ? DragTables.g1 : DragTables.g7
        let gx = -g * sin(angle), gy = -g * cos(angle)

        let v0 = b.muzzleVelocity * 0.3048
        var x = 0.0, y = -b.sightHeight * 0.0254, z = 0.0
        var vx = v0 * cos(launch), vy = v0 * sin(launch), vz = 0.0
        var t = 0.0
        var minMach = v0 / c
        var next = 0
        let dt = 0.0005

        while next < order.count, t < 8 {
            let rx = vx - wind.x, rz = vz - wind.z
            let vr = sqrt(rx * rx + vy * vy + rz * rz)
            let mach = vr / c
            minMach = min(minMach, mach)
            let drag = k * DragTables.cd(table, mach) * vr
            let ax = -drag * rx + gx
            let ay = -drag * vy + gy
            let az = -drag * rz

            let px = x, py = y, pz = z, pv = sqrt(vx * vx + vy * vy + vz * vz), pt = t
            vx += ax * dt; vy += ay * dt; vz += az * dt
            x += vx * dt; y += vy * dt; z += vz * dt
            t += dt

            while next < order.count, x >= order[next].element {
                let target = order[next].element
                let f = (target - px) / max(x - px, 1e-9)
                let v = sqrt(vx * vx + vy * vy + vz * vz)
                out[order[next].offset] = Sample(x: target, y: py + (y - py) * f, z: pz + (z - pz) * f,
                                                 v: pv + (v - pv) * f, t: pt + (t - pt) * f, minMach: minMach)
                next += 1
            }
            if vx <= 0 { break }
        }
        return out.enumerated().map { i, s in
            s ?? Sample(x: stops[i], y: .nan, z: .nan, v: 0, t: 0, minMach: 0)
        }
    }

    /// Miller stability factor, or nil when the twist/bullet data isn't filled in.
    private static func stability(_ b: Ballistics, atmosphere: Atmosphere) -> Double? {
        guard b.twistRate > 0, b.bulletLength > 0, b.bulletDiameter > 0 else { return nil }
        let d = b.bulletDiameter
        let t = b.twistRate / d
        let l = b.bulletLength / d
        var sg = 30 * b.bulletWeight / (t * t * d * d * d * l * (1 + l * l))
        sg *= pow(b.muzzleVelocity / 2800, 1.0 / 3.0)
        sg *= ((atmosphere.tempF + 460) / 519) * (29.92 / atmosphere.pressureInHg)
        return sg
    }
}

// MARK: - Drag tables (Mach, Cd)

enum DragTables {
    static func cd(_ table: [(Double, Double)], _ mach: Double) -> Double {
        if mach <= table[0].0 { return table[0].1 }
        if mach >= table[table.count - 1].0 { return table[table.count - 1].1 }
        var lo = 0, hi = table.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if table[mid].0 <= mach { lo = mid } else { hi = mid }
        }
        let (m0, c0) = table[lo], (m1, c1) = table[hi]
        return c0 + (c1 - c0) * (mach - m0) / (m1 - m0)
    }

    static let g1: [(Double, Double)] = [
        (0.00, 0.2629), (0.05, 0.2558), (0.10, 0.2487), (0.15, 0.2413), (0.20, 0.2344),
        (0.25, 0.2278), (0.30, 0.2214), (0.35, 0.2155), (0.40, 0.2104), (0.45, 0.2061),
        (0.50, 0.2032), (0.55, 0.2020), (0.60, 0.2034), (0.70, 0.2165), (0.725, 0.2230),
        (0.75, 0.2313), (0.775, 0.2417), (0.80, 0.2546), (0.825, 0.2706), (0.85, 0.2901),
        (0.875, 0.3136), (0.90, 0.3415), (0.925, 0.3734), (0.95, 0.4084), (0.975, 0.4448),
        (1.00, 0.4805), (1.025, 0.5136), (1.05, 0.5427), (1.075, 0.5677), (1.10, 0.5883),
        (1.125, 0.6053), (1.15, 0.6191), (1.20, 0.6393), (1.25, 0.6518), (1.30, 0.6589),
        (1.35, 0.6621), (1.40, 0.6625), (1.45, 0.6607), (1.50, 0.6573), (1.55, 0.6528),
        (1.60, 0.6474), (1.65, 0.6413), (1.70, 0.6347), (1.75, 0.6280), (1.80, 0.6210),
        (1.85, 0.6141), (1.90, 0.6072), (1.95, 0.6003), (2.00, 0.5934), (2.05, 0.5867),
        (2.10, 0.5804), (2.15, 0.5743), (2.20, 0.5685), (2.25, 0.5630), (2.30, 0.5577),
        (2.35, 0.5527), (2.40, 0.5481), (2.45, 0.5438), (2.50, 0.5397), (2.60, 0.5325),
        (2.70, 0.5264), (2.80, 0.5211), (2.90, 0.5168), (3.00, 0.5133), (3.10, 0.5105),
        (3.20, 0.5084), (3.30, 0.5067), (3.40, 0.5054), (3.50, 0.5040), (3.60, 0.5030),
        (3.70, 0.5022), (3.80, 0.5016), (3.90, 0.5010), (4.00, 0.5006), (4.20, 0.4998),
        (4.40, 0.4995), (4.60, 0.4992), (4.80, 0.4990), (5.00, 0.4988),
    ]

    static let g7: [(Double, Double)] = [
        (0.00, 0.1198), (0.05, 0.1197), (0.10, 0.1196), (0.15, 0.1194), (0.20, 0.1193),
        (0.25, 0.1194), (0.30, 0.1194), (0.35, 0.1194), (0.40, 0.1193), (0.45, 0.1193),
        (0.50, 0.1194), (0.55, 0.1193), (0.60, 0.1194), (0.65, 0.1197), (0.70, 0.1202),
        (0.725, 0.1207), (0.75, 0.1215), (0.775, 0.1226), (0.80, 0.1242), (0.825, 0.1266),
        (0.85, 0.1306), (0.875, 0.1368), (0.90, 0.1464), (0.925, 0.1660), (0.95, 0.2054),
        (0.975, 0.2993), (1.00, 0.3803), (1.025, 0.4015), (1.05, 0.4043), (1.075, 0.4034),
        (1.10, 0.4014), (1.125, 0.3987), (1.15, 0.3955), (1.20, 0.3884), (1.25, 0.3810),
        (1.30, 0.3732), (1.35, 0.3657), (1.40, 0.3580), (1.50, 0.3440), (1.55, 0.3376),
        (1.60, 0.3315), (1.65, 0.3260), (1.70, 0.3209), (1.75, 0.3160), (1.80, 0.3117),
        (1.85, 0.3078), (1.90, 0.3042), (1.95, 0.3010), (2.00, 0.2980), (2.05, 0.2951),
        (2.10, 0.2922), (2.15, 0.2892), (2.20, 0.2864), (2.25, 0.2835), (2.30, 0.2807),
        (2.35, 0.2779), (2.40, 0.2752), (2.45, 0.2725), (2.50, 0.2697), (2.55, 0.2670),
        (2.60, 0.2643), (2.65, 0.2615), (2.70, 0.2588), (2.75, 0.2561), (2.80, 0.2533),
        (2.85, 0.2506), (2.90, 0.2479), (2.95, 0.2451), (3.00, 0.2424), (3.10, 0.2368),
        (3.20, 0.2313), (3.30, 0.2258), (3.40, 0.2205), (3.50, 0.2154), (3.60, 0.2106),
        (3.70, 0.2060), (3.80, 0.2017), (3.90, 0.1975), (4.00, 0.1935), (4.20, 0.1861),
        (4.40, 0.1793), (4.60, 0.1730), (4.80, 0.1672), (5.00, 0.1618),
    ]
}
