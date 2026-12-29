import Foundation

/// Información de una nueva versión de Barrica publicada en GitHub Releases.
public struct AppUpdateRelease: Sendable, Hashable {
    public let version: String
    public let tag: String
    public let releaseURL: URL
    public let downloadURL: URL?

    public init(version: String, tag: String, releaseURL: URL, downloadURL: URL?) {
        self.version = version
        self.tag = tag
        self.releaseURL = releaseURL
        self.downloadURL = downloadURL
    }
}

/// Comprueba si existe una versión más reciente de la app Barrica en GitHub Releases.
public enum AppUpdateClient {
    public static let defaultReleasesAPI = EngineReleaseClient.defaultReleasesAPI

    public static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0"
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let html_url: URL
        let assets: [Asset]
    }

    public static func checkLatest(
        currentVersion: String = currentVersion,
        apiURL: URL = defaultReleasesAPI
    ) async throws -> AppUpdateRelease? {
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Barrica", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return try parseLatestUpdate(from: data, currentVersion: currentVersion)
    }

    public static func parseLatestUpdate(from data: Data, currentVersion: String) throws -> AppUpdateRelease? {
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        let appReleases = releases.filter {
            !$0.draft && !$0.prerelease && $0.tag_name.hasPrefix("v")
        }
        var best: AppUpdateRelease?
        for rel in appReleases {
            let cleanVersion = String(rel.tag_name.dropFirst())
            guard isVersion(cleanVersion, newerThan: currentVersion) else { continue }
            if let existing = best, !isVersion(cleanVersion, newerThan: existing.version) {
                continue
            }
            let zip = rel.assets.first { $0.name.hasSuffix(".zip") }?.browser_download_url
            best = AppUpdateRelease(
                version: cleanVersion,
                tag: rel.tag_name,
                releaseURL: rel.html_url,
                downloadURL: zip
            )
        }
        return best
    }

    public static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let l = lhs.split(separator: ".").compactMap { Int($0) }
        let r = rhs.split(separator: ".").compactMap { Int($0) }
        let count = max(l.count, r.count)
        for i in 0..<count {
            let lv = i < l.count ? l[i] : 0
            let rv = i < r.count ? r[i] : 0
            if lv != rv { return lv > rv }
        }
        return false
    }
}
