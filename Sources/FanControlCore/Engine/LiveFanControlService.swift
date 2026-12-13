import AppKit
import FanControlContracts
import Foundation

private actor TelemetryReader {
    private var client: SMCClient?
    private var keys: [String] = []
    private var aggregator = SensorAggregator()
    private let hid = IOHIDTemperatureReader()

    func read() throws -> SystemSnapshot {
        do {
            let smc = try client ?? SMCClient()
            client = smc
            let spec = try smc.probeFanProtocol()
            if keys.isEmpty { keys = try smc.sensorKeys() }
            let sensors = aggregator.aggregate(smc: smc.readings(keys), hid: hid?.readings() ?? [:])
            return SystemSnapshot(
                fans: try smc.fans(spec), sensors: sensors,
                smcFanProtocolSummary: spec.smcFanProtocolSummary)
        } catch {
            client = nil
            throw error
        }
    }
}

@MainActor public final class LiveFanControlService: FanControlServiceProtocol {
    public private(set) var currentSnapshot = SystemSnapshot()
    public private(set) var configuration: AppConfiguration
    public var onUpdate: (@MainActor () -> Void)?
    public var history: [TelemetrySample] { buffer.samples }
    private let store: ConfigurationStore
    private let helper = HelperXPCClient()
    private let reader = TelemetryReader()
    private var buffer = TelemetryHistoryBuffer()
    private var planner = FanControlPlanner()
    private var polling: Task<Void, Never>?
    private var sent = [Int: Double]()
    private var restoring = false
    private var cachedHelperStatus: HelperStatus
    private var lastHelperCheckUptime: Double = -.infinity
    nonisolated(unsafe) private var activationObserver: NSObjectProtocol?

    public convenience init() { self.init(store: ConfigurationStore()) }

