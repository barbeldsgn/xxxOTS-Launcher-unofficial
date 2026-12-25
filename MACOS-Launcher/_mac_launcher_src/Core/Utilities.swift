import Foundation
import AppKit
import Darwin

// MARK: - Formatery dat (watkowo bezpieczne)

enum DateFormatters {
    private static let lock = NSLock()
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static let logFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private static let stateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    private static let updateLogFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    static func logTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return logFormatter.string(from: date)
    }

    static func stateTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return stateFormatter.string(from: date)
    }

    static func updateLogTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return updateLogFormatter.string(from: date)
    }
}

// MARK: - Walidacja URL i sciezek BarbelMods

func isAllowedBarbelModsURL(_ raw: String) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed),
          url.scheme?.lowercased() == "https",
          url.user == nil,
          url.password == nil else {
        return false
    }
    for prefix in Tuning.allowedBarbelModsURLPrefixes {
        if trimmed.hasPrefix(prefix) {
            return true
        }
    }
    return false
}

func normalizeBarbelModsRelPath(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\\", with: "/")
    while s.hasPrefix("./") { s.removeFirst(2) }
    while s.hasPrefix("/") { s.removeFirst() }
    guard !s.isEmpty, s.count <= Tuning.maxRelativePathLength else { return nil }
    if s.contains("\0") || s.contains("\r") || s.contains("\n") { return nil }
    let parts = s.split(separator: "/", omittingEmptySubsequences: false)
    for part in parts {
        if part.isEmpty || part == "." || part == ".." {
            return nil
        }
    }
    let withMods = s.lowercased().hasPrefix("mods/") ? s : "mods/\(s)"
    let lower = withMods.lowercased()
    if lower == "mods/xxxotsrc.lua" || lower.hasPrefix("mods/barbel_mods/") {
        return withMods
    }
    return nil
}

func barbelModsUpdateScopeSummary(state: ServerRuntimeState, enableBarbelMods: Bool) -> String? {
    let hasOfficial = !state.hasClientFiles
        || (state.remoteConfig != nil && state.localVersion != state.remoteConfig?.version)
        || state.officialDeltaFilesCount > 0
    let hasBarbel = enableBarbelMods && (state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0)
    let hasEngine = state.gameAppNeedsUpdate

    let barbelLabel: String = {
        if let rv = state.barbelModsRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !rv.isEmpty {
            return rv.lowercased().hasPrefix("v") ? "BarbelMods \(rv)" : "BarbelMods v\(rv)"
        }
        return "BarbelMods"
    }()

    let engineShortLabel: String = {
        if let ev = state.gameAppRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !ev.isEmpty {
            return ev.lowercased().hasPrefix("v") ? "Silnik \(ev)" : "Silnik v\(ev)"
        }
        return "Silnik .app"
    }()

    let engineSoloLabel: String = {
        if let ev = state.gameAppRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !ev.isEmpty {
            return ev.lowercased().hasPrefix("v") ? "Silnik gry \(ev)" : "Silnik gry v\(ev)"
        }
        return "Silnik gry (.app)"
    }()

    if hasOfficial && hasEngine && hasBarbel {
        return "Klient + Silnik + BarbelMods"
    }
    if hasOfficial && hasBarbel {
        return "Klient gry + \(barbelLabel)"
    }
    if hasOfficial && hasEngine {
        return "Klient gry + \(engineShortLabel)"
    }
    if hasEngine && hasBarbel {
        return "\(engineShortLabel) + \(barbelLabel)"
    }
    if hasBarbel {
        return barbelLabel
    }
    if hasEngine {
        return engineSoloLabel
    }
    if hasOfficial {
        return "Klient gry"
    }
    return nil
}

func updateChangelogTabs(state: ServerRuntimeState, enableBarbelMods: Bool) -> [ChangelogTabItem] {
    var tabs: [ChangelogTabItem] = []
    let hasBarbel = enableBarbelMods && (state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0)
    if hasBarbel {
        tabs.append(ChangelogTabItem(source: .barbelMods, targetVersion: state.barbelModsRemoteVersion))
    }
    if state.gameAppNeedsUpdate {
        tabs.append(ChangelogTabItem(source: .gameEngine, targetVersion: state.gameAppRemoteVersion))
    }
    return tabs
}

