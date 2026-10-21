import Foundation

/// Un proceso de Wine en marcha (un juego, Steam, un instalador).
///
/// La salida se guarda en un log y además se emite línea a línea por `lines` para la app.
public final class WineProcess: @unchecked Sendable {
    public let logURL: URL
    public let lines: AsyncStream<String>

    private let process: Process
    private let lock = NSLock()
    private var exitStatus: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var pending = Data()
    private var streamFinished = false
    private let continuation: AsyncStream<String>.Continuation
    private let logHandle: FileHandle

    init(executable: URL, arguments: [String], environment: [String: String], currentDirectory: URL, logURL: URL) throws {
        self.logURL = logURL
        try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        logHandle = try FileHandle(forWritingTo: logURL)
        (lines, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .bufferingNewest(2000))

        process = Process()
        // Directo al binario de Wine: si pasara por /bin/sh, SIP borraría las variables DYLD_*.
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = currentDirectory
        process.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                self?.reachedEndOfOutput()
            } else {
                self?.consume(data)
            }
        }
        process.terminationHandler = { [weak self] process in
            self?.finish(status: process.terminationStatus)
        }

        let header = "# \(executable.path) \(arguments.joined(separator: " "))\n# \(ISO8601DateFormatter().string(from: Date()))\n"
        try logHandle.write(contentsOf: Data(header.utf8))
        try process.run()
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    public var isRunning: Bool {
        lock.withLock { exitStatus == nil }
    }

    /// SIGTERM al proceso. Para cerrar todo lo que corre en la botella, `WineRunner.killServer()`.
    public func terminate() {
        if process.isRunning { process.terminate() }
    }

    public func waitUntilExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let exitStatus {
                lock.unlock()
                continuation.resume(returning: exitStatus)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    // La salida puede seguir llegando después de que el proceso termine: wineserver y los
    // procesos hijos heredan el pipe. Por eso el log se cierra al llegar a EOF y no al terminar,
    // y las líneas se emiten dentro del lock para que nada corte el stream a medias.
    private func consume(_ data: Data) {
        lock.withLock {
            try? logHandle.write(contentsOf: data)
            guard !streamFinished else { return }
            pending.append(data)
            while let newline = pending.firstIndex(of: 0x0A) {
                continuation.yield(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                pending.removeSubrange(pending.startIndex...newline)
            }
        }
    }

    private func reachedEndOfOutput() {
        lock.withLock { try? logHandle.close() }
        finishStream()
    }

    private func finishStream() {
        lock.withLock {
            guard !streamFinished else { return }
            streamFinished = true
            if !pending.isEmpty {
                continuation.yield(String(decoding: pending, as: UTF8.self))
                pending.removeAll()
            }
            continuation.finish()
        }
    }

    private func finish(status: Int32) {
        let resumed: [CheckedContinuation<Int32, Never>] = lock.withLock {
            exitStatus = status
            defer { waiters.removeAll() }
            return waiters
        }
        for waiter in resumed { waiter.resume(returning: status) }
        // Lo que quedaba en el pipe llega justo después de terminar. Si el EOF no llega (wineserver
        // sigue con el pipe abierto), el stream se cierra igual medio segundo después.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { self.finishStream() }
    }
}
