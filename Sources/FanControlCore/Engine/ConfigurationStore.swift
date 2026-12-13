import FanControlContracts
import Foundation

struct ConfigurationStore {
    var url = URL.applicationSupportDirectory.appending(path: "FanControl/config.json")
    func load() -> AppConfiguration {
        (try? decode(Data(contentsOf: url))) ?? .defaultConfiguration()
    }
    func save(_ configuration: AppConfiguration) throws {
        let data = try encode(configuration)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
    func encode(_ config: AppConfiguration) throws -> Data {
        try validate(config)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }
    func decode(_ data: Data) throws -> AppConfiguration {
        let config = try JSONDecoder().decode(AppConfiguration.self, from: data)
        try validate(config)
        return config
    }
    private func validate(_ config: AppConfiguration) throws {
        let invalid = CocoaError(.validationMultipleErrors)
        let ids = Set(config.presets.map(\.id))
        let automation = config.automation
        let references =
            [automation.acPowerPresetID, automation.batteryPresetID, automation.lowPowerModePresetID]
            .compactMap { $0 } + automation.appRules.map(\.presetID)
        guard ids.count == config.presets.count, ids.contains(config.selectedPresetID),
            config.presets.contains(where: {
                $0.id == BuiltInPresets.autoID && $0.isBuiltIn && $0.syncAllFans && $0.defaultMode == .auto
            }),
            references.allSatisfy(ids.contains),
            Set(automation.appRules.map(\.id)).count == automation.appRules.count,
            (0.1...60).contains(config.preferences.pollIntervalSeconds),
            (1...120).contains(config.safety.watchdogTimeoutSeconds),
            config.preferences.pollIntervalSeconds < Double(config.safety.watchdogTimeoutSeconds),
            config.safety.emergencyThresholdC > 0, config.safety.emergencyThresholdC < 130,
            (0..<config.safety.emergencyThresholdC).contains(config.safety.emergencyRecoveryDeltaC)
        else { throw invalid }
        for preset in config.presets {
            guard !preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                preset.perFanModes.keys.allSatisfy({ $0 >= 0 })
            else { throw invalid }
            for mode in [preset.defaultMode] + preset.perFanModes.values {
                switch mode {
                case .auto: break
                case .constant(let rpm): if rpm < 0 { throw invalid }
                case .sensorCurve(let curve):
                    guard !curve.sensorID.isEmpty, !curve.points.isEmpty, curve.hysteresisC >= 0,
                        curve.maxRampRPMPerSecond >= 0,
                        Set(curve.points.map(\.id)).count == curve.points.count,
                        Set(curve.points.map(\.temperatureC)).count == curve.points.count,
                        curve.points.allSatisfy({ (0...130).contains($0.temperatureC) && $0.rpm >= 0 })
                    else { throw invalid }
                }
            }
        }
    }
}
