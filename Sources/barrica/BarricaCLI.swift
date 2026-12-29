import ArgumentParser
import BarricaKit
import Foundation

@main
struct BarricaCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "barrica",
        abstract: "Lanzador de juegos de Windows para Mac con Apple Silicon, sobre Wine.",
        subcommands: [
            Doctor.self, EngineCommand.self, BottleCommand.self, GPTKCommand.self,
            GameCommand.self, Play.self, Run.self, WineCommand.self, SteamCommand.self,
            CompatCommand.self, RecipeCommand.self, PSCommand.self, UpdateCheckCommand.self,
        ]
    )
}

// MARK: - Utilidades

let barrica = Barrica()

func printPlan(_ plan: LaunchPlan) {
    if let profile = plan.matchedProfile { print("Perfil automático: \(profile)") }
    print("Capa gráfica: \(plan.backend.displayName)")
    for note in plan.notes { print("Aviso: \(note)") }
    for (key, value) in plan.environment.sorted(by: { $0.key < $1.key }) { print("  \(key)=\(value)") }
}

/// Reenvía la salida de Wine a la terminal y devuelve el código de salida.
func follow(_ process: WineProcess, quiet: Bool) async -> Int32 {
    print("Log: \(process.logURL.path)")
    if !quiet {
        for await line in process.lines { print(line) }
    }
    return await process.waitUntilExit()
}

/// Rutas relativas a absolutas (respecto al directorio actual); C:\… y rutas Unix absolutas tal cual.
func absoluteExecutablePath(_ path: String) -> String {
    let isDrive = path.count >= 2 && path.dropFirst().first == ":"
    return path.hasPrefix("/") || isDrive ? path : URL(fileURLWithPath: path).path
}

func parseEnvironment(_ pairs: [String]) throws -> [String: String] {
    var environment: [String: String] = [:]
    for pair in pairs {
        guard let equals = pair.firstIndex(of: "=") else {
            throw ValidationError("«\(pair)» no tiene la forma CLAVE=VALOR")
        }
        environment[String(pair[..<equals])] = String(pair[pair.index(after: equals)...])
    }
    return environment
}

extension GraphicsBackend: ExpressibleByArgument {}
extension SyncMode: ExpressibleByArgument {}
extension WindowsVersion: ExpressibleByArgument {}

// MARK: - doctor

struct Doctor: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Revisa Rosetta, motores, D3DMetal y límites del sistema.")

    func run() async throws {
        let rosetta = (try? await Shell.run(URL(fileURLWithPath: "/usr/bin/arch"), ["-x86_64", "/usr/bin/true"]))?.succeeded ?? false
        print("Rosetta 2: \(rosetta ? "instalado" : "NO instalado (softwareupdate --install-rosetta --agree-to-license)")")
        let hw = AppleSiliconInfo.current()
        print("Hardware: \(hw.chipName) · \(hw.memoryGB) GB UMA (\(hw.performanceCores)P+\(hw.efficiencyCores)E) · Ray Tracing: \(hw.supportsHardwareRayTracing ? "sí" : "no")")
        let version = ProcessInfo.processInfo.operatingSystemVersion
        print("macOS: \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")
        if version.majorVersion >= 28 {
            print("Aviso: desde macOS 28 Rosetta solo se mantiene para juegos antiguos; los motores x86_64 pueden dejar de funcionar.")
        }
        print("Archivos abiertos (límite tras subirlo): \(ResourceLimits.raiseOpenFileLimit())")
        let engines = (try? barrica.engines.list()) ?? []
        print("Motores: \(engines.isEmpty ? "ninguno (barrica engine install …)" : engines.map(\.id).joined(separator: ", "))")
        let gptk = barrica.gptk
        if let current = gptk.current() {
            print("D3DMetal: \(current.version)")
        } else {
            print("D3DMetal: \(gptk.licenseAccepted ? "no importado" : "no importado (licencia sin aceptar)") — \(GPTKStore.downloadPage.absoluteString)")
        }
        let prefixes = ((try? barrica.bottles.list()) ?? []).map { barrica.bottles.prefix(for: $0) }
        let cache = ShaderCacheManager.inspect(bottlePrefixes: prefixes)
        print("Caché de shaders: \(cache.formattedSize)")
        print("Datos: \(barrica.paths.root.path)")
        print("Logs: \(barrica.paths.logs.path)")
    }
}

