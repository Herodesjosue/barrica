import Foundation

/// Instala Steam para Windows en una botella con los arreglos conocidos para macOS.
public enum Steam {
    public static let installerURL = URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!
    static let candidates = [#"C:\Program Files (x86)\Steam\steam.exe"#, #"C:\Program Files\Steam\steam.exe"#]

    /// Descarga SteamSetup.exe, lo instala en silencio y deja Steam configurado en la biblioteca.
    @discardableResult
    public static func install(in bottle: Bottle, barrica: Barrica, log: @Sendable (String) -> Void = { _ in }) async throws -> Game {
        try barrica.paths.createDirectories()
        let installer = barrica.paths.downloads.appending(path: "SteamSetup.exe")
        log("Descargando SteamSetup.exe…")
        let (temporary, response) = try await URLSession.shared.download(from: installerURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw BarricaError.unsupported("No se pudo descargar SteamSetup.exe.")
        }
        try? FileManager.default.removeItem(at: installer)
        try FileManager.default.moveItem(at: temporary, to: installer)

        log("Instalando Steam en «\(bottle.name)»…")
        let (process, _) = try barrica.run(
            executable: installer, in: bottle, arguments: ["/S"], overrides: LaunchOverrides(graphics: .wined3d)
        )
        let status = await process.waitUntilExit()
        guard status == 0 else {
            throw BarricaError.commandFailed("SteamSetup.exe /S", status: status, output: (try? String(contentsOf: process.logURL, encoding: .utf8)) ?? "")
        }
        let game = try await configure(in: bottle, barrica: barrica)
        log("Steam instalado.")
        return game
    }

    /// Argumentos que el motor (parche 0002) añade al webhelper de Steam.
    public static let webhelperArguments = "steamwebhelper.exe=--in-process-gpu"

    /// Deja un Steam ya instalado (a mano o con `install`) listo para usar y en la biblioteca.
    ///
    /// La interfaz de Steam (steamwebhelper, Chromium) se compone en un proceso GPU aparte que
    /// pinta en una ventana de otro proceso, y Wine en macOS no muestra esa presentación entre
    /// procesos: la ventana sale negra con DXMT, D3DMetal o WineD3D, con GPU o sin ella. El arreglo:
    /// `--in-process-gpu` (lo inyecta el motor vía `BARRICA_EXTRA_ARGS`, porque Steam no deja
    /// pasar esa opción) y `GPUAccelWebViewsV3=0` para que la interfaz se dibuje por software. Los
    /// juegos lanzados desde Steam heredan el entorno y siguen usando la capa de la botella.
    /// Comprobado con el motor 26.3.0-1 en un M4 con macOS 27.0.1.
    @discardableResult
    public static func configure(in bottle: Bottle, barrica: Barrica) async throws -> Game {
        let prefix = barrica.bottles.prefix(for: bottle)
        guard let executable = candidates.first(where: {
            WindowsPath.unixURL(for: $0, prefix: prefix).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        }) else {
            throw BarricaError.unsupported("No encuentro steam.exe en «\(bottle.name)». Instálalo primero.")
        }
        let runner = try barrica.runner(for: bottle)
        try await Registry.set(#"HKCU\Software\Valve\Steam"#, value: "GPUAccelWebViewsV3", dword: 0, using: runner)
        try await runner.waitForServer()

        var game = try barrica.library.list().first(where: {
            $0.bottleID == bottle.id && $0.executable.lowercased().hasSuffix("steam.exe")
        }) ?? Game(name: "Steam", bottleID: bottle.id, executable: executable)
        game.overrides.environment["BARRICA_EXTRA_ARGS"] = webhelperArguments
        try barrica.library.save(game)
        return game
    }
}
