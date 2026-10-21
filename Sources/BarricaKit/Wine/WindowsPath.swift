import Foundation

public enum WindowsPath {
    /// `C:\Program Files\Juego\juego.exe` → `<prefix>/drive_c/Program Files/Juego/juego.exe`.
    /// Las rutas Unix se devuelven tal cual. Otras unidades no se resuelven (nil).
    public static func unixURL(for path: String, prefix: URL) -> URL? {
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        guard normalized.count >= 2, normalized.dropFirst().first == ":" else { return nil }
        guard normalized.first?.lowercased() == "c" else { return nil }
        let rest = normalized.dropFirst(2).drop(while: { $0 == "/" })
        var url = prefix.appending(path: "drive_c", directoryHint: .isDirectory)
        for component in rest.split(separator: "/") {
            url.append(path: String(component))
        }
        return url
    }
}
