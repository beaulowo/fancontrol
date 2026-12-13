import FanControlContracts
import Foundation

public struct FanProtocolInfo: Sendable {
    public let count: Int
    let suffix: String?
    let unlock: Bool
    let mask: Bool
    public let version: Int?
    public let revision: Int?

    public var smcFanProtocolSummary: String {
        let modes =
            suffix.map { suffix in (0..<count).map { "F\($0)\(suffix)" }.joined(separator: "/") }
            ?? (mask ? "FS!" : "읽기 전용")
        return "\(count)팬 · \(modes)" + (version.map { " (FVer \($0))" } ?? "")
    }
}

public final class SMCClient: Sendable {
    private let backend: any SMCBackendProtocol
    private let lock = NSLock()

    public convenience init() throws { self.init(backend: try AppleSMC()) }
    init(backend: any SMCBackendProtocol) { self.backend = backend }

    public func probeFanProtocol() throws -> FanProtocolInfo {
        guard let count = Int(exactly: try backend.read("FNum")), (0...10).contains(count) else {
            throw SMCError.failed("FNum")
        }
        func exists(_ key: String) -> Bool { (try? backend.info(key)) != nil }
        return FanProtocolInfo(
            count: count, suffix: ["md", "Md"].first { exists("F0" + $0) },
            unlock: exists("Ftst"), mask: exists("FS! "),
            version: (try? backend.read("FVer")).flatMap(Int.init(exactly:)),
            revision: (try? backend.read("FRev")).flatMap(Int.init(exactly:)))
    }

    public func sensorKeys() throws -> [String] {
        try backend.keys().filter { key in
            if ["PSTR", "PDTR"].contains(key) { return true }
            guard
                ["TPD", "TRD", "Tg", "TB", "TH", "TC0", "TC1", "TG", "TS", "TN", "TW", "TA", "Tp"].contains(
                    where: key.hasPrefix), let type = try? backend.info(key).format
            else { return false }
            return type == "flt " || type == "sp78"
        }
    }

    public func readings(_ keys: [String]) -> [String: Double] {
        var values = [String: Double]()
        for key in keys { values[key] = try? backend.read(key) }
        return values
    }

    private func mode(_ index: Int, _ spec: FanProtocolInfo) throws -> UInt8 {
        if let suffix = spec.suffix, let value = UInt8(exactly: try backend.read("F\(index)" + suffix)) {
            return value
        }
        if spec.mask { return UInt8((try mask() >> index) & 1) }
        return 0
    }

    public func fans(_ spec: FanProtocolInfo) throws -> [FanSnapshot] {
        try (0..<spec.count).map { index in
            let prefix = "F\(index)"
            func read(_ suffix: String) throws -> Double { try backend.read(prefix + suffix) }
            let watts = try? read("PC") * read("PV")
            return FanSnapshot(
                id: index, name: spec.count == 2 ? (index == 0 ? "왼쪽 팬" : "오른쪽 팬") : "팬 \(index+1)",
                actualRPM: try read("Ac"), targetRPM: try read("Tg"), minRPM: try read("Mn"),
                maxRPM: try read("Mx"),
                dutyCyclePercent: try? read("Dc"), powerWatts: watts, hardwareModeRaw: try mode(index, spec)
            )
        }
    }

    private func mask() throws -> UInt16 {
        guard let mask = UInt16(exactly: try backend.read("FS! ")) else { throw SMCError.failed("FS!") }
        return mask
    }

    private func changeMode(_ index: Int, _ spec: FanProtocolInfo, manual: Bool) throws {
        guard (0..<spec.count).contains(index), spec.suffix != nil || spec.mask else {
            throw SMCError.failed("F\(index)")
        }
        if let suffix = spec.suffix { try backend.write("F\(index)" + suffix, manual ? 1 : 0) }
        if spec.mask {
            let bit: UInt16 = 1 << index
            let current = try mask()
            try backend.write("FS! ", Double(manual ? current | bit : current & ~bit))
        }
    }

    public func setFanManual(fanIndex i: Int, targetRPM: Double) throws {
        try lock.withLock {
            let spec = try probeFanProtocol()
            guard (0..<spec.count).contains(i), targetRPM.isFinite else { throw SMCError.failed("RPM") }
            guard spec.suffix != nil || spec.mask else { throw SMCError.failed("F\(i)") }
            let prefix = "F\(i)"
            _ = try backend.info(prefix + "Tg")
            let low = try backend.read(prefix + "Mn")
            let high = try backend.read(prefix + "Mx")
            guard low >= 0, high >= low, high > 0 else { throw SMCError.failed(prefix) }
            let target = targetRPM <= 0 ? 0 : min(high, max(low, targetRPM))
            do {
                for attempt in 0...3 {
                    if attempt > 0 { Thread.sleep(forTimeInterval: 0.05) }
                    if spec.unlock { try backend.write("Ftst", 1) }
                    try changeMode(i, spec, manual: true)
                    do {
                        try backend.write(prefix + "Tg", target)
                    } catch {
                        // A system takeover can reject the target write before readback.
                        if attempt < 3, (try? mode(i, spec)) == 0 { continue }
                        throw error
                    }
                    guard try mode(i, spec) == 1, abs(try backend.read(prefix + "Tg") - target) <= 1 else {
                        continue
                    }
                    if spec.mask, try mask() & (1 << i) == 0 { continue }
                    return
                }
                throw SMCError.failed(prefix + "Tg")
            } catch {
                try? restore([i], spec)
                throw error
            }
        }
    }

    private func restore(_ indices: [Int], _ spec: FanProtocolInfo) throws {
        guard indices.allSatisfy((0..<spec.count).contains) else { throw SMCError.failed("FNum") }
        var failure: Error?
        for index in indices {
            do {
                try changeMode(index, spec, manual: false)
                guard try mode(index, spec) == 0 else { throw SMCError.failed("F\(index)") }
                if spec.mask, try mask() & (1 << index) != 0 { throw SMCError.failed("FS!") }
            } catch { failure = error }
        }
        if spec.unlock, failure == nil, try (0..<spec.count).allSatisfy({ try mode($0, spec) == 0 }) {
            try backend.write("Ftst", 0)
        }
        if let failure { throw failure }
    }

    public func setFanAuto(fanIndex: Int) throws {
        try lock.withLock { try restore([fanIndex], probeFanProtocol()) }
    }

    public func restoreAllFansAuto() throws {
        try lock.withLock {
            let spec = try probeFanProtocol()
            try restore(Array(0..<spec.count), spec)
        }
    }
}
