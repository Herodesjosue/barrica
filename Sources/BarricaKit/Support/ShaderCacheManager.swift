import Darwin
import Foundation

/// Resumen del espacio ocupado por los cachés de shaders (Metal, DXMT, DXVK, D3D).
public struct ShaderCacheSummary: Sendable, Equatable {
    public let totalBytes: Int64
    public let itemCount: Int

    public init(totalBytes: Int64, itemCount: Int) {
        self.totalBytes = totalBytes
        self.itemCount = itemCount
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }
}

/// Inspecciona y limpia de forma segura cachés de shaders de Metal, D3DMetal, DXMT y DXVK.
public enum ShaderCacheManager {
    /// Directorio de caché por usuario de macOS (`DARWIN_USER_CACHE_DIR`).
    public static func darwinUserCacheDirectory() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count)
        guard len > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let path = String(decoding: bytes, as: UTF8.self)
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Carpetas y archivos de caché de shaders dentro de una botella (D3DSCache, DXVK/DXMT caches)
    /// y opcionalmente el caché de Metal del usuario.
    public static func cacheLocations(bottlePrefixes: [URL], includeSystemMetalCache: Bool = true) -> [URL] {
        let fm = FileManager.default
        var targets: [URL] = []

        if includeSystemMetalCache, let userCache = darwinUserCacheDirectory() {
            for name in ["com.apple.metal", "com.apple.gpuarchiver"] {
                let candidate = userCache.appending(path: name, directoryHint: .isDirectory)
                if fm.fileExists(atPath: candidate.path) {
                    targets.append(candidate)
                }
            }
        }

        for prefix in bottlePrefixes {
            let usersDir = prefix.appending(path: "drive_c/users", directoryHint: .isDirectory)
            let userFolders = (try? fm.contentsOfDirectory(at: usersDir, includingPropertiesForKeys: nil)) ?? []
            for user in userFolders {
                let d3dCache = user.appending(path: "AppData/Local/D3DSCache", directoryHint: .isDirectory)
                if fm.fileExists(atPath: d3dCache.path) {
                    targets.append(d3dCache)
                }
            }
            if let enumerator = fm.enumerator(
                at: prefix,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let url as URL in enumerator {
                    if enumerator.level > 6 {
                        enumerator.skipDescendants()
                        continue
                    }
                    let ext = url.pathExtension.lowercased()
                    if ext == "dxvk-cache" || ext == "dxmt-cache" {
                        targets.append(url)
                    }
                }
            }
        }
        return targets
    }

    public static func inspect(bottlePrefixes: [URL], includeSystemMetalCache: Bool = true) -> ShaderCacheSummary {
        let targets = cacheLocations(bottlePrefixes: bottlePrefixes, includeSystemMetalCache: includeSystemMetalCache)
        var total: Int64 = 0
        for url in targets {
            total += sizeOfItem(at: url)
        }
        return ShaderCacheSummary(totalBytes: total, itemCount: targets.count)
    }

    /// Limpia el contenido de los cachés de shaders sin borrar carpetas del sistema.
    @discardableResult
    public static func clear(bottlePrefixes: [URL], includeSystemMetalCache: Bool = true) -> Int64 {
        let fm = FileManager.default
        let targets = cacheLocations(bottlePrefixes: bottlePrefixes, includeSystemMetalCache: includeSystemMetalCache)
        var freed: Int64 = 0
        for target in targets {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: target.path, isDirectory: &isDir) else { continue }
            freed += sizeOfItem(at: target)
            if isDir.boolValue {
                let children = (try? fm.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)) ?? []
                for child in children {
                    try? fm.removeItem(at: child)
                }
            } else {
                try? fm.removeItem(at: target)
            }
        }
        return freed
    }

    private static func sizeOfItem(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Int64(size)
        }
        var total: Int64 = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let file as URL in enumerator {
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if values?.isRegularFile == true {
                    total += Int64(values?.fileSize ?? 0)
                }
            }
        }
        return total
    }
}
