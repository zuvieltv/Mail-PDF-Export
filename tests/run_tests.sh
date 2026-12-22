#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mpe-tests.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

MODULE_CACHE="$TMP_DIR/module-cache"
mkdir -p "$MODULE_CACHE"

cat > "$TMP_DIR/main.swift" <<'EOF'
import Cocoa

var passed = 0
func check(_ condition: Bool, _ label: String) {
    if !condition {
        fputs("FAIL: \(label)\n", stderr)
        exit(1)
    }
    passed += 1
    print("  ✓ \(label)")
}

func checkAppleScriptCompiles(_ label: String, _ source: String) {
    guard let script = NSAppleScript(source: source) else {
        fputs("FAIL: [\(label)] Failed to initialize NSAppleScript\n", stderr)
        exit(1)
    }
    var err: NSDictionary?
    let ok = script.compileAndReturnError(&err)
    if !ok || err != nil {
        fputs("FAIL: [\(label)] AppleScript compile error: \(String(describing: err))\n", stderr)
        exit(1)
    }
    passed += 1
    print("  ✓ AppleScript compiles: \(label)")
}

print("==> Running Mail-PDF-Export unit & AppleScript syntax tests...")

// 1) AppleScript template compilation checks (prevents -2741 syntax regressions)
let dummy = MailItemMeta(
    index: 1, messageID: 424242, mailboxName: "INBOX", accountName: "iCloud",
    subject: "Test", senderName: "Test", senderEmail: "test@example.com",
    receivedDate: Date(), attachmentCount: -1
)
let resolver = MailBridge.messageResolverSnippet(for: dummy)

checkAppleScriptCompiles("messageResolverSnippet", resolver)
checkAppleScriptCompiles("fetchRawMessageSource", """
with timeout of 45 seconds
    \(resolver)
    tell application "Mail"
        return source of targetMsg
    end tell
end timeout
""")
checkAppleScriptCompiles("fetchLightweightMessageContent", """
with timeout of 30 seconds
    \(resolver)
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
""")
checkAppleScriptCompiles("fetchAttachmentNames", """
with timeout of 45 seconds
    \(resolver)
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
""")
checkAppleScriptCompiles("saveAttachment", """
with timeout of 60 seconds
    \(resolver)
    tell application "Mail"
        set att to item 1 of (mail attachments of targetMsg)
        save att in (POSIX file "/tmp/test.pdf")
    end tell
    return "OK"
end timeout
""")

// 2) MIME Parser: RFC 2047 subject, CID inline image, RFC 2231 filename*, HTML sanitization
let rawEmail = """
From: Billing <billing@example.com>\r
To: Frank <frank@example.com>\r
Subject: =?UTF-8?Q?Rechnung_M=C3=A4rz?=\r
MIME-Version: 1.0\r
Content-Type: multipart/mixed; boundary="MIX"\r
\r
--MIX\r
Content-Type: multipart/related; boundary="REL"\r
\r
--REL\r
Content-Type: text/html; charset="utf-8"\r
\r
<html><body><script>alert(1)</script ><iframe src="https://evil.example"></iframe ><p>Hello <img src="cid:logo123"></p><a href="https://example.com">Link</a></body></html>\r
--REL\r
Content-Type: image/png; name="logo.png"\r
Content-ID: <logo123>\r
Content-Disposition: inline; filename="logo.png"\r
Content-Transfer-Encoding: base64\r
\r
iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=\r
--REL--\r
--MIX\r
Content-Type: application/pdf\r
Content-Disposition: attachment; filename*=UTF-8''Rechnung%20M%C3%A4rz.pdf\r
Content-Transfer-Encoding: base64\r
\r
JVBERi0xLjQK\r
--MIX\r
Content-Type: application/x-pkcs7-signature; name="smime.p7s"\r
Content-Disposition: attachment; filename="smime.p7s"\r
Content-Transfer-Encoding: base64\r
\r
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\r
--MIX--\r
"""

