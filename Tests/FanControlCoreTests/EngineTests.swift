import FanControlContracts
import Foundation
import ServiceManagement
import Testing

@testable import FanControlCore

@Test func curveControl() {
    var evaluator = CurveEvaluator()
    var curve = FanCurve(
        sensorID: "test",
        points: [CurvePoint(temperatureC: 80, rpm: 8000), CurvePoint(temperatureC: 40, rpm: 1000)],
        maxRampRPMPerSecond: 500)
    var fan = FanSnapshot(id: 0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2000, maxRPM: 7000)
    func rpm(_ temp: Double, _ now: Double) -> Double? {
        evaluator.evaluate(curve, fan: fan, temperature: temp, now: now)
    }
    #expect(rpm(60, 0) == 4500)
    #expect(rpm(58, 1) == 4500)
    #expect(rpm(61, 2) == 4500)
    #expect(rpm(90, 2.5) == 4750)
    #expect(rpm(90, 10) == 7000)
    #expect(rpm(0, 11) == 6500)
    #expect(rpm(39, 30) == 2000)
    fan.id = 1
    #expect(rpm(80, 30) == 7000)
    curve.allowZeroRPMBelowFirstPoint = true
    #expect(rpm(39, 31) == 0)
    #expect(rpm(45, 32) == 2000)
}

@Test func customCurveSmoothsSpikesAndSustainedHeat() throws {
    let curve = FanCurve(
        sensorID: "virtual:cpu_max",
        points: [CurvePoint(temperatureC: 50, rpm: 2350), CurvePoint(temperatureC: 68, rpm: 2650),
                 CurvePoint(temperatureC: 78, rpm: 3900), CurvePoint(temperatureC: 86, rpm: 5600)],
        hysteresisC: 3, maxRampRPMPerSecond: 220)
    let fan = FanSnapshot(id: 0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2317, maxRPM: 7826)
    var evaluator = CurveEvaluator()
    func rpm(_ temperature: Double, _ now: Double) throws -> Double {
        let result = evaluator.evaluate(curve, fan: fan, temperature: temperature, now: now)
        return try #require(result)
    }

    let base = try rpm(55, 0)
    let spike = try rpm(74, 1)
    #expect(abs(spike - base - 19 * (1 - exp(-0.2)) * 300 / 18) < 0.001)
    #expect(try rpm(55, 2) == spike)
    #expect(try rpm(55, 20) < base + 2)

    evaluator.reset(fan.id)
    var last = try rpm(55, 0)
    #expect(last == base)
    #expect(try rpm(86, 0) == base)
    for second in 1...20 {
        let current = try rpm(86, Double(second))
        #expect(current > last)
        #expect(current - last <= 220.001)
        last = current
    }
    #expect((5475...5600).contains(last))
    #expect(try rpm(86, 50) > 5599)
}

@Test func customProtectionUsesBothChipsAndRespectsAuto() throws {
    var config = AppConfiguration.defaultConfiguration()
    var custom = BuiltInPresets.newCustomPreset()
    custom.defaultMode = .sensorCurve(FanCurve(
        sensorID: "virtual:battery_max",
        points: [CurvePoint(temperatureC: 40, rpm: 2400), CurvePoint(temperatureC: 55, rpm: 7000)],
        allowZeroRPMBelowFirstPoint: true))
    config.presets.append(custom)
    let fan = FanSnapshot(id: 0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2317, maxRPM: 7826)
    var snapshot = SystemSnapshot(fans: [fan], sensors: [
        SensorReading(id: "virtual:cpu_max", displayName: "CPU", category: .virtual, value: 50),
        SensorReading(id: "virtual:gpu_max", displayName: "GPU", category: .virtual, value: 50),
        SensorReading(id: "virtual:battery_max", displayName: "Battery", category: .virtual, value: 30)
    ], activePresetID: custom.id)
    var planner = FanControlPlanner()
    func target(_ time: Double) -> Double? {
        planner.compute(&snapshot, configuration: config, now: time)
        return snapshot.fans[0].computedTargetRPM
    }
    #expect(target(0) == 0)
    snapshot.sensors[0].value = 100
    #expect(target(1) == 0)
    #expect(try #require(target(70)).rounded() == 6252)
    #expect(!snapshot.fans[0].isOverriddenByEmergency)
    snapshot.sensors[0].value = 50
    snapshot.sensors[1].value = 94
    #expect(target(140) == 5071.5)
    snapshot.sensors[2].value = 56
    #expect(target(210) == 7000)
    snapshot.sensors.removeFirst()
    #expect(target(211) == nil)
    #expect(snapshot.fans[0].appliedMode == .auto)
    snapshot.thermalPressure = .critical
    #expect(target(212) == fan.maxRPM)
    #expect(snapshot.fans[0].isOverriddenByEmergency)
    snapshot.activePresetID = BuiltInPresets.autoID
    #expect(target(213) == nil)
    #expect(!snapshot.fans[0].isOverriddenByEmergency)
}

