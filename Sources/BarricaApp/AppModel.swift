import AppKit
import BarricaKit
import Foundation
import Observation

/// Un juego en marcha y su salida reciente.
@MainActor
@Observable
final class RunningGame {
    let process: WineProcess
    let plan: LaunchPlan
    var lines: [String] = []

    init(process: WineProcess, plan: LaunchPlan) {
        self.process = process
        self.plan = plan
    }
}

@MainActor
@Observable
final class AppModel {
    let barrica = Barrica()

    var engines: [Engine] = []
    var bottles: [Bottle] = []
    var games: [Game] = []
    var gptkInstalls: [GPTKInstall] = []
    var gptkLicenseAccepted = false
    var running: [UUID: RunningGame] = [:]
    var liveProcesses: [LiveWineProcess] = []
    var icons: [UUID: NSImage] = [:]
    var compatProfiles: [UUID: CompatProfile] = [:]
    var remoteEngines: [RemoteEngineRelease] = []
    var loadingRemoteEngines = false
    var availableUpdate: AppUpdateRelease?
    let hardware = AppleSiliconInfo.current()
    var shaderCache = ShaderCacheSummary(totalBytes: 0, itemCount: 0)
    private var iconURLs: [UUID: URL] = [:]

    /// Operaciones largas en curso (crear botella, instalar Steam…); se muestra la última.
    var activities: [String] = []
    var activity: String? { activities.last }
    var errorMessage: String?

    init() {
        ResourceLimits.raiseOpenFileLimit()
        reload()
        checkForUpdates(silent: true)
        startProcessMonitor()
    }