let doc = MIMEParser.parse(rawSource: rawEmail, fallbackSubject: "Fallback", fallbackSender: "Fallback", fallbackDate: Date())
check(doc.subject == "Rechnung März", "RFC 2047 subject decoding")
check(doc.htmlBody.contains("data:image/png;base64,"), "CID inline image converted to offline data URL")
check(!doc.htmlBody.lowercased().contains("<script"), "HTML sanitizer strips <script>")
check(!doc.htmlBody.lowercased().contains("<iframe"), "HTML sanitizer strips <iframe>")
check(doc.htmlBody.contains("https://example.com"), "HTML sanitizer preserves clickable links")
check(doc.attachments.count == 2, "MIME parser extracts inline & real attachments while skipping smime.p7s")
check(!doc.attachments.contains(where: { $0.filename.lowercased() == "smime.p7s" }), "Detached S/MIME signature smime.p7s is skipped")

let inlineAtts = doc.attachments.filter { $0.isInlineCID }
let realAtts = doc.attachments.filter { !$0.isInlineCID }
check(inlineAtts.count == 1 && inlineAtts[0].filename == "logo.png", "Inline CID image tagged as isInlineCID=true")
check(realAtts.count == 1 && realAtts[0].filename == "Rechnung März.pdf", "RFC 2231 filename* decoded cleanly")
check(String(data: realAtts[0].data, encoding: .ascii) == "%PDF-1.4\n", "Base64 PDF attachment payload decoded")

// 3) Fallback document builder
let fbDoc = MIMEParser.buildFallbackDocument(
    subject: "Huge Mail", from: "a@example.com", to: "b@example.com", cc: "",
    date: Date(), plainBody: "Visit https://example.org/invoice", notice: "Fallback notice"
)
check(fbDoc.htmlBody.contains("Fallback notice") && fbDoc.htmlBody.contains("href=\"https://example.org/invoice\""), "Fallback document linkifies plain text")

// 4) Filename hardening: CRLF, Unicode line separators, NBSP, path traversal, Bidi RLO
let badSubject = "Google Play\r\nDein Abo\u{00A0}fuer\u{2028}Waking Up\u{202E}exe"
let cleanSubject = FileHardening.sanitizeName(badSubject, maxLength: 100)
check(!cleanSubject.contains("\r") && !cleanSubject.contains("\n") && !cleanSubject.contains("\u{00A0}") && !cleanSubject.contains("\u{2028}") && !cleanSubject.contains("\u{202E}"), "FileHardening strips CRLF, NBSP, U+2028, and Bidi RLO")
check(cleanSubject == "Google Play Dein Abo fuer Waking Upexe", "FileHardening normalizes whitespace cleanly")

let traversal = FileHardening.sanitizeName("../../etc/passwd", maxLength: 100)
check(!traversal.contains("..") && !traversal.contains("/"), "FileHardening neutralizes path traversal")

// 5) ExportOptionsConfig backwards-compatible decoding (v2.8 JSON without sourceMode or skipInlineImages)
let v28JSON = #"{"pdfMode":"html_to_pdf","ocrMode":"attachments_only"}"#.data(using: .utf8)!
let decodedOpts = try! JSONDecoder().decode(ExportOptionsConfig.self, from: v28JSON)
check(decodedOpts.sourceMode == .appleMail && decodedOpts.pdfMode == .htmlToPdf && decodedOpts.ocrMode == .attachmentsOnly && decodedOpts.skipInlineImages == true, "ExportOptionsConfig decodes v2.8 config with sourceMode & skipInlineImages defaults")

// 6) PureSwiftZipReader ZIP-Slip path sanitization
check(PureSwiftZipReader.sanitizeArchivePath("../evil.txt") == nil, "ZIP reader rejects leading path traversal (..)")
check(PureSwiftZipReader.sanitizeArchivePath("Accounts/../../etc/passwd") == nil, "ZIP reader rejects nested path traversal")
check(PureSwiftZipReader.sanitizeArchivePath("/etc/passwd") == nil, "ZIP reader rejects absolute archive paths")
check(PureSwiftZipReader.sanitizeArchivePath("./Accounts/Work/message_00001.xml") == "Accounts/Work/message_00001.xml", "ZIP reader normalizes clean relative paths")