@Test func legacyEmergencySettingsAreIgnored() throws {
    let store = ConfigurationStore()
    let config = AppConfiguration.defaultConfiguration()
    let data = try store.encode(config)
    var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var safety = try #require(legacy["safety"] as? [String: Any])
    safety["emergencyOverrideEnabled"] = true
    safety["emergencyThresholdC"] = 85
    safety["emergencyRecoveryDeltaC"] = 5
    legacy["safety"] = safety
    let loaded = try store.decode(JSONSerialization.data(withJSONObject: legacy))
    #expect(loaded == config)
    #expect(!String(decoding: try store.encode(loaded), as: UTF8.self).contains("emergency"))
}

@Test func watchdogTimeout() {
    var watchdog = WatchdogController()
    var restores = 0
    watchdog.arm(0, now: 0)
    watchdog.heartbeat(now: 4, seconds: 12)
    watchdog.check(now: 15) { restores += 1 }
    #expect(restores == 0)
    #expect(throws: CocoaError.self) {
        try watchdog.check(now: 16) { throw CocoaError(.fileWriteUnknown) }
    }
    #expect(watchdog.armed)
    watchdog.check(now: 18) { restores += 1 }
    watchdog.check(now: 20) { restores += 1 }
    #expect(restores == 1)
    #expect(!watchdog.armed)
}

@Test func automationPriority() {
    var config = AppConfiguration.defaultConfiguration()
    typealias P = BuiltInPresets
    config.automation = AutomationConfig(
        isEnabled: true, acPowerPresetID: P.performanceID, batteryPresetID: P.balancedID,
        lowPowerModePresetID: P.silentID,
        appRules: [
            AppPresetRule(bundleIdentifier: "A", appName: "A", presetID: P.maxCoolingID),
            AppPresetRule(bundleIdentifier: "B", appName: "B", presetID: P.performanceID),
        ])
    func resolve(_ apps: Set<String>, _ low: Bool, _ power: PowerSourceState = .battery) -> UUID {
        AutomationEngine.decision(config, running: apps, lowPower: low, power: power)?.presetID
            ?? config.selectedPresetID
    }
    #expect(resolve(["B", "A"], true) == P.maxCoolingID)
    config.automation.appRules[0].isEnabled = false
    #expect(resolve(["B", "A"], true) == P.performanceID)
    #expect(resolve([], true) == P.silentID)
    #expect(resolve([], false) == P.balancedID)
    #expect(resolve([], false, .acPower) == P.performanceID)
    config.automation.batteryPresetID = nil
    #expect(resolve([], false) == P.autoID)
    #expect(config.selectedPresetID == P.autoID)
}

@Test func configurationPersistence() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigurationStore(url: dir.appending(path: "config.json"))
    var config = AppConfiguration.defaultConfiguration()
    #expect(store.load() == config)
    config.selectedPresetID = BuiltInPresets.silentID
    try store.save(config)
    #expect(store.load() == config)
    #expect(try store.decode(store.encode(config)) == config)
    config.presets.append(config.presets[0])
    let invalid = try JSONEncoder().encode(config)
    #expect(throws: CocoaError.self) { try store.decode(invalid) }
    try invalid.write(to: store.url)
    #expect(store.load() == .defaultConfiguration())
}

