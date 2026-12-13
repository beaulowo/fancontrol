import Foundation

@MainActor
public final class PreviewMockService: FanControlServiceProtocol {
    public private(set) var currentSnapshot: SystemSnapshot
    public private(set) var history: [TelemetrySample]
    public private(set) var configuration: AppConfiguration
    public var onUpdate: (@MainActor () -> Void)?

    private var timer: Timer?
    private var tickCount: Int = 0

    public init() {
        let config = AppConfiguration.defaultConfiguration()
        self.configuration = config

        let now = Date()
        let initialSensors = PreviewMockService.makeSensors(phase: 0)
        let initialFans = PreviewMockService.makeFans(
            mode0: .auto,
            mode1: .auto,
            actual0: 2420,
            actual1: 2390,
            computed0: nil,
            computed1: nil
        )

        self.currentSnapshot = SystemSnapshot(
            timestamp: now,
            fans: initialFans,
            sensors: initialSensors,
            powerSource: .acPower,
            isLowPowerMode: false,
            thermalPressure: .nominal,
            helperStatus: .enabled,
            isControlLive: true,
            activePresetID: config.selectedPresetID,
            activeAutomationReason: nil,
            conflictingApps: [],
            lastControlError: nil,
            machineModel: "MacBook Pro (Apple M5 Pro)",
            smcFanProtocolSummary: "2팬 · F0md/F1md (FVer 2)"
        )

        var samples: [TelemetrySample] = []
        for idx in stride(from: -180, through: 0, by: 1) {
            let phase = Double(idx) * 0.08
            let cpu = 53.0 + sin(phase) * 5.0 + cos(phase * 0.4) * 3.0
            let gpu = 47.0 + sin(phase * 0.9 + 0.5) * 4.5
            let rpm0 = 2400.0 + max(0, cpu - 50.0) * 140.0
            let rpm1 = 2360.0 + max(0, cpu - 50.0) * 135.0
            samples.append(
                TelemetrySample(
                    timestamp: now.addingTimeInterval(TimeInterval(idx)),
                    fanRPMs: [0: rpm0, 1: rpm1],
                    fanTargetRPMs: [0: rpm0, 1: rpm1],
                    cpuMaxTempC: cpu,
                    gpuMaxTempC: gpu,
                    ssdTempC: 37.0 + sin(phase * 0.2) * 1.2,
                    batteryTempC: 28.0 + sin(phase * 0.1) * 0.6,
                    systemPowerWatts: 19.5 + sin(phase) * 6.0,
                    sensorValues: [
                        "virtual:cpu_max": cpu,
                        "virtual:gpu_max": gpu,
                        "virtual:ssd_max": 37.0,
                        "virtual:battery_max": 28.0,
                        "smc:power:PSTR": 19.5 + sin(phase) * 6.0,
                    ]
                )
            )
        }
        self.history = samples
    }

