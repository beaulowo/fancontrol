import FanControlContracts

struct FanControlPlanner {
    private var curves = CurveEvaluator()
    private var emergency = EmergencyController()

    mutating func compute(
        _ snapshot: inout SystemSnapshot, configuration: AppConfiguration, peak: Double?, now: Double
    ) {
        let preset = configuration.presets.first { $0.id == snapshot.activePresetID }
        let override = emergency.update(peak: peak, safety: configuration.safety)
        for i in snapshot.fans.indices {
            let fan = snapshot.fans[i]
            let mode = preset?.mode(forFan: fan.id) ?? .auto
            snapshot.fans[i].appliedMode = mode
            snapshot.fans[i].isOverriddenByEmergency = override
            var target: Double?
            if override {
                target = fan.maxRPM
                curves.reset(fan.id)
            } else {
                switch mode {
                case .auto: curves.reset(fan.id)
                case .constant(let rpm):
                    curves.reset(fan.id)
                    target = rpm == 0 ? 0 : min(fan.maxRPM, max(fan.minRPM, Double(rpm)))
                case .sensorCurve(let curve):
                    if let sensor = snapshot.sensors.first(where: {
                        $0.id == curve.sensorID && $0.kind == .temperature
                    }) {
                        target = curves.evaluate(curve, fan: fan, temperature: sensor.value, now: now)
                    } else {
                        curves.reset(fan.id)
                        snapshot.lastControlError = "온도 센서를 읽을 수 없어 자동 제어로 전환합니다."
                        snapshot.fans[i].appliedMode = .auto
                    }
                }
            }
            snapshot.fans[i].computedTargetRPM = target
        }
    }

    static func needsCommand(_ fan: FanSnapshot, last: Double?) -> Bool {
        guard let rpm = fan.computedTargetRPM else { return last != nil || fan.hardwareModeRaw != 0 }
        guard let last else { return true }
        let exact = fan.isOverriddenByEmergency || rpm == 0 || rpm <= fan.minRPM + 1
            || rpm >= fan.maxRPM - 1 || (last == 0) != (rpm == 0)
        let tolerance: Double = exact ? 0 : 75
        return abs(last - rpm) > tolerance || fan.hardwareModeRaw != 1 || abs(fan.targetRPM - last) > 1
    }
}