@Test func telemetryFilteringAndHistory() {
    var aggregator = SensorAggregator()
    let first = aggregator.aggregate(
        smc: ["TPD0": 50, "TPD1": 0, "TRDX": 130, "PSTR": 150], hid: ["PMU tdie1": 60])
    #expect(first.first { $0.id == "virtual:cpu_avg" }?.value == 55)
    #expect(first.first { $0.id == "virtual:peak_temp" }?.value == 60)
    #expect(first.first { $0.id == "smc:power:PSTR" }?.value == 150)
    let next = aggregator.aggregate(smc: ["TPD0": 45], hid: [:])
    #expect(next.first { $0.id == "virtual:cpu_max" }?.maxSessionValue == 60)
    // 0.5초 간격으로 읽어도 15분을 모두 보관한다.
    let start = Date(timeIntervalSinceReferenceDate: 0)
    var history = TelemetryHistoryBuffer()
    for i in 0...2000 {
        history.append(
            TelemetrySample(timestamp: start.addingTimeInterval(Double(i) * 0.5), systemPowerWatts: Double(i)))
    }
    #expect(history.samples.count == 1801)
    #expect(history.samples.first?.systemPowerWatts == 200)
    #expect(history.samples.last?.systemPowerWatts == 2000)
    // 시각이 같아도 상한을 넘지 않는다.
    var burst = TelemetryHistoryBuffer()
    for _ in 0...(TelemetryHistoryBuffer.capacity + 10) { burst.append(TelemetrySample(timestamp: start)) }
    #expect(burst.samples.count == TelemetryHistoryBuffer.capacity)
}

@Test func manualSelectionOverridesAutomationUntilConditionsChange() {
    typealias P = BuiltInPresets
    let battery = AutomationEngine.Decision(presetID: P.silentID, reason: "배터리")
    let adapter = AutomationEngine.Decision(presetID: P.performanceID, reason: "전원 어댑터")
    var arbiter = PresetArbiter()
    #expect(arbiter.resolve(battery, selected: P.balancedID).presetID == P.silentID)
    #expect(arbiter.resolve(battery, selected: P.balancedID).reason == "배터리")

    arbiter.choose(whileDeciding: battery)
    #expect(arbiter.resolve(battery, selected: P.balancedID).presetID == P.balancedID)
    #expect(arbiter.resolve(battery, selected: P.balancedID).reason == nil)
    // 전원이 바뀌면 다시 자동 전환을 따르고, 되돌아와도 직접 고른 값으로 돌아가지 않는다.
    #expect(arbiter.resolve(adapter, selected: P.balancedID).presetID == P.performanceID)
    #expect(arbiter.resolve(battery, selected: P.balancedID).presetID == P.silentID)

    // 규칙이 없을 때 고른 뒤 규칙이 생기면 규칙을 따른다.
    arbiter.choose(whileDeciding: nil)
    #expect(arbiter.resolve(nil, selected: P.maxCoolingID).presetID == P.maxCoolingID)
    #expect(arbiter.resolve(adapter, selected: P.maxCoolingID).presetID == P.performanceID)
}

@MainActor @Test func selectingPresetWinsOverActiveAutomationRule() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let service = LiveFanControlService(store: ConfigurationStore(url: dir.appending(path: "config.json")))
    typealias P = BuiltInPresets
    // 테스트에서는 첫 측정 전이므로 전원 어댑터 상태다.
    service.updateAutomation(AutomationConfig(isEnabled: true, acPowerPresetID: P.performanceID))
    #expect(service.currentSnapshot.activePresetID == P.performanceID)
    #expect(service.currentSnapshot.activeAutomationReason != nil)

    service.selectPreset(P.silentID)
    #expect(service.currentSnapshot.activePresetID == P.silentID)
    #expect(service.currentSnapshot.activeAutomationReason == nil)

    // 직접 고친 팬 설정도 지금 보이는 프리셋을 기준으로 사용자 설정에 담긴다.
    service.updateFanMode(fanIndex: nil, mode: .constant(rpm: 3000))
    let custom = try #require(service.configuration.presets.first { !$0.isBuiltIn })
    #expect(service.currentSnapshot.activePresetID == custom.id)

    // 자동 전환 판정이 바뀌면 다시 규칙을 따른다.
    service.updateAutomation(AutomationConfig(isEnabled: true, acPowerPresetID: P.maxCoolingID))
    #expect(service.currentSnapshot.activePresetID == P.maxCoolingID)
}

