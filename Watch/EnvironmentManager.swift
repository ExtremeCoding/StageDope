import Foundation
import CoreMotion
import CoreLocation
import Combine

/// Live firing-point conditions for the solver.
/// - Pressure: the watch barometer (station pressure), else the weather service.
/// - Altitude: the watch altimeter, else GPS.
/// - Temperature / humidity: Open-Meteo for the current location (free, no key).
/// Each value can be switched to manual on the Environment page.
/// Also keeps the wind calls the shooter adjusts on the watch.
@MainActor
final class EnvironmentManager: NSObject, ObservableObject {
    static let shared = EnvironmentManager()

    enum Field: String, CaseIterable, Identifiable {
        case pressure, temp, altitude, humidity
        var id: String { rawValue }

        var title: String {
            switch self {
            case .pressure: return "Pressure"
            case .temp: return "Temp"
            case .altitude: return "Altitude"
            case .humidity: return "Humidity"
            }
        }

        var standard: Double {
            switch self {
            case .pressure: return 29.92
            case .temp: return 59
            case .altitude: return 0
            case .humidity: return 50
            }
        }

        var range: ClosedRange<Double> {
            switch self {
            case .pressure: return 15...32
            case .temp: return -40...130
            case .altitude: return -1000...15000
            case .humidity: return 0...100
            }
        }

        var step: Double {
            switch self {
            case .pressure: return 0.01
            case .temp: return 1
            case .altitude: return 10
            case .humidity: return 1
            }
        }

        func format(_ v: Double) -> String {
            switch self {
            case .pressure: return String(format: "%.2f inHg", v)
            case .temp: return "\(Int(v.rounded()))°F"
            case .altitude: return "\(Fmt.grouped(v)) ft"
            case .humidity: return "\(Int(v.rounded()))%"
            }
        }
    }

    @Published private(set) var auto: [Field: Double] = [:]
    @Published var manual: [Field: Double] { didSet { persist() } }
    @Published var useAuto: [Field: Bool] { didSet { persist() } }
    @Published private(set) var weatherUpdated: Date?
    @Published private(set) var lastError: String?
    /// Wind calls adjusted on the watch, keyed by stage or target ID (or `liveWindKey`).
    @Published private(set) var windOverrides: [UUID: WindCall] = [:]

    static let liveWindKey = UUID(uuidString: "00000000-0000-0000-0000-00000000F00D")!

    private let altimeter = CMAltimeter()
    private let location = CLLocationManager()
    private var started = false
    private var lastLocation: CLLocation?
    private var refreshTask: Task<Void, Never>?
    private var locateTimeout: Task<Void, Never>?
    private var locating = false

    private override init() {
        let d = UserDefaults.standard
        var m: [Field: Double] = [:], u: [Field: Bool] = [:]
        for f in Field.allCases {
            m[f] = d.object(forKey: "env.manual.\(f.rawValue)") as? Double ?? f.standard
            u[f] = d.object(forKey: "env.auto.\(f.rawValue)") as? Bool ?? true
        }
        manual = m
        useAuto = u
        if let data = d.data(forKey: "env.wind"),
           let w = try? JSONDecoder().decode([UUID: WindCall].self, from: data) {
            windOverrides = w
        }
        super.init()
    }

    // MARK: Values

    func value(_ f: Field) -> Double {
        if useAuto[f] ?? true, let a = auto[f] { return a }
        return manual[f] ?? f.standard
    }

    func isLive(_ f: Field) -> Bool { (useAuto[f] ?? true) && auto[f] != nil }

    var sensorsOn: Bool { !auto.isEmpty }

    var atmosphere: Atmosphere {
        Atmosphere(tempF: value(.temp), pressureInHg: value(.pressure), humidity: value(.humidity))
    }

    /// "68° 29.92" DA 1,176'"
    var summary: (conditions: String, da: String) {
        let a = atmosphere
        return (String(format: "%d° %.2f\"", Int(a.tempF.rounded()), a.pressureInHg),
                "DA \(Fmt.grouped(a.densityAltitudeFt))'")
    }

    // MARK: Wind

    func wind(for id: UUID, default def: WindCall) -> WindCall { windOverrides[id] ?? def }

    func setWind(_ w: WindCall, for id: UUID) {
        windOverrides[id] = w
        if let data = try? JSONEncoder().encode(windOverrides) {
            UserDefaults.standard.set(data, forKey: "env.wind")
        }
    }