    init(store: ConfigurationStore) {
        self.store = store
        configuration = store.load()
        configuration.preferences.launchAtLogin = helper.loginEnabled
        let initialHelperStatus = helper.status
        self.cachedHelperStatus = initialHelperStatus
        self.lastHelperCheckUptime = ProcessInfo.processInfo.systemUptime
        currentSnapshot.helperStatus = initialHelperStatus
        currentSnapshot.activePresetID = configuration.selectedPresetID
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    public func start() {
        if activationObserver == nil {
            activationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshHelperStatus()
                }
            }
        }
        guard polling == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = await self?.tick() else { return }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    public func stopAndRestoreIfNeeded() async {
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
            activationObserver = nil
        }
        polling?.cancel()
        await polling?.value
        polling = nil
        if configuration.safety.restoreAutoOnQuit && (currentSnapshot.isControlLive || !sent.isEmpty) {
            await restore()
        }
    }

    private func plan(_ snapshot: inout SystemSnapshot, peak: Double?) {
        let apps = configuration.automation.isEnabled ? SystemContextMonitor.runningBundleIDs : []
        (snapshot.activePresetID, snapshot.activeAutomationReason) = AutomationEngine.resolve(
            configuration, running: apps, lowPower: snapshot.isLowPowerMode, power: snapshot.powerSource
        )
        planner.compute(
            &snapshot, configuration: configuration, peak: peak, now: ProcessInfo.processInfo.systemUptime
        )
    }

    private func accept(_ config: AppConfiguration) {
        configuration = config
        var preview = currentSnapshot
        preview.lastControlError = nil
        plan(&preview, peak: preview.sensors.first { $0.id == "virtual:peak_temp" }?.value)
        currentSnapshot = preview
    }

    private func tick() async -> Double {
        defer { onUpdate?() }
        do {
            var snapshot = try await reader.read()
            guard !Task.isCancelled else { return configuration.preferences.pollIntervalSeconds }
            snapshot.machineModel = [SystemContextMonitor.model, SystemContextMonitor.chip].joined(
                separator: " ")
            snapshot.powerSource = SystemContextMonitor.power
            snapshot.isLowPowerMode = SystemContextMonitor.lowPower
            snapshot.thermalPressure = SystemContextMonitor.thermal
            snapshot.conflictingApps = SystemContextMonitor.conflicts
            let uptime = ProcessInfo.processInfo.systemUptime
            let recheckInterval: Double = (cachedHelperStatus == .requiresApproval) ? 5.0 : 60.0
            if uptime - lastHelperCheckUptime >= recheckInterval {
                cachedHelperStatus = helper.status
                lastHelperCheckUptime = uptime
            }
            snapshot.helperStatus = cachedHelperStatus
            snapshot.isControlLive =
                snapshot.helperStatus.isLiveCapable && snapshot.conflictingApps.isEmpty
            let values = Dictionary(uniqueKeysWithValues: snapshot.sensors.map { ($0.id, $0.value) })
            let peak = values["virtual:peak_temp"]
            plan(&snapshot, peak: peak)
            currentSnapshot = snapshot
            buffer.append(
                TelemetrySample(
                    timestamp: snapshot.timestamp,
                    fanRPMs: Dictionary(uniqueKeysWithValues: snapshot.fans.map { ($0.id, $0.actualRPM) }),
                    fanTargetRPMs: Dictionary(
                        uniqueKeysWithValues: snapshot.fans.map {
                            ($0.id, $0.computedTargetRPM ?? $0.targetRPM)
                        }),
                    cpuMaxTempC: values["virtual:cpu_max"], gpuMaxTempC: values["virtual:gpu_max"],
                    ssdTempC: values["virtual:ssd_max"],
                    batteryTempC: values["virtual:battery_max"], systemPowerWatts: values["smc:power:PSTR"],
                    sensorValues: values))
            if snapshot.isControlLive && !restoring {
                try await apply(snapshot, peak: peak)
            } else if !sent.isEmpty && !restoring {
                await restore()
            }
        } catch {
            currentSnapshot.lastControlError = error.localizedDescription
            currentSnapshot.isControlLive = false
            if !sent.isEmpty { await restore() }
        }
        return configuration.preferences.pollIntervalSeconds
    }

    private func apply(_ snapshot: SystemSnapshot, peak: Double?) async throws {
        guard let peak else {
            if !sent.isEmpty { await restore() }
            currentSnapshot.lastControlError = "온도 정보를 읽을 수 없습니다."
            currentSnapshot.isControlLive = false
            return
        }
        let config = configuration
        try await helper.heartbeat(config.safety, peak: peak)
        for fan in snapshot.fans {
            guard !Task.isCancelled, !restoring, configuration == config else { return }
            guard FanControlPlanner.needsCommand(fan, last: sent[fan.id]) else { continue }
            let rpm = fan.computedTargetRPM
            if let rpm { sent[fan.id] = rpm }
            try await helper.set(fan.id, rpm: rpm)
            if rpm == nil { sent[fan.id] = nil }
        }
    }

    private func restore() async {
        guard !restoring else { return }
        restoring = true
        defer { restoring = false }
        do {
            try await helper.restore()
            sent.removeAll()
        } catch { currentSnapshot.lastControlError = error.localizedDescription }
    }

    public func restoreAllFansToAuto() async {
        let restart = polling != nil
        polling?.cancel()
        await polling?.value
        polling = nil
        defer { if restart { start() } }
        var config = configuration
        config.selectedPresetID = BuiltInPresets.autoID
        config.automation.isEnabled = false
        update(config)
        if currentSnapshot.isControlLive || !sent.isEmpty { await restore() }
        onUpdate?()
    }

    private func update(_ config: AppConfiguration) {
        do {
            try store.save(config)
            accept(config)
        } catch { currentSnapshot.lastControlError = error.localizedDescription }
        onUpdate?()
    }

    public func selectPreset(_ presetID: UUID) {
        var config = configuration
        config.selectedPresetID = presetID
        update(config)
    }
    public func savePreset(_ preset: FanPreset) {
        var config = configuration
        if let index = config.presets.firstIndex(where: { $0.id == preset.id }) {
            config.presets[index] = preset
        } else {
            config.presets.append(preset)
        }
        update(config)
    }
    public func deletePreset(_ presetID: UUID) {
        guard configuration.presets.contains(where: { $0.id == presetID && !$0.isBuiltIn }) else {
            return
        }
        var config = configuration
        config.presets.removeAll { $0.id == presetID }
        if config.selectedPresetID == presetID { config.selectedPresetID = BuiltInPresets.autoID }
        config.automation.appRules.removeAll { $0.presetID == presetID }
        if config.automation.batteryPresetID == presetID { config.automation.batteryPresetID = nil }
        if config.automation.lowPowerModePresetID == presetID {
            config.automation.lowPowerModePresetID = nil
        }
        if config.automation.acPowerPresetID == presetID { config.automation.acPowerPresetID = nil }
        update(config)
    }
    public func duplicatePreset(_ presetID: UUID) -> FanPreset? {
        guard var copy = configuration.presets.first(where: { $0.id == presetID }) else { return nil }
        copy.id = UUID()
        copy.name += " 복사본"
        copy.isBuiltIn = false
        savePreset(copy)
        return configuration.presets.first { $0.id == copy.id }
    }
    public func updateFanMode(fanIndex: Int?, mode: FanControlMode) {
        var config = configuration
        guard var index = config.presets.firstIndex(where: { $0.id == config.selectedPresetID }) else {
            return
        }
        let current = config.presets[index]
        let isImplicitCustom =
            current.id == BuiltInPresets.quickCustomID || (!current.isBuiltIn && current.name == "사용자 설정")
        if fanIndex == nil, mode == .auto, current.isBuiltIn || isImplicitCustom {
            config.selectedPresetID = BuiltInPresets.autoID
            update(config)
            return
        }
        if current.isBuiltIn {
            let baseDefaultMode = current.defaultMode
            if let existingIndex = config.presets.firstIndex(where: {
                $0.id == BuiltInPresets.quickCustomID || (!$0.isBuiltIn && $0.name == "사용자 설정")
            }) {
                config.presets[existingIndex].name = "사용자 설정"
                config.presets[existingIndex].symbolName = "slider.horizontal.3"
                config.presets[existingIndex].defaultMode = baseDefaultMode
                config.presets[existingIndex].perFanModes = [:]
                index = existingIndex
                config.selectedPresetID = config.presets[existingIndex].id
            } else {
                let copy = FanPreset(
                    id: BuiltInPresets.quickCustomID,
                    name: "사용자 설정",
                    symbolName: "slider.horizontal.3",
                    isBuiltIn: false,
                    syncAllFans: fanIndex == nil,
                    defaultMode: baseDefaultMode,
                    perFanModes: [:]
                )
                config.selectedPresetID = copy.id
                index = config.presets.count
                config.presets.append(copy)
            }
        } else if isImplicitCustom {
            config.presets[index].symbolName = "slider.horizontal.3"
        }
        config.presets[index].syncAllFans = fanIndex == nil
        if let fanIndex {
            config.presets[index].perFanModes[fanIndex] = mode
        } else {
            config.presets[index].defaultMode = mode
            config.presets[index].perFanModes = [:]
        }
        update(config)
    }
    public func updateAutomation(_ automation: AutomationConfig) {
        var config = configuration
        config.automation = automation
        update(config)
    }
    public func updateSafety(_ safety: SafetyConfig) {
        var config = configuration
        config.safety = safety
        update(config)
    }
    public func updatePreferences(_ preferences: AppPreferences) {
        var config = configuration
        config.preferences = preferences
        do {
            if preferences.launchAtLogin != configuration.preferences.launchAtLogin {
                try helper.setLogin(preferences.launchAtLogin)
            }
            update(config)
        } catch {
            currentSnapshot.lastControlError = error.localizedDescription
            onUpdate?()
        }
    }
    public func togglePinnedSensor(_ sensorID: String) {
        var config = configuration
        if config.preferences.pinnedSensorIDs.contains(sensorID) {
            config.preferences.pinnedSensorIDs.removeAll { $0 == sensorID }
        } else {
            config.preferences.pinnedSensorIDs.append(sensorID)
        }
        update(config)
    }
    public func exportConfigurationJSON() throws -> Data { try store.encode(configuration) }
    public func importConfigurationJSON(_ data: Data) throws {
        var config = try store.decode(data)
        config.preferences.launchAtLogin = helper.loginEnabled
        try store.save(config)
        accept(config)
        onUpdate?()
    }
    public func registerHelper() async throws {
        try helper.register()
        await refreshHelperStatus()
    }
    public func unregisterHelper() async throws {
        let restart = polling != nil
        polling?.cancel()
        await polling?.value
        polling = nil
        defer { if restart { start() } }
        if currentSnapshot.isControlLive || !sent.isEmpty {
            try await helper.restore()
            sent.removeAll()
        }
        try await helper.unregister()
        await refreshHelperStatus()
    }
    public func refreshHelperStatus() async {
        cachedHelperStatus = helper.status
        lastHelperCheckUptime = ProcessInfo.processInfo.systemUptime
        currentSnapshot.helperStatus = cachedHelperStatus
        currentSnapshot.conflictingApps = SystemContextMonitor.conflicts
        currentSnapshot.isControlLive =
            currentSnapshot.helperStatus.isLiveCapable && currentSnapshot.conflictingApps.isEmpty
        configuration.preferences.launchAtLogin = helper.loginEnabled
        onUpdate?()
    }
    public func openLoginItemsSettings() { helper.openSettings() }
    public func runningUserApplications() -> [RunningAppSummary] {
        SystemContextMonitor.runningUserApplications()
    }
}