@MainActor @Test func onlyOneCustomPresetExists() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigurationStore(url: dir.appending(path: "config.json"))
    let service = LiveFanControlService(store: store)
    typealias P = BuiltInPresets
    func customs() -> [FanPreset] { service.configuration.presets.filter { !$0.isBuiltIn } }

    #expect(service.copyIntoCustomPreset(P.autoID) == nil)
    let copied = try #require(service.copyIntoCustomPreset(P.silentID))
    #expect(copied.id == P.quickCustomID && copied.name == P.customName)
    #expect(copied.defaultMode == P.defaultPresets()[1].defaultMode)

    // 세부 이름과 아이콘은 사용자가 고른 대로 남고, 다른 프리셋을 복사하면 내용만 바뀐다.
    var renamed = copied
    renamed.customDetail = "작업용"
    renamed.symbolName = "hammer"
    service.savePreset(renamed)
    let overwritten = try #require(service.copyIntoCustomPreset(P.maxCoolingID))
    #expect(overwritten.name == P.customName)
    #expect(overwritten.customDetail == "작업용")
    #expect(store.load().presets.first { !$0.isBuiltIn } == overwritten)
    #expect(overwritten.symbolName == "hammer")
    #expect(overwritten.defaultMode == .constant(rpm: 7826))

    // 새 ID로 저장해도 기존 칸을 덮어쓴다.
    service.savePreset(FanPreset(name: "다른 이름", defaultMode: .constant(rpm: 4000)))
    #expect(customs().count == 1)
    #expect(customs().first?.id == P.quickCustomID)
    #expect(customs().first?.defaultMode == .constant(rpm: 4000))
    #expect(store.load() == service.configuration)

    // 예전 파일의 사용자 프리셋 여러 개는 하나로 합친다.
    let work = FanPreset(name: "작업", symbolName: "hammer", defaultMode: .constant(rpm: 3400))
    let other = FanPreset(name: "새 프리셋", defaultMode: .constant(rpm: 5000))
    var legacy = AppConfiguration.defaultConfiguration()
    legacy.presets += [work, other]
    legacy.selectedPresetID = other.id
    legacy.automation.batteryPresetID = work.id
    let cleaned = try store.decode(JSONEncoder().encode(legacy))
    let survivors = cleaned.presets.filter { !$0.isBuiltIn }
    #expect(survivors.count == 1)
    #expect(survivors.first?.id == other.id)
    #expect(survivors.first?.name == P.customName)
    #expect(cleaned.selectedPresetID == other.id)
    #expect(cleaned.automation.batteryPresetID == other.id)
}

@Test func previewAndEmergencyTargets() {
    var planner = FanControlPlanner()
    var config = AppConfiguration.defaultConfiguration()
    config.selectedPresetID = BuiltInPresets.balancedID
    var snapshot = SystemSnapshot(
        fans: (0...1).map {
            FanSnapshot(
                id: $0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2000, maxRPM: Double(7000 + $0))
        },
        sensors: ["virtual:cpu_max", "virtual:cpu_avg", "virtual:gpu_max"].map {
            SensorReading(id: $0, displayName: $0, category: .virtual, value: 52)
        },
        activePresetID: config.selectedPresetID)
    planner.compute(&snapshot, configuration: config, now: 0)
    #expect(!snapshot.isControlLive)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [2000, 2000])
    var calibrated = FanControlPlanner(model: "Mac17,9")
    calibrated.compute(&snapshot, configuration: config, now: 0)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [2000, 2160])
    snapshot.thermalPressure = .serious
    planner.compute(&snapshot, configuration: config, now: 1)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [7000, 7001])
    planner.compute(&snapshot, configuration: config, now: 2)
    #expect(snapshot.fans.allSatisfy { $0.isOverriddenByEmergency })
    snapshot.thermalPressure = .fair
    planner.compute(&snapshot, configuration: config, now: 3)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [6965, 6966])
    snapshot.sensors = []
    planner.compute(&snapshot, configuration: config, now: 4)
    #expect(snapshot.fans.allSatisfy { $0.appliedMode == .auto && $0.computedTargetRPM == nil })
}