// MARK: - engine

struct EngineCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "engine", abstract: "Motores de Wine.",
        subcommands: [List.self, Available.self, Download.self, Install.self, Register.self, Remove.self]
    )

    struct Available: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Lista los motores precompilados en GitHub Releases.")
        func run() async throws {
            let releases = try await EngineReleaseClient.listAvailable()
            if releases.isEmpty {
                print("No hay motores publicados todavía en GitHub Releases.")
                return
            }
            for release in releases {
                let verified = release.sha256URL != nil ? " [SHA-256]" : ""
                print("\(release.id)  (\(release.formattedSize))\(verified)  tag: \(release.tag)")
            }
        }
    }

    struct Download: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Descarga, verifica SHA-256 e instala un motor desde GitHub Releases.")
        @Argument(help: "ID del motor (opcional; por defecto el más reciente).") var id: String?
        func run() async throws {
            let releases = try await EngineReleaseClient.listAvailable()
            let chosen: RemoteEngineRelease?
            if let id {
                chosen = releases.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
            } else {
                chosen = releases.first
            }
            guard let target = chosen else {
                throw ValidationError(id.map { "No encontré el motor «\($0)» en GitHub Releases." } ?? "No hay motores publicados en GitHub Releases.")
            }
            let engine = try await EngineReleaseClient.downloadAndInstall(target, barrica: barrica) { print($0) }
            print("Instalado \(engine.id) en \(engine.root.path)")
        }
    }

    struct List: AsyncParsableCommand {
        func run() async throws {
            for engine in try barrica.engines.list() {
                let kind = engine.isExternal ? "externo" : "instalado"
                print("\(engine.id)  [\(kind)]  \(engine.manifest.wineVersion)")
                print("    \(engine.root.path)")
                if !engine.manifest.features.isEmpty {
                    print("    capacidades: \(engine.manifest.features.joined(separator: ", "))")
                }
            }
        }
    }

    struct Install: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Instala un motor desde un .tar.xz o desde una carpeta.")
        @Argument(help: "Archivo barrica-wine-*.tar.xz o carpeta del motor.") var source: String
        @Option(help: "SHA-256 esperado del archivo.") var sha256: String?

        func run() async throws {
            let url = URL(fileURLWithPath: source)
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            let engine = isDirectory.boolValue
                ? try await barrica.engines.install(folder: url)
                : try await barrica.engines.install(archive: url, sha256: sha256)
            print("Instalado \(engine.id) en \(engine.root.path)")
        }
    }

    struct Register: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Registra por referencia un Wine ya instalado (p. ej. el de Whisky).")
        @Argument(help: "Carpeta que contiene bin/wine o bin/wine64.") var path: String
        @Option(help: "Nombre visible.") var name: String?

        func run() async throws {
            let engine = try await barrica.engines.registerExternal(root: URL(fileURLWithPath: path), name: name)
            print("Registrado \(engine.id): \(engine.manifest.wineVersion)")
        }
    }

    struct Remove: AsyncParsableCommand {
        @Argument var id: String
        func run() async throws {
            try barrica.engines.remove(id: id)
            print("Quitado \(id)")
        }
    }
}

// MARK: - bottle

