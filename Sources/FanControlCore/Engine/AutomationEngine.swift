import FanControlContracts
import Foundation

enum AutomationEngine {
    static func resolve(
        _ config: AppConfiguration, running: Set<String>, lowPower: Bool, power: PowerSourceState
    ) -> (UUID, String?) {
        let automation = config.automation
        guard automation.isEnabled else { return (config.selectedPresetID, nil) }
        let ids = Set(config.presets.map(\.id))
        for rule in automation.appRules
        where rule.isEnabled && running.contains(rule.bundleIdentifier) && ids.contains(rule.presetID) {
            return (rule.presetID, rule.appName)
        }
        if lowPower, let id = automation.lowPowerModePresetID, ids.contains(id) {
            return (id, PowerSourceState.lowPowerMode.localizedTitle)
        }
        if let id = power == .battery ? automation.batteryPresetID : automation.acPowerPresetID,
            ids.contains(id)
        {
            return (id, power.localizedTitle)
        }
        return (config.selectedPresetID, nil)
    }
}

struct EmergencyController {
    private(set) var active = false
    mutating func update(peak: Double?, safety: SafetyConfig) -> Bool {
        if !safety.emergencyOverrideEnabled {
            active = false
        } else if let peak {
            if peak >= safety.emergencyThresholdC {
                active = true
            } else if peak <= safety.emergencyThresholdC - safety.emergencyRecoveryDeltaC {
                active = false
            }
        }
        return active
    }
}

public struct WatchdogController: Sendable {
    private var manual = Set<Int>()
    private var lastHeartbeat: Double?
    private var timeout = 12
    public init() {}
    public var armed: Bool { !manual.isEmpty }
    public mutating func heartbeat(now: Double, seconds: Int) {
        lastHeartbeat = now
        timeout = min(120, max(1, seconds))
    }
    public mutating func arm(_ index: Int, now: Double) {
        if lastHeartbeat == nil { lastHeartbeat = now }
        manual.insert(index)
    }
    public mutating func disarm(_ index: Int) {
        manual.remove(index)
        if !armed { lastHeartbeat = nil }
    }
    public mutating func check(now: Double, restore: () throws -> Void) rethrows {
        guard armed, let lastHeartbeat, now - lastHeartbeat >= Double(timeout) else { return }
        try restore()
        self = WatchdogController()
    }
}
