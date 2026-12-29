import Foundation

/// Categoría visual para agrupar recetas de instalación en la interfaz y la CLI.
public enum RecipeCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case runtime
    case store
    case tweaks

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .runtime: "Librerías y Runtimes"
        case .store: "Tiendas"
        case .tweaks: "Ajustes del sistema"
        }
    }
}

/// Pasos declarativos que ejecuta una receta sobre una botella.
public enum RecipeAction: Sendable, Hashable {
    /// Descarga un instalador `.exe` o `.msi` (cacheado en `Downloads/`) y lo ejecuta en la botella.
    case downloadAndRun(
        url: URL,
        fileName: String,
        arguments: [String],
        sha256: String? = nil,
        graphics: GraphicsBackend = .wined3d
    )
    case registryString(key: String, value: String, data: String)
    case registryDword(key: String, value: String, data: UInt32)
    case dllOverride(dll: String, mode: String)
    case installSteam
}

/// Receta reutilizable para instalar una dependencia, tienda o ajuste en una botella.
public struct Recipe: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let summary: String
    public let category: RecipeCategory
    public let symbol: String
    public let actions: [RecipeAction]

    public init(
        id: String,
        name: String,
        summary: String,
        category: RecipeCategory,
        symbol: String,
        actions: [RecipeAction]
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.category = category
        self.symbol = symbol
        self.actions = actions
    }
}
