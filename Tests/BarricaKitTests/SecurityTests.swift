import Foundation
import Testing
@testable import BarricaKit

struct SecurityTests {
    @Test func rejectsTraversalIdentifiers() {
        #expect(throws: BarricaError.self) { _ = try PathSafety.validatedIdentifier("../escape", label: "motor") }
        #expect(throws: BarricaError.self) { _ = try PathSafety.validatedIdentifier("a/b", label: "motor") }
        #expect(throws: BarricaError.self) { _ = try PathSafety.validatedIdentifier(".hidden", label: "motor") }
        #expect(throws: BarricaError.self) { _ = try PathSafety.validatedIdentifier("", label: "motor") }
        #expect((try? PathSafety.validatedIdentifier("barrica-wine-26.3.0-1", label: "motor")) == "barrica-wine-26.3.0-1")
    }

    @Test func rejectsTarSlipArchiveEntries() {
        #expect(throws: BarricaError.self) {
            try PathSafety.validateArchiveEntries(["engine/bin/wine", "../../.zshrc"])
        }
        #expect(throws: BarricaError.self) {
            try PathSafety.validateArchiveEntries(["/etc/passwd"])
        }
        #expect(throws: Never.self) {
            try PathSafety.validateArchiveEntries(["barrica-wine/barrica-engine.json", "barrica-wine/bin/wine"])
        }
    }

    @Test func rejectsSymlinkEscapingRoot() throws {
        let temp = try TemporaryDirectory()
        let root = temp.url.appending(path: "staging", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let badLink = root.appending(path: "escape")
        try FileManager.default.createSymbolicLink(atPath: badLink.path, withDestinationPath: "/etc/hosts")
        #expect(throws: BarricaError.self) {
            try PathSafety.validateSymlinks(within: root)
        }
    }

    @Test func windowsPathBlocksDriveCEscape() {
        let prefix = URL(fileURLWithPath: "/tmp/bottle/prefix", isDirectory: true)
        #expect(WindowsPath.unixURL(for: #"C:\..\..\etc\passwd"#, prefix: prefix) == nil)
        #expect(WindowsPath.unixURL(for: #"C:\Games\..\secret.exe"#, prefix: prefix) == nil)
    }

    @Test func sanitizesLogFileNames() {
        let safe = PathSafety.sanitizeFileName("../../Mi:Juego/Test")
        #expect(!safe.contains("/"))
        #expect(!safe.contains(".."))
        #expect(!safe.contains(":"))
    }

    @Test func wineEnvironmentDoesNotLeakHostSecrets() throws {
        let temp = try TemporaryDirectory()
        let paths = BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs"))
        let engine = Engine(
            manifest: EngineManifest(id: "e1", name: "E1", version: "1", wineVersion: "11", wow64: true, wineBinary: "bin/wine"),
            root: temp.url.appending(path: "engine"),
            isExternal: false
        )
        let bottle = Bottle(name: "Test", engineID: "e1")
        let runner = WineRunner(paths: paths, engine: engine, bottle: bottle, prefix: temp.url.appending(path: "prefix"))

        let env = runner.environment([:], hostEnvironment: [
            "HOME": "/Users/test",
            "PATH": "/usr/bin",
            "LANG": "es_ES.UTF-8",
            "AWS_SECRET_ACCESS_KEY": "super-secret",
            "GITHUB_TOKEN": "ghp_secret",
            "OPENAI_API_KEY": "sk-secret",
            "WINEPREFIX": "/otro/sitio"
        ])

        #expect(env["HOME"] == "/Users/test")
        #expect(env["LANG"] == "es_ES.UTF-8")
        #expect(env["AWS_SECRET_ACCESS_KEY"] == nil)
        #expect(env["GITHUB_TOKEN"] == nil)
        #expect(env["OPENAI_API_KEY"] == nil)
        #expect(env["WINEPREFIX"] == temp.url.appending(path: "prefix").path)
    }

    @Test func isolatesAndRestoresHostDriveZ() throws {
        let temp = try TemporaryDirectory()
        let paths = BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs"))
        let prefix = temp.url.appending(path: "prefix", directoryHint: .isDirectory)
        let engine = Engine(
            manifest: EngineManifest(id: "e1", name: "E1", version: "1", wineVersion: "11", wow64: true, wineBinary: "bin/wine"),
            root: temp.url.appending(path: "engine"),
            isExternal: false
        )
        let bottle = Bottle(name: "Test", engineID: "e1")
        let runner = WineRunner(paths: paths, engine: engine, bottle: bottle, prefix: prefix)

        let zDrive = prefix.appending(path: "dosdevices/z:")
        try runner.apply(isolateHostDrive: false)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: zDrive.path)) == "/")

        try runner.apply(isolateHostDrive: true)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: zDrive.path)) == nil)
    }

    @Test func prunesOldLogsKeepingMostRecent() throws {
        let temp = try TemporaryDirectory()
        let folder = temp.url.appending(path: "logs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 1...10 {
            let name = String(format: "2026-01-%02d-game.log", i)
            try Data("x".utf8).write(to: folder.appending(path: name))
        }
        WineRunner.pruneLogs(in: folder, keep: 4)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(remaining.count == 4)
        #expect(remaining.first == "2026-01-07-game.log")
        #expect(remaining.last == "2026-01-10-game.log")
    }

    @Test func commandLineArgumentsHandlesQuotesAndSpaces() {
        let args = ["-dx11", "--save-dir", "/Users/herodes/Mi Juego/saves", "con \"comillas\""]
        let joined = CommandLineArguments.join(args)
        #expect(CommandLineArguments.split(joined) == args)
        #expect(CommandLineArguments.split("-windowed 'path with spaces'") == ["-windowed", "path with spaces"])
    }
}