// 7) Local .eml & .emlx Folder Importer tests
if let emlFixtureDir = ProcessInfo.processInfo.environment["MPE_TEST_EML_DIR"] {
    let dirURL = URL(fileURLWithPath: emlFixtureDir, isDirectory: true)
    let discovered = EMLFolderImporter.discoverMessageFiles(in: dirURL)
    check(discovered.count == 2, "EMLFolderImporter discovers both .eml and .emlx recursively")
    let loadedEML = try! EMLFolderImporter.loadMessage(from: discovered[0], rootFolderURL: dirURL, index: 1)
    check(loadedEML.meta.subject == "Rechnung März", "EMLFolderImporter decodes RFC 2047 subject")
    check(loadedEML.meta.mailboxName == "Invoices", "EMLFolderImporter derives mailbox name from subfolder")
    let cal = Calendar(identifier: .gregorian)
    check(cal.component(.year, from: loadedEML.meta.receivedDate) == 2025 && cal.component(.month, from: loadedEML.meta.receivedDate) == 3, "EMLFolderImporter parses RFC 5322 Date header")
    check(loadedEML.document.attachments.filter { !$0.isInlineCID }.count == 1, "EMLFolderImporter extracts PDF attachment and skips smime.p7s")

    let loadedEMLX = try! EMLFolderImporter.loadMessage(from: discovered[1], rootFolderURL: dirURL, index: 2)
    check(loadedEMLX.meta.subject == "Apple Mail EMLX Test", "EMLFolderImporter strips .emlx byte-count header & parses message")
}

// 8) Outlook for Mac (.olm) Archive Importer tests (Deflate + Stored ZIP entries, XML, CID image, PDF, smime.p7s)
if let olmFixturePath = ProcessInfo.processInfo.environment["MPE_TEST_OLM_PATH"] {
    let olmURL = URL(fileURLWithPath: olmFixturePath, isDirectory: false)
    let importer = try! OLMArchiveImporter(archiveURL: olmURL)
    check(importer.messageEntries.count == 1, "OLMArchiveImporter discovers Outlook XML email and skips calendar XML")
    let loaded = try! importer.loadMessage(at: 0)
    check(loaded.meta.subject == "Outlook Quartalsbericht Q4", "OLMArchiveImporter parses OPFMessageCopySubject")
    check(loaded.meta.senderName == "Alice Example" && loaded.meta.senderEmail == "alice@example.com", "OLMArchiveImporter parses sender name & email")
    check(loaded.meta.mailboxName == "Inbox" && loaded.meta.accountName == "Work", "OLMArchiveImporter extracts mailbox & account from archive path")
    check(loaded.document.htmlBody.contains("data:image/png;base64,"), "OLMArchiveImporter inlines CID image into offline HTML")
    check(!loaded.document.htmlBody.lowercased().contains("<script"), "OLMArchiveImporter sanitizes <script> in Outlook HTML")
    check(loaded.document.htmlBody.contains("https://example.org/report"), "OLMArchiveImporter preserves clickable links")
    let olmRealAtts = loaded.document.attachments.filter { !$0.isInlineCID }
    let olmInlineAtts = loaded.document.attachments.filter { $0.isInlineCID }
    check(olmInlineAtts.count == 1 && olmInlineAtts[0].filename == "sig_logo.png", "OLMArchiveImporter tags inline CID image")
    check(olmRealAtts.count == 1 && olmRealAtts[0].filename == "Quartalsbericht.pdf", "OLMArchiveImporter extracts PDF attachment and skips smime.p7s")
    check(String(data: olmRealAtts[0].data, encoding: .ascii) == "%PDF-1.7\n", "OLMArchiveImporter inflates Deflate-compressed attachment bytes accurately")
    check(loaded.relativeFolderPath == ["Work", "Inbox"], "OLMArchiveImporter extracts clean relativeFolderPath")
}

// 9) Apple Mail Library Direct Importer tests (IMAP UTF-7, .emlx/.partial.emlx + Attachments/, nested .mbox, Inbox & Sent preset, classic mbox)
check(MailLibraryImporter.decodeIMAPModifiedUTF7("Entw&APw-rfe") == "Entwürfe", "MailLibraryImporter decodes IMAP Modified UTF-7 (Entwürfe)")
check(MailLibraryImporter.decodeIMAPModifiedUTF7("Gel&APY-schte Elemente") == "Gelöschte Elemente", "MailLibraryImporter decodes IMAP Modified UTF-7 (Gelöschte Elemente)")
check(MailLibraryImporter.decodeIMAPModifiedUTF7("A&-B") == "A&B", "MailLibraryImporter decodes IMAP UTF-7 literal ampersand (&-)")
check(MailLibraryImporter.classifyMailboxRole("Posteingang") == .inbox, "MailLibraryImporter classifies German Posteingang as .inbox")
check(MailLibraryImporter.classifyMailboxRole("Sent Messages") == .sent, "MailLibraryImporter classifies Sent Messages as .sent")
check(MailLibraryImporter.classifyMailboxRole("Gelöschte Elemente") == .trash, "MailLibraryImporter classifies German Trash as .trash")

