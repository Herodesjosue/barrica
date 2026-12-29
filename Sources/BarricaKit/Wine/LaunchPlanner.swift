import Foundation

/// Cómo se va a ejecutar algo: la capa gráfica ya resuelta y las variables de entorno de Wine.
public struct LaunchPlan: Sendable, Equatable {
    /// Nunca `.auto`.
    public var backend: GraphicsBackend
    public var environment: [String: String]
    /// Avisos para mostrar al usuario (p. ej. «D3DMetal solo es de 64 bits»).
    public var notes: [String]
    /// Nombre del perfil de compatibilidad aplicado automáticamente, si coincidió alguno.
    public var matchedProfile: String?
    /// Argumentos extra sugeridos por el perfil de compatibilidad.
    public var extraArguments: [String]

    public init(
        backend: GraphicsBackend,
        environment: [String: String],
        notes: [String],
        matchedProfile: String? = nil,
        extraArguments: [String] = []
    ) {
        self.backend = backend
        self.environment = environment
        self.notes = notes
        self.matchedProfile = matchedProfile
        self.extraArguments = extraArguments
    }
}

public enum LaunchPlanner {
    public static func plan(
        engine: Engine,
        settings: LaunchSettings,
        machine: PEMachine?,
        gptk: GPTKInstall?,
        compatProfile: CompatProfile? = nil
    ) throws -> LaunchPlan {
        var notes: [String] = []
        var environment: [String: String] = [:]
        var prepend: [URL] = []
        let is64Bit = machine?.is64Bit ?? true

        if let compatProfile {
            if compatProfile.rating == .unsupported {
                notes.append("Compatibilidad: \(compatProfile.name) no es compatible con Wine en macOS.")
            }
            notes.append(contentsOf: compatProfile.notes)
        }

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
            // Si el perfil de compatibilidad recomienda una capa disponible, la preferimos.
            if let preferred = compatProfile?.graphics, preferred != .auto, preferred != .engineDefault {
                switch preferred {
                case .d3dmetal where is64Bit && gptk != nil && engine.supports(.d3dmetal):
                    backend = .d3dmetal
                case .dxmt where engine.supports(.dxmt) && engine.component("dxmt") != nil:
                    backend = .dxmt
                case .dxvk where engine.component("dxvk") != nil:
                    backend = .dxvk
                case .wined3d:
                    backend = .wined3d
                default:
                    break
                }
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
        }

        var effectiveDLLOverrides = settings.dllOverrides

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
            if settings.rayTracing { environment["D3DM_SUPPORT_DXR"] = "1" }
            if settings.metalFX {
                environment["D3DM_ENABLE_METALFX"] = "1"
                if effectiveDLLOverrides["nvapi64"] == nil { effectiveDLLOverrides["nvapi64"] = "n" }
                if effectiveDLLOverrides["nvngx-on-metalfx"] == nil { effectiveDLLOverrides["nvngx-on-metalfx"] = "n" }
            }
        case .dxmt:
            guard let dxmt = engine.component("dxmt") else {
                throw BarricaError.unsupported("El motor \(engine.manifest.name) no trae DXMT.")
            }
            prepend.append(dxmt)
            if settings.metalFX {
                environment["DXMT_ENABLE_NVEXT"] = "1"
            }
            var dxmtConfig: [String] = []
            if let upscale = settings.dxmtSpatialUpscale, upscale > 1.0 {
                environment["DXMT_METALFX_SPATIAL_SWAPCHAIN"] = "1"
                dxmtConfig.append(String(format: "d3d11.metalSpatialUpscaleFactor=%.2f", upscale))
            }
            if let fps = settings.maxFrameRate, fps > 0 {
                dxmtConfig.append("d3d11.preferredMaxFrameRate=\(fps)")
            }
            if !dxmtConfig.isEmpty {
                environment["DXMT_CONFIG"] = dxmtConfig.joined(separator: ";")
            }
        case .dxvk:
            guard let dxvk = engine.component("dxvk") else {
                throw BarricaError.unsupported("El motor \(engine.manifest.name) no trae DXVK.")
            }
            prepend.append(dxvk)
            environment["DXVK_ASYNC"] = "1"
            if let fps = settings.maxFrameRate, fps > 0 {
                environment["DXVK_FRAME_RATE"] = String(fps)
            }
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
        if !effectiveDLLOverrides.isEmpty {
            environment["WINEDLLOVERRIDES"] = effectiveDLLOverrides
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: ";")
        }
        environment.merge(settings.environment) { _, user in user }

        return LaunchPlan(
            backend: backend,
            environment: environment,
            notes: notes,
            matchedProfile: compatProfile?.name,
            extraArguments: compatProfile?.extraArguments ?? []
        )
    }
}
