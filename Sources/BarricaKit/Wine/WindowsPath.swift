import Foundation

public enum WindowsPath {
    /// `C:\Program Files\Juego\juego.exe` → `<prefix>/drive_c/Program Files/Juego/juego.exe`.
    /// Las rutas Unix se devuelven tal cual. Otras unidades o escapes fuera de `drive_c` devuelven `nil`.
    public static func unixURL(for path: String, prefix: URL) -> URL? {
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        guard normalized.count >= 2, normalized.dropFirst().first == ":" else { return nil }
        guard normalized.first?.lowercased() == "c" else { return nil }
        let rest = normalized.dropFirst(2).drop(while: { $0 == "/" })
        let driveC = prefix.appending(path: "drive_c", directoryHint: .isDirectory)
        var url = driveC
        for component in rest.split(separator: "/") {
            if component == ".." { return nil }
            if component == "." { continue }
            url.append(path: String(component))
        }
        let driveCPath = driveC.standardizedFileURL.path
        let resolvedPath = url.standardizedFileURL.path
        guard resolvedPath == driveCPath || resolvedPath.hasPrefix(driveCPath + "/") else { return nil }
        return url
    }
}