// MARK: - Sciezki, formatowanie, procesy i zasoby

func sanitizeRelativePath(_ raw: String) -> String? {
    guard !raw.contains("\0") else { return nil }
    let replaced = raw.replacingOccurrences(of: "\\", with: "/")
    let rawSegments = replaced.split(separator: "/", omittingEmptySubsequences: false)
    var clean: [String] = []
    clean.reserveCapacity(rawSegments.count)

    for segSub in rawSegments {
        let seg = String(segSub)
        if seg.isEmpty || seg == "." { continue }
        if seg == ".." || seg.contains("\0") { return nil }
        if clean.isEmpty && seg.count >= 2 {
            let first = seg[seg.startIndex]
            let second = seg[seg.index(after: seg.startIndex)]
            if second == ":" && first.isASCII && first.isLetter {
                return nil
            }
        }
        clean.append(seg)
    }

    guard !clean.isEmpty else { return nil }
    let joined = clean.joined(separator: "/")
    guard !joined.isEmpty, joined.count <= Tuning.maxRelativePathLength else { return nil }
    return joined
}

func isInside(_ child: URL, root: URL) -> Bool {
    let rootPath = root.standardizedFileURL.path
    let childPath = child.standardizedFileURL.path
    let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    return childPath.hasPrefix(prefix)
}

func formatBytes(_ bytes: Int64) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024.0 { return String(format: "%.0f KB", kb) }
    let mb = kb / 1024.0
    return String(format: "%.2f MB", mb)
}

func formatWindowsCount(_ n: Int) -> String {
    if n == 1 { return "1 okno" }
    if n >= 2 && n <= 4 { return "\(n) okna" }
    return "\(n) okien"
}

func readProcessCleanModeEnv(pid: pid_t) -> Bool? {
    guard pid > 0 else { return nil }
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size: Int = 0
    guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0,
          size > MemoryLayout<Int32>.size,
          size <= 2 * 1024 * 1024 else {
        return nil
    }

    var bufSize = size + 1024
    var buf = [UInt8](repeating: 0, count: bufSize)
    guard sysctl(&mib, UInt32(mib.count), &buf, &bufSize, nil, 0) == 0,
          bufSize > MemoryLayout<Int32>.size else {
        return nil
    }

    var argc: Int32 = 0
    withUnsafeMutableBytes(of: &argc) { dst in
        buf.withUnsafeBytes { src in
            if let d = dst.baseAddress, let s = src.baseAddress {
                memcpy(d, s, MemoryLayout<Int32>.size)
            }
        }
    }
    guard argc >= 0 else { return nil }

    var idx = MemoryLayout<Int32>.size
    // Pomiń ścieżkę exec (do pierwszego '\0')
    while idx < bufSize && buf[idx] != 0 { idx += 1 }
    // Pomiń bajty wyrównania '\0'
    while idx < bufSize && buf[idx] == 0 { idx += 1 }

    // Pomiń argc argumentów (argv[0..<argc])
    var skippedArgs: Int32 = 0
    while idx < bufSize && skippedArgs < argc {
        while idx < bufSize && buf[idx] != 0 { idx += 1 }
        if idx < bufSize { idx += 1 }
        skippedArgs += 1
    }

    // Odczytaj zmienne środowiskowe KEY=VALUE zakończone '\0'
    while idx < bufSize {
        if buf[idx] == 0 {
            idx += 1
            continue
        }
        let start = idx
        while idx < bufSize && buf[idx] != 0 { idx += 1 }
        if let entry = String(bytes: buf[start..<idx], encoding: .utf8) {
            if entry == "XXXOTS_CLEAN=1" {
                return true
            }
            if entry == "XXXOTS_CLEAN=0" {
                return false
            }
        }
        idx += 1
    }
    return nil
}

func bundleImage(_ name: String) -> NSImage? {
    guard let resPath = Bundle.main.resourcePath else { return nil }
    return NSImage(contentsOfFile: "\(resPath)/assets/\(name)")
}