@Test func suppressRedundantCommands() {
    var fan = FanSnapshot(
        id: 0, name: "fan", actualRPM: 4010, targetRPM: 4000, computedTargetRPM: 4075, minRPM: 2000,
        maxRPM: 7000, hardwareModeRaw: 1)
    #expect(!FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = 4076
    #expect(FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = 4000
    fan.hardwareModeRaw = 0
    #expect(FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = nil
    #expect(!FanControlPlanner.needsCommand(fan, last: nil))
}

@Test func commandBoundariesAreExact() {
    var fan = FanSnapshot(
        id: 0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2000, maxRPM: 7000, hardwareModeRaw: 1)
    func needsCommand(from last: Double, to target: Double) -> Bool {
        fan.targetRPM = last
        fan.computedTargetRPM = target
        return FanControlPlanner.needsCommand(fan, last: last)
    }
    #expect(needsCommand(from: 2002, to: 2000))
    #expect(needsCommand(from: 2002, to: 2001))
    #expect(needsCommand(from: 6998, to: 6999))
    #expect(needsCommand(from: 6998, to: 7000))
    #expect(!needsCommand(from: 4000, to: 3925))
    fan.isOverriddenByEmergency = true
    #expect(needsCommand(from: 4000, to: 3999))
    #expect(!needsCommand(from: 4000, to: 4000))
    fan.isOverriddenByEmergency = false
    fan.minRPM = 0
    #expect(needsCommand(from: 50, to: 0))
    #expect(needsCommand(from: 0, to: 50))
}

@Test func loadRefreshesBuiltInsAndPreservesUserSettings() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigurationStore(url: dir.appending(path: "config.json"))
    let custom = FanPreset(
        id: BuiltInPresets.quickCustomID, name: BuiltInPresets.customName, symbolName: "hammer",
        defaultMode: .constant(rpm: 3400))
    var expected = AppConfiguration.defaultConfiguration()
    expected.presets.append(custom)
    expected.selectedPresetID = custom.id
    expected.automation = AutomationConfig(
        isEnabled: true, acPowerPresetID: BuiltInPresets.balancedID, batteryPresetID: BuiltInPresets.autoID,
        appRules: [AppPresetRule(bundleIdentifier: "test", appName: "Test", presetID: custom.id)])
    expected.safety.watchdogTimeoutSeconds = 18
    expected.preferences.temperatureUnit = .fahrenheit

    var old = expected
    old.presets[2].defaultMode = .sensorCurve(FanCurve(
        sensorID: "virtual:cpu_max",
        points: [CurvePoint(temperatureC: 48, rpm: 2400), CurvePoint(temperatureC: 66, rpm: 3900)]))
    try store.save(old)
    #expect(store.load() == expected)
    #expect(try store.decode(Data(contentsOf: store.url)) == expected)

    old.presets.removeAll { $0.id == BuiltInPresets.autoID }
    try JSONEncoder().encode(old).write(to: store.url)
    #expect(store.load() == expected)
    #expect(try store.decode(Data(contentsOf: store.url)) == expected)
}

@Test func concurrentRepliesResumeOnlyOnce() async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        let gate = ReplyGate(continuation)
        DispatchQueue.concurrentPerform(iterations: 64) { _ in gate.finish(true, nil) }
        gate.finish(false, nil)
    }
}

