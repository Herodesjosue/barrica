import Foundation

/// Un motor precompilado disponible para descarga desde GitHub Releases.
public struct RemoteEngineRelease: Sendable, Hashable, Identifiable {
    public let id: String
    public let tag: String
    public let name: String
    public let archiveName: String
    public let downloadURL: URL
    public let sha256URL: URL?
    public let sizeBytes: Int64
    public let publishedAt: String

    public init(
        id: String,
        tag: String,
        name: String,
        archiveName: String,
        downloadURL: URL,
        sha256URL: URL?,
        sizeBytes: Int64,
        publishedAt: String
    ) {
        self.id = id
        self.tag = tag
        self.name = name
        self.archiveName = archiveName
        self.downloadURL = downloadURL
        self.sha256URL = sha256URL
        self.sizeBytes = sizeBytes
        self.publishedAt = publishedAt
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

/// Descubre, descarga y verifica (SHA-256) motores publicados en GitHub Releases.
public enum EngineReleaseClient {
    public static let defaultReleasesAPI = URL(
        string: "https://api.github.com/repos/Herodesjosue/barrica/releases"
    )!

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int64
            let browser_download_url: URL
        }
        let tag_name: String
        let name: String?
        let draft: Bool
        let published_at: String?
        let assets: [Asset]
    }

    /// Lista los motores `.tar.xz` publicados en el repositorio.
    public static func listAvailable(apiURL: URL = defaultReleasesAPI) async throws -> [RemoteEngineRelease] {
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Barrica", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw BarricaError.unsupported("No se pudo consultar la lista de motores en GitHub.")
        }
        return try parseReleasesJSON(data)
    }

    /// Parsea la respuesta JSON de la API de GitHub Releases extrayendo solo artefactos de motor.
    public static func parseReleasesJSON(_ data: Data) throws -> [RemoteEngineRelease] {
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        var results: [RemoteEngineRelease] = []

        for release in releases where !release.draft {
            let archives = release.assets.filter {
                $0.name.hasPrefix("barrica-wine-") && $0.name.hasSuffix(".tar.xz")
            }
            for archive in archives {
                let engineID = String(archive.name.dropLast(".tar.xz".count))
                let checksumAsset = release.assets.first { $0.name == "\(archive.name).sha256" }
                results.append(RemoteEngineRelease(
                    id: engineID,
                    tag: release.tag_name,
                    name: release.name ?? engineID,
                    archiveName: archive.name,
                    downloadURL: archive.browser_download_url,
                    sha256URL: checksumAsset?.browser_download_url,
                    sizeBytes: archive.size,
                    publishedAt: release.published_at ?? ""
                ))
            }
        }
        return results
    }

    /// Extrae el hash SHA-256 (64 caracteres hex) de un archivo `.sha256` estándar.
    public static func parseSHA256(_ text: String) -> String? {
        let firstToken = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .first
            .map(String.init)
        guard let token = firstToken,
              token.count == 64,
              token.range(of: #"^[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil
        else { return nil }
        return token.lowercased()
    }

    /// Descarga un motor, comprueba su SHA-256 (si el release lo publica) y lo instala en `EngineStore`.
    @discardableResult
    public static func downloadAndInstall(
        _ release: RemoteEngineRelease,
        barrica: Barrica,
        log: @Sendable (String) -> Void = { _ in }
    ) async throws -> Engine {
        try barrica.paths.createDirectories()

        var expectedSHA256: String?
        if let shaURL = release.sha256URL {
            log("Obteniendo suma SHA-256…")
            let (shaData, shaResp) = try await URLSession.shared.data(from: shaURL)
            guard let http = shaResp as? HTTPURLResponse, http.statusCode == 200,
                  let parsed = parseSHA256(String(decoding: shaData, as: UTF8.self))
            else {
                throw BarricaError.unsupported("No se pudo validar el archivo SHA-256 de \(release.archiveName).")
            }
            expectedSHA256 = parsed
        }

        let safeName = PathSafety.sanitizeFileName(release.archiveName)
        let destination = barrica.paths.downloads.appending(path: safeName)

        // Si ya está en caché y coincide su SHA-256, reutilizamos sin volver a descargar.
        let needsDownload: Bool
        if FileManager.default.fileExists(atPath: destination.path), let expectedSHA256 {
            needsDownload = (try? Checksum.sha256(of: destination)) != expectedSHA256
        } else {
            needsDownload = true
        }

        if needsDownload {
            log("Descargando \(release.archiveName) (\(release.formattedSize))…")
            let (tempURL, response) = try await URLSession.shared.download(from: release.downloadURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw BarricaError.unsupported("Error al descargar \(release.archiveName) desde GitHub.")
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: tempURL, to: destination)
        }

        log("Verificando e instalando \(release.id)…")
        return try await barrica.engines.install(archive: destination, sha256: expectedSHA256)
    }
}
