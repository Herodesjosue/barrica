import Foundation
import Testing
@testable import BarricaKit

struct LaunchPlannerTests {
    @Test func autoUsesD3DMetalFor64BitWhenImported() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        let gptk = try Fixtures.gptk(in: temp)

        let plan = try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(), machine: .x86_64, gptk: gptk)

        #expect(plan.backend == .d3dmetal)
        #expect(plan.environment["WINEDLLPATH_PREPEND"] == gptk.dllPath.path)
        #expect(plan.environment["CX_APPLEGPTK_LIBD3DSHARED_PATH"] == gptk.libd3dshared.path)
        #expect(plan.environment["D3DM_MTL4"] == "0")
    }

    @Test func autoFallsBackToDXMTFor32BitOrWithoutD3DMetal() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        let gptk = try Fixtures.gptk(in: temp)
        let dxmt = try #require(engine.component("dxmt"))

        let thirtyTwo = try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(), machine: .i386, gptk: gptk)
        let noGPTK = try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(), machine: .x86_64, gptk: nil)

        #expect(thirtyTwo.backend == .dxmt)
        #expect(noGPTK.backend == .dxmt)
        #expect(noGPTK.environment["WINEDLLPATH_PREPEND"] == dxmt.path)
        #expect(noGPTK.environment["CX_APPLEGPTK_LIBD3DSHARED_PATH"] == nil)
    }

    @Test func d3dmetalWithoutImportThrows() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)

        #expect(throws: BarricaError.self) {
            try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(graphics: .d3dmetal), machine: .x86_64, gptk: nil)
        }
    }

    @Test func d3dmetalOn32BitWarns() throws {
        let temp = try TemporaryDirectory()
        let plan = try LaunchPlanner.plan(
            engine: try Fixtures.engine(in: temp), settings: LaunchSettings(graphics: .d3dmetal),
            machine: .i386, gptk: try Fixtures.gptk(in: temp)
        )
        #expect(plan.backend == .d3dmetal)
        #expect(plan.notes.contains { $0.contains("64 bits") })
    }

    @Test func dxvkPrependsItsDirectoryAndEnablesAsync() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        let plan = try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(graphics: .dxvk), machine: .x86_64, gptk: nil)

        #expect(plan.backend == .dxvk)
        #expect(plan.environment["WINEDLLPATH_PREPEND"] == engine.component("dxvk")?.path)
        #expect(plan.environment["DXVK_ASYNC"] == "1")
    }

    @Test func wined3dPrependsNothing() throws {
        let temp = try TemporaryDirectory()
        let plan = try LaunchPlanner.plan(
            engine: try Fixtures.engine(in: temp), settings: LaunchSettings(graphics: .wined3d),
            machine: .x86_64, gptk: try Fixtures.gptk(in: temp)
        )
        #expect(plan.backend == .wined3d)
        #expect(plan.environment["WINEDLLPATH_PREPEND"] == nil)
    }

    @Test func externalEngineKeepsItsOwnBackend() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp, features: [], id: "external-whisky")

        let plan = try LaunchPlanner.plan(engine: engine, settings: LaunchSettings(graphics: .dxmt), machine: .x86_64, gptk: nil)

        #expect(plan.backend == .engineDefault)
        #expect(plan.environment["WINEDLLPATH_PREPEND"] == nil)
        #expect(plan.notes.count == 1)
    }

    @Test func syncAVXHUDOverridesAndUserEnvironment() throws {
        let temp = try TemporaryDirectory()
        let settings = LaunchSettings(
            graphics: .wined3d, sync: .msync, advertiseAVX: true, metalHUD: true,
            environment: ["WINEDEBUG": "+loaddll", "FOO": "bar"],
            dllOverrides: ["xinput1_3": "n,b", "dinput8": "n,b"]
        )
        let plan = try LaunchPlanner.plan(engine: try Fixtures.engine(in: temp), settings: settings, machine: .x86_64, gptk: nil)

        #expect(plan.environment["WINEMSYNC"] == "1")
        #expect(plan.environment["WINEESYNC"] == "1")
        #expect(plan.environment["ROSETTA_ADVERTISE_AVX"] == "1")
        #expect(plan.environment["MTL_HUD_ENABLED"] == "1")
        #expect(plan.environment["WINEDLLOVERRIDES"] == "dinput8=n,b;xinput1_3=n,b")
        // Las variables del usuario ganan a las calculadas.
        #expect(plan.environment["WINEDEBUG"] == "+loaddll")
        #expect(plan.environment["FOO"] == "bar")
    }

    @Test func syncNoneSetsNothing() throws {
        let temp = try TemporaryDirectory()
        let plan = try LaunchPlanner.plan(
            engine: try Fixtures.engine(in: temp), settings: LaunchSettings(graphics: .wined3d, sync: .none),
            machine: nil, gptk: nil
        )
        #expect(plan.environment["WINEMSYNC"] == nil)
        #expect(plan.environment["WINEESYNC"] == nil)
    }

    @Test func gameOverridesWinOverBottle() {
        let bottle = LaunchSettings(graphics: .dxmt, advertiseAVX: false, environment: ["A": "1", "B": "1"])
        let overrides = LaunchOverrides(graphics: .d3dmetal, advertiseAVX: true, environment: ["B": "2"])

        let merged = overrides.applied(to: bottle)

        #expect(merged.graphics == .d3dmetal)
        #expect(merged.advertiseAVX)
        #expect(merged.sync == .msync)
        #expect(merged.environment == ["A": "1", "B": "2"])
    }

    @Test func d3dmetalSetsRayTracingAndMetalFXWhenEnabled() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        let gptk = try Fixtures.gptk(in: temp)

        let enabled = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .d3dmetal, rayTracing: true, metalFX: true),
            machine: .x86_64,
            gptk: gptk
        )
        #expect(enabled.environment["D3DM_SUPPORT_DXR"] == "1")
        #expect(enabled.environment["D3DM_ENABLE_METALFX"] == "1")

        let disabled = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .d3dmetal),
            machine: .x86_64,
            gptk: gptk
        )
        #expect(disabled.environment["D3DM_SUPPORT_DXR"] == nil)
        #expect(disabled.environment["D3DM_ENABLE_METALFX"] == nil)
    }
}
