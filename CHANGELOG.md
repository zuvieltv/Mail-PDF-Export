# Changelog

All notable changes to **Mail-PDF-Export** are documented in this file.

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
