import Foundation

/// Lo que un motor sabe hacer. Lo declara su `barrica-engine.json`.
public enum EngineFeature: String, Codable, Sendable {
    /// Wine con la integración de Apple/CrossOver para D3DMetal (`CX_APPLEGPTK_LIBD3DSHARED_PATH`).
    case d3dmetal
    /// Trae DXMT (D3D10/11 sobre Metal) y exporta `macdrv_functions`.
    case dxmt
    /// Trae DXVK-macOS (D3D10/11 sobre Vulkan/MoltenVK).
    case dxvk
    case wined3d
    /// Acepta `WINEDLLPATH_PREPEND` (parche de Barrica), necesario para elegir capa por proceso.
    case dllPathPrepend = "dllpath-prepend"
    case msync
}

/// Contenido de `barrica-engine.json`, en la raíz de cada motor.
public struct EngineManifest: Codable, Sendable, Hashable {
    public var schema: Int
    public var id: String
    public var name: String
    public var version: String
    public var wineVersion: String
    public var base: String?
    public var arch: String
    public var wow64: Bool
    public var wineBinary: String
    public var wineserverBinary: String
    public var features: [String]
    public var components: [String: String]
    public var minimumMacOS: String?

    public init(
        schema: Int = 1, id: String, name: String, version: String, wineVersion: String,
        base: String? = nil, arch: String = "x86_64", wow64: Bool, wineBinary: String,
        wineserverBinary: String = "bin/wineserver", features: [String] = [],
        components: [String: String] = [:], minimumMacOS: String? = nil
    ) {
        self.schema = schema
        self.id = id
        self.name = name
        self.version = version
        self.wineVersion = wineVersion
        self.base = base
        self.arch = arch
        self.wow64 = wow64
        self.wineBinary = wineBinary
        self.wineserverBinary = wineserverBinary
        self.features = features
        self.components = components
        self.minimumMacOS = minimumMacOS
    }

    public static let fileName = "barrica-engine.json"
}

/// Un motor instalado: una carpeta con `bin/wine`, `lib/wine/...` y su manifiesto.
public struct Engine: Sendable, Hashable, Identifiable {
    public let manifest: EngineManifest
    /// Carpeta del motor (la que contiene `bin` y `lib`).
    public let root: URL
    /// Registrado por referencia (por ejemplo, el Wine de Whisky): Barrica no lo borra al quitarlo.
    public let isExternal: Bool

    public init(manifest: EngineManifest, root: URL, isExternal: Bool) {
        self.manifest = manifest
        self.root = root
        self.isExternal = isExternal
    }

    public var id: String { manifest.id }
    public var wine: URL { root.appending(path: manifest.wineBinary) }
    public var wineserver: URL { root.appending(path: manifest.wineserverBinary) }
    public var libDirectory: URL { root.appending(path: "lib", directoryHint: .isDirectory) }

    public func supports(_ feature: EngineFeature) -> Bool {
        manifest.features.contains(feature.rawValue)
    }

    /// Carpeta de un componente empaquetado (`dxmt`, `dxvk`), si el motor lo trae.
    public func component(_ name: String) -> URL? {
        guard let relative = manifest.components[name] else { return nil }
        let url = root.appending(path: relative, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Los motores con wine-mono no muestran el diálogo de instalación al crear un prefijo.
    public var bundlesMono: Bool {
        let mono = root.appending(path: "share/wine/mono", directoryHint: .isDirectory)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: mono.path)) ?? []
        return contents.contains { $0.hasPrefix("wine-mono-") }
    }
}
