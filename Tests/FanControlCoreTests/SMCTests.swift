import Foundation
import Testing

@testable import FanControlCore

@Test func smcLayout() {
    typealias Layout = MemoryLayout<SMCKeyData_t>
    #expect(Layout.size == 80)
    #expect(Layout.offset(of: \.key) == 0)
    #expect(Layout.offset(of: \.vers) == 4)
    #expect(Layout.offset(of: \.pLimitData) == 12)
    #expect(Layout.offset(of: \.keyInfo) == 28)
    #expect(Layout.offset(of: \.padding) == 38)
    #expect(Layout.offset(of: \.result) == 40)
    #expect(Layout.offset(of: \.status) == 41)
    #expect(Layout.offset(of: \.data8) == 42)
    #expect(Layout.offset(of: \.data32) == 44)
    #expect(Layout.offset(of: \.bytes) == 48)
}

@Test func smcEncoding() throws {
    let examples: [(String, Double, [UInt8])] = [
        ("flt ", 1, [0, 0, 128, 63]), ("fpe2", 2500, [39, 16]), ("sp78", -2.5, [253, 128]),
        ("ui8 ", 2, [2]), ("flag", 1, [1]), ("ui16", 257, [1, 1]), ("ui32", 65536, [0, 1, 0, 0]),
    ]
    for (format, value, bytes) in examples {
        let info = KeyInfo(size: UInt32(bytes.count), type: fourCC(format))
        #expect(try info.encode(value) == bytes)
        let decoded = try bytes.withUnsafeBytes { try info.decode($0) }
        #expect(decoded == value)
    }
}

// Each test owns its backend and calls the client synchronously.
private final class MockSMC: SMCBackendProtocol, @unchecked Sendable {
    var values: [String: Double] = [
        "FNum": 2, "FVer": 2, "FRev": 5, "F0md": 0, "F1md": 0, "F0Mn": 2317, "F0Mx": 7826, "F0Tg": 0,
        "F1Mn": 2317, "F1Mx": 7826, "F1Tg": 0,
    ]
    var writes = [String]()
    var contests = 0
    func read(_ key: String) throws -> Double {
        guard let value = values[key] else { throw SMCError.failed(key) }
        return value
    }
    func info(_ key: String) throws -> KeyInfo {
        _ = try read(key)
        return KeyInfo(size: 1, type: fourCC("ui8 "))
    }
    func keys() -> [String] { Array(values.keys) }
    func write(_ key: String, _ value: Double) throws {
        _ = try read(key)
        writes.append(key)
        values[key] = value
        if contests > 0 && key == "F0Tg" {
            contests -= 1
            values[values["F0md"] != nil ? "F0md" : "F0Md"] = 0
        }
    }
}

@Test func m5FanWrites() throws {
    let mock = MockSMC()
    let client = SMCClient(backend: mock)
    #expect(try client.probeFanProtocol().smcFanProtocolSummary == "2팬 · F0md/F1md (FVer 2)")
    mock.contests = 1
    try client.setFanManual(fanIndex: 0, targetRPM: 1)
    #expect(mock.writes == ["F0md", "F0Tg", "F0md", "F0Tg"])
    #expect(mock.values["F0Tg"] == 2317)
    try client.setFanManual(fanIndex: 1, targetRPM: 9000)
    #expect(mock.values["F1Tg"] == 7826)
    try client.setFanManual(fanIndex: 0, targetRPM: 0)
    #expect(mock.values["F0Tg"] == 0)
    try client.restoreAllFansAuto()
    #expect(mock.values["F0md"] == 0 && mock.values["F1md"] == 0)
    #expect(!mock.writes.contains("Ftst"))
}

@Test func legacyFanWrites() throws {
    let mock = MockSMC()
    mock.values["F0md"] = nil
    mock.values["F1md"] = nil
    for key in ["F0Md", "F1Md", "Ftst", "FS! "] { mock.values[key] = 0 }
    let client = SMCClient(backend: mock)
    mock.contests = 1
    try client.setFanManual(fanIndex: 0, targetRPM: 4000)
    #expect(mock.writes.prefix(4) == ["Ftst", "F0Md", "FS! ", "F0Tg"])
    #expect(mock.values["F0Md"] == 1)
    try client.setFanManual(fanIndex: 1, targetRPM: 4000)
    #expect(mock.values["FS! "] == 3)
    try client.setFanAuto(fanIndex: 0)
    #expect(mock.values["FS! "] == 2)
    #expect(mock.values["Ftst"] == 1)
    try client.restoreAllFansAuto()
    #expect(mock.values["FS! "] == 0)
    #expect(mock.values["Ftst"] == 0)
    #expect(mock.values["F1Md"] == 0)
}

@Test func maskOnlyAndFailedReadback() throws {
    let mock = MockSMC()
    let client = SMCClient(backend: mock)
    mock.contests = 4
    #expect(throws: SMCError.self) { try client.setFanManual(fanIndex: 0, targetRPM: 4000) }
    #expect(mock.writes.filter { $0 == "F0Tg" }.count == 4)
    #expect(mock.writes.last == "F0md")
    mock.values["F0md"] = nil
    mock.values["FS! "] = 2
    try client.setFanManual(fanIndex: 0, targetRPM: 4000)
    #expect(mock.values["FS! "] == 3)
    try client.setFanAuto(fanIndex: 0)
    #expect(mock.values["FS! "] == 2)
}

@Test func rejectInvalidCommandsBeforeUnlock() throws {
    let mock = MockSMC()
    mock.values["Ftst"] = 0
    let client = SMCClient(backend: mock)
    #expect(throws: SMCError.self) { try client.setFanManual(fanIndex: 0, targetRPM: .nan) }
    #expect(throws: SMCError.self) { try client.setFanAuto(fanIndex: -1) }
    #expect(throws: SMCError.self) { try client.setFanManual(fanIndex: 2, targetRPM: 3000) }
    mock.values["F0Tg"] = nil
    #expect(throws: SMCError.self) { try client.setFanManual(fanIndex: 0, targetRPM: 3000) }
    #expect(mock.writes.isEmpty)
}

@Test func appleSiliconUnlockWithLowercaseMode() throws {
    let mock = MockSMC()
    mock.values["Ftst"] = 0
    let client = SMCClient(backend: mock)
    try client.setFanManual(fanIndex: 0, targetRPM: 3100)
    try client.setFanAuto(fanIndex: 0)
    #expect(mock.writes == ["Ftst", "F0md", "F0Tg", "F0md", "Ftst"])
    #expect(mock.values["Ftst"] == 0)
}
