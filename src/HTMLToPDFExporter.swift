import Cocoa
import WebKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - Pure-Swift RFC 5322 / MIME Email Parser

struct MIMEAttachment {
    let filename: String
    let mimeType: String
    let data: Data
    let isInlineCID: Bool
    let isLikelyPartial: Bool
}

struct ParsedMailDocument {
    let subject: String
    let from: String
    let to: String
    let cc: String
    let dateHeader: String
    let htmlBody: String
    let attachments: [MIMEAttachment]
}

enum MIMEParser {
    private struct RawAttachmentPart {
        let filename: String
        let mimeType: String
        let data: Data
        let contentID: String?
        let isInlineDisposition: Bool
        let isLikelyPartial: Bool
    }

    static func parse(rawSource: String, fallbackSubject: String, fallbackSender: String, fallbackDate: Date) -> ParsedMailDocument {
        let normalized = rawSource.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let (headers, body) = splitHeadersAndBody(normalized)

        let subject = decodeRFC2047(headers["subject"] ?? "").nonEmpty ?? fallbackSubject
        let from = decodeRFC2047(headers["from"] ?? "").nonEmpty ?? fallbackSender
        let to = decodeRFC2047(headers["to"] ?? "")
        let cc = decodeRFC2047(headers["cc"] ?? "")

        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        let dateStr = (headers["date"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? df.string(from: fallbackDate)

        var htmlParts: [String] = []
        var plainParts: [String] = []
        var cidMap: [String: String] = [:] // cid -> data:...;base64,...
        var rawAttachments: [RawAttachmentPart] = []

        extractParts(
            headers: headers,
            body: body,
            htmlParts: &htmlParts,
            plainParts: &plainParts,
            cidMap: &cidMap,
            attachments: &rawAttachments
        )

        var usedCIDs: Set<String> = []
        var bodyHTML: String
        if let firstHTML = htmlParts.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            bodyHTML = firstHTML
            // Replace cid: inline image references with offline data URLs
            let lowerHTML = bodyHTML.lowercased()
            for (cid, dataURL) in cidMap {
                if lowerHTML.contains("cid:\(cid.lowercased())") {
                    usedCIDs.insert(cid.lowercased())
                }
                bodyHTML = bodyHTML.replacingOccurrences(of: "cid:\(cid)", with: dataURL, options: .caseInsensitive)
            }
            // Also detect cid: references for un-downloaded .partial.emlx inline images
            for raw in rawAttachments {
                if let cid = raw.contentID, lowerHTML.contains("cid:\(cid.lowercased())") {
                    usedCIDs.insert(cid.lowercased())
                }
            }
            bodyHTML = sanitizeHTMLForOfflinePDF(bodyHTML)
        } else if let firstPlain = plainParts.first {
            let escaped = escapeHTML(firstPlain)
            let linked = linkifyPlainTextHTML(escaped)
            bodyHTML = "<div class=\"plain-body\">\(linked)</div>"
        } else {
            let escaped = escapeHTML(body)
            let linked = linkifyPlainTextHTML(escaped)
            bodyHTML = "<div class=\"plain-body\">\(linked)</div>"
        }

        let finalAttachments: [MIMEAttachment] = rawAttachments.map { raw in
            let cidLower = raw.contentID?.lowercased()
            let referencedInHTML = cidLower.map { usedCIDs.contains($0) } ?? false
            let likelyInlineSig = raw.mimeType.hasPrefix("image/") && Self.isLikelyInlineSignatureImageName(raw.filename) && (raw.isInlineDisposition || raw.contentID != nil)
            let inlineImage = raw.mimeType.hasPrefix("image/") && (referencedInHTML || (raw.contentID != nil && raw.isInlineDisposition) || likelyInlineSig)
            return MIMEAttachment(
                filename: raw.filename,
                mimeType: raw.mimeType,
                data: raw.data,
                isInlineCID: inlineImage,
                isLikelyPartial: raw.isLikelyPartial
            )
        }

        let headerBlock = buildHeaderBannerHTML(subject: subject, from: from, to: to, cc: cc, date: dateStr)
        let fullHTML = assemblePrintableHTML(headerBlock: headerBlock, bodyHTML: bodyHTML)

        return ParsedMailDocument(
            subject: subject,
            from: from,
            to: to,
            cc: cc,
            dateHeader: dateStr,
            htmlBody: fullHTML,
            attachments: finalAttachments
        )
    }

    /// Builds a clean printable A4 HTML document from lightweight Apple Mail text content (fallback when raw MIME source times out).
    static func buildFallbackDocument(
        subject: String,
        from: String,
        to: String,
        cc: String,
        date: Date,
        plainBody: String,
        notice: String? = nil
    ) -> ParsedMailDocument {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        let dateStr = df.string(from: date)

        let escaped = escapeHTML(plainBody)
        let linked = linkifyPlainTextHTML(escaped)
        var bodyHTML = ""
        if let notice = notice, !notice.isEmpty {
            bodyHTML += "<div style=\"font-size:8.5pt;color:#666666;background:#f6f8fa;border:1px solid #d0d7de;border-radius:4px;padding:6px 8px;margin-bottom:10px;\">\(escapeHTML(notice))</div>"
        }
        bodyHTML += "<div class=\"plain-body\">\(linked)</div>"

        let headerBlock = buildHeaderBannerHTML(subject: subject, from: from, to: to, cc: cc, date: dateStr)
        let fullHTML = assemblePrintableHTML(headerBlock: headerBlock, bodyHTML: bodyHTML)

        return ParsedMailDocument(
            subject: subject,
            from: from,
            to: to,
            cc: cc,
            dateHeader: dateStr,
            htmlBody: fullHTML,
            attachments: []
        )
    }

    /// Builds a hardened offline printable HTML document from pre-parsed fields (used by Outlook .olm XML importer).
    static func buildPreParsedDocument(
        subject: String,
        from: String,
        to: String,
        cc: String,
        date: Date,
        htmlBody rawHTML: String?,
        plainBody rawPlain: String?,
        cidMap: [String: String],
        attachments: [MIMEAttachment]
    ) -> ParsedMailDocument {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        let dateStr = df.string(from: date)

        let bodyHTML: String
        if var html = rawHTML, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            for (cid, dataURL) in cidMap {
                html = html.replacingOccurrences(of: "cid:\(cid)", with: dataURL, options: .caseInsensitive)
            }
            bodyHTML = sanitizeHTMLForOfflinePDF(html)
        } else {
            let escaped = escapeHTML(rawPlain ?? "")
            let linked = linkifyPlainTextHTML(escaped)
            bodyHTML = "<div class=\"plain-body\">\(linked)</div>"
        }

        let headerBlock = buildHeaderBannerHTML(subject: subject, from: from, to: to, cc: cc, date: dateStr)
        let fullHTML = assemblePrintableHTML(headerBlock: headerBlock, bodyHTML: bodyHTML)

        return ParsedMailDocument(
            subject: subject,
            from: from,
            to: to,
            cc: cc,
            dateHeader: dateStr,
            htmlBody: fullHTML,
            attachments: attachments
        )
    }

