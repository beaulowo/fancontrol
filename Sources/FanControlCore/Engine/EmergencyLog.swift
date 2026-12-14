import FanControlContracts
import Foundation

struct EmergencyLog {
    struct Entry: Codable, Sendable {
        let event: String
        let timestamp: Date
        let startedAt: Date
        let elapsedSeconds: Double
        let sensorID: String?
        let temperatureC: Double?
        let batteryC: Double?
        let peakC: Double?
        let thermalState: ThermalPressureLevel
        let controlLive: Bool
        let actualRPM: [Int: Double]
        let targetRPM: [Int: Double]
    }

    private let url: URL
    private let queue = DispatchQueue(label: "dev.hyd.fancontrol.emergency-log", qos: .utility)
    private var startedAt: Date?
    private var peak: Double?

    init(directory: URL) {
        url = directory.appending(path: "emergency.jsonl")
    }

    mutating func record(_ snapshot: SystemSnapshot, stopping: Bool = false) {
        let active = snapshot.fans.contains(where: \.isOverriddenByEmergency) && !stopping
        guard active || startedAt != nil else { return }
        let event: String
        if active {
            event = startedAt == nil ? "start" : "sample"
        } else {
            event = stopping ? "interrupted" : "end"
        }
        let start = startedAt ?? snapshot.timestamp
        let hottest = snapshot.sensors.lazy.filter { !$0.isComposite && $0.kind == .temperature }
            .max { $0.value < $1.value }
        if active, let value = hottest?.value { peak = max(peak ?? value, value) }
        let entry = Entry(
            event: event, timestamp: snapshot.timestamp, startedAt: start,
            elapsedSeconds: snapshot.timestamp.timeIntervalSince(start),
            sensorID: hottest?.id, temperatureC: hottest?.value,
            batteryC: snapshot.sensors.first { $0.id == "virtual:battery_max" }?.value, peakC: peak,
            thermalState: snapshot.thermalPressure, controlLive: snapshot.isControlLive,
            actualRPM: Dictionary(uniqueKeysWithValues: snapshot.fans.map { ($0.id, $0.actualRPM) }),
            targetRPM: Dictionary(uniqueKeysWithValues: snapshot.fans.map { ($0.id, $0.computedTargetRPM ?? $0.targetRPM) })
        )
        startedAt = active ? start : nil
        if !active { peak = nil }

        // 디스크 쓰기가 다음 팬 제어 명령을 지연시키지 않게 한다.
        queue.async { [url] in
            do {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                var line = try encoder.encode(entry)
                line.append(0x0A)
                let files = FileManager.default
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if files.fileExists(atPath: url.path) {
                    let file = try FileHandle(forWritingTo: url)
                    defer { try? file.close() }
                    if try file.seekToEnd() < 5 * 1024 * 1024 {
                        try file.write(contentsOf: line)
                        return
                    }
                    let previous = url.appendingPathExtension("1")
                    if files.fileExists(atPath: previous.path) { try files.removeItem(at: previous) }
                    try files.moveItem(at: url, to: previous)
                }
                try line.write(to: url, options: .atomic)
            } catch {
                NSLog("비상 냉각 기록 저장 실패: %@", error.localizedDescription)
            }
        }
    }

    func flush() { queue.sync {} }
}
