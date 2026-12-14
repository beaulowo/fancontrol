import FanControlContracts
import Foundation

/// 폴링 간격과 관계없이 화면의 가장 긴 기간(15분)만큼 기록을 보관한다.
struct TelemetryHistoryBuffer {
    static let retention: TimeInterval = 15 * 60
    /// 가장 짧은 폴링 간격(0.1초) 기준 상한. 시계가 뒤로 가도 기록이 끝없이 늘지 않게 한다.
    static let capacity = Int(retention / 0.1)

    private var storage = [TelemetrySample]()
    private var head = 0

    var samples: [TelemetrySample] { Array(storage[head...]) }

    mutating func append(_ sample: TelemetrySample) {
        storage.append(sample)
        let cutoff = sample.timestamp.addingTimeInterval(-Self.retention)
        while head < storage.count - 1,
            storage[head].timestamp < cutoff || storage.count - head > Self.capacity
        {
            head += 1
        }
        // 앞쪽의 지난 기록은 절반 이상 쌓였을 때 한 번에 지워 매 틱 배열을 옮기지 않는다.
        if head > storage.count / 2 {
            storage.removeFirst(head)
            head = 0
        }
    }
}