struct BottleCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "bottle", abstract: "Botellas (prefijos de Wine).",
        subcommands: [List.self, Create.self, Set.self, Delete.self, Kill.self, Open.self]
    )

    struct List: AsyncParsableCommand {
        func run() async throws {
            for bottle in try barrica.bottles.list() {
                let launch = bottle.launch
                print("\(bottle.name)  (\(bottle.id.uuidString.prefix(8)))  motor: \(bottle.engineID)")
                print("    \(bottle.windowsVersion.displayName), gráficos: \(launch.graphics.displayName), sync: \(launch.sync.rawValue), AVX: \(launch.advertiseAVX ? "sí" : "no"), Retina: \(bottle.retinaMode ? "sí" : "no")")
            }
        }
    }

    struct Create: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Crea una botella e inicializa su prefijo.")
        @Argument var name: String
        @Option(help: "Id del motor (por defecto, el primero instalado).") var engine: String?
        @Option(help: "win7, win8, win81, win10, win11") var windows: WindowsVersion = .win10
        @Flag(help: "Activa RetinaMode (resolución nativa).") var retina = false

        func run() async throws {
            let engines = try barrica.engines.list()
            let chosen: Engine
            if let engine {
                chosen = try barrica.engines.engine(id: engine)
            } else if let first = engines.first(where: { !$0.isExternal }) ?? engines.first {
                chosen = first
            } else {
                throw ValidationError("No hay motores. Instala uno con «barrica engine install».")
            }
            print("Creando «\(name)» con \(chosen.id)…")
            let bottle = try await barrica.bottles.create(name: name, engine: chosen, windowsVersion: windows, retinaMode: retina)
            print("Lista: \(barrica.bottles.prefix(for: bottle).path)")
        }
    }

    struct Set: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Cambia los ajustes por defecto de una botella.")
        @Argument var bottle: String
        @Option var graphics: GraphicsBackend?
        @Option var sync: SyncMode?
        @Option(help: "Anunciar AVX/AVX2 a los juegos (true/false).") var avx: Bool?
        @Option(help: "HUD de rendimiento de Metal (true/false).") var hud: Bool?
        @Option(help: "Backend Metal 4 de D3DMetal 4 (true/false).") var metal4: Bool?
        @Option(name: .customLong("ray-tracing"), help: "Exponer Ray Tracing DXR en D3DMetal (true/false).") var rayTracing: Bool?
        @Option(name: .customLong("metalfx"), help: "Activar escalado MetalFX en D3DMetal (true/false).") var metalFX: Bool?
        @Option(name: .customLong("max-fps"), help: "Límite de FPS en DXMT/DXVK (0 = sin límite).") var maxFPS: Int?
        @Option(name: .customLong("dxmt-upscale"), help: "Escalado espacial MetalFX en DXMT (1.0 = apagado, 1.25, 1.5, 2.0).") var dxmtUpscale: Double?
        @Option(help: "RetinaMode (true/false).") var retina: Bool?
        @Option(help: "Versión de Windows.") var windows: WindowsVersion?
        @Option(name: .customLong("env"), help: "CLAVE=VALOR (repetible); CLAVE= la quita.") var environment: [String] = []

        func run() async throws {
            var target = try barrica.bottles.bottle(matching: bottle)
            if let graphics { target.launch.graphics = graphics }
            if let sync, sync != target.launch.sync {
                // Los procesos nuevos no coincidirían con un wineserver vivo en el modo anterior.
                try await barrica.runner(for: target).killServer()
                target.launch.sync = sync
            }
            if let avx { target.launch.advertiseAVX = avx }
            if let hud { target.launch.metalHUD = hud }
            if let metal4 { target.launch.d3dmetalMetal4 = metal4 }
            if let rayTracing { target.launch.rayTracing = rayTracing }
            if let metalFX { target.launch.metalFX = metalFX }
            if let maxFPS { target.launch.maxFrameRate = maxFPS > 0 ? maxFPS : nil }
            if let dxmtUpscale { target.launch.dxmtSpatialUpscale = dxmtUpscale > 1.0 ? dxmtUpscale : nil }
            // CLAVE= (vacío) la quita: una variable vacía sigue «definida» para dyld y para Wine.
            for (key, value) in try parseEnvironment(environment) {
                target.launch.environment[key] = value.isEmpty ? nil : value
            }
            let runner = try barrica.runner(for: target)
            if let retina, retina != target.retinaMode {
                try await runner.apply(retinaMode: retina)
                target.retinaMode = retina
            }
            if metalFX == true {
                try await runner.applyMetalFXSupport(gptk: barrica.gptk.current())
            }
            if let windows, windows != target.windowsVersion {
                try await runner.apply(windowsVersion: windows)
                target.windowsVersion = windows
            }
            try barrica.bottles.save(target)
            print("Guardado.")
        }
    }

    struct Delete: AsyncParsableCommand {
        @Argument var bottle: String
        @Flag(help: "No pedir confirmación.") var yes = false

        func run() async throws {
            let target = try barrica.bottles.bottle(matching: bottle)
            if !yes {
                print("Se borrará «\(target.name)» con todo su disco C: y sus juegos de la biblioteca. Escribe «si» para seguir: ", terminator: "")
                guard readLine()?.lowercased() == "si" else { print("Cancelado."); return }
            }
            try await barrica.deleteBottle(target)
            print("Borrada.")
        }
    }

    struct Kill: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Cierra todos los procesos de Wine de la botella.")
        @Argument var bottle: String
        func run() async throws {
            try await barrica.runner(for: barrica.bottles.bottle(matching: bottle)).killServer()
        }
    }

    struct Open: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Abre la unidad C: en el Finder.")
        @Argument var bottle: String
        func run() async throws {
            let target = try barrica.bottles.bottle(matching: bottle)
            _ = try await Shell.run(URL(fileURLWithPath: "/usr/bin/open"), [barrica.bottles.driveC(for: target).path])
        }
    }
}

