import Foundation
import Testing
@testable import BarricaKit

struct EngineReleaseTests {
    @Test func parsesEngineAssetsAndIgnoresAppZipsAndDrafts() throws {
        let json = """
        [
          {
            "tag_name": "v0.2.0",
            "name": "Barrica v0.2.0",
            "draft": false,
            "published_at": "2026-12-29T10:00:00Z",
            "assets": [
              {
                "name": "Barrica-v0.2.0-macos-arm64.zip",
                "size": 12000000,
                "browser_download_url": "https://example.com/Barrica.zip"
              }
            ]
          },
          {
            "tag_name": "engine-26.3.0-1",
            "name": "Motor Barrica 26.3.0-1",
            "draft": false,
            "published_at": "2026-12-29T12:00:00Z",
            "assets": [
              {
                "name": "barrica-wine-26.3.0-1.tar.xz",
                "size": 314572800,
                "browser_download_url": "https://example.com/barrica-wine-26.3.0-1.tar.xz"
              },
              {
                "name": "barrica-wine-26.3.0-1.tar.xz.sha256",
                "size": 96,
                "browser_download_url": "https://example.com/barrica-wine-26.3.0-1.tar.xz.sha256"
              }
            ]
          },
          {
            "tag_name": "engine-draft",
            "name": "Borrador",
            "draft": true,
            "published_at": "2026-12-29T13:00:00Z",
            "assets": [
              {
                "name": "barrica-wine-draft.tar.xz",
                "size": 1000,
                "browser_download_url": "https://example.com/draft.tar.xz"
              }
            ]
          }
        ]
        """

        let parsed = try EngineReleaseClient.parseReleasesJSON(Data(json.utf8))
        #expect(parsed.count == 1)
        #expect(parsed[0].id == "barrica-wine-26.3.0-1")
        #expect(parsed[0].tag == "engine-26.3.0-1")
        #expect(parsed[0].sha256URL?.absoluteString == "https://example.com/barrica-wine-26.3.0-1.tar.xz.sha256")
        #expect(parsed[0].sizeBytes == 314572800)
    }

    @Test func parsesSHA256Lines() {
        let valid = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(EngineReleaseClient.parseSHA256("\(valid)  barrica-wine-26.3.0-1.tar.xz\n") == valid)
        #expect(EngineReleaseClient.parseSHA256(valid.uppercased()) == valid)
        #expect(EngineReleaseClient.parseSHA256("not-a-hash") == nil)
    }
}
