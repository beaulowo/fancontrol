import FanControlContracts
import Foundation

struct CurveEvaluator {
    private struct State {
        let curve: FanCurve
        let smoothedTemperature: Double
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
        let dt = previous.map { max(0, now - $0.time) } ?? 0
        var smoothed = temperature
        if let previous {
            let alpha = dt > 0 ? min(1, max(0, 1 - exp(-dt / 5.0))) : 0
            smoothed = previous.smoothedTemperature + alpha * (temperature - previous.smoothedTemperature)
        }
        var effective = smoothed
        if let previous, smoothed < previous.temperature,
            previous.temperature - smoothed <= curve.hysteresisC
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
                let delta = Double(curve.maxRampRPMPerSecond) * dt
                rpm = min(previous.rpm + delta, max(previous.rpm - delta, rpm))
            }
            rpm = min(fan.maxRPM, max(fan.minRPM, rpm))
        }
        states[fan.id] = State(
            curve: curve, smoothedTemperature: smoothed, temperature: effective, rpm: rpm, time: now)
        return rpm
    }
}