if let mailLibDir = ProcessInfo.processInfo.environment["MPE_TEST_MAILLIB_DIR"] {
    let libURL = URL(fileURLWithPath: mailLibDir, isDirectory: true)
    let access = MailLibraryImporter.checkAccess(at: libURL)
    if case .readable(let effRoot, let verLabel) = access {
        check(verLabel == "V11", "MailLibraryImporter selects highest V<N> directory (V11 over V10)")
        let roots = try! MailLibraryImporter.discoverTree(at: effRoot)
        check(roots.count == 1, "MailLibraryImporter discovers account root under V11")
        check(roots[0].accountName == "owner@firma.de", "MailLibraryImporter infers owner email address for UUID account folder")

        // Default selection must select INBOX + nested Projekte + Sent Messages, and exclude Gelöschte Elemente
        let selectedPairs = roots.flatMap { $0.collectSelectedMessages() }
        check(selectedPairs.count == 3, "MailLibraryImporter Inbox & Sent default selects Inbox, nested subfolder & Sent (excludes Trash)")

        // Find the .partial.emlx message inside INBOX/Projekte and verify external Attachments/42/2/Vertrag.pdf merge
        if let projPair = selectedPairs.first(where: { $0.node.displayName == "Projekte" }) {
            let loadedPartial = try! MailLibraryImporter.loadMessage(node: projPair.node, ref: projPair.ref, allowedRootPath: effRoot.path, index: 1, skipInlineImages: true)
            check(loadedPartial.meta.subject == "Projektvertrag 2026", "MailLibraryImporter parses .partial.emlx subject")
            check(loadedPartial.relativeFolderPath == ["owner@firma.de", "INBOX", "Projekte"], "MailLibraryImporter preserves exact Account/Inbox/Subfolder hierarchy")
            let mergedPDF = loadedPartial.document.attachments.first { $0.filename == "Vertrag.pdf" }
            check(mergedPDF != nil && String(data: mergedPDF!.data, encoding: .ascii) == "%PDF-1.7-EXTERNAL\n", "MailLibraryImporter merges .partial.emlx with sibling Attachments/<id>/ bytes")
            let migratedPDF = loadedPartial.document.attachments.first { $0.filename == "Günther Förg.pdf" }
            check(migratedPDF != nil && String(data: migratedPDF!.data, encoding: .ascii) == "%PDF-1.7-MIGRATED\n", "MailLibraryImporter finds ancestor Data/Attachments/<id>/ & matches diacritic-folded filenames")
            check(loadedPartial.missingLocalAttachments.contains("NotDownloaded.pdf"), "MailLibraryImporter reports un-downloaded IMAP attachment stub cleanly")
            check(!loadedPartial.missingLocalAttachments.contains("image001.jpg"), "MailLibraryImporter suppresses un-downloaded inline signature stub (image001.jpg) when skipInlineImages=true")
        } else {
            check(false, "Expected nested Projekte mailbox under INBOX")
        }
    } else {
        check(false, "Expected readable Mail Library fixture")
    }
}

// 10) Inline signature heuristic, ExportResumeStore & ExportStats separation
check(MIMEParser.isLikelyInlineSignatureImageName("image001.jpg"), "isLikelyInlineSignatureImageName matches Outlook image001.jpg")
check(MIMEParser.isLikelyInlineSignatureImageName("image004.PNG"), "isLikelyInlineSignatureImageName matches image004.PNG")
check(!MIMEParser.isLikelyInlineSignatureImageName("IMG_2615.jpg"), "isLikelyInlineSignatureImageName never skips camera photo IMG_2615.jpg")
check(!MIMEParser.isLikelyInlineSignatureImageName("Rechnung.pdf"), "isLikelyInlineSignatureImageName ignores PDFs")

let resumeTmpDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mpe_resume_\(UUID().uuidString)", isDirectory: true)
try! FileManager.default.createDirectory(at: resumeTmpDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: resumeTmpDir) }
let resumeA = ExportResumeStore(destinationURL: resumeTmpDir)
resumeA.markCompleted("maillib|owner@firma.de/INBOX|emlx:42")
let resumeB = ExportResumeStore(destinationURL: resumeTmpDir)
check(resumeB.contains("maillib|owner@firma.de/INBOX|emlx:42") && !resumeB.contains("maillib|owner@firma.de/INBOX|emlx:99"), "ExportResumeStore persists and reloads completed keys cleanly")

var st = ExportStats()
st.okPdf = 100; st.okAttach = 12; st.ocrCount = 5; st.skippedCount = 50; st.missingLocalCount = 7; st.errCount = 0
check(st.formattedSummary.contains("Skipped: 50") && st.formattedSummary.contains("Not on disk: 7") && st.formattedSummary.contains("Errors: 0"), "ExportStats separates Skipped & Not on disk from real Errors")

if let classicMboxDir = ProcessInfo.processInfo.environment["MPE_TEST_CLASSIC_MBOX"] {
    let mboxURL = URL(fileURLWithPath: classicMboxDir, isDirectory: true)
    let roots = try! MailLibraryImporter.discoverTree(at: mboxURL)
    let pairs = roots.flatMap { $0.collectSelectedMessages() }
    check(pairs.count == 2, "MailLibraryImporter indexes both messages in classic RFC 4155 exported .mbox")
    if pairs.count == 2 {
        let m1 = try! MailLibraryImporter.loadMessage(node: pairs[0].node, ref: pairs[0].ref, allowedRootPath: mboxURL.path, index: 1)
        let m2 = try! MailLibraryImporter.loadMessage(node: pairs[1].node, ref: pairs[1].ref, allowedRootPath: mboxURL.path, index: 2)
        check(m1.meta.subject == "Classic MBOX First" && m2.meta.subject == "Classic MBOX Second", "MailLibraryImporter slices & parses classic mbox messages cleanly")
    }
}

// 11) v3.3 Inline image downscaling, lightweight timeout fallback HTML & Remove Emojis rule
do {
    let w = 2200, h = 1600
    if let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: w,
        pixelsHigh: h,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: w * 4,
        bitsPerPixel: 32
    ), let ptr = rep.bitmapData {
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            ptr[i] = UInt8((i / 4) & 0xFF)
            ptr[i + 1] = UInt8(((i / 4) >> 3) & 0xFF)
            ptr[i + 2] = UInt8(((i / 4) >> 6) & 0xFF)
            ptr[i + 3] = 255
        }
        if let rawTIFF = rep.representation(using: .tiff, properties: [:]) {
            check(rawTIFF.count > 512 * 1024, "Synthetic high-res image fixture exceeds 512 KB threshold")
            let dataURL = MIMEParser.makeInlineImageDataURL(data: rawTIFF, mimeType: "image/tiff", maxPixelDimension: 1200)
            check(dataURL.hasPrefix("data:image/jpeg;base64,"), "makeInlineImageDataURL downscales huge inline image to compact JPEG data URL")
            check(dataURL.utf8.count < rawTIFF.count / 5, "Downscaled inline JPEG data URL is >5x smaller than raw high-res image")
        } else {
            check(false, "Failed to create synthetic TIFF fixture")
        }
    }
}

let hugeB64 = String(repeating: "A", count: 80_000)
let heavyHTML = "<html><body><h1>Gallery Preview</h1><img src=\"data:image/jpeg;base64,\(hugeB64)\"><a href=\"https://example.org/book\">View Book</a></body></html>"
let liteHTML = MIMEParser.buildLightweightFallbackHTML(from: heavyHTML)
check(!liteHTML.contains(hugeB64), "buildLightweightFallbackHTML strips oversized >64 KB inline data: image blobs")
check(liteHTML.contains("https://example.org/book") && liteHTML.contains("Gallery Preview"), "buildLightweightFallbackHTML preserves headings and clickable links")