// MARK: - gptk

struct GPTKCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "gptk", abstract: "D3DMetal del Game Porting Toolkit de Apple.",
        subcommands: [Status.self, Import.self]
    )

    struct Status: AsyncParsableCommand {
        func run() async throws {
            let store = barrica.gptk
            print("Licencia aceptada: \(store.licenseAccepted ? "sí" : "no")")
            let installs = store.list()
            print(installs.isEmpty ? "Sin D3DMetal importado." : "Importados: \(installs.map(\.version).joined(separator: ", "))")
            print("Descarga (Apple ID gratuito): \(GPTKStore.downloadPage.absoluteString)")
        }
    }

    struct Import: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Importa D3DMetal desde el .dmg de Apple o una carpeta con redist/lib.")
        @Argument var source: String
        @Flag(help: "Acepto la licencia de Apple del Game Porting Toolkit.") var acceptLicense = false

        func run() async throws {
            let store = barrica.gptk
            if !store.licenseAccepted {
                print(GPTKStore.licenseSummary)
                guard acceptLicense else {
                    throw ValidationError("Vuelve a ejecutar con --accept-license si aceptas la licencia de Apple.")
                }
                try store.acceptLicense()
            }
            let install = try await store.importGPTK(from: URL(fileURLWithPath: source))
            print("D3DMetal \(install.version) importado en \(install.root.path)")
        }
    }
}

// MARK: - game

struct GameCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "game", abstract: "Biblioteca de juegos.",
        subcommands: [List.self, Add.self, Remove.self]
    )

    struct List: AsyncParsableCommand {
        func run() async throws {
            let bottles = Dictionary(uniqueKeysWithValues: try barrica.bottles.list().map { ($0.id, $0.name) })
            for game in try barrica.library.list() {
                let graphics = game.overrides.graphics?.displayName ?? "de la botella"
                print("\(game.name)  (\(game.id.uuidString.prefix(8)))  botella: \(bottles[game.bottleID] ?? "?")  gráficos: \(graphics)")
                print("    \(game.executable) \(game.arguments.joined(separator: " "))")
            }
        }
    }

    struct Add: AsyncParsableCommand {
        @Argument var name: String
        @Option var bottle: String
        @Option(help: "Ruta Unix o C:\\… del .exe.") var exe: String
        @Option var graphics: GraphicsBackend?
        @Option var avx: Bool?
        @Option(name: .customLong("env"), help: "CLAVE=VALOR (repetible).") var environment: [String] = []
        @Argument(parsing: .postTerminator) var arguments: [String] = []

        func run() async throws {
            let target = try barrica.bottles.bottle(matching: bottle)
            let overrides = LaunchOverrides(graphics: graphics, advertiseAVX: avx, environment: try parseEnvironment(environment))
            let game = Game(name: name, bottleID: target.id, executable: absoluteExecutablePath(exe), arguments: arguments, overrides: overrides)
            try barrica.library.save(game)
            print("Añadido «\(name)» (\(game.id.uuidString.prefix(8))).")
        }
    }

    struct Remove: AsyncParsableCommand {
        @Argument var game: String
        func run() async throws {
            try barrica.library.remove(barrica.library.game(matching: game))
            print("Quitado.")
        }
    }
}

// MARK: - play / run / wine

