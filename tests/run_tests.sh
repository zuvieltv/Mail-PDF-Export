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

// 5) ExportOptionsConfig backwards-compatible decoding (v2.8 JSON without skipInlineImages)
let v28JSON = #"{"pdfMode":"html_to_pdf","ocrMode":"attachments_only"}"#.data(using: .utf8)!
let decodedOpts = try! JSONDecoder().decode(ExportOptionsConfig.self, from: v28JSON)
check(decodedOpts.pdfMode == .htmlToPdf && decodedOpts.ocrMode == .attachmentsOnly && decodedOpts.skipInlineImages == true, "ExportOptionsConfig decodes v2.8 config with skipInlineImages default")

print("==> All \(passed) tests passed!")
EOF

swiftc \
  -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/src/ExportOptions.swift" \
  "$ROOT_DIR/src/HTMLToPDFExporter.swift" \
  "$ROOT_DIR/src/NamingEngine.swift" \
  "$ROOT_DIR/src/PDFOCREngine.swift" \
  "$ROOT_DIR/src/MailPDFExport.swift" \
  "$TMP_DIR/main.swift" \
  -o "$TMP_DIR/mpe-tests"

"$TMP_DIR/mpe-tests"
