# Changelog

All notable changes to **Mail-PDF-Export** are documented in this file.

## [3.3] - 2026-12-22

### Improved — Zero-Timeout Heavy-Image Rendering, 2×–3× Faster Parallel OCR & Emoji Cleanup
- **Automatic On-Device Downscaling of Oversized Inline Images (`> 512 KB`):** Gallery/catalog emails with multi-megabyte inline `cid:` or `data:image/` photos now automatically downscale their HTML preview copy to max `1600 px` JPEG via Apple's native `ImageIO` (`CGImageSourceCreateThumbnailAtIndex`) before rendering to A4 PDF — eliminating WebKit XPC timeouts while keeping original exported file attachments 100% untouched in full resolution.
- **Automatic Lightweight Timeout Fallback:** If an extremely large/malformed HTML email still exceeds the 35-second render timeout, `HTMLToPDFExporter` automatically retries with a lightweight fallback HTML (omitting oversized `data:` blobs while preserving headers, text, and clickable links) so 100% of emails produce clean PDFs.
- **Parallel Vision-OCR Queue (2×–3× Faster on Apple Silicon):** Local source exports now run up to 2 hardware-accelerated Vision-OCR jobs concurrently in the background while the main worker continues rendering subsequent emails, safely draining in-flight OCR jobs before completion and preserving exact email timestamps on every OCR'd PDF.
- **New File Naming Rule — `Remove Emojis & Symbols`:** Optional Transnomino-style rule that strips emojis (`🔰`), ellipses (`…`), curly quotes, and non-ASCII symbols for Windows/NAS/archive compatibility while preserving German umlauts and European letters.

## [3.2.1] - 2026-12-19

### Fixed
- **Crash Fix (`EXC_BAD_ACCESS` in `-[NSConcretePrintOperation _finishModalOperation]`):** Fixed a rare use-after-free crash during multi-hour exports of tens of thousands of emails when a single huge HTML email exceeded the 18-second PDF print timeout while `NSConcretePrintOperation` was still finishing on its background thread. `SingleRenderJob` now holds a balanced `Unmanaged.passRetained` reference across the `unsafe_unretained` `NSPrintOperation` delegate callback and defers `WKWebView` / `NSWindow` teardown until `printOperationDidRun` safely completes on the main thread.
- **More Generous Print Timeout for Huge Emails:** Increased the HTML-to-PDF render timeout from `18s` to `35s` (40s semaphore) with thread-safe error handoff (`NSLock` result box) so massive multi-page newsletters finish cleanly without timing out.

## [3.2] - 2026-12-18