struct Play: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Lanza un juego de la biblioteca.")
    @Argument var game: String
    @Flag(help: "Solo muestra la capa gráfica y el entorno, sin lanzar.") var dryRun = false
    @Flag(help: "No mostrar la salida de Wine.") var quiet = false

    func run() async throws {
        ResourceLimits.raiseOpenFileLimit()
        let target = try barrica.library.game(matching: game)
        if dryRun {
            let bottle = try barrica.bottles.bottle(matching: target.bottleID.uuidString)
            let (_, plan) = try barrica.plan(executable: try barrica.executableURL(for: target), in: bottle, overrides: target.overrides)
            printPlan(plan)
            return
        }
        let (process, plan) = try barrica.launch(target)
        printPlan(plan)
        let status = await follow(process, quiet: quiet)
        print("Terminó con código \(status).")
    }
}

struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Ejecuta un .exe suelto en una botella.")
    @Argument var bottle: String
    @Argument var exe: String
    @Option var graphics: GraphicsBackend?
    @Flag(help: "Solo muestra el plan.") var dryRun = false
    @Flag var quiet = false
    @Argument(parsing: .postTerminator) var arguments: [String] = []

    func run() async throws {
        ResourceLimits.raiseOpenFileLimit()
        let target = try barrica.bottles.bottle(matching: bottle)
        guard let executable = WindowsPath.unixURL(for: absoluteExecutablePath(exe), prefix: barrica.bottles.prefix(for: target)) else {
            throw ValidationError("Ruta no válida: \(exe)")
        }
        let overrides = LaunchOverrides(graphics: graphics)
        if dryRun {
            printPlan(try barrica.plan(executable: executable, in: target, overrides: overrides).1)
            return
        }
        let (process, plan) = try barrica.run(executable: executable, in: target, arguments: arguments, overrides: overrides)
        printPlan(plan)
        let status = await follow(process, quiet: quiet)
        print("Terminó con código \(status).")
    }
}

struct WineCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "wine", abstract: "Ejecuta un programa de Wine en la botella (winecfg, regedit, cmd /c …)."
    )
    @Argument var bottle: String
    @Argument(parsing: .captureForPassthrough) var arguments: [String]

    func run() async throws {
        let runner = try barrica.runner(for: barrica.bottles.bottle(matching: bottle))
        let result = try await Shell.run(runner.engine.wine, arguments, environment: runner.environment(), currentDirectory: runner.prefix)
        print(result.output, terminator: "")
        if !result.succeeded { throw ExitCode(result.status) }
    }
}

struct SteamCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "steam", abstract: "Steam para Windows.", subcommands: [Install.self, Fix.self]
    )

    struct Fix: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Arregla la ventana negra de un Steam ya instalado y lo añade a la biblioteca."
        )
        @Argument var bottle: String
        func run() async throws {
            let target = try barrica.bottles.bottle(matching: bottle)
            // El ajuste del registro solo se lee al arrancar Steam: hay que cerrarlo antes.
            try await barrica.runner(for: target).killServer()
            let game = try await Steam.configure(in: target, barrica: barrica)
            print("Listo. Abre Steam con: barrica play \"\(game.name)\"")
        }
    }

    struct Install: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Instala Steam en una botella y lo añade a la biblioteca.")
        @Argument var bottle: String
        func run() async throws {
            ResourceLimits.raiseOpenFileLimit()
            let target = try barrica.bottles.bottle(matching: bottle)
            try await Steam.install(in: target, barrica: barrica) { print($0) }
        }
    }
}

