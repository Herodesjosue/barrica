import Foundation
import Testing
@testable import BarricaKit

/// Defectos encontrados en la revisión: cada prueba reproduce el escenario que fallaba.
struct WineProcessTests {
    /// Un motor falso cuyo `bin/wine` ejecuta el script indicado.
    private func runner(script: String, in temp: TemporaryDirectory) throws -> WineRunner {
        let engine = try Fixtures.engine(in: temp)
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: engine.wine)
        let bottle = Bottle(name: "Prueba", engineID: engine.id)
        return WineRunner(paths: temp.paths, engine: engine, bottle: bottle, prefix: try temp.directory("prefix"))
    }

    private func plan() -> LaunchPlan { LaunchPlan(backend: .wined3d, environment: [:], notes: []) }

    @Test func outputAfterExitDoesNotCrashAndReachesTheLog() async throws {
        let temp = try TemporaryDirectory()
        // Un hijo que escribe después de que el proceso principal termina (como wineserver).
        let runner = try runner(script: "(sleep 0.3; echo tarde) & echo pronto; exit 0", in: temp)

        let process = try runner.launch(executable: temp.url.appending(path: "juego.exe"), plan: plan(), logName: "tarde")
        var lines: [String] = []
        for await line in process.lines { lines.append(line) }
        #expect(await process.waitUntilExit() == 0)
        try await Task.sleep(for: .milliseconds(600))

        #expect(lines.contains("pronto"))
        #expect(try String(contentsOf: process.logURL, encoding: .utf8).contains("tarde"))
    }

    @Test func streamDeliversTheTailOfLargeOutput() async throws {
        let temp = try TemporaryDirectory()
        let runner = try runner(script: "seq 1 1500; exit 3", in: temp)

        let process = try runner.launch(executable: temp.url.appending(path: "juego.exe"), plan: plan(), logName: "seq")
        var lines: [String] = []
        for await line in process.lines { lines.append(line) }

        #expect(await process.waitUntilExit() == 3)
        #expect(lines.last == "1500")
        #expect(lines.count == 1500)
    }

    @Test func runnerEnvironmentFollowsBottleSync() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        var bottle = Bottle(name: "B", engineID: engine.id)
        let prefix = try temp.directory("prefix")

        let msync = WineRunner(paths: temp.paths, engine: engine, bottle: bottle, prefix: prefix).environment()
        bottle.launch.sync = .none
        let none = WineRunner(paths: temp.paths, engine: engine, bottle: bottle, prefix: prefix).environment()

        #expect(msync["WINEMSYNC"] == "1")
        #expect(none["WINEMSYNC"] == nil)
        #expect(none["WINEPREFIX"] == prefix.path)
    }

    @Test func gameCannotOverrideBottleSync() async throws {
        let temp = try TemporaryDirectory()
        let barrica = Barrica(paths: temp.paths)
        let engine = try await barrica.engines.install(folder: try Fixtures.engine(in: temp).root)
        let bottle = Bottle(name: "B", engineID: engine.id)
        try barrica.bottles.save(bottle)
        let exe = try temp.file("juego.exe", contents: Fixtures.peBytes(machine: 0x8664))

        let (_, plan) = try barrica.plan(executable: exe, in: bottle, overrides: LaunchOverrides(graphics: .wined3d, sync: SyncMode.none))

        #expect(plan.environment["WINEMSYNC"] == "1")
    }
}

struct AmbiguityTests {
    @Test func repeatedBottleNamesAreRejected() throws {
        let temp = try TemporaryDirectory()
        let store = BottleStore(paths: temp.paths)
        let first = Bottle(name: "Juegos", engineID: "e")
        try store.save(first)
        try store.save(Bottle(name: "juegos", engineID: "e"))

        #expect(throws: BarricaError.self) { try store.bottle(matching: "Juegos") }
        #expect(try store.bottle(matching: first.id.uuidString).id == first.id)
    }

    @Test func repeatedGameNamesAreRejected() throws {
        let temp = try TemporaryDirectory()
        let library = GameLibrary(paths: temp.paths)
        try library.save(Game(name: "Doom", bottleID: UUID(), executable: "/a.exe"))
        try library.save(Game(name: "Doom", bottleID: UUID(), executable: "/b.exe"))

        #expect(throws: BarricaError.self) { try library.game(matching: "doom") }
    }
}

struct GPTKRelinkTests {
    @Test func copiedUnixLibrariesBecomeSymlinksAgain() throws {
        let temp = try TemporaryDirectory()
        let lib = try temp.directory("lib")
        let shared = Data("libd3dshared".utf8)
        _ = try temp.file("lib/external/libd3dshared.dylib", contents: shared)
        let copy = try temp.file("lib/wine/x86_64-unix/d3d12.so", contents: shared)
        let other = try temp.file("lib/wine/x86_64-unix/otra.so", contents: Data("otra".utf8))

        try GPTKStore.relinkUnixLibraries(in: lib)

        let fm = FileManager.default
        #expect(try fm.destinationOfSymbolicLink(atPath: copy.path) == "../../external/libd3dshared.dylib")
        #expect(try fm.attributesOfItem(atPath: other.path)[.type] as? FileAttributeType == .typeRegular)
        #expect(fm.contents(atPath: copy.path) == shared)
    }
}

struct GPTKDiskImageTests {
    private func makeImage(_ name: String, from folder: URL, in temp: TemporaryDirectory) async throws -> URL {
        let image = temp.url.appending(path: name)
        try await Shell.check(URL(fileURLWithPath: "/usr/bin/hdiutil"),
                              ["create", "-quiet", "-fs", "HFS+", "-volname", "Prueba", "-srcfolder", folder.path, image.path])
        return image
    }

    /// El paquete completo del toolkit trae el entorno de evaluación como otro .dmg dentro.
    @Test func importsNestedDiskImageAndExplainsWrongOnes() async throws {
        let temp = try TemporaryDirectory()
        try Fixtures.makeRedistLib(at: "eval/redist/lib", in: temp, version: "4.0")
        let eval = try await makeImage("eval.dmg", from: temp.url.appending(path: "eval"), in: temp)
        let toolkit = try temp.directory("toolkit")
        try FileManager.default.copyItem(at: eval, to: toolkit.appending(path: "Evaluation environment for Windows games.dmg"))
        let outer = try await makeImage("toolkit.dmg", from: toolkit, in: temp)
        _ = try temp.file("vacio/README.txt", contents: Data("nada".utf8))
        let wrong = try await makeImage("otro.dmg", from: temp.url.appending(path: "vacio"), in: temp)
        let store = GPTKStore(paths: temp.paths)
        try store.acceptLicense()

        #expect(try await store.importGPTK(from: outer).version == "4.0")
        await #expect(throws: BarricaError.self) { try await store.importGPTK(from: wrong) }
        // No quedan copias temporales del .dmg.
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.paths.downloads.path).isEmpty)
    }
}
