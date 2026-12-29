import Darwin
import Foundation

/// Un proceso real de Wine activo en macOS, asociado a su `WINEPREFIX` y botella.
public struct LiveWineProcess: Sendable, Hashable, Identifiable {
    public var id: Int32 { pid }
    public let pid: Int32
    /// Línea de comando / ruta del ejecutable (p. ej. `C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe`).
    public let command: String
    /// Nombre corto del ejecutable (p. ej. `re3.exe`, `steam.exe`, `wineserver`).
    public let executableName: String
    /// Ruta del `WINEPREFIX` leído del entorno real del proceso.
    public let prefixPath: String
    /// Botella de Barrica a la que pertenece este proceso, si coincide con alguna conocida.
    public let bottleID: UUID?
    /// `true` para procesos internos de Wine (`wineserver`, `services.exe`, `winedevice.exe`, etc.).
    public let isSystemService: Bool

    public init(
        pid: Int32,
        command: String,
        executableName: String,
        prefixPath: String,
        bottleID: UUID?,
        isSystemService: Bool
    ) {
        self.pid = pid
        self.command = command
        self.executableName = executableName
        self.prefixPath = prefixPath
        self.bottleID = bottleID
        self.isSystemService = isSystemService
    }
}

/// Consulta directamente al kernel de macOS (`proc_listallpids` + `KERN_PROCARGS2`)
/// para detectar procesos de Wine vivos —incluso hijos desacoplados o sesiones anteriores—
/// y asociarlos con exactitud a cada botella y juego de Barrica.
public enum WineProcessMonitor {
    private static let systemExecutables: Set<String> = [
        "wineserver", "services.exe", "winedevice.exe", "plugplay.exe",
        "rpcss.exe", "svchost.exe", "explorer.exe", "conhost.exe",
        "tabtip.exe", "start.exe", "wineboot.exe", "rundll32.exe",
        "winepreloader", "wine64-preloader", "wine-preloader",
        "winedbg.exe", "mscorsvw.exe"
    ]

    /// Devuelve todos los procesos de Wine activos que pertenecen a alguna botella conocida
    /// (o cualquier proceso con `WINEPREFIX` dentro de `paths.bottles`).
    public static func activeProcesses(for bottles: [Bottle], paths: BarricaPaths) -> [LiveWineProcess] {
        let bottlesRoot = URL(fileURLWithPath: paths.bottles.path).standardizedFileURL.path
        let prefixToBottle: [String: UUID] = Dictionary(
            uniqueKeysWithValues: bottles.map { bottle in
                let prefix = paths.bottles
                    .appending(path: bottle.id.uuidString, directoryHint: .isDirectory)
                    .appending(path: "prefix", directoryHint: .isDirectory)
                    .standardizedFileURL.path
                return (prefix, bottle.id)
            }
        )

        var results: [LiveWineProcess] = []
        for pid in listAllPIDs() where pid > 0 {
            guard let raw = readProcArgs2(pid: pid),
                  let parsed = parseProcArgs2(raw),
                  let rawPrefix = parsed.env["WINEPREFIX"], !rawPrefix.isEmpty
            else { continue }

            let normalizedPrefix = URL(fileURLWithPath: rawPrefix).standardizedFileURL.path
            let bottleID = prefixToBottle[normalizedPrefix]
            guard bottleID != nil || normalizedPrefix.hasPrefix(bottlesRoot + "/") else { continue }

            let (command, exeName) = extractExecutable(from: parsed.argv)
            guard !exeName.isEmpty else { continue }

            results.append(LiveWineProcess(
                pid: pid,
                command: command,
                executableName: exeName,
                prefixPath: normalizedPrefix,
                bottleID: bottleID,
                isSystemService: isSystemService(name: exeName)
            ))
        }

        return results.sorted { lhs, rhs in
            if lhs.isSystemService != rhs.isSystemService { return !lhs.isSystemService }
            if lhs.executableName != rhs.executableName {
                return lhs.executableName.localizedCaseInsensitiveCompare(rhs.executableName) == .orderedAscending
            }
            return lhs.pid < rhs.pid
        }
    }

    /// Determina si un proceso vivo corresponde a un juego concreto de la Biblioteca.
    public static func matches(game: Game, executableURL: URL?, process: LiveWineProcess) -> Bool {
        guard process.bottleID == game.bottleID, !process.isSystemService else { return false }

        let targetName: String
        if let executableURL {
            targetName = executableURL.lastPathComponent.lowercased()
        } else {
            let normalized = game.executable.replacingOccurrences(of: "\\", with: "/")
            targetName = URL(fileURLWithPath: normalized).lastPathComponent.lowercased()
        }
        guard !targetName.isEmpty else { return false }
        return process.executableName.lowercased() == targetName
    }