struct CompatCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "compat",
        abstract: "Base de datos de compatibilidad automática (CompatDB).",
        subcommands: [List.self, Match.self, Update.self]
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Lista los perfiles de compatibilidad conocidos.")
        func run() async throws {
            for profile in barrica.compat.allProfiles() {
                let gfx = profile.graphics?.displayName ?? "Automático"
                let avx = profile.advertiseAVX == true ? " · AVX" : ""
                print("\(profile.name)  [\(profile.rating.displayName)]  \(gfx)\(avx)")
                print("    exe: \(profile.executables.joined(separator: ", "))")
            }
        }
    }

    struct Match: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Comprueba si un .exe tiene perfil automático.")
        @Argument var executable: String
        func run() async throws {
            let url = URL(fileURLWithPath: executable)
            guard let profile = barrica.compat.match(executable: url) else {
                print("Sin perfil específico para \(url.lastPathComponent); se usarán los valores de la botella.")
                return
            }
            print("Perfil: \(profile.name) [\(profile.rating.displayName)]")
            if let graphics = profile.graphics { print("  Capa recomendada: \(graphics.displayName)") }
            if profile.advertiseAVX == true { print("  AVX: activado") }
            if !profile.dllOverrides.isEmpty {
                let overrides = profile.dllOverrides.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
                print("  DLL overrides: \(overrides)")
            }
            for note in profile.notes { print("  Nota: \(note)") }
        }
    }

    struct Update: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Descarga la versión más reciente de compatdb.json desde GitHub.")
        @Option(help: "URL alternativa del catálogo JSON.") var url: String?
        func run() async throws {
            let remote = url.flatMap(URL.init(string:)) ?? CompatStore.defaultRemoteURL
            let catalog = try await barrica.compat.update(from: remote)
            print("Base de compatibilidad actualizada (\(catalog.profiles.count) perfiles, fecha \(catalog.updatedAt)).")
        }
    }
}

struct RecipeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "recipe",
        abstract: "Instala dependencias, tiendas y ajustes con un clic en una botella.",
        subcommands: [List.self, Install.self]
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Lista todas las recetas disponibles.")
        func run() async throws {
            for category in RecipeCategory.allCases {
                let items = RecipeCatalog.all.filter { $0.category == category }
                guard !items.isEmpty else { continue }
                print("\n[\(category.displayName)]")
                for recipe in items {
                    print("  \(recipe.id)  —  \(recipe.name)")
                    print("      \(recipe.summary)")
                }
            }
        }
    }

    struct Install: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Instala una receta en una botella.")
        @Argument(help: "Nombre o UUID de la botella.") var bottle: String
        @Argument(help: "ID de la receta (ver `barrica recipe list`).") var recipeID: String

        func run() async throws {
            ResourceLimits.raiseOpenFileLimit()
            guard let recipe = RecipeCatalog.recipe(id: recipeID) else {
                throw ValidationError("Receta desconocida: «\(recipeID)». Usa `barrica recipe list` para ver las disponibles.")
            }
            let target = try barrica.bottles.bottle(matching: bottle)
            _ = try await RecipeRunner.install(recipe, in: target, barrica: barrica) { print($0) }
        }
    }
}

struct PSCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ps",
        abstract: "Muestra los procesos .exe y servicios de Wine activos por botella."
    )
    @Flag(help: "Incluir también los servicios internos de Wine (services.exe, wineserver…).")
    var all = false

    func run() async throws {
        let bottles = (try? barrica.bottles.list()) ?? []
        let active = WineProcessMonitor.activeProcesses(for: bottles, paths: barrica.paths)
        let visible = all ? active : active.filter { !$0.isSystemService }
        if visible.isEmpty {
            print(active.isEmpty
                  ? "No hay procesos de Wine activos en ninguna botella."
                  : "No hay aplicaciones/juegos activos (\(active.count) servicios internos de Wine; usa --all para verlos).")
            return
        }
        let names = Dictionary(uniqueKeysWithValues: bottles.map { ($0.id, $0.name) })
        for proc in visible {
            let bottleName = proc.bottleID.flatMap { names[$0] } ?? "Botella desconocida"
            let kind = proc.isSystemService ? "servicio" : "app"
            print("[\(bottleName)]  PID \(proc.pid)  (\(kind))  \(proc.executableName)")
            print("    \(proc.command)")
        }
    }
}

struct UpdateCheckCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "update-check",
        abstract: "Comprueba si hay una versión más reciente de Barrica en GitHub Releases."
    )

    func run() async throws {
        if let update = try await AppUpdateClient.checkLatest() {
            print("Nueva versión disponible: v\(update.version) (actual: v\(AppUpdateClient.currentVersion))")
            print("Descarga: \((update.downloadURL ?? update.releaseURL).absoluteString)")
        } else {
            print("Barrica está actualizado (v\(AppUpdateClient.currentVersion)).")
        }
    }
}
