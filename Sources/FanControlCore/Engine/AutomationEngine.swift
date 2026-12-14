import FanControlContracts
import Foundation

enum AutomationEngine {
    struct Decision: Equatable {
        let presetID: UUID
        let reason: String
    }

    /// 자동 전환 규칙이 고른 프리셋. 맞는 규칙이 없거나 자동 전환이 꺼져 있으면 nil.
    static func decision(
        _ config: AppConfiguration, running: Set<String>, lowPower: Bool, power: PowerSourceState
    ) -> Decision? {
        let automation = config.automation
        guard automation.isEnabled else { return nil }
        let ids = Set(config.presets.map(\.id))
        for rule in automation.appRules
        where rule.isEnabled && running.contains(rule.bundleIdentifier) && ids.contains(rule.presetID) {
            return Decision(presetID: rule.presetID, reason: rule.appName)
        }
        if lowPower, let id = automation.lowPowerModePresetID, ids.contains(id) {
            return Decision(presetID: id, reason: PowerSourceState.lowPowerMode.localizedTitle)
        }
        if let id = power == .battery ? automation.batteryPresetID : automation.acPowerPresetID,
            ids.contains(id)
        {
            return Decision(presetID: id, reason: power.localizedTitle)
        }
        return nil
    }
}

/// 직접 고른 프리셋과 자동 전환 사이의 우선순위.
/// 직접 고르면 그때의 자동 전환 판정을 기억해 두고, 전원·저전력 모드·실행 중인 앱이 바뀌어
/// 판정이 달라질 때까지 고른 프리셋을 쓴다. 판정이 바뀐 뒤에는 다시 자동 전환을 따른다.
struct PresetArbiter {
    private struct Manual { let baseline: AutomationEngine.Decision? }
    private var manual: Manual?

    mutating func choose(whileDeciding decision: AutomationEngine.Decision?) {
        manual = Manual(baseline: decision)
    }

    mutating func reset() { manual = nil }

    mutating func resolve(
        _ decision: AutomationEngine.Decision?, selected: UUID
    ) -> (presetID: UUID, reason: String?) {
        if let manual, manual.baseline != decision { self.manual = nil }
        guard manual == nil, let decision else { return (selected, nil) }
        return (decision.presetID, decision.reason)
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
