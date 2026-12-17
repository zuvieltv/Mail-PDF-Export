import Foundation

// MARK: - PDF Export Mode & Integrated OCR Options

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
    var pdfMode: PDFExportMode = .appleMailNative
    var ocrMode: PDFOCRMode = .off
    var skipInlineImages: Bool = true

    static let defaultOptions = ExportOptionsConfig(pdfMode: .appleMailNative, ocrMode: .off, skipInlineImages: true)

    enum CodingKeys: String, CodingKey {
        case pdfMode, ocrMode, skipInlineImages
    }

    init(pdfMode: PDFExportMode = .appleMailNative, ocrMode: PDFOCRMode = .off, skipInlineImages: Bool = true) {
        self.pdfMode = pdfMode
        self.ocrMode = ocrMode
        self.skipInlineImages = skipInlineImages
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pdfMode = (try? c.decode(PDFExportMode.self, forKey: .pdfMode)) ?? .appleMailNative
        ocrMode = (try? c.decode(PDFOCRMode.self, forKey: .ocrMode)) ?? .off
        skipInlineImages = (try? c.decode(Bool.self, forKey: .skipInlineImages)) ?? true
    }
}
