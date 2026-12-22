import Foundation

// MARK: - Apple Mail Library Direct Importer (~/Library/Mail/V* & .mbox — 100% Read-Only)

enum MailLibraryAccessStatus {
    case readable(effectiveRoot: URL, mailVersionLabel: String)
    case fullDiskAccessRequired(targetURL: URL)
    case notFound(targetURL: URL)
}

enum MailboxRole: String {
    case account
    case inbox
    case sent
    case archive
    case drafts
    case trash
    case junk
    case other

    var isTrashOrJunk: Bool {
        self == .trash || self == .junk
    }
}

enum MailLibraryMessageRef {
    case emlxFile(url: URL, isPartial: Bool, messageNumericID: String)
    case mboxSlice(mboxFileURL: URL, offset: UInt64, length: Int, sliceIndex: Int)

    var displayLabel: String {
        switch self {
        case .emlxFile(let url, _, _):
            return url.lastPathComponent
        case .mboxSlice(let url, _, _, let idx):
            return "\(url.lastPathComponent)#\(idx + 1)"
        }
    }

    var stableKey: String {
        switch self {
        case .emlxFile(_, _, let numericID):
            return "emlx:\(numericID)"
        case .mboxSlice(_, let offset, _, let idx):
            return "mbox:\(idx):\(offset)"
        }
    }
}

// MARK: - Fast Append-Only Export Resume Store (_export_resume.txt)

final class ExportResumeStore {
    let fileURL: URL
    private(set) var completedKeys: Set<String> = []

    init(destinationURL: URL) {
        self.fileURL = destinationURL.appendingPathComponent("_export_resume.txt", isDirectory: false)
        reload()
    }

    func reload() {
        completedKeys.removeAll()
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                completedKeys.insert(trimmed)
            }
        }
    }

    func contains(_ key: String) -> Bool {
        completedKeys.contains(key)
    }

    func markCompleted(_ key: String) {
        guard !key.isEmpty, !completedKeys.contains(key) else { return }
        completedKeys.insert(key)
        guard let lineData = "\(key)\n".data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: fileURL.path),
           let fh = try? FileHandle(forWritingTo: fileURL) {
            defer { try? fh.close() }
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: lineData)
        } else {
            try? lineData.write(to: fileURL, options: .atomic)
        }
    }
}

final class MailLibraryNode {
    let id: String
    let displayName: String
    let safeFolderName: String
    let accountName: String
    let role: MailboxRole
    let folderURL: URL
    let relativeFolderPath: [String]
    weak var parent: MailLibraryNode?
    var children: [MailLibraryNode] = []
    var messages: [MailLibraryMessageRef] = []
    var isSelected: Bool = false

    init(
        id: String,
        displayName: String,
        accountName: String,
        role: MailboxRole,
        folderURL: URL,
        relativeFolderPath: [String],
        parent: MailLibraryNode? = nil,
        messages: [MailLibraryMessageRef] = [],
        isSelected: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.safeFolderName = FileHardening.sanitizeName(displayName, maxLength: 80)
        self.accountName = accountName
        self.role = role
        self.folderURL = folderURL
        self.relativeFolderPath = relativeFolderPath
        self.parent = parent
        self.messages = messages
        self.isSelected = isSelected
    }

    var recursiveMessageCount: Int {
        messages.count + children.reduce(0) { $0 + $1.recursiveMessageCount }
    }

    func setSelectedRecursively(_ selected: Bool) {
        isSelected = selected
        for child in children {
            child.setSelectedRecursively(selected)
        }
    }

    func collectSelectedMessages() -> [(node: MailLibraryNode, ref: MailLibraryMessageRef)] {
        var result: [(MailLibraryNode, MailLibraryMessageRef)] = []
        if isSelected {
            for ref in messages {
                result.append((self, ref))
            }
        }
        for child in children {
            result.append(contentsOf: child.collectSelectedMessages())
        }
        return result
    }

    func flattenedAll() -> [MailLibraryNode] {
        var result: [MailLibraryNode] = [self]
        for child in children {
            result.append(contentsOf: child.flattenedAll())
        }
        return result
    }

    func isUnderInboxOrSent() -> Bool {
        if role == .inbox || role == .sent { return true }
        var cur = parent
        while let p = cur {
            if p.role == .inbox || p.role == .sent { return true }
            cur = p.parent
        }
        return false
    }
}