    public func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepSimulation()
            }
        }
    }

    public func stopAndRestoreIfNeeded() async {
        timer?.invalidate()
        timer = nil
    }

    public func selectPreset(_ presetID: UUID) {
        configuration.selectedPresetID = presetID
        currentSnapshot.activePresetID = presetID
        applyActivePresetToSnapshot()
        onUpdate?()
    }

    public func savePreset(_ preset: FanPreset) {
        if let idx = configuration.presets.firstIndex(where: { $0.id == preset.id }) {
            configuration.presets[idx] = preset
        } else {
            configuration.presets.append(preset)
        }
        onUpdate?()
    }

    public func deletePreset(_ presetID: UUID) {
        guard let target = configuration.presets.first(where: { $0.id == presetID }), !target.isBuiltIn else { return }
        configuration.presets.removeAll { $0.id == presetID }
        if configuration.selectedPresetID == presetID {
            configuration.selectedPresetID = BuiltInPresets.autoID
            currentSnapshot.activePresetID = BuiltInPresets.autoID
        }
        applyActivePresetToSnapshot()
        onUpdate?()
    }

    public func duplicatePreset(_ presetID: UUID) -> FanPreset? {
        guard let original = configuration.presets.first(where: { $0.id == presetID }) else { return nil }
        let copy = FanPreset(
            id: UUID(),
            name: "\(original.name) 복사본",
            symbolName: original.symbolName,
            isBuiltIn: false,
            syncAllFans: original.syncAllFans,
            defaultMode: original.defaultMode,
            perFanModes: original.perFanModes
        )
        configuration.presets.append(copy)
        onUpdate?()
        return copy
    }

    public func updateFanMode(fanIndex: Int?, mode: FanControlMode) {
        guard var preset = configuration.presets.first(where: { $0.id == configuration.selectedPresetID }) else { return }
        let isImplicitCustom = preset.id == BuiltInPresets.quickCustomID || (!preset.isBuiltIn && preset.name == "사용자 설정")
        if fanIndex == nil, mode == .auto, preset.isBuiltIn || isImplicitCustom {
            configuration.selectedPresetID = BuiltInPresets.autoID
            currentSnapshot.activePresetID = BuiltInPresets.autoID
            applyActivePresetToSnapshot()
            onUpdate?()
            return
        }
        if preset.isBuiltIn {
            let baseDefault = preset.defaultMode
            if let existingIdx = configuration.presets.firstIndex(where: {
                $0.id == BuiltInPresets.quickCustomID || (!$0.isBuiltIn && $0.name == "사용자 설정")
            }) {
                var reused = configuration.presets[existingIdx]
                reused.name = "사용자 설정"
                reused.symbolName = "slider.horizontal.3"
                reused.syncAllFans = fanIndex == nil
                reused.defaultMode = fanIndex == nil ? mode : baseDefault
                reused.perFanModes = fanIndex.map { [$0: mode] } ?? [:]
                configuration.presets[existingIdx] = reused
                configuration.selectedPresetID = reused.id
                currentSnapshot.activePresetID = reused.id
            } else {
                let custom = FanPreset(
                    id: BuiltInPresets.quickCustomID,
                    name: "사용자 설정",
                    symbolName: "slider.horizontal.3",
                    isBuiltIn: false,
                    syncAllFans: fanIndex == nil,
                    defaultMode: fanIndex == nil ? mode : baseDefault,
                    perFanModes: fanIndex.map { [$0: mode] } ?? [:]
                )
                configuration.presets.append(custom)
                configuration.selectedPresetID = custom.id
                currentSnapshot.activePresetID = custom.id
            }
        } else {
            if isImplicitCustom {
                preset.symbolName = "slider.horizontal.3"
            }
            if let fanIndex {
                preset.syncAllFans = false
                preset.perFanModes[fanIndex] = mode
            } else {
                preset.syncAllFans = true
                preset.defaultMode = mode
                preset.perFanModes = [:]
            }
            savePreset(preset)
        }
        applyActivePresetToSnapshot()
        onUpdate?()
    }

    public func updateAutomation(_ automation: AutomationConfig) {
        configuration.automation = automation
        onUpdate?()
    }

    public func updateSafety(_ safety: SafetyConfig) {
        configuration.safety = safety
        onUpdate?()
    }

    public func updatePreferences(_ preferences: AppPreferences) {
        configuration.preferences = preferences
        onUpdate?()
    }

    public func togglePinnedSensor(_ sensorID: String) {
        if let idx = configuration.preferences.pinnedSensorIDs.firstIndex(of: sensorID) {
            configuration.preferences.pinnedSensorIDs.remove(at: idx)
        } else {
            configuration.preferences.pinnedSensorIDs.append(sensorID)
        }
        onUpdate?()
    }

    public func exportConfigurationJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(configuration)
    }

    public func importConfigurationJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(AppConfiguration.self, from: data)
        configuration = decoded
        currentSnapshot.activePresetID = decoded.selectedPresetID
        applyActivePresetToSnapshot()
        onUpdate?()
    }

    public func registerHelper() async throws {
        currentSnapshot.helperStatus = .enabled
        currentSnapshot.isControlLive = true
        onUpdate?()
    }

    public func unregisterHelper() async throws {
        currentSnapshot.helperStatus = .notRegistered
        currentSnapshot.isControlLive = false
        onUpdate?()
    }

    public func refreshHelperStatus() async {
        onUpdate?()
    }

    public func openLoginItemsSettings() {}

    public func runningUserApplications() -> [RunningAppSummary] {
        [
            RunningAppSummary(bundleIdentifier: "com.apple.FinalCut", name: "Final Cut Pro"),
            RunningAppSummary(bundleIdentifier: "com.apple.dt.Xcode", name: "Xcode"),
            RunningAppSummary(bundleIdentifier: "com.microsoft.VSCode", name: "Visual Studio Code"),
        ]
    }

    public func restoreAllFansToAuto() async {
        selectPreset(BuiltInPresets.autoID)
    }

    private func stepSimulation() {
        tickCount += 1
        let phase = Double(tickCount) * 0.12
        let sensors = PreviewMockService.makeSensors(phase: phase)
        currentSnapshot.timestamp = Date()
        currentSnapshot.sensors = sensors
        applyActivePresetToSnapshot()

        let cpu = sensors.first(where: { $0.id == "virtual:cpu_max" })?.value
        let gpu = sensors.first(where: { $0.id == "virtual:gpu_max" })?.value
        let ssd = sensors.first(where: { $0.id == "virtual:ssd_max" })?.value
        let bat = sensors.first(where: { $0.id == "virtual:battery_max" })?.value
        let pwr = sensors.first(where: { $0.id == "smc:power:PSTR" })?.value

        var fanRPMs: [Int: Double] = [:]
        var fanTargets: [Int: Double] = [:]
        for fan in currentSnapshot.fans {
            fanRPMs[fan.id] = fan.actualRPM
            fanTargets[fan.id] = fan.targetRPM
        }

        let sensorValues = Dictionary(uniqueKeysWithValues: sensors.map { ($0.id, $0.value) })
        history.append(
            TelemetrySample(
                timestamp: currentSnapshot.timestamp,
                fanRPMs: fanRPMs,
                fanTargetRPMs: fanTargets,
                cpuMaxTempC: cpu,
                gpuMaxTempC: gpu,
                ssdTempC: ssd,
                batteryTempC: bat,
                systemPowerWatts: pwr,
                sensorValues: sensorValues
            )
        )
        if history.count > 900 {
            history.removeFirst(history.count - 900)
        }
        onUpdate?()
    }

    private func applyActivePresetToSnapshot() {
        guard let preset = configuration.presets.first(where: { $0.id == currentSnapshot.activePresetID }) else { return }
        let mode0 = preset.mode(forFan: 0)
        let mode1 = preset.mode(forFan: 1)

        func target(for mode: FanControlMode) -> (actual: Double, computed: Double?) {
            switch mode {
            case .auto:
                return (2420, nil)
            case .constant(let rpm):
                let clamped = Double(max(0, min(7826, rpm)))
                return (clamped, clamped)
            case .sensorCurve(let curve):
                let temp = currentSnapshot.sensors.first(where: { $0.id == curve.sensorID })?.value ?? 54.0
                let sorted = curve.points.sorted { $0.temperatureC < $1.temperatureC }
                guard let first = sorted.first, let last = sorted.last else { return (2400, 2400) }
                if temp <= first.temperatureC {
                    let rpm = curve.allowZeroRPMBelowFirstPoint ? 0.0 : Double(first.rpm)
                    return (rpm, rpm)
                }
                if temp >= last.temperatureC {
                    return (Double(last.rpm), Double(last.rpm))
                }
                for i in 0..<(sorted.count - 1) {
                    let a = sorted[i]
                    let b = sorted[i + 1]
                    if temp >= a.temperatureC && temp <= b.temperatureC {
                        let span = max(0.01, b.temperatureC - a.temperatureC)
                        let t = (temp - a.temperatureC) / span
                        let rpm = Double(a.rpm) + t * Double(b.rpm - a.rpm)
                        return (rpm, rpm)
                    }
                }
                return (2400, 2400)
            }
        }

        let t0 = target(for: mode0)
        let t1 = target(for: mode1)
        currentSnapshot.fans = PreviewMockService.makeFans(
            mode0: mode0,
            mode1: mode1,
            actual0: t0.actual,
            actual1: t1.actual,
            computed0: t0.computed,
            computed1: t1.computed
        )
    }

    private static func makeFans(
        mode0: FanControlMode,
        mode1: FanControlMode,
        actual0: Double,
        actual1: Double,
        computed0: Double?,
        computed1: Double?
    ) -> [FanSnapshot] {
        [
            FanSnapshot(
                id: 0,
                name: "왼쪽 팬",
                actualRPM: actual0,
                targetRPM: computed0 ?? actual0,
                computedTargetRPM: computed0,
                minRPM: 2317,
                maxRPM: 7826,
                dutyCyclePercent: actual0 <= 0 ? 0 : min(100, (actual0 / 7826.0) * 100.0),
                powerWatts: actual0 <= 0 ? 0.25 : 0.3 + pow(actual0 / 7826.0, 2.2) * 3.8,
                hardwareModeRaw: computed0 == nil ? 0 : 1,
                appliedMode: mode0,
                isOverriddenByEmergency: false
            ),
            FanSnapshot(
                id: 1,
                name: "오른쪽 팬",
                actualRPM: actual1,
                targetRPM: computed1 ?? actual1,
                computedTargetRPM: computed1,
                minRPM: 2317,
                maxRPM: 7826,
                dutyCyclePercent: actual1 <= 0 ? 0 : min(100, (actual1 / 7826.0) * 100.0),
                powerWatts: actual1 <= 0 ? 0.25 : 0.3 + pow(actual1 / 7826.0, 2.2) * 3.8,
                hardwareModeRaw: computed1 == nil ? 0 : 1,
                appliedMode: mode1,
                isOverriddenByEmergency: false
            ),
        ]
    }

    private static func makeSensors(phase: Double) -> [SensorReading] {
        let cpuMax = 55.0 + sin(phase) * 4.5
        let cpuAvg = cpuMax - 4.2
        let gpuMax = 48.0 + cos(phase * 0.8) * 3.8
        let ssd = 37.0 + sin(phase * 0.3) * 0.9
        let bat = 28.0 + cos(phase * 0.2) * 0.5
        let pstr = 20.5 + sin(phase) * 5.0
        let peak = max(cpuMax, gpuMax)

        return [
            SensorReading(id: "virtual:cpu_max", displayName: "CPU 최대 온도", category: .virtual, value: cpuMax, minSessionValue: 44.0, maxSessionValue: 68.5, isComposite: true),
            SensorReading(id: "virtual:cpu_avg", displayName: "CPU 평균 온도", category: .virtual, value: cpuAvg, minSessionValue: 41.0, maxSessionValue: 62.0, isComposite: true),
            SensorReading(id: "virtual:gpu_max", displayName: "GPU 최대 온도", category: .virtual, value: gpuMax, minSessionValue: 38.0, maxSessionValue: 59.0, isComposite: true),
            SensorReading(id: "virtual:ssd_max", displayName: "SSD 온도", category: .virtual, value: ssd, minSessionValue: 33.0, maxSessionValue: 41.5, isComposite: true),
            SensorReading(id: "virtual:battery_max", displayName: "배터리 온도", category: .virtual, value: bat, minSessionValue: 26.5, maxSessionValue: 30.2, isComposite: true),
            SensorReading(id: "virtual:peak_temp", displayName: "전체 최고 온도", category: .virtual, value: peak, minSessionValue: 44.0, maxSessionValue: 68.5, isComposite: true),
            SensorReading(id: "smc:temp:TPDX", displayName: "CPU 다이 피크", rawKey: "TPDX", category: .cpu, value: cpuMax, minSessionValue: 44.0, maxSessionValue: 68.5),
            SensorReading(id: "iohid:PMU tdie1", displayName: "PMU 다이 1", rawKey: "PMU tdie1", category: .cpu, value: cpuAvg + 1.0, minSessionValue: 42.0, maxSessionValue: 63.0),
            SensorReading(id: "smc:temp:TRDX", displayName: "GPU 다이 피크", rawKey: "TRDX", category: .gpu, value: gpuMax, minSessionValue: 38.0, maxSessionValue: 59.0),
            SensorReading(id: "smc:temp:TH0a", displayName: "NAND 플래시 A", rawKey: "TH0a", category: .ssd, value: ssd, minSessionValue: 33.0, maxSessionValue: 41.5),
            SensorReading(id: "smc:temp:TB0T", displayName: "배터리 팩 1", rawKey: "TB0T", category: .battery, value: bat, minSessionValue: 26.5, maxSessionValue: 30.2),
            SensorReading(id: "smc:power:PSTR", displayName: "시스템 총 소비전력", rawKey: "PSTR", category: .power, kind: .power, value: pstr, minSessionValue: 11.2, maxSessionValue: 42.8),
            SensorReading(id: "smc:power:PDTR", displayName: "DC 입력 전력", rawKey: "PDTR", category: .power, kind: .power, value: max(0, pstr - 2.4), minSessionValue: 0.0, maxSessionValue: 40.1),
        ]
    }
}
