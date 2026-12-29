import Foundation

/// Botellas en `Bottles/<uuid>/`: `bottle.json` con los ajustes y `prefix/` con el prefijo de Wine.
public struct BottleStore: Sendable {
    public let paths: BarricaPaths

    public init(paths: BarricaPaths) {
        self.paths = paths
    }

    public func folder(for bottle: Bottle) -> URL {
        paths.bottles.appending(path: bottle.id.uuidString, directoryHint: .isDirectory)
    }

    public func prefix(for bottle: Bottle) -> URL {
        folder(for: bottle).appending(path: "prefix", directoryHint: .isDirectory)
    }

    /// La unidad C: de la botella, para abrirla en el Finder o buscar ejecutables.
    public func driveC(for bottle: Bottle) -> URL {
        prefix(for: bottle).appending(path: "drive_c", directoryHint: .isDirectory)
    }

    public func list() throws -> [Bottle] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: paths.bottles.path) else { return [] }
        return try fm.contentsOfDirectory(at: paths.bottles, includingPropertiesForKeys: nil)
            .compactMap { try? JSONFile.read(Bottle.self, from: $0.appending(path: Bottle.fileName)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Busca por UUID, por nombre exacto (sin mayúsculas) o por prefijo único del UUID.
    public func bottle(matching query: String) throws -> Bottle {
        let bottles = try list()
        if let uuid = UUID(uuidString: query), let found = bottles.first(where: { $0.id == uuid }) { return found }
        let byName = bottles.filter { $0.name.caseInsensitiveCompare(query) == .orderedSame }
        if byName.count == 1 { return byName[0] }
        if byName.count > 1 { throw BarricaError.ambiguous(query, ids: byName.map(\.id)) }
        let byPrefix = bottles.filter { $0.id.uuidString.lowercased().hasPrefix(query.lowercased()) }
        if byPrefix.count == 1 { return byPrefix[0] }
        throw BarricaError.bottleNotFound(query)
    }

    public func save(_ bottle: Bottle) throws {
        try JSONFile.write(bottle, to: folder(for: bottle).appending(path: Bottle.fileName))
    }

    /// Crea la botella e inicializa el prefijo con `wineboot --init`, que tarda un rato la primera vez.
    @discardableResult
    public func create(name: String, engine: Engine, windowsVersion: WindowsVersion = .win10, retinaMode: Bool = false) async throws -> Bottle {
        let bottle = Bottle(name: name, engineID: engine.id, windowsVersion: windowsVersion, retinaMode: retinaMode)
        try FileManager.default.createDirectory(at: prefix(for: bottle), withIntermediateDirectories: true)
        try save(bottle)
        do {
            let runner = WineRunner(paths: paths, engine: engine, bottle: bottle, prefix: prefix(for: bottle))
            try await runner.initializePrefix()
            try await runner.apply(windowsVersion: windowsVersion)
            try await runner.apply(retinaMode: retinaMode)
            try await runner.waitForServer()
        } catch {
            try? FileManager.default.removeItem(at: folder(for: bottle))
            throw error
        }
        return bottle
    }

    public func delete(_ bottle: Bottle) throws {
        try FileManager.default.removeItem(at: folder(for: bottle))
    }

    /// Clona una botella existente (instantáneo y copy-on-write en APFS) con un nuevo UUID.
    @discardableResult
    public func clone(_ bottle: Bottle, newName: String) throws -> Bottle {
        var copy = bottle
        copy.id = UUID()
        copy.name = newName
        copy.createdAt = Date()
        let src = folder(for: bottle)
        let dst = folder(for: copy)
        try FileManager.default.copyItem(at: src, to: dst)
        try save(copy)
        return copy
    }

    /// Exporta una botella completa (ajustes + disco C: + partidas guardadas) a un `.tar.gz`.
    public func exportArchive(of bottle: Bottle, to destination: URL) async throws {
        let src = folder(for: bottle)
        guard FileManager.default.fileExists(atPath: src.path) else {
            throw BarricaError.bottleNotFound(bottle.name)
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try await Shell.check(Shell.tar, ["-czf", destination.path, "-C", src.path, "."])
    }

    /// Importa una botella desde un respaldo `.tar.gz`, validando contra Tar Slip y asignando un UUID nuevo.
    @discardableResult
    public func importArchive(from archive: URL, name: String? = nil) async throws -> Bottle {
        try paths.createDirectories()
        let staging = paths.bottles.appending(path: ".import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let listing = try await Shell.check(Shell.tar, ["-tzf", archive.path])
        try PathSafety.validateArchiveEntries(listing.output.components(separatedBy: .newlines))
        try await Shell.check(Shell.tar, ["-xzf", archive.path, "-C", staging.path])

        let jsonURL = staging.appending(path: Bottle.fileName)
        guard var bottle = try? JSONFile.read(Bottle.self, from: jsonURL) else {
            throw BarricaError.unsupported("El archivo no parece un respaldo válido de botella de Barrica.")
        }
        bottle.id = UUID()
        if let name, !name.isEmpty { bottle.name = name }
        bottle.createdAt = Date()

        let destination = folder(for: bottle)
        try FileManager.default.moveItem(at: staging, to: destination)
        try save(bottle)
        return bottle
    }
}
