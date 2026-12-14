import FanControlContracts

struct FanControlPlanner {
    private var adaptive = [Int: AdaptiveController]()
    private var curves = CurveEvaluator()
    private var temperatures: PeakTemperatures?

    private let model: String

    init(model: String = "") { self.model = model }

    mutating func compute(
        _ snapshot: inout SystemSnapshot, configuration: AppConfiguration, now: Double
    ) {
        let preset = configuration.presets.first { $0.id == snapshot.activePresetID }
        temperatures = PeakTemperatures(snapshot, previous: temperatures, now: now)
        let highPressure = snapshot.thermalPressure == .serious || snapshot.thermalPressure == .critical
        for i in snapshot.fans.indices {
            let fan = snapshot.fans[i]
            let mode = preset?.mode(forFan: fan.id) ?? .auto
            let forced = highPressure && mode != .auto
            let ratio = model == "Mac17,9" && fan.id == 1 ? 1.08 : 1
            var target: Double?
            switch mode {
            case .adaptive(let profile):
                curves.reset(fan.id)
                target = adaptive[fan.id, default: AdaptiveController()].target(
                    profile, fan: fan, snapshot: snapshot, now: now, forced: forced,
                    temperatures: temperatures, speedRatio: ratio)
            case .auto:
                adaptive[fan.id] = nil
                curves.reset(fan.id)
            case .constant(let rpm):
                adaptive[fan.id] = nil
                curves.reset(fan.id)
                target = rpm == 0 ? 0 : min(fan.maxRPM, max(fan.minRPM, Double(rpm)))
            case .sensorCurve(let curve):
                adaptive[fan.id] = nil
                if let sensor = snapshot.sensors.first(where: {
                    $0.id == curve.sensorID && $0.kind == .temperature && $0.value.isFinite
                }) {
                    target = curves.evaluate(curve, fan: fan, temperature: sensor.value, now: now)
                }
            }

            // 저온 정지와 높은 사용자 목표는 보존하고, 고온일 때만 하한을 올린다.
            if forced {
                target = fan.maxRPM
            } else if preset?.isBuiltIn == false, let requested = target {
                if let temperatures {
                    let fraction = temperatures.protection
                    if fraction > 0 {
                        let floor = (fan.minRPM + (fan.maxRPM - fan.minRPM) * fraction) * ratio
                        target = max(requested, min(floor, fan.maxRPM))
                    }
                } else {
                    target = nil
                }
            }
            snapshot.fans[i].isOverriddenByEmergency = forced
            snapshot.fans[i].appliedMode = mode
            if target == nil, mode != .auto {
                curves.reset(fan.id)
                snapshot.lastControlError = "온도 센서를 읽을 수 없어 자동 제어로 전환합니다."
                snapshot.fans[i].appliedMode = .auto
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
