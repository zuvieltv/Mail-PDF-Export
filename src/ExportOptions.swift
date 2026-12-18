import Foundation

// MARK: - Mail Source, PDF Export Mode & Integrated OCR Options

enum MailSourceMode: String, Codable, CaseIterable {
    case appleMail = "apple_mail"
    case appleMailLibrary = "apple_mail_library"
    case emlFolder = "eml_folder"
    case olmArchive = "olm_archive"

    var displayName: String {
        switch self {
        case .appleMail: return "Apple Mail (selected emails)"
        case .appleMailLibrary: return "Apple Mail Library (~/Library/Mail / .mbox — direct)"
        case .emlFolder: return "Folder with .eml / .emlx files (Outlook / Thunderbird)"
        case .olmArchive: return "Outlook for Mac Archive (.olm)"
        }
    }

    var isLocalFileSource: Bool {
        self != .appleMail
    }
}

enum PDFExportMode: String, Codable, CaseIterable {
    case appleMailNative = "apple_mail_native"
    case htmlToPdf = "html_to_pdf"

    var displayName: String {
        switch self {
        case .appleMailNative: return "Apple Mail Native Print"
        case .htmlToPdf: return "HTML-to-PDF (clickable links)"
        }
    }
}

enum PDFOCRMode: String, Codable, CaseIterable {
    case off = "off"
    case mailAndAttachments = "mail_and_attachments"
    case mailOnly = "mail_only"
    case attachmentsOnly = "attachments_only"

    var displayName: String {
        switch self {
        case .off: return "Off"
        case .mailAndAttachments: return "Mail PDFs & PDF Attachments"
        case .mailOnly: return "Mail PDFs only"
        case .attachmentsOnly: return "PDF Attachments only"
        }
    }

    var appliesToMail: Bool {
        self == .mailAndAttachments || self == .mailOnly
    }

    var appliesToAttachments: Bool {
        self == .mailAndAttachments || self == .attachmentsOnly
    }
}

struct ExportOptionsConfig: Codable, Equatable {
    var sourceMode: MailSourceMode = .appleMail
    var pdfMode: PDFExportMode = .appleMailNative
    var ocrMode: PDFOCRMode = .off
    var skipInlineImages: Bool = true
    var preserveSourceFolderStructure: Bool = true
    var skipAlreadyExported: Bool = true

    static let defaultOptions = ExportOptionsConfig(
        sourceMode: .appleMail,
        pdfMode: .appleMailNative,
        ocrMode: .off,
        skipInlineImages: true,
        preserveSourceFolderStructure: true,
        skipAlreadyExported: true
    )

    enum CodingKeys: String, CodingKey {
        case sourceMode, pdfMode, ocrMode, skipInlineImages, preserveSourceFolderStructure, skipAlreadyExported
    }

    init(
        sourceMode: MailSourceMode = .appleMail,
        pdfMode: PDFExportMode = .appleMailNative,
        ocrMode: PDFOCRMode = .off,
        skipInlineImages: Bool = true,
        preserveSourceFolderStructure: Bool = true,
        skipAlreadyExported: Bool = true
    ) {
        self.sourceMode = sourceMode
        self.pdfMode = pdfMode
        self.ocrMode = ocrMode
        self.skipInlineImages = skipInlineImages
        self.preserveSourceFolderStructure = preserveSourceFolderStructure
        self.skipAlreadyExported = skipAlreadyExported
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceMode = (try? c.decode(MailSourceMode.self, forKey: .sourceMode)) ?? .appleMail
        pdfMode = (try? c.decode(PDFExportMode.self, forKey: .pdfMode)) ?? .appleMailNative
        ocrMode = (try? c.decode(PDFOCRMode.self, forKey: .ocrMode)) ?? .off
        skipInlineImages = (try? c.decode(Bool.self, forKey: .skipInlineImages)) ?? true
        preserveSourceFolderStructure = (try? c.decode(Bool.self, forKey: .preserveSourceFolderStructure)) ?? true
        skipAlreadyExported = (try? c.decode(Bool.self, forKey: .skipAlreadyExported)) ?? true
    }
}