    /// Builds an offline `data:` URL for an inline HTML image, automatically downscaling oversized
    /// high-res photos (> thresholdBytes, e.g. 5–20 MB gallery/artwork images) to maxPixelDimension JPEG
    /// for fast WebKit A4 PDF rendering. Original attachment bytes remain 100% untouched.
    static func makeInlineImageDataURL(
        data: Data,
        mimeType: String,
        maxPixelDimension: Int = 1600,
        thresholdBytes: Int = 512 * 1024
    ) -> String {
        let lowerMime = mimeType.lowercased()
        if data.count > thresholdBytes && lowerMime != "image/svg+xml" && lowerMime != "image/gif" {
            if let shrunk = downscaleImageForPDF(data: data, maxPixelDimension: maxPixelDimension),
               shrunk.count < data.count {
                return "data:image/jpeg;base64,\(shrunk.base64EncodedString())"
            }
        }
        return "data:\(mimeType);base64,\(data.base64EncodedString())"
    }

    static func downscaleImageForPDF(data: Data, maxPixelDimension: Int = 1600, quality: CGFloat = 0.82) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let destOpts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, cgImage, destOpts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outData as Data
    }

    /// Shrinks huge raw `data:image/...;base64,...` blobs that were already embedded directly in HTML (outside cid:).
    static func shrinkInlineDataURLsInHTML(_ html: String, maxBase64Length: Int = 700_000, maxPixelDimension: Int = 1400) -> String {
        guard html.utf8.count > maxBase64Length,
              let rx = try? NSRegularExpression(pattern: "data:(image/[a-zA-Z0-9.+\\-]+);base64,([A-Za-z0-9+/=\\r\\n]+)", options: [.caseInsensitive]) else {
            return html
        }
        let ns = html as NSString
        let matches = rx.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return html }

        var result = html
        for m in matches.reversed() {
            guard m.numberOfRanges >= 3 else { continue }
            let b64Range = m.range(at: 2)
            guard b64Range.length > maxBase64Length else { continue }
            let mime = ns.substring(with: m.range(at: 1))
            let b64 = ns.substring(with: b64Range)
            guard let raw = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { continue }
            let replacement = makeInlineImageDataURL(data: raw, mimeType: mime, maxPixelDimension: maxPixelDimension, thresholdBytes: 128 * 1024)
            if let swiftRange = Range(m.range, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }

    /// Builds an ultra-fast lightweight fallback HTML when a giant/pathological HTML email times out in WebKit.
    /// Replaces huge inline `data:` image blobs (> 64 KB) with a clean notice while preserving headers, text & clickable links.
    static func buildLightweightFallbackHTML(from html: String) -> String {
        var cleaned = html
        if let rx = try? NSRegularExpression(pattern: "<img\\b[^>]*src\\s*=\\s*[\"']data:[^\"']{65536,}[\"'][^>]*>", options: [.caseInsensitive]) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = rx.stringByReplacingMatches(
                in: cleaned,
                range: range,
                withTemplate: "<div style=\"display:inline-block;padding:6px 10px;margin:4px 0;border:1px dashed #aaa;border-radius:4px;color:#555;font-size:11px;\">[Large inline image omitted for fast PDF rendering — full-resolution original saved as attachment if present]</div>"
            )
        }
        // Also strip any remaining raw huge data: URLs (e.g. CSS background-image: url(data:...))
        if let rxData = try? NSRegularExpression(pattern: "data:[a-zA-Z0-9.+\\-/]+;base64,[A-Za-z0-9+/=\\r\\n]{65536,}", options: [.caseInsensitive]) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = rxData.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
        }
        // If still enormous (> 2 MB of raw HTML markup), cap body gracefully so WebKit always finishes in < 1 s
        if cleaned.utf8.count > 2 * 1024 * 1024 {
            let prefixStr = String(cleaned.prefix(1_200_000))
            cleaned = prefixStr + "<p style=\"color:#666;font-size:11px;margin-top:16px;\">[Content truncated after 1.2M characters during lightweight PDF fallback]</p></body></html>"
        }
        return cleaned
    }

    /// Identifies common Outlook/Apple Mail auto-generated inline signature image names (e.g. `image001.jpg`, `image002.png`).
    /// Never matches camera photos like `IMG_2615.jpg` or real named image attachments.
    static func isLikelyInlineSignatureImageName(_ filename: String) -> Bool {
        let lower = filename.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("image") else { return false }
        let rest = lower.dropFirst("image".count)
        guard let dot = rest.firstIndex(of: ".") else { return false }
        let digits = rest[..<dot]
        let ext = rest[rest.index(after: dot)...]
        guard (2...4).contains(digits.count), digits.allSatisfy({ $0.isNumber }) else { return false }
        return ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "gif" || ext == "bmp"
    }

    /// Quick header-only metadata extraction for .eml files (avoids decoding multi-MB bodies during folder scan).
    static func parseHeaderMetadata(rawSource: String) -> (subject: String, from: String, to: String, date: Date?) {
        let normalized = rawSource.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let (headers, _) = splitHeadersAndBody(normalized)
        let subject = decodeRFC2047(headers["subject"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let from = decodeRFC2047(headers["from"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let toRaw = headers["delivered-to"] ?? headers["to"] ?? ""
        let to = decodeRFC2047(toRaw).trimmingCharacters(in: .whitespacesAndNewlines)
        let date = (headers["date"]).flatMap { parseMessageDate($0) }
        return (subject, from, to, date)
    }

    /// Parses common RFC 5322 and ISO-8601 email Date header values.
    static func parseMessageDate(_ raw: String) -> Date? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        // Strip optional parenthesized timezone comments like "(CET)" or "(UTC)"
        if let rx = try? NSRegularExpression(pattern: "\\s*\\([^)]*\\)\\s*") {
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            cleaned = rx.stringByReplacingMatches(in: cleaned, range: range, withTemplate: " ").trimmingCharacters(in: .whitespaces)
        }
        // Collapse multiple spaces
        while cleaned.contains("  ") {
            cleaned = cleaned.replacingOccurrences(of: "  ", with: " ")
        }

        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoWithFrac.date(from: cleaned) { return d }

        let isoStd = ISO8601DateFormatter()
        isoStd.formatOptions = [.withInternetDateTime]
        if let d = isoStd.date(from: cleaned) { return d }

        let formats = [
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm Z",
            "d MMM yyyy HH:mm Z",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "d MMM yyyy HH:mm:ss zzz",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss"
        ]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            df.dateFormat = fmt
            if let d = df.date(from: cleaned) {
                return d
            }
        }
        return nil
    }

    private static func splitHeadersAndBody(_ raw: String) -> ([String: String], String) {
        let headerSection: String
        let bodySection: String
        if let range = raw.range(of: "\n\n") {
            headerSection = String(raw[..<range.lowerBound])
            bodySection = String(raw[range.upperBound...])
        } else {
            return ([:], raw)
        }

        // Unfold RFC 5322 folded headers (\n followed by space or tab)
        var unfoldedLines: [String] = []
        for line in headerSection.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line)
            if (s.hasPrefix(" ") || s.hasPrefix("\t")), !unfoldedLines.isEmpty {
                unfoldedLines[unfoldedLines.count - 1] += " " + s.trimmingCharacters(in: .whitespaces)
            } else {
                unfoldedLines.append(s)
            }
        }

        var dict: [String: String] = [:]
        for line in unfoldedLines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if dict[key] == nil {
                dict[key] = val
            }
        }
        return (dict, bodySection)
    }

    private static func extractParts(
        headers: [String: String],
        body: String,
        htmlParts: inout [String],
        plainParts: inout [String],
        cidMap: inout [String: String],
        attachments: inout [RawAttachmentPart]
    ) {
        let contentType = headers["content-type"] ?? "text/plain; charset=utf-8"
        let lowerCT = contentType.lowercased()
        let mimeType = lowerCT.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? "text/plain"

        if mimeType.hasPrefix("multipart/"), let boundary = extractParameter("boundary", from: contentType) {
            let delimiter = "--" + boundary
            let segments = body.components(separatedBy: delimiter)
            for seg in segments.dropFirst() {
                let trimmed = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.hasPrefix("--") { continue }
                let cleanedSeg = seg.hasPrefix("\n") ? String(seg.dropFirst()) : seg
                let (partHeaders, partBody) = splitHeadersAndBody(cleanedSeg)
                extractParts(
                    headers: partHeaders,
                    body: partBody,
                    htmlParts: &htmlParts,
                    plainParts: &plainParts,
                    cidMap: &cidMap,
                    attachments: &attachments
                )
            }
            return
        }

        let encoding = (headers["content-transfer-encoding"] ?? "7bit").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawDisposition = headers["content-disposition"] ?? ""
        let disposition = rawDisposition.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isExplicitAttachment = disposition.hasPrefix("attachment")
        let isInlineDisposition = disposition.hasPrefix("inline")
        let partFilename = extractAttachmentFilename(contentDisposition: rawDisposition, contentType: contentType)
        let rawCID = headers["content-id"]?.trimmingCharacters(in: CharacterSet(charactersIn: " <>\""))
        let cleanCID = (rawCID?.isEmpty == false) ? rawCID : nil
        let isApplePartialHeader = headers["x-apple-content-length"] != nil

        // Inline CID resource (logo / inline image)
        if let cid = cleanCID, mimeType.hasPrefix("image/") {
            let decodedData = decodeTransferEncoding(body, encoding: encoding) ?? Data()
            if !decodedData.isEmpty {
                cidMap[cid] = makeInlineImageDataURL(data: decodedData, mimeType: mimeType)
            }
            // Keep as candidate attachment too (tagged with contentID) so user can choose whether to skip inline images
            if let fname = partFilename, !fname.isEmpty {
                attachments.append(RawAttachmentPart(
                    filename: fname,
                    mimeType: mimeType,
                    data: decodedData,
                    contentID: cid,
                    isInlineDisposition: isInlineDisposition || !isExplicitAttachment,
                    isLikelyPartial: decodedData.isEmpty && isApplePartialHeader
                ))
            }
            return
        }

        // Skip detached cryptographic signature metadata (S/MIME smime.p7s & PGP signature.asc)
        let lowerFname = (partFilename ?? "").lowercased()
        let isSignatureMetadata = mimeType == "application/pkcs7-signature"
            || mimeType == "application/x-pkcs7-signature"
            || mimeType == "application/pgp-signature"
            || lowerFname == "smime.p7s"
            || lowerFname == "signature.asc"
        if isSignatureMetadata {
            return
        }

        // Non-body attachments (PDFs, calendar .ics, documents, images, explicit text attachments, etc.)
        let isBodyText = (mimeType == "text/html" || mimeType == "text/plain") && !isExplicitAttachment && partFilename == nil
        let isNonBodyAttachment = isExplicitAttachment
            || (partFilename != nil && !isBodyText)
            || !mimeType.hasPrefix("text/")
            || mimeType == "text/calendar"

        if isNonBodyAttachment {
            let decodedData = decodeTransferEncoding(body, encoding: encoding) ?? Data()
            let fname = partFilename?.nonEmpty ?? defaultFilename(forMimeType: mimeType)
            let partial = decodedData.isEmpty && (isApplePartialHeader || body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            attachments.append(RawAttachmentPart(
                filename: fname,
                mimeType: mimeType,
                data: decodedData,
                contentID: cleanCID,
                isInlineDisposition: isInlineDisposition,
                isLikelyPartial: partial
            ))
            return
        }

        if mimeType == "text/html" || mimeType == "text/plain" {
            let charset = extractParameter("charset", from: contentType) ?? "utf-8"
            let decodedText: String
            if let data = decodeTransferEncoding(body, encoding: encoding) {
                decodedText = decodeString(data, charset: charset)
            } else {
                decodedText = body
            }
            if mimeType == "text/html" {
                htmlParts.append(decodedText)
            } else {
                plainParts.append(decodedText)
            }
        }
    }

    private static func extractAttachmentFilename(contentDisposition: String, contentType: String) -> String? {
        if let extVal = extractRFC2231Parameter("filename", from: contentDisposition), !extVal.isEmpty {
            return extVal
        }
        if let rawVal = extractParameter("filename", from: contentDisposition) {
            let decoded = decodeRFC2047(rawVal).trimmingCharacters(in: .whitespacesAndNewlines)
            if !decoded.isEmpty { return decoded }
        }
        if let extVal = extractRFC2231Parameter("name", from: contentType), !extVal.isEmpty {
            return extVal
        }
        if let rawVal = extractParameter("name", from: contentType) {
            let decoded = decodeRFC2047(rawVal).trimmingCharacters(in: .whitespacesAndNewlines)
            if !decoded.isEmpty { return decoded }
        }
        return nil
    }

    /// Decodes RFC 2231 extended parameters (e.g. filename*=UTF-8''Rechnung%20M%C3%A4rz.pdf or split filename*0*=...; filename*1*=...)
    private static func extractRFC2231Parameter(_ name: String, from headerValue: String) -> String? {
        // 1) Single parameter: name*=charset'lang'percent-encoded
        if let single = extractParameter(name + "*", from: headerValue) {
            return decodeRFC2231Value(single)
        }
        // 2) Continuation parameters: name*0*=...; name*1*=... or name*0=...; name*1=...
        let escapedName = NSRegularExpression.escapedPattern(for: name)
        let pattern = "(?i)(?:^|;)\\s*" + escapedName + "\\*(\\d+)(\\*?)\\s*=\\s*(?:\"([^\"]+)\"|([^;\\s]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(headerValue.startIndex..<headerValue.endIndex, in: headerValue)
        let matches = regex.matches(in: headerValue, range: range)
        guard !matches.isEmpty else { return nil }

        var parts: [(idx: Int, encoded: Bool, value: String)] = []
        for m in matches {
            guard let idxR = Range(m.range(at: 1), in: headerValue),
                  let idx = Int(headerValue[idxR]) else { continue }
            let isEnc = (Range(m.range(at: 2), in: headerValue).map { !headerValue[$0].isEmpty }) ?? false
            let val: String
            if let r3 = Range(m.range(at: 3), in: headerValue) {
                val = String(headerValue[r3])
            } else if let r4 = Range(m.range(at: 4), in: headerValue) {
                val = String(headerValue[r4])
            } else {
                continue
            }
            parts.append((idx, isEnc, val))
        }
        parts.sort { $0.idx < $1.idx }
        let combined = parts.map { $0.value }.joined()
        if parts.first?.encoded == true {
            return decodeRFC2231Value(combined)
        }
        return decodeRFC2047(combined).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeRFC2231Value(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        let comps = trimmed.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
        if comps.count == 3 {
            let charset = String(comps[0])
            let encoded = String(comps[2])
            let data = percentDecodeToData(encoded)
            let decoded = decodeString(data, charset: charset).trimmingCharacters(in: .whitespacesAndNewlines)
            return decoded.isEmpty ? nil : decoded
        }
        return trimmed.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func percentDecodeToData(_ input: String) -> Data {
        let bytes = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x25, // '%'
               i + 2 < bytes.count,
               let hi = hexVal(bytes[i + 1]),
               let lo = hexVal(bytes[i + 2]) {
                out.append((hi << 4) | lo)
                i += 3
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return Data(out)
    }

    private static func defaultFilename(forMimeType mimeType: String) -> String {
        switch mimeType {
        case "application/pdf": return "attachment.pdf"
        case "text/calendar": return "calendar.ics"
        case "image/png": return "image.png"
        case "image/jpeg", "image/jpg": return "image.jpg"
        case "image/gif": return "image.gif"
        case "image/webp": return "image.webp"
        case "message/rfc822": return "message.eml"
        case "application/zip": return "archive.zip"
        default: return "attachment.bin"
        }
    }

    private static func extractParameter(_ name: String, from headerValue: String) -> String? {
        let pattern = "(?i)(?:^|;)\\s*" + NSRegularExpression.escapedPattern(for: name) + "\\s*=\\s*(?:\"([^\"]+)\"|([^;\\s]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(headerValue.startIndex..<headerValue.endIndex, in: headerValue)
        guard let match = regex.firstMatch(in: headerValue, range: range) else { return nil }
        if let r1 = Range(match.range(at: 1), in: headerValue) {
            return String(headerValue[r1])
        }
        if let r2 = Range(match.range(at: 2), in: headerValue) {
            return String(headerValue[r2])
        }
        return nil
    }

    private static func decodeTransferEncoding(_ body: String, encoding: String) -> Data? {
        switch encoding {
        case "base64":
            return Data(base64Encoded: body, options: .ignoreUnknownCharacters)
        case "quoted-printable":
            return decodeQuotedPrintable(body)
        default:
            return body.data(using: .utf8) ?? body.data(using: .isoLatin1)
        }
    }

    private static func decodeQuotedPrintable(_ input: String) -> Data {
        let bytes = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x3D { // '='
                if i + 1 < bytes.count && bytes[i + 1] == 0x0A { // soft line break =\n
                    i += 2
                    continue
                }
                if i + 2 < bytes.count,
                   let hi = hexVal(bytes[i + 1]),
                   let lo = hexVal(bytes[i + 2]) {
                    out.append((hi << 4) | lo)
                    i += 3
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return Data(out)
    }

    private static func hexVal(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: return b - 0x30
        case 0x41...0x46: return b - 0x41 + 10
        case 0x61...0x66: return b - 0x61 + 10
        default: return nil
        }
    }

    private static func decodeString(_ data: Data, charset: String) -> String {
        let cs = charset.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        switch cs {
        case "utf-8", "utf8":
            return String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .windowsCP1252)
                ?? String(data: data, encoding: .isoLatin1)
                ?? ""
        case "iso-8859-1", "latin1", "latin-1":
            return String(data: data, encoding: .isoLatin1) ?? String(data: data, encoding: .utf8) ?? ""
        case "windows-1252", "cp1252":
            return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? ""
        case "iso-8859-15":
            return String(data: data, encoding: .isoLatin2) ?? String(data: data, encoding: .isoLatin1) ?? ""
        default:
            let cfEnc = CFStringConvertIANACharSetNameToEncoding(cs as CFString)
            if cfEnc != kCFStringEncodingInvalidId {
                let nsEnc = CFStringConvertEncodingToNSStringEncoding(cfEnc)
                if let decoded = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) {
                    return decoded
                }
            }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        }
    }

    /// Decodes RFC 2047 encoded-words (=?UTF-8?B?...?= and =?UTF-8?Q?...?=)
    private static func decodeRFC2047(_ input: String) -> String {
        guard input.contains("=?") else { return input }
        // Collapse whitespace between adjacent encoded words per RFC 2047
        var s = input
        if let sepRegex = try? NSRegularExpression(pattern: "\\?=\\s+=\\?") {
            let r = NSRange(s.startIndex..<s.endIndex, in: s)
            s = sepRegex.stringByReplacingMatches(in: s, range: r, withTemplate: "?==?")
        }
        guard let regex = try? NSRegularExpression(pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]+)\\?=") else {
            return s
        }
        var result = ""
        var lastEnd = s.startIndex
        let matches = regex.matches(in: s, range: NSRange(s.startIndex..<s.endIndex, in: s))
        for m in matches {
            guard let fullR = Range(m.range, in: s),
                  let csR = Range(m.range(at: 1), in: s),
                  let encR = Range(m.range(at: 2), in: s),
                  let payloadR = Range(m.range(at: 3), in: s) else { continue }
            result += s[lastEnd..<fullR.lowerBound]
            let charset = String(s[csR])
            let enc = String(s[encR]).uppercased()
            let payload = String(s[payloadR])
            if enc == "B", let data = Data(base64Encoded: payload) {
                result += decodeString(data, charset: charset)
            } else if enc == "Q" {
                let qNormalized = payload.replacingOccurrences(of: "_", with: " ")
                let data = decodeQuotedPrintable(qNormalized)
                result += decodeString(data, charset: charset)
            } else {
                result += s[fullR]
            }
            lastEnd = fullR.upperBound
        }
        result += s[lastEnd...]
        return result
    }

    private static func sanitizeHTMLForOfflinePDF(_ html: String) -> String {
        var out = html
        let stripPatterns = [
            "(?is)<script\\b[^>]*>.*?</script\\s*[^>]*>",
            "(?is)</?script\\b[^>]*>",
            "(?is)<iframe\\b[^>]*>.*?</iframe\\s*[^>]*>",
            "(?is)</?iframe\\b[^>]*>",
            "(?is)<object\\b[^>]*>.*?</object\\s*[^>]*>",
            "(?is)</?object\\b[^>]*>",
            "(?is)<embed\\b[^>]*>",
            "(?is)<link\\b[^>]*rel\\s*=\\s*[\"']?stylesheet[\"']?[^>]*>",
            "(?is)<meta\\b[^>]*http-equiv\\s*=\\s*[\"']?(?:refresh|content-security-policy)[\"']?[^>]*>"
        ]
        // Run repeatedly until stable so nested/obfuscated tags (e.g. <scr<script>ipt> or </script >) cannot survive
        for _ in 0..<3 {
            let before = out
            for p in stripPatterns {
                if let rx = try? NSRegularExpression(pattern: p) {
                    let range = NSRange(out.startIndex..<out.endIndex, in: out)
                    out = rx.stringByReplacingMatches(in: out, range: range, withTemplate: "")
                }
            }
            if out == before { break }
        }
        return out
    }

    private static func escapeHTML(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func linkifyPlainTextHTML(_ escapedHTML: String) -> String {
        let pattern = "(https?://[^\\s<>\"'\\)]+)"
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return escapedHTML
        }
        let range = NSRange(escapedHTML.startIndex..<escapedHTML.endIndex, in: escapedHTML)
        return rx.stringByReplacingMatches(in: escapedHTML, range: range, withTemplate: "<a href=\"$1\">$1</a>")
    }

    private static func buildHeaderBannerHTML(subject: String, from: String, to: String, cc: String, date: String) -> String {
        var rows = ""
        rows += "<tr><td class=\"hdr-k\">From:</td><td class=\"hdr-v\">\(escapeHTML(from))</td></tr>"
        if !to.isEmpty {
            rows += "<tr><td class=\"hdr-k\">To:</td><td class=\"hdr-v\">\(escapeHTML(to))</td></tr>"
        }
        if !cc.isEmpty {
            rows += "<tr><td class=\"hdr-k\">Cc:</td><td class=\"hdr-v\">\(escapeHTML(cc))</td></tr>"
        }
        rows += "<tr><td class=\"hdr-k\">Date:</td><td class=\"hdr-v\">\(escapeHTML(date))</td></tr>"

        return """
        <div class="mpe-header-banner">
            <div class="mpe-subject">\(escapeHTML(subject.isEmpty ? "(No Subject)" : subject))</div>
            <table class="mpe-hdr-table">\(rows)</table>
        </div>
        """
    }

    private static func assemblePrintableHTML(headerBlock: String, bodyHTML: String) -> String {
        // Strict offline CSP blocks slow/dead remote tracking pixels, remote CSS, and webfonts
        // in 0 ms while allowing inline data: images (cid:) and preserving all clickable <a href> links.
        let offlineCSP = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline' data:; img-src data:; font-src data:;\">"
        let styleBlock = """
        \(offlineCSP)
        <style>
            @page { size: A4; margin: 12mm; }
            html, body { background: #ffffff !important; color: #111111; margin: 0; padding: 0; font-family: -apple-system, Helvetica, Arial, sans-serif; font-size: 11pt; line-height: 1.45; }
            .mpe-header-banner { border-bottom: 1.5px solid #d0d7de; padding: 0 0 10px 0; margin: 0 0 14px 0; font-family: -apple-system, Helvetica, Arial, sans-serif; }
            .mpe-subject { font-size: 14pt; font-weight: 700; color: #111111; margin-bottom: 6px; word-wrap: break-word; }
            .mpe-hdr-table { border-collapse: collapse; font-size: 9.5pt; color: #333333; width: 100%; }
            .mpe-hdr-table td { padding: 1.5px 6px 1.5px 0; vertical-align: top; }
            .mpe-hdr-table td.hdr-k { font-weight: 600; color: #555555; width: 52px; white-space: nowrap; }
            .mpe-hdr-table td.hdr-v { word-break: break-word; }
            .plain-body { white-space: pre-wrap; word-wrap: break-word; font-family: -apple-system, Helvetica, Arial, sans-serif; font-size: 10.5pt; }
            img { max-width: 100% !important; height: auto !important; }
            a { color: #0b57d0; text-decoration: underline; }
        </style>
        """

        let lower = bodyHTML.lowercased()
        if let bodyTagRange = bodyHTML.range(of: "<body[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            var injected = bodyHTML
            injected.insert(contentsOf: "\n" + headerBlock + "\n", at: bodyTagRange.upperBound)
            if let headOpen = injected.range(of: "<head[^>]*>", options: [.regularExpression, .caseInsensitive]) {
                injected.insert(contentsOf: "\n" + styleBlock + "\n", at: headOpen.upperBound)
            } else if let headClose = injected.range(of: "</head>", options: .caseInsensitive) {
                injected.insert(contentsOf: "\n" + styleBlock + "\n", at: headClose.lowerBound)
            } else {
                injected = styleBlock + "\n" + injected
            }
            return injected
        } else if lower.contains("<html") {
            return styleBlock + "\n" + headerBlock + "\n" + bodyHTML
        } else {
            return """
            <!DOCTYPE html>
            <html>
            <head><meta charset="utf-8">\(styleBlock)</head>
            <body>
            \(headerBlock)
            \(bodyHTML)
            </body>
            </html>
            """
        }
    }
}