    private func startProcessMonitor() {
        Task { [weak self] in
            while let self {
                await self.refreshLiveProcesses()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func refreshLiveProcesses() async {
        let currentBottles = bottles
        let currentPaths = barrica.paths
        let found = await Task.detached(priority: .utility) {
            WineProcessMonitor.activeProcesses(for: currentBottles, paths: currentPaths)
        }.value
        if found != liveProcesses {
            liveProcesses = found
        }
    }

    func liveProcesses(for game: Game) -> [LiveWineProcess] {
        let exeURL = try? barrica.executableURL(for: game)
        return liveProcesses.filter { WineProcessMonitor.matches(game: game, executableURL: exeURL, process: $0) }
    }

    func isRunning(_ game: Game) -> Bool {
        running[game.id] != nil || !liveProcesses(for: game).isEmpty
    }

    func processes(in bottle: Bottle) -> [LiveWineProcess] {
        liveProcesses.filter { $0.bottleID == bottle.id }
    }

    func userProcesses(in bottle: Bottle) -> [LiveWineProcess] {
        liveProcesses.filter { $0.bottleID == bottle.id && !$0.isSystemService }
    }

    func terminateProcess(_ process: LiveWineProcess, force: Bool = false) {
        WineProcessMonitor.terminate(pid: process.pid, force: force)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            await refreshLiveProcesses()
        }
    }

    func reload() {
        engines = (try? barrica.engines.list()) ?? []
        bottles = (try? barrica.bottles.list()) ?? []
        games = ((try? barrica.library.list()) ?? []).sorted {
            ($0.lastPlayed ?? .distantPast, $1.name) > ($1.lastPlayed ?? .distantPast, $0.name)
        }
        gptkInstalls = barrica.gptk.list()
        gptkLicenseAccepted = barrica.gptk.licenseAccepted
        refreshCompatProfiles()
        refreshIcons()
        refreshShaderCache()
    }

    func refreshShaderCache() {
        let prefixes = bottles.map { barrica.bottles.prefix(for: $0) }
        Task {
            let summary = await Task.detached(priority: .utility) {
                ShaderCacheManager.inspect(bottlePrefixes: prefixes)
            }.value
            self.shaderCache = summary
        }
    }

    func clearShaderCache() {
        let prefixes = bottles.map { barrica.bottles.prefix(for: $0) }
        perform("Limpiando caché de shaders…") {
            _ = await Task.detached(priority: .utility) {
                ShaderCacheManager.clear(bottlePrefixes: prefixes)
            }.value
        }
    }

    func compatProfile(for game: Game) -> CompatProfile? {
        compatProfiles[game.id]
    }

    func compatProfile(for executable: URL) -> CompatProfile? {
        barrica.compat.match(executable: executable)
    }

    func updateCompatDB() {
        perform("Actualizando base de compatibilidad…") { [barrica] in
            _ = try await barrica.compat.update()
        }
    }

    private func refreshCompatProfiles() {
        var resolved: [UUID: CompatProfile] = [:]
        for game in games {
            if let url = try? barrica.executableURL(for: game),
               let profile = barrica.compat.match(executable: url) {
                resolved[game.id] = profile
            }
        }
        compatProfiles = resolved
    }

    func icon(for game: Game) -> NSImage? {
        icons[game.id]
    }

    static func extractIcon(from url: URL) -> NSImage? {
        guard let icoData = PEIconExtractor.extractICOData(from: url) else { return nil }
        return decodeBestIcon(from: icoData)
    }

    private static func decodeBestIcon(from icoData: Data) -> NSImage? {
        guard let image = NSImage(data: icoData) else { return nil }
        if let bestRep = image.representations.max(by: {
            ($0.pixelsWide * $0.pixelsHigh) < ($1.pixelsWide * $1.pixelsHigh)
        }), bestRep.pixelsWide > 0, bestRep.pixelsHigh > 0 {
            let best = NSImage(size: NSSize(width: bestRep.pixelsWide, height: bestRep.pixelsHigh))
            best.addRepresentation(bestRep)
            return best
        }
        return image
    }

    private func refreshIcons() {
        let validIDs = Set(games.map(\.id))
        icons = icons.filter { validIDs.contains($0.key) }
        iconURLs = iconURLs.filter { validIDs.contains($0.key) }

        var toLoad: [(UUID, URL)] = []
        for game in games {
            guard let url = try? barrica.executableURL(for: game) else { continue }
            if iconURLs[game.id] != url {
                iconURLs[game.id] = url
                toLoad.append((game.id, url))
            }
        }
        guard !toLoad.isEmpty else { return }

        Task {
            for (gameID, url) in toLoad {
                let icoData: Data? = await Task.detached(priority: .utility) {
                    PEIconExtractor.extractICOData(from: url)
                }.value
                if let icoData,
                   self.iconURLs[gameID] == url,
                   let image = Self.decodeBestIcon(from: icoData) {
                    self.icons[gameID] = image
                }
            }
        }
    }

    func bottle(for game: Game) -> Bottle? { bottles.first { $0.id == game.bottleID } }

    func engine(for bottle: Bottle) -> Engine? { engines.first { $0.id == bottle.engineID } }

    /// Ejecuta una operación mostrando su progreso y recogiendo el error, si lo hay.
    private func perform(_ description: String, _ work: @escaping @MainActor () async throws -> Void) {
        activities.append(description)
        Task {
            do {
                try await work()
            } catch {
                errorMessage = error.localizedDescription
            }
            if let index = activities.firstIndex(of: description) { activities.remove(at: index) }
            reload()
        }
    }

    // MARK: Juegos

    func play(_ game: Game) {
        guard running[game.id] == nil else { return }
        do {
            let (process, plan) = try barrica.launch(game)
            let session = RunningGame(process: process, plan: plan)
            session.lines = plan.notes.map { "Aviso: \($0)" } + ["Capa gráfica: \(plan.backend.displayName)"]
            running[game.id] = session
            Task {
                for await line in process.lines {
                    session.lines.append(line)
                    if session.lines.count > 3000 { session.lines.removeFirst(500) }
                }
                _ = await process.waitUntilExit()
                running[game.id] = nil
                reload()
            }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stop(_ game: Game, force: Bool = false) {
        let live = liveProcesses(for: game)
        if let session = running[game.id] {
            if force {
                WineProcessMonitor.terminate(pid: session.process.processIdentifier, force: true)
            } else {
                session.process.terminate()
            }
        }
        for proc in live {
            WineProcessMonitor.terminate(pid: proc.pid, force: force)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            await refreshLiveProcesses()
        }
    }

    func addGame(name: String, executable: URL, bottle: Bottle) {
        let game = Game(name: name, bottleID: bottle.id, executable: executable.path)
        do {
            try barrica.library.save(game)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save(_ game: Game) {
        do {
            try barrica.library.save(game)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ game: Game) {
        do {
            try barrica.library.remove(game)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func latestLog(for game: Game) -> String {
        if let session = running[game.id] { return session.lines.joined(separator: "\n") }
        let folder = barrica.paths.logs.appending(path: game.bottleID.uuidString, directoryHint: .isDirectory)
        let safeName = PathSafety.sanitizeFileName(game.name)
        let logs = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix("-\(safeName).log") }
            .sorted()
        guard let last = logs.last else { return "Todavía no hay logs de este juego." }
        return (try? String(contentsOf: folder.appending(path: last), encoding: .utf8)) ?? ""
    }

    // MARK: Botellas

    func createBottle(name: String, engine: Engine, windows: WindowsVersion, retina: Bool) {
        perform("Creando la botella «\(name)»…") { [barrica] in
            try await barrica.bottles.create(name: name, engine: engine, windowsVersion: windows, retinaMode: retina)
        }
    }

    func save(_ bottle: Bottle, previous: Bottle) {
        perform("Guardando «\(bottle.name)»…") { [barrica] in
            // Con otra sincronización, los procesos nuevos no coincidirían con el wineserver vivo.
            if bottle.launch.sync != previous.launch.sync { try await barrica.runner(for: previous).killServer() }
            let runner = try barrica.runner(for: bottle)
            if bottle.retinaMode != previous.retinaMode { try await runner.apply(retinaMode: bottle.retinaMode) }
            if bottle.windowsVersion != previous.windowsVersion { try await runner.apply(windowsVersion: bottle.windowsVersion) }
            if bottle.isolateHostDrive != previous.isolateHostDrive { try runner.apply(isolateHostDrive: bottle.isolateHostDrive) }
            if bottle.launch.metalFX && !previous.launch.metalFX {
                try await runner.applyMetalFXSupport(gptk: barrica.gptk.current())
            }
            try barrica.bottles.save(bottle)
        }
    }

    func hasRunningGames(in bottle: Bottle) -> Bool {
        games.contains { $0.bottleID == bottle.id && running[$0.id] != nil }
            || !userProcesses(in: bottle).isEmpty
    }

    func delete(_ bottle: Bottle) {
        perform("Borrando «\(bottle.name)»…") { [barrica] in
            try await barrica.deleteBottle(bottle)
        }
    }

    func kill(_ bottle: Bottle) {
        perform("Cerrando los procesos de «\(bottle.name)»…") { [barrica] in
            try await barrica.runner(for: bottle).killServer()
        }
    }

    func openDriveC(_ bottle: Bottle) {
        NSWorkspace.shared.open(barrica.bottles.driveC(for: bottle))
    }

    /// Herramientas de Wine con ventana propia: winecfg, regedit, taskmgr, explorer…
    func runTool(_ tool: String, in bottle: Bottle) {
        Task {
            do {
                let runner = try barrica.runner(for: bottle)
                _ = try await Shell.run(runner.engine.wine, [tool], environment: runner.environment(), currentDirectory: runner.prefix)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Ejecuta un .exe suelto (instaladores) y espera a que termine.
    func runInstaller(_ executable: URL, in bottle: Bottle) {
        perform("Ejecutando \(executable.lastPathComponent)…") { [barrica] in
            let (process, _) = try barrica.run(executable: executable, in: bottle)
            _ = await process.waitUntilExit()
        }
    }

    /// Para un Steam instalado a mano: cierra la botella y aplica el arreglo de la ventana negra.
    func fixSteam(in bottle: Bottle) {
        perform("Configurando Steam en «\(bottle.name)»…") { [barrica] in
            try await barrica.runner(for: bottle).killServer()
            try await Steam.configure(in: bottle, barrica: barrica)
        }
    }

    func installSteam(in bottle: Bottle) {
        perform("Instalando Steam en «\(bottle.name)»…") { [barrica] in
            try await Steam.install(in: bottle, barrica: barrica)
        }
    }

    func installRecipe(_ recipe: Recipe, in bottle: Bottle) {
        perform("Instalando \(recipe.name) en «\(bottle.name)»…") { [barrica] in
            _ = try await RecipeRunner.install(recipe, in: bottle, barrica: barrica)
        }
    }

    func cloneBottle(_ bottle: Bottle) {
        perform("Clonando «\(bottle.name)»…") { [barrica] in
            try await barrica.runner(for: bottle).killServer()
            _ = try barrica.bottles.clone(bottle, newName: "\(bottle.name) (copia)")
        }
    }

    func exportBottle(_ bottle: Bottle, to url: URL) {
        perform("Exportando «\(bottle.name)»…") { [barrica] in
            try await barrica.runner(for: bottle).killServer()
            try await barrica.bottles.exportArchive(of: bottle, to: url)
        }
    }

    func importBottle(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        perform("Importando botella…") { [barrica] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            _ = try await barrica.bottles.importArchive(from: url)
        }
    }

    func scanGames(in bottle: Bottle) -> [DiscoveredExecutable] {
        BottleScanner.scan(bottle: bottle, barrica: barrica)
    }

    func addDiscoveredGame(_ item: DiscoveredExecutable, in bottle: Bottle) {
        let game = Game(name: item.name, bottleID: bottle.id, executable: item.windowsPath)
        do {
            try barrica.library.save(game)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func checkForUpdates(silent: Bool = false) {
        Task {
            do {
                availableUpdate = try await AppUpdateClient.checkLatest()
                if !silent && availableUpdate == nil {
                    errorMessage = "Ya tienes la versión más reciente de Barrica (\(AppUpdateClient.currentVersion))."
                }
            } catch {
                if !silent { errorMessage = error.localizedDescription }
            }
        }
    }

    // MARK: Motores y D3DMetal

    func installEngine(from url: URL) {
        perform("Instalando el motor…") { [barrica] in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                try await barrica.engines.install(folder: url)
            } else {
                try await barrica.engines.install(archive: url)
            }
        }
    }

    func loadRemoteEngines() {
        guard !loadingRemoteEngines else { return }
        loadingRemoteEngines = true
        Task {
            defer { loadingRemoteEngines = false }
            do {
                remoteEngines = try await EngineReleaseClient.listAvailable()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func downloadEngine(_ release: RemoteEngineRelease) {
        perform("Descargando \(release.id) (\(release.formattedSize))…") { [barrica] in
            _ = try await EngineReleaseClient.downloadAndInstall(release, barrica: barrica)
        }
    }

    func registerEngine(at url: URL) {
        perform("Registrando el Wine de \(url.lastPathComponent)…") { [barrica] in
            try await barrica.engines.registerExternal(root: url)
        }
    }

    func removeEngine(_ engine: Engine) {
        do {
            try barrica.engines.remove(id: engine.id)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptGPTKLicense() {
        do {
            try barrica.gptk.acceptLicense()
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importGPTK(from url: URL) {
        // Sin sandbox no hace falta, pero no estorba: garantiza el acceso al archivo elegido.
        let scoped = url.startAccessingSecurityScopedResource()
        perform("Importando D3DMetal…") { [barrica] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try await barrica.gptk.importGPTK(from: url)
        }
    }
}
