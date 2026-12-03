import Compression
import Foundation

public enum SkillLimits {
    public static let maxFiles = 200
    public static let maxBytes = 5 * 1024 * 1024
}

public enum SkillFormatting {
    public static func fileSize(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        }
        if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.1f MB", Double(bytes) / 1024.0 / 1024.0)
    }
}

public enum SkillArchiveError: LocalizedError, Equatable, Sendable {
    case tooManyFiles(Int)
    case tooLarge(Int)
    case emptyUpload
    case invalidZip
    case unsupportedCompression(UInt16)

    public var errorDescription: String? {
        switch self {
        case .tooManyFiles(let limit):
            return "A skill can have at most \(limit) files"
        case .tooLarge(let limit):
            return "A skill can be at most \(SkillFormatting.fileSize(limit))"
        case .emptyUpload:
            return "No files were found to upload"
        case .invalidZip:
            return "The .zip archive could not be read"
        case .unsupportedCompression:
            return "The .zip archive uses an unsupported compression method"
        }
    }
}

public enum SkillArchiveReader {
    public static func readDirectory(at rootURL: URL) throws -> [SkillUploadFile] {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsPackageDescendants, .skipsHiddenFiles]
        ) else {
            throw SkillArchiveError.emptyUpload
        }

        let rootName = rootURL.lastPathComponent
        let rootPath = rootURL.resolvingSymlinksInPath().path
        var files: [SkillUploadFile] = []
        var totalBytes = 0

        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
            if values.isDirectory == true {
                continue
            }
            guard values.isRegularFile == true else { continue }

            if let reportedSize = values.fileSize {
                try checkLimits(count: files.count + 1, bytes: totalBytes + reportedSize)
            }

            let data = try Data(contentsOf: fileURL)
            totalBytes += data.count
            try checkLimits(count: files.count + 1, bytes: totalBytes)

            let fullPath = fileURL.resolvingSymlinksInPath().path
            let relative: String
            if fullPath.hasPrefix(rootPath + "/") {
                relative = String(fullPath.dropFirst(rootPath.count + 1))
            } else {
                relative = fileURL.lastPathComponent
            }
            let path = rootName.isEmpty ? relative : "\(rootName)/\(relative)"
            files.append(SkillUploadFile(path: path, data: data.base64EncodedString()))
        }

        if files.isEmpty {
            throw SkillArchiveError.emptyUpload
        }
        return files.sorted { $0.path < $1.path }
    }

    public static func readZip(data: Data) throws -> [SkillUploadFile] {
        guard let eocdOffset = findEndOfCentralDirectory(in: data) else {
            throw SkillArchiveError.invalidZip
        }

        let entryCount = Int(readUInt16(data, at: eocdOffset + 10))
        let centralOffset = Int(readUInt32(data, at: eocdOffset + 16))
        guard centralOffset >= 0, centralOffset <= data.count else {
            throw SkillArchiveError.invalidZip
        }

        var cursor = centralOffset
        var files: [SkillUploadFile] = []
        var totalBytes = 0

        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, readUInt32(data, at: cursor) == 0x0201_4B50 else {
                throw SkillArchiveError.invalidZip
            }

            let method = readUInt16(data, at: cursor + 10)
            let compressedSize = Int(readUInt32(data, at: cursor + 20))
            let uncompressedSize = Int(readUInt32(data, at: cursor + 24))
            let nameLength = Int(readUInt16(data, at: cursor + 28))
            let extraLength = Int(readUInt16(data, at: cursor + 30))
            let commentLength = Int(readUInt16(data, at: cursor + 32))
            let localHeaderOffset = Int(readUInt32(data, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= data.count,
                  let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8)
            else {
                throw SkillArchiveError.invalidZip
            }

            cursor = nameEnd + extraLength + commentLength

            if name.hasSuffix("/") {
                continue
            }

            totalBytes += uncompressedSize
            try checkLimits(count: files.count + 1, bytes: totalBytes)

            guard localHeaderOffset + 30 <= data.count,
                  readUInt32(data, at: localHeaderOffset) == 0x0403_4B50
            else {
                throw SkillArchiveError.invalidZip
            }

            let localNameLength = Int(readUInt16(data, at: localHeaderOffset + 26))
            let localExtraLength = Int(readUInt16(data, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLength + localExtraLength
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= data.count else {
                throw SkillArchiveError.invalidZip
            }

            let compressed = data.subdata(in: payloadStart..<payloadEnd)
            let decoded: Data
            switch method {
            case 0:
                decoded = compressed
            case 8:
                decoded = try inflateRawDeflate(compressed, expectedSize: uncompressedSize)
            default:
                throw SkillArchiveError.unsupportedCompression(method)
            }

            files.append(SkillUploadFile(path: name, data: decoded.base64EncodedString()))
        }

        if files.isEmpty {
            throw SkillArchiveError.emptyUpload
        }
        return files
    }

    private static func checkLimits(count: Int, bytes: Int) throws {
        if count > SkillLimits.maxFiles {
            throw SkillArchiveError.tooManyFiles(SkillLimits.maxFiles)
        }
        if bytes > SkillLimits.maxBytes {
            throw SkillArchiveError.tooLarge(SkillLimits.maxBytes)
        }
    }

    private static func inflateRawDeflate(_ data: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 {
            return Data()
        }
        var output = Data(count: expectedSize)
        let decodedCount = output.withUnsafeMutableBytes { dstBuffer -> Int in
            data.withUnsafeBytes { srcBuffer -> Int in
                guard let dstBase = dstBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = srcBuffer.bindMemory(to: UInt8.self).baseAddress
                else {
                    return 0
                }
                return compression_decode_buffer(
                    dstBase,
                    expectedSize,
                    srcBase,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedCount == expectedSize else {
            throw SkillArchiveError.invalidZip
        }
        return output
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        let minOffset = max(0, data.count - 65_557)
        var offset = data.count - 22
        while offset >= minOffset {
            if readUInt32(data, at: offset) == 0x0605_4B50 {
                return offset
            }
            offset -= 1
        }
        return nil
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
