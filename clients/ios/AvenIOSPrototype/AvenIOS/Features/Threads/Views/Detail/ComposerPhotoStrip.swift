import PhotosUI
import SwiftUI

struct ComposerPhotoStrip: View {
    let model: any ComposerPhotoEditing

    var body: some View {
        if model.isImportingPhotos {
            ProgressView("Importing photo…")
                .font(Font.aven.caption)
                .accessibilityIdentifier("composerPhotoImport")
        }
        if !model.photoDraft.photos.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: AvenSpacing.xs) {
                    ForEach(model.photoDraft.photos) { photo in
                        ComposerPhotoCard(photo: photo, canRemove: model.canEditPhotos) { model.removePhoto(photo.id) }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct ComposerPhotoCard: View {
    let photo: ThreadPhoto
    let canRemove: Bool
    let onRemove: () -> Void

    @State private var thumbnail: CGImage?

    var body: some View {
        HStack(spacing: AvenSpacing.xs) {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo")
                }
            }
            .frame(width: 46, height: 46)
            .background(Color.aven.control, in: RoundedRectangle(cornerRadius: AvenSpacing.xs))
            .clipShape(RoundedRectangle(cornerRadius: AvenSpacing.xs))
            .accessibilityHidden(true)
            Text(photo.reference.name)
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.foreground)
                .lineLimit(2)
                .frame(maxWidth: 152, alignment: .leading)
                .accessibilityLabel("Photo, \(photo.reference.name)")
                .accessibilityIdentifier("draftPhoto.\(photo.reference.name)")
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Color.aven.foregroundSoft)
                    .frame(width: AvenSpacing.minTapTarget, height: AvenSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canRemove)
            .accessibilityLabel("Remove \(photo.reference.name)")
            .accessibilityIdentifier("removePhoto.\(photo.reference.name)")
        }
        .padding(AvenSpacing.xs)
        .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius))
        .task(id: photo.id) { thumbnail = ThreadPhotoImport.thumbnail(photo.data) }
    }
}

struct ComposerPhotoPickerButton: View {
    let model: any ComposerPhotoEditing

    @State private var showsPicker = false
    @State private var picks: [PhotosPickerItem] = []
    #if DEBUG
    @State private var showsFixtures = false
    @State private var fixture: String?
    #endif

    var body: some View {
        Button(action: open) {
            Image(systemName: "photo.badge.plus")
                .font(.body.weight(.medium))
                .foregroundStyle(Color.aven.foregroundSoft)
                .frame(width: AvenSpacing.minTapTarget, height: AvenSpacing.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canEditPhotos)
        .accessibilityLabel("Add photo")
        .accessibilityIdentifier("composerAddPhoto")
        .photosPicker(
            isPresented: $showsPicker, selection: $picks, maxSelectionCount: max(1, model.photoDraft.remainingCount),
            selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .compatible
        )
        .task(id: picks) {
            let selected = picks
            guard !selected.isEmpty else { return }
            await model.importPhotos(count: selected.count) { index in try await ThreadPhotoImport.load(selected[index]) }
            if !Task.isCancelled { picks = [] }
        }
        #if DEBUG
        .sheet(isPresented: $showsFixtures) {
            MockComposerPhotoPicker { name in fixture = name }
        }
        .task(id: fixture) {
            guard let fixture else { return }
            await model.importPhotos(count: 1) { _ in
                try await Task.sleep(for: .seconds(2))
                return MockComposerPhotoPicker.photo(named: fixture)
            }
            if !Task.isCancelled { self.fixture = nil }
        }
        #endif
    }

    private func open() {
        guard model.canOpenPhotoPicker() else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "mockPhotoPicker") {
            showsFixtures = true
            return
        }
        #endif
        showsPicker = true
    }
}

#if DEBUG
struct MockComposerPhotoPicker: View {
    static let names = ["limiter-before.png", "limiter-after.png", "oversized-photo.jpg"]
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Self.names, id: \.self) { name in
                Button(name) {
                    onSelect(name)
                    dismiss()
                }
                .accessibilityIdentifier("mockPhoto.\(name)")
            }
            .navigationTitle("Sample photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("mockPhotoCancel")
                }
            }
        }
    }

    static func photo(named name: String) -> ThreadPhoto {
        if name == "oversized-photo.jpg" {
            return ThreadPhoto(name: name, mediaType: "image/jpeg", data: Data(count: ThreadPhotoDraft.maximumPhotoBytes + 1))
        }
        return ThreadPhoto(name: name, mediaType: "image/png", data: MockArtifacts.data(for: name))
    }
}

#Preview("Draft photo") {
    ComposerPhotoCard(
        photo: MockComposerPhotoPicker.photo(named: "limiter-before.png"),
        canRemove: true,
        onRemove: {}
    )
    .previewChrome()
}

#Preview("Composer photo strip") {
    let model = ThreadDetailViewModel(session: PreviewData.idle, service: PreviewData.service())
    return ComposerPhotoStrip(model: model)
        .task {
            await model.load()
            await model.importPhotos(count: 1) { _ in MockComposerPhotoPicker.photo(named: "limiter-before.png") }
        }
        .previewChrome()
}

#Preview("Photo picker button") {
    let model = ThreadDetailViewModel(session: PreviewData.idle, service: PreviewData.service())
    return ComposerPhotoPickerButton(model: model)
        .task { await model.load() }
        .previewChrome()
}

#Preview("Sample photo picker") {
    MockComposerPhotoPicker { _ in }
        .previewChrome()
}
#endif
