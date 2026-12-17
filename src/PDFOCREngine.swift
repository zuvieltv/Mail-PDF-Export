import Cocoa
import PDFKit
import Vision
import CoreText

// MARK: - Native Apple Vision Searchable PDF OCR Engine (Preserves Vectors & Clickable Links)

struct OCRResult {
    let pagesProcessed: Int
    let linesAdded: Int
    let modifiedFile: Bool
}

enum PDFOCREngine {
    private struct OCRLine {
        let text: String
        let normalizedBox: CGRect // Vision normalized coordinates (bottom-left origin, 0...1)
    }

    /// Enhances a PDF in-place with an invisible searchable OCR text layer (Apple Vision)
    /// for scanned/image content while keeping original vector graphics & clickable links intact.
    static func embedSearchableOCR(in pdfURL: URL) throws -> OCRResult {
        guard let pdfDoc = PDFDocument(url: pdfURL),
              let cgDoc = CGPDFDocument(pdfURL as CFURL) else {
            return OCRResult(pagesProcessed: 0, linesAdded: 0, modifiedFile: false)
        }

        let pageCount = min(pdfDoc.pageCount, cgDoc.numberOfPages)
        guard pageCount > 0 else {
            return OCRResult(pagesProcessed: 0, linesAdded: 0, modifiedFile: false)
        }

        var pageNewLines: [[OCRLine]] = Array(repeating: [], count: pageCount)
        var totalNewLines = 0

        for i in 0..<pageCount {
            autoreleasepool {
                guard let pdfPage = pdfDoc.page(at: i),
                      let cgPage = cgDoc.page(at: i + 1) else { return }

                let existingTextNorm = normalizeForCompare(pdfPage.string ?? "")
                guard let pageImage = renderPageToImage(cgPage: cgPage) else { return }

                let recognized = recognizeText(in: pageImage)
                if recognized.isEmpty { return }

                // Deduplicate against already embedded selectable text so normal text pages
                // keep clean single-layer selection while scanned images & image-only pages get full OCR
                var newLines: [OCRLine] = []
                for line in recognized {
                    let norm = normalizeForCompare(line.text)
                    if norm.isEmpty { continue }
                    if existingTextNorm.count >= 20 && existingTextNorm.contains(norm) {
                        continue
                    }
                    newLines.append(line)
                }

                if !newLines.isEmpty {
                    pageNewLines[i] = newLines
                    totalNewLines += newLines.count
                }
            }
        }

        // If every page already had complete selectable text, leave original PDF untouched
        guard totalNewLines > 0 else {
            return OCRResult(pagesProcessed: pageCount, linesAdded: 0, modifiedFile: false)
        }

        // Write enhanced PDF to temporary file next to pdfURL, then atomically replace
        let tempURL = pdfURL.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString)_ocr.pdf")
        defer {
            if FileManager.default.fileExists(atPath: tempURL.path) {
                try? FileManager.default.removeItem(at: tempURL)
            }
        }

        guard let consumer = CGDataConsumer(url: tempURL as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            return OCRResult(pagesProcessed: pageCount, linesAdded: 0, modifiedFile: false)
        }

        for i in 0..<pageCount {
            guard let pdfPage = pdfDoc.page(at: i),
                  let cgPage = cgDoc.page(at: i + 1) else { continue }

            let rawBox = cgPage.getBoxRect(.mediaBox)
            let rot = ((cgPage.rotationAngle % 360) + 360) % 360
            let visualSize = (rot == 90 || rot == 270)
                ? CGSize(width: rawBox.height, height: rawBox.width)
                : rawBox.size
            var visualRect = CGRect(origin: .zero, size: visualSize)

            let pageInfo: [CFString: Any] = [
                kCGPDFContextMediaBox: Data(bytes: &visualRect, count: MemoryLayout<CGRect>.size)
            ]
            ctx.beginPDFPage(pageInfo as CFDictionary)

            let drawTransform = cgPage.getDrawingTransform(.mediaBox, rect: visualRect, rotate: 0, preserveAspectRatio: true)

            // 1) Draw original crisp vector/image PDF page
            ctx.saveGState()
            ctx.concatenate(drawTransform)
            ctx.drawPDFPage(cgPage)
            ctx.restoreGState()

            // 2) Preserve all original clickable URL link annotations
            for ann in pdfPage.annotations {
                if let linkURL = ann.url {
                    let mappedRect = ann.bounds.applying(drawTransform)
                    if !mappedRect.isEmpty && mappedRect.width > 0 && mappedRect.height > 0 {
                        ctx.setURL(linkURL as CFURL, for: mappedRect)
                    }
                }
            }

            // 3) Draw invisible searchable OCR text layer aligned over recognized bounding boxes
            let lines = pageNewLines[i]
            if !lines.isEmpty {
                drawInvisibleOCRLines(lines, in: ctx, pageSize: visualSize)
            }

            ctx.endPDFPage()
        }

