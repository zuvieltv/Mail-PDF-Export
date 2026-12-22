# Mail-PDF-Export

Native macOS app (Universal Binary for Apple Silicon & Intel, macOS 13.0+) for exporting emails and attachments from **Apple Mail**, **Microsoft Outlook for Mac (`.olm` archives & `.eml` drag-and-drop)**, and **Thunderbird / `.eml` folders** as clean, organized PDFs — featuring Transnomino-style **File Naming**, automatic **Date Subfolders** (*Year / Month / KW*), **HTML-to-PDF** export (preserving clickable hyperlinks), and optional on-device **Apple Vision OCR** for searchable PDFs.

**100% local & offline** — zero cloud services, zero telemetry, zero third-party dependencies, zero shell execution.

---

## Download

Download the latest ready-to-use macOS app (`Mail-PDF-Export.zip` + `Mail-PDF-Export.zip.sha256`) from **[GitHub Releases](https://github.com/zuvieltv/Mail-PDF-Export/releases/latest)**.

---

## 1. Installation on a Mac

1. **Verify Integrity (recommended):**
   In Terminal inside your download folder (both `Mail-PDF-Export.zip` and `Mail-PDF-Export.zip.sha256` must be in the same folder):
   ```bash
   shasum -a 256 -c Mail-PDF-Export.zip.sha256
   ```
   Expected output: `Mail-PDF-Export.zip: OK`

2. **Extract & Move to `/Applications`:**
   - Double-click `Mail-PDF-Export.zip` to extract it.
   - Move `Mail-PDF-Export.app` into **`/Applications`** (protects the app bundle from modification by standard user processes).

3. **One-Time macOS Permissions on First Launch:**
   - Because the free GitHub release is ad-hoc signed (not Apple-notarized), right-click `Mail-PDF-Export.app` → **Open** on first launch. If macOS blocks it, open **System Settings → Privacy & Security**, scroll to the bottom, and click **Open Anyway**.
   - **Allow Automation:** When prompted on first run, allow **Mail-PDF-Export** to control **Mail** and **System Events** (*System Settings → Privacy & Security → Automation*).
   - **Enable Device Control / Accessibility (only needed for *Apple Mail Native Print* mode — not needed for *HTML-to-PDF* mode!):**
     - **macOS 27+ (GoldenGate):** *System Settings → Privacy & Security → Device Control and Data Access* (German macOS: *Gerätesteuerung und Datenzugriff*) → click **`+`**, select `/Applications/Mail-PDF-Export.app`, and enable the toggle.
     - **macOS 13–26:** *System Settings → Privacy & Security → Accessibility* → click **`+`**, add `/Applications/Mail-PDF-Export.app`, and enable the toggle.
     - *(Tip after updating the app: remove the old entry with `−` and re-add the new version with `+`.)*

---

## 2. Usage & Features

- **Mail Source (`Mail source` selector or `Workflow → Mail Source` / `Cmd+Shift+O`):**
  - **Apple Mail (selected emails):** Export currently selected messages directly from Apple Mail.
  - **Apple Mail Library (`~/Library/Mail` / `.mbox` — direct):** Reads Apple Mail's on-disk library (`~/Library/Mail/V*`) or exported `.mbox` bundles directly in strict read-only mode — without launching Apple Mail or AppleScript (zero `-1712`/`-10000` errors). Includes a **Choose Mailboxes…** picker with *Inbox & Sent (+ Subfolders)* preset, automatic `.partial.emlx` + `Attachments/<id>/` merging, IMAP UTF-7 umlaut decoding, and 1:1 folder structure preservation. *(Reading `~/Library/Mail` directly requires one-time Full Disk Access in macOS System Settings; exported `.mbox` folders work without it.)*
  - **Folder with `.eml` / `.emlx` files (Outlook / Thunderbird):** Drag emails out of **New Outlook for Mac**, **Legacy Outlook**, or **Thunderbird** into any folder and convert the entire folder tree offline at full SSD speed — no Apple Mail or Device Control permissions required.
  - **Outlook for Mac Archive (`.olm`):** Export your mailbox or folders in Outlook for Mac (*File → Export → `.olm`*) and open the `.olm` archive directly. Uses a native Pure-Swift random-access ZIP/ZIP64 reader (zero temp extraction, handles >4 GB archives) to render Outlook XML messages & inline `cid:` images as clickable PDFs and extract all real attachments.
- **Preserve Original Folder Structure:** Automatically mirrors the source mailbox hierarchy (e.g. `Account/INBOX/Subfolder/` and `Account/Sent Messages/`) into the destination folder for Apple Mail Library, `.eml` folders, and `.olm` archives (can be combined with ISO-8601 date subfolders).
- **Skip Already-Exported Emails (Resume):** Tracks exported messages in `_export_resume.txt` inside the destination folder so multi-hour exports of 100,000+ emails can be stopped and resumed seamlessly without duplicate PDFs. Un-downloaded IMAP attachment stubs on backup drives are reported separately under `Not on disk:` (`missing_local_attachments_….txt`) rather than inflating real export errors.
- **Readme / Help (`Cmd+?`):** Opens the built-in Quick-Start Guide directly inside the app.
- **Destination Folder (`Choose Folder…` / `Cmd+O`):** Set or change your export folder before starting. Saved automatically under `~/Library/Application Support/Mail-PDF-Export/target_folder.txt`.
- **PDF Export Mode (`PDF export mode` selector or `Workflow → PDF Export Mode`):**
  - **Apple Mail Native Print (default):** Exports via Apple Mail's built-in *Export as PDF…* print engine.
  - **HTML-to-PDF (clickable links):** Reads the email's full RFC 5322 / MIME source directly from Apple Mail, decodes headers, `text/html` (or auto-linkified `text/plain`), inline `cid:` images, and file attachments (pure Swift, bypassing Apple Mail's sandbox attachment limit on multi-thousand-email batches), and renders a paginated A4 vector PDF offline via an isolated, JavaScript-free `WKWebView`. All `<a href="...">` hyperlinks stay clickable, automatically retries/falls back on slow or huge IMAP messages, runs fast in the background, and does **not** require Device Control / Accessibility permission.
