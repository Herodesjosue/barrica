import Foundation

/// Gestiona la base de datos de compatibilidad automática (`CompatDB`).
///
/// Prioridad de perfiles al resolver un ejecutable:
/// 1. `compatdb-user.json` (reglas locales del usuario en la carpeta de datos de Barrica)
/// 2. `compatdb.json` (catálogo descargado desde GitHub)
/// 3. Catálogo integrado en BarricaKit (funciona sin conexión)
public struct CompatStore: Sendable {
    public let paths: BarricaPaths

    public static let defaultRemoteURL = URL(
        string: "https://raw.githubusercontent.com/Herodesjosue/barrica/main/compatdb.json"
    )!

    public init(paths: BarricaPaths) {
        self.paths = paths
    }

    public var cachedCatalogURL: URL { paths.root.appending(path: "compatdb.json") }
    public var userCatalogURL: URL { paths.root.appending(path: "compatdb-user.json") }

    /// Devuelve todos los perfiles activos combinando usuario > remoto en caché > integrado.
    public func allProfiles() -> [CompatProfile] {
        var byID: [String: CompatProfile] = [:]
        for profile in Self.builtInCatalog.profiles { byID[profile.id] = profile }
        if let cached = loadCatalog(at: cachedCatalogURL) {
            for profile in cached.profiles { byID[profile.id] = profile }
        }
        if let user = loadCatalog(at: userCatalogURL) {
            for profile in user.profiles { byID[profile.id] = profile }
        }
        return byID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Busca el perfil que mejor coincide con un ejecutable concreto.
    public func match(executable url: URL) -> CompatProfile? {
        // Primero perfiles con `pathContains` (más específicos), luego coincidencia por nombre de .exe.
        let candidates = allProfiles().filter { $0.matches(executable: url) }
        return candidates.first(where: { !$0.pathContains.isEmpty }) ?? candidates.first
    }

    /// Descarga y valida la versión más reciente del catálogo desde una URL remota.
    @discardableResult
    public func update(from remoteURL: URL = defaultRemoteURL) async throws -> CompatCatalog {
        let (data, response) = try await URLSession.shared.data(from: remoteURL)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw BarricaError.unsupported("No se pudo descargar la base de compatibilidad (\(remoteURL.host ?? "servidor")).")
        }
        let catalog = try JSONDecoder().decode(CompatCatalog.self, from: data)
        guard catalog.schema == 1 else {
            throw BarricaError.unsupported("Versión de catálogo de compatibilidad no soportada (schema \(catalog.schema)).")
        }
        try paths.createDirectories()
        try JSONFile.write(catalog, to: cachedCatalogURL)
        return catalog
    }

    private func loadCatalog(at url: URL) -> CompatCatalog? {
        try? JSONFile.read(CompatCatalog.self, from: url)
    }

