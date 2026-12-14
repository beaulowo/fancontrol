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
    private var emergencyLog: EmergencyLog
    private var planner = FanControlPlanner(model: SystemContextMonitor.model)
    private var arbiter = PresetArbiter()
    private var polling: Task<Void, Never>?
    private var sent = [Int: Double]()
    private var restoring = false
    private var cachedHelperStatus: HelperStatus
    private var lastHelperCheckUptime: Double = -.infinity
    nonisolated(unsafe) private var activationObserver: NSObjectProtocol?

    public convenience init() { self.init(store: ConfigurationStore()) }

    init(store: ConfigurationStore) {
        self.store = store
        emergencyLog = EmergencyLog(directory: store.url.deletingLastPathComponent())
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
        emergencyLog.record(currentSnapshot, stopping: true)
        if configuration.safety.restoreAutoOnQuit && (currentSnapshot.isControlLive || !sent.isEmpty) {
            await restore()
        }
        emergencyLog.flush()
    }

    private func automationDecision(
        _ config: AppConfiguration, context snapshot: SystemSnapshot
    ) -> AutomationEngine.Decision? {
        let apps = config.automation.isEnabled ? SystemContextMonitor.runningBundleIDs : []
        return AutomationEngine.decision(
            config, running: apps, lowPower: snapshot.isLowPowerMode, power: snapshot.powerSource)
    }

    private func plan(_ snapshot: inout SystemSnapshot) {
        (snapshot.activePresetID, snapshot.activeAutomationReason) = arbiter.resolve(
            automationDecision(configuration, context: snapshot), selected: configuration.selectedPresetID)
        planner.compute(
            &snapshot, configuration: configuration, now: ProcessInfo.processInfo.systemUptime
        )
    }

    /// 사용자가 고른 프리셋은 자동 전환 조건이 바뀔 때까지 자동 전환보다 앞선다.
    private func choose(_ presetID: UUID, in config: inout AppConfiguration) {
        config.selectedPresetID = presetID
        arbiter.choose(whileDeciding: automationDecision(config, context: currentSnapshot))
    }

    /// 사용자 설정은 이름이 정해진 칸 하나뿐이다. 다른 ID나 이름으로 저장해도 그 칸을 덮어쓴다.
    /// 저장된 프리셋의 ID를 돌려준다.
    @discardableResult
    private static func upsert(_ preset: FanPreset, into config: inout AppConfiguration) -> UUID {
        var preset = preset
        if !preset.isBuiltIn {
            preset.name = BuiltInPresets.customName
            if let slot = config.presets.first(where: { !$0.isBuiltIn }) { preset.id = slot.id }
        }
        if let index = config.presets.firstIndex(where: { $0.id == preset.id }) {
            config.presets[index] = preset
        } else {
            config.presets.append(preset)
        }
        return preset.id
    }

    private func accept(_ config: AppConfiguration) {
        configuration = config
        var preview = currentSnapshot
        preview.lastControlError = nil
        plan(&preview)
        currentSnapshot = preview
    }

    private func tick() async -> Double {
        defer { onUpdate?() }
        do {
            var snapshot = try await reader.read()
            guard !Task.isCancelled else { return configuration.preferences.pollIntervalSeconds }
            snapshot.machineModel = SystemContextMonitor.displayName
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
            plan(&snapshot)
            emergencyLog.record(snapshot)
            currentSnapshot = snapshot
            buffer.append(
                TelemetrySample(
                    timestamp: snapshot.timestamp,
                    fanRPMs: Dictionary(uniqueKeysWithValues: snapshot.fans.map { ($0.id, $0.actualRPM) }),
                    // 읽기 전용일 때 계산한 목표는 팬에 보내지 않으므로 팬이 실제로 따르는 목표를 남긴다.
                    fanTargetRPMs: Dictionary(
                        uniqueKeysWithValues: snapshot.fans.map {
                            ($0.id, snapshot.isControlLive ? $0.computedTargetRPM ?? $0.targetRPM : $0.targetRPM)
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
        choose(presetID, in: &config)
        update(config)
    }
    public func savePreset(_ preset: FanPreset) {
        var config = configuration
        Self.upsert(preset, into: &config)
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
    /// 기본 프리셋의 내용을 하나뿐인 사용자 설정에 옮겨 적는다. 사용자 설정이 있으면 덮어쓴다.
    public func copyIntoCustomPreset(_ presetID: UUID) -> FanPreset? {
        guard let source = configuration.presets.first(where: { $0.id == presetID }),
            source.isBuiltIn, !source.isAutoOnly
        else { return nil }
        var custom = configuration.presets.first { !$0.isBuiltIn } ?? BuiltInPresets.newCustomPreset()
        custom.syncAllFans = source.syncAllFans
        custom.defaultMode = source.defaultMode
        custom.perFanModes = source.perFanModes
        savePreset(custom)
        return configuration.presets.first { !$0.isBuiltIn }
    }
    public func updateFanMode(fanIndex: Int?, mode: FanControlMode) {
        var config = configuration
        // 화면에 보이는 프리셋(자동 전환이 고른 것 포함)을 기준으로 고친다.
        guard
            let base = config.presets.first(where: { $0.id == currentSnapshot.activePresetID })
                ?? config.presets.first(where: { $0.id == config.selectedPresetID })
        else { return }
        if fanIndex == nil, mode == .auto {
            choose(BuiltInPresets.autoID, in: &config)
            update(config)
            return
        }
        var preset = base
        if base.isBuiltIn {
            // 기본 프리셋은 그대로 두고 하나뿐인 사용자 설정에 옮겨 적는다.
            preset = config.presets.first { !$0.isBuiltIn } ?? BuiltInPresets.newCustomPreset()
            preset.defaultMode = base.defaultMode
            preset.perFanModes = base.perFanModes
        }
        preset.syncAllFans = fanIndex == nil
        if let fanIndex {
            preset.perFanModes[fanIndex] = mode
        } else {
            preset.defaultMode = mode
            preset.perFanModes = [:]
        }
        let savedID = Self.upsert(preset, into: &config)
        choose(savedID, in: &config)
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
        arbiter.reset()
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
