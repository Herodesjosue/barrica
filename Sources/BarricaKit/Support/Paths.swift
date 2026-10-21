import Foundation

/// Carpetas donde Barrica guarda motores, botellas, el D3DMetal importado y los logs.
///
/// Por defecto `~/Library/Application Support/Barrica` y `~/Library/Logs/Barrica`.
/// `BARRICA_HOME` cambia la raíz (útil para pruebas): los logs pasan a `$BARRICA_HOME/Logs`.
public struct BarricaPaths: Sendable, Hashable {
    public let root: URL
    public let logs: URL

    public init(root: URL, logs: URL) {
        self.root = root
        self.logs = logs
    }

    public static var `default`: BarricaPaths {
        if let home = ProcessInfo.processInfo.environment["BARRICA_HOME"], !home.isEmpty {
            let root = URL(fileURLWithPath: home, isDirectory: true)
            return BarricaPaths(root: root, logs: root.appending(path: "Logs", directoryHint: .isDirectory))
        }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return BarricaPaths(
            root: library.appending(path: "Application Support/Barrica", directoryHint: .isDirectory),
            logs: library.appending(path: "Logs/Barrica", directoryHint: .isDirectory)
        )
    }

    public var engines: URL { root.appending(path: "Engines", directoryHint: .isDirectory) }
    public var bottles: URL { root.appending(path: "Bottles", directoryHint: .isDirectory) }
    public var gptk: URL { root.appending(path: "GPTK", directoryHint: .isDirectory) }
    public var downloads: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }
    public var library: URL { root.appending(path: "library.json") }

    public func createDirectories() throws {
        for url in [root, engines, bottles, gptk, downloads, logs] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
