import Foundation
import Testing
@testable import BarricaKit

struct PEFileTests {
    @Test(arguments: [(UInt16(0x014C), PEMachine.i386), (0x8664, .x86_64), (0xAA64, .arm64)])
    func readsMachine(code: UInt16, expected: PEMachine) throws {
        let temp = try TemporaryDirectory()
        let exe = try temp.file("game.exe", contents: Fixtures.peBytes(machine: code))
        #expect(PEFile.machine(of: exe) == expected)
    }

    @Test func rejectsNonPEFiles() throws {
        let temp = try TemporaryDirectory()
        #expect(PEFile.machine(of: try temp.file("notes.txt", contents: Data("hola".utf8))) == nil)
        var badSignature = Fixtures.peBytes(machine: 0x8664)
        badSignature[0x40] = 0x00
        #expect(PEFile.machine(of: try temp.file("bad.exe", contents: badSignature)) == nil)
        #expect(PEFile.machine(of: temp.url.appending(path: "missing.exe")) == nil)
    }
}

struct WindowsPathTests {
    let prefix = URL(fileURLWithPath: "/tmp/bottle/prefix", isDirectory: true)

    @Test func driveCMapsIntoPrefix() {
        let url = WindowsPath.unixURL(for: #"C:\Program Files (x86)\Steam\steam.exe"#, prefix: prefix)
        #expect(url?.path == "/tmp/bottle/prefix/drive_c/Program Files (x86)/Steam/steam.exe")
        #expect(WindowsPath.unixURL(for: "c:/Games/a.exe", prefix: prefix)?.path == "/tmp/bottle/prefix/drive_c/Games/a.exe")
    }

    @Test func unixPathsPassThroughAndOtherDrivesFail() {
        #expect(WindowsPath.unixURL(for: "/Users/me/Juegos/a.exe", prefix: prefix)?.path == "/Users/me/Juegos/a.exe")
        #expect(WindowsPath.unixURL(for: #"D:\setup.exe"#, prefix: prefix) == nil)
        #expect(WindowsPath.unixURL(for: "setup.exe", prefix: prefix) == nil)
    }
}

struct ChecksumTests {
    @Test func sha256OfKnownInput() throws {
        let temp = try TemporaryDirectory()
        let file = try temp.file("abc.txt", contents: Data("abc".utf8))
        #expect(try Checksum.sha256(of: file) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        try Checksum.verify(file, sha256: "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD")
        #expect(throws: BarricaError.self) { try Checksum.verify(file, sha256: String(repeating: "0", count: 64)) }
    }
}

struct CodableTests {
    @Test func oldBottleJSONGetsDefaults() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Vieja","engineID":"barrica-wine-1"}"#
        let bottle = try JSONDecoder().decode(Bottle.self, from: Data(json.utf8))
        #expect(bottle.windowsVersion == .win10)
        #expect(bottle.launch == LaunchSettings())
        #expect(!bottle.retinaMode)
    }

    @Test func gameRoundTripsThroughLibraryFormat() throws {
        let game = Game(
            name: "Juego", bottleID: UUID(), executable: #"C:\Juego\juego.exe"#, arguments: ["-dx11"],
            overrides: LaunchOverrides(graphics: .dxmt, advertiseAVX: true, environment: ["A": "1"]),
            lastPlayed: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(Game.self, from: encoder.encode(game)) == game)
    }

    @Test func partialOverridesDecode() throws {
        let overrides = try JSONDecoder().decode(LaunchOverrides.self, from: Data(#"{"graphics":"dxvk"}"#.utf8))
        #expect(overrides.graphics == .dxvk)
        #expect(overrides.environment.isEmpty)
        #expect(overrides.advertiseAVX == nil)
    }
}