private extension String {
    var nonEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

// MARK: - Isolated Offline WKWebView HTML-to-PDF Renderer (Preserves Clickable Links)

enum HTMLToPDFError: LocalizedError {
    case timeout
    case renderFailed(String)

    var errorDescription: String? {
        switch self {
        case .timeout: return "HTML-to-PDF rendering timed out."
        case .renderFailed(let msg): return "HTML-to-PDF failed: \(msg)"
        }
    }
}

final class HTMLToPDFExporter {
    /// Renders an HTML string into a paginated A4 vector PDF preserving selectable text & clickable links.
    /// Automatically shrinks oversized inline `data:image/` blobs and falls back to lightweight HTML on timeout.
    /// Safe to call from a background worker queue (dispatches WebKit work onto main thread).
    static func renderHTMLToPDF(html: String, destinationURL: URL) throws {
        _ = try renderHTMLToPDFWithFallback(html: html, destinationURL: destinationURL)
    }

    /// Returns `true` if the lightweight fallback pass was used after a primary timeout, `false` for normal rendering.
    @discardableResult
    static func renderHTMLToPDFWithFallback(html: String, destinationURL: URL) throws -> Bool {
        let preparedHTML = (html.utf8.count > 4 * 1024 * 1024)
            ? MIMEParser.shrinkInlineDataURLsInHTML(html)
            : html
        do {
            try renderSinglePass(html: preparedHTML, destinationURL: destinationURL)
            return false
        } catch HTMLToPDFError.timeout {
            let fallbackHTML = MIMEParser.buildLightweightFallbackHTML(from: preparedHTML)
            try renderSinglePass(html: fallbackHTML, destinationURL: destinationURL)
            return true
        }
    }

