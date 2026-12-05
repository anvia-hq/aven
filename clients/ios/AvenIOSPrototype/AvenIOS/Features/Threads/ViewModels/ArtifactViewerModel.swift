import AVKit
import Observation
import UIKit

struct ArtifactLoader: Sendable {
    let load: @Sendable (String) async throws -> Data
}

@MainActor
@Observable
final class ArtifactViewerModel {
    enum State {
        case loading
        case image(UIImage)
        case video(AVPlayer)
        case failed(String)
    }

    private(set) var state: State = .loading
    private let videoStore = ArtifactVideoStore()
    private var video: TemporaryArtifactVideo?
    private var loadID: UUID?

    func load(_ artifact: Artifact, using loader: ArtifactLoader) async {
        close()
        let id = UUID()
        loadID = id
        do {
            let data = try await loader.load(artifact.name)
            guard loadID == id, !Task.isCancelled else { return }
            if artifact.isVideo {
                let staged = try await videoStore.stage(data, mediaType: artifact.mediaType)
                guard loadID == id, !Task.isCancelled else { return }
                video = staged
                let player = AVPlayer(url: staged.url)
                state = .video(player)
                player.play()
            } else if let image = UIImage(data: data) {
                state = .image(image)
            } else {
                state = .failed("This file isn't an image the iPhone can show.")
            }
        } catch {
            guard loadID == id, !Task.isCancelled, !(error is CancellationError) else { return }
            state = .failed((error as? AvenError)?.message ?? AvenError.unknown.message)
        }
    }

    func close() {
        loadID = nil
        if case .video(let player) = state {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        state = .loading
        video = nil
    }
}
