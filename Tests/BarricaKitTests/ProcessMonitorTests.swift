import Foundation
import Testing
@testable import BarricaKit

struct ProcessMonitorTests {
    /// Construye un buffer binario válido con el formato de `KERN_PROCARGS2`.
    private func makeProcArgs2(execPath: String, argv: [String], env: [String]) -> [UInt8] {
        var bytes: [UInt8] = []
        let argc = Int32(argv.count).littleEndian
        withUnsafeBytes(of: argc) { bytes.append(contentsOf: $0) }
        bytes.append(contentsOf: execPath.utf8)
        bytes.append(0)
        // Relleno de alineación con ceros igual que hace XNU
        bytes.append(contentsOf: [0, 0, 0])
        for arg in argv {
            bytes.append(contentsOf: arg.utf8)
            bytes.append(0)
        }
        for entry in env {
            bytes.append(contentsOf: entry.utf8)
            bytes.append(0)
        }
        return bytes
    }

    @Test func parsesProcArgs2WithSpacesInWinePrefix() {
        let prefix = "/Users/herodes/Library/Application Support/Barrica/Bottles/4C801F74/prefix"
        let raw = makeProcArgs2(
            execPath: "/Users/herodes/Library/Application Support/Barrica/Engines/e1/bin/wine",
            argv: [#"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#, "-windowed"],
            env: ["HOME=/Users/herodes", "WINEPREFIX=\(prefix)", "WINEMSYNC=1"]
        )

        let parsed = WineProcessMonitor.parseProcArgs2(raw)
        #expect(parsed?.argv == [#"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#, "-windowed"])
        #expect(parsed?.env["WINEPREFIX"] == prefix)
        #expect(parsed?.env["WINEMSYNC"] == "1")

        let exe = WineProcessMonitor.extractExecutable(from: parsed!.argv)
        #expect(exe.executableName == "re3.exe")
        #expect(exe.command == #"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#)
    }

    @Test func extractsExeFromLoaderArgumentsAndClassifiesServices() {
        let loaderArgs = [
            "/Engines/barrica-wine/bin/wine",
            "/Users/herodes/Desktop/Juegos/MiSide/MiSideFull.exe",
            "-dx11"
        ]
        let exe = WineProcessMonitor.extractExecutable(from: loaderArgs)
        #expect(exe.executableName == "MiSideFull.exe")

        #expect(WineProcessMonitor.isSystemService(name: "services.exe"))
        #expect(WineProcessMonitor.isSystemService(name: "wineserver"))
        #expect(WineProcessMonitor.isSystemService(name: "winedevice.exe"))
        #expect(!WineProcessMonitor.isSystemService(name: "re3.exe"))
        #expect(!WineProcessMonitor.isSystemService(name: "steam.exe"))
    }

    @Test func matchesGameAgainstDetachedLiveWineProcess() {
        let bottleID = UUID()
        let game = Game(name: "Resident Evil 3", bottleID: bottleID, executable: #"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#)
        let proc = LiveWineProcess(
            pid: 24568,
            command: #"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#,
            executableName: "re3.exe",
            prefixPath: "/tmp/prefix",
            bottleID: bottleID,
            isSystemService: false
        )
        let otherBottleProc = LiveWineProcess(
            pid: 24569,
            command: #"C:\Program Files (x86)\Steam\steamapps\common\RE3\re3.exe"#,
            executableName: "re3.exe",
            prefixPath: "/tmp/other",
            bottleID: UUID(),
            isSystemService: false
        )

        #expect(WineProcessMonitor.matches(game: game, executableURL: nil, process: proc))
        #expect(!WineProcessMonitor.matches(game: game, executableURL: nil, process: otherBottleProc))
    }
}
