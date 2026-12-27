import Foundation
import IOKit

public final class SMC {
    private var connection: io_connect_t = 0
    private var info: [String: (size: UInt32, type: String)] = [:]

    private enum Command: UInt8 {
        case read = 5
        case keyAtIndex = 8
        case keyInfo = 9
    }

    public init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(connection) }

    public func value(_ key: String) -> Double? {
        guard let info = keyInfo(key),
              let reply = call(key: Self.encode(key), .read, size: info.size) else { return nil }
        return Self.decode(Array(reply[48..<(48 + min(32, Int(info.size)))]), type: info.type)
    }

    public func keys(withPrefixes prefixes: [String]) -> [String] {
        guard let count = value("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            guard let reply = call(key: 0, .keyAtIndex, index: index) else { return nil }
            let key = Self.string(Self.word(reply, at: 0))
            return prefixes.contains(where: key.hasPrefix) ? key : nil
        }
    }

    static func decode(_ bytes: [UInt8], type: String) -> Double? {
        switch type {
        case "flt " where bytes.count >= 4:
            return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        case "ui8 ", "ui16", "ui32":
            return Double(bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        default:
            return nil
        }
    }

    static func encode(_ key: String) -> UInt32 {
        key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func string(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> UInt32($0)) }, as: UTF8.self)
    }

    private func keyInfo(_ key: String) -> (size: UInt32, type: String)? {
        if let cached = info[key] { return cached }
        guard let reply = call(key: Self.encode(key), .keyInfo) else { return nil }
        let found = (size: Self.word(reply, at: 28), type: Self.string(Self.word(reply, at: 32)))
        info[key] = found
        return found
    }

    private func call(key: UInt32, _ command: Command, size: UInt32 = 0, index: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80)
        var output = input
        var outputSize = output.count
        input.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: 0, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: 28, as: UInt32.self)
            $0[42] = command.rawValue
            $0.storeBytes(of: index, toByteOffset: 44, as: UInt32.self)
        }
        let status = IOConnectCallStructMethod(connection, 2, input, input.count, &output, &outputSize)
        return status == kIOReturnSuccess && output[40] == 0 ? output : nil
    }

    private static func word(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}
