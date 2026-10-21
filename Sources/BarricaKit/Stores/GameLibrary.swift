import Foundation

/// La biblioteca de juegos, guardada en `library.json`.
public struct GameLibrary: Sendable {
    public let paths: BarricaPaths

    public init(paths: BarricaPaths) {
        self.paths = paths
    }

    public func list() throws -> [Game] {
        guard FileManager.default.fileExists(atPath: paths.library.path) else { return [] }
        return try JSONFile.read([Game].self, from: paths.library)
    }

    public func game(matching query: String) throws -> Game {
        let games = try list()
        if let uuid = UUID(uuidString: query), let found = games.first(where: { $0.id == uuid }) { return found }
        let byName = games.filter { $0.name.caseInsensitiveCompare(query) == .orderedSame }
        if byName.count == 1 { return byName[0] }
        if byName.count > 1 { throw BarricaError.ambiguous(query, ids: byName.map(\.id)) }
        let byPrefix = games.filter { $0.id.uuidString.lowercased().hasPrefix(query.lowercased()) }
        if byPrefix.count == 1 { return byPrefix[0] }
        throw BarricaError.gameNotFound(query)
    }

    /// Inserta o reemplaza (por id).
    public func save(_ game: Game) throws {
        var games = try list()
        if let index = games.firstIndex(where: { $0.id == game.id }) {
            games[index] = game
        } else {
            games.append(game)
        }
        try JSONFile.write(games, to: paths.library)
    }

    public func remove(_ game: Game) throws {
        try JSONFile.write(try list().filter { $0.id != game.id }, to: paths.library)
    }

    /// Quita los juegos de una botella que se va a borrar.
    public func removeGames(inBottle bottleID: UUID) throws {
        try JSONFile.write(try list().filter { $0.bottleID != bottleID }, to: paths.library)
    }
}
