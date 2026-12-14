import Foundation

/// Keeps the local copy alive for playback and removes it when the viewer releases it.
final class TemporaryArtifactVideo: Sendable {
    let url: URL

    fileprivate init(url: URL) {
        self.url = url
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

/// Writes the bytes outside the main actor. AVPlayer plays the local copy because it cannot send the session token.
actor ArtifactVideoStore {
    func stage(_ data: Data, mediaType: String) throws -> TemporaryArtifactVideo {
        try Task.checkCancellation()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(mediaType == "video/webm" ? "webm" : "mp4")
        let video = TemporaryArtifactVideo(url: url)
        try data.write(to: url, options: .atomic)
        try Task.checkCancellation()
        return video
    }
}
