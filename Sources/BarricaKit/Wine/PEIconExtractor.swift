import Foundation

/// Extrae el recurso de icono principal (`RT_GROUP_ICON` + `RT_ICON`) de un ejecutable
/// PE de Windows (32 o 64 bits) y lo ensambla en un archivo `.ico` válido en memoria,
/// que AppKit (`NSImage(data:)`) decodifica de forma nativa.
public enum PEIconExtractor {
    private static let rtIcon: UInt32 = 3
    private static let rtGroupIcon: UInt32 = 14

    private struct Section {
        let virtualAddress: UInt32
        let virtualSize: UInt32
        let rawSize: UInt32
        let rawPointer: UInt32
    }

    private struct DirEntry {
        let id: UInt32
        let isSubdirectory: Bool
        let offset: UInt32
    }

    /// Devuelve los bytes de un archivo `.ico` con las resoluciones embebidas en el `.exe`,
    /// o `nil` si el archivo no es un PE válido o no contiene iconos.
    public static func extractICOData(from url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count >= 64,
              data[0] == 0x4D, data[1] == 0x5A // "MZ"
        else { return nil }

        let peOffset = Int(data.loadLittleEndian(UInt32.self, at: 0x3C))
        guard peOffset >= 0, peOffset + 24 <= data.count,
              data[peOffset] == 0x50, data[peOffset + 1] == 0x45,
              data[peOffset + 2] == 0x00, data[peOffset + 3] == 0x00 // "PE\0\0"
        else { return nil }

        let coffOffset = peOffset + 4
        let sectionCount = Int(data.loadLittleEndian(UInt16.self, at: coffOffset + 2))
        let optHeaderSize = Int(data.loadLittleEndian(UInt16.self, at: coffOffset + 16))
        let optOffset = coffOffset + 20
        guard optOffset + optHeaderSize <= data.count, optHeaderSize >= 2 else { return nil }

        let magic = data.loadLittleEndian(UInt16.self, at: optOffset)
        let dataDirOffset: Int
        switch magic {
        case 0x010B: dataDirOffset = optOffset + 96   // PE32 (32-bit)
        case 0x020B: dataDirOffset = optOffset + 112  // PE32+ (64-bit)
        default: return nil
        }

        // Data Directory #2 = Resource Table (8 bytes por entrada)
        let rsrcDirEntryOffset = dataDirOffset + 2 * 8
        guard rsrcDirEntryOffset + 8 <= optOffset + optHeaderSize else { return nil }
        let rsrcRVA = data.loadLittleEndian(UInt32.self, at: rsrcDirEntryOffset)
        let rsrcSize = data.loadLittleEndian(UInt32.self, at: rsrcDirEntryOffset + 4)
        guard rsrcRVA != 0, rsrcSize != 0 else { return nil }

        // Tabla de secciones
        let sectionsOffset = optOffset + optHeaderSize
        guard sectionsOffset + sectionCount * 40 <= data.count else { return nil }
        var sections: [Section] = []
        sections.reserveCapacity(sectionCount)
        for i in 0..<sectionCount {
            let base = sectionsOffset + i * 40
            sections.append(Section(
                virtualAddress: data.loadLittleEndian(UInt32.self, at: base + 12),
                virtualSize: data.loadLittleEndian(UInt32.self, at: base + 8),
                rawSize: data.loadLittleEndian(UInt32.self, at: base + 16),
                rawPointer: data.loadLittleEndian(UInt32.self, at: base + 20)
            ))
        }

        func fileOffset(forRVA rva: UInt32) -> Int? {
            for s in sections {
                let span = max(s.virtualSize, s.rawSize)
                if rva >= s.virtualAddress && rva < s.virtualAddress &+ span {
                    let delta = rva - s.virtualAddress
                    guard delta < s.rawSize else { return nil }
                    let off = Int(s.rawPointer) + Int(delta)
                    return off < data.count ? off : nil
                }
            }
            return nil
        }

        guard let rsrcBase = fileOffset(forRVA: rsrcRVA) else { return nil }

        func readEntries(atDirRelOffset rel: UInt32) -> [DirEntry] {
            let dirOff = rsrcBase + Int(rel)
            guard dirOff >= 0, dirOff + 16 <= data.count else { return [] }
            let namedCount = Int(data.loadLittleEndian(UInt16.self, at: dirOff + 12))
            let idCount = Int(data.loadLittleEndian(UInt16.self, at: dirOff + 14))
            let total = namedCount + idCount
            guard total > 0, total < 4096, dirOff + 16 + total * 8 <= data.count else { return [] }
            var entries: [DirEntry] = []
            entries.reserveCapacity(total)
            for i in 0..<total {
                let eOff = dirOff + 16 + i * 8
                let nameOrID = data.loadLittleEndian(UInt32.self, at: eOff)
                let offsetToData = data.loadLittleEndian(UInt32.self, at: eOff + 4)
                entries.append(DirEntry(
                    id: nameOrID,
                    isSubdirectory: (offsetToData & 0x8000_0000) != 0,
                    offset: offsetToData & 0x7FFF_FFFF
                ))
            }
            return entries
        }

        func readLeafData(atRelOffset rel: UInt32) -> Data? {
            let leafOff = rsrcBase + Int(rel)
            guard leafOff >= 0, leafOff + 16 <= data.count else { return nil }
            let dataRVA = data.loadLittleEndian(UInt32.self, at: leafOff)
            let size = Int(data.loadLittleEndian(UInt32.self, at: leafOff + 4))
            guard size > 0, let rawOff = fileOffset(forRVA: dataRVA), rawOff + size <= data.count else {
                return nil
            }
            return data.subdata(in: rawOff..<(rawOff + size))
        }

        // Nivel 1: tipos de recurso
        let rootEntries = readEntries(atDirRelOffset: 0)
        guard let groupType = rootEntries.first(where: { $0.id == rtGroupIcon && $0.isSubdirectory }),
              let iconType = rootEntries.first(where: { $0.id == rtIcon && $0.isSubdirectory })
        else { return nil }

        // Nivel 2 de RT_GROUP_ICON: tomamos el primer grupo de iconos (icono principal de la app)
        let groupItems = readEntries(atDirRelOffset: groupType.offset)
        guard let firstGroup = groupItems.first(where: { $0.isSubdirectory }) else { return nil }
        let groupLangs = readEntries(atDirRelOffset: firstGroup.offset)
        guard let groupLeaf = groupLangs.first(where: { !$0.isSubdirectory }),
              let groupData = readLeafData(atRelOffset: groupLeaf.offset),
              groupData.count >= 6
        else { return nil }

        let iconCount = Int(groupData.loadLittleEndian(UInt16.self, at: 4))
        guard iconCount > 0, groupData.count >= 6 + iconCount * 14 else { return nil }

        // Indexar todos los RT_ICON por ID
        var iconMap: [UInt16: Data] = [:]
        for item in readEntries(atDirRelOffset: iconType.offset) where item.isSubdirectory {
            let langs = readEntries(atDirRelOffset: item.offset)
            if let leaf = langs.first(where: { !$0.isSubdirectory }),
               let payload = readLeafData(atRelOffset: leaf.offset) {
                iconMap[UInt16(truncatingIfNeeded: item.id)] = payload
            }
        }

        // Recolectar entradas válidas del grupo
        struct ResolvedIcon {
            let header12: Data // primeros 12 bytes de GRPICONDIRENTRY
            let payload: Data
        }
        var resolved: [ResolvedIcon] = []
        for i in 0..<iconCount {
            let entryOff = 6 + i * 14
            let nID = groupData.loadLittleEndian(UInt16.self, at: entryOff + 12)
            guard let payload = iconMap[nID], !payload.isEmpty else { continue }
            var header12 = groupData.subdata(in: entryOff..<(entryOff + 12))
            // Asegurar que dwBytesInRes coincida con el tamaño real del payload
            let actualLen = UInt32(payload.count).littleEndian
            withUnsafeBytes(of: actualLen) { bytes in
                header12.replaceSubrange(8..<12, with: bytes)
            }
            resolved.append(ResolvedIcon(header12: header12, payload: payload))
        }
        guard !resolved.isEmpty else { return nil }

        // Ensamblar archivo .ico estándar:
        // ICONDIR (6 bytes) + N * ICONDIRENTRY (16 bytes) + payloads
        var ico = Data()
        ico.append(contentsOf: [0x00, 0x00, 0x01, 0x00]) // reserved=0, type=1 (ICO)
        var countLE = UInt16(resolved.count).littleEndian
        withUnsafeBytes(of: &countLE) { ico.append(contentsOf: $0) }

        var nextOffset = UInt32(6 + resolved.count * 16)
        for item in resolved {
            ico.append(item.header12)
            var offLE = nextOffset.littleEndian
            withUnsafeBytes(of: &offLE) { ico.append(contentsOf: $0) }
            nextOffset &+= UInt32(item.payload.count)
        }
        for item in resolved {
            ico.append(item.payload)
        }
        return ico
    }
}