let emojiCleaned = NamingEngine.stripEmojisAndSpecialSymbols("🔰 La Newsletter — 8½ … „Test“ für Ärzte")
check(!emojiCleaned.contains("🔰") && !emojiCleaned.contains("…") && !emojiCleaned.contains("„"), "stripEmojisAndSpecialSymbols removes emojis, ellipsis & curly quotes")
check(emojiCleaned.contains("La Newsletter - 8") && emojiCleaned.contains("für Ärzte"), "stripEmojisAndSpecialSymbols preserves German umlauts and normal dashes")

print("==> All \(passed) tests passed!")
EOF

# Build realistic .eml/.emlx and Outlook .olm fixtures in TMP_DIR
EML_FIXTURE_DIR="$TMP_DIR/eml_fixture"
mkdir -p "$EML_FIXTURE_DIR/Invoices"
python3 - "$EML_FIXTURE_DIR" "$TMP_DIR/sample.olm" <<'PYEOF'
import os, sys, zipfile, base64

eml_dir, olm_path = sys.argv[1], sys.argv[2]

png_b64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
png_bytes = base64.b64decode(png_b64)
pdf_bytes = b"%PDF-1.7\n"

eml_content = (
    "From: Billing <billing@example.com>\r\n"
    "To: Frank <frank@example.com>\r\n"
    "Date: Thu, 13 Mar 2025 14:22:01 +0100\r\n"
    "Subject: =?UTF-8?Q?Rechnung_M=C3=A4rz?=\r\n"
    "MIME-Version: 1.0\r\n"
    "Content-Type: multipart/mixed; boundary=\"B\"\r\n\r\n"
    "--B\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHello world\r\n"
    "--B\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename=\"Rechnung.pdf\"\r\nContent-Transfer-Encoding: base64\r\n\r\nJVBERi0xLjQK\r\n"
    "--B\r\nContent-Type: application/x-pkcs7-signature\r\nContent-Disposition: attachment; filename=\"smime.p7s\"\r\nContent-Transfer-Encoding: base64\r\n\r\nMIIBIjAN\r\n"
    "--B--\r\n"
)
with open(os.path.join(eml_dir, "Invoices", "01_invoice.eml"), "w", encoding="utf-8") as f:
    f.write(eml_content)

emlx_body = (
    "From: Test <test@example.com>\n"
    "Date: Fri, 14 Mar 2025 10:00:00 +0100\n"
    "Subject: Apple Mail EMLX Test\n"
    "Content-Type: text/plain; charset=utf-8\n\n"
    "Body inside emlx\n"
)
with open(os.path.join(eml_dir, "Invoices", "02_sample.emlx"), "w", encoding="utf-8") as f:
    f.write(f"{len(emlx_body.encode('utf-8'))}\n{emlx_body}<?xml version=\"1.0\"?><plist></plist>")

olm_xml = """<?xml version="1.0" encoding="UTF-8"?>
<emails>
  <email>
    <OPFMessageCopySubject>Outlook Quartalsbericht Q4</OPFMessageCopySubject>
    <OPFMessageCopySenderAddress>
      <emailAddress OPFContactEmailAddressName="Alice Example" OPFContactEmailAddressAddress="alice@example.com"/>
    </OPFMessageCopySenderAddress>
    <OPFMessageCopyToAddresses>
      <emailAddress OPFContactEmailAddressName="Frank" OPFContactEmailAddressAddress="frank@example.com"/>
    </OPFMessageCopyToAddresses>
    <OPFMessageCopyReceivedTime>2026-12-10T09:15:00</OPFMessageCopyReceivedTime>
    <OPFMessageGetHasHTML>1</OPFMessageGetHasHTML>
    <OPFMessageCopyHTMLBody>&lt;html&gt;&lt;body&gt;&lt;script&gt;bad()&lt;/script &gt;&lt;p&gt;See &lt;a href="https://example.org/report"&gt;Report&lt;/a&gt; &lt;img src="cid:sig01"&gt;&lt;/p&gt;&lt;/body&gt;&lt;/html&gt;</OPFMessageCopyHTMLBody>
    <OPFMessageCopyAttachmentList>
      <messageAttachment OPFAttachmentName="sig_logo.png" OPFAttachmentContentType="image/png" OPFAttachmentContentID="sig01" OPFAttachmentURL="Accounts/Work/com.microsoft.__Messages/Inbox/att_logo.png"/>
      <messageAttachment OPFAttachmentName="Quartalsbericht" OPFAttachmentContentExtension="pdf" OPFAttachmentContentType="application/pdf" OPFAttachmentURL="Accounts/Work/com.microsoft.__Messages/Inbox/att_report.pdf"/>
      <messageAttachment OPFAttachmentName="smime.p7s" OPFAttachmentContentType="application/x-pkcs7-signature" OPFAttachmentURL="Accounts/Work/com.microsoft.__Messages/Inbox/smime.p7s"/>
    </OPFMessageCopyAttachmentList>
  </email>
</emails>
"""