    private static func renderSinglePass(html: String, destinationURL: URL) throws {
        final class ResultBox {
            private let lock = NSLock()
            private var error: Error?
            func set(_ err: Error?) {
                lock.lock(); error = err; lock.unlock()
            }
            func get() -> Error? {
                lock.lock(); defer { lock.unlock() }; return error
            }
        }

        let sema = DispatchSemaphore(value: 0)
        let resultBox = ResultBox()

        DispatchQueue.main.async {
            let job = SingleRenderJob(html: html, destinationURL: destinationURL) { err in
                resultBox.set(err)
                sema.signal()
            }
            job.start()
        }

        let waitResult = sema.wait(timeout: .now() + 40.0)
        if waitResult == .timedOut {
            throw HTMLToPDFError.timeout
        }
        if let err = resultBox.get() {
            throw err
        }
        guard FileManager.default.fileExists(atPath: destinationURL.path) else {
            throw HTMLToPDFError.renderFailed("PDF output file was not written.")
        }
    }

    private final class SingleRenderJob: NSObject, WKNavigationDelegate {
        private static var activeJobs: Set<SingleRenderJob> = []

        private let html: String
        private let destinationURL: URL
        private let completion: (Error?) -> Void
        private var offscreenWindow: NSWindow?
        private var webView: WKWebView?
        private var activePrintOp: NSPrintOperation?
        private var exportStarted = false
        private var printOpInFlight = false
        private var finished = false

