import Compression
import Foundation
import Testing
@testable import AvenKit

struct SkillsTests {
    @Test func decodesInstallResultVariants() throws {
        let installedJSON = """
        {
          "status": "installed",
          "skill": {
            "id": "s1",
            "name": "my-skill",
            "description": "Does things",
            "enabled": true,
            "digest": "abc",
            "size": 1200,
            "fileCount": 2,
            "createdAt": "2026-01-01T00:00:00Z",
            "updatedAt": "2026-01-01T00:00:00Z"
          }
        }
        """
        let installed = try JSONDecoder().decode(
            SkillInstallResult.self,
            from: Data(installedJSON.utf8)
        )
        guard case .installed(let skill) = installed else {
            Issue.record("Expected installed result")
            return
        }
        #expect(skill.name == "my-skill")
        #expect(skill.fileCount == 2)

        let chooseJSON = """
        {
          "status": "choose",
          "choices": [
            { "name": "alpha", "folder": "skills/alpha" },
            { "name": "beta", "folder": "skills/beta" }
          ]
        }
        """
        let choose = try JSONDecoder().decode(
            SkillInstallResult.self,
            from: Data(chooseJSON.utf8)
        )
        guard case .choose(let choices) = choose else {
            Issue.record("Expected choose result")
            return
        }
        #expect(choices.count == 2)
        #expect(choices[1].folder == "skills/beta")
    }

    @Test func formatsFileSizesLikeWeb() {
        #expect(SkillFormatting.fileSize(512) == "512 B")
        #expect(SkillFormatting.fileSize(1536) == "1.5 KB")
        #expect(SkillFormatting.fileSize(2 * 1024 * 1024) == "2.0 MB")
    }

    @Test func readsDirectoryRecursivelyWithLimits() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("aven-skill-dir-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let refsDir = tempDir.appendingPathComponent("references", isDirectory: true)
        try FileManager.default.createDirectory(at: refsDir, withIntermediateDirectories: true)
        try Data("# Skill\n".utf8).write(to: tempDir.appendingPathComponent("SKILL.md"))
        try Data("ref".utf8).write(to: refsDir.appendingPathComponent("guide.md"))

        let files = try SkillArchiveReader.readDirectory(at: tempDir)
        let rootName = tempDir.lastPathComponent
        #expect(files.map(\.path) == ["\(rootName)/SKILL.md", "\(rootName)/references/guide.md"])
        #expect(Data(base64Encoded: files[0].data) == Data("# Skill\n".utf8))
    }

    @Test func readsStoredAndDeflatedZipEntries() throws {
        let storedPayload = Data("# My Skill\nhello".utf8)
        let deflatedSource = Data(repeating: 65, count: 128)
        let deflatedPayload = try deflateRaw(deflatedSource)

        let zip = makeZip(entries: [
            ZipEntry(name: "my-skill/", payload: Data(), uncompressedSize: 0, method: 0),
            ZipEntry(name: "my-skill/SKILL.md", payload: storedPayload, uncompressedSize: storedPayload.count, method: 0),
            ZipEntry(name: "my-skill/notes.txt", payload: deflatedPayload, uncompressedSize: deflatedSource.count, method: 8),
        ])

        let files = try SkillArchiveReader.readZip(data: zip)
        #expect(files.count == 2)
        #expect(files[0].path == "my-skill/SKILL.md")
        #expect(Data(base64Encoded: files[0].data) == storedPayload)
        #expect(files[1].path == "my-skill/notes.txt")
        #expect(Data(base64Encoded: files[1].data) == deflatedSource)
    }

    @Test func rejectsZipExceedingMaxFileCount() {
        var entries: [ZipEntry] = []
        for idx in 0...SkillLimits.maxFiles {
            entries.append(ZipEntry(name: "f\(idx).txt", payload: Data("x".utf8), uncompressedSize: 1, method: 0))
        }
        let zip = makeZip(entries: entries)

        #expect(throws: SkillArchiveError.tooManyFiles(SkillLimits.maxFiles)) {
            _ = try SkillArchiveReader.readZip(data: zip)
        }
    }

    private struct ZipEntry {
        var name: String
        var payload: Data
        var uncompressedSize: Int
        var method: UInt16
    }

    private func deflateRaw(_ source: Data) throws -> Data {
        var output = Data(count: source.count + 64)
        let encodedCount = output.withUnsafeMutableBytes { dstBuffer -> Int in
            source.withUnsafeBytes { srcBuffer -> Int in
                guard let dstBase = dstBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = srcBuffer.bindMemory(to: UInt8.self).baseAddress
                else {
                    return 0
                }
                return compression_encode_buffer(
                    dstBase,
                    dstBuffer.count,
                    srcBase,
                    source.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        #expect(encodedCount > 0)
        return output.prefix(encodedCount)
    }

    private func makeZip(entries: [ZipEntry]) -> Data {
        var archive = Data()
        var central = Data()

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let localOffset = UInt32(archive.count)

            archive.appendUInt32(0x0403_4B50)
            archive.appendUInt16(20)
            archive.appendUInt16(0)
            archive.appendUInt16(entry.method)
            archive.appendUInt16(0)
            archive.appendUInt16(0)
            archive.appendUInt32(0)
            archive.appendUInt32(UInt32(entry.payload.count))
            archive.appendUInt32(UInt32(entry.uncompressedSize))
            archive.appendUInt16(UInt16(nameData.count))
            archive.appendUInt16(0)
            archive.append(nameData)
            archive.append(entry.payload)

            central.appendUInt32(0x0201_4B50)
            central.appendUInt16(20)
            central.appendUInt16(20)
            central.appendUInt16(0)
            central.appendUInt16(entry.method)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt32(0)
            central.appendUInt32(UInt32(entry.payload.count))
            central.appendUInt32(UInt32(entry.uncompressedSize))
            central.appendUInt16(UInt16(nameData.count))
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt32(0)
            central.appendUInt32(localOffset)
            central.append(nameData)
        }

        let centralOffset = UInt32(archive.count)
        archive.append(central)

        archive.appendUInt32(0x0605_4B50)
        archive.appendUInt16(0)
        archive.appendUInt16(0)
        archive.appendUInt16(UInt16(entries.count))
        archive.appendUInt16(UInt16(entries.count))
        archive.appendUInt32(UInt32(central.count))
        archive.appendUInt32(centralOffset)
        archive.appendUInt16(0)

        return archive
    }
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
