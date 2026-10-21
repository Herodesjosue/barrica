import Foundation

/// Arquitectura de un ejecutable de Windows, leída de su cabecera PE.
public enum PEMachine: Sendable, Equatable {
    case i386
    case x86_64
    case arm64
    case other(UInt16)

    public var is64Bit: Bool {
        switch self {
        case .x86_64, .arm64: true
        case .i386, .other: false
        }
    }
}

public enum PEFile {
    /// Lee el campo Machine de la cabecera COFF. Devuelve nil si no es un PE válido.
    public static func machine(of url: URL) -> PEMachine? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let dos = try? handle.read(upToCount: 64), dos.count == 64, dos[0] == 0x4D, dos[1] == 0x5A else {
            return nil
        }
        let peOffset = UInt64(dos.loadLittleEndian(UInt32.self, at: 0x3C))
        guard (try? handle.seek(toOffset: peOffset)) != nil,
              let header = try? handle.read(upToCount: 6), header.count == 6,
              header[0] == 0x50, header[1] == 0x45, header[2] == 0, header[3] == 0
        else { return nil }
        return machine(code: header.loadLittleEndian(UInt16.self, at: 4))
    }

    static func machine(code: UInt16) -> PEMachine {
        switch code {
        case 0x014C: .i386
        case 0x8664: .x86_64
        case 0xAA64: .arm64
        default: .other(code)
        }
    }
}

extension Data {
    func loadLittleEndian<T: FixedWidthInteger>(_: T.Type, at offset: Int) -> T {
        var value: T = 0
        for index in 0..<MemoryLayout<T>.size {
            value |= T(self[self.startIndex + offset + index]) << (8 * index)
        }
        return value
    }
}
