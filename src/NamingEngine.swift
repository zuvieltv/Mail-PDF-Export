import Cocoa

// MARK: - Date Subfolder Organization Config

struct SubfolderConfig: Codable, Equatable {
    var enabled: Bool = false
    var includeYear: Bool = true
    var includeMonth: Bool = true
    var includeWeek: Bool = true

    static let off = SubfolderConfig(enabled: false, includeYear: true, includeMonth: true, includeWeek: true)

    static let quickPresets: [(title: String, config: SubfolderConfig)] = [
        ("Off (flat destination folder)", SubfolderConfig(enabled: false, includeYear: true, includeMonth: true, includeWeek: true)),
        ("Year / Month / KW  (2026/12/KW51)", SubfolderConfig(enabled: true, includeYear: true, includeMonth: true, includeWeek: true)),
        ("Year / Month  (2026/12)", SubfolderConfig(enabled: true, includeYear: true, includeMonth: true, includeWeek: false)),
        ("Year / KW  (2026/KW51)", SubfolderConfig(enabled: true, includeYear: true, includeMonth: false, includeWeek: true)),
        ("Month / KW  (2026-12/KW51)", SubfolderConfig(enabled: true, includeYear: false, includeMonth: true, includeWeek: true)),
        ("Year only  (2026)", SubfolderConfig(enabled: true, includeYear: true, includeMonth: false, includeWeek: false)),
        ("Month only  (2026-12)", SubfolderConfig(enabled: true, includeYear: false, includeMonth: true, includeWeek: false)),
        ("KW only  (2026-KW51)", SubfolderConfig(enabled: true, includeYear: false, includeMonth: false, includeWeek: true))
    ]

    var isActive: Bool {
        enabled && (includeYear || includeMonth || includeWeek)
    }

    /// Computes clean relative subfolder components for a given email received date.
    /// Uses ISO-8601 calendar weeks (KW01..KW53).
    func relativeComponents(for date: Date) -> [String] {
        guard isActive else { return [] }

        let greg = Calendar(identifier: .gregorian)
        let iso = Calendar(identifier: .iso8601)

        let gc = greg.dateComponents([.year, .month], from: date)
        let ic = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)

        let gregYear = gc.year ?? 2026
        let month = gc.month ?? 1
        let isoYear = ic.yearForWeekOfYear ?? gregYear
        let isoWeek = ic.weekOfYear ?? 1

        var parts: [String] = []
        if includeYear {
            // When organizing strictly by Year -> KW (without Month), use ISO week-year so Year matches KW cleanly
            let y = (!includeMonth && includeWeek) ? isoYear : gregYear
            parts.append(String(format: "%04d", y))
        }
        if includeMonth {
            if includeYear {
                parts.append(String(format: "%02d", month))
            } else {
                parts.append(String(format: "%04d-%02d", gregYear, month))
            }
        }
        if includeWeek {
            if includeYear || includeMonth {
                parts.append(String(format: "KW%02d", isoWeek))
            } else {
                parts.append(String(format: "%04d-KW%02d", isoYear, isoWeek))
            }
        }
        return parts
    }

    func relativePath(for date: Date) -> String {
        let comps = relativeComponents(for: date)
        return comps.isEmpty ? "" : comps.joined(separator: "/") + "/"
    }

    var shortSummary: String {
        guard isActive else { return "Off (flat folder)" }
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 14; c.hour = 12
        let sampleDate = Calendar(identifier: .gregorian).date(from: c) ?? Date()
        return relativePath(for: sampleDate)
    }

    func matchingQuickPresetIndex() -> Int {
        if !isActive { return 0 }
        for (idx, p) in Self.quickPresets.enumerated() where idx > 0 {
            if p.config.includeYear == includeYear &&
               p.config.includeMonth == includeMonth &&
               p.config.includeWeek == includeWeek {
                return idx
            }
        }
        return 0
    }
}

// MARK: - Transnomino-Style Naming Rule Models

enum NamingRuleAction: String, Codable, CaseIterable {
    case findReplace = "find_replace"
    case prefixSuffix = "prefix_suffix"
    case caseChange = "case_change"
    case numbering = "numbering"
    case trimLength = "trim_length"
    case diacriticsAscii = "diacritics_ascii"
    case replaceSpaces = "replace_spaces"
    case stripEmojis = "strip_emojis"

    var displayName: String {
        switch self {
        case .findReplace: return "Find & Replace"
        case .prefixSuffix: return "Insert Prefix / Suffix"
        case .caseChange: return "Change Case"
        case .numbering: return "Numbering"
        case .trimLength: return "Trim / Max Length"
        case .diacriticsAscii: return "Diacritics & Umlauts (ASCII)"
        case .replaceSpaces: return "Replace Spaces"
        case .stripEmojis: return "Remove Emojis & Symbols"
        }
    }
}

enum NamingRuleScope: String, Codable, CaseIterable {
    case all = "all"
    case mailOnly = "mail_only"
    case attachmentsOnly = "attachments_only"

    var displayName: String {
        switch self {
        case .all: return "All files (Mail & Attachments)"
        case .mailOnly: return "Mail PDF only"
        case .attachmentsOnly: return "Attachments only"
        }
    }
}

enum CaseTransformMode: String, Codable, CaseIterable {
    case lowercase = "lowercase"
    case uppercase = "uppercase"
    case titleCase = "title_case"
    case sentenceCase = "sentence_case"

    var displayName: String {
        switch self {
        case .lowercase: return "lowercase (abc)"
        case .uppercase: return "UPPERCASE (ABC)"
        case .titleCase: return "Title Case (Abc Def)"
        case .sentenceCase: return "Sentence case (Abc def)"
        }
    }
}

enum InsertPosition: String, Codable, CaseIterable {
    case prefix = "prefix"
    case suffix = "suffix"

    var displayName: String {
        switch self {
        case .prefix: return "At start (Prefix)"
        case .suffix: return "At end (Suffix)"
        }
    }
}

struct NamingRule: Codable, Equatable {
    var id: UUID = UUID()
    var enabled: Bool = true
    var action: NamingRuleAction = .findReplace
    var scope: NamingRuleScope = .all

    // Find & Replace
    var findText: String = ""
    var replaceText: String = ""
    var caseSensitive: Bool = false
    var useRegex: Bool = false

    // Prefix / Suffix / Space replacement
    var insertText: String = ""
    var insertPosition: InsertPosition = .prefix

    // Case transform
    var caseMode: CaseTransformMode = .lowercase

    // Numbering
    var numberStart: Int = 1
    var numberDigits: Int = 3
    var numberSeparator: String = "_"

    // Trim / Max length
    var trimStartCount: Int = 0
    var trimEndCount: Int = 0
    var maxTotalLength: Int = 100

    // Diacritics / German umlauts
    var expandGermanUmlauts: Bool = true