        init(html: String, destinationURL: URL, completion: @escaping (Error?) -> Void) {
            self.html = html
            self.destinationURL = destinationURL
            self.completion = completion
            super.init()
        }

        func start() {
            SingleRenderJob.activeJobs.insert(self)

            let config = WKWebViewConfiguration()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            config.websiteDataStore = .nonPersistent()

            let win = NSWindow(
                contentRect: NSRect(x: -12000, y: -12000, width: 595, height: 842),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isReleasedWhenClosed = false

            let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842), configuration: config)
            wv.navigationDelegate = self
            win.contentView = wv

            self.offscreenWindow = win
            self.webView = wv

            wv.loadHTMLString(html, baseURL: nil)

            // If WebKit hasn't fired didFinish after 4.5 s (e.g. huge/malformed HTML),
            // stop any pending load and export what has rendered instead of timing out.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
                guard let self = self, !self.finished, !self.exportStarted else { return }
                self.webView?.stopLoading()
                self.exportPDF()
            }

            // Hard safety timeout on main queue (35s accommodates huge multi-page HTML emails)
            DispatchQueue.main.asyncAfter(deadline: .now() + 35.0) { [weak self] in
                self?.finish(error: HTMLToPDFError.timeout)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // Allow only initial loadHTMLString; block any remote redirects/navigation
            if navigationAction.navigationType == .other && (navigationAction.request.url?.scheme == nil || navigationAction.request.url?.absoluteString == "about:blank") {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Brief settle delay so layout & inline data-URL images finish decoding
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.exportPDF()
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            // Ignore NSURLErrorCancelled triggered by our own stopLoading() fallback
            if (error as NSError).code == NSURLErrorCancelled { return }
            finish(error: HTMLToPDFError.renderFailed(error.localizedDescription))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            finish(error: HTMLToPDFError.renderFailed(error.localizedDescription))
        }

        private func exportPDF() {
            guard !finished, !exportStarted, let wv = webView else { return }
            exportStarted = true

            // Primary: paginated A4 NSPrintOperation (preserves vector text & clickable <a href> PDF link annotations!)
            let printInfo = NSPrintInfo()
            printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4 in points
            printInfo.topMargin = 32
            printInfo.bottomMargin = 32
            printInfo.leftMargin = 32
            printInfo.rightMargin = 32
            printInfo.horizontalPagination = .fit
            printInfo.verticalPagination = .automatic
            printInfo.jobDisposition = .save
            printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL

            let printOp = wv.printOperation(with: printInfo)
            printOp.showsPrintPanel = false
            printOp.showsProgressPanel = false

            if let win = offscreenWindow {
                // Retain `self` across NSConcretePrintOperation's unsafe_unretained delegate callback
                // (which fires on a background NSThread) so even if a timeout triggers finish(),
                // `self`, `webView`, `offscreenWindow`, and `activePrintOp` stay alive until
                // printOperationDidRun completes safely.
                printOpInFlight = true
                activePrintOp = printOp
                let retainedCtx = Unmanaged.passRetained(self).toOpaque()
                printOp.runModal(for: win, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: retainedCtx)
            } else {
                fallbackCreatePDF(wv)
            }
        }

        @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
            // NSConcretePrintOperation may invoke didRunSelector on a background NSThread —
            // always marshal back to the main thread before touching WKWebView / NSWindow
            // and release the balanced Unmanaged retain only after cleanup/handling completes.
            let rawCtx = contextInfo
            DispatchQueue.main.async {
                defer {
                    if let ptr = rawCtx {
                        Unmanaged<SingleRenderJob>.fromOpaque(ptr).release()
                    }
                }
                self.printOpInFlight = false
                self.activePrintOp = nil
                if self.finished {
                    // Timeout fired earlier; now it is 100% safe to release WebView & NSWindow on main thread.
                    self.cleanupResources()
                    return
                }
                self.handlePrintOperationFinished(success: success)
            }
        }

