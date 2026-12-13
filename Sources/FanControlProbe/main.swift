import FanControlContracts
import FanControlCore
import Foundation

typealias Context = SystemContextMonitor
print(Context.model, Context.chip)
print(
    Context.power.localizedTitle, "저전력 모드", Context.lowPower, "열 상태", Context.thermal.localizedTitle)
print(
    "충돌 앱", Context.conflicts.map { "\($0.displayName) (\($0.pid))" }.joined(separator: ", ").nonEmpty
)
let smc = try SMCClient()
let spec = try smc.probeFanProtocol()
print(spec.smcFanProtocolSummary, "FRev", spec.revision.map(String.init) ?? "-")
for fan in try smc.fans(spec) {
    let key = "F\(fan.id)St"
    let status = smc.readings([key])[key].map { String(format: "%.0f", $0) } ?? "-"
    print(
        fan.name,
        "\(fan.actualRPM) RPM (\(fan.minRPM)~\(fan.maxRPM)), 목표 \(fan.targetRPM), 모드 \(fan.hardwareModeRaw), 상태 \(status), 듀티",
        fan.dutyCyclePercent.map { String(format: "%.1f%%", $0) } ?? "-",
        fan.powerWatts.map { String(format: "%.2f W", $0) } ?? "-")
}
var aggregator = SensorAggregator()
let sensors = aggregator.aggregate(
    smc: smc.readings(try smc.sensorKeys()), hid: IOHIDTemperatureReader()?.readings() ?? [:])
for group in SensorCategory.allCases {
    let readings = sensors.filter { $0.category == group }
    guard !readings.isEmpty else { continue }
    print("[\(group.localizedTitle)]", readings.count)
    if group != .virtual && group != .power, let peak = readings.max(by: { $0.value < $1.value }) {
        print("  최고", peak.displayName, String(format: "%.1f °C", peak.value))
        continue
    }
    for reading in readings {
        print(
            " ", reading.displayName, String(format: "%.1f", reading.value),
            reading.kind == .power ? "W" : "°C")
    }
}

extension String {
    var nonEmpty: String { isEmpty ? "없음" : self }
}