- **Skip Inline Signature Images (`cid:`):** Optional toggle (enabled by default in HTML-to-PDF mode) to avoid exporting embedded newsletter/signature icons (`logo.png`, social icons) as separate attachment files when they are already rendered inside the email PDF.
- **Automatic Error Report:** If any errors occur during a large batch, a concise `export_errors_YYYY-MM-DD_HH-mm-ss.txt` report with each affected email's date and subject is automatically saved in the destination folder.
- **Integrated PDF OCR (`PDF OCR` selector or `Workflow → PDF OCR`):**
  - **Off** (default)
  - **Mail PDFs & PDF Attachments**
  - **Mail PDFs only**
  - **PDF Attachments only**
  Uses Apple's native on-device **Vision** framework (German & English, hardware-accelerated with parallel background OCR on Apple Silicon) to embed an invisible, Spotlight-searchable text layer into scanned PDFs and image-based emails — while preserving original vector sharpness and every clickable PDF link annotation. Pages that already contain complete selectable text are left untouched.
- **Automatic Date Subfolders (`Date subfolders` selector, `Workflow → Date Subfolders`, or inside `File Naming & Subfolders…`):**
  Organizes exported Mail PDFs and attachments automatically using ISO-8601 calendar weeks (`KW01`–`KW53`):
  `Off`, `Year / Month / KW` (`2026/12/KW51/`), `Year / Month` (`2026/12/`), `Year / KW` (`2026/KW51/`), `Month / KW` (`2026-12/KW51/`), `Year only`, `Month only`, `KW only`.
- **File Naming & Subfolders (`Workflow → File Naming & Subfolders…` / `Cmd+N` — Transnomino-Style):**
  Base templates with clickable placeholders (`{date}`, `{time}`, `{subject}`, `{sender}`, `{sender_email}`, `{index}`, `{type}`, `{attachment}`, `{mailbox}`, `{num}`, etc.), sequential renaming rules (Find & Replace with Regex, Prefix/Suffix, Change Case, Numbering, Trim/Max Length, Diacritics/ASCII, Replace Spaces), presets, and live preview (including real emails from Apple Mail).
- **Workflow Controls:**
  - **Start Export (`Cmd+R`)**, **Pause / Resume (`Cmd+P`)**, **Stop (`Cmd+.`)**, **Quit (`Cmd+Q`)**.

---

## 3. Build from Source

Requires macOS with Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/zuvieltv/Mail-PDF-Export.git
cd Mail-PDF-Export
./build.sh
```

The script compiles a Universal Binary (`arm64` + `x86_64`), packages `build/Mail-PDF-Export.app`, ad-hoc signs it, and creates `build/Mail-PDF-Export.zip` along with `build/Mail-PDF-Export.zip.sha256`.

---

## 4. Security & Privacy

- **100% Local & Offline:** No cloud OCR, no external servers, no telemetry, no third-party libraries, no background daemon. Both HTML-to-PDF rendering and Vision OCR run strictly on-device.
- **Hardened HTML-to-PDF Rendering:** Strips `<script>`, `<iframe>`, `<object>`, and `<embed>` tags, disables JavaScript (`allowsContentJavaScript = false`), uses a non-persistent `WKWebsiteDataStore`, and blocks external navigation/redirects.
- **Zero Shell Execution:** All filesystem operations, subfolder creation, permissions, OCR, and file timestamps use native macOS APIs (zero `/bin/sh` invocations).
- **Minimal `Info.plist`:** Declares only `NSAppleEventsUsageDescription`.
- **Input & Path Hardening:** Every final filename is sanitized against path traversal (`..`), control characters, and Unicode Bidi spoofing (`U+202E`). Subfolder targets are verified to stay strictly inside the destination folder. Attachments are saved passively and never executed.
- **Protected Settings & Clipboard Safety:** Config files use `0700`/`0600` owner-only permissions. Existing clipboard contents are backed up before export and restored afterward.
- **Auditable Source Code:** Full Swift source code is in `src/` (`main.swift`, `MailPDFExport.swift`, `NamingEngine.swift`, `ExportOptions.swift`, `HTMLToPDFExporter.swift`, `LocalMailImporter.swift`, `PDFOCREngine.swift`).

### Optional for IT Teams: Official Apple Signing & Notarization
```bash
SIGN_IDENTITY="Developer ID Application: <NAME (TEAMID)>" ./build.sh
xcrun notarytool submit build/Mail-PDF-Export.zip --keychain-profile "<PROFILE>" --wait
xcrun stapler staple build/Mail-PDF-Export.app
```

---

## Support

**Mail-PDF-Export** is free, open-source, and 100% local. If it saved you time exporting your emails, you can support further development on **[Ko-fi](https://ko-fi.com/zuvieltv)**.

---

## License

Released under the [MIT License](LICENSE).
