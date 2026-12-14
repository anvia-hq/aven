import Foundation

extension ThreadDetailViewModel: ComposerPhotoEditing {
    var showsPhotoComposer: Bool {
        service.supportsPhotoMessages && session.isCreatedByViewer && (showsFollowUp || isSteering)
    }

    var draftPhotos: [ThreadPhoto] { showsPhotoComposer ? photoDraft.photos : [] }
    var isImportingPhotos: Bool { photoImportID != nil }
    var canEditPhotos: Bool { showsPhotoComposer && canMutate && !isSending && !isImportingPhotos }

    var composerError: String? {
        guard showsFollowUp || isSteering else { return sendError }
        return photoImportError ?? messageError?.message ?? sendError
    }

    func canOpenPhotoPicker() -> Bool {
        guard canEditPhotos else { return false }
        if photoDraft.remainingCount > 0 { return true }
        photoImportError = AvenError.photoCountLimit.message
        return false
    }

    /// Import into a temporary draft so a cancelled or invalid batch leaves existing photos intact.
    func importPhotos(count: Int, load: (Int) async throws -> ThreadPhoto) async {
        guard count > 0, canOpenPhotoPicker() else { return }
        let id = UUID()
        photoImportID = id
        photoImportError = nil
        messageError = nil
        defer { if photoImportID == id { photoImportID = nil } }
        do {
            let staged = try await photoDraft.adding(count: count, load: load)
            guard photoImportID == id, showsPhotoComposer, canMutate, !Task.isCancelled else { return }
            photoDraft = staged
        } catch {
            guard photoImportID == id, !Task.isCancelled, !(error is CancellationError) else { return }
            photoImportError = (error as? AvenError)?.message ?? AvenError.photoUnreadable.message
        }
    }

    func removePhoto(_ id: UUID) {
        guard canEditPhotos else { return }
        photoDraft.remove(id)
        photoImportError = nil
        messageError = nil
    }
}
