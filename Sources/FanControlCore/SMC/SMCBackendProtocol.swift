import Foundation

struct KeyInfo: Sendable {
    var size: UInt32 = 0
    var type: UInt32 = 0
    var attributes: UInt8 = 0
}

struct SMCKeyData_t {
    var key: UInt32 = 0
    var vers: (UInt32, UInt16) = (0, 0)
    var pLimitData: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
    var keyInfo = KeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (
        0, 0, 0, 0, 0, 0, 0, 0
    )
}

protocol SMCBackendProtocol: Sendable {
    func info(_ key: String) throws -> KeyInfo
    func read(_ key: String) throws -> Double
    func write(_ key: String, _ value: Double) throws
    func keys() throws -> [String]
}

enum SMCError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .failed(let key): "SMC 요청 실패 (\(key))"
        }
    }
}

func fourCC(_ key: String) -> UInt32 {
    key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
}

extension KeyInfo {
    var format: String {
        withUnsafeBytes(of: type.bigEndian) { String(decoding: $0, as: UTF8.self) }
    }

    func decode(_ bytes: UnsafeRawBufferPointer) throws -> Double {
        let raw = bytes.prefix(Int(size)).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let value: Double
        switch (format, size) {
        case ("flt ", 4): value = Double(Float(bitPattern: raw.byteSwapped))
        case ("sp78", 2): value = Double(Int16(truncatingIfNeeded: raw)) / 256
        case ("fpe2", 2): value = Double(raw) / 4
        case ("ui8 ", 1), ("flag", 1), ("ui16", 2), ("ui32", 4): value = Double(raw)
        default: throw SMCError.failed(format)
        }
        guard value.isFinite else { throw SMCError.failed(format) }
        return value
    }

    func encode(_ value: Double) throws -> [UInt8] {
        let raw: UInt32
        switch (format, size) {
        case ("flt ", 4) where Float(value).isFinite: raw = Float(value).bitPattern.byteSwapped
        case ("fpe2", 2) where (0...16383.75).contains(value): raw = UInt32((value * 4).rounded())
        case ("sp78", 2) where (-128...127.99609375).contains(value):
            raw = UInt32(UInt16(bitPattern: Int16((value * 256).rounded())))
        case ("ui8 ", 1), ("flag", 1), ("ui16", 2), ("ui32", 4):
            guard let n = UInt32(exactly: value), n <= UInt32.max >> (8 * (4 - size)) else {
                throw SMCError.failed(format)
            }
            raw = n
        default: throw SMCError.failed(format)
        }
        return withUnsafeBytes(of: raw.bigEndian) { Array($0.suffix(Int(size))) }
    }
}
