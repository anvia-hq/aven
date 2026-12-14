import Foundation

@MainActor
protocol ComposerPhotoEditing {
    var photoDraft: ThreadPhotoDraft { get }
    var isImportingPhotos: Bool { get }
    var canEditPhotos: Bool { get }

    func canOpenPhotoPicker() -> Bool
    func importPhotos(count: Int, load: (Int) async throws -> ThreadPhoto) async
    func removePhoto(_ id: UUID)
}

/// The transcript and queued messages keep only the metadata returned by the service.
struct ThreadPhotoReference: Identifiable, Sendable, Hashable {
    let id: UUID
    let name: String
    let mediaType: String
    let byteCount: Int
}

struct ThreadPhoto: Identifiable, Sendable, Equatable {
    let reference: ThreadPhotoReference
    let data: Data

    var id: UUID { reference.id }

    init(name: String, mediaType: String, data: Data) {
        self.reference = ThreadPhotoReference(id: UUID(), name: name, mediaType: mediaType, byteCount: data.count)
        self.data = data
    }
}

struct ThreadPhotoDraft {
    static let maximumCount = 10
    static let maximumPhotoBytes = 5 * 1024 * 1024
    static let maximumDraftBytes = 10 * 1024 * 1024

    private(set) var photos: [ThreadPhoto] = []
    var remainingCount: Int { Self.maximumCount - photos.count }

    mutating func add(_ photo: ThreadPhoto) throws {
        guard remainingCount > 0 else { throw AvenError.photoCountLimit }
        guard !photo.data.isEmpty else { throw AvenError.photoUnreadable }
        guard photo.data.count <= Self.maximumPhotoBytes else { throw AvenError.photoSizeLimit }
        let total = photos.reduce(photo.data.count) { $0 + $1.data.count }
        guard total <= Self.maximumDraftBytes else { throw AvenError.photoDraftSizeLimit }
        photos.append(photo)
    }

    @MainActor
    func adding(count: Int, load: (Int) async throws -> ThreadPhoto) async throws -> Self {
        var draft = self
        for index in 0..<count {
            try Task.checkCancellation()
            try draft.add(try await load(index))
        }
        return draft
    }

    mutating func remove(_ id: UUID) {
        photos.removeAll { $0.id == id }
    }
}

extension AvenError {
    static let photoUnreadable = Self(code: "photo_unreadable", message: "Couldn’t import this photo.", recoverable: false)
    static let photoCountLimit = Self(code: "photo_count_limit", message: "You can attach up to 10 photos.", recoverable: false)
    static let photoSizeLimit = Self(code: "photo_size_limit", message: "Each photo must be 5 MB or smaller.", recoverable: false)
    static let photoDraftSizeLimit = Self(code: "photo_draft_size_limit", message: "Photos must total 10 MB or less.", recoverable: false)
}
