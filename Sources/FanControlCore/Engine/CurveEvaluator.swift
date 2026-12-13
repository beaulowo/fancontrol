import FanControlContracts

struct CurveEvaluator {
    private struct State {
        let curve: FanCurve
        let temperature: Double
        let rpm: Double
        let time: Double
    }
    private var states = [Int: State]()
    mutating func reset(_ index: Int) { states[index] = nil }

    mutating func evaluate(_ curve: FanCurve, fan: FanSnapshot, temperature: Double, now: Double)
        -> Double?
    {
        let points = curve.points.sorted { $0.temperatureC < $1.temperatureC }
        guard let first = points.first, let last = points.last else { return nil }
        let previous = states[fan.id].flatMap { $0.curve == curve ? $0 : nil }
        var effective = temperature
        if let previous, temperature < previous.temperature,
            previous.temperature - temperature <= curve.hysteresisC
        {
            effective = previous.temperature
        }
        var rpm = Double(first.rpm)
        if effective < first.temperatureC && curve.allowZeroRPMBelowFirstPoint {
            rpm = 0
        } else {
            if effective >= last.temperatureC {
                rpm = Double(last.rpm)
            } else if effective > first.temperatureC,
                let upper = points.firstIndex(where: { $0.temperatureC >= effective })
            {
                let a = points[upper - 1]
                let b = points[upper]
                let fraction = (effective - a.temperatureC) / (b.temperatureC - a.temperatureC)
                rpm = Double(a.rpm) + fraction * (Double(b.rpm) - Double(a.rpm))
            }
            if let previous, curve.maxRampRPMPerSecond > 0 {
                let delta = Double(curve.maxRampRPMPerSecond) * max(0, now - previous.time)
                rpm = min(previous.rpm + delta, max(previous.rpm - delta, rpm))
            }
            rpm = min(fan.maxRPM, max(fan.minRPM, rpm))
        }
        states[fan.id] = State(curve: curve, temperature: effective, rpm: rpm, time: now)
        return rpm
    }
}
