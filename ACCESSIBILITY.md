# Accessibility Statement

**Mail-PDF-Export** is built with standard native macOS **AppKit (Cocoa)** controls so that system-wide macOS accessibility features work naturally out of the box.

## Accessibility Features

- **Native macOS UI Controls:** Buttons, pop-up menus, checkboxes, tables, text fields, and scroll views use standard AppKit components compatible with **VoiceOver**, **Full Keyboard Access**, **Increase Contrast**, and **Light / Dark Appearance**.
- **Full Keyboard Navigation & Shortcuts:** All core actions are reachable via keyboard shortcuts and the standard macOS menu bar:
  - Choose Destination Folder: `Cmd+O`
  - File Naming & Subfolders Editor: `Cmd+N`
  - Start Export: `Cmd+R`
  - Pause / Resume Export: `Cmd+P`
  - Stop Export: `Cmd+.`
  - Readme / Help: `Cmd+?`
  - Quit: `Cmd+Q`
- **Searchable Output PDFs:** Built-in on-device **Apple Vision OCR** can add an invisible searchable text layer to scanned PDFs and image-based attachments, improving screen-reader and Spotlight accessibility of archived documents.

## Supported Environments

- macOS 13.0 (Ventura) and later on Apple Silicon (`arm64`) and Intel (`x86_64`).

## Known Limitations

- The *Apple Mail Native Print* mode relies on macOS Accessibility / Device Control UI automation to drive Apple Mail's native Save dialog; users who prefer a background workflow without UI automation can select **HTML-to-PDF (clickable links)** mode instead.

## Reporting Accessibility Barriers

If you encounter any accessibility barrier in Mail-PDF-Export, please open an issue on GitHub with details about your macOS version, assistive technology, and the screen or action affected:

- https://github.com/zuvieltv/Mail-PDF-Export/issues
