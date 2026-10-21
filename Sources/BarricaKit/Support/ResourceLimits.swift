import Darwin

public enum ResourceLimits {
    /// Sube el límite de archivos abiertos del proceso actual; los procesos de Wine lo heredan.
    ///
    /// Una app abierta desde el Finder arranca con 256 descriptores, y Wine con esync se
    /// queda sin ellos enseguida. El tope real es `kern.maxfilesperproc`: pedir más falla.
    @discardableResult
    public static func raiseOpenFileLimit() -> rlim_t {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return 0 }

        var maxPerProcess: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let ceiling: rlim_t = sysctlbyname("kern.maxfilesperproc", &maxPerProcess, &size, nil, 0) == 0
            ? rlim_t(maxPerProcess) : 10240
        let target = min(limit.rlim_max, ceiling)
        if limit.rlim_cur < target {
            limit.rlim_cur = target
            if setrlimit(RLIMIT_NOFILE, &limit) != 0 { _ = getrlimit(RLIMIT_NOFILE, &limit) }
        }
        return limit.rlim_cur
    }
}
