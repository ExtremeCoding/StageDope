import Foundation
import CoreBluetooth
import Combine

/// Live wind from a Calypso Ultrasonic Portable Mini (incl. the AB version) over Bluetooth LE.
///
/// Protocol, from Calypso's open documentation and the community UP10 driver: the meter
/// advertises as "ULTRASONIC" and notifies a 10-byte reading on characteristic 0x2A39:
///   bytes 0-1  wind speed, UInt16 LE, m/s × 100
///   bytes 2-3  wind direction, UInt16 LE, degrees (where it comes from, 0 = the mark)
///   byte  4    battery, × 10 = %
///   (bytes 5-9 are temp / roll / pitch / compass on the bigger UP10; the Mini has no such sensors)
/// No setup writes are needed. The meter takes one connection at a time, so close
/// Anemotracker or the AB app on the phone, or the watch can't get in.
///
/// The AB edition (advertises as "WDOT-xxxxxx", firmware 001.024) speaks a different, ASCII
/// protocol over the Microchip transparent-UART service 49535343-FE7D-…: commands are written
/// to FFF1 and lines come back on FFF2, split into 20-byte notifies. Decoded from an HCI snoop
/// of AB Quantum on Android (2026-12-31):
///   line      ":<CMD>,<fields>,<CK>\r"   CK = hex of 0xB0 XOR every byte after ':' through the last ','
///   app → meter  :DU,475431312   (sent first, purpose unknown, copied as is)
///                :DD             → :VR,001.024, Dec  9 2026   (firmware)
///                :CC,6           → :CC,6,0,----
///                :BA             → :BA,100   (battery %), the app sends this every 5 s as a keepalive
///                :GB             on disconnect
///   meter → app  :WU,2,<speed>,<max30s>,<dir>   once a second; 2 = mph (matched the AB display),
///                speed live, max30s = highest speed over the last ~30 s, dir = degrees from the mark.
///
/// Point the mark on the meter's base at the target: the direction is then already
/// relative to the line of fire (90° = from the right = 3 o'clock).
@MainActor
final class CalypsoManager: NSObject, ObservableObject {
    static let shared = CalypsoManager()

    enum Status: Equatable {
        case off, bluetoothOff, unauthorized, searching, connecting, live, waiting

        var label: String {
            switch self {
            case .off: return "Off"
            case .bluetoothOff: return "Bluetooth off"
            case .unauthorized: return "Bluetooth not allowed"
            case .searching: return "Searching…"
            case .connecting: return "Connecting…"
            case .live: return "Live"
            case .waiting: return "Waiting for meter…"
            }
        }
    }

    struct Reading: Equatable {
        /// Smoothed over `window` seconds.
        var speedMps: Double
        /// Degrees clockwise from the target line, where the wind comes from.
        var directionDeg: Double
        /// Highest single reading in the window.
        var gustMps: Double
        var battery: Int?
        var updated: Date
    }

    struct Nearby: Identifiable, Equatable {
        var id: UUID
        var name: String
        var rssi: Int
    }

    static let dataUUID = CBUUID(string: "2A39")
    /// AB edition: UART write (app → meter) and notify (meter → app).
    static let abTxUUID = CBUUID(string: "FFF1")
    static let abRxUUID = CBUUID(string: "FFF2")
    private static let infoUUIDs: [CBUUID: String] = [
        CBUUID(string: "2A29"): "Maker", CBUUID(string: "2A24"): "Model",
        CBUUID(string: "2A26"): "Firmware", CBUUID(string: "2A25"): "Serial",
    ]
    /// A reading this old counts as stale (shown, but marked).
    static let freshSeconds: TimeInterval = 5
    /// After this long without data the live wind is dropped and the typed wind is used again.
    static let holdSeconds: TimeInterval = 60

    // Settings
    @Published var enabled: Bool { didSet { save(); enabled ? begin() : end() } }
    /// Use the meter for dope. Off = keep the link but use the typed wind.
    @Published var useLive: Bool { didSet { save() } }
    /// Mark points at the shooter instead of the target.
    @Published var reversed: Bool { didSet { save() } }
    /// Averaging window, seconds.
    @Published var window: Double { didSet { save() } }

