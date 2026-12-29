import Foundation

/// Genera perfiles de confinamiento a nivel de sistema operativo (`sandbox-exec` / Seatbelt)
/// y desconecta los enlaces simbólicos de Wine hacia las carpetas personales de macOS.
public enum BottleSandbox {
    public static let sandboxExec = URL(fileURLWithPath: "/usr/bin/sandbox-exec")

    /// Escapa una ruta para incrustarla como literal de cadena en un perfil SBPL.
    static func sbplEscape(_ path: String) -> String {
        path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Genera un perfil SBPL que confina el proceso de Wine a su botella y motor,
    /// bloqueando el acceso al directorio personal del usuario y/o a la red IP.
    public static func profile(
        bottleFolder: URL,
        engineRoot: URL,
        gptkRoot: URL? = nil,
        extraReadRoots: [URL] = [],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        isolateHostDrive: Bool,
        blockNetwork: Bool
    ) -> String {
        var lines: [String] = [
            "(version 1)",
            "(allow default)",
        ]

        if isolateHostDrive {
            let home = sbplEscape(homeDirectory.standardizedFileURL.path)
            // Bloquear toda lectura y escritura bajo $HOME (Escritorio, Documentos, Descargas, .ssh, Keychains…)
            lines.append("(deny file-read* file-write* (subpath \"\(home)\"))")
            // Permitir solo consultar la existencia del directorio raíz $HOME (algunas APIs de macOS lo piden)
            lines.append("(allow file-read-metadata (literal \"\(home)\"))")
            // Permitir lectura/escritura únicamente dentro de la carpeta de la botella
            let bottle = sbplEscape(bottleFolder.standardizedFileURL.path)
            lines.append("(allow file-read* file-write* (subpath \"\(bottle)\"))")
            // Permitir solo lectura del motor Wine y de D3DMetal
            let engine = sbplEscape(engineRoot.standardizedFileURL.path)
            lines.append("(allow file-read* (subpath \"\(engine)\"))")
            if let gptkRoot {
                let gptk = sbplEscape(gptkRoot.standardizedFileURL.path)
                lines.append("(allow file-read* (subpath \"\(gptk)\"))")
            }
            for extra in extraReadRoots {
                let p = sbplEscape(extra.standardizedFileURL.path)
                lines.append("(allow file-read* (subpath \"\(p)\"))")
            }
        }

        if blockNetwork {
            // Bloquea todo tráfico de red IP (internet y LAN), conservando sockets Unix locales para wineserver.
            lines.append("(deny network-outbound (remote ip))")
            lines.append("(deny network-inbound (local ip))")
            lines.append("(deny network-bind (local ip))")
        }

        return lines.joined(separator: "\n")
    }

    /// Reemplaza los enlaces simbólicos que Wine crea en `drive_c/users/<usuario>/`
    /// apuntando a `~/Desktop`, `~/Documents`, `~/Downloads`, etc. por carpetas locales reales.
    public static func disconnectUserFolders(in prefix: URL) throws {
        let fm = FileManager.default
        let usersDir = prefix.appending(path: "drive_c/users", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: usersDir.path) else { return }

        let prefixPath = prefix.resolvingSymlinksInPath().standardizedFileURL.path
        let prefixWithSlash = prefixPath.hasSuffix("/") ? prefixPath : prefixPath + "/"

        let userFolders = (try? fm.contentsOfDirectory(at: usersDir, includingPropertiesForKeys: nil)) ?? []
        for userDir in userFolders {
            let children = (try? fm.contentsOfDirectory(at: userDir, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
            for child in children {
                let values = try? child.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values?.isSymbolicLink == true,
                      let dest = try? fm.destinationOfSymbolicLink(atPath: child.path)
                else { continue }
                let resolved: URL = dest.hasPrefix("/")
                    ? URL(fileURLWithPath: dest).standardizedFileURL
                    : child.deletingLastPathComponent().appending(path: dest).standardizedFileURL
                if !resolved.path.hasPrefix(prefixWithSlash) {
                    try fm.removeItem(at: child)
                    try fm.createDirectory(at: child, withIntermediateDirectories: true)
                }
            }
        }
    }
}
