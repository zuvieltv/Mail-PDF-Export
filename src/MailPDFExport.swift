import Cocoa
import ApplicationServices
import UniformTypeIdentifiers

// MARK: - Embedded English Quick-Start Guide & Help

private let englishReadmeText = """
Mail-PDF-Export (v3.3) — Quick Start Guide & Help

OVERVIEW
Mail-PDF-Export exports emails and attachments as searchable, organized PDFs from:
• Apple Mail (currently selected emails)
• Apple Mail Library (~/Library/Mail / .mbox — direct read-only disk import, no Apple Mail needed!)
• Folders with .eml / .emlx files (Microsoft Outlook Drag & Drop, Outlook-Graph-Export, Thunderbird, etc.)
• Microsoft Outlook for Mac Archives (.olm) — native Pure-Swift ZIP/ZIP64 reader

100% locally, with zero cloud services, zero third-party dependencies, and zero network connections.

QUICK START
1. Choose your "Mail source":
   • Apple Mail: Select one or more emails in Apple Mail.
   • Apple Mail Library (direct): Reads ~/Library/Mail (or any exported .mbox folder) directly in read-only mode — no Apple Mail or AppleScript required! Click "Choose Mailboxes…" to pick Inbox, Sent, and any subfolders (automatically merges .partial.emlx with Apple Mail's external Attachments/ folders).
     Note: Direct access to ~/Library/Mail requires one-time Full Disk Access in System Settings → Privacy & Security → Full Disk Access.
   • Folder with .eml / .emlx files: Drag emails out of Outlook (New or Legacy) or Thunderbird into a folder (or use Outlook-Graph-Export), then click "Choose .eml Folder…".
   • Outlook for Mac Archive (.olm): In Outlook for Mac choose File → Export to create a .olm archive, then select it via "Choose .olm Archive…".
2. Choose your destination folder via "Choose Folder…" (Cmd+O).
   • Folders & archive paths are remembered automatically.
3. Optional: Configure "File Naming…", "Preserve original folder structure", "Date subfolders", "PDF export mode", "PDF OCR", and "Skip inline signature images (cid:)".
4. Click "Start Export" (Cmd+R).

PDF EXPORT MODES & INTEGRATED OCR (EXPORT OPTIONS)
• PDF Export Mode (Main Window or "Workflow → PDF Export Mode"):
  - Apple Mail Native Print (default): Uses Apple Mail's native "Export as PDF…" print engine.
  - HTML-to-PDF (clickable links): Parses the email's raw MIME HTML (including headers, inline images, and clickable <a href> hyperlinks) and renders a paginated A4 vector PDF offline via WebKit with JavaScript disabled. Runs completely in the background without UI scripting or Device Control permission.
• Integrated PDF OCR (Main Window or "Workflow → PDF OCR"):
  - Off (default)
  - Mail PDFs & PDF Attachments
  - Mail PDFs only
  - PDF Attachments only
  Uses Apple's native on-device Vision framework (German & English) to embed an invisible, Spotlight-searchable OCR text layer into scanned PDFs and image-based emails — while preserving original vector sharpness and all clickable PDF links.

AUTOMATIC DATE SUBFOLDERS (YEAR / MONTH / KW)
Choose how exported emails are automatically organized into subfolders based on each email's received date (using ISO-8601 calendar weeks KW01–KW53):
• Off (flat destination folder)
• Year / Month / KW  →  2026/12/KW51/
• Year / Month       →  2026/12/
• Year / KW          →  2026/KW51/
• Month / KW         →  2026-12/KW51/
• Year only          →  2026/
• Month only         →  2026-12/
• KW only            →  2026-KW51/
Available directly in the main window, under "Workflow → Date Subfolders", and with checkboxes & live preview inside "File Naming…".

FILE NAMING (TRANSNOMINO-STYLE EDITOR — Cmd+N)
Open "Workflow → File Naming…" (or click "File Naming…") to configure:
• Base templates with clickable placeholders:
  {date}, {time}, {subject}, {sender}, {sender_email}, {index}, {type}, {attachment}, {mailbox}, {num}, {yyyy}, {MM}, {dd}
• Sequential renaming rules (toggleable & reorderable):
  - Find & Replace (with Case-Sensitivity & Regular Expressions)
  - Insert Prefix / Suffix (supports placeholders)
  - Change Case (lowercase, UPPERCASE, Title Case, Sentence case)
  - Numbering (start value, digit padding, separator, start/end)
  - Trim / Max Length
  - Diacritics & Umlauts (ASCII) (e.g. ä→ae, ö→oe, ü→ue, ß→ss)
  - Replace Spaces (e.g. space → _)
• Real-Time Preview: See exact resulting filenames live (including real selected emails loaded directly from Apple Mail).
• Built-in presets & persistent storage:
  ~/Library/Application Support/Mail-PDF-Export/naming_rules.json

DEFAULT FILE NAMING & FINDER SORTING
  • Email PDF:    YYYY-MM-DD_HH-MM-SS_Subject_00_Mail.pdf
  • Attachment 1: YYYY-MM-DD_HH-MM-SS_Subject_01_Invoice.pdf
  • Attachment 2: YYYY-MM-DD_HH-MM-SS_Subject_02_Receipt.jpg

Both the filename prefix AND the macOS file timestamps (Date Created & Date Modified) are set to the email's received date and time, so each email PDF and its attachments always appear directly underneath each other in Finder (whether sorted by Name or Date).

CONTROLS DURING EXPORT
• Pause / Resume (Cmd+P): Pauses cleanly after the current email finishes (without stealing focus from Apple Mail) and resumes seamlessly from the next email.
• Stop (Cmd+.): Stops the export early without closing the app.
• Quit (Cmd+Q): Stops any active export and quits the application.

REQUIRED MACOS PERMISSIONS (ONE-TIME SETUP)
1. Device Control / Accessibility:
   • macOS GoldenGate (macOS 27+):
     System Settings → Privacy & Security → Device Control and Data Access
     (German macOS: Datenschutz & Sicherheit → Gerätesteuerung und Datenzugriff)
   • Earlier macOS versions:
     System Settings → Privacy & Security → Accessibility
   Add Mail-PDF-Export.app using "+" and enable the toggle.
   (Tip after an app update: remove the old entry with "−" and re-add the new version with "+".)

2. Automation:
   System Settings → Privacy & Security → Automation
   Allow Mail-PDF-Export to control "Mail" and "System Events".

SECURITY & PRIVACY
• 100% offline: No network access, no telemetry, no third-party libraries, no background daemon.
• Zero shell execution: All filesystem operations and timestamp updates use native macOS APIs.
• Input hardening: Every final filename is sanitized against path traversal (".."), control characters, and Unicode Bidi spoofing (e.g., U+202E Right-to-Left Override), even after custom renaming rules. Attachments are saved passively and never executed.
• Minimal Info.plist: Only NSAppleEventsUsageDescription is declared.
• Protected settings: Stored per-user with 0700/0600 permissions under
  ~/Library/Application Support/Mail-PDF-Export/.
• Clipboard safety: Clipboard contents are backed up before export and restored afterward (including on error or cancel).
"""

// MARK: - Data Models

struct MailItemMeta {
    let index: Int          // 1-based index in Mail's selected messages
    let messageID: Int
    let mailboxName: String
    let accountName: String
    let subject: String
    let senderName: String
    let senderEmail: String
    let receivedDate: Date
    let attachmentCount: Int
}

struct ExportStats {
    var total: Int = 0
    var processed: Int = 0
    var okPdf: Int = 0
    var okAttach: Int = 0
    var ocrCount: Int = 0
    var skippedCount: Int = 0
    var missingLocalCount: Int = 0
    var errCount: Int = 0

    var formattedSummary: String {
        var parts = [
            "PDFs: \(okPdf)",
            "Attachments: \(okAttach)",
            "OCR: \(ocrCount)"
        ]
        if skippedCount > 0 {
            parts.append("Skipped: \(skippedCount)")
        }
        if missingLocalCount > 0 {
            parts.append("Not on disk: \(missingLocalCount)")
        }
        parts.append("Errors: \(errCount)")
        return parts.joined(separator: "   •   ")
    }
}

// MARK: - Clipboard Backup / Restore

struct PasteboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]

    static func capture() -> PasteboardSnapshot {
        let pb = NSPasteboard.general
        var captured: [[NSPasteboard.PasteboardType: Data]] = []
        if let pbItems = pb.pasteboardItems {
            for item in pbItems {
                var dict: [NSPasteboard.PasteboardType: Data] = [:]
                for type in item.types {
                    if let data = item.data(forType: type) {
                        dict[type] = data
                    }
                }
                if !dict.isEmpty {
                    captured.append(dict)
                }
            }
        }
        return PasteboardSnapshot(items: captured)
    }

    func restore() {
        let pb = NSPasteboard.general
        pb.clearContents()
        guard !items.isEmpty else { return }
        var restoredItems: [NSPasteboardItem] = []
        for dict in items {
            let pbItem = NSPasteboardItem()
            for (type, data) in dict {
                pbItem.setData(data, forType: type)
            }
            restoredItems.append(pbItem)
        }
        pb.writeObjects(restoredItems)
    }
}

// MARK: - Config Storage (0700 / 0600, zero shell)

enum ConfigStore {
    private static var configDirURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Mail-PDF-Export", isDirectory: true)
    }

    private static var configFileURL: URL {
        configDirURL.appendingPathComponent("target_folder.txt", isDirectory: false)
    }

    private static func sourceFileURL(for mode: MailSourceMode) -> URL? {
        switch mode {
        case .appleMail: return nil
        case .appleMailLibrary: return configDirURL.appendingPathComponent("mail_library_source_path.txt", isDirectory: false)
        case .emlFolder: return configDirURL.appendingPathComponent("eml_source_path.txt", isDirectory: false)
        case .olmArchive: return configDirURL.appendingPathComponent("olm_source_path.txt", isDirectory: false)
        }
    }

    private static func validateStoredPath(_ raw: String, expectDirectory: Bool) -> URL? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.hasPrefix("/"), !cleaned.contains("\0") else { return nil }
        let candidate = URL(fileURLWithPath: cleaned, isDirectory: expectDirectory).standardizedFileURL
        guard !candidate.pathComponents.contains("..") else { return nil }
        let stdPath = candidate.path
        let homePath = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let allowedRoot = (stdPath == homePath || stdPath.hasPrefix(homePath + "/") || stdPath.hasPrefix("/Volumes/"))
        guard allowedRoot else { return nil }
        guard let vals = try? candidate.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey]) else { return nil }
        if expectDirectory {
            return vals.isDirectory == true ? candidate : nil
        } else {
            return vals.isRegularFile == true ? candidate : nil
        }
    }

    static func loadTargetFolder() -> URL? {
        guard let raw = try? String(contentsOf: configFileURL, encoding: .utf8) else {
            return nil
        }
        return validateStoredPath(raw, expectDirectory: true)
    }

    static func saveTargetFolder(_ url: URL) {
        persistPath(url.path, to: configFileURL, trailingSlash: true)
    }

    static func loadSourcePath(for mode: MailSourceMode) -> URL? {
        guard let cfgURL = sourceFileURL(for: mode),
              let raw = try? String(contentsOf: cfgURL, encoding: .utf8) else {
            return nil
        }
        return validateStoredPath(raw, expectDirectory: mode != .olmArchive)
    }

    static func saveSourcePath(_ url: URL, for mode: MailSourceMode) {
        guard let cfgURL = sourceFileURL(for: mode) else { return }
        persistPath(url.path, to: cfgURL, trailingSlash: mode != .olmArchive)
    }

    private static func persistPath(_ rawPath: String, to fileURL: URL, trailingSlash: Bool) {
        let fm = FileManager.default
        let dir = configDirURL
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            var path = rawPath
            if trailingSlash && !path.hasSuffix("/") { path += "/" }
            try path.write(to: fileURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // Silently ignore non-fatal config persistence error
        }
    }
}

// MARK: - Filename Sanitization & Timestamps (Hardened)

enum FileHardening {
    private static let forbiddenScalars: Set<UInt32> = [
        0x0000, 0x0001, 0x0002, 0x0003, 0x0004, 0x0005, 0x0006, 0x0007,
        0x0008, 0x000B, 0x000C, 0x000E, 0x000F, 0x0010, 0x0011, 0x0012,
        0x0013, 0x0014, 0x0015, 0x0016, 0x0017, 0x0018, 0x0019, 0x001A,
        0x001B, 0x001C, 0x001D, 0x001E, 0x001F, 0x007F,
        0x061C, // Arabic Letter Mark
        0x200B, 0x200C, 0x200D, 0x200E, 0x200F, // Zero-width & LRM/RLM
        0x202A, 0x202B, 0x202C, 0x202D, 0x202E, // Bidi overrides (incl. RLO)
        0x2066, 0x2067, 0x2068, 0x2069,         // Bidi isolates
        0xFEFF                                  // BOM
    ]

    private static let whitespaceAndBreakScalars: Set<UInt32> = [
        0x0009, 0x000A, 0x000D, // Tab, LF, CR (handled at scalar level so CRLF never slips through as 1 grapheme)
        0x0085,                 // Next Line (NEL)
        0x00A0,                 // Non-Breaking Space (NBSP)
        0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200A,
        0x2028, 0x2029,         // Unicode Line & Paragraph Separators
        0x202F, 0x205F, 0x3000  // Narrow NBSP, Medium Math Space, Ideographic Space
    ]

    private static let replaceWithDash: Set<Character> = [
        "/", "\\", ":", "?", "*", "\"", "<", ">", "|"
    ]

    static func sanitizeName(_ input: String, maxLength: Int) -> String {
        var filteredScalars = String.UnicodeScalarView()
        var lastWasSpace = false
        for scalar in input.unicodeScalars {
            if forbiddenScalars.contains(scalar.value) {
                continue
            }
            if whitespaceAndBreakScalars.contains(scalar.value) || scalar.value == 0x0020 {
                if !lastWasSpace {
                    filteredScalars.append(UnicodeScalar(0x0020)!)
                    lastWasSpace = true
                }
                continue
            }
            lastWasSpace = false
            filteredScalars.append(scalar)
        }
        let result = String(filteredScalars).map { ch -> Character in
            replaceWithDash.contains(ch) ? "-" : ch
        }
        var str = String(result)
        while str.contains("..") {
            str = str.replacingOccurrences(of: "..", with: ".")
        }
        if str.count > maxLength {
            str = String(str.prefix(maxLength))
        }
        let trimChars = CharacterSet(charactersIn: "-. ")
        str = str.trimmingCharacters(in: trimChars)
        if str == "." || str == ".." {
            return ""
        }
        return str
    }

    static func splitExtension(_ filename: String) -> (stem: String, ext: String) {
        guard let dotIdx = filename.lastIndex(of: "."), dotIdx != filename.startIndex else {
            return (filename, "")
        }
        let ext = String(filename[dotIdx...])
        let stem = String(filename[..<dotIdx])
        if ext.count > 7 || ext.contains(" ") || stem.isEmpty {
            return (filename, "")
        }
        return (stem, ext)
    }

    static func uniqueFileURL(in dirURL: URL, stem: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = dirURL.appendingPathComponent("\(stem)\(ext)")
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = dirURL.appendingPathComponent("\(stem)_\(n)\(ext)")
            n += 1
        }
        return candidate
    }

    /// Computes a collision suffix ("", "_2", "_3", …) so a Mail PDF never overwrites an existing file
    static func collisionSuffix(in dirURL: URL, mailStem: String) -> String {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dirURL.appendingPathComponent("\(mailStem).pdf").path) {
            return ""
        }
        var n = 2
        while fm.fileExists(atPath: dirURL.appendingPathComponent("\(mailStem)_\(n).pdf").path) {
            n += 1
        }
        return "_\(n)"
    }

    static func applyTimestamp(_ date: Date, to urls: [URL]) {
        for var url in urls {
            var values = URLResourceValues()
            values.creationDate = date
            values.contentModificationDate = date
            try? url.setResourceValues(values)
        }
    }
}

// MARK: - AppleScript Bridge for Apple Mail (In-Process, Serialized)

enum MailBridgeError: LocalizedError {
    case scriptError(String)
    case noMailWindow
    case noSelection
    case messageNotFound

    var errorDescription: String? {
        switch self {
        case .scriptError(let msg): return msg
        case .noMailWindow: return "No Apple Mail window is open."
        case .noSelection: return "No emails are selected in Apple Mail."
        case .messageNotFound: return "The selected email could no longer be found in Apple Mail."
        }
    }
}

