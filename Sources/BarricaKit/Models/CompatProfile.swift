import Foundation

/// Estado conocido de compatibilidad de un juego o aplicación en Barrica.
public enum CompatRating: String, Codable, Sendable, Hashable {
    case verified
    case playable
    case unsupported

    public var displayName: String {
        switch self {
        case .verified: "Verificado"
        case .playable: "Jugable"
        case .unsupported: "No compatible"
        }
    }
}

/// Perfil automático de compatibilidad para un ejecutable concreto (análogo a `cxcompatdb`).
public struct CompatProfile: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Nombres de archivo `.exe` en minúsculas (p. ej. `["cyberpunk2077.exe"]`).
    public var executables: [String]
    /// Fragmentos opcionales que deben aparecer en la ruta (útil para `.exe` genéricos).
    public var pathContains: [String]
    public var rating: CompatRating
    public var graphics: GraphicsBackend?
    public var advertiseAVX: Bool?
    public var d3dmetalMetal4: Bool?
    public var rayTracing: Bool?
    public var metalFX: Bool?
    public var extraArguments: [String]
    public var dllOverrides: [String: String]
    public var environment: [String: String]
    public var notes: [String]

    public init(
        id: String,
        name: String,
        executables: [String],
        pathContains: [String] = [],
        rating: CompatRating = .playable,
        graphics: GraphicsBackend? = nil,
        advertiseAVX: Bool? = nil,
        d3dmetalMetal4: Bool? = nil,
        rayTracing: Bool? = nil,
        metalFX: Bool? = nil,
        extraArguments: [String] = [],
        dllOverrides: [String: String] = [:],
        environment: [String: String] = [:],
        notes: [String] = []
    ) {
        self.id = id
        self.name = name
        self.executables = executables
        self.pathContains = pathContains
        self.rating = rating
        self.graphics = graphics
        self.advertiseAVX = advertiseAVX
        self.d3dmetalMetal4 = d3dmetalMetal4
        self.rayTracing = rayTracing
        self.metalFX = metalFX
        self.extraArguments = extraArguments
        self.dllOverrides = dllOverrides
        self.environment = environment
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        executables = try c.decode([String].self, forKey: .executables)
        pathContains = try c.decodeIfPresent([String].self, forKey: .pathContains) ?? []
        rating = try c.decodeIfPresent(CompatRating.self, forKey: .rating) ?? .playable
        graphics = try c.decodeIfPresent(GraphicsBackend.self, forKey: .graphics)
        advertiseAVX = try c.decodeIfPresent(Bool.self, forKey: .advertiseAVX)
        d3dmetalMetal4 = try c.decodeIfPresent(Bool.self, forKey: .d3dmetalMetal4)
        rayTracing = try c.decodeIfPresent(Bool.self, forKey: .rayTracing)
        metalFX = try c.decodeIfPresent(Bool.self, forKey: .metalFX)
        extraArguments = try c.decodeIfPresent([String].self, forKey: .extraArguments) ?? []
        dllOverrides = try c.decodeIfPresent([String: String].self, forKey: .dllOverrides) ?? [:]
        environment = try c.decodeIfPresent([String: String].self, forKey: .environment) ?? [:]
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }

    /// Comprueba si este perfil coincide con la URL de un ejecutable.
    public func matches(executable url: URL) -> Bool {
        let fileName = url.lastPathComponent.lowercased()
        guard executables.contains(where: { $0.lowercased() == fileName }) else { return false }
        if pathContains.isEmpty { return true }
        let fullPath = url.path.lowercased()
        return pathContains.contains(where: { fullPath.contains($0.lowercased()) })
    }

    /// Convierte el perfil en `LaunchOverrides` para aplicarlo sobre la configuración base de la botella.
    public var launchOverrides: LaunchOverrides {
        LaunchOverrides(
            graphics: graphics,
            advertiseAVX: advertiseAVX,
            d3dmetalMetal4: d3dmetalMetal4,
            rayTracing: rayTracing,
            metalFX: metalFX,
            environment: environment,
            dllOverrides: dllOverrides
        )
    }
}

/// Catálogo versionado de perfiles de compatibilidad (`compatdb.json`).
public struct CompatCatalog: Codable, Sendable, Hashable {
    public var schema: Int
    public var updatedAt: String
    public var profiles: [CompatProfile]

    public init(schema: Int = 1, updatedAt: String, profiles: [CompatProfile]) {
        self.schema = schema
        self.updatedAt = updatedAt
        self.profiles = profiles
    }
}
