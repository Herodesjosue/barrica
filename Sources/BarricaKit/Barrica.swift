import Foundation

/// Punto de entrada de BarricaKit: une motores, botellas, biblioteca y D3DMetal.
public struct Barrica: Sendable {
    public let paths: BarricaPaths
    public let engines: EngineStore
    public let bottles: BottleStore
    public let library: GameLibrary
    public let gptk: GPTKStore
    public let compat: CompatStore

    public init(paths: BarricaPaths = .default) {
        self.paths = paths
        engines = EngineStore(paths: paths)
        bottles = BottleStore(paths: paths)
        library = GameLibrary(paths: paths)
        gptk = GPTKStore(paths: paths)
        compat = CompatStore(paths: paths)
    }

    public func runner(for bottle: Bottle) throws -> WineRunner {
        WineRunner(paths: paths, engine: try engines.engine(id: bottle.engineID), bottle: bottle, prefix: bottles.prefix(for: bottle))
    }

    /// Resuelve qué se va a ejecutar y con qué entorno, sin lanzar nada.
    public func plan(executable: URL, in bottle: Bottle, overrides: LaunchOverrides = LaunchOverrides()) throws -> (WineRunner, LaunchPlan) {
        let runner = try runner(for: bottle)
        let profile = compat.match(executable: executable)
        // Precedencia: botella < perfil automático de CompatDB < overrides manuales del juego.
        var base = bottle.launch
        if let profile {
            var profileOverrides = profile.launchOverrides
            // La capa gráfica del perfil se aplica solo cuando la botella está en modo automático;
            // LaunchPlanner la resuelve con fallback seguro si faltase D3DMetal.
            profileOverrides.graphics = nil
            base = profileOverrides.applied(to: base)
        }
        var settings = overrides.applied(to: base)
        // La sincronización es de la botella: un juego con otra distinta chocaría con el wineserver.
        settings.sync = bottle.launch.sync
        let plan = try LaunchPlanner.plan(
            engine: runner.engine,
            settings: settings,
            machine: PEFile.machine(of: executable),
            gptk: gptk.current(),
            compatProfile: profile
        )
        return (runner, plan)
    }

    public func executableURL(for game: Game) throws -> URL {
        let bottle = try bottles.bottle(matching: game.bottleID.uuidString)
        guard let url = WindowsPath.unixURL(for: game.executable, prefix: bottles.prefix(for: bottle)) else {
            throw BarricaError.unsupported("No sé resolver la ruta \(game.executable) (solo la unidad C: o rutas Unix).")
        }
        return url
    }

    /// Lanza un juego de la biblioteca y anota la fecha en `lastPlayed`.
    public func launch(_ game: Game) throws -> (WineProcess, LaunchPlan) {
        let bottle = try bottles.bottle(matching: game.bottleID.uuidString)
        let executable = try executableURL(for: game)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            throw BarricaError.unsupported("No existe \(executable.path).")
        }
        let (runner, plan) = try plan(executable: executable, in: bottle, overrides: game.overrides)
        let extraArgs = plan.extraArguments.filter { !game.arguments.contains($0) }
        let process = try runner.launch(
            executable: executable,
            arguments: extraArgs + game.arguments,
            plan: plan,
            logName: game.name,
            gptkRoot: gptk.current()?.root
        )
        // Solo si sigue en la biblioteca: una copia vieja no debe resucitar un juego borrado.
        if var current = try? library.game(matching: game.id.uuidString) {
            current.lastPlayed = Date()
            try? library.save(current)
        }
        return (process, plan)
    }

    /// Lanza un .exe suelto en una botella (instaladores, herramientas).
    public func run(executable: URL, in bottle: Bottle, arguments: [String] = [], overrides: LaunchOverrides = LaunchOverrides()) throws -> (WineProcess, LaunchPlan) {
        let (runner, plan) = try plan(executable: executable, in: bottle, overrides: overrides)
        let process = try runner.launch(
            executable: executable,
            arguments: arguments,
            plan: plan,
            logName: executable.deletingPathExtension().lastPathComponent,
            gptkRoot: gptk.current()?.root
        )
        return (process, plan)
    }

    /// Borra una botella y los juegos que apuntaban a ella.
    public func deleteBottle(_ bottle: Bottle) async throws {
        if let runner = try? runner(for: bottle) { try? await runner.killServer() }
        try library.removeGames(inBottle: bottle.id)
        try bottles.delete(bottle)
    }
}
