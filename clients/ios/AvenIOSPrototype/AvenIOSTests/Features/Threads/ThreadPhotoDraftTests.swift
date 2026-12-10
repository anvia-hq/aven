import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("Composer photos")
struct ThreadPhotoDraftTests {
    @Test func countAndByteLimitsLeaveExistingPhotosIntact() throws {
        var draft = ThreadPhotoDraft()
        for number in 1...ThreadPhotoDraft.maximumCount {
            try draft.add(photo("photo-\(number).jpg"))
        }
        #expect(throws: AvenError.photoCountLimit) { try draft.add(photo("extra.jpg")) }
        #expect(draft.photos.count == ThreadPhotoDraft.maximumCount)

        var largeDraft = ThreadPhotoDraft()
        let size = ThreadPhotoDraft.maximumPhotoBytes
        try largeDraft.add(photo("first.jpg", size: size))
        try largeDraft.add(photo("second.jpg", size: size))
        #expect(throws: AvenError.photoDraftSizeLimit) { try largeDraft.add(photo("extra.jpg")) }
        #expect(throws: AvenError.photoSizeLimit) { try largeDraft.add(photo("oversized.jpg", size: size + 1)) }
        #expect(largeDraft.photos.map(\.reference.name) == ["first.jpg", "second.jpg"])
    }

    @Test func invalidImportBatchDoesNotReplaceTheDraft() async throws {
        let model = ThreadDetailViewModel(session: try idleSession(), service: makeMock(.happy))
        await model.load()
        await model.importPhotos(count: 1) { _ in photo("existing.jpg") }
        await model.importPhotos(count: 2) { index in
            photo("selection-\(index).jpg", size: index == 0 ? 1 : ThreadPhotoDraft.maximumPhotoBytes + 1)
        }
        #expect(model.photoDraft.photos.map(\.reference.name) == ["existing.jpg"])
        #expect(model.photoImportError == AvenError.photoSizeLimit.message)
    }

    @Test func aPhotoOnlySendClearsTheDraftAndTheMockSnapshotKeepsMetadata() async throws {
        let session = try idleSession()
        let service = makeMock(.happy)
        let model = ThreadDetailViewModel(session: session, service: service)
        await model.load()
        let attachment = photo("headings.jpg")
        await model.importPhotos(count: 1) { _ in attachment }
        #expect(model.canSend)
        #expect(model.followUpDraft.isEmpty)
        await model.send()
        #expect(model.photoDraft.photos.isEmpty)
        // The mock starts the run asynchronously after acknowledging the request.
        try await Task.sleep(for: .milliseconds(100))
        let snapshot = try await service.thread(for: session.id)
        #expect(snapshot.items.contains { $0.kind == .userMessage("") && $0.photos == [attachment.reference] })
    }

    private func idleSession() throws -> SessionSummary {
        try #require(MockFixtures.sessions(now: referenceDate).first { $0.id == MockFixtures.SessionID.landingCopy })
    }

    private func photo(_ name: String, size: Int = 16) -> ThreadPhoto {
        ThreadPhoto(name: name, mediaType: "image/jpeg", data: Data(count: size))
    }
}
