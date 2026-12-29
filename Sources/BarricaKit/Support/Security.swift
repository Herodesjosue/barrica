import Foundation

/// Validaciones defensivas de rutas, archivos comprimidos y nombres de archivo.
public enum PathSafety {
    /// Valida que un identificador usado como nombre de carpeta no pueda escapar de su raíz.
    public static func validatedIdentifier(_ value: String, label: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("."),
              !trimmed.contains(".."),
              trimmed.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
        else {
            throw BarricaError.unsupported("Identificador inválido para \(label): «\(value)».")
        }
        return trimmed
    }

    /// Comprueba que `target` queda estrictamente dentro de `root` (sin path traversal).
    public static func ensureContained(_ target: URL, within root: URL) throws {
        let rootPath = root.standardizedFileURL.path
        let targetPath = target.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard targetPath.hasPrefix(prefix) else {
            throw BarricaError.unsupported("Ruta fuera del directorio permitido: \(target.lastPathComponent).")
        }
    }

    /// Valida la lista de entradas de un archivo `.tar.*` antes de extraerlo (previene Tar Slip).
    public static func validateArchiveEntries(_ entries: [String]) throws {
        for raw in entries {
            let entry = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if entry.isEmpty { continue }
            if entry.hasPrefix("/") || entry.hasPrefix("\\") {
                throw BarricaError.unsupported("El archivo comprimido contiene una ruta absoluta no permitida: \(entry)")
            }
            let normalized = entry.replacingOccurrences(of: "\\", with: "/")
            if normalized.split(separator: "/").contains("..") {
                throw BarricaError.unsupported("El archivo comprimido contiene una ruta relativa peligrosa: \(entry)")
            }
        }
    }

    /// Comprueba que ningún enlace simbólico dentro de `root` apunte fuera de `root`.
    public static func validateSymlinks(within root: URL) throws {
        let fm = FileManager.default
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = resolvedRoot.hasSuffix("/") ? resolvedRoot : resolvedRoot + "/"
        guard let enumerator = fm.enumerator(
            at: root, includingPropertiesForKeys: [.isSymbolicLinkKey], options: []
        ) else { return }

        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values?.isSymbolicLink == true else { continue }
            let destination = try fm.destinationOfSymbolicLink(atPath: url.path)
            let resolved: URL
            if destination.hasPrefix("/") {
                resolved = URL(fileURLWithPath: destination).standardizedFileURL
            } else {
                resolved = url.deletingLastPathComponent()
                    .resolvingSymlinksInPath()
                    .appending(path: destination)
                    .standardizedFileURL
            }
            let targetPath = resolved.path
            guard targetPath == resolvedRoot || targetPath.hasPrefix(prefix) else {
                throw BarricaError.unsupported("El paquete contiene un enlace simbólico fuera de su carpeta: \(url.lastPathComponent)")
            }
        }
    }

    /// Convierte un nombre libre (p. ej. nombre de juego) en un fragmento seguro para nombres de archivo.
    public static func sanitizeFileName(_ name: String) -> String {
        let filtered = name.unicodeScalars.map { scalar -> Character in
            if scalar == "/" || scalar == "\\" || scalar == ":" || scalar.value < 0x20 {
                return "-"
            }
            return Character(scalar)
        }
        var result = String(filtered)
        while result.contains("..") {
            result = result.replacingOccurrences(of: "..", with: "_")
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return result.isEmpty ? "log" : result
    }
}

/// División y formateo de argumentos respetando comillas simples y dobles.
public enum CommandLineArguments {
    public static func split(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaping = false
        var hasToken = false

        for ch in text {
            if escaping {
                current.append(ch)
                escaping = false
                hasToken = true
                continue
            }
            if ch == "\\" && !inSingle {
                escaping = true
                hasToken = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                hasToken = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                hasToken = true
                continue
            }
            if ch.isWhitespace && !inSingle && !inDouble {
                if hasToken {
                    result.append(current)
                    current = ""
                    hasToken = false
                }
                continue
            }
            current.append(ch)
            hasToken = true
        }
        if escaping { current.append("\\") }
        if hasToken { result.append(current) }
        return result
    }

    public static func join(_ arguments: [String]) -> String {
        arguments.map { arg in
            if arg.isEmpty { return "\"\"" }
            if arg.contains(where: { $0.isWhitespace || $0 == "\"" || $0 == "'" || $0 == "\\" }) {
                let escaped = arg
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                return "\"\(escaped)\""
            }
            return arg
        }.joined(separator: " ")
    }
}
