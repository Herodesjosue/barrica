import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String

    public var succeeded: Bool { status == 0 }
}

/// Ejecuta procesos auxiliares (tar, xattr, hdiutil, wine) y espera a que terminen.
///
/// La salida va a un archivo temporal en vez de a un Pipe: wineboot escribe mucho y un
/// pipe lleno bloquearía al proceso hijo.
public enum Shell {
    public static func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        input: String? = nil
    ) async throws -> CommandResult {
        let outputURL = FileManager.default.temporaryDirectory
            .appending(path: "barrica-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let handle = try FileHandle(forWritingTo: outputURL)
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardOutput = handle
        process.standardError = handle
        let stdin = input.map { _ in Pipe() }
        process.standardInput = stdin ?? FileHandle.nullDevice

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
                if let stdin, let input {
                    stdin.fileHandleForWriting.write(Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()
                }
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        let data = (try? Data(contentsOf: outputURL)) ?? Data()
        return CommandResult(status: status, output: String(decoding: data, as: UTF8.self))
    }

    /// Como `run`, pero lanza `BarricaError.commandFailed` si el código de salida no es 0.
    @discardableResult
    public static func check(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        input: String? = nil
    ) async throws -> CommandResult {
        let result = try await run(
            executable, arguments, environment: environment, currentDirectory: currentDirectory, input: input
        )
        guard result.succeeded else {
            let name = ([executable.lastPathComponent] + arguments.prefix(2)).joined(separator: " ")
            throw BarricaError.commandFailed(name, status: result.status, output: result.output)
        }
        return result
    }

    static let tar = URL(fileURLWithPath: "/usr/bin/tar")
    static let xattr = URL(fileURLWithPath: "/usr/bin/xattr")
    static let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
    static let arch = URL(fileURLWithPath: "/usr/bin/arch")
}