        ctx.closePDF()

        _ = try FileManager.default.replaceItemAt(pdfURL, withItemAt: tempURL)
        return OCRResult(pagesProcessed: pageCount, linesAdded: totalNewLines, modifiedFile: true)
    }

    private static func renderPageToImage(cgPage: CGPDFPage) -> CGImage? {
        let rawBox = cgPage.getBoxRect(.mediaBox)
        guard rawBox.width > 0 && rawBox.height > 0 else { return nil }

        let rot = ((cgPage.rotationAngle % 360) + 360) % 360
        let visualSize = (rot == 90 || rot == 270)
            ? CGSize(width: rawBox.height, height: rawBox.width)
            : rawBox.size

        // ~200 DPI, capped at 2800 px max dimension for fast, memory-safe Neural Engine OCR
        let targetScale = min(200.0 / 72.0, 2800.0 / max(visualSize.width, visualSize.height))
        let pxWidth = max(1, Int(ceil(visualSize.width * targetScale)))
        let pxHeight = max(1, Int(ceil(visualSize.height * targetScale)))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let bitmapCtx = CGContext(
            data: nil,
            width: pxWidth,
            height: pxHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let targetRect = CGRect(x: 0, y: 0, width: CGFloat(pxWidth), height: CGFloat(pxHeight))
        bitmapCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        bitmapCtx.fill(targetRect)

        let transform = cgPage.getDrawingTransform(.mediaBox, rect: targetRect, rotate: 0, preserveAspectRatio: true)
        bitmapCtx.concatenate(transform)
        bitmapCtx.drawPDFPage(cgPage)

        return bitmapCtx.makeImage()
    }

    private static func recognizeText(in cgImage: CGImage) -> [OCRLine] {
        var collected: [OCRLine] = []
        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            for obs in observations {
                guard let top = obs.topCandidates(1).first else { continue }
                let str = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !str.isEmpty {
                    collected.append(OCRLine(text: str, normalizedBox: obs.boundingBox))
                }
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["de-DE", "en-US"]
        if #available(macOS 13.0, *) {
            request.automaticallyDetectsLanguage = true
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return collected
    }

    private static func drawInvisibleOCRLines(_ lines: [OCRLine], in ctx: CGContext, pageSize: CGSize) {
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)

        for item in lines {
            let box = CGRect(
                x: item.normalizedBox.origin.x * pageSize.width,
                y: item.normalizedBox.origin.y * pageSize.height,
                width: item.normalizedBox.width * pageSize.width,
                height: item.normalizedBox.height * pageSize.height
            )
            guard box.width > 1 && box.height > 1 else { continue }

            let fontSize = max(4.0, box.height * 0.85)
            let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
            let attrs: [CFString: Any] = [kCTFontAttributeName: font]
            guard let attrStr = CFAttributedStringCreate(nil, item.text as CFString, attrs as CFDictionary) else {
                continue
            }
            let ctLine = CTLineCreateWithAttributedString(attrStr)
            let measuredWidth = CTLineGetTypographicBounds(ctLine, nil, nil, nil)
            let scaleX: CGFloat = measuredWidth > 0 ? CGFloat(box.width / measuredWidth) : 1.0

            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: box.origin.x, y: box.origin.y + box.height * 0.12)
            ctx.scaleBy(x: max(0.1, min(scaleX, 10.0)), y: 1.0)
            ctx.textPosition = .zero
            CTLineDraw(ctLine, ctx)
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    private static func normalizeForCompare(_ text: String) -> String {
        let lower = text.lowercased()
        let parts = lower.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }
}