@MainActor @Test func presetEditsPreserveOriginalAndCleanUpRules() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigurationStore(url: dir.appending(path: "config.json"))
    let service = LiveFanControlService(store: store)
    service.selectPreset(BuiltInPresets.balancedID)
    #expect(service.currentSnapshot.activePresetID == BuiltInPresets.balancedID)
    service.updateFanMode(fanIndex: 0, mode: .constant(rpm: 3333))
    let config = service.configuration
    let custom = try #require(config.presets.first { $0.id == config.selectedPresetID })
    #expect(!custom.isBuiltIn)
    #expect(custom.mode(forFan: 0) == .constant(rpm: 3333))
    #expect(custom.mode(forFan: 1) == BuiltInPresets.defaultPresets()[2].defaultMode)
    #expect(Array(config.presets.prefix(5)) == BuiltInPresets.defaultPresets())
    service.updateAutomation(
        AutomationConfig(
            batteryPresetID: custom.id,
            appRules: [AppPresetRule(bundleIdentifier: "test", appName: "test", presetID: custom.id)]))
    service.deletePreset(custom.id)
    #expect(store.load().selectedPresetID == BuiltInPresets.autoID)
    #expect(service.configuration.automation.appRules.isEmpty)
    #expect(service.configuration.automation.batteryPresetID == nil)
}

@Test func notFoundHelperStatusMapsToNotRegisteredWhenBundleHasHelper() {
    #expect(HelperXPCClient.mapStatus(.notFound, bundleHasHelperFiles: true) == .notRegistered)
    if case .unavailable = HelperXPCClient.mapStatus(.notFound, bundleHasHelperFiles: false) {
        // Expected unavailable when bundle lacks helper executable/plist
    } else {
        Issue.record("Expected .unavailable when bundle lacks helper files")
    }
    #expect(HelperXPCClient.mapStatus(.requiresApproval, bundleHasHelperFiles: false) == .requiresApproval)
    #expect(HelperXPCClient.mapStatus(.enabled, bundleHasHelperFiles: false) == .enabled)
}

@MainActor @Test func quickModeSwitchingDoesNotDuplicateCustomPreset() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigurationStore(url: dir.appending(path: "config.json"))
    let service = LiveFanControlService(store: store)

    let balancedCurve = BuiltInPresets.defaultPresets()[2].defaultMode
    service.selectPreset(BuiltInPresets.autoID)
    service.updateFanMode(fanIndex: nil, mode: balancedCurve)
    #expect(service.configuration.presets.filter { $0.name == "사용자 설정" }.count == 1)
    #expect(service.configuration.presets.first { $0.name == "사용자 설정" }?.symbolName == "slider.horizontal.3")

    // Returning to Auto via quick mode picker must select built-in Auto cleanly.
    service.updateFanMode(fanIndex: nil, mode: .auto)
    #expect(service.configuration.selectedPresetID == BuiltInPresets.autoID)

    // Switching from another built-in preset must reuse the single quick-custom slot.
    service.selectPreset(BuiltInPresets.balancedID)
    service.updateFanMode(fanIndex: nil, mode: .constant(rpm: 4200))
    service.selectPreset(BuiltInPresets.silentID)
    service.updateFanMode(fanIndex: nil, mode: .auto)
    #expect(service.configuration.selectedPresetID == BuiltInPresets.autoID)
    service.updateFanMode(fanIndex: nil, mode: balancedCurve)

    let quickPresets = service.configuration.presets.filter { $0.name == "사용자 설정" }
    #expect(quickPresets.count == 1)
    #expect(quickPresets[0].symbolName == "slider.horizontal.3")
    #expect(quickPresets[0].defaultMode == balancedCurve)

    // Verify legacy duplicate + auto-zombie cleanup on ConfigurationStore.load().
    let zombieID = UUID()
    let realCustomID = UUID()
    var dirty = AppConfiguration.defaultConfiguration()
    dirty.presets.append(FanPreset(
        id: zombieID, name: "사용자 설정", symbolName: "fan.badge.automatic",
        isBuiltIn: false, syncAllFans: true, defaultMode: .auto
    ))
    dirty.presets.append(FanPreset(
        id: realCustomID, name: "사용자 설정", symbolName: "fan.badge.automatic",
        isBuiltIn: false, syncAllFans: true, defaultMode: .constant(rpm: 4000)
    ))
    dirty.selectedPresetID = zombieID
    dirty.automation.acPowerPresetID = zombieID
    dirty.automation.appRules = [AppPresetRule(bundleIdentifier: "com.test", appName: "Test", presetID: realCustomID)]
    try store.save(dirty)

    let cleaned = store.load()
    let remainingQuick = cleaned.presets.filter { $0.name == "사용자 설정" }
    #expect(remainingQuick.count == 1)
    #expect(remainingQuick[0].id == realCustomID)
    #expect(remainingQuick[0].symbolName == "slider.horizontal.3")
    #expect(cleaned.selectedPresetID == BuiltInPresets.autoID)
    #expect(cleaned.automation.acPowerPresetID == BuiltInPresets.autoID)
    #expect(cleaned.automation.appRules.first?.presetID == realCustomID)
}

