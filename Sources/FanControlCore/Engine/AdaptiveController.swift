import FanControlContracts
import Foundation

/// 커브의 연결 센서와 무관하게 두 칩의 고온 구간을 같은 기준으로 계산한다.
struct PeakTemperatures {
    let cpu: Double
    let gpu: Double
    private let time: Double

    var protection: Double { min(1, max(0, (max(cpu, gpu) - 80) / 28)) }

    init?(_ snapshot: SystemSnapshot, previous: Self?, now: Double) {
        func temperature(_ id: String) -> Double? {
            snapshot.sensors.first { $0.id == id && $0.kind == .temperature && $0.value > 0 && $0.value < 130 }?.value
        }
        guard let cpu = temperature("virtual:cpu_max"), let gpu = temperature("virtual:gpu_max") else { return nil }
        time = now
        if let previous, (0...60).contains(now - previous.time) {
            let dt = now - previous.time
            self.cpu = previous.cpu + (cpu - previous.cpu) * -expm1(-dt / 5)
            self.gpu = previous.gpu + (gpu - previous.gpu) * -expm1(-dt / 8)
        } else {
            self.cpu = cpu
            self.gpu = gpu
        }
    }
}

/// 팬마다 이전 목표를 보관해 프리셋 전환과 비상 냉각 해제 후에도 감속을 제한한다.
struct AdaptiveController {
    private var lastTime: Double?
    private var cpuMean: Double?
    private var watts: Double?
    private var heat: Double?
    private var rpm: Double?

    mutating func target(
        _ profile: AdaptiveProfile, fan: FanSnapshot, snapshot: SystemSnapshot, now: Double, forced: Bool,
        temperatures: PeakTemperatures?,
        speedRatio: Double
    ) -> Double? {
        let dt = max(0, now - (lastTime ?? now))
        lastTime = now
        func reading(_ id: String) -> Double? {
            snapshot.sensors.first { $0.id == id && $0.value.isFinite }?.value
        }
        func smooth(_ old: Double?, _ value: Double, _ seconds: Double) -> Double {
            guard let old, dt <= 60 else { return value }
            return old + (value - old) * -expm1(-dt / seconds)
        }
        func unit(_ value: Double) -> Double { min(1, max(0, value)) }
        guard let temperatures, let mean = reading("virtual:cpu_avg"), mean > 0, mean < 130 else {
            self = AdaptiveController()
            if forced { rpm = fan.maxRPM; lastTime = now }
            return rpm
        }
        let peak = temperatures.cpu
        let graphicsPeak = temperatures.gpu
        let average = smooth(cpuMean, mean, 8)
        cpuMean = average
        watts = reading("smc:power:PSTR").flatMap { $0 >= 0 ? smooth(watts, $0, 8) : nil }

        let demand = max(unit((average - 52) / 40), unit((graphicsPeak - 55) / 38), unit((peak - 65) / 40))
        // PSTR은 시스템 전체 전력이다. 지원하지 않는 기기에서는 온도만 사용한다.
        let score = watts.map { 0.7 * demand + 0.3 * unit(($0 - 15) / 55) } ?? demand
        let tuning: (gain: Double, rise: Double, fall: Double, up: Double, down: Double)
        switch profile {
        case .silent: tuning = (2600, 65, 95, 85, 30)
        case .balanced: tuning = (3400, 45, 85, 125, 35)
        case .performance: tuning = (4650, 22, 65, 220, 45)
        }
        let sustained = smooth(heat, score, score >= (heat ?? 0) ? tuning.rise : tuning.fall)
        heat = sustained
        let boost = unit(((watts ?? 0) - 35) / 35) * unit((max(average, graphicsPeak) - 50) / 20)
        // 실측 기기의 최소·최대 회전수로 정규화하고 각 팬의 실제 범위 안에서만 동작한다.
        let range = fan.maxRPM - fan.minRPM
        let load = (tuning.gain * sustained + 350 * boost) / 5509
        let desired = min(fan.maxRPM, (fan.minRPM + range * max(load, temperatures.protection)) * speedRatio)
        let previous = dt > 60 ? nil : rpm
        let initial = max(desired, fan.actualRPM, fan.targetRPM)
        let next = previous.map { max($0 - tuning.down * dt * speedRatio, min(desired, $0 + tuning.up * dt * speedRatio)) } ?? initial
        rpm = forced ? fan.maxRPM : min(fan.maxRPM, max(fan.minRPM, next))
        return rpm
    }
}