    /// Envía `SIGTERM` (o `SIGKILL` si `force == true`) a un proceso concreto.
    @discardableResult
    public static func terminate(pid: Int32, force: Bool = false) -> Bool {
        guard pid > 1 else { return false }
        return Darwin.kill(pid, force ? SIGKILL : SIGTERM) == 0
    }

    static func isSystemService(name: String) -> Bool {
        systemExecutables.contains(name.lowercased())
    }

    /// Extrae la ruta de comando y el nombre del `.exe` (o `wineserver`) desde `argv`.
    static func extractExecutable(from argv: [String]) -> (command: String, executableName: String) {
        guard !argv.isEmpty else { return ("", "") }
        let first = argv[0].trimmingCharacters(in: .whitespaces)
        let firstBase = lastPathComponent(of: first)

        // Si argv[0] ya es un `.exe` (como hace Wine en macOS: `C:\...\re3.exe`) o `wineserver`
        if firstBase.lowercased().hasSuffix(".exe") || firstBase.lowercased() == "wineserver" {
            return (first, firstBase)
        }
        // Si argv[0] es el loader `wine` / `wine64` / `wine-preloader`, buscar el primer argumento `.exe`
        for arg in argv.dropFirst() {
            let trimmed = arg.trimmingCharacters(in: .whitespaces)
            let base = lastPathComponent(of: trimmed)
            if base.lowercased().hasSuffix(".exe") {
                return (trimmed, base)
            }
        }
        return (first, firstBase)
    }

    private static func lastPathComponent(of path: String) -> String {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        return normalized.split(separator: "/").last.map(String.init) ?? normalized
    }

    /// Parsea el buffer binario devuelto por `sysctl([CTL_KERN, KERN_PROCARGS2, pid])`.
    /// Formato: `int32 argc` + `exec_path\0` + relleno `\0` + `argv[0]\0...argv[argc-1]\0` + `env[0]\0...`
    static func parseProcArgs2(_ buffer: [UInt8]) -> (argv: [String], env: [String: String])? {
        guard buffer.count >= 4 else { return nil }
        let argc = Int(
            Int32(buffer[0])
                | (Int32(buffer[1]) << 8)
                | (Int32(buffer[2]) << 16)
                | (Int32(buffer[3]) << 24)
        )
        guard argc >= 0, argc < 4096 else { return nil }

        var index = 4
        // Saltar exec_path (hasta el primer NUL)
        while index < buffer.count && buffer[index] != 0 { index += 1 }
        // Saltar NULs de alineación
        while index < buffer.count && buffer[index] == 0 { index += 1 }

        func readCString() -> String? {
            guard index < buffer.count else { return nil }
            let start = index
            while index < buffer.count && buffer[index] != 0 { index += 1 }
            let str = String(decoding: buffer[start..<index], as: UTF8.self)
            if index < buffer.count { index += 1 } // consumir el NUL
            return str
        }

        var argv: [String] = []
        argv.reserveCapacity(argc)
        for _ in 0..<argc {
            guard let arg = readCString() else { break }
            argv.append(arg)
        }

        var env: [String: String] = [:]
        while index < buffer.count {
            if buffer[index] == 0 {
                index += 1
                continue
            }
            guard let entry = readCString(), !entry.isEmpty else { break }
            if let eq = entry.firstIndex(of: "=") {
                let key = String(entry[..<eq])
                let val = String(entry[entry.index(after: eq)...])
                env[key] = val
            }
        }

        return (argv, env)
    }

    private static func listAllPIDs() -> [Int32] {
        let countBytes = proc_listallpids(nil, 0)
        guard countBytes > 0 else { return [] }
        let capacity = Int(countBytes) * 2
        var pids = [Int32](repeating: 0, count: capacity)
        let actualCount = pids.withUnsafeMutableBytes { raw -> Int32 in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard actualCount > 0 else { return [] }
        return Array(pids.prefix(Int(actualCount)))
    }

    private static func readProcArgs2(pid: Int32) -> [UInt8]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        if size < buffer.count { buffer.removeSubrange(size..<buffer.count) }
        return buffer
    }
}
