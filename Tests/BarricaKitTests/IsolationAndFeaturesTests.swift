import Foundation
import Testing
@testable import BarricaKit

struct IsolationAndFeaturesTests {
    @Test func sandboxProfileRestrictsHomeAndNetwork() {
        let profile = BottleSandbox.profile(
            bottleFolder: URL(fileURLWithPath: "/Users/test/Library/Application Support/Barrica/Bottles/123"),
            engineRoot: URL(fileURLWithPath: "/Users/test/Library/Application Support/Barrica/Engines/e1"),
            gptkRoot: URL(fileURLWithPath: "/Users/test/Library/Application Support/Barrica/GPTK/4.0"),
            homeDirectory: URL(fileURLWithPath: "/Users/test"),
            isolateHostDrive: true,
            blockNetwork: true
        )

        #expect(profile.contains(#"(deny file-read* file-write* (subpath "/Users/test"))"#))
        #expect(profile.contains(#"(allow file-read* file-write* (subpath "/Users/test/Library/Application Support/Barrica/Bottles/123"))"#))
        #expect(profile.contains(#"(allow file-read* (subpath "/Users/test/Library/Application Support/Barrica/Engines/e1"))"#))
        #expect(profile.contains(#"(allow file-read* (subpath "/Users/test/Library/Application Support/Barrica/GPTK/4.0"))"#))
        #expect(profile.contains("(deny network-outbound (remote ip))"))
        #expect(profile.contains("(deny network-inbound (local ip))"))
    }

    @Test func disconnectUserFoldersReplacesHostSymlinksWithLocalDirectories() throws {
        let temp = try TemporaryDirectory()
        let prefix = temp.url.appending(path: "prefix", directoryHint: .isDirectory)
        let userDir = prefix.appending(path: "drive_c/users/herodes", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)

        let desktopLink = userDir.appending(path: "Desktop")
        try FileManager.default.createSymbolicLink(atPath: desktopLink.path, withDestinationPath: "/Users/herodes/Desktop")

        let docsLink = userDir.appending(path: "Documents")
        try FileManager.default.createSymbolicLink(atPath: docsLink.path, withDestinationPath: "/Users/herodes/Documents")

        try BottleSandbox.disconnectUserFolders(in: prefix)

        var isDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: desktopLink.path, isDirectory: &isDir) && isDir.boolValue)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: desktopLink.path)) == nil)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: docsLink.path)) == nil)
    }

    @Test func bottleScannerFindsRealGamesAndSkipsNoise() throws {
        let temp = try TemporaryDirectory()
        let paths = BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs"))
        let barrica = Barrica(paths: paths)
        let bottle = Bottle(name: "Juegos", engineID: "e1")
        let gameDir = barrica.bottles.driveC(for: bottle).appending(path: "Program Files/MiSide", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: gameDir, withIntermediateDirectories: true)

        let pe = Fixtures.peBytes(machine: 0x8664)
        try pe.write(to: gameDir.appending(path: "MiSideFull.exe"))
        try pe.write(to: gameDir.appending(path: "UnityCrashHandler64.exe"))
        try pe.write(to: gameDir.appending(path: "unins000.exe"))

        let found = BottleScanner.scan(bottle: bottle, barrica: barrica)
        #expect(found.count == 1)
        #expect(found[0].name == "MiSide")
        #expect(found[0].matchedProfile?.id == "miside")
        #expect(found[0].windowsPath == #"C:\Program Files\MiSide\MiSideFull.exe"#)
    }

    @Test func bottleCloneAndBackupRoundTrip() async throws {
        let temp = try TemporaryDirectory()
        let paths = BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs"))
        let store = BottleStore(paths: paths)
        let original = Bottle(name: "Original", engineID: "e1", isolateHostDrive: true, blockNetwork: true)
        let saveFile = store.driveC(for: original).appending(path: "saves/slot1.dat")
        try FileManager.default.createDirectory(at: saveFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("save-data".utf8).write(to: saveFile)
        try store.save(original)

        let cloned = try store.clone(original, newName: "Original (copia)")
        #expect(cloned.id != original.id)
        #expect(cloned.name == "Original (copia)")
        #expect(FileManager.default.fileExists(atPath: store.driveC(for: cloned).appending(path: "saves/slot1.dat").path))

        let archive = temp.url.appending(path: "backup.tar.gz")
        try await store.exportArchive(of: original, to: archive)
        let imported = try await store.importArchive(from: archive, name: "Restaurada")
        #expect(imported.id != original.id)
        #expect(imported.name == "Restaurada")
        #expect(imported.isolateHostDrive == true)
        #expect(imported.blockNetwork == true)
        #expect(FileManager.default.fileExists(atPath: store.driveC(for: imported).appending(path: "saves/slot1.dat").path))
    }

    @Test func appUpdateClientDetectsNewerVersionOnly() throws {
        let json = """
        [
          {
            "tag_name": "engine-26.3.0-1",
            "draft": false,
            "prerelease": false,
            "html_url": "https://github.com/Herodesjosue/barrica/releases/tag/engine-26.3.0-1",
            "assets": []
          },
          {
            "tag_name": "v0.2.0",
            "draft": false,
            "prerelease": false,
            "html_url": "https://github.com/Herodesjosue/barrica/releases/tag/v0.2.0",
            "assets": [
              {
                "name": "Barrica-v0.2.0-macos-arm64.zip",
                "browser_download_url": "https://example.com/Barrica-v0.2.0.zip"
              }
            ]
          }
        ]
        """

        let newer = try AppUpdateClient.parseLatestUpdate(from: Data(json.utf8), currentVersion: "0.1.0")
        #expect(newer?.version == "0.2.0")
        #expect(newer?.downloadURL?.absoluteString == "https://example.com/Barrica-v0.2.0.zip")

        let upToDate = try AppUpdateClient.parseLatestUpdate(from: Data(json.utf8), currentVersion: "0.2.0")
        #expect(upToDate == nil)
    }
}