    func clearWind(for id: UUID) {
        windOverrides[id] = nil
        if let data = try? JSONEncoder().encode(windOverrides) {
            UserDefaults.standard.set(data, forKey: "env.wind")
        }
    }

    /// Wind for a target: the watch adjustment for that target or its stage, else what the phone set.
    func wind(target: Target, stage: Stage) -> (call: WindCall, key: UUID) {
        if let own = target.wind, own.isSet {
            return (wind(for: target.id, default: own), target.id)
        }
        return (wind(for: stage.id, default: stage.wind), stage.id)
    }

    // MARK: Sensors

    func start() {
        guard !started else { refreshWeatherIfStale(); return }
        started = true

        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let kPa = data?.pressure.doubleValue else { return }
                MainActor.assumeIsolated { self?.auto[.pressure] = kPa * 0.2953006 }
            }
        }
        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let m = data?.altitude else { return }
                MainActor.assumeIsolated { self?.auto[.altitude] = m * 3.28084 }
            }
        }

        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        } else {
            locate()
        }

        refreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
                self?.locate()
            }
        }
    }

    func refreshWeatherIfStale() {
        if let t = weatherUpdated, Date().timeIntervalSince(t) < 10 * 60 { return }
        locate()
    }

    func refreshNow() { locate() }

    /// Weather only needs a rough position: use the last known one right away (if recent),
    /// then keep location running until a real fix comes in. A one-shot request gives up
    /// when the GPS isn't ready yet, which is what "No location fix" was.
    private func locate() {
        switch location.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        case .denied, .restricted:
            lastError = "Location off: allow it in Settings › Privacy › Location"
            return
        default:
            location.requestWhenInUseAuthorization()
            return
        }
        if let cached = location.location, Date().timeIntervalSince(cached.timestamp) < 3 * 3600,
           weatherUpdated == nil {
            Task { await fetchWeather(cached) }
        }
        locating = true
        location.startUpdatingLocation()
        locateTimeout?.cancel()
        locateTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90 * 1_000_000_000)
            guard let self, !Task.isCancelled, self.locating else { return }
            self.location.stopUpdatingLocation()
            self.locating = false
            if self.weatherUpdated == nil { self.lastError = "No location fix yet (try outside, or near your iPhone)" }
        }
    }

    private func fetchWeather(_ loc: CLLocation) async {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.3f", loc.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.3f", loc.coordinate.longitude)),
            .init(name: "current", value: "temperature_2m,relative_humidity_2m,surface_pressure"),
            .init(name: "temperature_unit", value: "fahrenheit"),
        ]
        do {
            let (data, _) = try await URLSession.shared.data(from: c.url!)
            let w = try JSONDecoder().decode(OpenMeteo.self, from: data)
            auto[.temp] = w.current.temperature_2m
            auto[.humidity] = w.current.relative_humidity_2m
            // Barometer wins when the watch has one; surface pressure is station pressure too.
            if !CMAltimeter.isRelativeAltitudeAvailable() || auto[.pressure] == nil {
                auto[.pressure] = w.current.surface_pressure * 0.02953
            }
            weatherUpdated = Date()
            lastError = nil
        } catch {
            lastError = "Weather unavailable"
        }
    }

    private func persist() {
        let d = UserDefaults.standard
        for f in Field.allCases {
            d.set(manual[f], forKey: "env.manual.\(f.rawValue)")
            d.set(useAuto[f], forKey: "env.auto.\(f.rawValue)")
        }
    }

    private struct OpenMeteo: Decodable {
        struct Current: Decodable {
            var temperature_2m: Double
            var relative_humidity_2m: Double
            var surface_pressure: Double
        }
        var current: Current
    }
}

extension EnvironmentManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: self.locate()
            case .denied, .restricted: self.lastError = "Location off: allow it in Settings › Privacy › Location"
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last(where: { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy < 5000 })
        else { return }
        Task { @MainActor in
            guard self.locating else { return }
            self.locating = false
            self.locateTimeout?.cancel()
            manager.stopUpdatingLocation()
            self.lastLocation = loc
            if !CMAltimeter.isAbsoluteAltitudeAvailable(), loc.verticalAccuracy > 0 {
                self.auto[.altitude] = loc.altitude * 3.28084
            }
            await self.fetchWeather(loc)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // "Location unknown" just means no fix yet; updates keep running.
        if (error as? CLError)?.code == .locationUnknown { return }
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in
            self.lastError = denied ? "Location off: allow it in Settings › Privacy › Location" : "Location error"
        }
    }
}
