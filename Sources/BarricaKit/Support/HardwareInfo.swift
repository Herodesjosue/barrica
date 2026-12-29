import Darwin
import Foundation
import Metal

/// Información del hardware Apple Silicon para ajustar recomendaciones de rendimiento y memoria.
public struct AppleSiliconInfo: Sendable, Equatable {
    public let chipName: String
    public let memoryBytes: UInt64
    public let performanceCores: Int
    public let efficiencyCores: Int
    public let supportsHardwareRayTracing: Bool

    public var memoryGB: Int {
        Int((Double(memoryBytes) / 1_073_741_824.0).rounded())
    }

    /// Presupuesto orientativo de memoria segura antes de que macOS entre en presión/swap (~70% de la UMA).
    public var recommendedGameBudgetGB: Int {
        max(4, Int((Double(memoryGB) * 0.70).rounded()))
    }

    public var isLowMemoryProfile: Bool {
        memoryGB <= 16
    }

    public static func current() -> AppleSiliconInfo {
        let chip = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let mem = sysctlUInt64("hw.memsize") ?? 0
        let pCores = Int(sysctlInt32("hw.perflevel0.physicalcpu") ?? 0)
        let eCores = Int(sysctlInt32("hw.perflevel1.physicalcpu") ?? 0)
        let rt = MTLCreateSystemDefaultDevice()?.supportsRaytracing ?? false
        return AppleSiliconInfo(
            chipName: chip,
            memoryBytes: mem,
            performanceCores: pCores,
            efficiencyCores: eCores,
            supportsHardwareRayTracing: rt
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private static func sysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}
