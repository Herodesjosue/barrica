import Foundation

/// Un D3DMetal importado del Game Porting Toolkit de Apple, en `GPTK/<versión>/lib`.
///
/// Se guarda con la misma estructura que `redist/lib` del .dmg (`external/`,
/// `wine/x86_64-windows/`, `wine/x86_64-unix/`) porque las .so de D3DMetal encuentran el
/// framework por rutas relativas a esa estructura.
public struct GPTKInstall: Sendable, Hashable, Identifiable {
    public let version: String
    public let root: URL

    public var id: String { version }
    public var lib: URL { root.appending(path: "lib", directoryHint: .isDirectory) }
    /// Lo que se antepone con `WINEDLLPATH_PREPEND`: contiene `x86_64-windows` y `x86_64-unix`.
    public var dllPath: URL { lib.appending(path: "wine", directoryHint: .isDirectory) }
    public var libd3dshared: URL { lib.appending(path: "external/libd3dshared.dylib") }
}

/// D3DMetal no se redistribuye con Barrica: su licencia (Apple, EA18380) solo permite usarlo
/// para desarrollar, probar o evaluar juegos y redistribuirlo sin fines comerciales. Cada
/// usuario lo baja de developer.apple.com con su Apple ID y lo importa aquí.
public struct GPTKStore: Sendable {
    public let paths: BarricaPaths

    public static let downloadPage = URL(string: "https://developer.apple.com/download/all/?q=game%20porting%20toolkit")!
    public static let licenseSummary = """
        D3DMetal pertenece a Apple y se distribuye con el Game Porting Toolkit bajo su propia \
        licencia: uso «para desarrollar, probar o evaluar videojuegos» en productos Apple, sin \
        modificarlo ni hacer ingeniería inversa, y redistribución solo sin fines comerciales. \
        Barrica no lo incluye: lo importas tú desde el .dmg que descargaste de Apple.
        """

    public init(paths: BarricaPaths) {
        self.paths = paths
    }

    private var licenseMarker: URL { paths.gptk.appending(path: "LICENSE-ACCEPTED") }

    public var licenseAccepted: Bool { FileManager.default.fileExists(atPath: licenseMarker.path) }

    public func acceptLicense() throws {
        try paths.createDirectories()
        try Data(ISO8601DateFormatter().string(from: Date()).utf8).write(to: licenseMarker)
    }

