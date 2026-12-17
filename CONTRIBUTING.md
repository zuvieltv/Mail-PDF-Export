# Contributing to Mail-PDF-Export

Thank you for your interest in contributing to **Mail-PDF-Export**! Contributions of bug reports, feature suggestions, documentation improvements, and pull requests are welcome.

## Core Design Principles

Before submitting changes, please keep the project's core principles in mind:

1. **100% Local & Offline:** No external network calls, no cloud APIs, no telemetry, and no background daemons.
2. **Zero Third-Party Dependencies:** Pure Swift using built-in macOS frameworks (`Cocoa`, `WebKit`, `PDFKit`, `Vision`, `CoreText`, `ApplicationServices`).
3. **Zero Shell Execution in the App:** All file operations, directory creation, and timestamps must use native macOS APIs (never `/bin/sh`).
4. **Hardened Input & Security:** Keep HTML rendering JavaScript-free with the offline CSP, and sanitize filenames at the `UnicodeScalar` level.

## Local Development Setup

Requires macOS 13.0+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/zuvieltv/Mail-PDF-Export.git
cd Mail-PDF-Export
```

### Run Tests (Unit Tests + AppleScript Syntax Checks)

```bash
./tests/run_tests.sh
```

### Build Universal Binary (`arm64` + `x86_64`)

```bash
./build.sh
```

This creates `build/Mail-PDF-Export.app`, `build/Mail-PDF-Export.zip`, and `build/Mail-PDF-Export.zip.sha256`.

## Reporting Bugs or Suggesting Features

- **Bugs:** Use the [Bug Report template](https://github.com/zuvieltv/Mail-PDF-Export/issues/new?template=bug_report.yml) and include your macOS version, Mail-PDF-Export version, export mode, and any sanitized error log lines (remove personal email addresses or private subjects before posting).
- **Features:** Use the [Feature Request template](https://github.com/zuvieltv/Mail-PDF-Export/issues/new?template=feature_request.yml).
- **Security Issues:** Please report privately via [SECURITY.md](SECURITY.md) rather than opening a public issue.

## Pull Request Process

1. Fork the repository and create a descriptive feature or fix branch from `main`.
2. Keep changes focused and clean.
3. Add or update unit tests in `tests/run_tests.sh` when changing MIME parsing, filename sanitization, AppleScript templates, or config persistence.
4. Run both `./tests/run_tests.sh` and `./build.sh` locally and verify both pass without errors.
5. Open a pull request against `main` using the PR template and ensure all GitHub Actions checks (**CI Build & Tests** and **CodeQL**) pass.

## Code of Conduct

Please note that this project follows the [Code of Conduct](CODE_OF_CONDUCT.md). By participating, you are expected to uphold it.
