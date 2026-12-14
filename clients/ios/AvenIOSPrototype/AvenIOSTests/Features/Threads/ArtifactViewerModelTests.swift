import AVKit
import Testing

@testable import AvenIOS

@MainActor
struct ArtifactViewerModelTests {
    @Test func closingTheViewerReleasesItsVideoFile() async throws {
        let model = ArtifactViewerModel()
        let bytes = Data([0, 1, 2])
        let video = Artifact(name: "recording.webm", mediaType: "video/webm")
        await model.load(video, using: ArtifactLoader { _ in bytes })
        defer { model.close() }

        guard case .video(let player) = model.state else {
            Issue.record("Expected a player for the staged video")
            return
        }

        let asset = try #require(player.currentItem?.asset as? AVURLAsset)
        #expect(asset.url.pathExtension == "webm")
        #expect(try Data(contentsOf: asset.url) == bytes)

        model.close()
        #expect(player.currentItem == nil)
        #expect(!FileManager.default.fileExists(atPath: asset.url.path))
    }
}
