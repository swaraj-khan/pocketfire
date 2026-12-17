import Foundation
import Observation
import os
import UIKit

/// Watches the device conditions that affect on-device generation: heat, battery and memory.
///
/// - Thermal state comes from `ProcessInfo.thermalState`. When the iPhone is hot, iOS slows the GPU,
///   so replies get slower; Pocketfire shows an indicator and suggests letting it cool down.
/// - Battery level, charging and Low Power Mode drive a warning before long generations.
/// - Memory pressure (system warnings) temporarily lowers the context window, so the next reply
///   needs a smaller KV cache and is less likely to get the app terminated.
@Observable
@MainActor
final class DeviceHealth {
    enum MemoryPressure: Int, Comparable {
        case normal, warning, critical
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private(set) var thermalState: ProcessInfo.ThermalState
    private(set) var batteryLevel: Float?
    private(set) var isCharging = false
    private(set) var isLowPowerMode: Bool
    private(set) var memoryPressure: MemoryPressure = .normal

    /// How long a memory warning keeps the context window reduced.
    static let pressureCooldown: Duration = .seconds(180)

    private var pressureSource: DispatchSourceMemoryPressure?
    private var relaxTask: Task<Void, Never>?

    init(monitor: Bool = true) {
        thermalState = ProcessInfo.processInfo.thermalState
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard monitor else { return }

        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
        observe(ProcessInfo.thermalStateDidChangeNotification) { $0.thermalState = ProcessInfo.processInfo.thermalState }
        observe(.NSProcessInfoPowerStateDidChange) { $0.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
        observe(UIDevice.batteryLevelDidChangeNotification) { $0.readBattery() }
        observe(UIDevice.batteryStateDidChangeNotification) { $0.readBattery() }
        observe(UIApplication.didReceiveMemoryWarningNotification) { $0.raisePressure(to: .warning) }

        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            let event = source.data
            MainActor.assumeIsolated {
                self?.raisePressure(to: event.contains(.critical) ? .critical : .warning)
            }
        }
        source.resume()
        pressureSource = source
    }

    private func observe(_ name: Notification.Name, update: @escaping @MainActor (DeviceHealth) -> Void) {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: name) {
                guard let self else { return }
                update(self)
            }
        }
    }

    private func readBattery() {
        let device = UIDevice.current
        batteryLevel = device.batteryLevel >= 0 ? device.batteryLevel : nil
        isCharging = device.batteryState == .charging || device.batteryState == .full
    }

    /// Records memory pressure and relaxes it again after `pressureCooldown` without new warnings.
    func raisePressure(to level: MemoryPressure) {
        memoryPressure = max(memoryPressure, level)
        relaxTask?.cancel()
        relaxTask = Task { [weak self] in
            try? await Task.sleep(for: Self.pressureCooldown)
            guard !Task.isCancelled else { return }
            self?.memoryPressure = .normal
        }
    }

    // MARK: Derived state

    /// True when iOS is throttling for heat (serious or critical).
    var isThrottled: Bool { thermalState == .serious || thermalState == .critical }

    /// "Warm", "Hot" or "Very hot"; `nil` while the device is cool.
    var thermalLabel: String? {
        switch thermalState {
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        default: nil
        }
    }

    /// The most context a reply may use right now. Lower under memory pressure or very little free memory.
    func contextCap(normal: Int) -> Int {
        var cap = normal
        switch memoryPressure {
        case .normal: break
        case .warning: cap = min(cap, 4_096)
        case .critical: cap = min(cap, 2_048)
        }
        // Less than ~600 MB left for the app: keep the KV cache small too.
        let available = os_proc_available_memory()
        if available > 0, available < 600 * 1024 * 1024 {
            cap = min(cap, 2_048)
        }
        return cap
    }

    /// Battery is low (under 20%) and not charging, or Low Power Mode is on.
    var isBatteryConstrained: Bool {
        if isLowPowerMode { return true }
        guard let batteryLevel, !isCharging else { return false }
        return batteryLevel < 0.2
    }

    /// A short explanation for the battery warning, or `nil` if there's nothing to warn about.
    var batteryWarning: String? {
        guard isBatteryConstrained else { return nil }
        if isLowPowerMode {
            return "Low Power Mode is on. Long replies use the GPU heavily and drain the battery faster."
        }
        let percent = Int(((batteryLevel ?? 0) * 100).rounded())
        return "Battery is at \(percent)%. Long replies use the GPU heavily and drain the battery faster."
    }
}
