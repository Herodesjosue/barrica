import Foundation

/// Un ejecutable candidato encontrado al escanear el disco C: de una botella.
public struct DiscoveredExecutable: Sendable, Hashable, Identifiable {
    public var id: String { executableURL.path }
    public let name: String
    public let executableURL: URL
    public let windowsPath: String
    public let matchedProfile: CompatProfile?

    public init(name: String, executableURL: URL, windowsPath: String, matchedProfile: CompatProfile?) {
        self.name = name
        self.executableURL = executableURL
        self.windowsPath = windowsPath
        self.matchedProfile = matchedProfile
    }
}

/// Escanea una botella (Program Files, Games, Steam) para descubrir juegos y apps instaladas.
public enum BottleScanner {
    private static let ignoredSubstrings = [
        "unins", "uninstall", "setup", "install", "redist", "vcredist",
        "dxsetup", "directx", "physx", "dotnet", "crashhandler", "crashpad",
        "crashreport", "updater", "webhelper", "steamerrorreporter", "steamservice",
        "easyanticheat", "battleye", "ue4prereq", "ueprereq", "vc_redist", "7z"
    ]

    public static func scan(bottle: Bottle, barrica: Barrica) -> [DiscoveredExecutable] {
        let driveC = barrica.bottles.driveC(for: bottle)
        let searchRoots = [
            driveC.appending(path: "Program Files (x86)/Steam/steamapps/common", directoryHint: .isDirectory),
            driveC.appending(path: "Program Files/Steam/steamapps/common", directoryHint: .isDirectory),
            driveC.appending(path: "Games", directoryHint: .isDirectory),
            driveC.appending(path: "Program Files", directoryHint: .isDirectory),
            driveC.appending(path: "Program Files (x86)", directoryHint: .isDirectory),
        ]

        let existingPaths: Set<String> = Set(
            ((try? barrica.library.list()) ?? [])
                .filter { $0.bottleID == bottle.id }
                .compactMap { try? barrica.executableURL(for: $0).standardizedFileURL.path.lowercased() }
        )

        var seen: Set<String> = []
        var discovered: [DiscoveredExecutable] = []
        let fm = FileManager.default
        let driveCPath = driveC.standardizedFileURL.path

        for root in searchRoots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                if enumerator.level > 4 {
                    enumerator.skipDescendants()
                    continue
                }
                guard url.pathExtension.lowercased() == "exe" else { continue }
                let lowerName = url.deletingPathExtension().lastPathComponent.lowercased()
                if ignoredSubstrings.contains(where: { lowerName.contains($0) }) { continue }

                let canonical = url.standardizedFileURL.path.lowercased()
                if seen.contains(canonical) || existingPaths.contains(canonical) { continue }
                seen.insert(canonical)

                guard PEFile.machine(of: url) != nil else { continue }
                let profile = barrica.compat.match(executable: url)
                let winPath = windowsPath(for: url, driveCPath: driveCPath)
                let displayName = profile?.name ?? url.deletingPathExtension().lastPathComponent
                discovered.append(DiscoveredExecutable(
                    name: displayName,
                    executableURL: url,
                    windowsPath: winPath,
                    matchedProfile: profile
                ))
            }
        }

        // Priorizar los reconocidos en CompatDB, luego orden alfabético.
        return discovered.sorted { lhs, rhs in
            if (lhs.matchedProfile != nil) != (rhs.matchedProfile != nil) {
                return lhs.matchedProfile != nil
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func windowsPath(for url: URL, driveCPath: String) -> String {
        let prefix = driveCPath.hasSuffix("/") ? driveCPath : driveCPath + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(prefix) else { return path }
        let relative = String(path.dropFirst(prefix.count)).replacingOccurrences(of: "/", with: "\\")
        return "C:\\\(relative)"
    }
}
