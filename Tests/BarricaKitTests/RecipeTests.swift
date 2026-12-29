import Foundation
import Testing
@testable import BarricaKit

struct RecipeTests {
    @Test func catalogHasUniqueIDsAndHTTPSDownloads() {
        let ids = RecipeCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(RecipeCatalog.recipe(id: "vcrun2022-x64") != nil)
        #expect(RecipeCatalog.recipe(id: "VCRUN2022-X64") != nil)
        #expect(RecipeCatalog.recipe(id: "font-smoothing") != nil)
        #expect(RecipeCatalog.recipe(id: "steam") != nil)

        for recipe in RecipeCatalog.all {
            #expect(!recipe.actions.isEmpty)
            for action in recipe.actions {
                if case .downloadAndRun(let url, let fileName, _, _, _) = action {
                    #expect(url.scheme == "https")
                    #expect(!fileName.isEmpty)
                }
            }
        }
    }

    @Test func msiArgumentsFormatCorrectly() {
        let msi = URL(fileURLWithPath: "/tmp/EpicGamesLauncherInstaller.msi")
        #expect(
            RecipeRunner.msiArguments(for: msi, extra: ["/qn", "/norestart"])
                == ["msiexec", "/i", "/tmp/EpicGamesLauncherInstaller.msi", "/qn", "/norestart"]
        )
    }

    @Test func oldBottleJSONDecodesEmptyInstalledRecipes() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Vieja","engineID":"barrica-wine-1"}"#
        let bottle = try JSONDecoder().decode(Bottle.self, from: Data(json.utf8))
        #expect(bottle.installedRecipes.isEmpty)
        #expect(!bottle.isolateHostDrive)
    }
}
