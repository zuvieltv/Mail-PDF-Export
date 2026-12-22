import Foundation
import Compression

// MARK: - Unified Local Email Result (Shared by .eml Folder & Outlook .olm Archive)

struct LoadedLocalMessage {
    let meta: MailItemMeta
    let document: ParsedMailDocument
    let relativeFolderPath: [String]
    let missingLocalAttachments: [String]

    init(
        meta: MailItemMeta,
        document: ParsedMailDocument,
        relativeFolderPath: [String] = [],
        missingLocalAttachments: [String] = []
    ) {
        self.meta = meta
        self.document = document
        self.relativeFolderPath = relativeFolderPath
        self.missingLocalAttachments = missingLocalAttachments
    }
}

enum LocalImportError: LocalizedError {
    case invalidArchive(String)
    case unsupportedCompression(UInt16)
    case decompressionFailed(String)
    case entryTooLarge(String)
    case unreadableFile(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let msg): return "Invalid archive: \(msg)"
        case .unsupportedCompression(let m): return "Unsupported ZIP compression method (\(m))."
        case .decompressionFailed(let msg): return "ZIP decompression failed: \(msg)"
        case .entryTooLarge(let name): return "Archive entry exceeds safety limit: \(name)"
        case .unreadableFile(let msg): return "Could not read file: \(msg)"
        }
    }
}

// MARK: - Pure-Swift Random-Access ZIP / ZIP64 Reader (Zero Shell, Zero Dependencies)

