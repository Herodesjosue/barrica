import Foundation
import Testing
@testable import BarricaKit

struct CompatTests {
    @Test func matchesBuiltInProfilesCaseInsensitively() throws {
        let temp = try TemporaryDirectory()
        let store = CompatStore(paths: BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs")))

        let miside = store.match(executable: URL(fileURLWithPath: "/Users/me/Juegos/MiSide/MiSideFull.exe"))
        #expect(miside?.id == "miside")
        #expect(miside?.graphics == .d3dmetal)
        #expect(miside?.rating == .verified)

        let skyrim = store.match(executable: URL(fileURLWithPath: "/Games/SkyrimSE.EXE"))
        #expect(skyrim?.id == "skyrim-se")
        #expect(skyrim?.graphics == .dxmt)
        #expect(skyrim?.dllOverrides["xaudio2_7"] == "n,b")

        let valorant = store.match(executable: URL(fileURLWithPath: "/Games/VALORANT.exe"))
        #expect(valorant?.rating == .unsupported)
    }

    @Test func userCatalogOverridesBuiltInProfile() throws {
        let temp = try TemporaryDirectory()
        let store = CompatStore(paths: BarricaPaths(root: temp.url, logs: temp.url.appending(path: "logs")))
        let custom = CompatCatalog(
            updatedAt: "2026-12-30",
            profiles: [
                CompatProfile(
                    id: "miside",
                    name: "MiSide (Custom)",
                    executables: ["misidefull.exe"],
                    rating: .verified,
                    graphics: .dxmt,
                    advertiseAVX: true
                )
            ]
        )
        try JSONFile.write(custom, to: store.userCatalogURL)

        let matched = store.match(executable: URL(fileURLWithPath: "/Games/MiSideFull.exe"))
        #expect(matched?.name == "MiSide (Custom)")
        #expect(matched?.graphics == .dxmt)
        #expect(matched?.advertiseAVX == true)
    }

    @Test func plannerAppliesCompatProfileAndRespectsManualOverride() throws {
        let temp = try TemporaryDirectory()
        let engineRoot = temp.url.appending(path: "engine", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: engineRoot.appending(path: "lib/barrica/dxmt"), withIntermediateDirectories: true)
        let engine = Engine(
            manifest: EngineManifest(
                id: "barrica-1",
                name: "Barrica",
                version: "1",
                wineVersion: "11",
                wow64: true,
                wineBinary: "bin/wine",
                features: [EngineFeature.dllPathPrepend.rawValue, EngineFeature.d3dmetal.rawValue, EngineFeature.dxmt.rawValue],
                components: ["dxmt": "lib/barrica/dxmt"]
            ),
            root: engineRoot,
            isExternal: false
        )
        let gptk = GPTKInstall(version: "4.0", root: temp.url.appending(path: "gptk"))

        // Skyrim prefiere DXMT incluso cuando D3DMetal está disponible y la botella está en auto
        let skyrim = CompatStore.builtInCatalog.profiles.first { $0.id == "skyrim-se" }!
        let autoPlan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .auto),
            machine: .x86_64,
            gptk: gptk,
            compatProfile: skyrim
        )
        #expect(autoPlan.backend == .dxmt)
        #expect(autoPlan.matchedProfile == skyrim.name)

        // Si el usuario fuerza D3DMetal manualmente, su decisión siempre gana sobre CompatDB
        let manualPlan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .d3dmetal),
            machine: .x86_64,
            gptk: gptk,
            compatProfile: skyrim
        )
        #expect(manualPlan.backend == .d3dmetal)
    }

    @Test func plannerFallsBackCleanlyIfProfileWantsD3DMetalWithoutGPTK() throws {
        let temp = try TemporaryDirectory()
        let engineRoot = temp.url.appending(path: "engine", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: engineRoot.appending(path: "lib/barrica/dxmt"), withIntermediateDirectories: true)
        let engine = Engine(
            manifest: EngineManifest(
                id: "barrica-1",
                name: "Barrica",
                version: "1",
                wineVersion: "11",
                wow64: true,
                wineBinary: "bin/wine",
                features: [EngineFeature.dllPathPrepend.rawValue, EngineFeature.d3dmetal.rawValue, EngineFeature.dxmt.rawValue],
                components: ["dxmt": "lib/barrica/dxmt"]
            ),
            root: engineRoot,
            isExternal: false
        )
        let miside = CompatStore.builtInCatalog.profiles.first { $0.id == "miside" }!
        let plan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .auto),
            machine: .x86_64,
            gptk: nil,
            compatProfile: miside
        )
        #expect(plan.backend == .dxmt)
    }
}
