import Foundation

/// Catálogo y ejecutor de recetas de instalación (dependencias, tiendas y ajustes de botella).
public enum RecipeCatalog {
    public static let all: [Recipe] = [
        Recipe(
            id: "vcrun2022-x64",
            name: "Visual C++ 2015–2022 (64 bits)",
            summary: "Librerías oficiales de Microsoft necesarias para la mayoría de juegos modernos de 64 bits.",
            category: .runtime,
            symbol: "shippingbox.and.arrow.backward",
            actions: [
                .downloadAndRun(
                    url: URL(string: "https://aka.ms/vs/17/release/vc_redist.x64.exe")!,
                    fileName: "vc_redist.x64.exe",
                    arguments: ["/install", "/quiet", "/norestart"]
                ),
                .dllOverride(dll: "vcruntime140", mode: "n,b"),
                .dllOverride(dll: "vcruntime140_1", mode: "n,b"),
                .dllOverride(dll: "msvcp140", mode: "n,b"),
            ]
        ),
        Recipe(
            id: "vcrun2022-x86",
            name: "Visual C++ 2015–2022 (32 bits)",
            summary: "Librerías de Microsoft para juegos o instaladores antiguos de 32 bits.",
            category: .runtime,
            symbol: "shippingbox.and.arrow.backward",
            actions: [
                .downloadAndRun(
                    url: URL(string: "https://aka.ms/vs/17/release/vc_redist.x86.exe")!,
                    fileName: "vc_redist.x86.exe",
                    arguments: ["/install", "/quiet", "/norestart"]
                ),
            ]
        ),
        Recipe(
            id: "dxwebsetup",
            name: "DirectX End-User Runtime",
            summary: "Instala librerías heredadas de DirectX 9/10/11 (d3dx9, xinput, xaudio, d3dcompiler).",
            category: .runtime,
            symbol: "cube.transparent",
            actions: [
                .downloadAndRun(
                    url: URL(string: "https://download.microsoft.com/download/1/7/1/1718CCC4-6315-4D8E-9543-8E28A4E18C4C/dxwebsetup.exe")!,
                    fileName: "dxwebsetup.exe",
                    arguments: ["/Q"]
                ),
            ]
        ),
        Recipe(
            id: "steam",
            name: "Steam para Windows",
            summary: "Instala Steam con el parche automático de ventana negra y lo añade a tu Biblioteca.",
            category: .store,
            symbol: "gamecontroller.fill",
            actions: [.installSteam]
        ),
        Recipe(
            id: "epic-launcher",
            name: "Epic Games Launcher",
            summary: "Instala el cliente oficial de Epic Games dentro de la botella.",
            category: .store,
            symbol: "bag.fill",
            actions: [
                .downloadAndRun(
                    url: URL(string: "https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncherInstaller.msi")!,
                    fileName: "EpicGamesLauncherInstaller.msi",
                    arguments: ["/qn", "/norestart"]
                ),
            ]
        ),
        Recipe(
            id: "font-smoothing",
            name: "Suavizado de fuentes (ClearType)",
            summary: "Mejora la nitidez de los textos en aplicaciones de Windows sobre pantallas Retina.",
            category: .tweaks,
            symbol: "textformat.alt",
            actions: [
                .registryString(key: #"HKCU\Control Panel\Desktop"#, value: "FontSmoothing", data: "2"),
                .registryDword(key: #"HKCU\Control Panel\Desktop"#, value: "FontSmoothingType", data: 2),
                .registryDword(key: #"HKCU\Control Panel\Desktop"#, value: "FontSmoothingOrientation", data: 1),
                .registryDword(key: #"HKCU\Control Panel\Desktop"#, value: "FontSmoothingGamma", data: 1400),
            ]
        ),
        Recipe(
            id: "win-dark-mode",
            name: "Modo oscuro en apps de Windows",
            summary: "Activa el tema oscuro del sistema dentro de la botella para aplicaciones compatibles.",
            category: .tweaks,
            symbol: "moon.stars.fill",
            actions: [
                .registryDword(
                    key: #"HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"#,
                    value: "AppsUseLightTheme",
                    data: 0
                ),
                .registryDword(
                    key: #"HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"#,
                    value: "SystemUsesLightTheme",
                    data: 0
                ),
            ]
        ),
    ]

    public static func recipe(id: String) -> Recipe? {
        all.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }
}

/// Ejecuta una `Recipe` sobre una botella concreta y registra que quedó instalada.
public enum RecipeRunner {
    public static func install(
        _ recipe: Recipe,
        in bottle: Bottle,
        barrica: Barrica,
        log: @Sendable (String) -> Void = { _ in }
    ) async throws -> Bottle {
        var updatedBottle = bottle
        let runner = try barrica.runner(for: updatedBottle)
        try barrica.paths.createDirectories()

        for action in recipe.actions {
            switch action {
            case .downloadAndRun(let url, let fileName, let arguments, let sha256, let graphics):
                let safeName = PathSafety.sanitizeFileName(fileName)
                let cached = barrica.paths.downloads.appending(path: safeName)
                if !FileManager.default.fileExists(atPath: cached.path) {
                    log("Descargando \(safeName)…")
                    let (tempURL, response) = try await URLSession.shared.download(from: url)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        throw BarricaError.unsupported("No se pudo descargar \(safeName) desde \(url.host ?? "el servidor").")
                    }
                    try? FileManager.default.removeItem(at: cached)
                    try FileManager.default.moveItem(at: tempURL, to: cached)
                }
                if let sha256 {
                    try Checksum.verify(cached, sha256: sha256)
                }
                log("Instalando \(recipe.name)…")
                let status: Int32
                if cached.pathExtension.lowercased() == "msi" {
                    let result = try await runner.run(msiArguments(for: cached, extra: arguments))
                    status = result.status
                } else {
                    let (process, _) = try barrica.run(
                        executable: cached,
                        in: updatedBottle,
                        arguments: arguments,
                        overrides: LaunchOverrides(graphics: graphics)
                    )
                    status = await process.waitUntilExit()
                }
                // 0 = éxito, 3010 = éxito con reinicio pendiente (habitual en vc_redist / msiexec)
                guard status == 0 || status == 3010 else {
                    throw BarricaError.commandFailed(safeName, status: status, output: "Código de salida \(status)")
                }
                try await runner.waitForServer()

            case .registryString(let key, let value, let data):
                try await Registry.set(key, value: value, string: data, using: runner)

            case .registryDword(let key, let value, let data):
                try await Registry.set(key, value: value, dword: data, using: runner)

            case .dllOverride(let dll, let mode):
                updatedBottle.launch.dllOverrides[dll] = mode

            case .installSteam:
                try await Steam.install(in: updatedBottle, barrica: barrica, log: log)
            }
        }

        if !updatedBottle.installedRecipes.contains(recipe.id) {
            updatedBottle.installedRecipes.append(recipe.id)
        }
        try barrica.bottles.save(updatedBottle)
        log("\(recipe.name) instalado.")
        return updatedBottle
    }

    static func msiArguments(for installer: URL, extra: [String]) -> [String] {
        ["msiexec", "/i", installer.path] + extra
    }
}
