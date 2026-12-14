import FanControlContracts
import Foundation

public struct SensorAggregator {
    private var ranges = [String: ClosedRange<Double>]()
    public init() {}

    /// 위치를 짐작할 수 있는 키에만 이름을 붙인다. Apple Silicon 키는 공개 자료가 없어 '추정'으로 표시한다.
    /// TS0P는 인텔 맥의 팜레스트 키(Ts0P)와 이름이 같고 값이 피부 표면 온도 범위라 팜레스트로 본다.
    private static let knownNames = ["TS0P": "팜레스트 (추정)"]

    private func category(_ name: String) -> SensorCategory {
        let lower = name.lowercased()
        if name.hasPrefix("TB") || lower.contains("battery") { return .battery }
        if name.hasPrefix("TH") || lower.contains("nand") || lower.contains("ssd") { return .ssd }
        if ["TRD", "Tg", "TG"].contains(where: name.hasPrefix) || lower.contains("gpu") { return .gpu }
        if ["TPD", "TC", "Tp"].contains(where: name.hasPrefix)
            || ["cpu", "tdie", "pacc", "eacc"].contains(where: lower.contains)
        {
            return .cpu
        }
        return .system
    }

    public mutating func aggregate(smc: [String: Double], hid: [String: Double]) -> [SensorReading] {
        var sensors = [SensorReading]()
        for (source, values) in [("smc:temp", smc), ("iohid", hid)] {
            for (key, value) in values where value.isFinite {
                if source == "smc:temp", ["PSTR", "PDTR"].contains(key) {
                    sensors.append(
                        SensorReading(
                            id: "smc:power:" + key, displayName: key == "PSTR" ? "시스템 총 소비전력" : "DC 입력 전력",
                            rawKey: key, category: .power, kind: .power, value: value))
                } else if value > 0 && value < 130 {
                    sensors.append(
                        SensorReading(
                            id: source + ":" + key, displayName: Self.knownNames[key] ?? key, rawKey: key,
                            category: category(key), value: value))
                }
            }
        }
        sensors.sort { $0.id < $1.id }
        let temperatures = sensors.filter { $0.kind == .temperature }
        var composites = [SensorReading]()
        func add(_ id: String, _ name: String, _ category: SensorCategory? = nil, average: Bool = false) {
            let values = temperatures.filter { category == nil || $0.category == category }.map(\.value)
            guard let peak = values.max() else { return }
            composites.append(
                SensorReading(
                    id: "virtual:" + id, displayName: name, category: .virtual,
                    value: average ? values.reduce(0, +) / Double(values.count) : peak, isComposite: true))
        }
        add("cpu_max", "CPU 최대 온도", .cpu)
        add("cpu_avg", "CPU 평균 온도", .cpu, average: true)
        add("gpu_max", "GPU 최대 온도", .gpu)
        add("ssd_max", "SSD 온도", .ssd)
        add("battery_max", "배터리 온도", .battery)
        add("peak_temp", "전체 최고 온도")
        return (composites + sensors).map { sensor in
            var reading = sensor
            if let range = ranges[reading.id] {
                reading.minSessionValue = min(range.lowerBound, reading.value)
                reading.maxSessionValue = max(range.upperBound, reading.value)
            }
            ranges[reading.id] = reading.minSessionValue...reading.maxSessionValue
            return reading
        }
    }
}
