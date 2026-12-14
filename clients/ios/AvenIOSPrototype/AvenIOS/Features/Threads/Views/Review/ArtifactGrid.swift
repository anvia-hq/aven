import AVKit
import SwiftUI

extension EnvironmentValues {
    @Entry var artifactLoader: ArtifactLoader?
}

/// The images and videos a tool call showed (Aven decisions 0033 and 0136): thumbnails in a
/// grid; a tap opens one full screen, an image to zoom and a video to play.
struct ArtifactGrid: View {
    let artifacts: [Artifact]

    @State private var opened: Artifact?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(artifacts) { artifact in
                Button {
                    opened = artifact
                } label: {
                    ArtifactThumbnail(artifact: artifact)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(artifact.spokenName)
                .accessibilityHint(artifact.isVideo ? "Plays the video" : "Opens the image")
                .accessibilityIdentifier("artifact.\(artifact.name)")
            }
        }
        .fullScreenCover(item: $opened) { artifact in
            ArtifactViewer(artifact: artifact)
        }
    }
}

private struct ArtifactThumbnail: View {
    let artifact: Artifact

    @Environment(\.artifactLoader) private var loader
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 4, style: .continuous)
                .fill(Color.aven.raised)
            if artifact.isVideo {
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(Color.aven.foreground)
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(Color.aven.mutedForeground)
            } else {
                ProgressView()
            }
        }
        .frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 4, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if let caption = artifact.caption, !caption.isEmpty {
                Text(caption)
                    .font(Font.aven.pill)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(5)
            }
        }
        .task(id: artifact.name) {
            guard !artifact.isVideo, image == nil, let loader else { return }
            do {
                image = UIImage(data: try await loader.load(artifact.name))
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }
}

/// One artifact full screen: an image you can pinch to zoom, or a video player.
struct ArtifactViewer: View {
    let artifact: Artifact

    @Environment(\.dismiss) private var dismiss
    @Environment(\.artifactLoader) private var loader
    @State private var model = ArtifactViewerModel()
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .navigationTitle(artifact.caption ?? artifact.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("artifactDone")
                    }
                }
        }
        .task(id: artifact) {
            if let loader { await model.load(artifact, using: loader) }
        }
        .onDisappear { model.close() }
        .accessibilityIdentifier("artifactViewer")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .failed(let failure):
            StateView(title: "Couldn't load it", systemImage: "exclamationmark.triangle", message: Text(failure))
        case .video(let player):
            VideoPlayer(player: player)
        case .image(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoom * pinch)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in zoom = min(max(zoom * value.magnification, 1), 5) }
                )
                .onTapGesture(count: 2) { zoom = zoom > 1 ? 1 : 2.5 }
                .accessibilityLabel(artifact.spokenName)
                .accessibilityHint("Pinch or double-tap to zoom")
                .accessibilityIdentifier("artifactImage")
        case .loading:
            ProgressView().tint(.white)
        }
    }
}

extension Artifact {
    var spokenName: String {
        let kind = isVideo ? "Video" : "Image"
        return caption.map { "\(kind): \($0)" } ?? "\(kind) \(name)"
    }
}

#if DEBUG
#Preview("Artifacts") {
    ArtifactGrid(artifacts: MockArtifacts.forRateLimiter)
        .padding()
        .environment(\.artifactLoader, ArtifactLoader { name in MockArtifacts.data(for: name) })
        .previewChrome()
}

#Preview("Artifact viewer") {
    if let artifact = MockArtifacts.forRateLimiter.last {
        ArtifactViewer(artifact: artifact)
            .environment(\.artifactLoader, ArtifactLoader { name in MockArtifacts.data(for: name) })
            .previewChrome()
    }
}
#endif