    var summaryTitle: String {
        switch action {
        case .findReplace:
            let mode = useRegex ? " (Regex)" : ""
            if findText.isEmpty { return "Find & Replace\(mode)" }
            return "Replace \"\(findText)\" → \"\(replaceText)\"\(mode)"
        case .prefixSuffix:
            let pos = insertPosition == .prefix ? "Prefix" : "Suffix"
            return "\(pos): \"\(insertText)\""
        case .caseChange:
            return "Case: \(caseMode.displayName)"
        case .numbering:
            let pos = insertPosition == .prefix ? "Start" : "End"
            return "Numbering (\(pos), from \(numberStart), \(numberDigits) digits)"
        case .trimLength:
            return "Trim (max \(maxTotalLength) chars, -\(trimStartCount)/-\(trimEndCount))"
        case .diacriticsAscii:
            return expandGermanUmlauts ? "ASCII (ä→ae, ö→oe, ü→ue, ß→ss)" : "Remove Diacritics (é→e)"
        case .replaceSpaces:
            return "Spaces → \"\(replaceText.isEmpty ? "_" : replaceText)\""
        case .stripEmojis:
            return "Remove Emojis & Special Symbols"
        }
    }
}

struct NamingConfig: Codable, Equatable {
    var mailPattern: String
    var attachmentPattern: String
    var subjectMaxLength: Int
    var attachmentMaxLength: Int
    var rules: [NamingRule]
    var subfolders: SubfolderConfig
    var exportOptions: ExportOptionsConfig

    init(
        mailPattern: String,
        attachmentPattern: String,
        subjectMaxLength: Int,
        attachmentMaxLength: Int,
        rules: [NamingRule],
        subfolders: SubfolderConfig = .off,
        exportOptions: ExportOptionsConfig = .defaultOptions
    ) {
        self.mailPattern = mailPattern
        self.attachmentPattern = attachmentPattern
        self.subjectMaxLength = subjectMaxLength
        self.attachmentMaxLength = attachmentMaxLength
        self.rules = rules
        self.subfolders = subfolders
        self.exportOptions = exportOptions
    }

    // Backward-compatible decoder so existing v2.2–v2.5 naming_rules.json files load seamlessly
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mailPattern = try c.decodeIfPresent(String.self, forKey: .mailPattern) ?? NamingConfig.defaultConfig.mailPattern
        attachmentPattern = try c.decodeIfPresent(String.self, forKey: .attachmentPattern) ?? NamingConfig.defaultConfig.attachmentPattern
        subjectMaxLength = try c.decodeIfPresent(Int.self, forKey: .subjectMaxLength) ?? 55
        attachmentMaxLength = try c.decodeIfPresent(Int.self, forKey: .attachmentMaxLength) ?? 60
        rules = try c.decodeIfPresent([NamingRule].self, forKey: .rules) ?? []
        subfolders = try c.decodeIfPresent(SubfolderConfig.self, forKey: .subfolders) ?? .off
        exportOptions = try c.decodeIfPresent(ExportOptionsConfig.self, forKey: .exportOptions) ?? .defaultOptions
    }

    static let defaultConfig = NamingConfig(
        mailPattern: "{date}_{time}_{subject}_{index}_Mail",
        attachmentPattern: "{date}_{time}_{subject}_{index}_{attachment}",
        subjectMaxLength: 55,
        attachmentMaxLength: 60,
        rules: [],
        subfolders: .off
    )

    static let presets: [(name: String, config: NamingConfig)] = [
        ("Default (Date + Time + Subject, grouped)", .defaultConfig),
        ("Sender + Subject (grouped)", NamingConfig(
            mailPattern: "{date}_{sender}_{subject}_{index}_Mail",
            attachmentPattern: "{date}_{sender}_{subject}_{index}_{attachment}",
            subjectMaxLength: 45,
            attachmentMaxLength: 55,
            rules: [],
            subfolders: .off
        )),
        ("Compact (Date without seconds + Subject)", NamingConfig(
            mailPattern: "{date}_{subject}_{index}_Mail",
            attachmentPattern: "{date}_{subject}_{index}_{attachment}",
            subjectMaxLength: 60,
            attachmentMaxLength: 60,
            rules: [],
            subfolders: .off
        )),
        ("Accounting / Windows & ASCII-safe + Year/Month/KW", NamingConfig(
            mailPattern: "{date}_{sender}_{subject}_{index}_Mail",
            attachmentPattern: "{date}_{sender}_{subject}_{index}_{attachment}",
            subjectMaxLength: 45,
            attachmentMaxLength: 50,
            rules: [
                NamingRule(enabled: true, action: .diacriticsAscii, scope: .all, expandGermanUmlauts: true),
                NamingRule(enabled: true, action: .replaceSpaces, scope: .all, replaceText: "_")
            ],
            subfolders: SubfolderConfig(enabled: true, includeYear: true, includeMonth: true, includeWeek: true)
        ))
    ]

    var shortDescription: String {
        let activeRules = rules.filter { $0.enabled }.count
        if activeRules == 0 {
            return "\(mailPattern).pdf"
        }
        let word = activeRules == 1 ? "rule" : "rules"
        return "\(mailPattern).pdf  (+\(activeRules) \(word))"
    }
}

// MARK: - Persistence (0700 / 0600 JSON, zero shell)

enum NamingConfigStore {
    private static var configDirURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Mail-PDF-Export", isDirectory: true)
    }

    private static var rulesFileURL: URL {
        configDirURL.appendingPathComponent("naming_rules.json", isDirectory: false)
    }

    static func load() -> NamingConfig {
        guard let data = try? Data(contentsOf: rulesFileURL),
              let decoded = try? JSONDecoder().decode(NamingConfig.self, from: data) else {
            return .defaultConfig
        }
        return decoded
    }

    static func save(_ config: NamingConfig) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: configDirURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: configDirURL.path)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: rulesFileURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: rulesFileURL.path)
        } catch {
            // Non-fatal persistence error
        }
    }
}

// MARK: - Renaming Engine

struct NamingContext {
    let date: Date
    let subject: String
    let senderName: String
    let senderEmail: String
    let mailboxName: String
    let isAttachment: Bool
    let itemIndex: Int           // 0 for Mail PDF, 1..N for attachments
    let sequenceNumber: Int      // 1..M mail sequence number
    let attachmentStem: String   // empty for Mail PDF
}

enum NamingEngine {
    static let availableTokens: [(token: String, hint: String)] = [
        ("{date}", "Date YYYY-MM-DD"),
        ("{time}", "Time HH-MM-SS"),
        ("{subject}", "Email subject"),
        ("{sender}", "Sender display name"),
        ("{sender_email}", "Sender email address"),
        ("{index}", "00 (Mail) / 01.. (Attachment)"),
        ("{type}", "Mail / Attachment"),
        ("{attachment}", "Original attachment name"),
        ("{mailbox}", "Mailbox name"),
        ("{num}", "Sequence number (001)"),
        ("{yyyy}", "Year"),
        ("{MM}", "Month"),
        ("{dd}", "Day")
    ]