with zipfile.ZipFile(olm_path, "w") as zf:
    zf.writestr("Accounts/Work/com.microsoft.__Messages/Inbox/message_00001.xml", olm_xml.encode("utf-8"), compress_type=zipfile.ZIP_DEFLATED)
    zf.writestr("Accounts/Work/com.microsoft.__Messages/Inbox/att_logo.png", png_bytes, compress_type=zipfile.ZIP_STORED)
    zf.writestr("Accounts/Work/com.microsoft.__Messages/Inbox/att_report.pdf", pdf_bytes, compress_type=zipfile.ZIP_DEFLATED)
    zf.writestr("Accounts/Work/com.microsoft.__Messages/Inbox/smime.p7s", b"SIGDATA", compress_type=zipfile.ZIP_DEFLATED)
    zf.writestr("Accounts/Work/com.microsoft.__Calendar/message_00002.xml", b"<calendar/>", compress_type=zipfile.ZIP_DEFLATED)

# Build synthetic Apple Mail Library (V10 + V11) with .emlx, .partial.emlx + Attachments/, nested .mbox, Trash & classic .mbox
maillib_dir = os.path.join(os.path.dirname(olm_path), "mail_library")
acct_uuid = "11111111-2222-3333-4444-555555555555"
os.makedirs(os.path.join(maillib_dir, "V10"), exist_ok=True)
inbox_msgs = os.path.join(maillib_dir, "V11", acct_uuid, "INBOX.mbox", "DATA-UUID", "Data", "0", "Messages")
proj_msgs = os.path.join(maillib_dir, "V11", acct_uuid, "INBOX.mbox", "Projekte.mbox", "DATA-UUID", "Data", "1", "Messages")
proj_atts = os.path.join(maillib_dir, "V11", acct_uuid, "INBOX.mbox", "Projekte.mbox", "DATA-UUID", "Data", "1", "Attachments", "42", "2")
sent_msgs = os.path.join(maillib_dir, "V11", acct_uuid, "Sent Messages.mbox", "DATA-UUID", "Data", "0", "Messages")
trash_msgs = os.path.join(maillib_dir, "V11", acct_uuid, "Gel&APY-schte Elemente.mbox", "DATA-UUID", "Data", "0", "Messages")
for d in [inbox_msgs, proj_msgs, proj_atts, sent_msgs, trash_msgs]:
    os.makedirs(d, exist_ok=True)

def write_emlx(path, raw_text):
    b = raw_text.encode("utf-8")
    with open(path, "wb") as f:
        f.write(f"{len(b)}\n".encode("ascii") + b + b'<?xml version="1.0"?><plist></plist>')

write_emlx(os.path.join(inbox_msgs, "10.emlx"),
    "From: Kunde <kunde@client.de>\r\nTo: Owner <owner@firma.de>\r\nDate: Mon, 01 Dec 2026 09:00:00 +0100\r\nSubject: Posteingang Test\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHallo Inbox\r\n")

write_emlx(os.path.join(sent_msgs, "20.emlx"),
    "From: Owner <owner@firma.de>\r\nTo: Kunde <kunde@client.de>\r\nDate: Tue, 02 Dec 2026 11:00:00 +0100\r\nSubject: Gesendet Test\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHallo Gesendet\r\n")

write_emlx(os.path.join(trash_msgs, "30.emlx"),
    "From: Spam <spam@bad.example>\r\nTo: Owner <owner@firma.de>\r\nDate: Wed, 03 Dec 2026 12:00:00 +0100\r\nSubject: Papierkorb Mail\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nShould be skipped\r\n")