### Improved — Massive-Archive Reliability (140,000+ Emails) & Attachment Discovery
- **Crash-Safe Resume (`Skip already-exported emails` via `_export_resume.txt`):** Local exports (Apple Mail Library, `.eml`/`.emlx` folders, and `.olm` archives) now record every exported message key in `_export_resume.txt` inside the destination folder. Stopping an export after 3,000 or 80,000 emails and restarting resumes at full speed right at the next message — with zero duplicate PDFs.
- **Multi-Level `Attachments/` Discovery & 4-Stage Tolerant Filename Matching:** For `.partial.emlx` messages, the importer now searches both sibling `Attachments/<id>/` and ancestor `Data/Attachments/<id>/` / `<MBOX-UUID>/Attachments/<id>/` directories (covering migrated Apple Mail libraries) and pairs filenames across NFC/NFD normalization, sanitized names, diacritic-folded names, and unique same-extension fallbacks.
- **Ignore Un-Downloaded Inline Signature Stubs (`image001.jpg`, `image002.png` …):** Detects `cid:` references even for un-downloaded `.partial.emlx` image stubs and skips auto-generated Outlook/Apple Mail inline signature images (`image001.jpg`, etc.) when *Skip inline signature images* is enabled (while never skipping real camera photos like `IMG_2615.jpg`).
- **Separate `Not on disk` Reporting vs. Real `Errors`:** Un-downloaded IMAP attachments on backup drives (caused by Apple Mail's *"Download Attachments: Recent"* setting) are now tracked cleanly under `Not on disk:` and saved to `missing_local_attachments_YYYY-MM-DD_HH-mm-ss.txt` instead of inflating the real `Errors:` counter.
- **UI Log Memory Cap (~2,000 Lines):** Automatically trims the oldest lines from the in-window activity log while keeping full reports on disk, ensuring constant RAM usage and smooth responsiveness over 140,000+ email exports.

## [3.1] - 2026-12-18

### Added — Direct Apple Mail Library Import (`~/Library/Mail` & `.mbox`) & Folder Structure Preservation
- **Apple Mail Library Direct Import (`~/Library/Mail` / `.mbox` — 100% Read-Only):** New `Mail source` mode that reads Apple Mail's on-disk storage (`~/Library/Mail/V*`) or exported `.mbox` folders directly at full SSD speed — no Apple Mail app, no AppleScript, and zero `-1712` / `-10000` errors.
- **Interactive Mailbox & Subfolder Picker (`Choose Mailboxes…`):** Tree view of all accounts, mailboxes, and nested `.mbox` subfolders with message counts, IMAP Modified UTF-7 umlaut decoding (e.g. `Entwürfe`, `Gelöschte Elemente`), and one-click presets including **Inbox & Sent (+ Subfolders)** (default), **All (No Trash/Junk)**, **All**, and **None**.
- **Full `.partial.emlx` + External `Attachments/` Assembly & Classic `.mbox` Support:** Automatically pairs Apple Mail's `.partial.emlx` files with sibling `Attachments/<id>/` files (including inline `cid:` images and PDF/Office attachments), cleanly reports any IMAP attachments not downloaded locally, and also reads classic RFC 4155 `mbox` files exported via *Mailbox → Export Mailbox…*.
- **Preserve Original Folder Structure:** New option (`Preserve original folder structure`, enabled by default for local sources) mirrors the exact Inbox/Sent/subfolder tree into the PDF destination folder (works across Apple Mail Library, `.eml`/`.emlx` folders, and Outlook `.olm` archives, and optionally combines with ISO-8601 date subfolders).
- **Direct Folder / `.olm` / `.mbox` Handoff (`application(_:open:)`):** Drag any `.eml` folder, `.mbox` bundle, or `.olm` archive onto `Mail-PDF-Export.app` (or open directly from companion tools like `Outlook-Graph-Export`) to load it immediately.
- **Full Disk Access Detection & 1-Click Helper:** Detects macOS TCC permission for `~/Library/Mail` and offers a direct button to *System Settings → Privacy & Security → Full Disk Access*.

## [3.0] - 2026-12-17

### Added — Multi-Client Support (Apple Mail + Outlook for Mac `.olm` + `.eml` / `.emlx`)
- **Mail Source Selector (`Apple Mail` | `.eml / .emlx Folder` | `Outlook for Mac Archive (.olm)`):** Available directly in the main window and under `Workflow → Mail Source` (with `Cmd+Shift+O` to pick the source folder or `.olm` archive). Works with **New Outlook for Mac**, **Legacy Outlook**, **Thunderbird**, and any standard RFC 5322 `.eml`/`.emlx` export — without needing Apple Mail or Accessibility / Device Control permissions.
- **Native Pure-Swift ZIP / ZIP64 Reader (`src/LocalMailImporter.swift`):** Uses Apple's built-in `Compression` framework for random-access streaming reads of multi-gigabyte `.olm` archives (including ZIP64 > 4 GB) with zero shell execution (`/bin/sh`), zero temporary disk extraction, ZIP-Slip path-traversal protection, and a 256 MB per-entry ZIP-bomb cap.
- **Microsoft Outlook for Mac `.olm` XML & Embedded `.eml` Importer:** Streams Outlook `message_*.xml` entries via XXE-hardened `XMLParser`, resolves inline `cid:` images into offline HTML PDFs, extracts all attachments directly, filters out `smime.p7s` / `signature.asc` signatures, and preserves mailbox/account metadata.
- **Recursive `.eml` & `.emlx` Folder Importer:** Recursively scans folders (with symlink containment checks), strips Apple Mail `.emlx` byte-count headers, parses RFC 5322 `Date` headers, and feeds every message through the full HTML-to-PDF, Vision OCR, ISO-8601 Date Subfolder, and Transnomino-style File Naming pipeline.
- **Live Naming Preview for Local Sources:** The File Naming editor (`Cmd+N`) now loads real sample emails from the selected `.eml` folder or `.olm` archive when in local source mode.

## [2.9.2] - 2026-12-17

### Fixed & Improved
- **Fix `-10000` Errors on Fallback Attachments:** Removed the hidden dot-prefixed temporary staging filename (`.mpe_stage_...`) when Apple Mail saves fallback attachments — Apple Mail's sandbox rejects dot-prefixed targets with error `-10000`. Fallback attachments now save directly to the clean destination filename first (with a non-dot `mpe_stage_...` retry fallback).
- **Skip Detached S/MIME & PGP Signatures (`smime.p7s` / `signature.asc`):** Filtered out `application/x-pkcs7-signature`, `application/pkcs7-signature`, `application/pgp-signature`, `smime.p7s`, and `signature.asc` before attachment extraction so signed emails (e.g. DHL Paket) no longer export hundreds of useless `.p7s` signature files.
- **2×–3× Faster Timeout Recovery on Slow/Uncached Emails:** Replaced the overlapping `45s` → `75s` retry on `source of targetMsg` with a single clean `65s` timeout, preventing a second queued `source` call from stalling Apple Mail's scripting thread for 5+ minutes per slow email.
- **Immediate Selection Count on Export Start:** Displays the total selected email count right away (`Reading metadata for N emails from Apple Mail…`) before snapshotting metadata.
- **Security Hardening (CodeQL Verified — 0 Alerts):** Hardened HTML tag filtering against spaced closing tags (`</script >`, `</iframe >`, `</object >`) and added strict path standardization & home/`/Volumes` containment validation when loading `target_folder.txt`.

## [2.9.1] - 2026-12-17

### Fixed
- **AppleScript Syntax Hotfix (`-2741`):** Fixed a syntax error in `messageResolverSnippet` introduced in `v2.9` (`Expected end of line but found number. (-2741)`) by moving the O(1) `SelBuf` script buffer to the top level and using Apple Mail's valid `first message of mailbox ... whose id is ...` lookup syntax. Verified all generated AppleScript templates with `NSAppleScript.compileAndReturnError`.

## [2.9] - 2026-12-17

### Fixed & Improved (Large-Batch Reliability for 6,000+ Emails)
- **Direct Pure-Swift MIME Attachment Extraction (eliminates `-10000` errors):** In HTML-to-PDF mode, attachments (including RFC 2231 `filename*` and RFC 2047 names) are now decoded and written directly from the already-fetched RFC 5322 / MIME source via native `FileManager` — completely avoiding Apple Mail's per-process sandbox extension exhaustion (`-10000`) after ~1,500+ saved attachments. Undownloaded `.partial.emlx` IMAP parts automatically fall back to Apple Mail via a single staging folder with retry.
- **Timeout, Retry & Text Fallback (eliminates `-1712` AppleEvent timeouts):** Raw MIME source fetching now uses explicit timeouts with automatic retry (`45s` → `75s`) and falls back gracefully to lightweight Apple Mail text content + headers (`30s`) when huge/uncached MIME sources time out, producing a clean searchable PDF instead of losing the email.
- **Much Faster Batch Startup & Lookup:** Optimized `fetchSelectedMessages` with O(1) AppleScript list buffering, cached mailbox/account resolution, and lazy attachment inspection (removing upfront per-email MIME scanning that delayed 6,000-email batches by ~14 minutes). Message resolution now uses direct O(1) `message id` lookup before falling back to selection scanning.
- **Filename Sanitization Hardening (CRLF & Unicode Whitespace):** Fixed a Swift grapheme-cluster edge case where `"\r\n"` in multi-line subjects bypassed `Character`-based sanitization and created literal line breaks in filenames. All line breaks (`CR`, `LF`, `NEL`, `U+2028`, `U+2029`) and Unicode spaces (including `NBSP U+00A0`) are now normalized at the `UnicodeScalar` level.
- **Optional Inline Signature Image Filtering:** Added a `Skip inline signature images (cid:) as separate attachments` option (enabled by default in HTML-to-PDF mode) so embedded social icons and logos already rendered inside the HTML PDF aren't exported as cluttered duplicate image files.
- **Detailed Error Logging & Automatic Error Report:** Every error log line now includes the email's date and subject, and whenever errors occur, a concise `export_errors_YYYY-MM-DD_HH-mm-ss.txt` summary is written automatically to the destination folder.
- **Memory Hygiene:** Added per-email and per-OCR-page `autoreleasepool` scopes and a cached log timestamp formatter for stable memory usage over multi-hour exports.

## [2.8] - 2026-12-15

### Added
- **HTML-to-PDF Export Mode:** Direct RFC 5322 / MIME parsing from Apple Mail with isolated, JavaScript-free `WKWebView` A4 PDF rendering and preserved clickable hyperlinks (`<a href>`), running without Accessibility / Device Control permission.
- **On-Device Apple Vision OCR:** Optional searchable PDF text layer generation (German & English) for Mail PDFs, PDF attachments, or both, while preserving vector sharpness and clickable links.
- **Automatic ISO-8601 Date Subfolders:** Flexible subfolder layouts (`Year / Month / KW`, `Year / Month`, `Year / KW`, `Month / KW`, `Year`, `Month`, `KW`).
- **Transnomino-Style File Naming:** Placeholder templates, sequential renaming rules (Regex Find & Replace, Prefix/Suffix, Case, Numbering, Trim, ASCII/Diacritics, Space Replacement), presets, and live Mail preview.
- **Reproducible Build & Release Pipeline:** Added `build.sh` for Universal Binary (`arm64` + `x86_64`) builds and GitHub Actions release automation.

### Security
- Hardened HTML sanitization (`<script>`, `<iframe>`, `<object>`, `<embed>` stripped, JS disabled, non-persistent data store, external navigation blocked).
- Zero shell execution inside the app; sanitized filenames against path traversal and Unicode Bidi spoofing (`U+202E`).
- Owner-only (`0700`/`0600`) config storage and clipboard backup/restore.