    static func renderStem(config: NamingConfig, context: NamingContext) -> String {
        let pattern = context.isAttachment ? config.attachmentPattern : config.mailPattern
        let effectivePattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (context.isAttachment ? NamingConfig.defaultConfig.attachmentPattern : NamingConfig.defaultConfig.mailPattern)
            : pattern

        var stem = expandTokens(effectivePattern, config: config, context: context)

        for rule in config.rules where rule.enabled {
            if rule.scope == .mailOnly && context.isAttachment { continue }
            if rule.scope == .attachmentsOnly && !context.isAttachment { continue }
            stem = applyRule(rule, to: stem, config: config, context: context)
        }

        // Security hardening ALWAYS runs last so custom rules can never produce unsafe paths/Bidi spoofing
        let hardMax = 180
        var finalStem = FileHardening.sanitizeName(stem, maxLength: hardMax)
        if finalStem.isEmpty {
            finalStem = context.isAttachment ? "attachment" : "mail"
        }
        return finalStem
    }

    private static func expandTokens(_ template: String, config: NamingConfig, context: NamingContext) -> String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: context.date)
        let yyyy = String(format: "%04d", c.year ?? 2026)
        let MM = String(format: "%02d", c.month ?? 1)
        let dd = String(format: "%02d", c.day ?? 1)
        let HH = String(format: "%02d", c.hour ?? 0)
        let mm = String(format: "%02d", c.minute ?? 0)
        let ss = String(format: "%02d", c.second ?? 0)

        var subjClean = FileHardening.sanitizeName(context.subject, maxLength: max(10, config.subjectMaxLength))
        if subjClean.isEmpty { subjClean = "untitled" }

        var senderClean = FileHardening.sanitizeName(context.senderName, maxLength: 35)
        if senderClean.isEmpty { senderClean = FileHardening.sanitizeName(context.senderEmail, maxLength: 35) }
        if senderClean.isEmpty { senderClean = "unknown" }

        let senderMailClean = FileHardening.sanitizeName(context.senderEmail, maxLength: 45)
        let mboxClean = FileHardening.sanitizeName(context.mailboxName, maxLength: 30)
        var attClean = FileHardening.sanitizeName(context.attachmentStem, maxLength: max(10, config.attachmentMaxLength))
        if context.isAttachment && attClean.isEmpty { attClean = "attachment" }

        let replacements: [(String, String)] = [
            ("{date}", "\(yyyy)-\(MM)-\(dd)"),
            ("{time}", "\(HH)-\(mm)-\(ss)"),
            ("{yyyy}", yyyy),
            ("{MM}", MM),
            ("{dd}", dd),
            ("{HH}", HH),
            ("{mm}", mm),
            ("{ss}", ss),
            ("{subject}", subjClean),
            ("{sender}", senderClean),
            ("{sender_email}", senderMailClean),
            ("{mailbox}", mboxClean),
            ("{type}", context.isAttachment ? "Attachment" : "Mail"),
            ("{index}", String(format: "%02d", context.itemIndex)),
            ("{attachment}", attClean),
            ("{num}", String(format: "%03d", context.sequenceNumber))
        ]

        var out = template
        for (k, v) in replacements {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out
    }

    private static func applyRule(_ rule: NamingRule, to input: String, config: NamingConfig, context: NamingContext) -> String {
        var s = input
        switch rule.action {
        case .findReplace:
            guard !rule.findText.isEmpty else { return s }
            if rule.useRegex {
                let opts: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
                if let regex = try? NSRegularExpression(pattern: rule.findText, options: opts) {
                    let range = NSRange(s.startIndex..<s.endIndex, in: s)
                    s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: rule.replaceText)
                }
            } else {
                let opts: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
                s = s.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: opts)
            }

        case .prefixSuffix:
            let expanded = expandTokens(rule.insertText, config: config, context: context)
            if rule.insertPosition == .prefix {
                s = expanded + s
            } else {
                s = s + expanded
            }

        case .caseChange:
            switch rule.caseMode {
            case .lowercase:
                s = s.localizedLowercase
            case .uppercase:
                s = s.localizedUppercase
            case .titleCase:
                s = s.localizedCapitalized
            case .sentenceCase:
                if let first = s.first {
                    s = String(first).localizedUppercase + s.dropFirst().localizedLowercase
                }
            }

        case .numbering:
            let digits = max(1, min(8, rule.numberDigits))
            let val = rule.numberStart + max(0, context.sequenceNumber - 1)
            let formatted = String(format: "%0*d", digits, val)
            if rule.insertPosition == .prefix {
                s = formatted + rule.numberSeparator + s
            } else {
                s = s + rule.numberSeparator + formatted
            }

        case .trimLength:
            if rule.trimStartCount > 0 && s.count > rule.trimStartCount {
                s = String(s.dropFirst(rule.trimStartCount))
            }
            if rule.trimEndCount > 0 && s.count > rule.trimEndCount {
                s = String(s.dropLast(rule.trimEndCount))
            }
            if rule.maxTotalLength > 4 && s.count > rule.maxTotalLength {
                s = String(s.prefix(rule.maxTotalLength))
            }

        case .diacriticsAscii:
            if rule.expandGermanUmlauts {
                let map: [(String, String)] = [
                    ("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"),
                    ("Ä", "Ae"), ("Ö", "Oe"), ("Ü", "Ue")
                ]
                for (k, v) in map {
                    s = s.replacingOccurrences(of: k, with: v)
                }
            }
            s = s.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))

        case .replaceSpaces:
            let repl = rule.replaceText.isEmpty ? "_" : rule.replaceText
            let normalizedSpaces = s.unicodeScalars.map { scalar -> String in
                if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    return repl
                }
                return String(scalar)
            }.joined()
            s = normalizedSpaces

        case .stripEmojis:
            s = stripEmojisAndSpecialSymbols(s)
        }
        return s
    }

    static func stripEmojisAndSpecialSymbols(_ input: String) -> String {
        var out = String.UnicodeScalarView()
        for sc in input.unicodeScalars {
            // Skip Emoji presentation, variation selectors, ZWJ, keycap combiner, and non-ASCII symbol characters
            if sc.value == 0xFE0E || sc.value == 0xFE0F || sc.value == 0x200D || sc.value == 0x20E3 {
                continue
            }
            if !sc.isASCII && (sc.properties.isEmojiPresentation || sc.properties.isEmoji || CharacterSet.symbols.contains(sc)) {
                continue
            }
            // Replace typographic ellipsis / curly dashes / non-ASCII punctuation cleanly
            if sc.value == 0x2026 { // …
                continue
            }
            if sc.value == 0x2013 || sc.value == 0x2014 { // en-dash / em-dash
                out.append(UnicodeScalar(0x2D)!) // "-"
                continue
            }
            if sc.value == 0x201C || sc.value == 0x201D || sc.value == 0x201E || sc.value == 0x00AB || sc.value == 0x00BB {
                continue
            }
            if sc.value == 0x2018 || sc.value == 0x2019 {
                out.append(UnicodeScalar(0x27)!) // "'"
                continue
            }
            // Keep ASCII & normal letters/numbers/punctuation (preserves German umlauts & European letters)
            if sc.isASCII || CharacterSet.letters.contains(sc) || CharacterSet.decimalDigits.contains(sc) || CharacterSet.whitespaces.contains(sc) {
                out.append(sc)
            }
        }
        let collapsed = String(out)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
    }

    /// Parses "Display Name <user@host.tld>" into (name, email)
    static func parseSender(_ raw: String) -> (name: String, email: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let lt = trimmed.firstIndex(of: "<"), let gt = trimmed.lastIndex(of: ">"), lt < gt {
            let email = String(trimmed[trimmed.index(after: lt)..<gt]).trimmingCharacters(in: .whitespacesAndNewlines)
            var name = String(trimmed[..<lt]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            if name.isEmpty { name = email.components(separatedBy: "@").first ?? email }
            return (name, email)
        }
        if trimmed.contains("@") {
            let local = trimmed.components(separatedBy: "@").first ?? trimmed
            return (local, trimmed)
        }
        return (trimmed, "")
    }
}