enum MailLibraryImporter {
    static var defaultMailLibraryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mail", isDirectory: true)
    }

    /// Checks whether the target Mail Library or .mbox directory exists and is readable (detects TCC Full Disk Access denials).
    static func checkAccess(at rootURL: URL) -> MailLibraryAccessStatus {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            return .notFound(targetURL: rootURL)
        }

        do {
            let entries = try fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            // If this is ~/Library/Mail (contains V10, V11, V12...), pick the highest V<N>
            let versionDirs: [(ver: Int, url: URL, name: String)] = entries.compactMap { url in
                let name = url.lastPathComponent
                guard name.hasPrefix("V"), let num = Int(name.dropFirst()), num > 0 else { return nil }
                var subIsDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &subIsDir), subIsDir.boolValue else { return nil }
                return (num, url, name)
            }.sorted { $0.ver > $1.ver }

            if let latest = versionDirs.first {
                // Verify we can actually read inside V<N> (TCC sometimes lets ~/Library/Mail list but blocks V10)
                _ = try fm.contentsOfDirectory(atPath: latest.url.path)
                return .readable(effectiveRoot: latest.url, mailVersionLabel: latest.name)
            }
            return .readable(effectiveRoot: rootURL, mailVersionLabel: rootURL.lastPathComponent)
        } catch let err as NSError {
            if err.domain == NSCocoaErrorDomain && (err.code == NSFileReadNoPermissionError || err.code == 257) {
                return .fullDiskAccessRequired(targetURL: rootURL)
            }
            if err.domain == NSPOSIXErrorDomain && (err.code == Int(EPERM) || err.code == Int(EACCES)) {
                return .fullDiskAccessRequired(targetURL: rootURL)
            }
            return .fullDiskAccessRequired(targetURL: rootURL)
        }
    }

    /// Discovers accounts and their nested .mbox hierarchy under `effectiveRoot` (~/Library/Mail/V*, account folder, or exported .mbox).
    static func discoverTree(at rootURL: URL) throws -> [MailLibraryNode] {
        let fm = FileManager.default
        let stdRoot = rootURL.standardizedFileURL

        // Case 1: The user directly picked a single .mbox bundle
        if stdRoot.pathExtension.lowercased() == "mbox" {
            let account = "Exported"
            if let node = buildMailboxNode(
                mboxURL: stdRoot,
                accountName: account,
                parentPath: [],
                parentNode: nil,
                allowedRootPath: stdRoot.path
            ) {
                node.setSelectedRecursively(true)
                return [node]
            }
            return []
        }

        let children = try fm.contentsOfDirectory(
            at: stdRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        // Check if this directory directly contains .mbox directories (e.g. a single account folder or folder of exported .mbox bundles)
        let directMboxes = children.filter { $0.pathExtension.lowercased() == "mbox" }
        if !directMboxes.isEmpty {
            let inferredAccount = inferAccountName(in: stdRoot)
            let acctNode = MailLibraryNode(
                id: stdRoot.path,
                displayName: inferredAccount,
                accountName: inferredAccount,
                role: .account,
                folderURL: stdRoot,
                relativeFolderPath: [FileHardening.sanitizeName(inferredAccount, maxLength: 60)],
                parent: nil,
                messages: [],
                isSelected: false
            )
            for mbox in directMboxes {
                if let child = buildMailboxNode(
                    mboxURL: mbox,
                    accountName: inferredAccount,
                    parentPath: acctNode.relativeFolderPath,
                    parentNode: acctNode,
                    allowedRootPath: stdRoot.path
                ) {
                    acctNode.children.append(child)
                }
            }
            applyInboxAndSentSelection(to: [acctNode])
            return acctNode.children.isEmpty ? [] : [acctNode]
        }

        // Case 2: Standard ~/Library/Mail/V<N>/ directory containing account UUID dirs + Mailboxes
        var accountNodes: [MailLibraryNode] = []
        for entry in children {
            let name = entry.lastPathComponent
            if name == "MailData" || name.hasPrefix(".") { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard isContained(entry, withinRootPath: stdRoot.path) else { continue }

            let subEntries = (try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let mboxes = subEntries
                .filter { $0.pathExtension.lowercased() == "mbox" }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            guard !mboxes.isEmpty else { continue }

            let accountLabel = inferAccountName(in: entry)
            let safeAcct = FileHardening.sanitizeName(accountLabel, maxLength: 60)
            let acctNode = MailLibraryNode(
                id: entry.path,
                displayName: accountLabel,
                accountName: accountLabel,
                role: .account,
                folderURL: entry,
                relativeFolderPath: [safeAcct],
                parent: nil,
                messages: [],
                isSelected: false
            )

            for mbox in mboxes {
                if let child = buildMailboxNode(
                    mboxURL: mbox,
                    accountName: accountLabel,
                    parentPath: acctNode.relativeFolderPath,
                    parentNode: acctNode,
                    allowedRootPath: stdRoot.path
                ) {
                    acctNode.children.append(child)
                }
            }

            if acctNode.recursiveMessageCount > 0 || !acctNode.children.isEmpty {
                accountNodes.append(acctNode)
            }
        }

        // Default selection: Inbox & Sent (+ all their subfolders), matching the primary workflow
        applyInboxAndSentSelection(to: accountNodes)
        return accountNodes
    }

    /// Selects Inbox, Sent, and all of their nested subfolders across all accounts (deselects Trash/Junk/Drafts/other).
    /// If no Inbox or Sent folder exists in a custom folder (e.g. exported .mbox), selects all non-trash/junk mailboxes.
    static func applyInboxAndSentSelection(to roots: [MailLibraryNode]) {
        var foundInboxOrSent = false
        for root in roots {
            for node in root.flattenedAll() {
                if node.role == .inbox || node.role == .sent {
                    foundInboxOrSent = true
                    break
                }
            }
        }

        for root in roots {
            if foundInboxOrSent {
                for node in root.flattenedAll() {
                    if node.role == .account {
                        node.isSelected = false
                    } else {
                        node.isSelected = node.isUnderInboxOrSent() && !node.role.isTrashOrJunk
                    }
                }
                syncAccountCheckboxStates(roots: [root])
            } else {
                applyAllNonTrashSelection(to: [root])
            }
        }
    }

    static func applyAllNonTrashSelection(to roots: [MailLibraryNode]) {
        func mark(_ node: MailLibraryNode, excludedAncestor: Bool) {
            let excluded = excludedAncestor || node.role.isTrashOrJunk
            if node.role != .account {
                node.isSelected = !excluded
            }
            for child in node.children {
                mark(child, excludedAncestor: excluded)
            }
        }
        for root in roots {
            mark(root, excludedAncestor: false)
        }
        syncAccountCheckboxStates(roots: roots)
    }

    static func syncAccountCheckboxStates(roots: [MailLibraryNode]) {
        for root in roots where root.role == .account {
            let descendants = root.children.flatMap { $0.flattenedAll() }
            root.isSelected = !descendants.isEmpty && descendants.allSatisfy { $0.isSelected }
        }
    }

    // MARK: - Recursive .mbox Node Builder

    private static func buildMailboxNode(
        mboxURL: URL,
        accountName: String,
        parentPath: [String],
        parentNode: MailLibraryNode?,
        allowedRootPath: String
    ) -> MailLibraryNode? {
        guard isContained(mboxURL, withinRootPath: allowedRootPath) else { return nil }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: mboxURL.path, isDirectory: &isDir), isDir.boolValue else { return nil }

        let rawStem = mboxURL.deletingPathExtension().lastPathComponent
        let decodedName = decodeIMAPModifiedUTF7(rawStem)
        let role = classifyMailboxRole(decodedName)
        let safeSeg = FileHardening.sanitizeName(decodedName, maxLength: 80)
        let relPath = parentPath + [safeSeg.isEmpty ? "Mailbox" : safeSeg]

        let discoveredMessages = collectMessagesInMbox(mboxURL: mboxURL, allowedRootPath: allowedRootPath)

        let node = MailLibraryNode(
            id: mboxURL.path,
            displayName: decodedName,
            accountName: accountName,
            role: role,
            folderURL: mboxURL,
            relativeFolderPath: relPath,
            parent: parentNode,
            messages: discoveredMessages,
            isSelected: false
        )

        // Nested child .mbox folders inside this .mbox directory (standard Apple Mail subfolder structure)
        if let subItems = try? fm.contentsOfDirectory(
            at: mboxURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            let childMboxes = subItems
                .filter { $0.pathExtension.lowercased() == "mbox" }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for childURL in childMboxes {
                if let childNode = buildMailboxNode(
                    mboxURL: childURL,
                    accountName: accountName,
                    parentPath: relPath,
                    parentNode: node,
                    allowedRootPath: allowedRootPath
                ) {
                    node.children.append(childNode)
                }
            }
        }

        return node
    }

    /// Collects all .emlx / .partial.emlx files belonging directly to `mboxURL` (without descending into nested child .mbox directories),
    /// or slices a classic RFC 4155 `mbox` file if exported via Apple Mail's "Export Mailbox…".
    private static func collectMessagesInMbox(mboxURL: URL, allowedRootPath: String) -> [MailLibraryMessageRef] {
        let fm = FileManager.default
        var byNumericID: [String: (url: URL, isPartial: Bool)] = [:]
        var orderedNonNumeric: [(url: URL, isPartial: Bool)] = []

        func scanDir(_ dirURL: URL) {
            guard isContained(dirURL, withinRootPath: allowedRootPath) else { return }
            guard let items = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            for item in items {
                let name = item.lastPathComponent
                let lower = name.lowercased()
                if lower.hasSuffix(".mbox") || lower == "attachments" {
                    // Do not descend into child mailboxes or attachment storage directories
                    continue
                }
                guard isContained(item, withinRootPath: allowedRootPath) else { continue }
                let vals = try? item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if vals?.isDirectory == true {
                    scanDir(item)
                } else if vals?.isRegularFile == true && lower.hasSuffix(".emlx") {
                    let isPartial = lower.hasSuffix(".partial.emlx")
                    let idKey: String
                    if isPartial {
                        idKey = String(name.dropLast(".partial.emlx".count))
                    } else {
                        idKey = String(name.dropLast(".emlx".count))
                    }
                    if !idKey.isEmpty && idKey.allSatisfy({ $0.isNumber }) {
                        // Prefer full .emlx over .partial.emlx if both exist for the same ID
                        if let existing = byNumericID[idKey] {
                            if existing.isPartial && !isPartial {
                                byNumericID[idKey] = (item, false)
                            }
                        } else {
                            byNumericID[idKey] = (item, isPartial)
                        }
                    } else {
                        orderedNonNumeric.append((item, isPartial))
                    }
                }
            }
        }

        scanDir(mboxURL)

        var refs: [MailLibraryMessageRef] = []
        let sortedIDs = byNumericID.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        for idKey in sortedIDs {
            if let entry = byNumericID[idKey] {
                refs.append(.emlxFile(url: entry.url, isPartial: entry.isPartial, messageNumericID: idKey))
            }
        }
        for entry in orderedNonNumeric.sorted(by: { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }) {
            let stem = entry.url.deletingPathExtension().lastPathComponent
            refs.append(.emlxFile(url: entry.url, isPartial: entry.isPartial, messageNumericID: stem))
        }

        if !refs.isEmpty {
            return refs
        }

        // Fallback: Apple Mail "Export Mailbox…" produces a classic RFC 4155 `mbox` file inside `Name.mbox/mbox`
        let classicMbox = mboxURL.appendingPathComponent("mbox")
        if fm.fileExists(atPath: classicMbox.path), isContained(classicMbox, withinRootPath: allowedRootPath) {
            return indexClassicMboxFile(classicMbox)
        }
        return []
    }

    /// Streams through a classic RFC 4155 `mbox` file and records byte ranges of each message without keeping bodies in RAM.
    static func indexClassicMboxFile(_ fileURL: URL) -> [MailLibraryMessageRef] {
        guard let fh = try? FileHandle(forReadingFrom: fileURL) else { return [] }
        defer { try? fh.close() }

        let chunkSize = 256 * 1024
        var fileOffset: UInt64 = 0
        var leftover = Data()
        var messageStarts: [UInt64] = []
        var totalSize: UInt64 = 0

        let fromPrefix = Data("From ".utf8)

        while true {
            let chunk = (try? fh.read(upToCount: chunkSize)) ?? Data()
            if chunk.isEmpty { break }
            totalSize += UInt64(chunk.count)

            var buffer = leftover
            let bufferBaseOffset = fileOffset - UInt64(leftover.count)
            buffer.append(chunk)
            fileOffset += UInt64(chunk.count)

            var lineStart = 0
            while lineStart < buffer.count {
                guard let nlIdx = buffer[lineStart...].firstIndex(of: 0x0A) else {
                    break
                }
                let lineSlice = buffer[lineStart..<nlIdx]
                if lineSlice.count >= fromPrefix.count && lineSlice.prefix(fromPrefix.count) == fromPrefix {
                    let msgBodyStart = bufferBaseOffset + UInt64(nlIdx + 1)
                    messageStarts.append(msgBodyStart)
                }
                lineStart = nlIdx + 1
            }

            leftover = (lineStart < buffer.count) ? Data(buffer[lineStart...]) : Data()
        }

        guard !messageStarts.isEmpty else { return [] }

        // Compute end offsets (each message ends right before the next "From " separator line)
        // Re-scan exact start-of-"From "-line offsets using a tiny lookback (at most 1024 bytes before next body start)
        var refs: [MailLibraryMessageRef] = []
        for idx in 0..<messageStarts.count {
            let start = messageStarts[idx]
            let end: UInt64
            if idx + 1 < messageStarts.count {
                // Step back to before the next "From " separator line
                let nextBody = messageStarts[idx + 1]
                let searchStart = nextBody > 512 ? nextBody - 512 : start
                if (try? fh.seek(toOffset: searchStart)) != nil,
                   let tail = try? fh.read(upToCount: Int(nextBody - searchStart)),
                   let sepRange = tail.range(of: Data("\nFrom ".utf8), options: .backwards) {
                    end = searchStart + UInt64(sepRange.lowerBound)
                } else {
                    end = nextBody
                }
            } else {
                end = totalSize
            }
            if end > start {
                let len = Int(min(end - start, 256 * 1024 * 1024))
                refs.append(.mboxSlice(mboxFileURL: fileURL, offset: start, length: len, sliceIndex: idx))
            }
        }
        return refs
    }

    // MARK: - Loading Messages (with .partial.emlx + External Attachments/ Assembly)

    static func loadMessage(
        node: MailLibraryNode,
        ref: MailLibraryMessageRef,
        allowedRootPath: String,
        index: Int,
        skipInlineImages: Bool = true
    ) throws -> LoadedLocalMessage {
        switch ref {
        case .emlxFile(let fileURL, let isPartial, let numericID):
            guard isContained(fileURL, withinRootPath: allowedRootPath) else {
                throw LocalImportError.unreadableFile("Path escapes selected Mail Library root.")
            }
            let rawData = try Data(contentsOf: fileURL)
            let rawSource = EMLFolderImporter.decodeRawMessageSource(rawData, isEMLX: true)
            let fallbackDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let fallbackSubject = fileURL.deletingPathExtension().lastPathComponent
            let headerMeta = MIMEParser.parseHeaderMetadata(rawSource: rawSource)

            let effectiveSubject = headerMeta.subject.isEmpty ? fallbackSubject : headerMeta.subject
            let parsedSender = NamingEngine.parseSender(headerMeta.from)
            let effectiveDate = headerMeta.date ?? fallbackDate

            var parsedDoc = MIMEParser.parse(
                rawSource: rawSource,
                fallbackSubject: effectiveSubject,
                fallbackSender: headerMeta.from,
                fallbackDate: effectiveDate
            )

            var missingLocal: [String] = []
            if isPartial {
                let merged = mergeExternalAppleMailAttachments(
                    emlxURL: fileURL,
                    messageNumericID: numericID,
                    document: parsedDoc,
                    allowedRootPath: allowedRootPath,
                    skipInlineImages: skipInlineImages
                )
                parsedDoc = merged.document
                missingLocal = merged.missingLocalAttachments
            }

            let meta = MailItemMeta(
                index: index,
                messageID: Int(numericID) ?? index,
                mailboxName: node.displayName,
                accountName: node.accountName,
                subject: parsedDoc.subject.isEmpty ? effectiveSubject : parsedDoc.subject,
                senderName: parsedSender.name,
                senderEmail: parsedSender.email,
                receivedDate: effectiveDate,
                attachmentCount: parsedDoc.attachments.count
            )
            return LoadedLocalMessage(
                meta: meta,
                document: parsedDoc,
                relativeFolderPath: node.relativeFolderPath,
                missingLocalAttachments: missingLocal
            )

        case .mboxSlice(let mboxFileURL, let offset, let length, let sliceIndex):
            guard isContained(mboxFileURL, withinRootPath: allowedRootPath) else {
                throw LocalImportError.unreadableFile("Path escapes selected mbox root.")
            }
            let fh = try FileHandle(forReadingFrom: mboxFileURL)
            defer { try? fh.close() }
            try fh.seek(toOffset: offset)
            let rawSlice = (try fh.read(upToCount: length)) ?? Data()
            var rawSource = EMLFolderImporter.decodeRawMessageSource(rawSlice, isEMLX: false)
            // RFC 4155 unescape ">From " lines at start of lines
            rawSource = rawSource.replacingOccurrences(of: "\n>From ", with: "\nFrom ")

            let headerMeta = MIMEParser.parseHeaderMetadata(rawSource: rawSource)
            let effectiveSubject = headerMeta.subject.isEmpty ? "Message \(sliceIndex + 1)" : headerMeta.subject
            let parsedSender = NamingEngine.parseSender(headerMeta.from)
            let effectiveDate = headerMeta.date ?? Date()

            let parsedDoc = MIMEParser.parse(
                rawSource: rawSource,
                fallbackSubject: effectiveSubject,
                fallbackSender: headerMeta.from,
                fallbackDate: effectiveDate
            )

            let meta = MailItemMeta(
                index: index,
                messageID: sliceIndex + 1,
                mailboxName: node.displayName,
                accountName: node.accountName,
                subject: parsedDoc.subject.isEmpty ? effectiveSubject : parsedDoc.subject,
                senderName: parsedSender.name,
                senderEmail: parsedSender.email,
                receivedDate: effectiveDate,
                attachmentCount: parsedDoc.attachments.count
            )
            return LoadedLocalMessage(
                meta: meta,
                document: parsedDoc,
                relativeFolderPath: node.relativeFolderPath
            )
        }
    }

    /// Locates Apple Mail's external `Attachments/<numericID>/<part>/<filename>` files for a `.partial.emlx`
    /// across both standard sibling bucket directories and migrated ancestor `Attachments/` directories,
    /// then merges their real binary payloads into the parsed MIME document.
    static func mergeExternalAppleMailAttachments(
        emlxURL: URL,
        messageNumericID: String,
        document: ParsedMailDocument,
        allowedRootPath: String,
        skipInlineImages: Bool = true
    ) -> (document: ParsedMailDocument, missingLocalAttachments: [String]) {
        let fm = FileManager.default
        // Check sibling Attachments/<id>/ first, then walk up to the .mbox boundary (covers migrated Data/Attachments/ & <UUID>/Attachments/)
        var candidateAttachmentDirs: [URL] = []
        var cursorDir = emlxURL.deletingLastPathComponent().deletingLastPathComponent()
        for _ in 0..<5 {
            let candidate = cursorDir
                .appendingPathComponent("Attachments", isDirectory: true)
                .appendingPathComponent(messageNumericID, isDirectory: true)
            if isContained(candidate, withinRootPath: allowedRootPath) {
                candidateAttachmentDirs.append(candidate)
            }
            if cursorDir.pathExtension.lowercased() == "mbox" || cursorDir.standardizedFileURL.path == URL(fileURLWithPath: allowedRootPath).standardizedFileURL.path {
                break
            }
            let nextUp = cursorDir.deletingLastPathComponent()
            if nextUp.path == cursorDir.path { break }
            cursorDir = nextUp
        }

        var externalFiles: [(filename: String, data: Data, mimeType: String)] = []
        var seenFilePaths: Set<String> = []
        for attachmentsDir in candidateAttachmentDirs {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: attachmentsDir.path, isDirectory: &isDir), isDir.boolValue,
               let enumerator = fm.enumerator(
                at: attachmentsDir,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
               ) {
                var discoveredURLs: [URL] = []
                for case let url as URL in enumerator {
                    guard isContained(url, withinRootPath: allowedRootPath) else { continue }
                    if let vals = try? url.resourceValues(forKeys: [.isRegularFileKey]), vals.isRegularFile == true {
                        discoveredURLs.append(url)
                    }
                }
                discoveredURLs.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                for url in discoveredURLs {
                    let stdPath = url.standardizedFileURL.path
                    guard !seenFilePaths.contains(stdPath) else { continue }
                    seenFilePaths.insert(stdPath)
                    let fname = url.lastPathComponent
                    let lower = fname.lowercased()
                    if lower == ".ds_store" || lower == "smime.p7s" || lower == "signature.asc" {
                        continue
                    }
                    if let data = try? Data(contentsOf: url), !data.isEmpty {
                        externalFiles.append((fname, data, OLMArchiveImporter.guessMimeType(fromFilename: fname)))
                    }
                }
            }
        }

        func foldedKey(_ s: String) -> String {
            let folded = s.precomposedStringWithCanonicalMapping
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        }

        // Pair external files with stub/partial MIME attachments using 4-stage tolerant matching
        var usedExternalIndices: Set<Int> = []
        var mergedAttachments: [MIMEAttachment] = []
        var missingLocal: [String] = []
        var updatedHTML = document.htmlBody

        let partialStubs = document.attachments.filter { $0.isLikelyPartial || $0.data.isEmpty }
        var partialCountByExt: [String: Int] = [:]
        for p in partialStubs {
            let ext = (p.filename as NSString).pathExtension.lowercased()
            if !ext.isEmpty { partialCountByExt[ext, default: 0] += 1 }
        }

        func findExternalMatch(for stubName: String) -> Int? {
            let targetNFC = stubName.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
            let targetSanitized = FileHardening.sanitizeName(stubName, maxLength: 200).precomposedStringWithCanonicalMapping.lowercased()
            let targetFolded = foldedKey(stubName)
            let targetExt = (stubName as NSString).pathExtension.lowercased()

            // Stage 1: Exact NFC case-insensitive match
            for (idx, ext) in externalFiles.enumerated() where !usedExternalIndices.contains(idx) {
                if ext.filename.precomposedStringWithCanonicalMapping.lowercased() == targetNFC {
                    return idx
                }
            }
            // Stage 2: Sanitized name match
            for (idx, ext) in externalFiles.enumerated() where !usedExternalIndices.contains(idx) {
                let extSan = FileHardening.sanitizeName(ext.filename, maxLength: 200).precomposedStringWithCanonicalMapping.lowercased()
                if !targetSanitized.isEmpty && extSan == targetSanitized {
                    return idx
                }
            }
            // Stage 3: Diacritic & punctuation folded alphanumeric match
            if !targetFolded.isEmpty {
                for (idx, ext) in externalFiles.enumerated() where !usedExternalIndices.contains(idx) {
                    if foldedKey(ext.filename) == targetFolded {
                        return idx
                    }
                }
            }
            // Stage 4: Unique same-extension fallback (when Apple Mail truncated/rewrote a filename)
            if !targetExt.isEmpty && partialCountByExt[targetExt] == 1 {
                let sameExt = externalFiles.enumerated().filter { !usedExternalIndices.contains($0.offset) && ($0.element.filename as NSString).pathExtension.lowercased() == targetExt }
                if sameExt.count == 1 {
                    return sameExt[0].offset
                }
            }
            return nil
        }

        for att in document.attachments {
            if !att.isLikelyPartial && !att.data.isEmpty {
                mergedAttachments.append(att)
                continue
            }
            if let matchIdx = findExternalMatch(for: att.filename) {
                usedExternalIndices.insert(matchIdx)
                let ext = externalFiles[matchIdx]
                let mime = att.mimeType.isEmpty ? ext.mimeType : att.mimeType
                mergedAttachments.append(MIMEAttachment(
                    filename: att.filename.isEmpty ? ext.filename : att.filename,
                    mimeType: mime,
                    data: ext.data,
                    isInlineCID: att.isInlineCID,
                    isLikelyPartial: false
                ))
            } else {
                let isIgnoredInlineStub = skipInlineImages && (
                    att.isInlineCID
                    || (att.mimeType.hasPrefix("image/") && MIMEParser.isLikelyInlineSignatureImageName(att.filename))
                )
                if !isIgnoredInlineStub {
                    missingLocal.append(att.filename)
                }
            }
        }

        // Append any external files that were completely omitted from the stripped .partial.emlx MIME body
        for (idx, ext) in externalFiles.enumerated() where !usedExternalIndices.contains(idx) {
            let lowerName = ext.filename.lowercased()
            // If HTML references a cid: matching this filename stem, inline it into the offline HTML
            if ext.mimeType.hasPrefix("image/") {
                let stem = (lowerName as NSString).deletingPathExtension
                if !stem.isEmpty && updatedHTML.lowercased().contains("cid:\(stem)") {
                    if let regex = try? NSRegularExpression(
                        pattern: "cid:[^\"'\\s>]*\(NSRegularExpression.escapedPattern(for: stem))[^\"'\\s>]*",
                        options: [.caseInsensitive]
                    ) {
                        let dataURL = MIMEParser.makeInlineImageDataURL(data: ext.data, mimeType: ext.mimeType)
                        let range = NSRange(updatedHTML.startIndex..., in: updatedHTML)
                        updatedHTML = regex.stringByReplacingMatches(
                            in: updatedHTML,
                            range: range,
                            withTemplate: NSRegularExpression.escapedTemplate(for: dataURL)
                        )
                    }
                }
            }
            mergedAttachments.append(MIMEAttachment(
                filename: ext.filename,
                mimeType: ext.mimeType,
                data: ext.data,
                isInlineCID: false,
                isLikelyPartial: false
            ))
        }

        let newDoc = ParsedMailDocument(
            subject: document.subject,
            from: document.from,
            to: document.to,
            cc: document.cc,
            dateHeader: document.dateHeader,
            htmlBody: updatedHTML,
            attachments: mergedAttachments
        )
        return (newDoc, missingLocal)
    }

    // MARK: - Account Name Inference, Role Classification & IMAP UTF-7 Decoding

    static func inferAccountName(in accountDir: URL) -> String {
        let dirName = accountDir.lastPathComponent
        let lower = dirName.lowercased()
        if lower == "mailboxes" || lower == "local" || lower.hasPrefix("local-") {
            return "On My Mac"
        }

        // If the folder name itself is NOT a UUID, use it directly
        if UUID(uuidString: dirName) == nil && !dirName.isEmpty {
            return decodeIMAPModifiedUTF7(dirName)
        }

        // Try reading Info.plist if present inside the account folder
        let infoPlist = accountDir.appendingPathComponent("Info.plist")
        if let dict = NSDictionary(contentsOf: infoPlist) as? [String: Any] {
            for key in ["DisplayName", "AccountName", "Username", "EmailAddress"] {
                if let val = dict[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return val.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        // Sample the first .emlx from Sent or INBOX inside this UUID directory to infer the mailbox owner address
        let fm = FileManager.default
        if let mboxes = try? fm.contentsOfDirectory(at: accountDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            let prioritized = mboxes.filter { $0.pathExtension.lowercased() == "mbox" }.sorted { a, b in
                let ra = classifyMailboxRole(decodeIMAPModifiedUTF7(a.deletingPathExtension().lastPathComponent))
                let rb = classifyMailboxRole(decodeIMAPModifiedUTF7(b.deletingPathExtension().lastPathComponent))
                let pa = (ra == .sent) ? 0 : ((ra == .inbox) ? 1 : 2)
                let pb = (rb == .sent) ? 0 : ((rb == .inbox) ? 1 : 2)
                return pa < pb
            }
            for mbox in prioritized.prefix(3) {
                let role = classifyMailboxRole(decodeIMAPModifiedUTF7(mbox.deletingPathExtension().lastPathComponent))
                if let sampleURL = findFirstEMLX(in: mbox),
                   let data = try? Data(contentsOf: sampleURL, options: .mappedIfSafe) {
                    let rawHead = EMLFolderImporter.decodeRawMessageSource(Data(data.prefix(8192)), isEMLX: true)
                    let hdr = MIMEParser.parseHeaderMetadata(rawSource: rawHead)
                    let candidateHeader = (role == .sent) ? hdr.from : (hdr.to.isEmpty ? hdr.from : hdr.to)
                    let parsed = NamingEngine.parseSender(candidateHeader)
                    if parsed.email.contains("@") {
                        return parsed.email.lowercased()
                    }
                }
            }
        }

        return "Account-\(String(dirName.prefix(8)))"
    }

    private static func findFirstEMLX(in mboxURL: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: mboxURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var checked = 0
        for case let url as URL in enumerator {
            checked += 1
            if checked > 400 { break }
            let lower = url.lastPathComponent.lowercased()
            if lower.hasSuffix(".mbox") || lower == "attachments" {
                enumerator.skipDescendants()
                continue
            }
            if lower.hasSuffix(".emlx") {
                return url
            }
        }
        return nil
    }

    static func classifyMailboxRole(_ name: String) -> MailboxRole {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "inbox", "posteingang", "eingang":
            return .inbox
        case "sent", "sent messages", "sent items", "sent mail", "gesendet", "gesendete", "gesendete elemente", "gesendete objekte", "gesendete nachrichten", "postausgang":
            return .sent
        case "archive", "all mail", "archiv", "alle nachrichten":
            return .archive
        case "drafts", "entwürfe", "entwuerfe":
            return .drafts
        case "trash", "deleted", "deleted messages", "deleted items", "bin", "papierkorb", "gelöschte elemente", "gelöschte objekte", "gelöscht":
            return .trash
        case "junk", "junk e-mail", "junk email", "spam", "werbung", "unerwünschte werbung":
            return .junk
        default:
            return .other
        }
    }

    /// Decodes RFC 3501 IMAP Modified UTF-7 folder names (e.g. `Entw&APw-rfe` -> `Entwürfe`, `Gel&APY-scht` -> `Gelöscht`).
    static func decodeIMAPModifiedUTF7(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var result = ""
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i] == "&" {
                if i + 1 < chars.count && chars[i + 1] == "-" {
                    result.append("&")
                    i += 2
                    continue
                }
                if let endIdx = chars[(i + 1)...].firstIndex(of: "-") {
                    let encoded = String(chars[(i + 1)..<endIdx]).replacingOccurrences(of: ",", with: "/")
                    let padLen = (4 - (encoded.count % 4)) % 4
                    let padded = encoded + String(repeating: "=", count: padLen)
                    if let rawBytes = Data(base64Encoded: padded),
                       let decoded = String(data: rawBytes, encoding: .utf16BigEndian) {
                        result.append(decoded)
                        i = endIdx + 1
                        continue
                    }
                }
            }
            result.append(chars[i])
            i += 1
        }
        return result
    }

    private static func isContained(_ url: URL, withinRootPath rootPath: String) -> Bool {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        let stdRoot = URL(fileURLWithPath: rootPath).resolvingSymlinksInPath().standardizedFileURL.path
        return resolved == stdRoot || resolved.hasPrefix(stdRoot + "/")
    }
}