final class MailBridge {
    private static func asLiteral(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func runAppleScript(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else {
            throw MailBridgeError.scriptError("Failed to initialize AppleScript.")
        }
        var errInfo: NSDictionary?
        let result = script.executeAndReturnError(&errInfo)
        if let errInfo = errInfo {
            let msg = (errInfo[NSAppleScript.errorMessage] as? String) ?? "Unknown AppleScript error"
            let num = (errInfo[NSAppleScript.errorNumber] as? Int) ?? 0
            throw MailBridgeError.scriptError("\(msg) (\(num))")
        }
        return result
    }

    /// Reads count of selected messages without activating or stealing focus from Mail
    static func fetchSelectionCount() throws -> Int {
        let src = """
        tell application "System Events"
            if not (exists process "Mail") then return -1
        end tell
        tell application "Mail"
            if (count of message viewers) is 0 then return 0
            return count of (selected messages of message viewer 1)
        end tell
        """
        let res = try runAppleScript(src)
        return Int(res.int32Value)
    }

    /// Snapshots metadata of selected messages in Mail (O(1) list indexing, cached mailbox lookup, no upfront attachment MIME scan)
    static func fetchSelectedMessages(maxCount: Int? = nil) throws -> [MailItemMeta] {
        let limitVal = maxCount ?? 0
        let src = """
        script FastBuf
            property selList : {}
            property outList : {}
        end script
        with timeout of 600 seconds
            tell application "Mail"
                if (count of message viewers) is 0 then return "ERR_NO_WINDOW"
                set FastBuf's selList to selected messages of message viewer 1
                set totalCnt to count of FastBuf's selList
                if totalCnt is 0 then return {}
                if \(limitVal) > 0 and totalCnt > \(limitVal) then set totalCnt to \(limitVal)
                set lastMbox to missing value
                set lastMboxName to ""
                set lastAcctName to ""
                repeat with idx from 1 to totalCnt
                    set m to item idx of FastBuf's selList
                    set mid to 0
                    try
                        set mid to id of m
                    end try
                    set subj to ""
                    try
                        set s to subject of m
                        if s is not missing value then set subj to s as text
                    end try
                    set sndr to ""
                    try
                        set sr to sender of m
                        if sr is not missing value then set sndr to sr as text
                    end try
                    set mboxName to ""
                    set acctName to ""
                    try
                        set mb to mailbox of m
                        if mb is lastMbox then
                            set mboxName to lastMboxName
                            set acctName to lastAcctName
                        else
                            set mboxName to name of mb as text
                            set acctName to ""
                            try
                                set acctName to name of account of mb as text
                            end try
                            set lastMbox to mb
                            set lastMboxName to mboxName
                            set lastAcctName to acctName
                        end if
                    end try
                    set yr to 2026
                    set mo to 1
                    set dy to 1
                    set hh to 0
                    set mn to 0
                    set sc to 0
                    try
                        set d to date received of m
                        if d is missing value then set d to current date
                        set yr to year of d as integer
                        set mo to month of d as integer
                        set dy to day of d as integer
                        set hh to hours of d as integer
                        set mn to minutes of d as integer
                        set sc to seconds of d as integer
                    end try
                    set end of FastBuf's outList to {idx, mid, mboxName, acctName, subj, sndr, yr, mo, dy, hh, mn, sc, -1}
                end repeat
                return FastBuf's outList
            end tell
        end timeout
        """
        let desc = try runAppleScript(src)
        if desc.stringValue == "ERR_NO_WINDOW" {
            throw MailBridgeError.noMailWindow
        }
        let count = desc.numberOfItems
        if count == 0 {
            return []
        }

        let cal = Calendar(identifier: .gregorian)
        var items: [MailItemMeta] = []
        items.reserveCapacity(count)
        for i in 1...count {
            guard let row = desc.atIndex(i), row.numberOfItems >= 13 else { continue }
            let idx = Int(row.atIndex(1)?.int32Value ?? Int32(i))
            let mid = Int(row.atIndex(2)?.int32Value ?? 0)
            let mboxName = row.atIndex(3)?.stringValue ?? ""
            let acctName = row.atIndex(4)?.stringValue ?? ""
            let subj = row.atIndex(5)?.stringValue ?? ""
            let rawSender = row.atIndex(6)?.stringValue ?? ""
            let parsedSender = NamingEngine.parseSender(rawSender)
            var comps = DateComponents()
            comps.year = Int(row.atIndex(7)?.int32Value ?? 2026)
            comps.month = Int(row.atIndex(8)?.int32Value ?? 1)
            comps.day = Int(row.atIndex(9)?.int32Value ?? 1)
            comps.hour = Int(row.atIndex(10)?.int32Value ?? 0)
            comps.minute = Int(row.atIndex(11)?.int32Value ?? 0)
            comps.second = Int(row.atIndex(12)?.int32Value ?? 0)
            let dt = cal.date(from: comps) ?? Date()
            let attCnt = Int(row.atIndex(13)?.int32Value ?? -1)
            items.append(MailItemMeta(
                index: idx,
                messageID: mid,
                mailboxName: mboxName,
                accountName: acctName,
                subject: subj,
                senderName: parsedSender.name,
                senderEmail: parsedSender.email,
                receivedDate: dt,
                attachmentCount: attCnt
            ))
        }
        return items
    }

    static func messageResolverSnippet(for item: MailItemMeta) -> String {
        // Uses a top-level script buffer (SelBuf) for O(1) indexed access into Mail's selection,
        // falling back to mailbox/account lookup if the user changed selection during export.
        return """
        script SelBuf
            property selList : {}
        end script
        set targetMsg to missing value
        tell application "Mail"
            try
                set SelBuf's selList to selected messages of message viewer 1
                set selCount to count of SelBuf's selList
                if \(item.index) ≤ selCount then
                    set cand to item \(item.index) of SelBuf's selList
                    if (id of cand) is \(item.messageID) then set targetMsg to cand
                end if
                if targetMsg is missing value then
                    repeat with k from 1 to selCount
                        set cand to item k of SelBuf's selList
                        if (id of cand) is \(item.messageID) then
                            set targetMsg to cand
                            exit repeat
                        end if
                    end repeat
                end if
            end try
            if targetMsg is missing value and \(asLiteral(item.mailboxName)) is not "" then
                try
                    if \(asLiteral(item.accountName)) is not "" then
                        set targetMsg to (first message of mailbox \(asLiteral(item.mailboxName)) of account \(asLiteral(item.accountName)) whose id is \(item.messageID))
                    else
                        set targetMsg to (first message of mailbox \(asLiteral(item.mailboxName)) whose id is \(item.messageID))
                    end if
                end try
            end if
        end tell
        if targetMsg is missing value then error "The email could no longer be found in Apple Mail."
        """
    }

    /// Exports one email via Apple Mail's native "Export as PDF…" (fast O(1) GoldenGate-compatible UI handler)
    static func exportEmailPDF(item: MailItemMeta, targetDirPosix: String, pdfFileName: String, pdfFullPath: String) throws {
        let dirWithSlash = targetDirPosix.hasSuffix("/") ? targetDirPosix : (targetDirPosix + "/")
        let src = """
        \(messageResolverSnippet(for: item))

        -- Ensure no leftover Save sheet from a previous email is still open
        try
            tell application "System Events"
                tell process "Mail"
                    if exists sheet 1 of window 1 then
                        set frontmost to true
                        key code 53
                        delay 0.15
                        key code 53
                        delay 0.15
                    end if
                end tell
            end tell
        end try

        set openedNewWin to false
        set msgWinID to missing value

        tell application "Mail"
            activate
            set beforeIDs to id of every window
            open targetMsg
        end tell

        repeat 40 times
            tell application "Mail"
                set currentIDs to id of every window
                if (count of currentIDs) > 0 then
                    set frontID to id of front window
                    if beforeIDs does not contain frontID then
                        set openedNewWin to true
                        set msgWinID to frontID
                        exit repeat
                    end if
                end if
            end tell
            delay 0.1
        end repeat

        if msgWinID is missing value then
            tell application "Mail"
                if (count of windows) > 0 then set msgWinID to id of front window
            end tell
        end if

        delay 0.2

        try
            tell application "System Events"
                tell process "Mail"
                    set frontmost to true
                    set preWinCount to count of windows

                    -- Locate File / Ablage menu (language-independent, fallback menu 3)
                    set fileMenu to missing value
                    try
                        set fileMenu to menu 1 of menu bar item "File" of menu bar 1
                    end try
                    if fileMenu is missing value then
                        try
                            set fileMenu to menu 1 of menu bar item "Ablage" of menu bar 1
                        end try
                    end if
                    if fileMenu is missing value then
                        set fileMenu to menu 1 of menu bar item 3 of menu bar 1
                    end if

                    set pdfMenuItem to missing value
                    repeat 50 times
                        try
                            set pdfMenuItem to first menu item of fileMenu whose name contains "PDF"
                            if enabled of pdfMenuItem then exit repeat
                        end try
                        delay 0.1
                    end repeat
                    if pdfMenuItem is missing value or (not (enabled of pdfMenuItem)) then
                        error "Menu item 'Export as PDF' is not available."
                    end if
                    click pdfMenuItem

                    set saveContainer to missing value
                    set saveBtn to missing value
                    set opaqueTicks to 0

                    repeat 120 times
                        set candidate to missing value
                        try
                            if exists sheet 1 of window 1 then
                                set candidate to sheet 1 of window 1
                            end if
                        end try
                        if candidate is missing value then
                            try
                                if (count of windows) > preWinCount then
                                    set candidate to window 1
                                else if (subrole of window 1) is "AXDialog" then
                                    set candidate to window 1
                                end if
                            end try
                        end if

                        if candidate is not missing value then
                            set isProgress to false
                            try
                                if exists progress indicator 1 of candidate then
                                    set isProgress to true
                                else if (count of static texts of candidate) > 0 then
                                    set stVal to (value of static text 1 of candidate) as text
                                    if stVal contains "generiert" or stVal contains "Generating" then
                                        set isProgress to true
                                    end if
                                end if
                            end try

                            if isProgress then
                                set opaqueTicks to 0
                            else
                                set foundBtn to missing value
                                repeat with bTitle in {"Save", "Sichern", "Export", "Exportieren"}
                                    try
                                        if exists button (bTitle as text) of candidate then
                                            set foundBtn to button (bTitle as text) of candidate
                                            exit repeat
                                        end if
                                    end try
                                end repeat

                                if foundBtn is not missing value then
                                    set saveContainer to candidate
                                    set saveBtn to foundBtn
                                    exit repeat
                                else
                                    set opaqueTicks to opaqueTicks + 1
                                    if opaqueTicks ≥ 2 then
                                        set saveContainer to candidate
                                        exit repeat
                                    end if
                                end if
                            end if
                        end if
                        delay 0.1
                    end repeat

                    if saveContainer is missing value then
                        error "Save dialog for PDF export did not appear in time."
                    end if

                    delay 0.15

                    -- Ensure Mail is active & focused before sending keystrokes
                    tell application "Mail" to activate
                    set frontmost to true
                    delay 0.05

                    set the clipboard to \(asLiteral(pdfFileName))
                    delay 0.05
                    keystroke "a" using {command down}
                    delay 0.03
                    keystroke "v" using {command down}
                    delay 0.12

                    set the clipboard to \(asLiteral(dirWithSlash))
                    delay 0.05
                    keystroke "g" using {command down, shift down}
                    delay 0.3
                    keystroke "a" using {command down}
                    delay 0.03
                    keystroke "v" using {command down}
                    delay 0.15
                    key code 36
                    delay 0.3
                    try
                        if exists sheet 1 of saveContainer then
                            key code 36
                            delay 0.2
                        end if
                    end try

                    set clickedSave to false
                    if saveBtn is not missing value then
                        try
                            if exists saveBtn then
                                click saveBtn
                                set clickedSave to true
                            end if
                        end try
                    end if
                    if not clickedSave then
                        key code 36
                    end if
                end tell
            end tell

            repeat with waitStep from 1 to 100
                set stillOpen to false
                try
                    tell application "System Events"
                        tell process "Mail"
                            if (exists sheet 1 of window 1) or ((count of windows) > preWinCount) then
                                set stillOpen to true
                            else
                                try
                                    if (subrole of window 1) is "AXDialog" then set stillOpen to true
                                end try
                            end if
                        end tell
                    end tell
                end try
                if not stillOpen then exit repeat
                if waitStep is 6 or waitStep is 20 then
                    try
                        tell application "Mail" to activate
                        tell application "System Events"
                            tell process "Mail"
                                set frontmost to true
                                key code 36
                            end tell
                        end tell
                    end try
                end if
                delay 0.1
            end repeat

            set pdfReady to false
            set lastSize to -1
            repeat 100 times
                set curSize to 0
                try
                    tell application "System Events"
                        if exists file \(asLiteral(pdfFullPath)) then
                            set curSize to size of file \(asLiteral(pdfFullPath))
                        end if
                    end tell
                end try
                if curSize > 0 and curSize is lastSize then
                    set pdfReady to true
                    exit repeat
                end if
                set lastSize to curSize
                delay 0.1
            end repeat

            if not pdfReady then
                error "PDF file was not created at the expected destination path."
            end if

        on error errMsg number errNum
            -- Focus Mail before Escape cleanup so any open Save dialog is cleanly dismissed
            try
                tell application "Mail" to activate
                tell application "System Events"
                    tell process "Mail"
                        set frontmost to true
                        delay 0.05
                        key code 53
                        delay 0.15
                        key code 53
                        delay 0.15
                    end tell
                end tell
            end try
            if openedNewWin then
                try
                    tell application "Mail" to close (first window whose id is msgWinID)
                on error
                    try
                        tell application "Mail" to close front window
                    end try
                end try
            end if
            error errMsg number errNum
        end try

        if openedNewWin then
            try
                tell application "Mail" to close (first window whose id is msgWinID)
            on error
                try
                    tell application "Mail" to close front window
                end try
            end try
            delay 0.1
        end if
        return "OK"
        """
        _ = try runAppleScript(src)
    }

    /// Fetches raw RFC 5322 / MIME source of one email directly from Apple Mail (for HTML-to-PDF mode)
    static func fetchRawMessageSource(item: MailItemMeta, timeoutSeconds: Int = 65) throws -> String {
        let src = """
        with timeout of \(timeoutSeconds) seconds
            \(messageResolverSnippet(for: item))
            tell application "Mail"
                return source of targetMsg
            end tell
        end timeout
        """
        let desc = try runAppleScript(src)
        guard let raw = desc.stringValue, !raw.isEmpty else {
            throw MailBridgeError.scriptError("Raw email source could not be read from Apple Mail.")
        }
        return raw
    }

    /// Fetches raw MIME source with a single clean 65s timeout (avoids double-queuing a stalled Apple Mail scripting thread)
    static func fetchRawMessageSourceWithRetry(item: MailItemMeta) throws -> String {
        return try fetchRawMessageSource(item: item, timeoutSeconds: 65)
    }

    /// Lightweight fallback when raw MIME source times out (reads only plain text body + headers, no multi-MB attachment payloads)
    static func fetchLightweightMessageContent(item: MailItemMeta) throws -> (to: String, cc: String, body: String) {
        let src = """
        with timeout of 30 seconds
            \(messageResolverSnippet(for: item))
            tell application "Mail"
                set bodyTxt to ""
                try
                    set b to content of targetMsg
                    if b is not missing value then set bodyTxt to b as text
                end try
                set toList to {}
                try
                    repeat with r in (to recipients of targetMsg)
                        try
                            set end of toList to (address of r as text)
                        end try
                    end repeat
                end try
                set ccList to {}
                try
                    repeat with r in (cc recipients of targetMsg)
                        try
                            set end of ccList to (address of r as text)
                        end try
                    end repeat
                end try
                set AppleScript's text item delimiters to ", "
                set toStr to toList as text
                set ccStr to ccList as text
                set AppleScript's text item delimiters to ""
                return {toStr, ccStr, bodyTxt}
            end tell
        end timeout
        """
        let desc = try runAppleScript(src)
        let toStr = desc.atIndex(1)?.stringValue ?? ""
        let ccStr = desc.atIndex(2)?.stringValue ?? ""
        let bodyTxt = desc.atIndex(3)?.stringValue ?? ""
        return (toStr, ccStr, bodyTxt)
    }

    /// Reads attachment names for one email
    static func fetchAttachmentNames(item: MailItemMeta) throws -> [String] {
        let src = """
        with timeout of 45 seconds
            \(messageResolverSnippet(for: item))
            set namesList to {}
            tell application "Mail"
                repeat with att in (mail attachments of targetMsg)
                    set n to ""
                    try
                        set v to name of att
                        if v is not missing value then set n to v as text
                    end try
                    set end of namesList to n
                end repeat
            end tell
            return namesList
        end timeout
        """
        let desc = try runAppleScript(src)
        var names: [String] = []
        let cnt = desc.numberOfItems
        if cnt > 0 {
            for i in 1...cnt {
                names.append(desc.atIndex(i)?.stringValue ?? "")
            }
        }
        return names
    }

    /// Saves a single attachment (1-based index) to exact POSIX path
    static func saveAttachment(item: MailItemMeta, attachmentIndex: Int, destinationPosix: String) throws {
        let src = """
        with timeout of 60 seconds
            \(messageResolverSnippet(for: item))
            tell application "Mail"
                set att to item \(attachmentIndex) of (mail attachments of targetMsg)
                save att in (POSIX file \(asLiteral(destinationPosix)))
            end tell
            return "OK"
        end timeout
        """
        _ = try runAppleScript(src)
    }
}

// MARK: - Readme & Help Window Controller

final class ReadmeWindowController: NSWindowController {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Mail-PDF-Export — Readme & Help"
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        setupContent(in: win)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupContent(in window: NSWindow) {
        let contentView = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = contentView

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.string = englishReadmeText
        textView.autoresizingMask = [.width]
        scroll.documentView = textView

        let closeBtn = NSButton(title: "Close", target: self, action: #selector(closeReadme))
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.keyEquivalent = "\u{1b}"
        closeBtn.bezelStyle = .rounded

        contentView.addSubview(scroll)
        contentView.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            scroll.bottomAnchor.constraint(equalTo: closeBtn.topAnchor, constant: -12),

            closeBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            closeBtn.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
            closeBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 90)
        ])
    }

    @objc private func closeReadme() {
        window?.orderOut(nil)
        onClose()
    }
}

// MARK: - Apple Mail Library Mailbox Picker Sheet

