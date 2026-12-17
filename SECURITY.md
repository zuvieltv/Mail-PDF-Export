# Security Policy

## Supported Versions

Security fixes are provided for the latest minor/patch release of **Mail-PDF-Export**:

| Version | Supported |
| ------- | --------- |
| 3.0.x   | Yes       |
| 2.9.x   | Yes       |
| < 2.9   | No        |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report vulnerabilities privately via GitHub's built-in **Private Vulnerability Reporting**:

- https://github.com/zuvieltv/Mail-PDF-Export/security/advisories/new

Please include:
- A description of the issue and potential impact
- Steps to reproduce (e.g., a sanitized `.eml` sample if related to MIME/HTML parsing or filename handling)
- Your macOS version and Mail-PDF-Export version

## Security Architecture Summary

Mail-PDF-Export is designed to run **100% locally and offline**:
- Zero external network requests, zero telemetry, zero third-party dependencies, and zero shell invocations (`/bin/sh`).
- Hardened offline HTML-to-PDF rendering via an isolated, JavaScript-disabled `WKWebView` with a strict offline Content Security Policy (`default-src 'none'`) and stripped active tags (`<script>`, `<iframe>`, `<object>`, `<embed>`).
- Unicode-scalar filename hardening against path traversal (`..`), control characters, CRLF/line-separator injection, and Unicode Bidi spoofing (`U+202E`).
- Per-user config files stored with `0700`/`0600` permissions.
- Every GitHub Release includes a `Mail-PDF-Export.zip.sha256` checksum so users can verify download integrity before installation.
