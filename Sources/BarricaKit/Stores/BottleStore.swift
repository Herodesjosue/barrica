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
}