private extension NSButton {
    private static var mpeRepObjKey: UInt8 = 0
    var mpeRepresentedObject: Any? {
        get { objc_getAssociatedObject(self, &Self.mpeRepObjKey) }
        set { objc_setAssociatedObject(self, &Self.mpeRepObjKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

final class MailLibraryPickerPanel: NSPanel, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let roots: [MailLibraryNode]
    private let outlineView = NSOutlineView()
    private let summaryLabel = NSTextField(labelWithString: "")
    private let onDone: () -> Void

    init(roots: [MailLibraryNode], titleSuffix: String, onDone: @escaping () -> Void) {
        self.roots = roots
        self.onDone = onDone
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.title = "Choose Apple Mail Mailboxes (\(titleSuffix))"
        self.minSize = NSSize(width: 480, height: 380)
        buildUI()
        outlineView.reloadData()
        for r in roots {
            outlineView.expandItem(r, expandChildren: true)
        }
        updateSummary()
    }

    private func buildUI() {
        let rootView = NSView()
        rootView.translatesAutoresizingMaskIntoConstraints = false
        contentView = rootView

        let hint = NSTextField(labelWithString: "Select accounts, mailboxes & subfolders to export (clicking a folder toggles all its subfolders):")
        hint.font = NSFont.systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor

        let inboxSentBtn = NSButton(title: "Inbox & Sent (+ Subfolders)", target: self, action: #selector(selectInboxAndSent))
        inboxSentBtn.bezelStyle = .rounded; inboxSentBtn.controlSize = .small
        let noTrashBtn = NSButton(title: "All (No Trash/Junk)", target: self, action: #selector(selectAllNoTrash))
        noTrashBtn.bezelStyle = .rounded; noTrashBtn.controlSize = .small
        let allBtn = NSButton(title: "All", target: self, action: #selector(selectAllMailboxes))
        allBtn.bezelStyle = .rounded; allBtn.controlSize = .small
        let noneBtn = NSButton(title: "None", target: self, action: #selector(selectNoMailboxes))
        noneBtn.bezelStyle = .rounded; noneBtn.controlSize = .small

        let presetRow = NSStackView(views: [inboxSentBtn, noTrashBtn, allBtn, noneBtn, NSView()])
        presetRow.orientation = .horizontal
        presetRow.spacing = 6

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("mbName"))
        nameCol.title = "Account / Mailbox"
        nameCol.width = 410
        nameCol.minWidth = 220
        outlineView.addTableColumn(nameCol)

        let cntCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("mbCount"))
        cntCol.title = "Emails"
        cntCol.width = 85
        cntCol.minWidth = 65
        cntCol.maxWidth = 110
        outlineView.addTableColumn(cntCol)

        outlineView.outlineTableColumn = nameCol
        outlineView.headerView = NSTableHeaderView()
        outlineView.rowHeight = 22
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.dataSource = self
        outlineView.delegate = self

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = outlineView

        summaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        summaryLabel.textColor = .secondaryLabelColor

        let doneBtn = NSButton(title: "Apply Selection", target: self, action: #selector(doneTapped))
        doneBtn.bezelStyle = .rounded
        doneBtn.keyEquivalent = "\r"

        let bottomRow = NSStackView(views: [summaryLabel, NSView(), doneBtn])
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY

        let vStack = NSStackView(views: [hint, presetRow, scroll, bottomRow])
        vStack.orientation = .vertical
        vStack.alignment = .leading
        vStack.spacing = 10
        vStack.translatesAutoresizingMaskIntoConstraints = false
        presetRow.widthAnchor.constraint(equalTo: vStack.widthAnchor).isActive = true
        scroll.widthAnchor.constraint(equalTo: vStack.widthAnchor).isActive = true
        bottomRow.widthAnchor.constraint(equalTo: vStack.widthAnchor).isActive = true

        rootView.addSubview(vStack)
        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 14),
            vStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 14),
            vStack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -14),
            vStack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -14)
        ])
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? MailLibraryNode { return node.children.count }
        return roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? MailLibraryNode { return node.children[index] }
        return roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        if let node = item as? MailLibraryNode { return !node.children.isEmpty }
        return false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? MailLibraryNode, let colID = tableColumn?.identifier.rawValue else { return nil }
        if colID == "mbName" {
            let cellID = NSUserInterfaceItemIdentifier("MLCheckCell")
            let cell: NSTableCellView
            let btn: NSButton
            if let reused = outlineView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView,
               let existing = reused.subviews.first as? NSButton {
                cell = reused
                btn = existing
            } else {
                cell = NSTableCellView()
                cell.identifier = cellID
                btn = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkboxToggled(_:)))
                btn.translatesAutoresizingMaskIntoConstraints = false
                btn.lineBreakMode = .byTruncatingTail
                cell.addSubview(btn)
                NSLayoutConstraint.activate([
                    btn.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    btn.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                    btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            btn.title = node.displayName
            btn.font = (node.role == .account) ? NSFont.systemFont(ofSize: 12, weight: .semibold) : NSFont.systemFont(ofSize: 12)
            btn.state = node.isSelected ? .on : .off
            btn.mpeRepresentedObject = node
            return cell
        } else {
            let cellID = NSUserInterfaceItemIdentifier("MLCountCell")
            let cell: NSTableCellView
            let lbl: NSTextField
            if let reused = outlineView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView,
               let tf = reused.textField {
                cell = reused
                lbl = tf
            } else {
                cell = NSTableCellView()
                cell.identifier = cellID
                lbl = NSTextField(labelWithString: "")
                lbl.alignment = .right
                lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                lbl.textColor = .secondaryLabelColor
                lbl.translatesAutoresizingMaskIntoConstraints = false
                cell.textField = lbl
                cell.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    lbl.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                    lbl.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            let count = (node.role == .account) ? node.recursiveMessageCount : node.messages.count
            lbl.stringValue = "\(count)"
            return cell
        }
    }

    @objc private func checkboxToggled(_ sender: NSButton) {
        guard let node = sender.mpeRepresentedObject as? MailLibraryNode else { return }
        node.setSelectedRecursively(sender.state == .on)
        MailLibraryImporter.syncAccountCheckboxStates(roots: roots)
        outlineView.reloadData()
        updateSummary()
    }

    @objc private func selectInboxAndSent() {
        MailLibraryImporter.applyInboxAndSentSelection(to: roots)
        outlineView.reloadData()
        updateSummary()
    }

    @objc private func selectAllNoTrash() {
        MailLibraryImporter.applyAllNonTrashSelection(to: roots)
        outlineView.reloadData()
        updateSummary()
    }

    @objc private func selectAllMailboxes() {
        for r in roots { r.setSelectedRecursively(true) }
        outlineView.reloadData()
        updateSummary()
    }

    @objc private func selectNoMailboxes() {
        for r in roots { r.setSelectedRecursively(false) }
        outlineView.reloadData()
        updateSummary()
    }

    private func updateSummary() {
        let selectedItems = roots.flatMap { $0.collectSelectedMessages() }
        let selectedBoxes = roots.flatMap { $0.flattenedAll() }.filter { $0.role != .account && $0.isSelected }.count
        summaryLabel.stringValue = "Selected: \(selectedItems.count) emails in \(selectedBoxes) mailbox(es)"
    }

    @objc private func doneTapped() {
        onDone()
        sheetParent?.endSheet(self, returnCode: .OK)
    }
}

// MARK: - Main Window & Export Controller

final class MainController: NSObject, NSWindowDelegate {
    private let window: NSPanel
    private var readmeController: ReadmeWindowController?
    private var namingController: NamingWindowController?

    // UI Elements
    private let permStatusLabel = NSTextField(labelWithString: "")
    private let permOpenButton = NSButton(title: "Open Settings", target: nil, action: nil)
    private let sourceModePopup = NSPopUpButton()
    private let sourcePathLabel = NSTextField(labelWithString: "")
    private let chooseMailboxesButton = NSButton(title: "Choose Mailboxes…", target: nil, action: nil)
    private let chooseSourceButton = NSButton(title: "Choose Source…", target: nil, action: nil)
    private var sourcePathRowRef: NSStackView?
    private let folderValueLabel = NSTextField(labelWithString: "")
    private let chooseFolderButton = NSButton(title: "Choose Folder…", target: nil, action: nil)
    private let openFinderButton = NSButton(title: "Open in Finder", target: nil, action: nil)

    private let namingSummaryLabel = NSTextField(labelWithString: "")
    private let namingButton = NSButton(title: "File Naming…", target: nil, action: nil)
    private let subfolderPopup = NSPopUpButton()
    private let preserveFolderStructureCheckbox = NSButton(checkboxWithTitle: "Preserve original folder structure (Inbox / Sent / subfolders)", target: nil, action: nil)
    private let skipAlreadyExportedCheckbox = NSButton(checkboxWithTitle: "Skip already-exported emails (resume interrupted exports)", target: nil, action: nil)
    private let pdfModePopup = NSPopUpButton()
    private let ocrModePopup = NSPopUpButton()
    private let skipInlineImagesCheckbox = NSButton(checkboxWithTitle: "Skip inline signature images (cid:) as separate attachments", target: nil, action: nil)
    weak var sourceModeMenuRef: NSMenu?
    weak var subfolderMenuRef: NSMenu?
    weak var preserveFolderStructureMenuRef: NSMenuItem?
    weak var skipAlreadyExportedMenuRef: NSMenuItem?
    weak var pdfModeMenuRef: NSMenu?
    weak var ocrModeMenuRef: NSMenu?
    weak var skipInlineMenuRef: NSMenuItem?

    private let selectedCountLabel = NSTextField(labelWithString: "Selected emails in Apple Mail: –")
    private let refreshCountButton = NSButton(title: "Refresh", target: nil, action: nil)

    private let progressLabel = NSTextField(labelWithString: "Processed: 0 of 0")
    private let progressBar = NSProgressIndicator()
    private let statsLabel = NSTextField(labelWithString: "PDFs: 0   •   Attachments: 0   •   OCR: 0   •   Errors: 0")
    private let statusLabel = NSTextField(labelWithString: "Ready.")

    private let logTextView = NSTextView()

    private let startButton = NSButton(title: "Start Export", target: nil, action: nil)
    private let pauseButton = NSButton(title: "Pause", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let readmeButton = NSButton(title: "Readme / Help", target: nil, action: nil)
    private let quitButton = NSButton(title: "Quit", target: nil, action: nil)

    // State
    private let workerQueue = DispatchQueue(label: "local.mail-pdf-export.worker", qos: .userInitiated)
    private let stateLock = NSLock()
    private var isExporting = false
    private var pauseRequested = false
    private var isActuallyPaused = false
    private var isCancelled = false

    private var targetFolderURL: URL?
    private var mailLibrarySourceURL: URL = MailLibraryImporter.defaultMailLibraryURL
    private var mailLibraryRoots: [MailLibraryNode] = []
    private var mailLibraryEffectiveRootPath: String = ""
    private var mailLibraryVersionLabel: String = ""
    private var mailLibraryNeedsFullDiskAccess: Bool = false
    private var emlSourceURL: URL?
    private var olmSourceURL: URL?
    private var namingConfig: NamingConfig
    private var pollTimer: Timer?
    private let logDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
    private let logFormatterLock = NSLock()
    private var logLineCount = 0

    private var activeLocalSourceURL: URL? {
        switch namingConfig.exportOptions.sourceMode {
        case .appleMail: return nil
        case .appleMailLibrary: return mailLibrarySourceURL
        case .emlFolder: return emlSourceURL
        case .olmArchive: return olmSourceURL
        }
    }

    override init() {
        // NSPanel with .nonactivatingPanel: clicking Pause/Stop during export
        // never steals keyboard focus from Apple Mail's active Save dialog.
        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 690, height: 735),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        namingConfig = NamingConfigStore.load()
        super.init()
        window.title = "Mail-PDF-Export"
        window.minSize = NSSize(width: 620, height: 650)
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.center()
        window.delegate = self

        targetFolderURL = ConfigStore.loadTargetFolder()
        mailLibrarySourceURL = ConfigStore.loadSourcePath(for: .appleMailLibrary) ?? MailLibraryImporter.defaultMailLibraryURL
        emlSourceURL = ConfigStore.loadSourcePath(for: .emlFolder)
        olmSourceURL = ConfigStore.loadSourcePath(for: .olmArchive)
        buildUI()
        updateSourceUI()
        updateFolderUI()
        updateNamingUI()
        updatePermissionUI()
        updateButtonStates()
        refreshSelectionCount()

        // Gentle 3-second polling while idle for Apple Mail selection count & permission state
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.updatePermissionUI()
            if !self.readIsExporting() && self.namingConfig.exportOptions.sourceMode == .appleMail {
                self.refreshSelectionCount()
            }
        }
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Build UI

    private func buildUI() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root

        // Header
        let titleLabel = NSTextField(labelWithString: "Mail-PDF-Export")
        titleLabel.font = NSFont.systemFont(ofSize: 18, weight: .bold)

        let subtitleLabel = NSTextField(labelWithString: "Version 3.3  •  Apple Mail, Mail Library (~/Library/Mail), Outlook (.olm) & .eml PDF Export (100% local)")
        subtitleLabel.font = NSFont.systemFont(ofSize: 11.5)
        subtitleLabel.textColor = .secondaryLabelColor

        readmeButton.target = self
        readmeButton.action = #selector(openReadme)
        readmeButton.bezelStyle = .rounded

        let titleStack = NSStackView(views: [titleLabel, subtitleLabel])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2

        let headerRow = NSStackView(views: [titleStack, NSView(), readmeButton])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        // Permission banner row
        permStatusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        permOpenButton.target = self
        permOpenButton.action = #selector(openAccessibilitySettings)
        permOpenButton.bezelStyle = .rounded
        permOpenButton.controlSize = .small

        let permRow = NSStackView(views: [permStatusLabel, NSView(), permOpenButton])
        permRow.orientation = .horizontal
        permRow.alignment = .centerY

        let permBox = makeCard(title: nil, content: permRow)

        // Mail Source + Destination Folder + File Naming Card
        let sourceTitle = NSTextField(labelWithString: "Mail source:")
        sourceTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        sourceTitle.widthAnchor.constraint(equalToConstant: 108).isActive = true

        for mode in MailSourceMode.allCases {
            sourceModePopup.addItem(withTitle: mode.displayName)
        }
        sourceModePopup.target = self
        sourceModePopup.action = #selector(sourceModePopupChanged)

        let sourceModeRow = NSStackView(views: [sourceTitle, sourceModePopup])
        sourceModeRow.orientation = .horizontal
        sourceModeRow.alignment = .centerY
        sourceModeRow.spacing = 8

        sourcePathLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        sourcePathLabel.lineBreakMode = .byTruncatingMiddle
        sourcePathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        chooseMailboxesButton.target = self
        chooseMailboxesButton.action = #selector(openMailboxPicker)
        chooseMailboxesButton.bezelStyle = .rounded

        chooseSourceButton.target = self
        chooseSourceButton.action = #selector(chooseSource)
        chooseSourceButton.bezelStyle = .rounded

        let sourcePathRow = NSStackView(views: [sourcePathLabel, chooseMailboxesButton, chooseSourceButton])
        sourcePathRow.orientation = .horizontal
        sourcePathRow.alignment = .centerY
        sourcePathRow.spacing = 8
        sourcePathRowRef = sourcePathRow

        let divider0 = NSBox()
        divider0.boxType = .separator

        let folderTitle = NSTextField(labelWithString: "Destination folder for PDFs & attachments:")
        folderTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)

        folderValueLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        folderValueLabel.lineBreakMode = .byTruncatingMiddle
        folderValueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        chooseFolderButton.target = self
        chooseFolderButton.action = #selector(chooseFolder)
        chooseFolderButton.bezelStyle = .rounded

        openFinderButton.target = self
        openFinderButton.action = #selector(openFolderInFinder)
        openFinderButton.bezelStyle = .rounded

        let folderButtons = NSStackView(views: [chooseFolderButton, openFinderButton])
        folderButtons.orientation = .horizontal
        folderButtons.spacing = 8

        let folderRow = NSStackView(views: [folderValueLabel, folderButtons])
        folderRow.orientation = .horizontal
        folderRow.alignment = .centerY
        folderRow.spacing = 10

        let divider = NSBox()
        divider.boxType = .separator

        let namingTitle = NSTextField(labelWithString: "File naming:")
        namingTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)

        namingSummaryLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        namingSummaryLabel.textColor = .secondaryLabelColor
        namingSummaryLabel.lineBreakMode = .byTruncatingMiddle
        namingSummaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        namingButton.target = self
        namingButton.action = #selector(openNamingEditor)
        namingButton.bezelStyle = .rounded

        let namingRow = NSStackView(views: [namingSummaryLabel, namingButton])
        namingRow.orientation = .horizontal
        namingRow.alignment = .centerY
        namingRow.spacing = 10

        let divider2 = NSBox()
        divider2.boxType = .separator

        let subfolderTitle = NSTextField(labelWithString: "Date subfolders:")
        subfolderTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        subfolderTitle.widthAnchor.constraint(equalToConstant: 108).isActive = true

        for preset in SubfolderConfig.quickPresets {
            subfolderPopup.addItem(withTitle: preset.title)
        }
        subfolderPopup.target = self
        subfolderPopup.action = #selector(subfolderPopupChanged)

        let subfolderRow = NSStackView(views: [subfolderTitle, subfolderPopup])
        subfolderRow.orientation = .horizontal
        subfolderRow.alignment = .centerY
        subfolderRow.spacing = 8

        let divider3 = NSBox()
        divider3.boxType = .separator

        let pdfModeTitle = NSTextField(labelWithString: "PDF export mode:")
        pdfModeTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        pdfModeTitle.widthAnchor.constraint(equalToConstant: 108).isActive = true

        for mode in PDFExportMode.allCases {
            pdfModePopup.addItem(withTitle: mode.displayName)
        }
        pdfModePopup.target = self
        pdfModePopup.action = #selector(pdfModePopupChanged)

        let pdfModeRow = NSStackView(views: [pdfModeTitle, pdfModePopup])
        pdfModeRow.orientation = .horizontal
        pdfModeRow.alignment = .centerY
        pdfModeRow.spacing = 8