final class PureSwiftZipReader {
    struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localHeaderOffset: UInt64
    }

    private let fileHandle: FileHandle
    private let fileSize: UInt64
    let entries: [Entry]
    private let exactLookup: [String: Entry]
    private let lowerLookup: [String: Entry]

    /// 256 MB safety cap per decompressed entry (prevents ZIP bombs)
    private static let maxUncompressedBytes: UInt64 = 256 * 1024 * 1024

    init(url: URL) throws {
        guard let fh = try? FileHandle(forReadingFrom: url) else {
            throw LocalImportError.unreadableFile(url.lastPathComponent)
        }
        self.fileHandle = fh
        let endPos = try fh.seekToEnd()
        self.fileSize = endPos

        guard endPos >= 22 else {
            try? fh.close()
            throw LocalImportError.invalidArchive("File is too small to be a valid ZIP/.olm archive.")
        }

        // 1) Locate End of Central Directory (EOCD) record (0x06054b50) in last <= 65,557 bytes
        let tailLen = min(endPos, UInt64(65557))
        let tailOffset = endPos - tailLen
        try fh.seek(toOffset: tailOffset)
        guard let tailData = try fh.read(upToCount: Int(tailLen)), tailData.count >= 22 else {
            try? fh.close()
            throw LocalImportError.invalidArchive("Could not read archive trailer.")
        }

        var eocdRelPos: Int? = nil
        var i = tailData.count - 22
        while i >= 0 {
            if tailData[i] == 0x50 && tailData[i + 1] == 0x4B && tailData[i + 2] == 0x05 && tailData[i + 3] == 0x06 {
                let commentLen = Int(PureSwiftZipReader.readUInt16(tailData, at: i + 20))
                if i + 22 + commentLen == tailData.count {
                    eocdRelPos = i
                    break
                }
            }
            i -= 1
        }

        guard let eocdPos = eocdRelPos else {
            try? fh.close()
            throw LocalImportError.invalidArchive("ZIP End-of-Central-Directory signature not found.")
        }

        var totalEntries = UInt64(PureSwiftZipReader.readUInt16(tailData, at: eocdPos + 10))
        var cdSize = UInt64(PureSwiftZipReader.readUInt32(tailData, at: eocdPos + 12))
        var cdOffset = UInt64(PureSwiftZipReader.readUInt32(tailData, at: eocdPos + 16))

        // 2) Handle ZIP64 archives (> 4 GB or > 65,535 entries — common for large Outlook .olm files!)
        let eocdAbsPos = tailOffset + UInt64(eocdPos)
        if (totalEntries == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF), eocdAbsPos >= 20 {
            let locPos = eocdAbsPos - 20
            try fh.seek(toOffset: locPos)
            if let locData = try fh.read(upToCount: 20), locData.count == 20,
               PureSwiftZipReader.readUInt32(locData, at: 0) == 0x07064b50 {
                let zip64EocdOffset = PureSwiftZipReader.readUInt64(locData, at: 8)
                if zip64EocdOffset + 56 <= endPos {
                    try fh.seek(toOffset: zip64EocdOffset)
                    if let z64 = try fh.read(upToCount: 56), z64.count == 56,
                       PureSwiftZipReader.readUInt32(z64, at: 0) == 0x06064b50 {
                        totalEntries = PureSwiftZipReader.readUInt64(z64, at: 32)
                        cdSize = PureSwiftZipReader.readUInt64(z64, at: 40)
                        cdOffset = PureSwiftZipReader.readUInt64(z64, at: 48)
                    }
                }
            }
        }

        guard cdOffset <= endPos, cdSize <= endPos - cdOffset, cdSize <= 512 * 1024 * 1024 else {
            try? fh.close()
            throw LocalImportError.invalidArchive("Central Directory bounds are invalid.")
        }

        // 3) Read and parse Central Directory entries
        try fh.seek(toOffset: cdOffset)
        guard let cdData = try fh.read(upToCount: Int(cdSize)), UInt64(cdData.count) == cdSize else {
            try? fh.close()
            throw LocalImportError.invalidArchive("Could not read Central Directory.")
        }

        var parsed: [Entry] = []
        parsed.reserveCapacity(Int(min(totalEntries, 200_000)))
        var exactMap: [String: Entry] = [:]
        var lowerMap: [String: Entry] = [:]

        var cursor = 0
        while cursor + 46 <= cdData.count {
            let sig = PureSwiftZipReader.readUInt32(cdData, at: cursor)
            guard sig == 0x02014b50 else { break }

            let method = PureSwiftZipReader.readUInt16(cdData, at: cursor + 10)
            var compSize = UInt64(PureSwiftZipReader.readUInt32(cdData, at: cursor + 20))
            var uncompSize = UInt64(PureSwiftZipReader.readUInt32(cdData, at: cursor + 24))
            let nameLen = Int(PureSwiftZipReader.readUInt16(cdData, at: cursor + 28))
            let extraLen = Int(PureSwiftZipReader.readUInt16(cdData, at: cursor + 30))
            let commentLen = Int(PureSwiftZipReader.readUInt16(cdData, at: cursor + 32))
            var localOff = UInt64(PureSwiftZipReader.readUInt32(cdData, at: cursor + 42))

            let nextCursor = cursor + 46 + nameLen + extraLen + commentLen
            guard nextCursor <= cdData.count else { break }

            let nameSlice = cdData[(cursor + 46)..<(cursor + 46 + nameLen)]
            let rawName = String(data: nameSlice, encoding: .utf8)
                ?? String(data: nameSlice, encoding: .isoLatin1)
                ?? ""

            // Parse ZIP64 extended information extra field (header ID 0x0001) if needed
            if compSize == 0xFFFFFFFF || uncompSize == 0xFFFFFFFF || localOff == 0xFFFFFFFF {
                let extraStart = cursor + 46 + nameLen
                let extraEnd = extraStart + extraLen
                var ex = extraStart
                while ex + 4 <= extraEnd {
                    let hid = PureSwiftZipReader.readUInt16(cdData, at: ex)
                    let hlen = Int(PureSwiftZipReader.readUInt16(cdData, at: ex + 2))
                    let bodyStart = ex + 4
                    let bodyEnd = bodyStart + hlen
                    if hid == 0x0001 && bodyEnd <= extraEnd {
                        var zCur = bodyStart
                        if uncompSize == 0xFFFFFFFF && zCur + 8 <= bodyEnd {
                            uncompSize = PureSwiftZipReader.readUInt64(cdData, at: zCur)
                            zCur += 8
                        }
                        if compSize == 0xFFFFFFFF && zCur + 8 <= bodyEnd {
                            compSize = PureSwiftZipReader.readUInt64(cdData, at: zCur)
                            zCur += 8
                        }
                        if localOff == 0xFFFFFFFF && zCur + 8 <= bodyEnd {
                            localOff = PureSwiftZipReader.readUInt64(cdData, at: zCur)
                        }
                        break
                    }
                    ex = bodyEnd
                }
            }

            if let safeName = PureSwiftZipReader.sanitizeArchivePath(rawName), !safeName.hasSuffix("/") {
                let entry = Entry(
                    name: safeName,
                    compressionMethod: method,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOff
                )
                parsed.append(entry)
                exactMap[safeName] = entry
                lowerMap[safeName.lowercased()] = entry
            }

            cursor = nextCursor
        }

        self.entries = parsed
        self.exactLookup = exactMap
        self.lowerLookup = lowerMap
    }

    deinit {
        try? fileHandle.close()
    }

    /// Normalizes a ZIP entry path and rejects path traversal (`..`), absolute paths, and null bytes.
    static func sanitizeArchivePath(_ raw: String) -> String? {
        guard !raw.isEmpty, !raw.contains("\0") else { return nil }
        var s = raw.replacingOccurrences(of: "\\", with: "/")
        while s.hasPrefix("./") { s = String(s.dropFirst(2)) }
        if s.hasPrefix("/") { return nil }
        let comps = s.split(separator: "/")
        for comp in comps {
            if comp == ".." { return nil }
        }
        return s
    }

    func lookupEntry(path rawPath: String) -> Entry? {
        var candidates: [String] = []
        let cleaned = rawPath.replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        candidates.append(cleaned)
        if let decoded = cleaned.removingPercentEncoding, decoded != cleaned {
            candidates.append(decoded)
        }
        for c in candidates {
            var trimmed = c
            while trimmed.hasPrefix("/") { trimmed = String(trimmed.dropFirst()) }
            while trimmed.hasPrefix("./") { trimmed = String(trimmed.dropFirst(2)) }
            if let hit = exactLookup[trimmed] { return hit }
            if let hit = lowerLookup[trimmed.lowercased()] { return hit }
        }
        return nil
    }

    func readData(for entry: Entry) throws -> Data {
        guard entry.uncompressedSize <= PureSwiftZipReader.maxUncompressedBytes else {
            throw LocalImportError.entryTooLarge(entry.name)
        }
        guard entry.localHeaderOffset + 30 <= fileSize else {
            throw LocalImportError.invalidArchive("Local file header offset out of bounds for \(entry.name).")
        }

        try fileHandle.seek(toOffset: entry.localHeaderOffset)
        guard let lfh = try fileHandle.read(upToCount: 30), lfh.count == 30,
              PureSwiftZipReader.readUInt32(lfh, at: 0) == 0x04034b50 else {
            throw LocalImportError.invalidArchive("Invalid local file header for \(entry.name).")
        }

        let nameLen = UInt64(PureSwiftZipReader.readUInt16(lfh, at: 26))
        let extraLen = UInt64(PureSwiftZipReader.readUInt16(lfh, at: 28))
        let dataOffset = entry.localHeaderOffset + 30 + nameLen + extraLen

        guard dataOffset <= fileSize, entry.compressedSize <= fileSize - dataOffset else {
            throw LocalImportError.invalidArchive("Compressed data out of bounds for \(entry.name).")
        }

        if entry.uncompressedSize == 0 && entry.compressedSize == 0 {
            return Data()
        }

        try fileHandle.seek(toOffset: dataOffset)
        guard let compData = try fileHandle.read(upToCount: Int(entry.compressedSize)),
              UInt64(compData.count) == entry.compressedSize else {
            throw LocalImportError.unreadableFile("Truncated entry: \(entry.name)")
        }

        switch entry.compressionMethod {
        case 0: // Stored (uncompressed)
            return compData
        case 8: // Deflate (raw RFC 1951 -> Apple COMPRESSION_ZLIB)
            return try PureSwiftZipReader.inflateRawDeflate(compData, expectedSize: Int(entry.uncompressedSize), entryName: entry.name)
        default:
            throw LocalImportError.unsupportedCompression(entry.compressionMethod)
        }
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int, entryName: String) throws -> Data {
        if compressed.isEmpty { return Data() }

        let dummyPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPtr.deallocate() }
        var stream = compression_stream(
            dst_ptr: dummyPtr, dst_size: 0,
            src_ptr: UnsafePointer(dummyPtr), src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw LocalImportError.decompressionFailed("Could not initialize zlib stream for \(entryName).")
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 64 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        if expectedSize > 0 && expectedSize <= Int(maxUncompressedBytes) {
            output.reserveCapacity(expectedSize)
        }

        try compressed.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = base
            stream.src_size = compressed.count

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize

                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if UInt64(output.count + produced) > maxUncompressedBytes {
                        throw LocalImportError.entryTooLarge(entryName)
                    }
                    output.append(dstBuffer, count: produced)
                }

                if status == COMPRESSION_STATUS_END {
                    break
                } else if status == COMPRESSION_STATUS_OK {
                    if produced == 0 && stream.src_size == 0 {
                        break
                    }
                } else {
                    throw LocalImportError.decompressionFailed("Corrupt deflate stream in \(entryName).")
                }
            }
        }

        return output
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    private static func readUInt64(_ data: Data, at offset: Int) -> UInt64 {
        let lo = UInt64(readUInt32(data, at: offset))
        let hi = UInt64(readUInt32(data, at: offset + 4))
        return lo | (hi << 32)
    }
}

