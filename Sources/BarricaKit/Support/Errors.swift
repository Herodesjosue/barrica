import Foundation

public enum BarricaError: LocalizedError, Equatable {
    case engineNotFound(String)
    case invalidEngine(URL, String)
    case bottleNotFound(String)
    case gameNotFound(String)
    case ambiguous(String, ids: [UUID])
    case checksumMismatch(expected: String, actual: String)
    case commandFailed(String, status: Int32, output: String)
    case gptkNotFound(URL)
    case gptkLicenseNotAccepted
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .engineNotFound(let id):
            return "No hay ningún motor con id «\(id)»."
        case .invalidEngine(let url, let reason):
            return "\(url.path) no es un motor válido: \(reason)."
        case .bottleNotFound(let id):
            return "No hay ninguna botella «\(id)»."
        case .gameNotFound(let id):
            return "No hay ningún juego «\(id)»."
        case .ambiguous(let query, let ids):
            let list = ids.map { String($0.uuidString.prefix(8)) }.joined(separator: ", ")
            return "Hay varios «\(query)» (\(list)); usa el id."
        case .checksumMismatch(let expected, let actual):
            return "El SHA-256 no coincide (esperado \(expected), obtenido \(actual))."
        case .commandFailed(let command, let status, let output):
            let tail = output.split(separator: "\n").suffix(15).joined(separator: "\n")
            return "\(command) terminó con código \(status).\n\(tail)"
        case .gptkNotFound(let url):
            return "No encontré redist/lib del Game Porting Toolkit en \(url.path)."
        case .gptkLicenseNotAccepted:
            return "Para usar D3DMetal hay que aceptar antes la licencia de Apple del Game Porting Toolkit."
        case .unsupported(let reason):
            return reason
        }
    }
}
