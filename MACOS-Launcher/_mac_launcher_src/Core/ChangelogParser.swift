import Foundation

// MARK: - Modele i parser changeloga Markdown (Launcher, BarbelMods, game.app)

enum ChangelogSource: String, Identifiable, Equatable, Hashable {
    case launcher
    case barbelMods
    case gameEngine

    var id: String { rawValue }

    var modalTitle: String {
        switch self {
        case .launcher: return "Zmiany launchera"
        case .barbelMods: return "Zmiany BarbelMods"
        case .gameEngine: return "Zmiany silnika game.app"
        }
    }

    var tabLabel: String {
        switch self {
        case .launcher: return "Launcher"
        case .barbelMods: return "BarbelMods"
        case .gameEngine: return "Silnik game.app"
        }
    }

    var sfSymbol: String {
        switch self {
        case .launcher: return "arrow.down.circle.fill"
        case .barbelMods: return "puzzlepiece.extension.fill"
        case .gameEngine: return "cpu"
        }
    }

    var rawURLString: String {
        switch self {
        case .launcher: return Tuning.launcherChangelogRawURL
        case .barbelMods: return Tuning.barbelModsChangelogRawURL
        case .gameEngine: return Tuning.gameEngineChangelogRawURL
        }
    }

    var webURLString: String {
        switch self {
        case .launcher: return Tuning.launcherChangelogWebURL
        case .barbelMods: return Tuning.barbelModsChangelogWebURL
        case .gameEngine: return Tuning.gameEngineChangelogWebURL
        }
    }
}

struct ChangelogTabItem: Identifiable, Equatable {
    let source: ChangelogSource
    let targetVersion: String?

    var id: String { source.rawValue }
}

struct ChangelogModalRequest: Identifiable, Equatable {
    let id = UUID()
    let tabs: [ChangelogTabItem]
    let initialSource: ChangelogSource
    let isUltraAccent: Bool
}

enum ChangelogInlineSpan: Equatable {
    case text(String)
    case bold(String)
    case code(String)
}

enum ChangelogBlock: Identifiable, Equatable {
    case sectionHeading(id: Int, text: String)
    case subHeading(id: Int, text: String)
    case bullet(id: Int, spans: [ChangelogInlineSpan])
    case subBullet(id: Int, spans: [ChangelogInlineSpan])
    case paragraph(id: Int, spans: [ChangelogInlineSpan])
    case divider(id: Int)

    var id: Int {
        switch self {
        case .sectionHeading(let id, _): return id
        case .subHeading(let id, _): return id
        case .bullet(let id, _): return id
        case .subBullet(let id, _): return id
        case .paragraph(let id, _): return id
        case .divider(let id): return id
        }
    }
}

struct ParsedChangelogSection: Equatable {
    let version: String
    let date: String?
    let platformBadge: String?
    let blocks: [ChangelogBlock]
    let isFallbackMetadata: Bool
}

enum ChangelogLoadState: Equatable {
    case idle
    case loading
    case loaded(ParsedChangelogSection)
    case error(String)
}

enum ChangelogMarkdownParser {
    private enum PlatformTag {
        case shared
        case macos
        case windows
        case generic
    }

    private struct RawVersionSection {
        let version: String
        let date: String?
        let platform: PlatformTag
        let body: String
    }

