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

    /// Entorno del usuario + prefijo + rutas del motor + `extra` (que gana en caso de choque).
    public func environment(_ extra: [String: String] = [:]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        // Que no se cuelen ajustes de Wine de la terminal desde la que se lanzó Barrica.
        for key in environment.keys where key.hasPrefix("WINE") || key.hasPrefix("DXVK_") || key.hasPrefix("D3DM_") {
            environment.removeValue(forKey: key)
        }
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
        let safeName = logName.replacingOccurrences(of: "/", with: "-")
        let log = paths.logs
            .appending(path: bottle.id.uuidString, directoryHint: .isDirectory)
            .appending(path: "\(stamp)-\(safeName).log")
        return try WineProcess(
            executable: engine.wine,
            arguments: [executable.path] + arguments,
            environment: environment(plan.environment),
            currentDirectory: executable.deletingLastPathComponent(),
            logURL: log
        )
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