    public func list() -> [GPTKInstall] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: paths.gptk, includingPropertiesForKeys: nil)) ?? []
        return folders
            .map { GPTKInstall(version: $0.lastPathComponent, root: $0) }
            .filter { Self.isValid(lib: $0.lib) }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    /// El D3DMetal más reciente, si hay alguno y la licencia está aceptada.
    public func current() -> GPTKInstall? {
        licenseAccepted ? list().first : nil
    }

    /// Importa desde el .dmg de Apple, o desde una carpeta que contenga `redist/lib`.
    @discardableResult
    public func importGPTK(from source: URL) async throws -> GPTKInstall {
        guard licenseAccepted else { throw BarricaError.gptkLicenseNotAccepted }
        try paths.createDirectories()
        guard source.pathExtension.lowercased() == "dmg" else { return try copy(from: source) }

        // Descargas está protegida por la privacidad de macOS: la app puede leer el archivo que el
        // usuario eligió, pero hdiutil es otro proceso y no hereda ese permiso. Por eso primero se
        // copia el .dmg a la carpeta de Barrica desde la propia app y se monta la copia.
        let staged = paths.downloads.appending(path: "gptk-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.copyItem(at: source, to: staged)
        } catch {
            throw BarricaError.unsupported(
                "macOS no deja a Barrica leer \(source.lastPathComponent) (\(error.localizedDescription)). " +
                "Permite el acceso en Ajustes del Sistema → Privacidad y seguridad → Archivos y carpetas → Barrica, " +
                "o mueve el .dmg a otra carpeta (por ejemplo, el Escritorio) y vuelve a intentarlo."
            )
        }
        defer { try? FileManager.default.removeItem(at: staged) }
        return try await importDiskImage(staged, name: source.lastPathComponent, depth: 0)
    }

    /// Monta un .dmg y busca `redist/lib`. Si dentro hay otro .dmg (el paquete completo del
    /// toolkit trae el entorno de evaluación aparte), prueba con ese.
    private func importDiskImage(_ image: URL, name: String, depth: Int) async throws -> GPTKInstall {
        let mountPoint = FileManager.default.temporaryDirectory
            .appending(path: "barrica-gptk-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        // El .dmg puede traer un acuerdo de licencia que hdiutil pide aceptar por stdin;
        // el usuario ya lo aceptó en Barrica.
        try await Shell.check(
            Shell.hdiutil,
            ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path, image.path],
            input: String(repeating: "Y\n", count: 4)
        )

        let result: Result<GPTKInstall, Error>
        if Self.findRedistLib(in: mountPoint) != nil {
            result = Result { try copy(from: mountPoint) }
        } else {
            var nestedInstall: GPTKInstall?
            if depth == 0 {
                for nested in Self.nestedDiskImages(in: mountPoint) {
                    if let install = try? await importDiskImage(nested, name: nested.lastPathComponent, depth: 1) {
                        nestedInstall = install
                        break
                    }
                }
            }
            result = nestedInstall.map { .success($0) } ?? .failure(BarricaError.unsupported(
                "\(name) no trae D3DMetal (no tiene redist/lib). En la página de descargas de Apple hay varios " +
                "archivos: el que sirve es «Evaluation environment for Windows games» (versión 3.0 o 4.0)."
            ))
        }
        _ = try? await Shell.run(Shell.hdiutil, ["detach", mountPoint.path, "-force"])
        try? FileManager.default.removeItem(at: mountPoint)
        return try result.get()
    }

    static func nestedDiskImages(in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [] }
        var images: [URL] = []
        for case let url as URL in enumerator {
            if enumerator.level > 3 { enumerator.skipDescendants(); continue }
            if url.pathExtension.lowercased() == "dmg" { images.append(url) }
        }
        return images
    }

    private func copy(from source: URL) throws -> GPTKInstall {
        guard let lib = Self.findRedistLib(in: source) else { throw BarricaError.gptkNotFound(source) }
        let rawVersion = Self.version(of: lib) ?? "unknown"
        let version = try PathSafety.validatedIdentifier(rawVersion, label: "versión de D3DMetal")
        let destination = paths.gptk.appending(path: version, directoryHint: .isDirectory)
        try PathSafety.ensureContained(destination, within: paths.gptk)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        try fm.copyItem(at: lib, to: destination.appending(path: "lib", directoryHint: .isDirectory))

        // d3d10.{dll,so} de D3DMetal son stubs: sin ellos, el d3d10 de Wine usa el d3d11 de D3DMetal.
        for stub in ["wine/x86_64-windows/d3d10.dll", "wine/x86_64-unix/d3d10.so"] {
            try? fm.removeItem(at: destination.appending(path: "lib/\(stub)"))
        }
        try Self.relinkUnixLibraries(in: destination.appending(path: "lib", directoryHint: .isDirectory))
        // Avisos legales del paquete original junto a la copia.
        let volumeRoot = lib.deletingLastPathComponent().deletingLastPathComponent()
        for name in (try? fm.contentsOfDirectory(atPath: volumeRoot.path)) ?? []
        where name.range(of: #"^(License|Read ?Me|Acknowledgements)"#, options: .regularExpression) != nil {
            try? fm.copyItem(at: volumeRoot.appending(path: name), to: destination.appending(path: name))
        }
        return GPTKInstall(version: version, root: destination)
    }

    /// En el GPTK, `wine/x86_64-unix/*.so` son enlaces a `../../external/libd3dshared.dylib`, y
    /// libd3dshared busca `@rpath/D3DMetal.framework` junto a sí misma. Si una copia los convirtió
    /// en archivos sueltos, D3DMetal no carga («Failed to dlopen D3DMetal»): se vuelven a enlazar.
    static func relinkUnixLibraries(in lib: URL) throws {
        let fm = FileManager.default
        let shared = lib.appending(path: "external/libd3dshared.dylib")
        let unix = lib.appending(path: "wine/x86_64-unix", directoryHint: .isDirectory)
        guard let sharedSize = (try? fm.attributesOfItem(atPath: shared.path))?[.size] as? Int else { return }
        for name in (try? fm.contentsOfDirectory(atPath: unix.path)) ?? [] where name.hasSuffix(".so") {
            let file = unix.appending(path: name)
            let attributes = try fm.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  attributes[.size] as? Int == sharedSize,
                  fm.contentsEqual(atPath: file.path, andPath: shared.path)
            else { continue }
            try fm.removeItem(at: file)
            try fm.createSymbolicLink(atPath: file.path, withDestinationPath: "../../external/libd3dshared.dylib")
        }
    }

    static func isValid(lib: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: lib.appending(path: "external/D3DMetal.framework").path)
            && fm.fileExists(atPath: lib.appending(path: "external/libd3dshared.dylib").path)
            && fm.fileExists(atPath: lib.appending(path: "wine/x86_64-windows").path)
    }

    /// Busca `redist/lib` (o una carpeta `lib` válida) hasta cuatro niveles por debajo.
    static func findRedistLib(in root: URL) -> URL? {
        if isValid(lib: root) { return root }
        let direct = root.appending(path: "redist/lib", directoryHint: .isDirectory)
        if isValid(lib: direct) { return direct }
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return nil }
        for case let url as URL in enumerator {
            if enumerator.level > 4 { enumerator.skipDescendants(); continue }
            if url.lastPathComponent == "lib", isValid(lib: url) { return url }
            if url.pathExtension == "framework" { enumerator.skipDescendants() }
        }
        return nil
    }

    static func version(of lib: URL) -> String? {
        let resources = lib.appending(path: "external/D3DMetal.framework/Versions/A/Resources")
        for name in ["version.plist", "Info.plist"] {
            if let plist = NSDictionary(contentsOf: resources.appending(path: name)),
               let version = plist["CFBundleShortVersionString"] as? String {
                return version
            }
        }
        return nil
    }
}
