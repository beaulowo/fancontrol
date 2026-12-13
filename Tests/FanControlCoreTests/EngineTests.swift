import FanControlContracts
import Foundation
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
    #expect(rpm(61, 2) == 4675)
    #expect(rpm(90, 2.5) == 4925)
    #expect(rpm(90, 10) == 7000)
    #expect(rpm(40, 11) == 6500)
    #expect(rpm(39, 30) == 2000)
    fan.id = 1
    #expect(rpm(80, 30) == 7000)
    curve.allowZeroRPMBelowFirstPoint = true
    #expect(rpm(39, 31) == 0)
    #expect(rpm(40, 32) == 2000)
}

@Test func emergencyRecovery() {
    var controller = EmergencyController()
    var safety = SafetyConfig()
    func active(_ peak: Double?) -> Bool { controller.update(peak: peak, safety: safety) }
    #expect(!active(94))
    #expect(active(95))
    #expect(active(nil))
    #expect(active(91))
    #expect(!active(90))
    safety.emergencyOverrideEnabled = false
    #expect(!active(99))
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
        AutomationEngine.resolve(config, running: apps, lowPower: low, power: power).0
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
    var history = TelemetryHistoryBuffer()
    for i in 0...901 { history.append(TelemetrySample(systemPowerWatts: Double(i))) }
    #expect(history.samples.count == 900)
    #expect(history.samples.first?.systemPowerWatts == 2)
    #expect(history.samples.last?.systemPowerWatts == 901)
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
        sensors: [SensorReading(id: "virtual:cpu_max", displayName: "cpu", category: .virtual, value: 66)],
        activePresetID: config.selectedPresetID)
    planner.compute(&snapshot, configuration: config, peak: 66, now: 0)
    #expect(!snapshot.isControlLive)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [3900, 3900])
    planner.compute(&snapshot, configuration: config, peak: 95, now: 1)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [7000, 7001])
    planner.compute(&snapshot, configuration: config, peak: 91, now: 2)
    #expect(snapshot.fans.allSatisfy { $0.isOverriddenByEmergency })
    planner.compute(&snapshot, configuration: config, peak: 90, now: 3)
    #expect(snapshot.fans.map(\.computedTargetRPM) == [3900, 3900])
    snapshot.sensors = []
    planner.compute(&snapshot, configuration: config, peak: 75, now: 4)
    #expect(snapshot.fans.allSatisfy { $0.appliedMode == .auto && $0.computedTargetRPM == nil })
}

@Test func suppressRedundantCommands() {
    var fan = FanSnapshot(
        id: 0, name: "fan", actualRPM: 4010, targetRPM: 4000, computedTargetRPM: 4025, minRPM: 2000,
        maxRPM: 7000, hardwareModeRaw: 1)
    #expect(!FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = 4026
    #expect(FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = 4000
    fan.hardwareModeRaw = 0
    #expect(FanControlPlanner.needsCommand(fan, last: 4000))
    fan.computedTargetRPM = nil
    #expect(!FanControlPlanner.needsCommand(fan, last: nil))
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