@Test func emergencyLogTracksActualSensorsAndRecovery() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    var log = EmergencyLog(directory: dir)
    var planner = FanControlPlanner()
    let config = AppConfiguration.defaultConfiguration()
    var aggregator = SensorAggregator()
    let fan = FanSnapshot(id: 0, name: "팬", actualRPM: 2500, targetRPM: 2500, minRPM: 2300, maxRPM: 7826)
    for (i, temp) in [94.0, 95, 98, 91, 90, 89].enumerated() {
        let sensors = aggregator.aggregate(smc: ["TC0P": temp, "TB0T": 32, "PSTR": 110], hid: [:])
        var sample = SystemSnapshot(timestamp: Date(timeIntervalSince1970: Double(i)), fans: [fan], sensors: sensors)
        sample.activePresetID = BuiltInPresets.maxCoolingID
        sample.thermalPressure = (1...3).contains(i) ? .serious : .fair
        planner.compute(&sample, configuration: config, now: Double(i))
        log.record(sample)
    }
    log.flush()
    let data = try Data(contentsOf: dir.appending(path: "emergency.jsonl"))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let rows = try data.split(separator: 10).map { try decoder.decode(EmergencyLog.Entry.self, from: $0) }
    #expect(rows.map(\.event) == ["start", "sample", "sample", "end"])
    #expect(rows.first?.sensorID == "smc:temp:TC0P")
    #expect(rows.first?.batteryC == 32)
    #expect(rows.first?.actualRPM[0] == 2500)
    #expect(rows.first?.targetRPM[0] == 7826)
    #expect(rows.last?.peakC == 98)
    #expect(rows.last?.elapsedSeconds == 3)
}

@Test func adaptiveProfilesRespondToSustainedGPUHeat() throws {
    let fan = FanSnapshot(id: 0, name: "fan", actualRPM: 0, targetRPM: 0, minRPM: 2317, maxRPM: 7826)
    let config = AppConfiguration.defaultConfiguration()
    var sustained = [Double]()
    for id in [BuiltInPresets.silentID, BuiltInPresets.balancedID, BuiltInPresets.performanceID] {
        var planner = FanControlPlanner()
        var snapshot = SystemSnapshot(fans: [fan], sensors: [
            SensorReading(id: "virtual:cpu_max", displayName: "cpu", category: .virtual, value: 50),
            SensorReading(id: "virtual:cpu_avg", displayName: "avg", category: .virtual, value: 45),
            SensorReading(id: "virtual:gpu_max", displayName: "gpu", category: .virtual, value: 45),
            SensorReading(id: "smc:power:PSTR", displayName: "W", category: .power, kind: .power, value: 10)
        ], activePresetID: id)
        func target(_ time: Int) throws -> Double {
            planner.compute(&snapshot, configuration: config, now: Double(time))
            return try #require(snapshot.fans[0].computedTargetRPM)
        }
        #expect(try target(0) == fan.minRPM)
        snapshot.sensors[2].value = 85
        snapshot.sensors[3].value = 60
        #expect(try target(1) < fan.minRPM + 75)
        for t in 2..<120 { _ = try target(t) }
        sustained.append(try target(120))
        snapshot.thermalPressure = .serious
        #expect(try target(121) == fan.maxRPM)
        snapshot.thermalPressure = .nominal
        snapshot.sensors[2].value = .nan
        planner.compute(&snapshot, configuration: config, now: 122)
        #expect(snapshot.fans[0].appliedMode == .auto)
        #expect(snapshot.fans[0].computedTargetRPM == nil)
    }
    #expect(sustained[0] > 3500)
    #expect(sustained[0] < sustained[1] && sustained[1] < sustained[2])
}
