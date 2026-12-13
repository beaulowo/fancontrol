import FanControlContracts

struct TelemetryHistoryBuffer {
    private var storage = [TelemetrySample]()
    private var start = 0
    var samples: [TelemetrySample] {
        start == 0 ? storage : Array(storage[start...] + storage[..<start])
    }
    mutating func append(_ sample: TelemetrySample) {
        if storage.count < 900 {
            storage.append(sample)
        } else {
            storage[start] = sample
            start = (start + 1) % storage.count
        }
    }
}