        private func handlePrintOperationFinished(success: Bool) {
            guard !finished else { return }
            let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            if success && size > 0 {
                finish(error: nil)
            } else if let wv = webView {
                fallbackCreatePDF(wv)
            } else {
                finish(error: HTMLToPDFError.renderFailed("Print operation did not produce PDF."))
            }
        }

        private func fallbackCreatePDF(_ wv: WKWebView) {
            let pdfCfg = WKPDFConfiguration()
            wv.createPDF(configuration: pdfCfg) { [weak self] result in
                guard let self = self, !self.finished else { return }
                switch result {
                case .success(let data):
                    do {
                        try data.write(to: self.destinationURL, options: .atomic)
                        self.finish(error: nil)
                    } catch {
                        self.finish(error: error)
                    }
                case .failure(let err):
                    self.finish(error: HTMLToPDFError.renderFailed(err.localizedDescription))
                }
            }
        }

        private func cleanupResources() {
            webView?.stopLoading()
            webView?.navigationDelegate = nil
            webView = nil
            offscreenWindow?.orderOut(nil)
            offscreenWindow = nil
            activePrintOp = nil
        }

        private func finish(error: Error?) {
            if !Thread.isMainThread {
                DispatchQueue.main.async { [weak self] in
                    self?.finish(error: error)
                }
                return
            }
            guard !finished else { return }
            finished = true
            // Defer WebView/NSWindow teardown if NSConcretePrintOperation is still running on a background thread.
            if !printOpInFlight {
                cleanupResources()
            }
            SingleRenderJob.activeJobs.remove(self)
            completion(error)
        }
    }
}
