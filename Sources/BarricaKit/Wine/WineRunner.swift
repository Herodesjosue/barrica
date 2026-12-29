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

    /// Configura el shim `nvngx-on-metalfx` de Apple (DLSS + Frame Generation → MetalFX)
    /// dentro del registro y `system32` de la botella cuando hay un GPTK compatible importado.
    public func applyMetalFXSupport(gptk: GPTKInstall?) async throws {
        guard let gptk else { return }
        let fm = FileManager.default
        let nvngxSource = gptk.dllPath.appending(path: "x86_64-windows/nvngx-on-metalfx.dll")
        guard fm.fileExists(atPath: nvngxSource.path) else { return }

        let system32 = prefix.appending(path: "drive_c/windows/system32", directoryHint: .isDirectory)
        try fm.createDirectory(at: system32, withIntermediateDirectories: true)
        let nvngxDest = system32.appending(path: "nvngx.dll")
        if !fm.fileExists(atPath: nvngxDest.path) {
            try? fm.copyItem(at: nvngxSource, to: nvngxDest)
        }
        try await Registry.set(
            #"HKLM\SOFTWARE\NVIDIA Corporation\Global\NGXCore"#,
            value: "FullPath",
            string: #"C:\windows\system32"#,
            using: self
        )
    }

    /// Oculta o restaura el enlace `dosdevices/z:` y desconecta los enlaces de carpetas personales de macOS.
    public func apply(isolateHostDrive: Bool) throws {
        let dosdevices = prefix.appending(path: "dosdevices", directoryHint: .isDirectory)
        let zDrive = dosdevices.appending(path: "z:")
        let fm = FileManager.default
        if isolateHostDrive {
            if fm.fileExists(atPath: zDrive.path) || (try? fm.destinationOfSymbolicLink(atPath: zDrive.path)) != nil {
                try fm.removeItem(at: zDrive)
            }
            try BottleSandbox.disconnectUserFolders(in: prefix)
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

    /// Localiza el binario auxiliar `BarricaGameHost.app` dentro del bundle de Barrica, si existe.
    static func gameHostBinary() -> URL? {
        let bundleURL = Bundle.main.bundleURL
        let candidates = [
            bundleURL.appending(path: "Contents/Helpers/BarricaGameHost.app/Contents/MacOS/BarricaGameHost"),
            URL(fileURLWithPath: "/Applications/Barrica.app/Contents/Helpers/BarricaGameHost.app/Contents/MacOS/BarricaGameHost"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Lanza un ejecutable y devuelve el proceso sin esperar. El directorio de trabajo es el del .exe,
    /// que es donde la mayoría de juegos buscan sus datos.
    public func launch(executable: URL, arguments: [String] = [], plan: LaunchPlan, logName: String, gptkRoot: URL? = nil) throws -> WineProcess {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let safeName = PathSafety.sanitizeFileName(logName)
        let logFolder = paths.logs.appending(path: bottle.id.uuidString, directoryHint: .isDirectory)
        Self.pruneLogs(in: logFolder, keep: 24)
        let log = logFolder.appending(path: "\(stamp)-\(safeName).log")

        var launchEnv = environment(plan.environment)
        var launchExecutable = engine.wine
        var launchArguments = [executable.path] + arguments

        // Aislamiento a nivel de sistema operativo mediante Seatbelt (sandbox-exec)
        if bottle.isolateHostDrive || bottle.blockNetwork {
            let bottleFolder = prefix.deletingLastPathComponent()
            if bottle.isolateHostDrive {
                let privateTmp = bottleFolder.appending(path: "tmp", directoryHint: .isDirectory)
                try? FileManager.default.createDirectory(at: privateTmp, withIntermediateDirectories: true)
                launchEnv["TMPDIR"] = privateTmp.path
            }
            let profile = BottleSandbox.profile(
                bottleFolder: bottleFolder,
                engineRoot: engine.root,
                gptkRoot: gptkRoot,
                isolateHostDrive: bottle.isolateHostDrive,
                blockNetwork: bottle.blockNetwork
            )
            launchArguments = ["-p", profile, launchExecutable.path] + launchArguments
            launchExecutable = BottleSandbox.sandboxExec
        }

        // Envolver con BarricaGameHost.app para activar Game Mode de macOS
        if bottle.launch.gameMode, let host = Self.gameHostBinary() {
            launchArguments = [launchExecutable.path] + launchArguments
            launchExecutable = host
        }

        return try WineProcess(
            executable: launchExecutable,
            arguments: launchArguments,
            environment: launchEnv,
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
