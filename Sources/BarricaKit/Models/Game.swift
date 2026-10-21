import Foundation

/// Un juego de la biblioteca: un ejecutable dentro (o fuera) de una botella.
public struct Game: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var bottleID: UUID
    /// Ruta del .exe: Unix (`/Users/...`) o Windows (`C:\Program Files\...`) dentro de la botella.
    public var executable: String
    public var arguments: [String]
    public var overrides: LaunchOverrides
    public var lastPlayed: Date?

    public init(
        id: UUID = UUID(), name: String, bottleID: UUID, executable: String,
        arguments: [String] = [], overrides: LaunchOverrides = LaunchOverrides(), lastPlayed: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.bottleID = bottleID
        self.executable = executable
        self.arguments = arguments
        self.overrides = overrides
        self.lastPlayed = lastPlayed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        bottleID = try container.decode(UUID.self, forKey: .bottleID)
        executable = try container.decode(String.self, forKey: .executable)
        arguments = try container.decodeIfPresent([String].self, forKey: .arguments) ?? []
        overrides = try container.decodeIfPresent(LaunchOverrides.self, forKey: .overrides) ?? LaunchOverrides()
        lastPlayed = try container.decodeIfPresent(Date.self, forKey: .lastPlayed)
    }
}
