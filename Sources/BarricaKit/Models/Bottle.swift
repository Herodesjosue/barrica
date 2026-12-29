import Foundation

public enum WindowsVersion: String, Codable, Sendable, CaseIterable, Identifiable {
    case win7, win8, win81, win10, win11

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .win7: "Windows 7"
        case .win8: "Windows 8"
        case .win81: "Windows 8.1"
        case .win10: "Windows 10"
        case .win11: "Windows 11"
        }
    }
}

/// Sincronización de hilos. msync usa semáforos Mach y no gasta descriptores de archivo.
public enum SyncMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case none, esync, msync

    public var id: String { rawValue }
}

/// Ajustes de ejecución. La botella fija los valores por defecto y cada juego puede pisarlos.
public struct LaunchSettings: Codable, Sendable, Hashable {
    public var graphics: GraphicsBackend
    public var sync: SyncMode
    /// `ROSETTA_ADVERTISE_AVX=1`: Rosetta ejecuta AVX/AVX2 pero no lo anuncia sin esto.
    public var advertiseAVX: Bool
    public var metalHUD: Bool
    /// Backend Metal 4 de D3DMetal 4 (beta). Apagado: en macOS 27 da cierres silenciosos.
    public var d3dmetalMetal4: Bool
    /// Expone DirectX Raytracing (DXR) por hardware en D3DMetal (`D3DM_SUPPORT_DXR=1`, M3/M4+).
    public var rayTracing: Bool
    /// Habilita escalado MetalFX (DLSS → MetalFX) en D3DMetal (`D3DM_ENABLE_METALFX=1`).
    public var metalFX: Bool
    /// Límite de FPS coordinado (CoreAnimation en DXMT / `DXVK_FRAME_RATE` en DXVK). `nil` = sin límite.
    public var maxFrameRate: Int?
    /// Factor de escalado espacial MetalFX en DXMT (p. ej. 1.5 o 2.0). `nil` = apagado.
    public var dxmtSpatialUpscale: Double?
    /// Envuelve el lanzador en un bundle auxiliar de categoría juego para activar Game Mode en macOS.
    public var gameMode: Bool
    public var wineDebug: String
    public var environment: [String: String]
    /// Orden de carga extra, p. ej. `["xinput1_3": "n,b"]`.
    public var dllOverrides: [String: String]

    public init(
        graphics: GraphicsBackend = .auto, sync: SyncMode = .msync, advertiseAVX: Bool = false,
        metalHUD: Bool = false, d3dmetalMetal4: Bool = false, rayTracing: Bool = false,
        metalFX: Bool = false, maxFrameRate: Int? = nil, dxmtSpatialUpscale: Double? = nil,
        gameMode: Bool = true,
        wineDebug: String = "-all",
        environment: [String: String] = [:], dllOverrides: [String: String] = [:]
    ) {
        self.graphics = graphics
        self.sync = sync
        self.advertiseAVX = advertiseAVX
        self.metalHUD = metalHUD
        self.d3dmetalMetal4 = d3dmetalMetal4
        self.rayTracing = rayTracing
        self.metalFX = metalFX
        self.maxFrameRate = maxFrameRate
        self.dxmtSpatialUpscale = dxmtSpatialUpscale
        self.gameMode = gameMode
        self.wineDebug = wineDebug
        self.environment = environment
        self.dllOverrides = dllOverrides
    }

    // Campos ausentes toman su valor por defecto: los JSON de versiones anteriores siguen leyéndose.
    public init(from decoder: Decoder) throws {
        let defaults = LaunchSettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        graphics = try container.decodeIfPresent(GraphicsBackend.self, forKey: .graphics) ?? defaults.graphics
        sync = try container.decodeIfPresent(SyncMode.self, forKey: .sync) ?? defaults.sync
        advertiseAVX = try container.decodeIfPresent(Bool.self, forKey: .advertiseAVX) ?? defaults.advertiseAVX
        metalHUD = try container.decodeIfPresent(Bool.self, forKey: .metalHUD) ?? defaults.metalHUD
        d3dmetalMetal4 = try container.decodeIfPresent(Bool.self, forKey: .d3dmetalMetal4) ?? defaults.d3dmetalMetal4
        rayTracing = try container.decodeIfPresent(Bool.self, forKey: .rayTracing) ?? defaults.rayTracing
        metalFX = try container.decodeIfPresent(Bool.self, forKey: .metalFX) ?? defaults.metalFX
        maxFrameRate = try container.decodeIfPresent(Int.self, forKey: .maxFrameRate)
        dxmtSpatialUpscale = try container.decodeIfPresent(Double.self, forKey: .dxmtSpatialUpscale)
        gameMode = try container.decodeIfPresent(Bool.self, forKey: .gameMode) ?? defaults.gameMode
        wineDebug = try container.decodeIfPresent(String.self, forKey: .wineDebug) ?? defaults.wineDebug
        environment = try container.decodeIfPresent([String: String].self, forKey: .environment) ?? [:]
        dllOverrides = try container.decodeIfPresent([String: String].self, forKey: .dllOverrides) ?? [:]
    }
}

/// Lo que un juego cambia respecto a su botella. `nil` = usar lo de la botella.
public struct LaunchOverrides: Codable, Sendable, Hashable {
    public var graphics: GraphicsBackend?
    public var sync: SyncMode?
    public var advertiseAVX: Bool?
    public var metalHUD: Bool?
    public var d3dmetalMetal4: Bool?
    public var rayTracing: Bool?
    public var metalFX: Bool?
    public var maxFrameRate: Int?
    public var dxmtSpatialUpscale: Double?
    public var environment: [String: String]
    public var dllOverrides: [String: String]

