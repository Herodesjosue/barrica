import Foundation
import Testing
@testable import BarricaKit

struct EngineStoreTests {
    @Test func installsFromFolderListsAndRemoves() async throws {
        let temp = try TemporaryDirectory()
        let source = try Fixtures.engine(in: temp)
        let store = EngineStore(paths: temp.paths)

        let installed = try await store.install(folder: source.root)

        #expect(installed.root.path.hasPrefix(temp.paths.engines.path))
        #expect(try store.list().map(\.id) == ["barrica-wine-test"])
        #expect(try store.engine(id: "barrica-wine-test").supports(.dllPathPrepend))
        try store.remove(id: "barrica-wine-test")
        #expect(try store.list().isEmpty)
        // La carpeta de origen no se toca.
        #expect(FileManager.default.fileExists(atPath: source.wine.path))
    }

    @Test func installsFromArchiveVerifyingChecksum() async throws {
        let temp = try TemporaryDirectory()
        let source = try Fixtures.engine(in: temp)
        let archive = temp.url.appending(path: "engine.tar.xz")
        try await Shell.check(Shell.tar, ["-cJf", archive.path, "-C", source.root.deletingLastPathComponent().path, source.root.lastPathComponent])
        let store = EngineStore(paths: temp.paths)

        await #expect(throws: BarricaError.self) {
            try await store.install(archive: archive, sha256: String(repeating: "0", count: 64))
        }
        let engine = try await store.install(archive: archive, sha256: try Checksum.sha256(of: archive))
        #expect(FileManager.default.isExecutableFile(atPath: engine.wine.path))
    }

    @Test func registersExternalWineByReference() async throws {
        let temp = try TemporaryDirectory()
        let root = try temp.directory("Whisky/Wine")
        let wine64 = try temp.file("Whisky/Wine/bin/wine64", contents: Data("#!/bin/sh\necho wine-7.7\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wine64.path)
        let store = EngineStore(paths: temp.paths)

        let engine = try await store.registerExternal(root: root)

        #expect(engine.isExternal)
        #expect(engine.manifest.wineVersion == "wine-7.7")
        #expect(!engine.manifest.wow64)
        #expect(try store.list().first?.root == root)
        try store.remove(id: engine.id)
        // Quitar la referencia nunca borra el Wine ajeno.
        #expect(FileManager.default.fileExists(atPath: wine64.path))
    }
}

struct LibraryAndBottleTests {
    @Test func librarySavesFindsAndRemoves() throws {
        let temp = try TemporaryDirectory()
        let library = GameLibrary(paths: temp.paths)
        let bottleID = UUID()
        var game = Game(name: "Hollow Knight", bottleID: bottleID, executable: "/tmp/hk.exe")

        try library.save(game)
        game.arguments = ["-windowed"]
        try library.save(game)

        #expect(try library.list().count == 1)
        #expect(try library.game(matching: "hollow knight").arguments == ["-windowed"])
        #expect(try library.game(matching: String(game.id.uuidString.prefix(6))).id == game.id)
        try library.removeGames(inBottle: bottleID)
        #expect(try library.list().isEmpty)
    }

    @Test func bottleStoreFindsByNameAndSaves() throws {
        let temp = try TemporaryDirectory()
        let store = BottleStore(paths: temp.paths)
        let bottle = Bottle(name: "Steam", engineID: "barrica-wine-test")

        try store.save(bottle)

        #expect(try store.bottle(matching: "steam").id == bottle.id)
        #expect(throws: BarricaError.self) { try store.bottle(matching: "otra") }
        #expect(store.driveC(for: bottle).path.hasSuffix("\(bottle.id.uuidString)/prefix/drive_c"))
    }
}

struct GPTKStoreTests {
    @Test func importRequiresLicense() async throws {
        let temp = try TemporaryDirectory()
        let store = GPTKStore(paths: temp.paths)
        await #expect(throws: BarricaError.gptkLicenseNotAccepted) {
            try await store.importGPTK(from: temp.url)
        }
    }

    @Test func importsRedistLibAndDropsD3D10Stubs() async throws {
        let temp = try TemporaryDirectory()
        try Fixtures.makeRedistLib(at: "Volume/redist/lib", in: temp, version: "4.0")
        _ = try temp.file("Volume/License.rtf", contents: Data("licencia".utf8))
        let store = GPTKStore(paths: temp.paths)
        try store.acceptLicense()

        let install = try await store.importGPTK(from: temp.url.appending(path: "Volume"))

        #expect(install.version == "4.0")
        #expect(store.current()?.version == "4.0")
        #expect(FileManager.default.fileExists(atPath: install.libd3dshared.path))
        #expect(FileManager.default.fileExists(atPath: install.dllPath.appending(path: "x86_64-windows/d3d12.dll").path))
        #expect(!FileManager.default.fileExists(atPath: install.dllPath.appending(path: "x86_64-windows/d3d10.dll").path))
        #expect(!FileManager.default.fileExists(atPath: install.dllPath.appending(path: "x86_64-unix/d3d10.so").path))
        #expect(FileManager.default.fileExists(atPath: install.root.appending(path: "License.rtf").path))
    }

    @Test func findsNestedRedistLib() throws {
        let temp = try TemporaryDirectory()
        try Fixtures.makeRedistLib(at: "a/b/redist/lib", in: temp, version: "3.0")
        #expect(GPTKStore.findRedistLib(in: temp.url)?.path.hasSuffix("a/b/redist/lib") == true)
        #expect(GPTKStore.findRedistLib(in: try temp.directory("vacia")) == nil)
    }
}
