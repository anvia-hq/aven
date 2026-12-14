import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum ThreadPhotoImport {
    static func load(_ item: PhotosPickerItem) async throws -> ThreadPhoto {
        guard let file = try await item.loadTransferable(type: PhotoFile.self),
            let source = CGImageSourceCreateWithData(file.data as CFData, nil),
            CGImageSourceGetCount(source) > 0,
            let kind = CGImageSourceGetType(source).flatMap({ UTType($0 as String) })
        else { throw AvenError.photoUnreadable }

        let supported: [UTType] = [.jpeg, .png, .gif, .webP]
        if supported.contains(kind), let mediaType = kind.preferredMIMEType {
            let suffix = kind.preferredFilenameExtension ?? "jpg"
            return ThreadPhoto(name: file.name(ext: suffix), mediaType: mediaType, data: file.data)
        }

        // The system usually exports a compatible photo. Normalize other image formats to JPEG.
        guard let image = thumbnail(source, maximumSize: 2400) else { throw AvenError.photoUnreadable }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw AvenError.photoUnreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw AvenError.photoUnreadable }
        return ThreadPhoto(name: file.name(ext: "jpg"), mediaType: "image/jpeg", data: data as Data)
    }

    static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(source, maximumSize: 144)
    }

    private static func thumbnail(_ source: CGImageSource, maximumSize: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumSize,
            ] as CFDictionary)
    }

    private struct PhotoFile: Transferable {
        let basename: String
        let data: Data

        func name(ext: String) -> String { "\(basename.isEmpty ? "Photo" : basename).\(ext)" }

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { received in
                let size = try received.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= ThreadPhotoDraft.maximumPhotoBytes else { throw AvenError.photoSizeLimit }
                return PhotoFile(
                    basename: received.file.deletingPathExtension().lastPathComponent,
                    data: try Data(contentsOf: received.file))
            }
        }
    }
}
