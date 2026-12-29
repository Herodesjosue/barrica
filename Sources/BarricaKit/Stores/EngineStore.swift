import Foundation

/// Motores instalados en `Engines/`.
///
/// Cada motor vive en `Engines/<id>/`: o es la carpeta del motor (con `barrica-engine.json`),
/// o contiene `external.json` apuntando a un motor ajeno registrado por referencia.
public struct EngineStore: Sendable {
    public let paths: BarricaPaths

    public init(paths: BarricaPaths) {
        self.paths = paths
    }

    private struct ExternalReference: Codable {
        var path: String
        var manifest: EngineManifest
    }

    public func list() throws -> [Engine] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: paths.engines.path) else { return [] }
        let folders = try fm.contentsOfDirectory(at: paths.engines, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
        return folders.compactMap { try? load(folder: $0) }.sorted { $0.id < $1.id }
    }

    public func engine(id: String) throws -> Engine {
        guard let engine = try list().first(where: { $0.id == id }) else {
            throw BarricaError.engineNotFound(id)
        }
        return engine
    }

    private func load(folder: URL) throws -> Engine {
        let external = folder.appending(path: "external.json")
        if FileManager.default.fileExists(atPath: external.path) {
            let reference = try JSONDecoder().decode(ExternalReference.self, from: Data(contentsOf: external))
            return Engine(manifest: reference.manifest, root: URL(fileURLWithPath: reference.path), isExternal: true)
        }
        return Engine(manifest: try Self.readManifest(in: folder), root: folder, isExternal: false)
    }

    static func readManifest(in folder: URL) throws -> EngineManifest {
        let url = folder.appending(path: EngineManifest.fileName)
        guard let data = try? Data(contentsOf: url) else {
            throw BarricaError.invalidEngine(folder, "falta \(EngineManifest.fileName)")
        }
        return try JSONDecoder().decode(EngineManifest.self, from: data)
    }

    /// Instala un motor empaquetado (`barrica-wine-*.tar.xz`), verificando su SHA-256 si se da.
    @discardableResult
    public func install(archive: URL, sha256: String? = nil) async throws -> Engine {
        if let sha256 { try Checksum.verify(archive, sha256: sha256) }
        try paths.createDirectories()
        let staging = paths.engines.appending(path: ".staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        // Validar entradas antes de extraer para evitar Tar Slip (rutas absolutas o `..`).
        let listing = try await Shell.check(Shell.tar, ["-tf", archive.path])
        try PathSafety.validateArchiveEntries(listing.output.components(separatedBy: .newlines))

        try await Shell.check(Shell.tar, ["-xf", archive.path, "-C", staging.path])
        try PathSafety.validateSymlinks(within: staging)
        let contents = try FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
        guard let folder = contents.first(where: {
            FileManager.default.fileExists(atPath: $0.appending(path: EngineManifest.fileName).path)
        }) else {
            throw BarricaError.invalidEngine(archive, "el archivo no contiene \(EngineManifest.fileName)")
        }
        return try await adopt(folder: folder, move: true)
    }

    /// Instala un motor desde una carpeta ya preparada (p. ej. `stage/` de build-engine.sh).
    /// En APFS la copia es un clon: no ocupa espacio extra hasta que algo cambie.
    @discardableResult
    public func install(folder: URL) async throws -> Engine {
        try paths.createDirectories()
        return try await adopt(folder: folder, move: false)
    }

    private func adopt(folder: URL, move: Bool) async throws -> Engine {
        let manifest = try Self.readManifest(in: folder)
        let safeID = try PathSafety.validatedIdentifier(manifest.id, label: "motor")
        let destination = paths.engines.appending(path: safeID, directoryHint: .isDirectory)
        try PathSafety.ensureContained(destination, within: paths.engines)
        try PathSafety.validateSymlinks(within: folder)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        if move {
            try fm.moveItem(at: folder, to: destination)
        } else {
            try fm.copyItem(at: folder, to: destination)
        }
        // Lo bajado con un navegador llega en cuarentena y Gatekeeper bloquearía wine.
        _ = try? await Shell.run(Shell.xattr, ["-dr", "com.apple.quarantine", destination.path])
        let engine = Engine(manifest: manifest, root: destination, isExternal: false)
        try PathSafety.ensureContained(engine.wine, within: destination)
        guard FileManager.default.isExecutableFile(atPath: engine.wine.path) else {
            try? fm.removeItem(at: destination)
            throw BarricaError.invalidEngine(folder, "no existe \(manifest.wineBinary)")
        }
        return engine
    }

    /// Registra por referencia un Wine que ya está en el disco (por ejemplo, el de Whisky).
    /// Como no acepta `WINEDLLPATH_PREPEND`, solo admite la capa gráfica que traiga de serie.
    @discardableResult
    public func registerExternal(root: URL, name: String? = nil) async throws -> Engine {
        let fm = FileManager.default
        let candidates = ["bin/wine", "bin/wine64"]
        guard let wineBinary = candidates.first(where: { fm.isExecutableFile(atPath: root.appending(path: $0).path) }) else {
            throw BarricaError.invalidEngine(root, "no hay bin/wine ni bin/wine64")
        }
        let version = try await Shell.run(root.appending(path: wineBinary), ["--version"])
        let wineVersion = version.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = root.path.split(separator: "/").suffix(3).joined(separator: "-")
            .lowercased().replacingOccurrences(of: " ", with: "-")
        let manifest = EngineManifest(
            id: "external-\(slug)",
            name: name ?? "Wine externo (\(root.lastPathComponent))",
            version: wineVersion,
            wineVersion: wineVersion,
            wow64: wineBinary == "bin/wine",
            wineBinary: wineBinary
        )
        try paths.createDirectories()
        let folder = paths.engines.appending(path: manifest.id, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let reference = ExternalReference(path: root.path, manifest: manifest)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(reference).write(to: folder.appending(path: "external.json"), options: .atomic)
        return Engine(manifest: manifest, root: root, isExternal: true)
    }

    public func remove(id: String) throws {
        let safeID = try PathSafety.validatedIdentifier(id, label: "motor")
        let folder = paths.engines.appending(path: safeID, directoryHint: .isDirectory)
        try PathSafety.ensureContained(folder, within: paths.engines)
        guard FileManager.default.fileExists(atPath: folder.path) else { throw BarricaError.engineNotFound(id) }
        // Para un motor externo esto solo borra la referencia, nunca la carpeta ajena.
        try FileManager.default.removeItem(at: folder)
    }
}