    private static let versionHeadingRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^##\s+.*?`?v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.\-]+)?)`?(?:\s*\[([^\]]+)\])?.*$"#,
        options: []
    )

    private static let htmlAnchorRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<a\s+[^>]*>.*?</a>"#,
        options: [.caseInsensitive]
    )

    private static let markdownLinkRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[([^\]]+)\]\((https?://[^)]+)\)"#,
        options: []
    )

    static func normalizeVersion(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return nil
        }
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    static func parseLatestSection(
        markdown: String,
        source: ChangelogSource,
        targetVersion: String?
    ) -> ParsedChangelogSection? {
        let sections = extractVersionSections(from: markdown)
        guard !sections.isEmpty else { return nil }

        let normalizedTarget = normalizeVersion(targetVersion)

        if source == .gameEngine {
            let gameSections: [(section: RawVersionSection, subBody: String)] = sections.compactMap { section in
                guard section.platform == .shared || section.platform == .macos || section.platform == .generic else {
                    return nil
                }
                guard let subBody = extractGameEngineSubsection(from: section.body) else {
                    return nil
                }
                return (section, subBody)
            }
            guard !gameSections.isEmpty else { return nil }

            let chosenPair: (section: RawVersionSection, subBody: String) = {
                if let target = normalizedTarget,
                   let exact = gameSections.first(where: { compareSemver($0.section.version, target) == 0 }) {
                    return exact
                }
                return gameSections[0]
            }()

            let blocks = parseBlocks(from: chosenPair.subBody, filterWindowsSubsections: false)
            return ParsedChangelogSection(
                version: chosenPair.section.version,
                date: chosenPair.section.date,
                platformBadge: "macOS game.app",
                blocks: blocks,
                isFallbackMetadata: false
            )
        }

        let selected: RawVersionSection? = {
            if source == .launcher {
                if let target = normalizedTarget {
                    let matching = sections.filter { compareSemver($0.version, target) == 0 }
                    if let macOrShared = matching.first(where: { $0.platform == .shared || $0.platform == .macos }) {
                        return macOrShared
                    }
                    if let anyMatch = matching.first {
                        return anyMatch
                    }
                }
                if let latestMacOrShared = sections.first(where: { $0.platform == .shared || $0.platform == .macos }) {
                    return latestMacOrShared
                }
                return sections.first
            } else {
                if let target = normalizedTarget,
                   let exact = sections.first(where: { compareSemver($0.version, target) == 0 }) {
                    return exact
                }
                return sections.first
            }
        }()

        guard let chosen = selected else { return nil }
        let shouldFilterWindows = (source == .launcher && chosen.platform != .windows)
        let blocks = parseBlocks(from: chosen.body, filterWindowsSubsections: shouldFilterWindows)
        let badge: String? = {
            switch chosen.platform {
            case .shared: return "macOS & Windows"
            case .macos: return "macOS"
            case .windows: return "Windows"
            case .generic: return nil
            }
        }()

        return ParsedChangelogSection(
            version: chosen.version,
            date: chosen.date,
            platformBadge: badge,
            blocks: blocks,
            isFallbackMetadata: false
        )
    }

    static func fallbackGameEngineSection(
        manifest: MacClientManifestJSON?,
        localVersion: String?,
        localBuildDate: String?
    ) -> ParsedChangelogSection {
        let version = normalizeVersion(manifest?.version)
            ?? normalizeVersion(localVersion)
            ?? "1.0.0"
        let rawDate = manifest?.buildDate ?? localBuildDate
        let shortDate: String? = {
            guard let d = rawDate?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty else { return nil }
            return d.count >= 10 ? String(d.prefix(10)) : d
        }()

        var blocks: [ChangelogBlock] = []
        var nextId = 1
        blocks.append(.sectionHeading(id: nextId, text: "Informacje o wydaniu silnika game.app"))
        nextId += 1

        var bullets: [[ChangelogInlineSpan]] = [
            [.bold("Wersja szablonu: "), .code("v\(version)")]
        ]
        if let d = shortDate {
            bullets.append([.bold("Data buildu: "), .code(d)])
        }
        if let arch = manifest?.arch, !arch.isEmpty {
            let minOS = manifest?.minMacOS.map { " (macOS \($0)+)" } ?? ""
            bullets.append([.bold("Architektura: "), .code(arch), .text(minOS)])
        }
        if let commit = manifest?.otclientCommit, !commit.isEmpty {
            bullets.append([.bold("Baza opentibiabr/otclient: "), .code(String(commit.prefix(12)))])
        }
        if let size = manifest?.templateSize, size > 0 {
            bullets.append([.bold("Rozmiar archiwum: "), .code(formatBytes(size))])
        }

        for spans in bullets {
            blocks.append(.bullet(id: nextId, spans: spans))
            nextId += 1
        }

        blocks.append(.paragraph(
            id: nextId,
            spans: [.text("Szczegółowy opis zmian nie był chwilowo dostępny — otwórz pełną historię na GitHubie przyciskiem poniżej.")]
        ))

        return ParsedChangelogSection(
            version: version,
            date: shortDate,
            platformBadge: "macOS arm64",
            blocks: blocks,
            isFallbackMetadata: true
        )
    }

    private static func extractVersionSections(from markdown: String) -> [RawVersionSection] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        struct HeaderHit {
            let lineIndex: Int
            let version: String
            let date: String?
            let platform: PlatformTag
        }

        var hits: [HeaderHit] = []
        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("## ") else { continue }
            guard let regex = versionHeadingRegex else { continue }
            let ns = trimmed as NSString
            let range = NSRange(location: 0, length: ns.length)
            guard let match = regex.firstMatch(in: trimmed, options: [], range: range),
                  match.numberOfRanges >= 2 else {
                continue
            }
            let verRange = match.range(at: 1)
            guard verRange.location != NSNotFound else { continue }
            let ver = ns.substring(with: verRange)

            var dateStr: String? = nil
            if match.numberOfRanges >= 3 {
                let dRange = match.range(at: 2)
                if dRange.location != NSNotFound {
                    let d = ns.substring(with: dRange).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !d.isEmpty { dateStr = d }
                }
            }

            let lower = trimmed.lowercased()
            let platform: PlatformTag
            if trimmed.contains("🌐") || (lower.contains("macos") && lower.contains("windows")) {
                platform = .shared
            } else if trimmed.contains("🍎") || lower.contains("macos") {
                platform = .macos
            } else if trimmed.contains("🪟") || lower.contains("windows") {
                platform = .windows
            } else {
                platform = .generic
            }

            hits.append(HeaderHit(lineIndex: idx, version: ver, date: dateStr, platform: platform))
        }

        var result: [RawVersionSection] = []
        for i in 0..<hits.count {
            let startLine = hits[i].lineIndex + 1
            let endLine = (i + 1 < hits.count) ? hits[i + 1].lineIndex : lines.count
            guard startLine <= endLine else { continue }
            var slice = Array(lines[startLine..<endLine])
            while let last = slice.last {
                let t = last.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t == "---" || t.hasPrefix("<a id=") {
                    slice.removeLast()
                } else {
                    break
                }
            }
            let body = slice.joined(separator: "\n")
            result.append(RawVersionSection(
                version: hits[i].version,
                date: hits[i].date,
                platform: hits[i].platform,
                body: body
            ))
        }
        return result
    }

    private static func stripHTMLAnchors(_ line: String) -> String {
        guard let regex = htmlAnchorRegex else { return line }
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.stringByReplacingMatches(in: line, options: [], range: range, withTemplate: "")
    }

    private static func isWindowsOnlySubsectionHeading(_ heading: String) -> Bool {
        let lower = heading.lowercased()
        let hasMac = heading.contains("🍎") || lower.contains("macos")
        let hasShared = heading.contains("🌐") || lower.contains("wspóln") || lower.contains("wspoln")
        if hasMac || hasShared {
            return false
        }
        return heading.contains("🪟") || lower.contains("windows")
    }

    private static func isGameEngineSubsectionHeading(_ heading: String) -> Bool {
        let lower = heading.lowercased()
        return heading.contains("🧩") || lower.contains("game.app") || lower.contains("custom otclient")
    }

    private static func extractGameEngineSubsection(from body: String) -> String? {
        let lines = body.components(separatedBy: "\n")
        var collecting = false
        var collected: [String] = []

        for rawLine in lines {
            let trimmed = stripHTMLAnchors(rawLine).trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("### ") {
                let headingText = cleanHeadingText(String(trimmed.dropFirst(4)))
                if collecting {
                    break
                }
                if isGameEngineSubsectionHeading(headingText) {
                    collecting = true
                }
                continue
            }
            if collecting && trimmed.hasPrefix("## ") {
                break
            }
            if collecting {
                collected.append(rawLine)
            }
        }

        while let first = collected.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
            collected.removeFirst()
        }
        while let last = collected.last {
            let t = last.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t == "---" {
                collected.removeLast()
            } else {
                break
            }
        }

        let joined = collected.joined(separator: "\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    private static func cleanHeadingText(_ raw: String) -> String {
        var s = stripMarkdownLinks(raw)
        s = s.replacingOccurrences(of: "`", with: "")
        s = s.replacingOccurrences(of: "**", with: "")
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func parseBlocks(from body: String, filterWindowsSubsections: Bool) -> [ChangelogBlock] {
        let lines = body.components(separatedBy: "\n")
        var blocks: [ChangelogBlock] = []
        var nextId = 1
        var skippingOtherPlatform = false

        for rawLine in lines {
            let cleaned = stripHTMLAnchors(rawLine)
            let trimmed = cleaned.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("### ") {
                let text = cleanHeadingText(String(trimmed.dropFirst(4)))
                if filterWindowsSubsections && isWindowsOnlySubsectionHeading(text) {
                    skippingOtherPlatform = true
                    continue
                }
                skippingOtherPlatform = false
                if !text.isEmpty {
                    blocks.append(.sectionHeading(id: nextId, text: text))
                    nextId += 1
                }
                continue
            }

            if trimmed.hasPrefix("## ") {
                let text = cleanHeadingText(String(trimmed.dropFirst(3)))
                if filterWindowsSubsections && isWindowsOnlySubsectionHeading(text) {
                    skippingOtherPlatform = true
                    continue
                }
                skippingOtherPlatform = false
                if !text.isEmpty {
                    blocks.append(.sectionHeading(id: nextId, text: text))
                    nextId += 1
                }
                continue
            }

            if skippingOtherPlatform {
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                if case .divider = blocks.last { continue }
                if !blocks.isEmpty {
                    blocks.append(.divider(id: nextId))
                    nextId += 1
                }
                continue
            }

            if trimmed.hasPrefix("#### ") {
                let text = cleanHeadingText(String(trimmed.dropFirst(5)))
                if !text.isEmpty {
                    blocks.append(.subHeading(id: nextId, text: text))
                    nextId += 1
                }
                continue
            }

            let leadingSpaces = cleaned.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { acc, ch in
                acc + (ch == "\t" ? 2 : 1)
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                let content = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !content.isEmpty {
                    let spans = parseInlineSpans(content)
                    if leadingSpaces >= 2 {
                        blocks.append(.subBullet(id: nextId, spans: spans))
                    } else {
                        blocks.append(.bullet(id: nextId, spans: spans))
                    }
                    nextId += 1
                }
                continue
            }

            // Cytaty > i zwykły akapit
            let paraText = trimmed.hasPrefix("> ")
                ? String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                : trimmed
            if !paraText.isEmpty {
                blocks.append(.paragraph(id: nextId, spans: parseInlineSpans(paraText)))
                nextId += 1
            }
        }

        if case .divider = blocks.last {
            blocks.removeLast()
        }

        return blocks
    }

    static func parseInlineSpans(_ input: String) -> [ChangelogInlineSpan] {
        // Konwertuj ewentualne linki Markdown [tekst](url) na sam tekst (bezpiecznie, bez HTML)
        let text = stripMarkdownLinks(input)
        var spans: [ChangelogInlineSpan] = []
        var buffer = ""
        let chars = Array(text)
        var i = 0

        func flushBuffer() {
            if !buffer.isEmpty {
                spans.append(.text(buffer))
                buffer = ""
            }
        }

        while i < chars.count {
            // Inline code `...`
            if chars[i] == "`" {
                var j = i + 1
                while j < chars.count && chars[j] != "`" { j += 1 }
                if j < chars.count && j > i + 1 {
                    flushBuffer()
                    spans.append(.code(String(chars[(i + 1)..<j])))
                    i = j + 1
                    continue
                }
            }

            // Bold **...** (z obsługą zagnieżdżonego `code`)
            if i + 1 < chars.count && chars[i] == "*" && chars[i + 1] == "*" {
                var j = i + 2
                while j + 1 < chars.count && !(chars[j] == "*" && chars[j + 1] == "*") {
                    j += 1
                }
                if j + 1 < chars.count && j > i + 2 {
                    flushBuffer()
                    let boldInner = Array(chars[(i + 2)..<j])
                    var bIdx = 0
                    var boldBuf = ""
                    while bIdx < boldInner.count {
                        if boldInner[bIdx] == "`" {
                            var cEnd = bIdx + 1
                            while cEnd < boldInner.count && boldInner[cEnd] != "`" { cEnd += 1 }
                            if cEnd < boldInner.count && cEnd > bIdx + 1 {
                                if !boldBuf.isEmpty {
                                    spans.append(.bold(boldBuf))
                                    boldBuf = ""
                                }
                                spans.append(.code(String(boldInner[(bIdx + 1)..<cEnd])))
                                bIdx = cEnd + 1
                                continue
                            }
                        }
                        boldBuf.append(boldInner[bIdx])
                        bIdx += 1
                    }
                    if !boldBuf.isEmpty {
                        spans.append(.bold(boldBuf))
                    }
                    i = j + 2
                    continue
                }
            }

            buffer.append(chars[i])
            i += 1
        }
        flushBuffer()
        return spans.isEmpty ? [.text(text)] : spans
    }

    private static func stripMarkdownLinks(_ input: String) -> String {
        guard let regex = markdownLinkRegex else {
            return input
        }
        let ns = input as NSString
        return regex.stringByReplacingMatches(
            in: input,
            options: [],
            range: NSRange(location: 0, length: ns.length),
            withTemplate: "$1"
        )
    }
}
