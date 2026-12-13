import Foundation
import IOKit
import Synchronization

final class AppleSMC: SMCBackendProtocol {
    private let connection: io_connect_t
    private let cache = Mutex<[String: KeyInfo]>([:])

    init() throws {
        precondition(MemoryLayout<SMCKeyData_t>.size == 80)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCError.failed("AppleSMC") }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else {
            throw SMCError.failed("IOServiceOpen")
        }
        connection = port
    }

    deinit { IOServiceClose(connection) }

    private func call(
        _ command: UInt8, _ key: String, metadata: KeyInfo = KeyInfo(), index: UInt32 = 0,
        payload: [UInt8] = []
    ) throws -> SMCKeyData_t {
        var input = SMCKeyData_t(key: fourCC(key), keyInfo: metadata, data8: command, data32: index)
        withUnsafeMutableBytes(of: &input.bytes) { $0.copyBytes(from: payload) }
        var output = SMCKeyData_t()
        var size = MemoryLayout<SMCKeyData_t>.size
        let result = IOConnectCallStructMethod(connection, 2, &input, 80, &output, &size)
        guard result == KERN_SUCCESS, size == 80, output.result == 0 else {
            throw SMCError.failed("\(key), \(result)/\(output.result)")
        }
        return output
    }

    func info(_ key: String) throws -> KeyInfo {
        if let cached = cache.withLock({ $0[key] }) { return cached }
        let info = try call(9, key).keyInfo
        guard (1...32).contains(info.size) else { throw SMCError.failed(key) }
        cache.withLock { $0[key] = info }
        return info
    }

    func keys() throws -> [String] {
        guard let count = UInt32(exactly: try read("#KEY")), count < 65536 else {
            throw SMCError.failed("#KEY")
        }
        return (0..<count).compactMap { index in
            guard let code = try? call(8, "", index: index).key else { return nil }
            return withUnsafeBytes(of: code.bigEndian) { String(bytes: $0, encoding: .ascii) }
        }
    }

    func read(_ key: String) throws -> Double {
        let metadata = try info(key)
        let result = try call(5, key, metadata: metadata)
        return try withUnsafeBytes(of: result.bytes) { try metadata.decode($0) }
    }

    func write(_ key: String, _ value: Double) throws {
        let metadata = try info(key)
        _ = try call(6, key, metadata: metadata, payload: metadata.encode(value))
    }
}