    // State
    @Published private(set) var status: Status = .off
    @Published private(set) var reading: Reading?
    @Published private(set) var deviceName: String?
    @Published private(set) var nearby: [Nearby] = []
    // Debug
    @Published private(set) var lastRaw: String = ""
    @Published private(set) var rawCount = 0
    @Published private(set) var gatt: [String] = []
    @Published private(set) var info: [String: String] = [:]
    /// Last packet from every other notifying characteristic, keyed by its UUID (for decoding a meter that doesn't use 0x2A39).
    @Published private(set) var otherRaw: [String: String] = [:]

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var savedID: UUID? {
        didSet { UserDefaults.standard.set(savedID?.uuidString, forKey: "calypso.id") }
    }
    private var samples: [(t: Date, speed: Double, dir: Double)] = []
    private var pollTimer: Timer?
    private var dataChar: CBCharacteristic?
    private var heartbeat: Timer?
    // AB edition (ASCII over UART)
    private var abTx: CBCharacteristic?
    private var abLine = Data()
    private var abKeepalive: Timer?
    private var abLastWU: Date?
    private var abBattery: Int?
    /// The meter's firmware, from :VR.
    @Published private(set) var abFirmware: String?

    private override init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "calypso.enabled")
        useLive = d.object(forKey: "calypso.useLive") as? Bool ?? true
        reversed = d.bool(forKey: "calypso.reversed")
        window = d.object(forKey: "calypso.window") as? Double ?? 5
        savedID = d.string(forKey: "calypso.id").flatMap(UUID.init)
        super.init()
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(enabled, forKey: "calypso.enabled")
        d.set(useLive, forKey: "calypso.useLive")
        d.set(reversed, forKey: "calypso.reversed")
        d.set(window, forKey: "calypso.window")
    }

    // MARK: Using the wind

    var age: TimeInterval? { reading.map { Date().timeIntervalSince($0.updated) } }
    var isFresh: Bool { (age ?? .infinity) < Self.freshSeconds }

    /// The live wind in the match's speed unit, or nil when the typed wind should be used.
    func wind(unit: WindSpeedUnit) -> WindCall? {
        guard enabled, useLive, let r = reading, let a = age, a < Self.holdSeconds else { return nil }
        let k = unit == .mph ? 2.236936 : 1.0
        var deg = r.directionDeg + (reversed ? 180 : 0)
        deg = deg.truncatingRemainder(dividingBy: 360)
        if deg < 0 { deg += 360 }
        var hour = Int((deg / 30).rounded()) % 12
        if hour == 0 { hour = 12 }
        let speed = (r.speedMps * k * 10).rounded() / 10
        let gust = (r.gustMps * k * 10).rounded() / 10
        return WindCall(speed: speed, gust: gust > speed ? gust : nil, clock: hour, degrees: deg)
    }

    /// Live wind when there is one, else the typed wind.
    func effective(_ typed: WindCall, unit: WindSpeedUnit) -> WindCall { wind(unit: unit) ?? typed }

    // MARK: Lifecycle

    /// Called on launch and whenever the app comes back on screen.
    func resume() {
        guard enabled else { return }
        begin()
    }

    /// Forget the paired meter and pick again from what's nearby.
    func forget() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        savedID = nil
        deviceName = nil
        reading = nil
        nearby = []
        if enabled { begin() }
    }

    /// Use this nearby device (for a meter that advertises under another name).
    func choose(_ id: UUID) {
        if let p = peripheral, p.identifier != id { central?.cancelPeripheralConnection(p) }
        savedID = id
        peripheral = nil
        begin()
    }

    private func begin() {
        if heartbeat == nil {
            // Redraw once a second while a reading ages, so "stale" shows without new data.
            heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.reading != nil, !self.isFresh else { return }
                    self.objectWillChange.send()
                }
            }
        }
        guard let c = central else {
            central = CBCentralManager(delegate: self, queue: .main)   // state callback continues
            return
        }
        guard c.state == .poweredOn else { updateStatusForState(c.state); return }
        if let p = peripheral, p.state == .connected || p.state == .connecting { return }

        // A remembered meter: ask to connect. The request waits until it's in range and free.
        if let id = savedID, let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            connect(p)
        } else {
            status = .searching
        }
        // Scan anyway: finds a first meter, and fills the "nearby" list.
        if !c.isScanning {
            c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        }
    }

    private func end() {
        heartbeat?.invalidate()
        heartbeat = nil
        pollTimer?.invalidate()
        pollTimer = nil
        central?.stopScan()
        abSend("GB")   // tell the meter we're leaving, as the AB app does
        abStop()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        dataChar = nil
        samples = []
        reading = nil
        status = .off
        RuntimeKeeper.shared.release("calypso")
    }

    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        deviceName = p.name ?? deviceName
        status = .connecting
        central?.connect(p, options: nil)
    }

    private func updateStatusForState(_ s: CBManagerState) {
        switch s {
        case .poweredOff: status = .bluetoothOff
        case .unauthorized: status = .unauthorized
        default: break
        }
    }

    static func looksLikeCalypso(_ name: String?) -> Bool {
        guard let n = name?.uppercased() else { return false }
        // The AB edition advertises as "WDOT-xxxxxx".
        return n.contains("ULTRASONIC") || n.contains("CALYPSO") || n.hasPrefix("WDOT")
    }

    // MARK: Readings

    private func handle(_ data: Data) {
        let b = [UInt8](data)
        lastRaw = b.map { String(format: "%02X", $0) }.joined(separator: " ")
        rawCount += 1
        guard b.count >= 4 else { return }
        let speed = Double(UInt16(b[0]) | UInt16(b[1]) << 8) / 100
        let dir = Double(UInt16(b[2]) | UInt16(b[3]) << 8)
        guard speed < 80, dir < 360 else { return }   // junk guard
        let battery = b.count >= 5 ? min(Int(b[4]) * 10, 100) : nil
        record(speedMps: speed, dir: dir, battery: battery)
    }

    /// Add one reading to the averaging window and publish the result.
    private func record(speedMps speed: Double, dir: Double, battery: Int?) {
        let now = Date()
        samples.append((now, speed, dir))
        samples.removeAll { now.timeIntervalSince($0.t) > max(window, 1) }

        // Scalar mean speed (what a shooter calls), vector mean direction (wraps through north).
        let mean = samples.map { $0.speed }.reduce(0, +) / Double(samples.count)
        var x = 0.0, y = 0.0
        for s in samples {
            let w = max(s.speed, 0.01)
            x += w * cos(s.dir * .pi / 180)
            y += w * sin(s.dir * .pi / 180)
        }
        var meanDir = atan2(y, x) * 180 / .pi
        if meanDir < 0 { meanDir += 360 }
        reading = Reading(speedMps: mean, directionDeg: meanDir,
                          gustMps: samples.map { $0.speed }.max() ?? mean,
                          battery: battery ?? abBattery ?? reading?.battery, updated: now)
        status = .live
    }

    // MARK: AB edition (ASCII over UART)

    /// 0xB0 XOR every byte after ':' up to and including the last ','.
    static func abChecksum<S: Sequence>(_ body: S) -> UInt8 where S.Element == UInt8 {
        body.reduce(0xB0) { $0 ^ $1 }
    }

    /// Send ":<cmd>,<CK>\r" (or ":GB\r", which the app sends without a checksum).
    private func abSend(_ cmd: String) {
        guard let p = peripheral, p.state == .connected, let c = abTx else { return }
        let line: String
        if cmd == "GB" {
            line = ":GB\r"
        } else {
            let body = cmd + ","
            line = ":" + body + String(format: "%02X", Self.abChecksum(Array(body.utf8))) + "\r"
        }
        let type: CBCharacteristicWriteType = c.properties.contains(.write) ? .withResponse : .withoutResponse
        p.writeValue(Data(line.utf8), for: c, type: type)
    }

    /// The AB app's start-up sequence, then a battery query every 5 s (keeps the stream alive).
    private func abStart() {
        abStop()
        abLine = Data()
        abLastWU = nil
        abSend("DU,475431312")
        Task { @MainActor [weak self] in
            for cmd in ["DD", "CC,6", "BA"] {
                try? await Task.sleep(for: .milliseconds(600))
                self?.abSend(cmd)
            }
        }
        abKeepalive = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.abSend("BA")
                // The app repeated the hello when the meter was slow to start; do the same.
                if (self.abLastWU.map { Date().timeIntervalSince($0) } ?? .infinity) > 6 {
                    self.abSend("DU,475431312")
                }
            }
        }
    }

    private func abStop() {
        abKeepalive?.invalidate()
        abKeepalive = nil
    }

    /// Collect notify chunks into lines ending in CR.
    private func abReceive(_ data: Data) {
        abLine.append(data)
        while let cr = abLine.firstIndex(where: { $0 == 0x0D || $0 == 0x0A }) {
            let line = abLine[abLine.startIndex..<cr]
            abLine.removeSubrange(abLine.startIndex...cr)
            if !line.isEmpty { abLineIn([UInt8](line)) }
        }
        if abLine.count > 256 { abLine.removeAll() }   // no CR in sight: junk
    }

    private func abLineIn(_ b: [UInt8]) {
        let text = String(decoding: b, as: UTF8.self)
        lastRaw = text
        rawCount += 1
        guard b.first == UInt8(ascii: ":"), let lastComma = b.lastIndex(of: UInt8(ascii: ",")) else { return }
        let ck = String(decoding: b[(lastComma + 1)...], as: UTF8.self)
        guard let want = UInt8(ck, radix: 16), Self.abChecksum(b[1...lastComma]) == want else {
            lastRaw = text + "  (bad checksum)"
            return
        }
        let f = String(decoding: b[1..<lastComma], as: UTF8.self)
            .split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        switch f.first {
        case "WU":
            guard f.count >= 5, let speed = Double(f[2]), let dir = Double(f[4]) else { return }
            // 2 = mph (seen and checked against the AB display). Other codes are guesses.
            let toMps: Double
            switch f[1] {
            case "0": toMps = 1            // m/s
            case "1": toMps = 1 / 3.6      // km/h
            case "3": toMps = 0.514444     // knots
            default: toMps = 0.44704       // mph
            }
            guard speed >= 0, speed < 200, dir >= 0, dir <= 360 else { return }
            abLastWU = Date()
            record(speedMps: speed * toMps, dir: dir.truncatingRemainder(dividingBy: 360), battery: nil)
        case "BA":
            if f.count >= 2, let pct = Int(f[1]) {
                abBattery = min(pct, 100)
                if var r = reading { r.battery = abBattery; reading = r }
            }
        case "VR":
            abFirmware = f.dropFirst().joined(separator: ",")
            info["Firmware"] = abFirmware
        default:
            break
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension CalypsoManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn {
                if enabled { begin() }
            } else {
                updateStatusForState(central.state)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            if let name, !name.isEmpty {
                let n = Nearby(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
                if let i = nearby.firstIndex(where: { $0.id == n.id }) { nearby[i] = n } else { nearby.append(n) }
                nearby.sort { (Self.looksLikeCalypso($0.name) ? 0 : 1, -$0.rssi) < (Self.looksLikeCalypso($1.name) ? 0 : 1, -$1.rssi) }
            }
            guard self.peripheral == nil || self.peripheral?.state == .disconnected else { return }
            let wanted = savedID.map { $0 == peripheral.identifier } ?? Self.looksLikeCalypso(name)
            if wanted {
                deviceName = name
                connect(peripheral)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            // Stay running with the wrist down while connected, so the link isn't dropped.
            RuntimeKeeper.shared.acquire("calypso")
            savedID = peripheral.identifier
            deviceName = peripheral.name ?? deviceName
            central.stopScan()
            status = .waiting
            otherRaw = [:]
            gatt = []
            abTx = nil
            abStop()
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            guard enabled else { return }
            connect(peripheral)   // try again; it waits for the meter
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            pollTimer?.invalidate()
            pollTimer = nil
            dataChar = nil
            abTx = nil
            abStop()
            samples = []
            RuntimeKeeper.shared.release("calypso")
            guard enabled, self.peripheral?.identifier == peripheral.identifier else { return }
            // Keep the last reading (held, marked stale) and wait for the meter to come back.
            connect(peripheral)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension CalypsoManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: s) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                var props: [String] = []
                if c.properties.contains(.read) { props.append("R") }
                if c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) { props.append("W") }
                if c.properties.contains(.notify) || c.properties.contains(.indicate) { props.append("N") }
                gatt.append("\(service.uuid.uuidString) / \(c.uuid.uuidString) \(props.joined())")

                if c.uuid == Self.abTxUUID { abTx = c }
                if Self.infoUUIDs[c.uuid] != nil, c.properties.contains(.read) {
                    peripheral.readValue(for: c)
                }
                if c.uuid != Self.dataUUID, c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    peripheral.setNotifyValue(true, for: c)   // logged in otherRaw
                }
                if c.uuid == Self.dataUUID {
                    dataChar = c
                    if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: c)
                    } else if c.properties.contains(.read) {
                        // No notifications: poll once a second (the Mini samples at 1 Hz).
                        pollTimer?.invalidate()
                        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                            MainActor.assumeIsolated {
                                guard let self, let p = self.peripheral, let ch = self.dataChar else { return }
                                p.readValue(for: ch)
                            }
                        }
                    }
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            // AB edition: once FFF2 is subscribed, run the app's hello so the meter starts streaming.
            if characteristic.uuid == Self.abRxUUID, characteristic.isNotifying, error == nil {
                abStart()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let data = characteristic.value else { return }
            if characteristic.uuid == Self.dataUUID {
                handle(data)
            } else if characteristic.uuid == Self.abRxUUID {
                abReceive(data)
            } else if let label = Self.infoUUIDs[characteristic.uuid] {
                info[label] = String(decoding: data, as: UTF8.self)
                    .trimmingCharacters(in: .controlCharacters.union(.whitespaces))
            } else {
                otherRaw[characteristic.uuid.uuidString] = [UInt8](data).map { String(format: "%02X", $0) }.joined(separator: " ")
            }
        }
    }
}
