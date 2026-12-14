import FanControlContracts
import Foundation

struct ConfigurationStore {
    var url = URL.applicationSupportDirectory.appending(path: "FanControl/config.json")
    func load() -> AppConfiguration {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppConfiguration.self, from: data)
        else { return .defaultConfiguration() }
        let normalized = normalize(decoded)
        guard (try? validate(normalized)) != nil else { return .defaultConfiguration() }
        if normalized != decoded {
            try? save(normalized)
        }
        return normalized
    }

    /// 사용자 설정을 하나로 정리하고 기본 프리셋을 최신 정의로 바꾼다.
    /// 빠진 기본 프리셋은 선택과 자동 전환 참조를 검사하기 전에 되살린다.
    private func normalize(_ config: AppConfiguration) -> AppConfiguration {
        var normalized = normalizeCustomPresets(config)
        for (index, preset) in BuiltInPresets.defaultPresets().enumerated() {
            if let existing = normalized.presets.firstIndex(where: { $0.id == preset.id }) {
                if normalized.presets[existing].isBuiltIn {
                    normalized.presets[existing] = preset
                }
            } else {
                normalized.presets.insert(preset, at: index)
            }
        }
        return normalized
    }

    /// 사용자 설정은 하나만 둔다. 예전 버전이나 가져온 파일에 사용자 프리셋이 여러 개면 하나만 남기고,
    /// 자동 모드뿐인 것은 기본 '자동'과 같으므로 없앤다. 없앤 프리셋을 가리키던 선택과 규칙은 남은 쪽으로 옮긴다.
    private func normalizeCustomPresets(_ config: AppConfiguration) -> AppConfiguration {
        let customs = config.presets.filter { !$0.isBuiltIn }
        // 이미 정리된 상태면 사용자가 고른 아이콘까지 그대로 둔다.
        if customs.isEmpty
            || (customs.count == 1 && customs[0].name == BuiltInPresets.customName && !customs[0].isAutoOnly)
        {
            return config
        }

        let candidates = customs.filter { !$0.isAutoOnly }
        let survivor: FanPreset? = candidates.first(where: { $0.id == config.selectedPresetID })
            ?? candidates.first(where: { $0.id == BuiltInPresets.quickCustomID })
            ?? candidates.first(where: { $0.name == BuiltInPresets.customName })
            ?? candidates.last

        var remaps = [UUID: UUID]()
        var result = config
        result.presets = config.presets.compactMap { preset in
            guard !preset.isBuiltIn else { return preset }
            if var kept = survivor, preset.id == kept.id {
                kept.name = BuiltInPresets.customName
                kept.symbolName = BuiltInPresets.customSymbolName
                return kept
            }
            remaps[preset.id] = preset.isAutoOnly ? BuiltInPresets.autoID : (survivor?.id ?? BuiltInPresets.autoID)
            return nil
        }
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
        let config = normalize(try JSONDecoder().decode(AppConfiguration.self, from: data))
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
