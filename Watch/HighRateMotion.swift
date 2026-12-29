import Foundation
import CoreMotion
import HealthKit

/// 800 Hz accelerometer for catching recoil. CMMotionManager tops out at 100 Hz, which
/// steps right over the few-millisecond jolt of a soft-recoiling rifle. The batched sensor
/// manager runs at 800 Hz, but only while the app has a workout session running, so this
/// starts one (nothing is saved to Health) and feeds the samples to `onSample`.
///
/// Samples arrive in batches about once a second, so whoever pairs them with sound has
/// to wait that long before deciding an event had no jolt.
final class HighRateMotion: NSObject, HKWorkoutSessionDelegate, @unchecked Sendable {
    static var isSupported: Bool { CMBatchedSensorManager.isAccelerometerSupported && HKHealthStore.isHealthDataAvailable() }

    /// Called on a background thread with x, y, z (g) and the sample's uptime timestamp.
    var onSample: ((Double, Double, Double, TimeInterval) -> Void)?
    /// Called on the main thread once samples are flowing (with the rate), or with an error.
    var onStarted: ((Double) -> Void)?
    var onFailed: ((String) -> Void)?

    private let store = HKHealthStore()
    private let sensors = CMBatchedSensorManager()
    private var session: HKWorkoutSession?
    private var streaming = false

    func start() {
        store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: []) { _, _ in
            // Try either way: some watchOS versions run a session without a workout share grant.
            DispatchQueue.main.async { self.beginSession() }
        }
    }

    func stop() {
        if streaming { sensors.stopAccelerometerUpdates() }
        streaming = false
        session?.end()
        session = nil
    }

    private func beginSession() {
        let config = HKWorkoutConfiguration()
        config.activityType = .other
        config.locationType = .outdoor
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            s.delegate = self
            session = s
            s.startActivity(with: Date())
        } catch {
            onFailed?("Workout: \(error.localizedDescription)")
        }
    }

    private func beginSensors() {
        guard !streaming else { return }
        streaming = true
        let rate = Double(sensors.accelerometerDataFrequency)
        sensors.startAccelerometerUpdates { [weak self] batch, error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async {
                    self.streaming = false
                    self.onFailed?("800 Hz: \(error.localizedDescription)")
                }
                return
            }
            guard let batch, let cb = self.onSample else { return }
            for d in batch { cb(d.acceleration.x, d.acceleration.y, d.acceleration.z, d.timestamp) }
        }
        onStarted?(rate)
    }

    // MARK: HKWorkoutSessionDelegate

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .running {
            DispatchQueue.main.async { self.beginSensors() }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.onFailed?("Workout: \(error.localizedDescription)")
        }
    }
}
