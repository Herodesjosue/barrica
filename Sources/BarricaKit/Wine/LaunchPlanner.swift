import Foundation

/// Cómo se va a ejecutar algo: la capa gráfica ya resuelta y las variables de entorno de Wine.
public struct LaunchPlan: Sendable, Equatable {
    /// Nunca `.auto`.
    public var backend: GraphicsBackend
    public var environment: [String: String]
    /// Avisos para mostrar al usuario (p. ej. «D3DMetal solo es de 64 bits»).
    public var notes: [String]
}

public enum LaunchPlanner {
    public static func plan(
        engine: Engine,
        settings: LaunchSettings,
        machine: PEMachine?,
        gptk: GPTKInstall?
    ) throws -> LaunchPlan {
        var notes: [String] = []
        var environment: [String: String] = [:]
        var prepend: [URL] = []
        let is64Bit = machine?.is64Bit ?? true

        var backend = settings.graphics
        if !engine.supports(.dllPathPrepend) {
            if backend != .auto && backend != .engineDefault {
                notes.append("\(engine.manifest.name) no permite elegir la capa gráfica; se usa la que trae.")
            }
            backend = .engineDefault
        } else if backend == .engineDefault {
            backend = .auto
        }

        if backend == .auto {
            if is64Bit, gptk != nil, engine.supports(.d3dmetal) {
                backend = .d3dmetal
            } else if engine.supports(.dxmt), engine.component("dxmt") != nil {
                backend = .dxmt
            } else {
                backend = .wined3d
            }
        }

        switch backend {
        case .d3dmetal:
            guard engine.supports(.d3dmetal) else {
                throw BarricaError.unsupported("El motor \(engine.manifest.name) no es compatible con D3DMetal.")
            }
            guard let gptk else {
                throw BarricaError.unsupported("Falta D3DMetal: importa el Game Porting Toolkit de Apple (barrica gptk import).")
            }
            if !is64Bit {
                notes.append("D3DMetal solo traduce juegos de 64 bits; este .exe de 32 bits usará WineD3D.")
            }
            prepend.append(gptk.dllPath)
            environment["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = gptk.libd3dshared.path
            environment["D3DM_MTL4"] = settings.d3dmetalMetal4 ? "1" : "0"
        case .dxmt:
            guard let dxmt = engine.component("dxmt") else {
                throw BarricaError.unsupported("El motor \(engine.manifest.name) no trae DXMT.")
            }
            prepend.append(dxmt)
        case .dxvk:
            guard let dxvk = engine.component("dxvk") else {
                throw BarricaError.unsupported("El motor \(engine.manifest.name) no trae DXVK.")
            }
            prepend.append(dxvk)
            environment["DXVK_ASYNC"] = "1"
        case .wined3d, .engineDefault, .auto:
            break
        }

        if !prepend.isEmpty {
            environment["WINEDLLPATH_PREPEND"] = prepend.map(\.path).joined(separator: ":")
        }

        switch settings.sync {
        case .msync:
            environment["WINEMSYNC"] = "1"
            // D3DMetal decide su modo de espera mirando WINEESYNC (CrossOver 26 no tiene esync).
            environment["WINEESYNC"] = "1"
        case .esync:
            environment["WINEESYNC"] = "1"
        case .none:
            break
        }
        if settings.advertiseAVX { environment["ROSETTA_ADVERTISE_AVX"] = "1" }
        if settings.metalHUD { environment["MTL_HUD_ENABLED"] = "1" }
        environment["WINEDEBUG"] = settings.wineDebug
        if !settings.dllOverrides.isEmpty {
            environment["WINEDLLOVERRIDES"] = settings.dllOverrides
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: ";")
        }
        environment.merge(settings.environment) { _, user in user }

        return LaunchPlan(backend: backend, environment: environment, notes: notes)
    }
}