// MARK: - Preview Row Model

struct NamingPreviewSample {
    let sourceLabel: String
    let context: NamingContext
    let fileExtension: String
}

// MARK: - Transnomino-Style Naming & Date Subfolders Editor Window

final class NamingWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private var workingConfig: NamingConfig
    private let onSave: (NamingConfig) -> Void
    private let onClose: () -> Void
    private let fetchLiveSamples: (@escaping ([NamingPreviewSample]) -> Void) -> Void

    private var previewSamples: [NamingPreviewSample] = []
    private var selectedRuleIndex: Int = -1
    private weak var lastActivePatternField: NSTextField?

    // UI Controls — Patterns
    private let presetPopup = NSPopUpButton()
    private let mailPatternField = NSTextField()
    private let attachPatternField = NSTextField()

    // UI Controls — Date Subfolders
    private let subfolderEnableCheck = NSButton(checkboxWithTitle: "Auto-create date subfolders (based on email received date)", target: nil, action: nil)
    private let subfolderYearCheck = NSButton(checkboxWithTitle: "Year (2026)", target: nil, action: nil)
    private let subfolderMonthCheck = NSButton(checkboxWithTitle: "Month (12 / 2026-12)", target: nil, action: nil)
    private let subfolderWeekCheck = NSButton(checkboxWithTitle: "Calendar Week (KW51)", target: nil, action: nil)
    private let subfolderPreviewLabel = NSTextField(labelWithString: "")

    // UI Controls — Rules & Preview
    private let rulesTable = NSTableView()
    private let previewTable = NSTableView()

    private let addRuleButton = NSButton(title: "+ Rule", target: nil, action: nil)
    private let removeRuleButton = NSButton(title: "−", target: nil, action: nil)
    private let moveUpButton = NSButton(title: "↑", target: nil, action: nil)
    private let moveDownButton = NSButton(title: "↓", target: nil, action: nil)

    // Rule Inspector Controls
    private let inspectorContainer = NSStackView()
    private let inspectorEmptyLabel = NSTextField(labelWithString: "Select a rule on the left or click \"+ Rule\" to add a Transnomino-style renaming rule.")
    private let actionPopup = NSPopUpButton()
    private let scopePopup = NSPopUpButton()

    private let findRow = NSStackView()
    private let findField = NSTextField()
    private let replaceRow = NSStackView()
    private let replaceField = NSTextField()
    private let findOptionsRow = NSStackView()
    private let caseSensitiveCheck = NSButton(checkboxWithTitle: "Case sensitive", target: nil, action: nil)
    private let regexCheck = NSButton(checkboxWithTitle: "Regular Expression (Regex)", target: nil, action: nil)

    private let insertRow = NSStackView()
    private let insertField = NSTextField()
    private let positionRow = NSStackView()
    private let positionPopup = NSPopUpButton()

    private let caseModeRow = NSStackView()
    private let caseModePopup = NSPopUpButton()

    private let numRow = NSStackView()
    private let numStartField = NSTextField()
    private let numDigitsField = NSTextField()
    private let numSepField = NSTextField()

    private let trimRow = NSStackView()
    private let trimStartField = NSTextField()
    private let trimEndField = NSTextField()
    private let trimMaxField = NSTextField()

    private let umlautCheck = NSButton(checkboxWithTitle: "Expand German umlauts (ä→ae, ö→oe, ü→ue, ß→ss)", target: nil, action: nil)

    private let loadFromMailButton = NSButton(title: "Load from Apple Mail", target: nil, action: nil)

    private let rulesTableTag = 101
    private let previewTableTag = 102

    init(
        config: NamingConfig,
        onSave: @escaping (NamingConfig) -> Void,
        onClose: @escaping () -> Void,
        fetchLiveSamples: @escaping (@escaping ([NamingPreviewSample]) -> Void) -> Void
    ) {
        self.workingConfig = config
        self.onSave = onSave
        self.onClose = onClose
        self.fetchLiveSamples = fetchLiveSamples

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 850, height: 730),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "File Naming & Date Subfolders (Transnomino-Style)"
        win.minSize = NSSize(width: 770, height: 640)
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)

        self.previewSamples = Self.defaultSamples()
        buildUI(in: win)
        loadConfigIntoUI()
        refreshPreview()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func updateWithConfig(_ config: NamingConfig) {
        workingConfig = config
        selectedRuleIndex = workingConfig.rules.isEmpty ? -1 : 0
        loadConfigIntoUI()
        refreshPreview()
    }

    private static func defaultSamples() -> [NamingPreviewSample] {
        var c1 = DateComponents()
        c1.year = 2026; c1.month = 12; c1.day = 14; c1.hour = 14; c1.minute = 35; c1.second = 22
        let d1 = Calendar(identifier: .gregorian).date(from: c1) ?? Date()

        var c2 = DateComponents()
        c2.year = 2026; c2.month = 12; c2.day = 11; c2.hour = 17; c2.minute = 18; c2.second = 58
        let d2 = Calendar(identifier: .gregorian).date(from: c2) ?? Date()

        return [
            NamingPreviewSample(
                sourceLabel: "Sample Mail 1 (PDF)",
                context: NamingContext(
                    date: d1, subject: "Your IONOS Invoice 310104 dated 14.12.2026",
                    senderName: "IONOS Billing", senderEmail: "noreply@ionos.com",
                    mailboxName: "Inbox", isAttachment: false, itemIndex: 0, sequenceNumber: 1, attachmentStem: ""
                ),
                fileExtension: ".pdf"
            ),
            NamingPreviewSample(
                sourceLabel: "Sample Mail 1 • Attachment 1 (Invoice_Dec.pdf)",
                context: NamingContext(
                    date: d1, subject: "Your IONOS Invoice 310104 dated 14.12.2026",
                    senderName: "IONOS Billing", senderEmail: "noreply@ionos.com",
                    mailboxName: "Inbox", isAttachment: true, itemIndex: 1, sequenceNumber: 1, attachmentStem: "Invoice_Dec"
                ),
                fileExtension: ".pdf"
            ),
            NamingPreviewSample(
                sourceLabel: "Sample Mail 2 (PDF)",
                context: NamingContext(
                    date: d2, subject: "Order Confirmation: Annual License 2026",
                    senderName: "Acme Store", senderEmail: "orders@acme.example",
                    mailboxName: "Inbox", isAttachment: false, itemIndex: 0, sequenceNumber: 2, attachmentStem: ""
                ),
                fileExtension: ".pdf"
            )
        ]
    }

    // MARK: - Build UI

    private func buildUI(in window: NSWindow) {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root

        // Top Bar: Title + Preset Picker
        let titleLabel = NSTextField(labelWithString: "File Naming, Subfolders & Renaming Rules")
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .bold)

        let presetLabel = NSTextField(labelWithString: "Preset:")
        presetLabel.font = NSFont.systemFont(ofSize: 12)
        presetPopup.addItem(withTitle: "Apply Preset…")
        for p in NamingConfig.presets {
            presetPopup.addItem(withTitle: p.name)
        }
        presetPopup.target = self
        presetPopup.action = #selector(applyPreset)

        let topBar = NSStackView(views: [titleLabel, NSView(), presetLabel, presetPopup])
        topBar.orientation = .horizontal
        topBar.alignment = .centerY
        topBar.spacing = 8

        let patternBox = buildPatternSection()
        let subfolderBox = buildSubfolderSection()
        let rulesSection = buildRulesSection()
        let previewSection = buildPreviewSection()

        let resetBtn = NSButton(title: "Reset to Default", target: self, action: #selector(resetDefaults))
        resetBtn.bezelStyle = .rounded

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancelAndClose))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"

        let saveBtn = NSButton(title: "Save", target: self, action: #selector(saveAndClose))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"

        let footer = NSStackView(views: [resetBtn, NSView(), cancelBtn, saveBtn])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8

        let mainStack = NSStackView(views: [topBar, patternBox, subfolderBox, rulesSection, previewSection, footer])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 9
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            topBar.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            patternBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            subfolderBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            rulesSection.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            rulesSection.heightAnchor.constraint(equalToConstant: 200),
            previewSection.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            previewSection.heightAnchor.constraint(greaterThanOrEqualToConstant: 140),
            footer.widthAnchor.constraint(equalTo: mainStack.widthAnchor)
        ])
    }

    private func buildPatternSection() -> NSBox {
        let box = NSBox()
        box.title = "1. Base Template & Placeholders (click to insert)"
        box.boxType = .primary
        box.contentViewMargins = NSSize(width: 10, height: 7)

        let row1Tokens = Array(NamingEngine.availableTokens.prefix(7))
        let row2Tokens = Array(NamingEngine.availableTokens.dropFirst(7))

        func makeTokenRow(_ items: [(token: String, hint: String)]) -> NSStackView {
            let btns = items.map { item -> NSButton in
                let b = NSButton(title: item.token, target: self, action: #selector(insertTokenClicked(_:)))
                b.bezelStyle = .inline
                b.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
                b.toolTip = item.hint
                return b
            }
            let st = NSStackView(views: btns + [NSView()])
            st.orientation = .horizontal
            st.spacing = 5
            return st
        }

        let tokenRow1 = makeTokenRow(row1Tokens)
        let tokenRow2 = makeTokenRow(row2Tokens)

        let mailLbl = NSTextField(labelWithString: "Mail PDF:")
        mailLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        mailLbl.widthAnchor.constraint(equalToConstant: 82).isActive = true

        mailPatternField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        mailPatternField.delegate = self
        mailPatternField.placeholderString = "{date}_{time}_{subject}_{index}_Mail"

        let mailExtLbl = NSTextField(labelWithString: ".pdf")
        mailExtLbl.textColor = .secondaryLabelColor
        mailExtLbl.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        let mailRow = NSStackView(views: [mailLbl, mailPatternField, mailExtLbl])
        mailRow.orientation = .horizontal
        mailRow.alignment = .centerY
        mailRow.spacing = 6

        let attLbl = NSTextField(labelWithString: "Attachment:")
        attLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        attLbl.widthAnchor.constraint(equalToConstant: 82).isActive = true

        attachPatternField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        attachPatternField.delegate = self
        attachPatternField.placeholderString = "{date}_{time}_{subject}_{index}_{attachment}"

        let attExtLbl = NSTextField(labelWithString: ".<ext>")
        attExtLbl.textColor = .secondaryLabelColor
        attExtLbl.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        let attRow = NSStackView(views: [attLbl, attachPatternField, attExtLbl])
        attRow.orientation = .horizontal
        attRow.alignment = .centerY
        attRow.spacing = 6

        let stack = NSStackView(views: [tokenRow1, tokenRow2, mailRow, attRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false

        box.contentView?.addSubview(stack)
        if let cv = box.contentView {
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: cv.topAnchor),
                stack.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
                tokenRow1.widthAnchor.constraint(equalTo: stack.widthAnchor),
                tokenRow2.widthAnchor.constraint(equalTo: stack.widthAnchor),
                mailRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
                attRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
        }
        return box
    }

    private func buildSubfolderSection() -> NSBox {
        let box = NSBox()
        box.title = "2. Automatic Date Subfolders (logical hierarchy: Year → Month → KW)"
        box.boxType = .primary
        box.contentViewMargins = NSSize(width: 10, height: 7)

        subfolderEnableCheck.target = self; subfolderEnableCheck.action = #selector(subfolderOptionChanged)
        subfolderYearCheck.target = self; subfolderYearCheck.action = #selector(subfolderOptionChanged)
        subfolderMonthCheck.target = self; subfolderMonthCheck.action = #selector(subfolderOptionChanged)
        subfolderWeekCheck.target = self; subfolderWeekCheck.action = #selector(subfolderOptionChanged)

        subfolderPreviewLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
        subfolderPreviewLabel.textColor = .secondaryLabelColor

        let topRow = NSStackView(views: [subfolderEnableCheck, NSView(), subfolderPreviewLabel])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY

        let levelsLabel = NSTextField(labelWithString: "Subfolder levels:")
        levelsLabel.font = NSFont.systemFont(ofSize: 12)
        levelsLabel.textColor = .secondaryLabelColor

        let levelsRow = NSStackView(views: [levelsLabel, subfolderYearCheck, subfolderMonthCheck, subfolderWeekCheck, NSView()])
        levelsRow.orientation = .horizontal
        levelsRow.alignment = .centerY
        levelsRow.spacing = 14

        let stack = NSStackView(views: [topRow, levelsRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        box.contentView?.addSubview(stack)
        if let cv = box.contentView {
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: cv.topAnchor),
                stack.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
                topRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
                levelsRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
        }
        return box
    }

    private func buildRulesSection() -> NSBox {
        let box = NSBox()
        box.title = "3. Renaming Rules (Transnomino Pipeline — applied in order)"
        box.boxType = .primary
        box.contentViewMargins = NSSize(width: 10, height: 7)

        rulesTable.tag = rulesTableTag
        rulesTable.dataSource = self
        rulesTable.delegate = self
        rulesTable.headerView = nil
        rulesTable.rowHeight = 24
        rulesTable.usesAlternatingRowBackgroundColors = true

        let checkCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("enabled"))
        checkCol.width = 24
        rulesTable.addTableColumn(checkCol)

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        nameCol.width = 260
        rulesTable.addTableColumn(nameCol)

        let rulesScroll = NSScrollView()
        rulesScroll.hasVerticalScroller = true
        rulesScroll.borderType = .bezelBorder
        rulesScroll.documentView = rulesTable

        addRuleButton.target = self; addRuleButton.action = #selector(addRule); addRuleButton.bezelStyle = .rounded; addRuleButton.controlSize = .small
        removeRuleButton.target = self; removeRuleButton.action = #selector(removeRule); removeRuleButton.bezelStyle = .rounded; removeRuleButton.controlSize = .small
        moveUpButton.target = self; moveUpButton.action = #selector(moveRuleUp); moveUpButton.bezelStyle = .rounded; moveUpButton.controlSize = .small
        moveDownButton.target = self; moveDownButton.action = #selector(moveRuleDown); moveDownButton.bezelStyle = .rounded; moveDownButton.controlSize = .small

        let ruleButtons = NSStackView(views: [addRuleButton, removeRuleButton, moveUpButton, moveDownButton, NSView()])
        ruleButtons.orientation = .horizontal
        ruleButtons.spacing = 4

        let leftStack = NSStackView(views: [rulesScroll, ruleButtons])
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 6
        rulesScroll.widthAnchor.constraint(equalTo: leftStack.widthAnchor).isActive = true
        ruleButtons.widthAnchor.constraint(equalTo: leftStack.widthAnchor).isActive = true

        buildInspectorControls()

        let rightWrap = NSView()
        rightWrap.translatesAutoresizingMaskIntoConstraints = false
        inspectorEmptyLabel.translatesAutoresizingMaskIntoConstraints = false
        inspectorEmptyLabel.textColor = .secondaryLabelColor
        inspectorEmptyLabel.font = NSFont.systemFont(ofSize: 12)
        inspectorEmptyLabel.maximumNumberOfLines = 4
        inspectorEmptyLabel.preferredMaxLayoutWidth = 390

        inspectorContainer.translatesAutoresizingMaskIntoConstraints = false
        rightWrap.addSubview(inspectorEmptyLabel)
        rightWrap.addSubview(inspectorContainer)

        NSLayoutConstraint.activate([
            inspectorEmptyLabel.centerYAnchor.constraint(equalTo: rightWrap.centerYAnchor),
            inspectorEmptyLabel.leadingAnchor.constraint(equalTo: rightWrap.leadingAnchor, constant: 8),
            inspectorEmptyLabel.trailingAnchor.constraint(equalTo: rightWrap.trailingAnchor, constant: -8),

            inspectorContainer.topAnchor.constraint(equalTo: rightWrap.topAnchor),
            inspectorContainer.leadingAnchor.constraint(equalTo: rightWrap.leadingAnchor),
            inspectorContainer.trailingAnchor.constraint(equalTo: rightWrap.trailingAnchor)
        ])

        let hStack = NSStackView(views: [leftStack, rightWrap])
        hStack.orientation = .horizontal
        hStack.alignment = .top
        hStack.spacing = 12
        hStack.translatesAutoresizingMaskIntoConstraints = false

        box.contentView?.addSubview(hStack)
        if let cv = box.contentView {
            NSLayoutConstraint.activate([
                hStack.topAnchor.constraint(equalTo: cv.topAnchor),
                hStack.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                hStack.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                hStack.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
                leftStack.widthAnchor.constraint(equalToConstant: 310),
                leftStack.heightAnchor.constraint(equalTo: hStack.heightAnchor),
                rightWrap.heightAnchor.constraint(equalTo: hStack.heightAnchor)
            ])
        }
        return box
    }

    private func buildInspectorControls() {
        inspectorContainer.orientation = .vertical
        inspectorContainer.alignment = .leading
        inspectorContainer.spacing = 6

        for act in NamingRuleAction.allCases { actionPopup.addItem(withTitle: act.displayName) }
        actionPopup.target = self; actionPopup.action = #selector(inspectorControlChanged)

        for sc in NamingRuleScope.allCases { scopePopup.addItem(withTitle: sc.displayName) }
        scopePopup.target = self; scopePopup.action = #selector(inspectorControlChanged)

        let actRow = makeLabeledRow("Action:", view: actionPopup)
        let scopeRow = makeLabeledRow("Apply to:", view: scopePopup)

        findField.delegate = self; findField.placeholderString = "Text or regex pattern to find"
        replaceField.delegate = self; replaceField.placeholderString = "Replacement text (empty = remove)"
        setupLabeledRow(findRow, label: "Find:", view: findField)
        setupLabeledRow(replaceRow, label: "Replace:", view: replaceField)

        caseSensitiveCheck.target = self; caseSensitiveCheck.action = #selector(inspectorControlChanged)
        regexCheck.target = self; regexCheck.action = #selector(inspectorControlChanged)
        findOptionsRow.orientation = .horizontal
        findOptionsRow.spacing = 12
        findOptionsRow.addArrangedSubview(caseSensitiveCheck)
        findOptionsRow.addArrangedSubview(regexCheck)

        insertField.delegate = self; insertField.placeholderString = "Text or placeholders (e.g. INV_)"
        setupLabeledRow(insertRow, label: "Text:", view: insertField)
        for pos in InsertPosition.allCases { positionPopup.addItem(withTitle: pos.displayName) }
        positionPopup.target = self; positionPopup.action = #selector(inspectorControlChanged)
        setupLabeledRow(positionRow, label: "Position:", view: positionPopup)

        for cm in CaseTransformMode.allCases { caseModePopup.addItem(withTitle: cm.displayName) }
        caseModePopup.target = self; caseModePopup.action = #selector(inspectorControlChanged)
        setupLabeledRow(caseModeRow, label: "Format:", view: caseModePopup)

        numStartField.delegate = self; numStartField.widthAnchor.constraint(equalToConstant: 52).isActive = true
        numDigitsField.delegate = self; numDigitsField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        numSepField.delegate = self; numSepField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        numRow.orientation = .horizontal
        numRow.alignment = .centerY
        numRow.spacing = 6
        for v in [
            NSTextField(labelWithString: "Start:"), numStartField,
            NSTextField(labelWithString: "Digits:"), numDigitsField,
            NSTextField(labelWithString: "Separator:"), numSepField
        ] { numRow.addArrangedSubview(v) }

        trimMaxField.delegate = self; trimMaxField.widthAnchor.constraint(equalToConstant: 56).isActive = true
        trimStartField.delegate = self; trimStartField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        trimEndField.delegate = self; trimEndField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        trimRow.orientation = .horizontal
        trimRow.alignment = .centerY
        trimRow.spacing = 6
        for v in [
            NSTextField(labelWithString: "Max length:"), trimMaxField,
            NSTextField(labelWithString: "Trim start:"), trimStartField,
            NSTextField(labelWithString: "Trim end:"), trimEndField
        ] { trimRow.addArrangedSubview(v) }

        umlautCheck.target = self; umlautCheck.action = #selector(inspectorControlChanged)

        for row in [actRow, scopeRow, findRow, replaceRow, findOptionsRow, insertRow, positionRow, caseModeRow, numRow, trimRow, umlautCheck] {
            inspectorContainer.addArrangedSubview(row)
            if row is NSStackView {
                row.widthAnchor.constraint(equalTo: inspectorContainer.widthAnchor).isActive = true
            }
        }
    }

    private func makeLabeledRow(_ label: String, view: NSView) -> NSStackView {
        let st = NSStackView()
        setupLabeledRow(st, label: label, view: view)
        return st
    }

    private func setupLabeledRow(_ st: NSStackView, label: String, view: NSView) {
        st.orientation = .horizontal
        st.alignment = .centerY
        st.spacing = 8
        let lbl = NSTextField(labelWithString: label)
        lbl.font = NSFont.systemFont(ofSize: 12)
        lbl.widthAnchor.constraint(equalToConstant: 70).isActive = true
        st.addArrangedSubview(lbl)
        st.addArrangedSubview(view)
    }

    private func buildPreviewSection() -> NSBox {
        let box = NSBox()
        box.title = "4. Real-Time Preview (Subfolder & Resulting Filename)"
        box.boxType = .primary
        box.contentViewMargins = NSSize(width: 10, height: 7)

        loadFromMailButton.target = self
        loadFromMailButton.action = #selector(loadSamplesFromMail)
        loadFromMailButton.bezelStyle = .rounded
        loadFromMailButton.controlSize = .small

        let hintLbl = NSTextField(labelWithString: "Changes above update subfolders & filenames immediately:")
        hintLbl.font = NSFont.systemFont(ofSize: 11.5)
        hintLbl.textColor = .secondaryLabelColor

        let topRow = NSStackView(views: [hintLbl, NSView(), loadFromMailButton])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY

        previewTable.tag = previewTableTag
        previewTable.dataSource = self
        previewTable.delegate = self
        previewTable.usesAlternatingRowBackgroundColors = true
        previewTable.rowHeight = 22

        let srcCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("src"))
        srcCol.title = "Source / Type"
        srcCol.width = 240
        previewTable.addTableColumn(srcCol)

        let outCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("out"))
        outCol.title = "Resulting Relative Path & Filename"
        outCol.width = 520
        previewTable.addTableColumn(outCol)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = previewTable

        let stack = NSStackView(views: [topRow, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        box.contentView?.addSubview(stack)
        if let cv = box.contentView {
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: cv.topAnchor),
                stack.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
                topRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
                scroll.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
        }
        return box
    }

    // MARK: - Sync UI <-> Config

    private func loadConfigIntoUI() {
        mailPatternField.stringValue = workingConfig.mailPattern
        attachPatternField.stringValue = workingConfig.attachmentPattern
        syncSubfolderControls()
        rulesTable.reloadData()
        if selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count {
            rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
        } else {
            selectedRuleIndex = workingConfig.rules.isEmpty ? -1 : 0
            if selectedRuleIndex >= 0 {
                rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
            }
        }
        syncInspectorFromSelectedRule()
    }

    private func syncSubfolderControls() {
        let sf = workingConfig.subfolders
        subfolderEnableCheck.state = sf.enabled ? .on : .off
        subfolderYearCheck.state = sf.includeYear ? .on : .off
        subfolderMonthCheck.state = sf.includeMonth ? .on : .off
        subfolderWeekCheck.state = sf.includeWeek ? .on : .off

        subfolderYearCheck.isEnabled = sf.enabled
        subfolderMonthCheck.isEnabled = sf.enabled
        subfolderWeekCheck.isEnabled = sf.enabled

        subfolderPreviewLabel.stringValue = "Preview: \(sf.shortSummary)"
    }

    private func syncInspectorFromSelectedRule() {
        let valid = selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count
        removeRuleButton.isEnabled = valid
        moveUpButton.isEnabled = valid && selectedRuleIndex > 0
        moveDownButton.isEnabled = valid && selectedRuleIndex < (workingConfig.rules.count - 1)

        inspectorEmptyLabel.isHidden = valid
        inspectorContainer.isHidden = !valid
        guard valid else { return }

        let r = workingConfig.rules[selectedRuleIndex]
        if let actIdx = NamingRuleAction.allCases.firstIndex(of: r.action) {
            actionPopup.selectItem(at: actIdx)
        }
        if let scIdx = NamingRuleScope.allCases.firstIndex(of: r.scope) {
            scopePopup.selectItem(at: scIdx)
        }

        findField.stringValue = r.findText
        replaceField.stringValue = r.replaceText
        caseSensitiveCheck.state = r.caseSensitive ? .on : .off
        regexCheck.state = r.useRegex ? .on : .off
        insertField.stringValue = r.insertText
        positionPopup.selectItem(at: r.insertPosition == .prefix ? 0 : 1)
        if let cmIdx = CaseTransformMode.allCases.firstIndex(of: r.caseMode) {
            caseModePopup.selectItem(at: cmIdx)
        }
        numStartField.stringValue = "\(r.numberStart)"
        numDigitsField.stringValue = "\(r.numberDigits)"
        numSepField.stringValue = r.numberSeparator
        trimMaxField.stringValue = "\(r.maxTotalLength)"
        trimStartField.stringValue = "\(r.trimStartCount)"
        trimEndField.stringValue = "\(r.trimEndCount)"
        umlautCheck.state = r.expandGermanUmlauts ? .on : .off

        findRow.isHidden = (r.action != .findReplace)
        replaceRow.isHidden = (r.action != .findReplace && r.action != .replaceSpaces)
        findOptionsRow.isHidden = (r.action != .findReplace)
        insertRow.isHidden = (r.action != .prefixSuffix)
        positionRow.isHidden = (r.action != .prefixSuffix && r.action != .numbering)
        caseModeRow.isHidden = (r.action != .caseChange)
        numRow.isHidden = (r.action != .numbering)
        trimRow.isHidden = (r.action != .trimLength)
        umlautCheck.isHidden = (r.action != .diacriticsAscii)
    }

    private func writeInspectorToSelectedRule() {
        guard selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count else { return }
        var r = workingConfig.rules[selectedRuleIndex]
        r.action = NamingRuleAction.allCases[max(0, actionPopup.indexOfSelectedItem)]
        r.scope = NamingRuleScope.allCases[max(0, scopePopup.indexOfSelectedItem)]
        r.findText = findField.stringValue
        r.replaceText = replaceField.stringValue
        r.caseSensitive = (caseSensitiveCheck.state == .on)
        r.useRegex = (regexCheck.state == .on)
        r.insertText = insertField.stringValue
        r.insertPosition = (positionPopup.indexOfSelectedItem == 0) ? .prefix : .suffix
        r.caseMode = CaseTransformMode.allCases[max(0, caseModePopup.indexOfSelectedItem)]
        r.numberStart = Int(numStartField.stringValue) ?? 1
        r.numberDigits = max(1, min(8, Int(numDigitsField.stringValue) ?? 3))
        r.numberSeparator = numSepField.stringValue
        r.maxTotalLength = max(8, Int(trimMaxField.stringValue) ?? 100)
        r.trimStartCount = max(0, Int(trimStartField.stringValue) ?? 0)
        r.trimEndCount = max(0, Int(trimEndField.stringValue) ?? 0)
        r.expandGermanUmlauts = (umlautCheck.state == .on)

        workingConfig.rules[selectedRuleIndex] = r
        rulesTable.reloadData(forRowIndexes: IndexSet(integer: selectedRuleIndex), columnIndexes: IndexSet(integersIn: 0...1))
        syncInspectorFromSelectedRule()
        refreshPreview()
    }

    private func refreshPreview() {
        previewTable.reloadData()
    }

    // MARK: - Actions

    @objc private func subfolderOptionChanged() {
        var sf = workingConfig.subfolders
        sf.enabled = (subfolderEnableCheck.state == .on)
        sf.includeYear = (subfolderYearCheck.state == .on)
        sf.includeMonth = (subfolderMonthCheck.state == .on)
        sf.includeWeek = (subfolderWeekCheck.state == .on)
        // If user enabled subfolders but unchecked all 3 levels, re-enable Year as sensible default
        if sf.enabled && !sf.includeYear && !sf.includeMonth && !sf.includeWeek {
            sf.includeYear = true
        }
        workingConfig.subfolders = sf
        syncSubfolderControls()
        refreshPreview()
    }

    @objc private func applyPreset() {
        let idx = presetPopup.indexOfSelectedItem - 1
        guard idx >= 0 && idx < NamingConfig.presets.count else { return }
        let keptExportOpts = workingConfig.exportOptions
        workingConfig = NamingConfig.presets[idx].config
        workingConfig.exportOptions = keptExportOpts
        selectedRuleIndex = workingConfig.rules.isEmpty ? -1 : 0
        presetPopup.selectItem(at: 0)
        loadConfigIntoUI()
        refreshPreview()
    }

    @objc private func insertTokenClicked(_ sender: NSButton) {
        let token = sender.title
        let targetField = lastActivePatternField ?? mailPatternField
        targetField.stringValue += token
        workingConfig.mailPattern = mailPatternField.stringValue
        workingConfig.attachmentPattern = attachPatternField.stringValue
        refreshPreview()
    }

    @objc private func addRule() {
        let newRule = NamingRule(enabled: true, action: .findReplace, scope: .all)
        workingConfig.rules.append(newRule)
        selectedRuleIndex = workingConfig.rules.count - 1
        rulesTable.reloadData()
        rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
        syncInspectorFromSelectedRule()
        refreshPreview()
    }

    @objc private func removeRule() {
        guard selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count else { return }
        workingConfig.rules.remove(at: selectedRuleIndex)
        if workingConfig.rules.isEmpty {
            selectedRuleIndex = -1
        } else {
            selectedRuleIndex = min(selectedRuleIndex, workingConfig.rules.count - 1)
        }
        rulesTable.reloadData()
        if selectedRuleIndex >= 0 {
            rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
        }
        syncInspectorFromSelectedRule()
        refreshPreview()
    }

    @objc private func moveRuleUp() {
        guard selectedRuleIndex > 0 && selectedRuleIndex < workingConfig.rules.count else { return }
        workingConfig.rules.swapAt(selectedRuleIndex, selectedRuleIndex - 1)
        selectedRuleIndex -= 1
        rulesTable.reloadData()
        rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
        syncInspectorFromSelectedRule()
        refreshPreview()
    }

    @objc private func moveRuleDown() {
        guard selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count - 1 else { return }
        workingConfig.rules.swapAt(selectedRuleIndex, selectedRuleIndex + 1)
        selectedRuleIndex += 1
        rulesTable.reloadData()
        rulesTable.selectRowIndexes(IndexSet(integer: selectedRuleIndex), byExtendingSelection: false)
        syncInspectorFromSelectedRule()
        refreshPreview()
    }

    @objc private func toggleRuleEnabled(_ sender: NSButton) {
        let row = sender.tag
        guard row >= 0 && row < workingConfig.rules.count else { return }
        workingConfig.rules[row].enabled = (sender.state == .on)
        refreshPreview()
    }

    @objc private func inspectorControlChanged() {
        writeInspectorToSelectedRule()
    }

    @objc private func loadSamplesFromMail() {
        loadFromMailButton.isEnabled = false
        loadFromMailButton.title = "Loading…"
        fetchLiveSamples { [weak self] samples in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loadFromMailButton.isEnabled = true
                self.loadFromMailButton.title = "Load from Apple Mail"
                if !samples.isEmpty {
                    self.previewSamples = samples
                    self.refreshPreview()
                }
            }
        }
    }

    @objc private func resetDefaults() {
        let keptExportOpts = workingConfig.exportOptions
        workingConfig = .defaultConfig
        workingConfig.exportOptions = keptExportOpts
        selectedRuleIndex = -1
        loadConfigIntoUI()
        refreshPreview()
    }

    @objc private func cancelAndClose() {
        window?.orderOut(nil)
        onClose()
    }

    @objc private func saveAndClose() {
        workingConfig.mailPattern = mailPatternField.stringValue
        workingConfig.attachmentPattern = attachPatternField.stringValue
        if selectedRuleIndex >= 0 && selectedRuleIndex < workingConfig.rules.count {
            writeInspectorToSelectedRule()
        }
        NamingConfigStore.save(workingConfig)
        onSave(workingConfig)
        window?.orderOut(nil)
        onClose()
    }

    // MARK: - NSTextFieldDelegate (Live Updates on Every Keystroke)

    func controlTextDidBeginEditing(_ obj: Notification) {
        if let tf = obj.object as? NSTextField, tf === mailPatternField || tf === attachPatternField {
            lastActivePatternField = tf
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if let tf = obj.object as? NSTextField, tf === mailPatternField || tf === attachPatternField {
            lastActivePatternField = tf
            workingConfig.mailPattern = mailPatternField.stringValue
            workingConfig.attachmentPattern = attachPatternField.stringValue
            refreshPreview()
        } else {
            writeInspectorToSelectedRule()
        }
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView.tag == rulesTableTag { return workingConfig.rules.count }
        return previewSamples.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let colId = tableColumn?.identifier.rawValue else { return nil }

        if tableView.tag == rulesTableTag {
            guard row < workingConfig.rules.count else { return nil }
            let rule = workingConfig.rules[row]
            if colId == "enabled" {
                let cb = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleRuleEnabled(_:)))
                cb.state = rule.enabled ? .on : .off
                cb.tag = row
                return cb
            } else {
                let lbl = NSTextField(labelWithString: "\(row + 1). \(rule.summaryTitle)")
                lbl.lineBreakMode = .byTruncatingTail
                lbl.font = NSFont.systemFont(ofSize: 12)
                return lbl
            }
        } else {
            guard row < previewSamples.count else { return nil }
            let sample = previewSamples[row]
            if colId == "src" {
                let lbl = NSTextField(labelWithString: sample.sourceLabel)
                lbl.lineBreakMode = .byTruncatingTail
                lbl.font = NSFont.systemFont(ofSize: 11.5)
                lbl.textColor = .secondaryLabelColor
                return lbl
            } else {
                let subPrefix = workingConfig.subfolders.relativePath(for: sample.context.date)
                let rendered = subPrefix + NamingEngine.renderStem(config: workingConfig, context: sample.context) + sample.fileExtension
                let lbl = NSTextField(labelWithString: rendered)
                lbl.lineBreakMode = .byTruncatingMiddle
                lbl.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
                return lbl
            }
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NSTableView, tv.tag == rulesTableTag else { return }
        selectedRuleIndex = tv.selectedRow
        syncInspectorFromSelectedRule()
    }
}
