import FanControlContracts
import Foundation

struct ConfigurationStore {
    var url = URL.applicationSupportDirectory.appending(path: "FanControl/config.json")
    func load() -> AppConfiguration {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppConfiguration.self, from: data)
        else { return .defaultConfiguration() }
        var normalized = normalizeLegacyQuickCustomPresets(decoded)
        for (index, preset) in BuiltInPresets.defaultPresets().enumerated() {
            if let existing = normalized.presets.firstIndex(where: { $0.id == preset.id }) {
                if normalized.presets[existing].isBuiltIn {
                    normalized.presets[existing] = preset
                }
            } else {
                normalized.presets.insert(preset, at: index)
            }
        }
        // Restore missing built-ins before checking selection and automation references.
        guard (try? validate(normalized)) != nil else { return .defaultConfiguration() }
        if normalized != decoded {
            try? save(normalized)
        }
        return normalized
    }

    private func normalizeLegacyQuickCustomPresets(_ config: AppConfiguration) -> AppConfiguration {
        let legacyQuick = config.presets.filter {
            !$0.isBuiltIn && ($0.id == BuiltInPresets.quickCustomID || $0.name == "사용자 설정")
        }
        guard !legacyQuick.isEmpty else { return config }

        let isAutoOnly: (FanPreset) -> Bool = { preset in
            preset.defaultMode == .auto && preset.perFanModes.values.allSatisfy { $0 == .auto }
        }
        let nonAutoQuick = legacyQuick.filter { !isAutoOnly($0) }
        let survivor: FanPreset? = nonAutoQuick.first(where: { $0.id == config.selectedPresetID })
            ?? nonAutoQuick.first(where: { $0.id == BuiltInPresets.quickCustomID })
            ?? nonAutoQuick.last

        var remaps = [UUID: UUID]()
        var result = config
        var kept = [FanPreset]()
        var survivorAdded = false

        for preset in config.presets {
            let isQuick = !preset.isBuiltIn && (preset.id == BuiltInPresets.quickCustomID || preset.name == "사용자 설정")
            if !isQuick {
                kept.append(preset)
                continue
            }
            if isAutoOnly(preset) {
                remaps[preset.id] = BuiltInPresets.autoID
            } else if let survivor, preset.id == survivor.id, !survivorAdded {
                var clean = survivor
                clean.symbolName = "slider.horizontal.3"
                kept.append(clean)
                survivorAdded = true
            } else if let survivor {
                remaps[preset.id] = survivor.id
            } else {
                remaps[preset.id] = BuiltInPresets.autoID
            }
        }

        result.presets = kept
        if let mapped = remaps[result.selectedPresetID] {
            result.selectedPresetID = mapped
        }
        if let ac = result.automation.acPowerPresetID, let mapped = remaps[ac] {
            result.automation.acPowerPresetID = mapped
        }
        if let bat = result.automation.batteryPresetID, let mapped = remaps[bat] {
            result.automation.batteryPresetID = mapped
        }
        if let lpm = result.automation.lowPowerModePresetID, let mapped = remaps[lpm] {
            result.automation.lowPowerModePresetID = mapped
        }
        for i in result.automation.appRules.indices {
            if let mapped = remaps[result.automation.appRules[i].presetID] {
                result.automation.appRules[i].presetID = mapped
            }
        }
        return result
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