partial_raw = (
    "From: Partner <partner@example.de>\r\n"
    "To: Owner <owner@firma.de>\r\n"
    "Date: Thu, 04 Dec 2026 15:30:00 +0100\r\n"
    "Subject: Projektvertrag 2026\r\n"
    "MIME-Version: 1.0\r\n"
    "Content-Type: multipart/mixed; boundary=\"PB\"\r\n\r\n"
    "--PB\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Anbei der Vertrag.<img src=\"cid:image001.jpg@01D5\"></p>\r\n"
    "--PB\r\nContent-Type: image/jpeg; name=\"image001.jpg\"\r\nContent-ID: <image001.jpg@01D5>\r\nContent-Transfer-Encoding: base64\r\n\r\n\r\n"
    "--PB\r\nContent-Type: application/pdf; name=\"Vertrag.pdf\"\r\nContent-Disposition: attachment; filename=\"Vertrag.pdf\"\r\nContent-Transfer-Encoding: base64\r\n\r\n\r\n"
    "--PB\r\nContent-Type: application/pdf; name=\"=?UTF-8?Q?G=C3=BCnther_F=C3=B6rg.pdf?=\"\r\nContent-Disposition: attachment; filename=\"=?UTF-8?Q?G=C3=BCnther_F=C3=B6rg.pdf?=\"\r\nContent-Transfer-Encoding: base64\r\n\r\n\r\n"
    "--PB\r\nContent-Type: application/pdf; name=\"NotDownloaded.pdf\"\r\nContent-Disposition: attachment; filename=\"NotDownloaded.pdf\"\r\nContent-Transfer-Encoding: base64\r\n\r\n\r\n"
    "--PB--\r\n"
)
write_emlx(os.path.join(proj_msgs, "42.partial.emlx"), partial_raw)
with open(os.path.join(proj_atts, "Vertrag.pdf"), "wb") as f:
    f.write(b"%PDF-1.7-EXTERNAL\n")
migrated_atts = os.path.join(maillib_dir, "V11", acct_uuid, "INBOX.mbox", "Projekte.mbox", "DATA-UUID", "Data", "Attachments", "42", "3")
os.makedirs(migrated_atts, exist_ok=True)
with open(os.path.join(migrated_atts, "Gunther Forg.pdf"), "wb") as f:
    f.write(b"%PDF-1.7-MIGRATED\n")

classic_mbox_bundle = os.path.join(os.path.dirname(olm_path), "ExportedArchive.mbox")
os.makedirs(classic_mbox_bundle, exist_ok=True)
with open(os.path.join(classic_mbox_bundle, "mbox"), "w", encoding="utf-8") as f:
    f.write(
        "From sender1@example.com Mon Dec 01 10:00:00 2026\n"
        "From: Sender One <sender1@example.com>\n"
        "Subject: Classic MBOX First\n"
        "Date: Mon, 01 Dec 2026 10:00:00 +0100\n\n"
        "First message body.\n"
        ">From escaped line.\n\n"
        "From sender2@example.com Tue Dec 02 11:00:00 2026\n"
        "From: Sender Two <sender2@example.com>\n"
        "Subject: Classic MBOX Second\n"
        "Date: Tue, 02 Dec 2026 11:00:00 +0100\n\n"
        "Second message body.\n"
    )
PYEOF

swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/src/ExportOptions.swift" \
  "$ROOT_DIR/src/HTMLToPDFExporter.swift" \
  "$ROOT_DIR/src/LocalMailImporter.swift" \
  "$ROOT_DIR/src/MailLibraryImporter.swift" \
  "$ROOT_DIR/src/NamingEngine.swift" \
  "$ROOT_DIR/src/PDFOCREngine.swift" \
  "$ROOT_DIR/src/MailPDFExport.swift" \
  "$TMP_DIR/main.swift" \
  -o "$TMP_DIR/mpe-tests"

MPE_TEST_EML_DIR="$EML_FIXTURE_DIR" MPE_TEST_OLM_PATH="$TMP_DIR/sample.olm" MPE_TEST_MAILLIB_DIR="$TMP_DIR/mail_library" MPE_TEST_CLASSIC_MBOX="$TMP_DIR/ExportedArchive.mbox" "$TMP_DIR/mpe-tests"