        let ocrModeTitle = NSTextField(labelWithString: "PDF OCR:")
        ocrModeTitle.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        ocrModeTitle.widthAnchor.constraint(equalToConstant: 108).isActive = true

        for mode in PDFOCRMode.allCases {
            ocrModePopup.addItem(withTitle: mode.displayName)
        }
        ocrModePopup.target = self
        ocrModePopup.action = #selector(ocrModePopupChanged)

        let ocrModeRow = NSStackView(views: [ocrModeTitle, ocrModePopup])
        ocrModeRow.orientation = .horizontal
        ocrModeRow.alignment = .centerY
        ocrModeRow.spacing = 8

        preserveFolderStructureCheckbox.target = self
        preserveFolderStructureCheckbox.action = #selector(preserveFolderStructureToggled)
        preserveFolderStructureCheckbox.font = NSFont.systemFont(ofSize: 12)

        skipAlreadyExportedCheckbox.target = self
        skipAlreadyExportedCheckbox.action = #selector(skipAlreadyExportedToggled)
        skipAlreadyExportedCheckbox.font = NSFont.systemFont(ofSize: 12)

        skipInlineImagesCheckbox.target = self
        skipInlineImagesCheckbox.action = #selector(skipInlineImagesToggled)
        skipInlineImagesCheckbox.font = NSFont.systemFont(ofSize: 12)

        let configStack = NSStackView(views: [sourceModeRow, sourcePathRow, divider0, folderTitle, folderRow, divider, namingTitle, namingRow, divider2, subfolderRow, preserveFolderStructureCheckbox, skipAlreadyExportedCheckbox, divider3, pdfModeRow, ocrModeRow, skipInlineImagesCheckbox])
        configStack.orientation = .vertical
        configStack.alignment = .leading
        configStack.spacing = 6
        sourceModeRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        sourcePathRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        divider0.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        folderRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        divider.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        namingRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        divider2.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        subfolderRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        divider3.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        pdfModeRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true
        ocrModeRow.widthAnchor.constraint(equalTo: configStack.widthAnchor).isActive = true

        let configBox = makeCard(title: nil, content: configStack)

        // Real-Time Progress Card
        selectedCountLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        refreshCountButton.target = self
        refreshCountButton.action = #selector(manualRefreshCount)
        refreshCountButton.bezelStyle = .rounded
        refreshCountButton.controlSize = .small

        let mailCountRow = NSStackView(views: [selectedCountLabel, NSView(), refreshCountButton])
        mailCountRow.orientation = .horizontal
        mailCountRow.alignment = .centerY

        progressLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)

        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0
        progressBar.style = .bar
        progressBar.controlSize = .regular

        statsLabel.font = NSFont.systemFont(ofSize: 12)
        statsLabel.textColor = .secondaryLabelColor

        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.lineBreakMode = .byTruncatingTail

        let progressStack = NSStackView(views: [mailCountRow, progressLabel, progressBar, statsLabel, statusLabel])
        progressStack.orientation = .vertical
        progressStack.alignment = .leading
        progressStack.spacing = 6
        mailCountRow.widthAnchor.constraint(equalTo: progressStack.widthAnchor).isActive = true
        progressBar.widthAnchor.constraint(equalTo: progressStack.widthAnchor).isActive = true
        statusLabel.widthAnchor.constraint(equalTo: progressStack.widthAnchor).isActive = true

        let progressBox = makeCard(title: "Real-Time Progress", content: progressStack)

        // Log area
        let logScroll = NSScrollView()
        logScroll.translatesAutoresizingMaskIntoConstraints = false
        logScroll.hasVerticalScroller = true
        logScroll.borderType = .bezelBorder

        logTextView.isEditable = false
        logTextView.isSelectable = true
        logTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logTextView.textContainerInset = NSSize(width: 6, height: 6)
        logTextView.autoresizingMask = [.width]
        logScroll.documentView = logTextView

        // Control Bar (Start, Pause/Resume, Stop, Quit)
        startButton.target = self
        startButton.action = #selector(startExport)
        startButton.bezelStyle = .rounded
        startButton.keyEquivalent = "\r"

        pauseButton.target = self
        pauseButton.action = #selector(togglePause)
        pauseButton.bezelStyle = .rounded

        stopButton.target = self
        stopButton.action = #selector(stopExport)
        stopButton.bezelStyle = .rounded

        quitButton.target = self
        quitButton.action = #selector(quitApp)
        quitButton.bezelStyle = .rounded

        let leftControls = NSStackView(views: [startButton, pauseButton, stopButton])
        leftControls.orientation = .horizontal
        leftControls.spacing = 8

        let controlBar = NSStackView(views: [leftControls, NSView(), quitButton])
        controlBar.orientation = .horizontal
        controlBar.alignment = .centerY
        controlBar.translatesAutoresizingMaskIntoConstraints = false

        // Main vertical stack
        let mainStack = NSStackView(views: [headerRow, permBox, configBox, progressBox, logScroll, controlBar])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),

            headerRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            permBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            configBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            progressBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            logScroll.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            logScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 90),
            controlBar.widthAnchor.constraint(equalTo: mainStack.widthAnchor)
        ])
    }

    private func makeCard(title: String?, content: NSView) -> NSBox {
        let box = NSBox()
        box.boxType = .primary
        box.contentViewMargins = NSSize(width: 10, height: 8)
        if let title = title {
            box.title = title
            box.titlePosition = .atTop
        } else {
            box.titlePosition = .noTitle
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(content)
        if let cv = box.contentView {
            NSLayoutConstraint.activate([
                content.topAnchor.constraint(equalTo: cv.topAnchor),
                content.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                content.bottomAnchor.constraint(equalTo: cv.bottomAnchor)
            ])
        }
        return box
    }

    // MARK: - Thread-safe State Helpers

    private func readIsExporting() -> Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return isExporting
    }

    private func readPausedAndCancelled() -> (paused: Bool, cancelled: Bool) {
        stateLock.lock(); defer { stateLock.unlock() }
        return (pauseRequested, isCancelled)
    }

    // MARK: - UI Updaters

    private func updatePermissionUI() {
        let mode = namingConfig.exportOptions.sourceMode
        if mode == .appleMailLibrary {
            if mailLibraryNeedsFullDiskAccess {
                permStatusLabel.stringValue = "● Full Disk Access required to read ~/Library/Mail directly (or choose an exported .mbox folder)"
                permStatusLabel.textColor = .systemOrange
                permOpenButton.title = "Open Full Disk Access"
                permOpenButton.isHidden = false
            } else {
                permStatusLabel.stringValue = "● Direct Apple Mail Library read-only mode (no Apple Mail or AppleScript required)"
                permStatusLabel.textColor = .systemGreen
                permOpenButton.isHidden = true
            }
            return
        }
        if mode.isLocalFileSource {
            permStatusLabel.stringValue = "● Local file import mode (no Apple Mail or Device Control permission required)"
            permStatusLabel.textColor = .systemGreen
            permOpenButton.isHidden = true
            return
        }
        if namingConfig.exportOptions.pdfMode == .htmlToPdf {
            permStatusLabel.stringValue = "● HTML-to-PDF mode active (no Device Control permission required)"
            permStatusLabel.textColor = .systemGreen
            permOpenButton.isHidden = true
            return
        }
        permOpenButton.title = "Open Settings"
        let trusted = AXIsProcessTrusted()
        if trusted {
            permStatusLabel.stringValue = "● Device Control / Accessibility: Active"
            permStatusLabel.textColor = .systemGreen
            permOpenButton.isHidden = true
        } else {
            permStatusLabel.stringValue = "● Permission Required: Enable Device Control and Data Access"
            permStatusLabel.textColor = .systemOrange
            permOpenButton.isHidden = false
        }
    }

    private func updateSourceUI() {
        let mode = namingConfig.exportOptions.sourceMode
        if let srcIdx = MailSourceMode.allCases.firstIndex(of: mode) {
            sourceModePopup.selectItem(at: srcIdx)
            if let menu = sourceModeMenuRef {
                for (idx, item) in menu.items.enumerated() {
                    item.state = (idx == srcIdx) ? .on : .off
                }
            }
        }
        let isLocal = mode.isLocalFileSource
        sourcePathRowRef?.isHidden = !isLocal
        chooseMailboxesButton.isHidden = (mode != .appleMailLibrary)
        if mode == .appleMailLibrary {
            chooseSourceButton.title = "Choose Folder/.mbox…"
            sourcePathLabel.stringValue = mailLibrarySourceURL.path
            sourcePathLabel.textColor = .labelColor
        } else if mode == .emlFolder {
            chooseSourceButton.title = "Choose .eml Folder…"
            if let url = emlSourceURL {
                sourcePathLabel.stringValue = url.path
                sourcePathLabel.textColor = .labelColor
            } else {
                sourcePathLabel.stringValue = "No .eml / .emlx folder selected yet"
                sourcePathLabel.textColor = .secondaryLabelColor
            }
        } else if mode == .olmArchive {
            chooseSourceButton.title = "Choose .olm Archive…"
            if let url = olmSourceURL {
                sourcePathLabel.stringValue = url.path
                sourcePathLabel.textColor = .labelColor
            } else {
                sourcePathLabel.stringValue = "No Outlook .olm archive selected yet"
                sourcePathLabel.textColor = .secondaryLabelColor
            }
        }
    }

    private func updateFolderUI() {
        if let url = targetFolderURL {
            folderValueLabel.stringValue = url.path
            folderValueLabel.textColor = .labelColor
            openFinderButton.isEnabled = true
        } else {
            folderValueLabel.stringValue = "No destination folder selected yet"
            folderValueLabel.textColor = .secondaryLabelColor
            openFinderButton.isEnabled = false
        }
    }

    private func updateNamingUI() {
        namingSummaryLabel.stringValue = namingConfig.shortDescription
        let presetIdx = namingConfig.subfolders.matchingQuickPresetIndex()
        subfolderPopup.selectItem(at: presetIdx)
        if let menu = subfolderMenuRef {
            for (idx, item) in menu.items.enumerated() {
                item.state = (idx == presetIdx) ? .on : .off
            }
        }
        let isLocal = namingConfig.exportOptions.sourceMode.isLocalFileSource
        let effectivePDFMode: PDFExportMode = isLocal ? .htmlToPdf : namingConfig.exportOptions.pdfMode
        if let pdfIdx = PDFExportMode.allCases.firstIndex(of: effectivePDFMode) {
            pdfModePopup.selectItem(at: pdfIdx)
            if let menu = pdfModeMenuRef {
                for (idx, item) in menu.items.enumerated() {
                    item.state = (idx == pdfIdx) ? .on : .off
                }
            }
        }
        if let ocrIdx = PDFOCRMode.allCases.firstIndex(of: namingConfig.exportOptions.ocrMode) {
            ocrModePopup.selectItem(at: ocrIdx)
            if let menu = ocrModeMenuRef {
                for (idx, item) in menu.items.enumerated() {
                    item.state = (idx == ocrIdx) ? .on : .off
                }
            }
        }
        preserveFolderStructureCheckbox.state = namingConfig.exportOptions.preserveSourceFolderStructure ? .on : .off
        skipAlreadyExportedCheckbox.state = namingConfig.exportOptions.skipAlreadyExported ? .on : .off
        skipInlineImagesCheckbox.state = namingConfig.exportOptions.skipInlineImages ? .on : .off
        let running = readIsExporting()
        pdfModePopup.isEnabled = !running && !isLocal
        preserveFolderStructureCheckbox.isEnabled = !running && isLocal
        preserveFolderStructureMenuRef?.state = namingConfig.exportOptions.preserveSourceFolderStructure ? .on : .off
        skipAlreadyExportedCheckbox.isEnabled = !running && isLocal
        skipAlreadyExportedMenuRef?.state = namingConfig.exportOptions.skipAlreadyExported ? .on : .off
        skipInlineImagesCheckbox.isEnabled = !running && (isLocal || namingConfig.exportOptions.pdfMode == .htmlToPdf)
        skipInlineMenuRef?.state = namingConfig.exportOptions.skipInlineImages ? .on : .off
        updateSourceUI()
        updatePermissionUI()
    }

    private func updateButtonStates() {
        stateLock.lock()
        let running = isExporting
        let wantPause = pauseRequested
        let pausedNow = isActuallyPaused
        stateLock.unlock()

        let isLocal = namingConfig.exportOptions.sourceMode.isLocalFileSource
        startButton.isEnabled = !running
        sourceModePopup.isEnabled = !running
        chooseMailboxesButton.isEnabled = !running && !mailLibraryRoots.isEmpty
        chooseSourceButton.isEnabled = !running
        chooseFolderButton.isEnabled = !running
        namingButton.isEnabled = !running
        subfolderPopup.isEnabled = !running
        preserveFolderStructureCheckbox.isEnabled = !running && isLocal
        skipAlreadyExportedCheckbox.isEnabled = !running && isLocal
        pdfModePopup.isEnabled = !running && !isLocal
        ocrModePopup.isEnabled = !running
        skipInlineImagesCheckbox.isEnabled = !running && (isLocal || namingConfig.exportOptions.pdfMode == .htmlToPdf)
        refreshCountButton.isEnabled = !running
        if !running {
            pauseButton.isEnabled = false
            pauseButton.title = "Pause"
        } else if pausedNow {
            pauseButton.isEnabled = true
            pauseButton.title = "Resume"
        } else if wantPause {
            pauseButton.isEnabled = false
            pauseButton.title = "Pausing…"
        } else {
            pauseButton.isEnabled = true
            pauseButton.title = "Pause"
        }
        stopButton.isEnabled = running
    }

    private func appendLog(_ message: String) {
        logFormatterLock.lock()
        let ts = logDateFormatter.string(from: Date())
        logFormatterLock.unlock()
        let line = "[\(ts)] \(message)\n"
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let storage = self.logTextView.textStorage else { return }
            storage.append(NSAttributedString(
                string: line,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: NSColor.labelColor
                ]
            ))
            self.logLineCount += 1
            // Cap in-memory UI log to ~2,000 lines so 140,000+ email exports stay fast & low-RAM
            if self.logLineCount > 2400 {
                let fullStr = storage.string as NSString
                var cutOffset = 0
                var removed = 0
                let targetRemove = 600
                while removed < targetRemove && cutOffset < fullStr.length {
                    let nl = fullStr.range(of: "\n", options: [], range: NSRange(location: cutOffset, length: fullStr.length - cutOffset))
                    if nl.location == NSNotFound { break }
                    cutOffset = nl.location + 1
                    removed += 1
                }
                if cutOffset > 0 && cutOffset < fullStr.length {
                    storage.deleteCharacters(in: NSRange(location: 0, length: cutOffset))
                    self.logLineCount = max(0, self.logLineCount - removed)
                }
            }
            self.logTextView.scrollToEndOfDocument(nil)
        }
    }

    private func refreshSelectionCount() {
        let mode = namingConfig.exportOptions.sourceMode
        let localURL = activeLocalSourceURL
        workerQueue.async { [weak self] in
            guard let self = self, !self.readIsExporting() else { return }
            switch mode {
            case .appleMail:
                do {
                    let count = try MailBridge.fetchSelectionCount()
                    DispatchQueue.main.async {
                        if count < 0 {
                            self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: Apple Mail not open"
                        } else {
                            self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: \(count)"
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: (Access pending)"
                    }
                }

            case .appleMailLibrary:
                let targetRoot = localURL ?? MailLibraryImporter.defaultMailLibraryURL
                let prevSelectedIDs = Set(self.mailLibraryRoots.flatMap { $0.flattenedAll() }.filter { $0.isSelected }.map { $0.id })
                let prevRootPath = self.mailLibraryEffectiveRootPath
                switch MailLibraryImporter.checkAccess(at: targetRoot) {
                case .fullDiskAccessRequired:
                    DispatchQueue.main.async {
                        self.mailLibraryNeedsFullDiskAccess = true
                        self.mailLibraryRoots = []
                        self.mailLibraryEffectiveRootPath = ""
                        self.updatePermissionUI()
                        self.updateButtonStates()
                        self.selectedCountLabel.stringValue = "Apple Mail Library: Full Disk Access required (click \"Open Full Disk Access\")"
                    }
                case .notFound:
                    DispatchQueue.main.async {
                        self.mailLibraryNeedsFullDiskAccess = false
                        self.mailLibraryRoots = []
                        self.mailLibraryEffectiveRootPath = ""
                        self.updatePermissionUI()
                        self.updateButtonStates()
                        self.selectedCountLabel.stringValue = "Apple Mail Library: Folder not found — choose ~/Library/Mail or .mbox"
                    }
                case .readable(let effectiveRoot, let verLabel):
                    do {
                        let roots = try MailLibraryImporter.discoverTree(at: effectiveRoot)
                        if effectiveRoot.path == prevRootPath && !prevSelectedIDs.isEmpty {
                            for node in roots.flatMap({ $0.flattenedAll() }) where node.role != .account {
                                node.isSelected = prevSelectedIDs.contains(node.id)
                            }
                            MailLibraryImporter.syncAccountCheckboxStates(roots: roots)
                        }
                        let selMsgs = roots.flatMap { $0.collectSelectedMessages() }.count
                        let selBoxes = roots.flatMap { $0.flattenedAll() }.filter { $0.role != .account && $0.isSelected }.count
                        DispatchQueue.main.async {
                            self.mailLibraryNeedsFullDiskAccess = false
                            self.mailLibraryRoots = roots
                            self.mailLibraryEffectiveRootPath = effectiveRoot.path
                            self.mailLibraryVersionLabel = verLabel
                            self.updatePermissionUI()
                            self.updateButtonStates()
                            self.selectedCountLabel.stringValue = "Apple Mail Library (\(verLabel)): \(selMsgs) emails in \(selBoxes) selected mailbox(es)"
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.mailLibraryNeedsFullDiskAccess = false
                            self.mailLibraryRoots = []
                            self.updatePermissionUI()
                            self.updateButtonStates()
                            self.selectedCountLabel.stringValue = "Apple Mail Library: Error scanning folder"
                        }
                    }
                }

            case .emlFolder:
                guard let folderURL = localURL else {
                    DispatchQueue.main.async {
                        self.selectedCountLabel.stringValue = "Emails in .eml folder: (No folder selected)"
                    }
                    return
                }
                let files = EMLFolderImporter.discoverMessageFiles(in: folderURL)
                DispatchQueue.main.async {
                    self.selectedCountLabel.stringValue = "Emails in .eml folder: \(files.count)"
                }

            case .olmArchive:
                guard let archiveURL = localURL else {
                    DispatchQueue.main.async {
                        self.selectedCountLabel.stringValue = "Emails in Outlook .olm archive: (No archive selected)"
                    }
                    return
                }
                do {
                    let importer = try OLMArchiveImporter(archiveURL: archiveURL)
                    let cnt = importer.messageEntries.count
                    DispatchQueue.main.async {
                        self.selectedCountLabel.stringValue = "Emails in Outlook .olm archive: \(cnt)"
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.selectedCountLabel.stringValue = "Emails in Outlook .olm archive: (Invalid archive)"
                    }
                }
            }
        }
    }

    private func fetchLivePreviewSamples(completion: @escaping ([NamingPreviewSample]) -> Void) {
        let mode = namingConfig.exportOptions.sourceMode
        let localURL = activeLocalSourceURL
        let skipInline = namingConfig.exportOptions.skipInlineImages

        workerQueue.async { [weak self] in
            guard let self = self, !self.readIsExporting() else {
                completion([])
                return
            }

            func buildSamples(from loaded: [LoadedLocalMessage]) -> [NamingPreviewSample] {
                var samples: [NamingPreviewSample] = []
                for (idx, entry) in loaded.enumerated() {
                    let seq = idx + 1
                    let m = entry.meta
                    samples.append(NamingPreviewSample(
                        sourceLabel: "Mail \(seq) (PDF)",
                        context: NamingContext(
                            date: m.receivedDate, subject: m.subject,
                            senderName: m.senderName, senderEmail: m.senderEmail,
                            mailboxName: m.mailboxName, isAttachment: false,
                            itemIndex: 0, sequenceNumber: seq, attachmentStem: ""
                        ),
                        fileExtension: ".pdf"
                    ))
                    let visibleAtts = entry.document.attachments.filter { !(skipInline && $0.isInlineCID) }
                    for (aIdx, att) in visibleAtts.prefix(2).enumerated() {
                        let fullClean = FileHardening.sanitizeName(att.filename, maxLength: 240)
                        let (rawStem, ext) = FileHardening.splitExtension(fullClean.isEmpty ? "attachment" : fullClean)
                        let stem = FileHardening.sanitizeName(rawStem, maxLength: 60)
                        samples.append(NamingPreviewSample(
                            sourceLabel: "Mail \(seq) • Attachment \(aIdx + 1) (\(att.filename))",
                            context: NamingContext(
                                date: m.receivedDate, subject: m.subject,
                                senderName: m.senderName, senderEmail: m.senderEmail,
                                mailboxName: m.mailboxName, isAttachment: true,
                                itemIndex: aIdx + 1, sequenceNumber: seq, attachmentStem: stem.isEmpty ? "attachment" : stem
                            ),
                            fileExtension: ext
                        ))
                    }
                }
                return samples
            }

            do {
                switch mode {
                case .appleMail:
                    let msgs = try MailBridge.fetchSelectedMessages(maxCount: 3)
                    var samples: [NamingPreviewSample] = []
                    for (idx, m) in msgs.enumerated() {
                        let seq = idx + 1
                        samples.append(NamingPreviewSample(
                            sourceLabel: "Mail \(seq) (PDF)",
                            context: NamingContext(
                                date: m.receivedDate, subject: m.subject,
                                senderName: m.senderName, senderEmail: m.senderEmail,
                                mailboxName: m.mailboxName, isAttachment: false,
                                itemIndex: 0, sequenceNumber: seq, attachmentStem: ""
                            ),
                            fileExtension: ".pdf"
                        ))
                        let attNames = (try? MailBridge.fetchAttachmentNames(item: m)) ?? []
                        for (aIdx, rawAtt) in attNames.prefix(2).enumerated() {
                            let fullClean = FileHardening.sanitizeName(rawAtt, maxLength: 240)
                            let (rawStem, ext) = FileHardening.splitExtension(fullClean.isEmpty ? "attachment" : fullClean)
                            let stem = FileHardening.sanitizeName(rawStem, maxLength: 60)
                            samples.append(NamingPreviewSample(
                                sourceLabel: "Mail \(seq) • Attachment \(aIdx + 1) (\(rawAtt))",
                                context: NamingContext(
                                    date: m.receivedDate, subject: m.subject,
                                    senderName: m.senderName, senderEmail: m.senderEmail,
                                    mailboxName: m.mailboxName, isAttachment: true,
                                    itemIndex: aIdx + 1, sequenceNumber: seq, attachmentStem: stem.isEmpty ? "attachment" : stem
                                ),
                                fileExtension: ext
                            ))
                        }
                    }
                    completion(samples)

                case .appleMailLibrary:
                    let pairs = self.mailLibraryRoots.flatMap { $0.collectSelectedMessages() }.prefix(3)
                    let effRoot = self.mailLibraryEffectiveRootPath
                    var loaded: [LoadedLocalMessage] = []
                    for (i, pair) in pairs.enumerated() {
                        if let item = try? MailLibraryImporter.loadMessage(node: pair.node, ref: pair.ref, allowedRootPath: effRoot, index: i + 1) {
                            loaded.append(item)
                        }
                    }
                    completion(buildSamples(from: loaded))

                case .emlFolder:
                    guard let folderURL = localURL else { completion([]); return }
                    let files = EMLFolderImporter.discoverMessageFiles(in: folderURL).prefix(3)
                    var loaded: [LoadedLocalMessage] = []
                    for (i, f) in files.enumerated() {
                        if let item = try? EMLFolderImporter.loadMessage(from: f, rootFolderURL: folderURL, index: i + 1) {
                            loaded.append(item)
                        }
                    }
                    completion(buildSamples(from: loaded))

                case .olmArchive:
                    guard let archiveURL = localURL else { completion([]); return }
                    let importer = try OLMArchiveImporter(archiveURL: archiveURL)
                    var loaded: [LoadedLocalMessage] = []
                    for i in 0..<min(3, importer.messageEntries.count) {
                        if let item = try? importer.loadMessage(at: i) {
                            loaded.append(item)
                        }
                    }
                    completion(buildSamples(from: loaded))
                }
            } catch {
                completion([])
            }
        }
    }

    // MARK: - Actions

    @objc func openReadme() {
        NSApp.activate(ignoringOtherApps: true)
        if readmeController == nil {
            readmeController = ReadmeWindowController(onClose: { [weak self] in
                self?.window.makeKeyAndOrderFront(nil)
            })
        }
        readmeController?.showWindow(nil)
        readmeController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func sourceModePopupChanged() {
        guard !readIsExporting() else { return }
        applySourceMode(at: sourceModePopup.indexOfSelectedItem)
    }

    @objc func selectSourceModeFromMenu(_ sender: NSMenuItem) {
        guard !readIsExporting() else { return }
        applySourceMode(at: sender.tag)
    }

    private func applySourceMode(at index: Int) {
        guard index >= 0 && index < MailSourceMode.allCases.count else { return }
        namingConfig.exportOptions.sourceMode = MailSourceMode.allCases[index]
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Mail source: \(namingConfig.exportOptions.sourceMode.displayName)")
        refreshSelectionCount()
    }

    @objc func chooseSource() {
        guard !readIsExporting() else { return }
        let mode = namingConfig.exportOptions.sourceMode
        guard mode.isLocalFileSource else { return }

        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        if mode == .appleMailLibrary {
            panel.title = "Choose Apple Mail Library (~/Library/Mail) or Exported .mbox Folder"
            panel.prompt = "Select Mail Folder"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.directoryURL = mailLibrarySourceURL
        } else if mode == .emlFolder {
            panel.title = "Choose Folder Containing .eml / .emlx Files"
            panel.prompt = "Select Folder"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.directoryURL = emlSourceURL ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        } else {
            panel.title = "Choose Microsoft Outlook for Mac Archive (.olm)"
            panel.prompt = "Select Archive"
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            var types: [UTType] = [.zip]
            if let olmType = UTType(filenameExtension: "olm") {
                types.insert(olmType, at: 0)
            }
            panel.allowedContentTypes = types
            panel.directoryURL = olmSourceURL?.deletingLastPathComponent() ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        }

        if panel.runModal() == .OK, let selected = panel.url {
            if mode == .appleMailLibrary {
                mailLibrarySourceURL = selected
                mailLibraryRoots = []
                mailLibraryEffectiveRootPath = ""
            } else if mode == .emlFolder {
                emlSourceURL = selected
            } else {
                olmSourceURL = selected
            }
            ConfigStore.saveSourcePath(selected, for: mode)
            updateSourceUI()
            appendLog("Mail source selected: \(selected.path)")
            refreshSelectionCount()
        }
    }

    @objc func openMailboxPicker() {
        guard !readIsExporting() else { return }
        guard !mailLibraryRoots.isEmpty else {
            refreshSelectionCount()
            return
        }
        let picker = MailLibraryPickerPanel(
            roots: mailLibraryRoots,
            titleSuffix: mailLibraryVersionLabel.isEmpty ? mailLibrarySourceURL.lastPathComponent : mailLibraryVersionLabel
        ) { [weak self] in
            guard let self = self else { return }
            let selMsgs = self.mailLibraryRoots.flatMap { $0.collectSelectedMessages() }.count
            let selBoxes = self.mailLibraryRoots.flatMap { $0.flattenedAll() }.filter { $0.role != .account && $0.isSelected }.count
            let lbl = self.mailLibraryVersionLabel.isEmpty ? "Local" : self.mailLibraryVersionLabel
            self.selectedCountLabel.stringValue = "Apple Mail Library (\(lbl)): \(selMsgs) emails in \(selBoxes) selected mailbox(es)"
            self.appendLog("Mailboxes updated: \(selMsgs) emails selected across \(selBoxes) mailbox(es).")
        }
        NSApp.activate(ignoringOtherApps: true)
        window.beginSheet(picker)
    }

    func openExternalSource(_ url: URL) {
        guard !readIsExporting() else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }

        if isDir.boolValue {
            let isMboxOrMailLib = (url.pathExtension.lowercased() == "mbox")
                || url.path.contains("/Library/Mail")
                || ((try? FileManager.default.contentsOfDirectory(atPath: url.path))?.contains(where: { $0.lowercased().hasSuffix(".mbox") }) ?? false)
            if isMboxOrMailLib {
                namingConfig.exportOptions.sourceMode = .appleMailLibrary
                mailLibrarySourceURL = url
                mailLibraryRoots = []
                mailLibraryEffectiveRootPath = ""
                NamingConfigStore.save(namingConfig)
                ConfigStore.saveSourcePath(url, for: .appleMailLibrary)
                updateNamingUI()
                appendLog("Opened Apple Mail Library / .mbox source: \(url.path)")
                refreshSelectionCount()
            } else {
                namingConfig.exportOptions.sourceMode = .emlFolder
                emlSourceURL = url
                NamingConfigStore.save(namingConfig)
                ConfigStore.saveSourcePath(url, for: .emlFolder)
                updateNamingUI()
                appendLog("Opened .eml folder source: \(url.path)")
                refreshSelectionCount()
            }
        } else {
            let ext = url.pathExtension.lowercased()
            if ext == "olm" || ext == "zip" {
                namingConfig.exportOptions.sourceMode = .olmArchive
                olmSourceURL = url
                NamingConfigStore.save(namingConfig)
                ConfigStore.saveSourcePath(url, for: .olmArchive)
                updateNamingUI()
                appendLog("Opened Outlook .olm archive: \(url.path)")
                refreshSelectionCount()
            } else if ext == "eml" || ext == "emlx" {
                let parentFolder = url.deletingLastPathComponent()
                namingConfig.exportOptions.sourceMode = .emlFolder
                emlSourceURL = parentFolder
                NamingConfigStore.save(namingConfig)
                ConfigStore.saveSourcePath(parentFolder, for: .emlFolder)
                updateNamingUI()
                appendLog("Opened .eml folder source: \(parentFolder.path)")
                refreshSelectionCount()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc func subfolderPopupChanged() {
        guard !readIsExporting() else { return }
        let idx = subfolderPopup.indexOfSelectedItem
        applySubfolderPreset(at: idx)
    }

    @objc func selectSubfolderPresetFromMenu(_ sender: NSMenuItem) {
        guard !readIsExporting() else { return }
        applySubfolderPreset(at: sender.tag)
    }

    private func applySubfolderPreset(at index: Int) {
        guard index >= 0 && index < SubfolderConfig.quickPresets.count else { return }
        namingConfig.subfolders = SubfolderConfig.quickPresets[index].config
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Date subfolders: \(namingConfig.subfolders.shortSummary)")
    }

    @objc func pdfModePopupChanged() {
        guard !readIsExporting() else { return }
        applyPDFMode(at: pdfModePopup.indexOfSelectedItem)
    }

    @objc func selectPDFModeFromMenu(_ sender: NSMenuItem) {
        guard !readIsExporting() else { return }
        applyPDFMode(at: sender.tag)
    }

    private func applyPDFMode(at index: Int) {
        guard index >= 0 && index < PDFExportMode.allCases.count else { return }
        namingConfig.exportOptions.pdfMode = PDFExportMode.allCases[index]
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("PDF export mode: \(namingConfig.exportOptions.pdfMode.displayName)")
    }

    @objc func ocrModePopupChanged() {
        guard !readIsExporting() else { return }
        applyOCRMode(at: ocrModePopup.indexOfSelectedItem)
    }

    @objc func selectOCRModeFromMenu(_ sender: NSMenuItem) {
        guard !readIsExporting() else { return }
        applyOCRMode(at: sender.tag)
    }

    private func applyOCRMode(at index: Int) {
        guard index >= 0 && index < PDFOCRMode.allCases.count else { return }
        namingConfig.exportOptions.ocrMode = PDFOCRMode.allCases[index]
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("PDF OCR: \(namingConfig.exportOptions.ocrMode.displayName)")
    }

    @objc func preserveFolderStructureToggled() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.preserveSourceFolderStructure = (preserveFolderStructureCheckbox.state == .on)
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Preserve original folder structure: \(namingConfig.exportOptions.preserveSourceFolderStructure ? "On" : "Off")")
    }

    @objc func togglePreserveFolderStructureFromMenu() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.preserveSourceFolderStructure.toggle()
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Preserve original folder structure: \(namingConfig.exportOptions.preserveSourceFolderStructure ? "On" : "Off")")
    }

    @objc func skipAlreadyExportedToggled() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.skipAlreadyExported = (skipAlreadyExportedCheckbox.state == .on)
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Skip already-exported emails (resume): \(namingConfig.exportOptions.skipAlreadyExported ? "On" : "Off")")
    }

    @objc func toggleSkipAlreadyExportedFromMenu() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.skipAlreadyExported.toggle()
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Skip already-exported emails (resume): \(namingConfig.exportOptions.skipAlreadyExported ? "On" : "Off")")
    }

    @objc func skipInlineImagesToggled() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.skipInlineImages = (skipInlineImagesCheckbox.state == .on)
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Skip inline signature images (cid:): \(namingConfig.exportOptions.skipInlineImages ? "On" : "Off")")
    }

    @objc func toggleSkipInlineImagesFromMenu() {
        guard !readIsExporting() else { return }
        namingConfig.exportOptions.skipInlineImages.toggle()
        NamingConfigStore.save(namingConfig)
        updateNamingUI()
        appendLog("Skip inline signature images (cid:): \(namingConfig.exportOptions.skipInlineImages ? "On" : "Off")")
    }

    @objc func openNamingEditor() {
        guard !readIsExporting() else { return }
        NSApp.activate(ignoringOtherApps: true)
        if namingController == nil {
            namingController = NamingWindowController(
                config: namingConfig,
                onSave: { [weak self] newConfig in
                    guard let self = self else { return }
                    self.namingConfig = newConfig
                    self.updateNamingUI()
                    self.appendLog("File naming saved: \(newConfig.shortDescription) | Subfolders: \(newConfig.subfolders.shortSummary)")
                },
                onClose: { [weak self] in
                    self?.window.makeKeyAndOrderFront(nil)
                },
                fetchLiveSamples: { [weak self] cb in
                    self?.fetchLivePreviewSamples(completion: cb)
                }
            )
        } else {
            namingController?.updateWithConfig(namingConfig)
        }
        namingController?.showWindow(nil)
        namingController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openAccessibilitySettings() {
        let targetPref: String
        if namingConfig.exportOptions.sourceMode == .appleMailLibrary {
            targetPref = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        } else {
            targetPref = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
        if let url = URL(string: targetPref) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func manualRefreshCount() {
        updatePermissionUI()
        refreshSelectionCount()
    }

    @objc func chooseFolder() {
        guard !readIsExporting() else { return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose Destination Folder for Mail-PDF-Export"
        panel.prompt = "Select Destination"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let current = targetFolderURL {
            panel.directoryURL = current
        } else {
            panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        }

        if panel.runModal() == .OK, let selected = panel.url {
            targetFolderURL = selected
            ConfigStore.saveTargetFolder(selected)
            updateFolderUI()
            appendLog("Destination folder set: \(selected.path)")
        }
    }

    @objc private func openFolderInFinder() {
        guard let url = targetFolderURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc func togglePause() {
        stateLock.lock()
        guard isExporting else {
            stateLock.unlock()
            return
        }
        if isActuallyPaused {
            pauseRequested = false
            isActuallyPaused = false
            stateLock.unlock()

            updateButtonStates()
            window.level = .floating
            statusLabel.stringValue = "Resuming export…"
            appendLog("Export resumed.")
        } else if !pauseRequested {
            // Request pause after current email finishes (without stealing focus from Mail)
            pauseRequested = true
            stateLock.unlock()

            updateButtonStates()
            statusLabel.stringValue = "Pausing after current email finishes…"
            appendLog("Pause requested — finishing current email cleanly.")
        } else {
            stateLock.unlock()
        }
    }

    @objc func stopExport() {
        stateLock.lock()
        guard isExporting else {
            stateLock.unlock()
            return
        }
        isCancelled = true
        pauseRequested = false
        isActuallyPaused = false
        stateLock.unlock()

        stopButton.isEnabled = false
        pauseButton.isEnabled = false
        statusLabel.stringValue = "Stopping export…"
        appendLog("Early stop requested.")
    }

    @objc func quitApp() {
        stateLock.lock()
        if isExporting {
            isCancelled = true
            pauseRequested = false
            isActuallyPaused = false
        }
        stateLock.unlock()
        NSApp.terminate(nil)
    }

    @objc func startExport() {
        guard !readIsExporting() else { return }

        let sourceMode = namingConfig.exportOptions.sourceMode

        // 1) Check Accessibility / Device Control permission (only required for Apple Mail Native Print mode)
        updatePermissionUI()
        if sourceMode == .appleMail && namingConfig.exportOptions.pdfMode == .appleMailNative && !AXIsProcessTrusted() {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Device Control Permission Required"
            alert.informativeText = """
            Apple Mail Native Print mode needs permission under:

            System Settings → Privacy & Security → Device Control and Data Access
            (on earlier macOS versions: Accessibility).

            Tip: You can also switch "PDF export mode" to "HTML-to-PDF (clickable links)", which does not require Device Control permission.
            """
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                openAccessibilitySettings()
            }
            return
        }

        // 1b) Ensure local source folder / .olm archive / Mail Library access is ready
        var selectedLocalSourceURL: URL? = nil
        var mailLibItemsSnapshot: [(node: MailLibraryNode, ref: MailLibraryMessageRef)] = []
        var mailLibRootPathSnapshot: String = ""

        if sourceMode == .appleMailLibrary {
            if mailLibraryNeedsFullDiskAccess {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Full Disk Access Required for ~/Library/Mail"
                alert.informativeText = """
                To read Apple Mail's on-disk library (~/Library/Mail) directly without Apple Mail, grant Full Disk Access once:

                System Settings → Privacy & Security → Full Disk Access → add Mail-PDF-Export.app.

                Alternative: Export any mailbox via Apple Mail (Mailbox → Export Mailbox…) and select that .mbox folder via "Choose Folder/.mbox…".
                """
                alert.addButton(withTitle: "Open Full Disk Access")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn {
                    openAccessibilitySettings()
                }
                return
            }
            selectedLocalSourceURL = mailLibrarySourceURL
            mailLibItemsSnapshot = mailLibraryRoots.flatMap { $0.collectSelectedMessages() }
            mailLibRootPathSnapshot = mailLibraryEffectiveRootPath
        } else if sourceMode.isLocalFileSource {
            if activeLocalSourceURL == nil {
                chooseSource()
            }
            guard let localURL = activeLocalSourceURL else { return }
            selectedLocalSourceURL = localURL
        }

        // 2) Ensure destination folder is selected
        if targetFolderURL == nil {
            chooseFolder()
            guard targetFolderURL != nil else { return }
        }
        guard let destURL = targetFolderURL else { return }

        let activeNaming = namingConfig

        // 3) Begin export on serial worker queue
        stateLock.lock()
        isExporting = true
        pauseRequested = false
        isActuallyPaused = false
        isCancelled = false
        stateLock.unlock()

        updateButtonStates()
        window.level = (sourceMode == .appleMail && activeNaming.exportOptions.pdfMode == .appleMailNative) ? .floating : .normal
        let scanDesc: String
        switch sourceMode {
        case .appleMail: scanDesc = "Reading selected emails from Apple Mail…"
        case .appleMailLibrary: scanDesc = "Scanning Apple Mail Library…"
        case .emlFolder: scanDesc = "Scanning .eml folder…"
        case .olmArchive: scanDesc = "Scanning Outlook .olm archive…"
        }
        statusLabel.stringValue = scanDesc
        progressLabel.stringValue = "Processed: 0 of ?"
        progressBar.doubleValue = 0
        statsLabel.stringValue = "PDFs: 0   •   Attachments: 0   •   OCR: 0   •   Errors: 0"
        let modeDesc = sourceMode.isLocalFileSource ? "HTML-to-PDF (clickable links)" : activeNaming.exportOptions.pdfMode.displayName
        appendLog("Export started [\(sourceMode.displayName) | \(modeDesc) | OCR: \(activeNaming.exportOptions.ocrMode.displayName)] → \(destURL.path)")

        let clipboardBackup = PasteboardSnapshot.capture()

        if let localURL = selectedLocalSourceURL {
            workerQueue.async { [weak self] in
                guard let self = self else { return }
                self.runLocalSourceExportWorker(
                    sourceMode: sourceMode,
                    sourceURL: localURL,
                    destURL: destURL,
                    namingConfig: activeNaming,
                    clipboardBackup: clipboardBackup,
                    mailLibraryItems: mailLibItemsSnapshot,
                    mailLibraryRootPath: mailLibRootPathSnapshot
                )
            }
        } else {
            workerQueue.async { [weak self] in
                guard let self = self else { return }
                self.runExportWorker(destURL: destURL, namingConfig: activeNaming, clipboardBackup: clipboardBackup)
            }
        }
    }

    // MARK: - Background Export Worker (Apple Mail Library, Local .eml Folder & Outlook .olm Archive)

    private func runLocalSourceExportWorker(
        sourceMode: MailSourceMode,
        sourceURL: URL,
        destURL: URL,
        namingConfig: NamingConfig,
        clipboardBackup: PasteboardSnapshot,
        mailLibraryItems: [(node: MailLibraryNode, ref: MailLibraryMessageRef)] = [],
        mailLibraryRootPath: String = ""
    ) {
        var stats = ExportStats()
        let statsLock = NSLock()
        var abortedByUser = false
        var errorRecords: [String] = []
        var missingLocalRecords: [String] = []

        // Parallel Vision-OCR queue (2 concurrent jobs on Apple Silicon Neural Engine / performance cores)
        let ocrQueue = DispatchQueue(label: "local.mail-pdf-export.ocr", qos: .utility, attributes: .concurrent)
        let ocrSlots = DispatchSemaphore(value: 2)
        let ocrGroup = DispatchGroup()

        let shortDateFmt = DateFormatter()
        shortDateFmt.dateFormat = "yyyy-MM-dd"

        func snapshotStats() -> ExportStats {
            statsLock.lock()
            defer { statsLock.unlock() }
            return stats
        }

        func recordError(_ message: String) {
            statsLock.lock()
            stats.errCount += 1
            errorRecords.append(message)
            statsLock.unlock()
            appendLog(message)
        }

        func recordMissingLocalAttachment(_ message: String) {
            statsLock.lock()
            stats.missingLocalCount += 1
            missingLocalRecords.append(message)
            statsLock.unlock()
            appendLog("[Not on disk] \(message)")
        }

        func scheduleOCROnPDF(url: URL, relPath: String, contextLabel: String, timestamp: Date) {
            // Bounded backpressure: up to 2 OCR jobs run concurrently while the main worker keeps exporting PDFs
            ocrSlots.wait()
            if readPausedAndCancelled().cancelled {
                ocrSlots.signal()
                FileHardening.applyTimestamp(timestamp, to: [url])
                return
            }
            ocrGroup.enter()
            ocrQueue.async {
                defer {
                    FileHardening.applyTimestamp(timestamp, to: [url])
                    ocrSlots.signal()
                    ocrGroup.leave()
                }
                autoreleasepool {
                    do {
                        let ocrRes = try PDFOCREngine.embedSearchableOCR(in: url)
                        if ocrRes.modifiedFile {
                            statsLock.lock()
                            stats.ocrCount += 1
                            let snap = stats
                            statsLock.unlock()
                            self.appendLog("OCR added (\(ocrRes.linesAdded) lines): \(relPath)")
                            DispatchQueue.main.async {
                                self.statsLabel.stringValue = snap.formattedSummary
                            }
                        }
                    } catch {
                        self.appendLog("OCR warning (\(contextLabel)): \(error.localizedDescription)")
                    }
                }
            }
        }

        defer {
            // Drain any remaining in-flight background OCR jobs cleanly before writing final reports & summary
            DispatchQueue.main.async {
                self.statusLabel.stringValue = "Finishing remaining background OCR jobs…"
            }
            ocrGroup.wait()

            let finalStats = snapshotStats()
            let tsFmt = DateFormatter()
            tsFmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let nowStamp = tsFmt.string(from: Date())
            var errorReportPath: String?
            var missingReportPath: String?

            if !errorRecords.isEmpty {
                let reportName = "export_errors_\(nowStamp).txt"
                let reportURL = destURL.appendingPathComponent(reportName)
                let header = """
                Mail-PDF-Export Error Report (\(nowStamp))
                Source: \(sourceMode.displayName) (\(sourceURL.path))
                Processed: \(finalStats.processed) of \(finalStats.total) | PDFs: \(finalStats.okPdf) | Attachments: \(finalStats.okAttach) | OCR: \(finalStats.ocrCount) | Skipped: \(finalStats.skippedCount) | Not on disk: \(finalStats.missingLocalCount) | Errors: \(finalStats.errCount)
                --------------------------------------------------------------------------------
                """
                let reportBody = header + "\n" + errorRecords.joined(separator: "\n") + "\n"
                if (try? reportBody.write(to: reportURL, atomically: true, encoding: .utf8)) != nil {
                    errorReportPath = reportName
                }
            }

            if !missingLocalRecords.isEmpty {
                let reportName = "missing_local_attachments_\(nowStamp).txt"
                let reportURL = destURL.appendingPathComponent(reportName)
                let header = """
                Mail-PDF-Export — Attachments Not Downloaded Locally in Apple Mail (\(nowStamp))
                Source: \(sourceMode.displayName) (\(sourceURL.path))
                Note: The email PDFs themselves were exported cleanly. These IMAP attachments were not stored locally on disk (e.g. Apple Mail "Download Attachments: Recent").
                Total not on disk: \(finalStats.missingLocalCount)
                --------------------------------------------------------------------------------
                """
                let reportBody = header + "\n" + missingLocalRecords.joined(separator: "\n") + "\n"
                if (try? reportBody.write(to: reportURL, atomically: true, encoding: .utf8)) != nil {
                    missingReportPath = reportName
                }
            }

            DispatchQueue.main.sync {
                clipboardBackup.restore()
            }
            stateLock.lock()
            isExporting = false
            pauseRequested = false
            isActuallyPaused = false
            let wasCancelled = isCancelled
            isCancelled = false
            stateLock.unlock()

            DispatchQueue.main.async {
                self.window.level = .normal
                self.updateButtonStates()
                self.statsLabel.stringValue = finalStats.formattedSummary
                if let reportName = errorReportPath {
                    self.appendLog("Saved error report: \(reportName)")
                }
                if let missingName = missingReportPath {
                    self.appendLog("Saved list of attachments not on disk: \(missingName)")
                }
                let summaryParts = "\(finalStats.okPdf) PDFs, \(finalStats.okAttach) attachments, \(finalStats.ocrCount) OCR, \(finalStats.skippedCount) skipped, \(finalStats.missingLocalCount) not on disk, \(finalStats.errCount) errors"
                if wasCancelled || abortedByUser {
                    self.statusLabel.stringValue = "Export stopped early (\(finalStats.processed) of \(finalStats.total) emails processed)."
                    self.appendLog("Stopped early: \(summaryParts).")
                } else if finalStats.total > 0 {
                    self.statusLabel.stringValue = "Export complete (\(summaryParts))."
                    self.appendLog("Export complete: \(summaryParts).")
                }
                self.refreshSelectionCount()
                NSApp.activate(ignoringOtherApps: true)
                self.window.makeKeyAndOrderFront(nil)
            }
        }

        // Open source (Apple Mail Library, .eml folder, or Outlook .olm archive)
        var emlFiles: [URL] = []
        var olmImporter: OLMArchiveImporter? = nil
        var libItems = mailLibraryItems
        var libRootPath = mailLibraryRootPath
        let totalCount: Int

        if sourceMode == .appleMailLibrary {
            if libItems.isEmpty || libRootPath.isEmpty {
                switch MailLibraryImporter.checkAccess(at: sourceURL) {
                case .readable(let effectiveRoot, _):
                    if let discovered = try? MailLibraryImporter.discoverTree(at: effectiveRoot) {
                        libRootPath = effectiveRoot.path
                        libItems = discovered.flatMap { $0.collectSelectedMessages() }
                    }
                case .fullDiskAccessRequired:
                    DispatchQueue.main.async {
                        self.statusLabel.stringValue = "Full Disk Access required to read \(sourceURL.path)."
                        self.appendLog("Stopped: Full Disk Access required for \(sourceURL.path).")
                    }
                    return
                case .notFound:
                    DispatchQueue.main.async {
                        self.statusLabel.stringValue = "Apple Mail Library folder not found."
                        self.appendLog("Stopped: Folder not found at \(sourceURL.path).")
                    }
                    return
                }
            }
            totalCount = libItems.count
        } else if sourceMode == .emlFolder {
            emlFiles = EMLFolderImporter.discoverMessageFiles(in: sourceURL)
            totalCount = emlFiles.count
        } else {
            do {
                let imp = try OLMArchiveImporter(archiveURL: sourceURL)
                olmImporter = imp
                totalCount = imp.messageEntries.count
            } catch {
                DispatchQueue.main.async {
                    self.statusLabel.stringValue = "Error opening .olm archive: \(error.localizedDescription)"
                    self.appendLog("Error opening Outlook .olm archive: \(error.localizedDescription)")
                }
                return
            }
        }

        if totalCount == 0 {
            DispatchQueue.main.async {
                self.progressLabel.stringValue = "Processed: 0 of 0"
                self.statusLabel.stringValue = "No emails found in selected source."
                self.appendLog("Stopped: No emails found in \(sourceURL.path).")
            }
            return
        }

        stats.total = totalCount
        DispatchQueue.main.async {
            switch sourceMode {
            case .appleMailLibrary:
                self.selectedCountLabel.stringValue = "Apple Mail Library: \(totalCount) selected emails"
            case .olmArchive:
                self.selectedCountLabel.stringValue = "Emails in Outlook .olm archive: \(totalCount)"
            default:
                self.selectedCountLabel.stringValue = "Emails in .eml folder: \(totalCount)"
            }
            self.progressBar.maxValue = Double(totalCount)
            self.progressBar.doubleValue = 0
            self.progressLabel.stringValue = "Processed: 0 of \(totalCount)"
        }

        let ocrMode = namingConfig.exportOptions.ocrMode
        let skipInline = namingConfig.exportOptions.skipInlineImages
        let preserveStructure = namingConfig.exportOptions.preserveSourceFolderStructure
        let skipExisting = namingConfig.exportOptions.skipAlreadyExported
        let resumeStore = ExportResumeStore(destinationURL: destURL)
        if skipExisting && !resumeStore.completedKeys.isEmpty {
            appendLog("Resume active: \(resumeStore.completedKeys.count) already-exported email(s) found in _export_resume.txt.")
        }
        let sourceTag: String
        switch sourceMode {
        case .appleMailLibrary: sourceTag = "MailLib"
        case .olmArchive: sourceTag = "OLM"
        default: sourceTag = "EML"
        }

        let sourceRootStd = sourceURL.standardizedFileURL.path

        for offset in 0..<totalCount {
            let mailNum = offset + 1

            // Pause / Cancel check
            var loggedPause = false
            while true {
                let flags = readPausedAndCancelled()
                if flags.cancelled {
                    abortedByUser = true
                    return
                }
                if !flags.paused { break }
                if !loggedPause {
                    loggedPause = true
                    stateLock.lock()
                    isActuallyPaused = true
                    stateLock.unlock()
                    let snap = snapshotStats()
                    let doneNow = snap.processed
                    let totalNow = snap.total
                    appendLog("Paused after email \(doneNow) of \(totalNow).")
                    DispatchQueue.main.async {
                        self.window.level = .normal
                        self.updateButtonStates()
                        self.statusLabel.stringValue = "Paused after email \(doneNow) of \(totalNow) — click \"Resume\"."
                    }
                }
                Thread.sleep(forTimeInterval: 0.15)
            }

            // Compute stable resume key BEFORE loading/rendering so resumed exports skip at full speed
            let resumeKey: String
            if sourceMode == .appleMailLibrary {
                let pair = libItems[offset]
                resumeKey = "maillib|\(pair.node.relativeFolderPath.joined(separator: "/"))|\(pair.ref.stableKey)"
            } else if sourceMode == .emlFolder {
                let p = emlFiles[offset].standardizedFileURL.path
                let rel = p.hasPrefix(sourceRootStd + "/") ? String(p.dropFirst(sourceRootStd.count + 1)) : emlFiles[offset].lastPathComponent
                resumeKey = "eml|\(rel)"
            } else {
                resumeKey = "olm|\(olmImporter?.messageEntries[offset].archivePath ?? "\(offset)")"
            }

            if skipExisting && resumeStore.contains(resumeKey) {
                statsLock.lock()
                stats.skippedCount += 1
                stats.processed = mailNum
                let snap = stats
                statsLock.unlock()
                if snap.skippedCount % 250 == 0 || mailNum == totalCount {
                    DispatchQueue.main.async {
                        self.progressLabel.stringValue = "Processed: \(snap.processed) of \(snap.total)"
                        self.progressBar.doubleValue = Double(snap.processed)
                        self.statsLabel.stringValue = snap.formattedSummary
                        self.statusLabel.stringValue = "Resuming — skipped \(snap.skippedCount) already-exported emails…"
                    }
                }
                continue
            }

            var pdfSucceeded = false

            autoreleasepool {
                let loaded: LoadedLocalMessage
                do {
                    if sourceMode == .appleMailLibrary {
                        let pair = libItems[offset]
                        loaded = try MailLibraryImporter.loadMessage(
                            node: pair.node,
                            ref: pair.ref,
                            allowedRootPath: libRootPath,
                            index: mailNum,
                            skipInlineImages: skipInline
                        )
                    } else if sourceMode == .emlFolder {
                        loaded = try EMLFolderImporter.loadMessage(from: emlFiles[offset], rootFolderURL: sourceURL, index: mailNum)
                    } else if let imp = olmImporter {
                        loaded = try imp.loadMessage(at: offset)
                    } else {
                        return
                    }
                } catch {
                    let label: String
                    if sourceMode == .appleMailLibrary {
                        label = libItems[offset].ref.displayLabel
                    } else if sourceMode == .emlFolder {
                        label = emlFiles[offset].lastPathComponent
                    } else {
                        label = olmImporter?.messageEntries[offset].archivePath ?? "entry \(mailNum)"
                    }
                    recordError("Import error (email \(mailNum) | \(label)): \(error.localizedDescription)")
                    return
                }

                let item = loaded.meta
                let parsed = loaded.document
                let ds = shortDateFmt.string(from: item.receivedDate)
                let shortSubj = item.subject.isEmpty ? "(no subject)" : String(item.subject.prefix(60))
                let tag = "email \(mailNum) | \(ds) | \(shortSubj)"

                DispatchQueue.main.async {
                    self.statusLabel.stringValue = "Exporting email \(mailNum) of \(stats.total): \(shortSubj)"
                }

                // Resolve optional original mailbox folder hierarchy + optional date-based subfolder
                var subComponents: [String] = []
                if preserveStructure && !loaded.relativeFolderPath.isEmpty {
                    subComponents.append(contentsOf: loaded.relativeFolderPath)
                }
                subComponents.append(contentsOf: namingConfig.subfolders.relativeComponents(for: item.receivedDate))
                var mailDestURL = destURL
                for comp in subComponents {
                    mailDestURL = mailDestURL.appendingPathComponent(comp, isDirectory: true)
                }
                let relSubPrefix = subComponents.isEmpty ? "" : subComponents.joined(separator: "/") + "/"

                if !subComponents.isEmpty {
                    let baseStd = destURL.standardizedFileURL.path
                    let targetStd = mailDestURL.standardizedFileURL.path
                    guard targetStd == baseStd || targetStd.hasPrefix(baseStd + "/") else {
                        recordError("Security error (\(tag)): invalid subfolder path.")
                        return
                    }
                    do {
                        try FileManager.default.createDirectory(at: mailDestURL, withIntermediateDirectories: true)
                    } catch {
                        recordError("Subfolder error (\(tag)): \(error.localizedDescription)")
                        return
                    }
                }

                let mailCtx = NamingContext(
                    date: item.receivedDate,
                    subject: item.subject,
                    senderName: item.senderName,
                    senderEmail: item.senderEmail,
                    mailboxName: item.mailboxName,
                    isAttachment: false,
                    itemIndex: 0,
                    sequenceNumber: mailNum,
                    attachmentStem: ""
                )
                let rawMailStem = NamingEngine.renderStem(config: namingConfig, context: mailCtx)
                let collSuffix = FileHardening.collisionSuffix(in: mailDestURL, mailStem: rawMailStem)
                let pdfFileName = "\(rawMailStem)\(collSuffix).pdf"
                let pdfURL = mailDestURL.appendingPathComponent(pdfFileName)

                var exportedURLs: [URL] = []

                // 1) Render HTML-to-PDF (preserving clickable links & downscaled inline cid: images, with lightweight fallback on timeout)
                do {
                    let usedFallback = try HTMLToPDFExporter.renderHTMLToPDFWithFallback(html: parsed.htmlBody, destinationURL: pdfURL)
                    statsLock.lock()
                    stats.okPdf += 1
                    statsLock.unlock()
                    pdfSucceeded = true
                    if usedFallback {
                        appendLog("Saved PDF (\(sourceTag), lightweight fallback): \(relSubPrefix)\(pdfFileName)")
                    } else {
                        appendLog("Saved PDF (\(sourceTag)): \(relSubPrefix)\(pdfFileName)")
                    }

                    if ocrMode.appliesToMail {
                        scheduleOCROnPDF(url: pdfURL, relPath: "\(relSubPrefix)\(pdfFileName)", contextLabel: tag, timestamp: item.receivedDate)
                    } else {
                        exportedURLs.append(pdfURL)
                    }
                } catch {
                    recordError("HTML-to-PDF error (\(tag)): \(error.localizedDescription)")
                }

                // 2) Write attachments directly in pure Swift (zero AppleScript, zero -10000!)
                let candidateAtts = parsed.attachments.filter { !(skipInline && $0.isInlineCID) }
                for (attOffset, mimeAtt) in candidateAtts.enumerated() {
                    let attIdx = attOffset + 1
                    let fullClean = FileHardening.sanitizeName(mimeAtt.filename, maxLength: 240)
                    let (rawStem, ext) = FileHardening.splitExtension(fullClean.isEmpty ? "attachment" : fullClean)
                    var origStem = FileHardening.sanitizeName(rawStem, maxLength: namingConfig.attachmentMaxLength)
                    if origStem.isEmpty { origStem = "attachment" }

                    let attCtx = NamingContext(
                        date: item.receivedDate,
                        subject: item.subject,
                        senderName: item.senderName,
                        senderEmail: item.senderEmail,
                        mailboxName: item.mailboxName,
                        isAttachment: true,
                        itemIndex: attIdx,
                        sequenceNumber: mailNum,
                        attachmentStem: origStem
                    )
                    let renderedAttStem = NamingEngine.renderStem(config: namingConfig, context: attCtx) + collSuffix
                    let attURL = FileHardening.uniqueFileURL(in: mailDestURL, stem: renderedAttStem, ext: ext)

                    do {
                        try mimeAtt.data.write(to: attURL, options: .atomic)
                        statsLock.lock()
                        stats.okAttach += 1
                        statsLock.unlock()
                        appendLog("Saved attachment: \(relSubPrefix)\(attURL.lastPathComponent)")

                        if ocrMode.appliesToAttachments && attURL.pathExtension.lowercased() == "pdf" {
                            scheduleOCROnPDF(url: attURL, relPath: "\(relSubPrefix)\(attURL.lastPathComponent)", contextLabel: "attachment \(attIdx) | \(tag)", timestamp: item.receivedDate)
                        } else {
                            exportedURLs.append(attURL)
                        }
                    } catch {
                        recordError("Attachment \(attIdx) write error (\(tag)): \(error.localizedDescription)")
                    }
                }

                // 3) Record any IMAP attachments that were not downloaded locally by Apple Mail (separate from real errors)
                for missingName in loaded.missingLocalAttachments {
                    recordMissingLocalAttachment("\(tag): \(missingName)")
                }

                // 4) Apply unified email received date/time to non-OCR files immediately (OCR jobs apply timestamp on completion)
                if !exportedURLs.isEmpty {
                    FileHardening.applyTimestamp(item.receivedDate, to: exportedURLs)
                }
            }

            if pdfSucceeded {
                resumeStore.markCompleted(resumeKey)
            }

            statsLock.lock()
            stats.processed = mailNum
            let snap = stats
            statsLock.unlock()
            DispatchQueue.main.async {
                self.progressLabel.stringValue = "Processed: \(snap.processed) of \(snap.total)"
                self.progressBar.doubleValue = Double(snap.processed)
                self.statsLabel.stringValue = snap.formattedSummary
            }
        }
    }

    // MARK: - Background Export Worker

    private func runExportWorker(destURL: URL, namingConfig: NamingConfig, clipboardBackup: PasteboardSnapshot) {
        var stats = ExportStats()
        var abortedByUser = false
        var errorRecords: [String] = []

        let shortDateFmt = DateFormatter()
        shortDateFmt.dateFormat = "yyyy-MM-dd"

        func mailTag(_ num: Int, _ item: MailItemMeta) -> String {
            let ds = shortDateFmt.string(from: item.receivedDate)
            let subj = item.subject.isEmpty ? "(no subject)" : String(item.subject.prefix(60))
            return "email \(num) | \(ds) | \(subj)"
        }

        func recordError(_ message: String) {
            stats.errCount += 1
            errorRecords.append(message)
            appendLog(message)
        }

        func runOCROnPDF(url: URL, relPath: String, contextLabel: String) {
            DispatchQueue.main.async {
                self.statusLabel.stringValue = "Running OCR on \(url.lastPathComponent)…"
            }
            do {
                let ocrRes = try PDFOCREngine.embedSearchableOCR(in: url)
                if ocrRes.modifiedFile {
                    stats.ocrCount += 1
                    appendLog("OCR added (\(ocrRes.linesAdded) lines): \(relPath)")
                }
            } catch {
                appendLog("OCR warning (\(contextLabel)): \(error.localizedDescription)")
            }
        }

        func saveAttachmentViaMailWithStaging(item: MailItemMeta, attachmentIndex: Int, finalURL: URL) throws {
            // 1) Save directly to finalURL (non-dot filename works cleanly with Apple Mail's sandbox)
            do {
                try MailBridge.saveAttachment(item: item, attachmentIndex: attachmentIndex, destinationPosix: finalURL.path)
                return
            } catch let directErr {
                // 2) Retry once after a brief pause via a non-dot staging name in root destURL, then move
                let needsMove = finalURL.deletingLastPathComponent().standardizedFileURL != destURL.standardizedFileURL
                Thread.sleep(forTimeInterval: 0.8)
                guard needsMove else {
                    try MailBridge.saveAttachment(item: item, attachmentIndex: attachmentIndex, destinationPosix: finalURL.path)
                    return
                }
                let extPart = finalURL.pathExtension.isEmpty ? "" : "." + finalURL.pathExtension
                let stageURL = destURL.appendingPathComponent("mpe_stage_\(UUID().uuidString.prefix(8))\(extPart)")
                defer {
                    if FileManager.default.fileExists(atPath: stageURL.path) {
                        try? FileManager.default.removeItem(at: stageURL)
                    }
                }
                do {
                    try MailBridge.saveAttachment(item: item, attachmentIndex: attachmentIndex, destinationPosix: stageURL.path)
                    try FileManager.default.moveItem(at: stageURL, to: finalURL)
                } catch {
                    throw directErr
                }
            }
        }

        defer {
            var errorReportPath: String?
            if !errorRecords.isEmpty {
                let tsFmt = DateFormatter()
                tsFmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
                let reportName = "export_errors_\(tsFmt.string(from: Date())).txt"
                let reportURL = destURL.appendingPathComponent(reportName)
                let header = """
                Mail-PDF-Export Error Report (\(tsFmt.string(from: Date())))
                Processed: \(stats.processed) of \(stats.total) | PDFs: \(stats.okPdf) | Attachments: \(stats.okAttach) | OCR: \(stats.ocrCount) | Errors: \(stats.errCount)
                --------------------------------------------------------------------------------
                """
                let reportBody = header + "\n" + errorRecords.joined(separator: "\n") + "\n"
                if (try? reportBody.write(to: reportURL, atomically: true, encoding: .utf8)) != nil {
                    errorReportPath = reportName
                }
            }

            DispatchQueue.main.sync {
                clipboardBackup.restore()
            }
            stateLock.lock()
            isExporting = false
            pauseRequested = false
            isActuallyPaused = false
            let wasCancelled = isCancelled
            isCancelled = false
            stateLock.unlock()

            DispatchQueue.main.async {
                self.window.level = .normal
                self.updateButtonStates()
                if let reportName = errorReportPath {
                    self.appendLog("Saved error report: \(reportName)")
                }
                if wasCancelled || abortedByUser {
                    self.statusLabel.stringValue = "Export stopped early (\(stats.processed) of \(stats.total) emails processed)."
                    self.appendLog("Stopped early: \(stats.okPdf) PDFs, \(stats.okAttach) attachments, \(stats.ocrCount) OCR, \(stats.errCount) errors.")
                } else if stats.total > 0 {
                    self.statusLabel.stringValue = "Export complete (\(stats.okPdf) PDFs, \(stats.okAttach) attachments, \(stats.ocrCount) OCR, \(stats.errCount) errors)."
                    self.appendLog("Export complete: \(stats.okPdf) PDFs, \(stats.okAttach) attachments, \(stats.ocrCount) OCR, \(stats.errCount) errors.")
                }
                self.refreshSelectionCount()
                NSApp.activate(ignoringOtherApps: true)
                self.window.makeKeyAndOrderFront(nil)
            }
        }

        // Quickly show total selected count right away before snapshotting metadata
        if let preCount = try? MailBridge.fetchSelectionCount(), preCount > 0 {
            DispatchQueue.main.async {
                self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: \(preCount)"
                self.progressLabel.stringValue = "Processed: 0 of \(preCount)"
                self.statusLabel.stringValue = "Reading metadata for \(preCount) emails from Apple Mail…"
            }
        }

        // Snapshot selected emails from Apple Mail
        let messages: [MailItemMeta]
        do {
            messages = try MailBridge.fetchSelectedMessages()
        } catch {
            DispatchQueue.main.async {
                self.statusLabel.stringValue = "Error: \(error.localizedDescription)"
                self.appendLog("Error reading from Apple Mail: \(error.localizedDescription)")
            }
            return
        }

        if messages.isEmpty {
            DispatchQueue.main.async {
                self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: 0"
                self.progressLabel.stringValue = "Processed: 0 of 0"
                self.statusLabel.stringValue = "No emails selected in Apple Mail."
                self.appendLog("Stopped: No messages selected in Apple Mail.")
            }
            return
        }

        stats.total = messages.count
        DispatchQueue.main.async {
            self.selectedCountLabel.stringValue = "Selected emails in Apple Mail: \(stats.total)"
            self.progressBar.maxValue = Double(stats.total)
            self.progressBar.doubleValue = 0
            self.progressLabel.stringValue = "Processed: 0 of \(stats.total)"
        }

        let pdfMode = namingConfig.exportOptions.pdfMode
        let ocrMode = namingConfig.exportOptions.ocrMode
        let skipInline = namingConfig.exportOptions.skipInlineImages

        for (offset, item) in messages.enumerated() {
            let mailNum = offset + 1

            // Check Pause / Cancel before each email
            var loggedPause = false
            while true {
                let flags = readPausedAndCancelled()
                if flags.cancelled {
                    abortedByUser = true
                    return
                }
                if !flags.paused {
                    break
                }
                if !loggedPause {
                    loggedPause = true
                    stateLock.lock()
                    isActuallyPaused = true
                    stateLock.unlock()
                    let doneNow = stats.processed
                    let totalNow = stats.total
                    appendLog("Paused after email \(doneNow) of \(totalNow).")
                    DispatchQueue.main.async {
                        self.window.level = .normal
                        self.updateButtonStates()
                        self.statusLabel.stringValue = "Paused after email \(doneNow) of \(totalNow) — click \"Resume\"."
                    }
                }
                Thread.sleep(forTimeInterval: 0.15)
            }

            autoreleasepool {
                let displaySubject = item.subject.isEmpty ? "(no subject)" : item.subject
                DispatchQueue.main.async {
                    self.statusLabel.stringValue = "Exporting email \(mailNum) of \(stats.total): \(displaySubject)"
                }

                // Resolve optional date-based subfolder for this email (e.g. 2026/12/KW51/)
                let subComponents = namingConfig.subfolders.relativeComponents(for: item.receivedDate)
                var mailDestURL = destURL
                for comp in subComponents {
                    mailDestURL = mailDestURL.appendingPathComponent(comp, isDirectory: true)
                }
                let relSubPrefix = subComponents.isEmpty ? "" : subComponents.joined(separator: "/") + "/"

                // Path-containment guard + create subfolder(s) cleanly via native FileManager (zero shell)
                if !subComponents.isEmpty {
                    let baseStd = destURL.standardizedFileURL.path
                    let targetStd = mailDestURL.standardizedFileURL.path
                    guard targetStd == baseStd || targetStd.hasPrefix(baseStd + "/") else {
                        recordError("Security error (\(mailTag(mailNum, item))): invalid subfolder path.")
                        return
                    }
                    do {
                        try FileManager.default.createDirectory(at: mailDestURL, withIntermediateDirectories: true)
                    } catch {
                        recordError("Subfolder error (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                        return
                    }
                }

                // Compute Mail PDF stem via Transnomino-style NamingEngine
                let mailCtx = NamingContext(
                    date: item.receivedDate,
                    subject: item.subject,
                    senderName: item.senderName,
                    senderEmail: item.senderEmail,
                    mailboxName: item.mailboxName,
                    isAttachment: false,
                    itemIndex: 0,
                    sequenceNumber: mailNum,
                    attachmentStem: ""
                )
                let rawMailStem = NamingEngine.renderStem(config: namingConfig, context: mailCtx)
                let collSuffix = FileHardening.collisionSuffix(in: mailDestURL, mailStem: rawMailStem)
                let pdfFileName = "\(rawMailStem)\(collSuffix).pdf"
                let pdfURL = mailDestURL.appendingPathComponent(pdfFileName)

                var exportedURLs: [URL] = []
                var parsedMIME: ParsedMailDocument? = nil

                // 1) Export Mail itself as PDF (HTML-to-PDF or Apple Mail Native Print)
                if pdfMode == .htmlToPdf {
                    let fallbackSender = item.senderEmail.isEmpty ? item.senderName : "\(item.senderName) <\(item.senderEmail)>"
                    do {
                        let rawSource = try MailBridge.fetchRawMessageSourceWithRetry(item: item)
                        let parsed = MIMEParser.parse(
                            rawSource: rawSource,
                            fallbackSubject: item.subject,
                            fallbackSender: fallbackSender,
                            fallbackDate: item.receivedDate
                        )
                        parsedMIME = parsed
                        try HTMLToPDFExporter.renderHTMLToPDF(html: parsed.htmlBody, destinationURL: pdfURL)
                        stats.okPdf += 1
                        exportedURLs.append(pdfURL)
                        appendLog("Saved PDF (HTML): \(relSubPrefix)\(pdfFileName)")

                        if ocrMode.appliesToMail {
                            runOCROnPDF(url: pdfURL, relPath: "\(relSubPrefix)\(pdfFileName)", contextLabel: mailTag(mailNum, item))
                        }
                    } catch let primaryErr {
                        // Fallback: read lightweight text content + headers (avoids AppleEvent timeouts on huge MIME sources)
                        do {
                            let light = try MailBridge.fetchLightweightMessageContent(item: item)
                            let fallbackDoc = MIMEParser.buildFallbackDocument(
                                subject: item.subject,
                                from: fallbackSender,
                                to: light.to,
                                cc: light.cc,
                                date: item.receivedDate,
                                plainBody: light.body,
                                notice: "Rendered from Apple Mail text content (raw MIME source timed out or was unavailable)."
                            )
                            try HTMLToPDFExporter.renderHTMLToPDF(html: fallbackDoc.htmlBody, destinationURL: pdfURL)
                            stats.okPdf += 1
                            exportedURLs.append(pdfURL)
                            appendLog("Saved PDF (Text fallback): \(relSubPrefix)\(pdfFileName)")

                            if ocrMode.appliesToMail {
                                runOCROnPDF(url: pdfURL, relPath: "\(relSubPrefix)\(pdfFileName)", contextLabel: mailTag(mailNum, item))
                            }
                        } catch {
                            recordError("HTML-to-PDF error (\(mailTag(mailNum, item))): \(primaryErr.localizedDescription)")
                        }
                    }
                } else {
                    // Always export Mail PDF into the stable root destURL first, then atomically move
                    // into mailDestURL when date subfolders are enabled.
                    let stagingPdfURL: URL = subComponents.isEmpty
                        ? pdfURL
                        : FileHardening.uniqueFileURL(in: destURL, stem: "\(rawMailStem)\(collSuffix)", ext: ".pdf")

                    do {
                        try MailBridge.exportEmailPDF(
                            item: item,
                            targetDirPosix: destURL.path,
                            pdfFileName: stagingPdfURL.lastPathComponent,
                            pdfFullPath: stagingPdfURL.path
                        )
                        if stagingPdfURL.standardizedFileURL != pdfURL.standardizedFileURL {
                            try FileManager.default.moveItem(at: stagingPdfURL, to: pdfURL)
                        }
                        stats.okPdf += 1
                        exportedURLs.append(pdfURL)
                        appendLog("Saved PDF: \(relSubPrefix)\(pdfFileName)")

                        if ocrMode.appliesToMail {
                            runOCROnPDF(url: pdfURL, relPath: "\(relSubPrefix)\(pdfFileName)", contextLabel: mailTag(mailNum, item))
                        }
                    } catch {
                        if stagingPdfURL.standardizedFileURL != pdfURL.standardizedFileURL,
                           FileManager.default.fileExists(atPath: stagingPdfURL.path) {
                            try? FileManager.default.moveItem(at: stagingPdfURL, to: pdfURL)
                        }
                        recordError("PDF error (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                    }
                }

                // 2) Save attachments using NamingEngine (same subfolder & group collision suffix)
                if let parsed = parsedMIME {
                    // Pure-Swift direct MIME attachment extraction: zero Apple Mail sandbox IPC (-10000 impossible!)
                    let candidateAtts = parsed.attachments.filter { !(skipInline && $0.isInlineCID) }
                    var mailFallbackNames: [String]? = nil

                    for (attOffset, mimeAtt) in candidateAtts.enumerated() {
                        let attIdx = attOffset + 1
                        let fullClean = FileHardening.sanitizeName(mimeAtt.filename, maxLength: 240)
                        let (rawStem, ext) = FileHardening.splitExtension(fullClean.isEmpty ? "attachment" : fullClean)
                        var origStem = FileHardening.sanitizeName(rawStem, maxLength: namingConfig.attachmentMaxLength)
                        if origStem.isEmpty { origStem = "attachment" }

                        let attCtx = NamingContext(
                            date: item.receivedDate,
                            subject: item.subject,
                            senderName: item.senderName,
                            senderEmail: item.senderEmail,
                            mailboxName: item.mailboxName,
                            isAttachment: true,
                            itemIndex: attIdx,
                            sequenceNumber: mailNum,
                            attachmentStem: origStem
                        )
                        let renderedAttStem = NamingEngine.renderStem(config: namingConfig, context: attCtx) + collSuffix
                        let attURL = FileHardening.uniqueFileURL(in: mailDestURL, stem: renderedAttStem, ext: ext)

                        if !mimeAtt.isLikelyPartial && !mimeAtt.data.isEmpty {
                            do {
                                try mimeAtt.data.write(to: attURL, options: .atomic)
                                stats.okAttach += 1
                                exportedURLs.append(attURL)
                                appendLog("Saved attachment: \(relSubPrefix)\(attURL.lastPathComponent)")

                                if ocrMode.appliesToAttachments && attURL.pathExtension.lowercased() == "pdf" {
                                    runOCROnPDF(url: attURL, relPath: "\(relSubPrefix)\(attURL.lastPathComponent)", contextLabel: "attachment \(attIdx) | \(mailTag(mailNum, item))")
                                }
                            } catch {
                                recordError("Attachment \(attIdx) write error (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                            }
                        } else {
                            // Undownloaded .partial.emlx IMAP attachment — fall back to Apple Mail for this attachment only
                            do {
                                if mailFallbackNames == nil {
                                    mailFallbackNames = try MailBridge.fetchAttachmentNames(item: item)
                                }
                                let mailNames = mailFallbackNames ?? []
                                let matchedIdx = mailNames.firstIndex(where: { $0.caseInsensitiveCompare(mimeAtt.filename) == .orderedSame })
                                    .map { $0 + 1 } ?? (attIdx <= mailNames.count ? attIdx : nil)
                                guard let resolvedIdx = matchedIdx else {
                                    throw MailBridgeError.scriptError("Partial attachment '\(mimeAtt.filename)' not found in Apple Mail.")
                                }
                                try saveAttachmentViaMailWithStaging(item: item, attachmentIndex: resolvedIdx, finalURL: attURL)
                                stats.okAttach += 1
                                exportedURLs.append(attURL)
                                appendLog("Saved attachment (Mail fallback): \(relSubPrefix)\(attURL.lastPathComponent)")

                                if ocrMode.appliesToAttachments && attURL.pathExtension.lowercased() == "pdf" {
                                    runOCROnPDF(url: attURL, relPath: "\(relSubPrefix)\(attURL.lastPathComponent)", contextLabel: "attachment \(attIdx) | \(mailTag(mailNum, item))")
                                }
                            } catch {
                                recordError("Attachment \(attIdx) error (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                            }
                        }
                    }
                } else {
                    // Native Print mode or text-fallback mode: save attachments via Apple Mail with single staging folder + retry
                    do {
                        let attNames = try MailBridge.fetchAttachmentNames(item: item)
                        for (attOffset, rawName) in attNames.enumerated() {
                            let attIdx = attOffset + 1
                            let fullClean = FileHardening.sanitizeName(rawName, maxLength: 240)
                            let (rawStem, ext) = FileHardening.splitExtension(fullClean.isEmpty ? "attachment" : fullClean)
                            var origStem = FileHardening.sanitizeName(rawStem, maxLength: namingConfig.attachmentMaxLength)
                            if origStem.isEmpty { origStem = "attachment" }

                            let attCtx = NamingContext(
                                date: item.receivedDate,
                                subject: item.subject,
                                senderName: item.senderName,
                                senderEmail: item.senderEmail,
                                mailboxName: item.mailboxName,
                                isAttachment: true,
                                itemIndex: attIdx,
                                sequenceNumber: mailNum,
                                attachmentStem: origStem
                            )
                            let renderedAttStem = NamingEngine.renderStem(config: namingConfig, context: attCtx) + collSuffix
                            let attURL = FileHardening.uniqueFileURL(in: mailDestURL, stem: renderedAttStem, ext: ext)
                            do {
                                try saveAttachmentViaMailWithStaging(item: item, attachmentIndex: attIdx, finalURL: attURL)
                                stats.okAttach += 1
                                exportedURLs.append(attURL)
                                appendLog("Saved attachment: \(relSubPrefix)\(attURL.lastPathComponent)")

                                if ocrMode.appliesToAttachments && attURL.pathExtension.lowercased() == "pdf" {
                                    runOCROnPDF(url: attURL, relPath: "\(relSubPrefix)\(attURL.lastPathComponent)", contextLabel: "attachment \(attIdx) | \(mailTag(mailNum, item))")
                                }
                            } catch {
                                recordError("Attachment \(attIdx) error (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                            }
                        }
                    } catch {
                        recordError("Error reading attachments (\(mailTag(mailNum, item))): \(error.localizedDescription)")
                    }
                }

                // 3) Apply unified email received date/time to Mail PDF + all attachments (zero shell)
                if !exportedURLs.isEmpty {
                    FileHardening.applyTimestamp(item.receivedDate, to: exportedURLs)
                }
            }

            stats.processed = mailNum
            let snap = stats
            DispatchQueue.main.async {
                self.progressLabel.stringValue = "Processed: \(snap.processed) of \(snap.total)"
                self.progressBar.doubleValue = Double(snap.processed)
                self.statsLabel.stringValue = "PDFs: \(snap.okPdf)   •   Attachments: \(snap.okAttach)   •   OCR: \(snap.ocrCount)   •   Errors: \(snap.errCount)"
            }

            if pdfMode == .appleMailNative && mailNum < stats.total {
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quitApp()
        return true
    }
}

// MARK: - App Delegate & Menu Bar

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainController: MainController?
    private var pendingOpenURL: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainController()
        mainController = controller
        setupMainMenu(controller: controller)
        controller.show()
        if let pending = pendingOpenURL {
            pendingOpenURL = nil
            controller.openExternalSource(pending)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        if let controller = mainController {
            controller.openExternalSource(first)
        } else {
            pendingOpenURL = first
        }
    }

    // IMPORTANT: Must return false because the main window is an NSPanel.
    // Returning true would cause AppKit to terminate the app when closing secondary NSWindows
    // (such as File Naming or Readme). Closing the main window explicitly quits via windowShouldClose.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    private func setupMainMenu(controller: MainController) {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        let quitItem = NSMenuItem(title: "Quit Mail-PDF-Export", action: #selector(MainController.quitApp), keyEquivalent: "q")
        quitItem.target = controller
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu

        // Workflow Menu
        let flowMenuItem = NSMenuItem()
        mainMenu.addItem(flowMenuItem)
        let flowMenu = NSMenu(title: "Workflow")

        // Submenu: Mail Source
        let savedCfg = NamingConfigStore.load()
        let srcMenuItem = NSMenuItem(title: "Mail Source", action: nil, keyEquivalent: "")
        let srcMenu = NSMenu(title: "Mail Source")
        for (idx, mode) in MailSourceMode.allCases.enumerated() {
            let mi = NSMenuItem(title: mode.displayName, action: #selector(MainController.selectSourceModeFromMenu(_:)), keyEquivalent: "")
            mi.target = controller
            mi.tag = idx
            mi.state = (mode == savedCfg.exportOptions.sourceMode) ? .on : .off
            srcMenu.addItem(mi)
        }
        srcMenuItem.submenu = srcMenu
        controller.sourceModeMenuRef = srcMenu
        flowMenu.addItem(srcMenuItem)

        let chooseSourceItem = NSMenuItem(title: "Choose Source Folder / Archive…", action: #selector(MainController.chooseSource), keyEquivalent: "O")
        chooseSourceItem.keyEquivalentModifierMask = [.command, .shift]
        chooseSourceItem.target = controller
        flowMenu.addItem(chooseSourceItem)

        let chooseItem = NSMenuItem(title: "Choose Destination Folder…", action: #selector(MainController.chooseFolder), keyEquivalent: "o")
        chooseItem.target = controller
        flowMenu.addItem(chooseItem)

        let namingItem = NSMenuItem(title: "File Naming & Subfolders…", action: #selector(MainController.openNamingEditor), keyEquivalent: "n")
        namingItem.target = controller
        flowMenu.addItem(namingItem)

        // Submenu: Date Subfolders (1-click switching)
        let subMenuItem = NSMenuItem(title: "Date Subfolders", action: nil, keyEquivalent: "")
        let subMenu = NSMenu(title: "Date Subfolders")
        let activeIdx = savedCfg.subfolders.matchingQuickPresetIndex()
        for (idx, preset) in SubfolderConfig.quickPresets.enumerated() {
            let mi = NSMenuItem(title: preset.title, action: #selector(MainController.selectSubfolderPresetFromMenu(_:)), keyEquivalent: "")
            mi.target = controller
            mi.tag = idx
            mi.state = (idx == activeIdx) ? .on : .off
            subMenu.addItem(mi)
        }
        subMenuItem.submenu = subMenu
        controller.subfolderMenuRef = subMenu
        flowMenu.addItem(subMenuItem)

        // Submenu: PDF Export Mode
        let pdfModeMenuItem = NSMenuItem(title: "PDF Export Mode", action: nil, keyEquivalent: "")
        let pdfModeMenu = NSMenu(title: "PDF Export Mode")
        for (idx, mode) in PDFExportMode.allCases.enumerated() {
            let mi = NSMenuItem(title: mode.displayName, action: #selector(MainController.selectPDFModeFromMenu(_:)), keyEquivalent: "")
            mi.target = controller
            mi.tag = idx
            mi.state = (mode == savedCfg.exportOptions.pdfMode) ? .on : .off
            pdfModeMenu.addItem(mi)
        }
        pdfModeMenuItem.submenu = pdfModeMenu
        controller.pdfModeMenuRef = pdfModeMenu
        flowMenu.addItem(pdfModeMenuItem)

        // Submenu: PDF OCR
        let ocrMenuItem = NSMenuItem(title: "PDF OCR", action: nil, keyEquivalent: "")
        let ocrMenu = NSMenu(title: "PDF OCR")
        for (idx, mode) in PDFOCRMode.allCases.enumerated() {
            let mi = NSMenuItem(title: mode.displayName, action: #selector(MainController.selectOCRModeFromMenu(_:)), keyEquivalent: "")
            mi.target = controller
            mi.tag = idx
            mi.state = (mode == savedCfg.exportOptions.ocrMode) ? .on : .off
            ocrMenu.addItem(mi)
        }
        ocrMenuItem.submenu = ocrMenu
        controller.ocrModeMenuRef = ocrMenu
        flowMenu.addItem(ocrMenuItem)

        let preserveStructItem = NSMenuItem(
            title: "Preserve Original Folder Structure",
            action: #selector(MainController.togglePreserveFolderStructureFromMenu),
            keyEquivalent: ""
        )
        preserveStructItem.target = controller
        preserveStructItem.state = savedCfg.exportOptions.preserveSourceFolderStructure ? .on : .off
        controller.preserveFolderStructureMenuRef = preserveStructItem
        flowMenu.addItem(preserveStructItem)

        let skipResumeItem = NSMenuItem(
            title: "Skip Already-Exported Emails (Resume)",
            action: #selector(MainController.toggleSkipAlreadyExportedFromMenu),
            keyEquivalent: ""
        )
        skipResumeItem.target = controller
        skipResumeItem.state = savedCfg.exportOptions.skipAlreadyExported ? .on : .off
        controller.skipAlreadyExportedMenuRef = skipResumeItem
        flowMenu.addItem(skipResumeItem)

        let skipInlineItem = NSMenuItem(
            title: "Skip Inline Signature Images (cid:)",
            action: #selector(MainController.toggleSkipInlineImagesFromMenu),
            keyEquivalent: ""
        )
        skipInlineItem.target = controller
        skipInlineItem.state = savedCfg.exportOptions.skipInlineImages ? .on : .off
        controller.skipInlineMenuRef = skipInlineItem
        flowMenu.addItem(skipInlineItem)

        flowMenu.addItem(NSMenuItem.separator())

        let startItem = NSMenuItem(title: "Start Export", action: #selector(MainController.startExport), keyEquivalent: "r")
        startItem.target = controller
        flowMenu.addItem(startItem)

        let pauseItem = NSMenuItem(title: "Pause / Resume", action: #selector(MainController.togglePause), keyEquivalent: "p")
        pauseItem.target = controller
        flowMenu.addItem(pauseItem)

        let stopItem = NSMenuItem(title: "Stop Export", action: #selector(MainController.stopExport), keyEquivalent: ".")
        stopItem.target = controller
        flowMenu.addItem(stopItem)

        flowMenu.addItem(NSMenuItem.separator())

        let readmeItem = NSMenuItem(title: "Readme / Help", action: #selector(MainController.openReadme), keyEquivalent: "?")
        readmeItem.target = controller
        flowMenu.addItem(readmeItem)

        flowMenuItem.submenu = flowMenu

        // Edit Menu (for Cut/Copy/Paste in Editor, Log & Readme)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }
}
