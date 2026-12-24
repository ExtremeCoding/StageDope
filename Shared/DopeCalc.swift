import Foundation

/// What to show for one target: typed (Kestrel) values or a solver result.
struct TargetDope {
    /// In the match's angular unit.
    var elevation: Double
    var windage: Double
    var solution: DopeSolution?
    var manual: Bool
    var wind: WindCall
}

enum DopeCalc {
    static func yards(_ d: Double, _ u: DistanceUnit) -> Double { u == .yards ? d : d / 0.9144 }
    static func mph(_ s: Double, _ u: WindSpeedUnit) -> Double { u == .mph ? s : s / 0.44704 }

    static func dope(for target: Target, wind: WindCall, match: Match, atmosphere: Atmosphere) -> TargetDope {
        let rifle = match.rifle
        if target.isManual(rifle: rifle) || target.distance <= 0 {
            return TargetDope(elevation: target.elevation, windage: target.windage,
                              solution: nil, manual: true, wind: wind)
        }
        guard let s = solve(rifle: rifle, units: match.units, atmosphere: atmosphere, wind: wind,
                            angle: target.angle ?? 0, distances: [target.distance]).first else {
            return TargetDope(elevation: target.elevation, windage: target.windage,
                              solution: nil, manual: true, wind: wind)
        }
        return TargetDope(elevation: s.elevation(in: match.units.angular),
                          windage: s.windage(in: match.units.angular),
                          solution: s, manual: false, wind: wind)
    }

    /// Distances in the match's distance unit.
    static func solve(rifle: RifleProfile, units: UnitSettings, atmosphere: Atmosphere,
                      wind: WindCall, angle: Double = 0, distances: [Double]) -> [DopeSolution] {
        guard let b = rifle.ballistics else { return [] }
        return Solver.solve(b, zeroYards: yards(rifle.zero, units.distance), atmosphere: atmosphere,
                            windSpeedMph: mph(wind.speed, units.wind), windAngleDeg: wind.angleDeg,
                            angleDeg: angle, distancesYards: distances.map { yards($0, units.distance) })
    }
}
