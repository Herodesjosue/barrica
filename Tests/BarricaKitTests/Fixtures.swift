import Foundation
@testable import BarricaKit

/// Carpeta temporal que se borra sola al terminar la prueba.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "barrica-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    var paths: BarricaPaths {
        BarricaPaths(root: url.appending(path: "home", directoryHint: .isDirectory), logs: url.appending(path: "logs", directoryHint: .isDirectory))
    }

    func file(_ relative: String, contents: Data = Data()) throws -> URL {
        let file = url.appending(path: relative)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file)
        return file
    }

    func directory(_ relative: String) throws -> URL {
        let directory = url.appending(path: relative, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

enum Fixtures {
    /// Cabecera DOS mínima + firma PE + campo Machine.
    static func peBytes(machine: UInt16) -> Data {
        var data = Data(count: 0x40)
        data[0] = 0x4D
        data[1] = 0x5A
        data[0x3C] = 0x40
        data.append(contentsOf: [0x50, 0x45, 0, 0, UInt8(machine & 0xFF), UInt8(machine >> 8)])
        data.append(Data(count: 32))
        return data
    }

    static let allFeatures = ["d3dmetal", "dxmt", "dxvk", "wined3d", "dllpath-prepend", "msync"]

    /// Un motor falso con componentes DXMT/DXVK y un `bin/wine` ejecutable.
    static func engine(in temp: TemporaryDirectory, features: [String] = allFeatures, id: String = "barrica-wine-test") throws -> Engine {
        let root = try temp.directory("engines-src/\(id)")
        let wine = try temp.file("engines-src/\(id)/bin/wine", contents: Data("#!/bin/sh\necho wine-11.0\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wine.path)
        _ = try temp.directory("engines-src/\(id)/lib/barrica/dxmt/x86_64-windows")
        _ = try temp.directory("engines-src/\(id)/lib/barrica/dxvk/x86_64-windows")
        let manifest = EngineManifest(
            id: id, name: "Barrica Wine", version: "26.3.0-1", wineVersion: "wine-11.0", wow64: true,
            wineBinary: "bin/wine", features: features,
            components: ["dxmt": "lib/barrica/dxmt", "dxvk": "lib/barrica/dxvk"]
        )
        try JSONEncoder().encode(manifest).write(to: root.appending(path: EngineManifest.fileName))
        return Engine(manifest: manifest, root: root, isExternal: false)
    }

    static func gptk(in temp: TemporaryDirectory, version: String = "3.0") throws -> GPTKInstall {
        let root = try temp.directory("gptk/\(version)")
        try makeRedistLib(at: "gptk/\(version)/lib", in: temp, version: version)
        return GPTKInstall(version: version, root: root)
    }

    @discardableResult
    static func makeRedistLib(at relative: String, in temp: TemporaryDirectory, version: String) throws -> URL {
        let lib = try temp.directory(relative)
        let resources = try temp.directory("\(relative)/external/D3DMetal.framework/Versions/A/Resources")
        let plist: NSDictionary = ["CFBundleShortVersionString": version]
        plist.write(to: resources.appending(path: "version.plist"), atomically: true)
        _ = try temp.file("\(relative)/external/libd3dshared.dylib")
        _ = try temp.file("\(relative)/wine/x86_64-windows/d3d12.dll")
        _ = try temp.file("\(relative)/wine/x86_64-windows/d3d10.dll")
        _ = try temp.file("\(relative)/wine/x86_64-unix/d3d12.so")
        _ = try temp.file("\(relative)/wine/x86_64-unix/d3d10.so")
        return lib
    }
}