    public init(
        graphics: GraphicsBackend? = nil, sync: SyncMode? = nil, advertiseAVX: Bool? = nil,
        metalHUD: Bool? = nil, d3dmetalMetal4: Bool? = nil, rayTracing: Bool? = nil,
        metalFX: Bool? = nil, maxFrameRate: Int? = nil, dxmtSpatialUpscale: Double? = nil,
        environment: [String: String] = [:], dllOverrides: [String: String] = [:]
    ) {
        self.graphics = graphics
        self.sync = sync
        self.advertiseAVX = advertiseAVX
        self.metalHUD = metalHUD
        self.d3dmetalMetal4 = d3dmetalMetal4
        self.rayTracing = rayTracing
        self.metalFX = metalFX
        self.maxFrameRate = maxFrameRate
        self.dxmtSpatialUpscale = dxmtSpatialUpscale
        self.environment = environment
        self.dllOverrides = dllOverrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        graphics = try container.decodeIfPresent(GraphicsBackend.self, forKey: .graphics)
        sync = try container.decodeIfPresent(SyncMode.self, forKey: .sync)
        advertiseAVX = try container.decodeIfPresent(Bool.self, forKey: .advertiseAVX)
        metalHUD = try container.decodeIfPresent(Bool.self, forKey: .metalHUD)
        d3dmetalMetal4 = try container.decodeIfPresent(Bool.self, forKey: .d3dmetalMetal4)
        rayTracing = try container.decodeIfPresent(Bool.self, forKey: .rayTracing)
        metalFX = try container.decodeIfPresent(Bool.self, forKey: .metalFX)
        maxFrameRate = try container.decodeIfPresent(Int.self, forKey: .maxFrameRate)
        dxmtSpatialUpscale = try container.decodeIfPresent(Double.self, forKey: .dxmtSpatialUpscale)
        environment = try container.decodeIfPresent([String: String].self, forKey: .environment) ?? [:]
        dllOverrides = try container.decodeIfPresent([String: String].self, forKey: .dllOverrides) ?? [:]
    }

    public func applied(to base: LaunchSettings) -> LaunchSettings {
        var result = base
        if let graphics { result.graphics = graphics }
        if let sync { result.sync = sync }
        if let advertiseAVX { result.advertiseAVX = advertiseAVX }
        if let metalHUD { result.metalHUD = metalHUD }
        if let d3dmetalMetal4 { result.d3dmetalMetal4 = d3dmetalMetal4 }
        if let rayTracing { result.rayTracing = rayTracing }
        if let metalFX { result.metalFX = metalFX }
        if let maxFrameRate { result.maxFrameRate = maxFrameRate > 0 ? maxFrameRate : nil }
        if let dxmtSpatialUpscale { result.dxmtSpatialUpscale = dxmtSpatialUpscale > 1.0 ? dxmtSpatialUpscale : nil }
        result.environment.merge(environment) { _, game in game }
        result.dllOverrides.merge(dllOverrides) { _, game in game }
        return result
    }
}

/// Una botella: un prefijo de Wine (un «disco C:» propio) y el motor con el que se creó.
public struct Bottle: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var engineID: String
    public var windowsVersion: WindowsVersion
    /// `RetinaMode` del Mac Driver: resolución nativa en pantallas Retina. Afecta a todo el prefijo.
    public var retinaMode: Bool
    /// Si es `true`, aísla la botella: oculta `Z:`, desconecta carpetas personales y aplica sandbox de macOS.
    public var isolateHostDrive: Bool
    /// Si es `true`, bloquea el tráfico de red IP (internet y LAN) para todos los procesos de la botella.
    public var blockNetwork: Bool
    /// IDs de recetas de dependencias/ajustes ya aplicadas en esta botella.
    public var installedRecipes: [String]
    public var launch: LaunchSettings
    public var createdAt: Date

    public init(
        id: UUID = UUID(), name: String, engineID: String, windowsVersion: WindowsVersion = .win10,
        retinaMode: Bool = false, isolateHostDrive: Bool = false, blockNetwork: Bool = false,
        installedRecipes: [String] = [],
        launch: LaunchSettings = LaunchSettings(), createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.engineID = engineID
        self.windowsVersion = windowsVersion
        self.retinaMode = retinaMode
        self.isolateHostDrive = isolateHostDrive
        self.blockNetwork = blockNetwork
        self.installedRecipes = installedRecipes
        self.launch = launch
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        engineID = try container.decode(String.self, forKey: .engineID)
        windowsVersion = try container.decodeIfPresent(WindowsVersion.self, forKey: .windowsVersion) ?? .win10
        retinaMode = try container.decodeIfPresent(Bool.self, forKey: .retinaMode) ?? false
        isolateHostDrive = try container.decodeIfPresent(Bool.self, forKey: .isolateHostDrive) ?? false
        blockNetwork = try container.decodeIfPresent(Bool.self, forKey: .blockNetwork) ?? false
        installedRecipes = try container.decodeIfPresent([String].self, forKey: .installedRecipes) ?? []
        launch = try container.decodeIfPresent(LaunchSettings.self, forKey: .launch) ?? LaunchSettings()
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    public static let fileName = "bottle.json"
}
