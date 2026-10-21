import CryptoKit
import Foundation

public enum Checksum {
    /// SHA-256 en hexadecimal, leyendo el archivo por bloques (los motores pesan cientos de MB).
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(_ url: URL, sha256 expected: String) throws {
        let actual = try sha256(of: url)
        guard actual.caseInsensitiveCompare(expected) == .orderedSame else {
            throw BarricaError.checksumMismatch(expected: expected.lowercased(), actual: actual)
        }
    }
}