// MARK: - Folder Importer for .eml & .emlx Files (Outlook Drag & Drop, Thunderbird, Apple Mail)

enum EMLFolderImporter {
    /// Recursively discovers all .eml and .emlx files strictly inside `folderURL`.
    static func discoverMessageFiles(in folderURL: URL) -> [URL] {
        let rootStd = folderURL.standardizedFileURL.path
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard ext == "eml" || ext == "emlx" else { continue }
            // Path containment guard (prevents symlink escapes outside chosen folder)
            let resolvedStd = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolvedStd.hasPrefix(rootStd + "/") || resolvedStd == rootStd else { continue }
            if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]), vals.isRegularFile == true {
                results.append(fileURL)
            }
        }
        results.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return results
    }

    /// Reads and parses a single .eml or .emlx file into unified MailItemMeta + ParsedMailDocument.
    static func loadMessage(from fileURL: URL, rootFolderURL: URL, index: Int) throws -> LoadedLocalMessage {
        let rawData = try Data(contentsOf: fileURL)
        let rawSource = decodeRawMessageSource(rawData, isEMLX: fileURL.pathExtension.lowercased() == "emlx")

        let fallbackDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        let fallbackSubject = fileURL.deletingPathExtension().lastPathComponent
        let headerMeta = MIMEParser.parseHeaderMetadata(rawSource: rawSource)

        let effectiveSubject = headerMeta.subject.isEmpty ? fallbackSubject : headerMeta.subject
        let parsedSender = NamingEngine.parseSender(headerMeta.from)
        let effectiveDate = headerMeta.date ?? fallbackDate
        let mailboxName = deriveMailboxName(fileURL: fileURL, rootFolderURL: rootFolderURL)

        let parsedDoc = MIMEParser.parse(
            rawSource: rawSource,
            fallbackSubject: effectiveSubject,
            fallbackSender: headerMeta.from,
            fallbackDate: effectiveDate
        )

        let meta = MailItemMeta(
            index: index,
            messageID: index,
            mailboxName: mailboxName,
            accountName: "Local",
            subject: parsedDoc.subject.isEmpty ? effectiveSubject : parsedDoc.subject,
            senderName: parsedSender.name,
            senderEmail: parsedSender.email,
            receivedDate: effectiveDate,
            attachmentCount: parsedDoc.attachments.count
        )
        let relFolder = deriveRelativeFolderPath(fileURL: fileURL, rootFolderURL: rootFolderURL)
        return LoadedLocalMessage(meta: meta, document: parsedDoc, relativeFolderPath: relFolder)
    }

    static func decodeRawMessageSource(_ data: Data, isEMLX: Bool) -> String {
        var payload = data
        if isEMLX {
            // Apple Mail .emlx starts with ASCII byte-count line ("12345\n") followed by exact RFC 5322 bytes + XML plist trailer
            if let nlIdx = data.firstIndex(of: 0x0A), nlIdx < 32 {
                let lenStr = String(data: data[..<nlIdx], encoding: .ascii)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let bodyStart = data.index(after: nlIdx)
                if let byteLen = Int(lenStr), byteLen > 0 {
                    let endIdx = min(data.endIndex, data.index(bodyStart, offsetBy: byteLen, limitedBy: data.endIndex) ?? data.endIndex)
                    payload = data[bodyStart..<endIdx]
                } else {
                    payload = data[bodyStart...]
                }
            }
        }
        return String(data: payload, encoding: .utf8)
            ?? String(data: payload, encoding: .windowsCP1252)
            ?? String(data: payload, encoding: .isoLatin1)
            ?? ""
    }

    private static func deriveMailboxName(fileURL: URL, rootFolderURL: URL) -> String {
        let parent = fileURL.deletingLastPathComponent().standardizedFileURL
        let root = rootFolderURL.standardizedFileURL
        if parent.path == root.path {
            return root.lastPathComponent
        }
        return parent.lastPathComponent
    }

    static func deriveRelativeFolderPath(fileURL: URL, rootFolderURL: URL) -> [String] {
        let parentPath = fileURL.deletingLastPathComponent().standardizedFileURL.path
        let rootPath = rootFolderURL.standardizedFileURL.path
        guard parentPath != rootPath, parentPath.hasPrefix(rootPath + "/") else {
            return []
        }
        let rel = String(parentPath.dropFirst(rootPath.count + 1))
        return rel.split(separator: "/")
            .map { FileHardening.sanitizeName(String($0), maxLength: 80) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

// MARK: - Microsoft Outlook for Mac (.olm) Archive Importer (XML + Embedded .eml)

final class OLMArchiveImporter {
    enum EntryKind {
        case outlookXML(PureSwiftZipReader.Entry)
        case embeddedEML(PureSwiftZipReader.Entry)

        var archivePath: String {
            switch self {
            case .outlookXML(let e): return e.name
            case .embeddedEML(let e): return e.name
            }
        }
    }

    let archiveURL: URL
    private let zip: PureSwiftZipReader
    let messageEntries: [EntryKind]

    init(archiveURL: URL) throws {
        self.archiveURL = archiveURL
        let reader = try PureSwiftZipReader(url: archiveURL)
        self.zip = reader

        var found: [EntryKind] = []
        for entry in reader.entries {
            let lower = entry.name.lowercased()
            let base = (entry.name as NSString).lastPathComponent.lowercased()
            if lower.hasSuffix(".eml") || lower.hasSuffix(".emlx") {
                found.append(.embeddedEML(entry))
            } else if lower.hasSuffix(".xml") && base.hasPrefix("message_") {
                // Skip non-email Outlook items if present (calendar/contacts/tasks/notes)
                if lower.contains("com.microsoft.__calendar")
                    || lower.contains("com.microsoft.__contacts")
                    || lower.contains("com.microsoft.__tasks")
                    || lower.contains("com.microsoft.__notes") {
                    continue
                }
                found.append(.outlookXML(entry))
            }
        }
        found.sort { $0.archivePath.localizedStandardCompare($1.archivePath) == .orderedAscending }
        self.messageEntries = found
    }

    func loadMessage(at zeroBasedOffset: Int) throws -> LoadedLocalMessage {
        let entryKind = messageEntries[zeroBasedOffset]
        let index = zeroBasedOffset + 1

        switch entryKind {
        case .embeddedEML(let zipEntry):
            let rawData = try zip.readData(for: zipEntry)
            let isEMLX = zipEntry.name.lowercased().hasSuffix(".emlx")
            let rawSource = EMLFolderImporter.decodeRawMessageSource(rawData, isEMLX: isEMLX)
            let headerMeta = MIMEParser.parseHeaderMetadata(rawSource: rawSource)
            let fallbackSubject = ((zipEntry.name as NSString).lastPathComponent as NSString).deletingPathExtension
            let effectiveSubject = headerMeta.subject.isEmpty ? fallbackSubject : headerMeta.subject
            let parsedSender = NamingEngine.parseSender(headerMeta.from)
            let effectiveDate = headerMeta.date ?? Date()
            let mailboxName = OLMArchiveImporter.extractMailboxName(fromArchivePath: zipEntry.name)

            let parsedDoc = MIMEParser.parse(
                rawSource: rawSource,
                fallbackSubject: effectiveSubject,
                fallbackSender: headerMeta.from,
                fallbackDate: effectiveDate
            )
            let meta = MailItemMeta(
                index: index,
                messageID: index,
                mailboxName: mailboxName,
                accountName: OLMArchiveImporter.extractAccountName(fromArchivePath: zipEntry.name),
                subject: parsedDoc.subject.isEmpty ? effectiveSubject : parsedDoc.subject,
                senderName: parsedSender.name,
                senderEmail: parsedSender.email,
                receivedDate: effectiveDate,
                attachmentCount: parsedDoc.attachments.count
            )
            let relFolder = OLMArchiveImporter.extractRelativeFolderPath(fromArchivePath: zipEntry.name)
            return LoadedLocalMessage(meta: meta, document: parsedDoc, relativeFolderPath: relFolder)

        case .outlookXML(let zipEntry):
            let xmlData = try zip.readData(for: zipEntry)
            let xmlParser = OLMMessageXMLParser()
            let parsedXML = xmlParser.parse(data: xmlData)

            let subject = parsedXML.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let senderName = parsedXML.senderName.isEmpty ? parsedXML.senderEmail : parsedXML.senderName
            let senderEmail = parsedXML.senderEmail
            let fromDisplay: String
            if !senderName.isEmpty && !senderEmail.isEmpty && senderName != senderEmail {
                fromDisplay = "\(senderName) <\(senderEmail)>"
            } else {
                fromDisplay = senderEmail.isEmpty ? senderName : senderEmail
            }

            let toDisplay = parsedXML.toAddresses.joined(separator: ", ")
            let ccDisplay = parsedXML.ccAddresses.joined(separator: ", ")
            let receivedDate = MIMEParser.parseMessageDate(parsedXML.receivedTime)
                ?? MIMEParser.parseMessageDate(parsedXML.sentTime)
                ?? Date()

            let mailboxName = OLMArchiveImporter.extractMailboxName(fromArchivePath: zipEntry.name)
            let accountName = OLMArchiveImporter.extractAccountName(fromArchivePath: zipEntry.name)

            let lowerHTML = (parsedXML.htmlBody ?? "").lowercased()
            var cidMap: [String: String] = [:]
            var attachments: [MIMEAttachment] = []

            for rawAtt in parsedXML.attachments {
                let mimeLower = rawAtt.contentType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let fname = OLMArchiveImporter.resolveAttachmentFilename(rawAtt)
                let lowerFname = fname.lowercased()

                // Skip detached S/MIME & PGP signature metadata
                if mimeLower == "application/pkcs7-signature"
                    || mimeLower == "application/x-pkcs7-signature"
                    || mimeLower == "application/pgp-signature"
                    || lowerFname == "smime.p7s"
                    || lowerFname == "signature.asc" {
                    continue
                }

                // Resolve attachment bytes inside the .olm ZIP archive
                guard let attZipEntry = resolveAttachmentEntry(urlAttr: rawAtt.url, messageEntryPath: zipEntry.name),
                      let attData = try? zip.readData(for: attZipEntry) else {
                    continue
                }

                let cid = rawAtt.contentID.trimmingCharacters(in: CharacterSet(charactersIn: " <>\""))
                let effectiveMime = mimeLower.isEmpty ? OLMArchiveImporter.guessMimeType(fromFilename: fname) : mimeLower
                let referencedCID = !cid.isEmpty && lowerHTML.contains("cid:\(cid.lowercased())")
                let isInlineImage = effectiveMime.hasPrefix("image/") && (!cid.isEmpty && (referencedCID || rawAtt.isInline))

                if !cid.isEmpty && effectiveMime.hasPrefix("image/") && !attData.isEmpty {
                    cidMap[cid] = MIMEParser.makeInlineImageDataURL(data: attData, mimeType: effectiveMime)
                }

                attachments.append(MIMEAttachment(
                    filename: fname,
                    mimeType: effectiveMime,
                    data: attData,
                    isInlineCID: isInlineImage,
                    isLikelyPartial: false
                ))
            }

            let useHTML = parsedXML.hasHTML || !(parsedXML.htmlBody ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let doc = MIMEParser.buildPreParsedDocument(
                subject: subject,
                from: fromDisplay,
                to: toDisplay,
                cc: ccDisplay,
                date: receivedDate,
                htmlBody: useHTML ? parsedXML.htmlBody : nil,
                plainBody: parsedXML.plainBody,
                cidMap: cidMap,
                attachments: attachments
            )

            let meta = MailItemMeta(
                index: index,
                messageID: index,
                mailboxName: mailboxName,
                accountName: accountName,
                subject: subject,
                senderName: senderName,
                senderEmail: senderEmail,
                receivedDate: receivedDate,
                attachmentCount: attachments.count
            )
            let relFolder = OLMArchiveImporter.extractRelativeFolderPath(fromArchivePath: zipEntry.name)
            return LoadedLocalMessage(meta: meta, document: doc, relativeFolderPath: relFolder)
        }
    }

    private func resolveAttachmentEntry(urlAttr: String, messageEntryPath: String) -> PureSwiftZipReader.Entry? {
        guard !urlAttr.isEmpty else { return nil }
        if let direct = zip.lookupEntry(path: urlAttr) {
            return direct
        }
        // Fallback: relative to the message XML's directory inside the .olm archive
        let msgDir = (messageEntryPath as NSString).deletingLastPathComponent
        if !msgDir.isEmpty {
            let relPath = msgDir + "/" + urlAttr
            if let relHit = zip.lookupEntry(path: relPath) {
                return relHit
            }
        }
        return nil
    }

    private static func resolveAttachmentFilename(_ att: OLMMessageXMLParser.RawAttachment) -> String {
        var name = att.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = (att.url as NSString).lastPathComponent
        }
        if name.isEmpty {
            name = "attachment"
        }
        let ext = att.fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if !ext.isEmpty && !name.lowercased().hasSuffix(".\(ext.lowercased())") {
            name += ".\(ext)"
        }
        return name
    }

    static func guessMimeType(fromFilename name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "ics": return "text/calendar"
        default: return "application/octet-stream"
        }
    }

    private static func extractMailboxName(fromArchivePath path: String) -> String {
        let comps = path.split(separator: "/").map(String.init)
        guard comps.count >= 2 else { return "Outlook" }
        // e.g. Accounts/Work/com.microsoft.__Messages/Inbox/message_00001.xml -> "Inbox"
        return comps[comps.count - 2]
    }

    private static func extractAccountName(fromArchivePath path: String) -> String {
        let comps = path.split(separator: "/").map(String.init)
        if let idx = comps.firstIndex(where: { $0.lowercased() == "accounts" }), idx + 1 < comps.count {
            return comps[idx + 1]
        }
        return "Outlook"
    }

    static func extractRelativeFolderPath(fromArchivePath path: String) -> [String] {
        let comps = path.split(separator: "/").map(String.init)
        guard comps.count >= 2 else { return [] }
        let dirComps = Array(comps.dropLast())
        var cleaned: [String] = []
        for c in dirComps {
            let lower = c.lowercased()
            if lower == "accounts" || lower.hasPrefix("com.microsoft.__") {
                continue
            }
            let safe = FileHardening.sanitizeName(c, maxLength: 80)
            if !safe.isEmpty && safe != "." && safe != ".." {
                cleaned.append(safe)
            }
        }
        return cleaned
    }
}

// MARK: - Streaming XMLParser for Outlook for Mac message_*.xml

private final class OLMMessageXMLParser: NSObject, XMLParserDelegate {
    struct RawAttachment {
        let name: String
        let contentType: String
        let url: String
        let contentID: String
        let fileExtension: String
        let isInline: Bool
    }

    struct ParsedOLMMessage {
        var subject: String = ""
        var senderName: String = ""
        var senderEmail: String = ""
        var toAddresses: [String] = []
        var ccAddresses: [String] = []
        var receivedTime: String = ""
        var sentTime: String = ""
        var htmlBody: String? = nil
        var plainBody: String? = nil
        var hasHTML: Bool = false
        var attachments: [RawAttachment] = []
    }

    private var result = ParsedOLMMessage()
    private var elementStack: [String] = []
    private var currentText = ""

    func parse(data: Data) -> ParsedOLMMessage {
        result = ParsedOLMMessage()
        elementStack = []
        currentText = ""

        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false // XXE hardening
        parser.parse()
        return result
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let parent = elementStack.last ?? ""
        elementStack.append(elementName)
        currentText = ""

        if elementName == "emailAddress" {
            let name = attributeDict["OPFContactEmailAddressName"] ?? ""
            let addr = attributeDict["OPFContactEmailAddressAddress"] ?? ""
            let formatted: String
            if !name.isEmpty && !addr.isEmpty && name != addr {
                formatted = "\(name) <\(addr)>"
            } else {
                formatted = addr.isEmpty ? name : addr
            }

            if parent == "OPFMessageCopySenderAddress" || parent == "OPFMessageCopyFromAddresses" {
                if result.senderEmail.isEmpty {
                    result.senderName = name
                    result.senderEmail = addr
                }
            } else if parent == "OPFMessageCopyToAddresses" {
                if !formatted.isEmpty { result.toAddresses.append(formatted) }
            } else if parent == "OPFMessageCopyCCAddresses" {
                if !formatted.isEmpty { result.ccAddresses.append(formatted) }
            }
        } else if elementName == "messageAttachment" {
            let name = attributeDict["OPFAttachmentName"] ?? ""
            let ctype = attributeDict["OPFAttachmentContentType"] ?? ""
            let url = attributeDict["OPFAttachmentURL"] ?? ""
            let cid = attributeDict["OPFAttachmentContentID"] ?? ""
            let ext = attributeDict["OPFAttachmentContentExtension"] ?? ""
            let inlineVal = (attributeDict["OPFAttachmentIsInline"] ?? "").lowercased()
            let isInline = (inlineVal == "1" || inlineVal == "true") || !cid.isEmpty
            result.attachments.append(RawAttachment(
                name: name,
                contentType: ctype,
                url: url,
                contentID: cid,
                fileExtension: ext,
                isInline: isInline
            ))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let text = currentText
        switch elementName {
        case "OPFMessageCopySubject":
            if result.subject.isEmpty { result.subject = text }
        case "OPFMessageCopyReceivedTime":
            if result.receivedTime.isEmpty { result.receivedTime = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        case "OPFMessageCopySentTime":
            if result.sentTime.isEmpty { result.sentTime = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        case "OPFMessageCopyHTMLBody":
            if !text.isEmpty { result.htmlBody = text }
        case "OPFMessageCopyBody":
            if !text.isEmpty { result.plainBody = text }
        case "OPFMessageGetHasHTML":
            let v = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            result.hasHTML = (v == "1" || v == "true")
        default:
            break
        }
        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
        currentText = ""
    }
}
