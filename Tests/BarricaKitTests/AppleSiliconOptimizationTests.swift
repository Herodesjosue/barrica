import Foundation
import Testing
@testable import BarricaKit

struct AppleSiliconOptimizationTests {
    @Test func readsCurrentAppleSiliconHardwareInfo() {
        let hw = AppleSiliconInfo.current()
        #expect(!hw.chipName.isEmpty)
        #expect(hw.memoryGB >= 8)
        #expect(hw.recommendedGameBudgetGB >= 4)
        #expect(hw.recommendedGameBudgetGB <= hw.memoryGB)
    }

    @Test func inspectsAndClearsBottleShaderCachesSafely() throws {
        let temp = try TemporaryDirectory()
        let prefix = temp.url.appending(path: "prefix", directoryHint: .isDirectory)
        let d3dCache = prefix.appending(path: "drive_c/users/herodes/AppData/Local/D3DSCache", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: d3dCache, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 4096).write(to: d3dCache.appending(path: "shader.bin"))
        try Data(repeating: 0xBB, count: 2048).write(to: prefix.appending(path: "drive_c/game.dxvk-cache"))

        let before = ShaderCacheManager.inspect(bottlePrefixes: [prefix], includeSystemMetalCache: false)
        #expect(before.totalBytes == 6144)
        #expect(before.itemCount == 2)

        let freed = ShaderCacheManager.clear(bottlePrefixes: [prefix], includeSystemMetalCache: false)
        #expect(freed == 6144)

        let after = ShaderCacheManager.inspect(bottlePrefixes: [prefix], includeSystemMetalCache: false)
        #expect(after.totalBytes == 0)
    }

    @Test func plannerConfiguresDXMTUpscaleFPSAndD3DMetalNVNGX() throws {
        let temp = try TemporaryDirectory()
        let engine = try Fixtures.engine(in: temp)
        let gptk = try Fixtures.gptk(in: temp)

        let dxmtPlan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .dxmt, metalFX: true, maxFrameRate: 60, dxmtSpatialUpscale: 1.5),
            machine: .x86_64,
            gptk: gptk
        )
        #expect(dxmtPlan.environment["DXMT_ENABLE_NVEXT"] == "1")
        #expect(dxmtPlan.environment["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == "1")
        #expect(dxmtPlan.environment["DXMT_CONFIG"] == "d3d11.metalSpatialUpscaleFactor=1.50;d3d11.preferredMaxFrameRate=60")

        let dxvkPlan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .dxvk, maxFrameRate: 90),
            machine: .x86_64,
            gptk: gptk
        )
        #expect(dxvkPlan.environment["DXVK_FRAME_RATE"] == "90")

        let d3dPlan = try LaunchPlanner.plan(
            engine: engine,
            settings: LaunchSettings(graphics: .d3dmetal, rayTracing: true, metalFX: true),
            machine: .x86_64,
            gptk: gptk
        )
        #expect(d3dPlan.environment["D3DM_SUPPORT_DXR"] == "1")
        #expect(d3dPlan.environment["D3DM_ENABLE_METALFX"] == "1")
        #expect(d3dPlan.environment["WINEDLLOVERRIDES"] == "nvapi64=n;nvngx-on-metalfx=n")
    }
}
