import Foundation

/// Ejecuta Wine dentro de una botella con un motor concreto.
public struct WineRunner: Sendable {
    public let paths: BarricaPaths
    public let engine: Engine
    public let bottle: Bottle
    public let prefix: URL

    public init(paths: BarricaPaths, engine: Engine, bottle: Bottle, prefix: URL) {
        self.paths = paths
        self.engine = engine
        self.bottle = bottle
        self.prefix = prefix
    }

    /// Variables del entorno de macOS seguras para pasar a Wine (lista blanca).
    /// Evita filtrar tokens, llaves API o secretos de desarrollo del usuario a programas `.exe`.
    private static let allowedHostKeys: Set<String> = [
        "HOME", "USER", "LOGNAME", "PATH", "LANG", "TMPDIR", "SHELL",
        "TERM", "DISPLAY", "COLORTERM", "__CFBundleIdentifier", "__CF_USER_TEXT_ENCODING"
    ]

    private static func filteredHostEnvironment(_ source: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in source {
            if allowedHostKeys.contains(key) || key.hasPrefix("LC_") || key.hasPrefix("XPC_") {
                result[key] = value
            }
        }
        return result
    }

    /// Entorno mínimo del usuario + prefijo + rutas del motor + `extra` (que gana en caso de choque).
    public func environment(_ extra: [String: String] = [:]) -> [String: String] {
        environment(extra, hostEnvironment: ProcessInfo.processInfo.environment)
    }

    func environment(_ extra: [String: String], hostEnvironment: [String: String]) -> [String: String] {
        var environment = Self.filteredHostEnvironment(hostEnvironment)
        environment["WINEPREFIX"] = prefix.path
        environment["WINEDEBUG"] = "-all"
        // Todos los procesos de una botella deben usar el mismo modo de sincronización que su
        // wineserver: el ntdll de CrossOver cierra con exit(1) al que no coincide. Por eso va en el
        // entorno base (wineboot, reg, winecfg…) y no solo en los lanzamientos.
        switch bottle.launch.sync {
        case .msync:
            environment["WINEMSYNC"] = "1"
            environment["WINEESYNC"] = "1"
        case .esync:
            environment["WINEESYNC"] = "1"
        case .none:
            break
        }
        // Respaldo por si alguna librería del motor no encuentra sus dependencias por rpath.
        environment["DYLD_FALLBACK_LIBRARY_PATH"] = [engine.libDirectory.path, "/usr/local/lib", "/usr/lib"]
            .joined(separator: ":")
        environment.merge(extra) { _, new in new }
        return environment
    }

    /// Ejecuta un comando corto de Wine (wineboot, reg, winecfg) y espera a que termine.
    @discardableResult
    public func run(_ arguments: [String], environment extra: [String: String] = [:]) async throws -> CommandResult {
        try await Shell.check(engine.wine, arguments, environment: environment(extra), currentDirectory: prefix)
    }

    public func initializePrefix() async throws {
        var extra: [String: String] = [:]
        // Sin wine-mono/wine-gecko en el motor, Wine abriría diálogos de descarga.
        if !engine.bundlesMono { extra["WINEDLLOVERRIDES"] = "mscoree,mshtml=" }
        try await run(["wineboot", "--init"], environment: extra)
    }

    public func apply(windowsVersion: WindowsVersion) async throws {
        try await run(["winecfg", "-v", windowsVersion.rawValue])
    }

    public func apply(retinaMode: Bool) async throws {
        try await Registry.set(
            #"HKCU\Software\Wine\Mac Driver"#, value: "RetinaMode", string: retinaMode ? "y" : "n", using: self
        )
    }

    /// Oculta o restaura el enlace `dosdevices/z:` que expone la raíz del disco del Mac a Wine.
    public func apply(isolateHostDrive: Bool) throws {
        let dosdevices = prefix.appending(path: "dosdevices", directoryHint: .isDirectory)
        let zDrive = dosdevices.appending(path: "z:")
        let fm = FileManager.default
        if isolateHostDrive {
            if fm.fileExists(atPath: zDrive.path) || (try? fm.destinationOfSymbolicLink(atPath: zDrive.path)) != nil {
                try fm.removeItem(at: zDrive)
            }
        } else {
            try fm.createDirectory(at: dosdevices, withIntermediateDirectories: true)
            if (try? fm.destinationOfSymbolicLink(atPath: zDrive.path)) == nil && !fm.fileExists(atPath: zDrive.path) {
                try fm.createSymbolicLink(atPath: zDrive.path, withDestinationPath: "/")
            }
        }
    }

    /// Espera a que el wineserver de la botella termine (tras crear o modificar el prefijo).
    public func waitForServer() async throws {
        _ = try await Shell.run(engine.wineserver, ["-w"], environment: environment())
    }

    /// Cierra todos los procesos de Wine de la botella.
    public func killServer() async throws {
        _ = try await Shell.run(engine.wineserver, ["-k"], environment: environment())
    }

    /// Lanza un ejecutable y devuelve el proceso sin esperar. El directorio de trabajo es el del .exe,
    /// que es donde la mayoría de juegos buscan sus datos.
    public func launch(executable: URL, arguments: [String] = [], plan: LaunchPlan, logName: String) throws -> WineProcess {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let safeName = PathSafety.sanitizeFileName(logName)
        let logFolder = paths.logs.appending(path: bottle.id.uuidString, directoryHint: .isDirectory)
        Self.pruneLogs(in: logFolder, keep: 24)
        let log = logFolder.appending(path: "\(stamp)-\(safeName).log")
        return try WineProcess(
            executable: engine.wine,
            arguments: [executable.path] + arguments,
            environment: environment(plan.environment),
            currentDirectory: executable.deletingLastPathComponent(),
            logURL: log
        )
    }

    /// Mantiene solo los `keep` logs más recientes de una botella para evitar crecimiento sin límite.
    static func pruneLogs(in folder: URL, keep: Int) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "log" })
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }),
            files.count > keep
        else { return }
        for old in files.prefix(files.count - keep) {
            try? fm.removeItem(at: old)
        }
    }
}

public enum Registry {
    public static func set(_ key: String, value: String, string data: String, using runner: WineRunner) async throws {
        try await runner.run(["reg", "add", key, "/v", value, "/t", "REG_SZ", "/d", data, "/f"])
    }

    public static func set(_ key: String, value: String, dword data: UInt32, using runner: WineRunner) async throws {
        try await runner.run(["reg", "add", key, "/v", value, "/t", "REG_DWORD", "/d", String(data), "/f"])
    }
}