    /// Catálogo inicial integrado para que la configuración automática funcione sin conexión.
    public static let builtInCatalog = CompatCatalog(
        schema: 1,
        updatedAt: "2026-12-29",
        profiles: [
            CompatProfile(
                id: "steam",
                name: "Steam",
                executables: ["steam.exe"],
                rating: .verified,
                environment: ["BARRICA_EXTRA_ARGS": Steam.webhelperArguments],
                notes: ["Se inyecta el arreglo de ventana negra para la interfaz Chromium de Steam."]
            ),
            CompatProfile(
                id: "miside",
                name: "MiSide",
                executables: ["misidefull.exe", "miside.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                notes: ["Motor Unity (DirectX 11, 64 bits). D3DMetal ofrece el mejor rendimiento."]
            ),
            CompatProfile(
                id: "cyberpunk-2077",
                name: "Cyberpunk 2077",
                executables: ["cyberpunk2077.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                advertiseAVX: true,
                metalFX: true,
                notes: ["DirectX 12: usa D3DMetal, AVX2 y escalado DLSS → MetalFX automáticamente."]
            ),
            CompatProfile(
                id: "resident-evil-3",
                name: "Resident Evil 3",
                executables: ["re3.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                advertiseAVX: true,
                rayTracing: true,
                metalFX: true,
                notes: ["RE Engine (DX12): usa D3DMetal, AVX2, DXR y MetalFX. Requiere GStreamer para las cinemáticas."]
            ),
            CompatProfile(
                id: "resident-evil-2",
                name: "Resident Evil 2",
                executables: ["re2.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                advertiseAVX: true,
                rayTracing: true,
                metalFX: true,
                notes: ["RE Engine (DX12): usa D3DMetal, AVX2, DXR y MetalFX. Requiere GStreamer para las cinemáticas."]
            ),
            CompatProfile(
                id: "red-dead-redemption-2",
                name: "Red Dead Redemption 2",
                executables: ["rdr2.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["Requiere AVX y D3DMetal en macOS con Apple Silicon."]
            ),
            CompatProfile(
                id: "elden-ring",
                name: "Elden Ring",
                executables: ["eldenring.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                notes: ["DirectX 12 con D3DMetal. El modo online con Easy Anti-Cheat no funciona en Mac."]
            ),
            CompatProfile(
                id: "god-of-war",
                name: "God of War",
                executables: ["gow.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["Requiere AVX2 y D3DMetal."]
            ),
            CompatProfile(
                id: "god-of-war-ragnarok",
                name: "God of War Ragnarök",
                executables: ["gowr.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["DirectX 12: requiere D3DMetal y AVX2."]
            ),
            CompatProfile(
                id: "the-last-of-us-part-1",
                name: "The Last of Us Part I",
                executables: ["tlou-i.exe", "tlou-i-l.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["Requiere D3DMetal y AVX2; la compilación inicial de shaders puede tardar."]
            ),
            CompatProfile(
                id: "starfield",
                name: "Starfield",
                executables: ["starfield.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["DirectX 12: requiere D3DMetal y AVX2."]
            ),
            CompatProfile(
                id: "ghost-of-tsushima",
                name: "Ghost of Tsushima",
                executables: ["ghostoftsushima.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["DirectX 12 con D3DMetal y AVX2."]
            ),
            CompatProfile(
                id: "witcher-3",
                name: "The Witcher 3: Wild Hunt",
                executables: ["witcher3.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                notes: ["Funciona bien con D3DMetal tanto en modo DirectX 11 como DirectX 12."]
            ),
            CompatProfile(
                id: "baldurs-gate-3",
                name: "Baldur's Gate 3",
                executables: ["bg3.exe", "bg3_dx11.exe"],
                rating: .verified,
                graphics: .d3dmetal,
                notes: ["El ejecutable DirectX 11 suele ofrecer la mejor estabilidad con D3DMetal."]
            ),
            CompatProfile(
                id: "skyrim-se",
                name: "The Elder Scrolls V: Skyrim Special Edition",
                executables: ["skyrimse.exe", "skyrimselauncher.exe"],
                rating: .verified,
                graphics: .dxmt,
                dllOverrides: ["xaudio2_7": "n,b"],
                notes: ["DXMT ofrece gran fluidez en DirectX 11 y se aplica el arreglo de audio xaudio2_7."]
            ),
            CompatProfile(
                id: "fallout-4",
                name: "Fallout 4",
                executables: ["fallout4.exe", "fallout4launcher.exe"],
                rating: .verified,
                graphics: .dxmt,
                dllOverrides: ["xaudio2_7": "n,b"],
                notes: ["Usa DXMT y el override de xaudio2_7 para evitar cortes de audio."]
            ),
            CompatProfile(
                id: "gta-v",
                name: "Grand Theft Auto V",
                executables: ["gta5.exe", "playgtav.exe"],
                rating: .playable,
                graphics: .dxmt,
                notes: ["Modo historia jugable con DXMT. GTA Online usa BattlEye y no funciona en Mac."]
            ),
            CompatProfile(
                id: "hogwarts-legacy",
                name: "Hogwarts Legacy",
                executables: ["hogwartslegacy.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                advertiseAVX: true,
                notes: ["DirectX 12: usa D3DMetal y AVX2."]
            ),
            CompatProfile(
                id: "palworld",
                name: "Palworld",
                executables: ["palworld-win64-shipping.exe"],
                rating: .playable,
                graphics: .d3dmetal,
                notes: ["Unreal Engine: D3DMetal ofrece mejor compatibilidad."]
            ),
            CompatProfile(
                id: "hades",
                name: "Hades / Hades II",
                executables: ["hades.exe", "hades2.exe"],
                rating: .verified,
                graphics: .dxmt,
                notes: ["DirectX 11 ligero: excelente rendimiento con DXMT."]
            ),
            CompatProfile(
                id: "hollow-knight",
                name: "Hollow Knight",
                executables: ["hollow_knight.exe"],
                rating: .verified,
                graphics: .dxmt
            ),
            CompatProfile(
                id: "notepad-plusplus",
                name: "Notepad++",
                executables: ["notepad++.exe"],
                rating: .verified,
                graphics: .wined3d,
                notes: ["Aplicación de escritorio GDI: WineD3D es ligero y suficiente."]
            ),
            CompatProfile(
                id: "valorant",
                name: "VALORANT",
                executables: ["valorant-win64-shipping.exe", "valorant.exe"],
                rating: .unsupported,
                notes: ["Usa Riot Vanguard (anti-cheat de kernel), incompatible con Wine en macOS."]
            ),
            CompatProfile(
                id: "fortnite",
                name: "Fortnite",
                executables: ["fortniteclient-win64-shipping.exe"],
                rating: .unsupported,
                notes: ["Usa Easy Anti-Cheat / BattlEye de kernel, incompatible con Wine en macOS."]
            ),
            CompatProfile(
                id: "league-of-legends",
                name: "League of Legends",
                executables: ["league of legends.exe", "leagueclient.exe"],
                rating: .unsupported,
                notes: ["Usa Riot Vanguard (anti-cheat de kernel), incompatible con Wine en macOS."]
            ),
            CompatProfile(
                id: "apex-legends",
                name: "Apex Legends",
                executables: ["r5apex.exe", "r5apex_dx12.exe"],
                rating: .unsupported,
                notes: ["Usa Easy Anti-Cheat de kernel, incompatible con Wine en macOS."]
            ),
        ]
    )
}
