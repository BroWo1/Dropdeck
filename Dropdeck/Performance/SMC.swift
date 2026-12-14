import Foundation
import IOKit

/// Reads float sensors from the System Management Controller through the
/// `AppleSMC` service. No root or permission prompt is needed.
///
/// Undocumented: keys can change between Macs and macOS versions, so every
/// read can fail and callers keep a fallback. Unlike the battery's registry
/// entry, which republishes about once a minute, these refresh every second.
nonisolated final class SMC: @unchecked Sendable {
    /// Nil when the SMC can't be opened.
    static let shared = SMC()

    private let connection: io_connect_t

    private init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
        self.connection = connection
    }

    deinit {
        IOServiceClose(connection)
    }

    // The driver's SMCKeyData struct, as raw bytes. Swift doesn't promise C
    // padding for nested structs, so fields are placed at their C offsets.
    private enum Layout {
        static let size = 80
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let bytes = 48
    }

    private enum Command: UInt8 {
        case readKey = 5
        case getKeyInfo = 9
    }

    private static let floatType = fourCharCode("flt ")!

    /// The value of a 4-byte float key such as "PSTR", or nil if the key is
    /// missing, has another type, or the read fails.
    func readFloat(_ key: String) -> Float? {
        guard let code = Self.fourCharCode(key) else { return nil }

        var input = [UInt8](repeating: 0, count: Layout.size)
        input.store(code, at: Layout.key)
        input[Layout.command] = Command.getKeyInfo.rawValue
        guard let info = call(input),
              info.load(UInt32.self, at: Layout.dataType) == Self.floatType,
              info.load(UInt32.self, at: Layout.dataSize) == 4
        else { return nil }

        input = [UInt8](repeating: 0, count: Layout.size)
        input.store(code, at: Layout.key)
        input.store(UInt32(4), at: Layout.dataSize)
        input[Layout.command] = Command.readKey.rawValue
        guard let output = call(input) else { return nil }
        return output.load(Float.self, at: Layout.bytes)
    }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: Layout.size)
        var outputSize = Layout.size
        let status = input.withUnsafeBytes { inputBytes in
            output.withUnsafeMutableBytes { outputBytes in
                IOConnectCallStructMethod(connection, 2, inputBytes.baseAddress, Layout.size,
                                          outputBytes.baseAddress, &outputSize)
            }
        }
        guard status == KERN_SUCCESS, output[Layout.result] == 0 else { return nil }
        return output
    }

    static func fourCharCode(_ string: String) -> UInt32? {
        let bytes = Array(string.utf8)
        guard bytes.count == 4 else { return nil }
        return bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }
}

private extension Array where Element == UInt8 {
    nonisolated mutating func store<T>(_ value: T, at offset: Int) {
        Swift.withUnsafeBytes(of: value) { source in
            for (index, byte) in source.enumerated() { self[offset + index] = byte }
        }
    }

    nonisolated func load<T>(_: T.Type, at offset: Int) -> T {
        withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) }
    }
}
