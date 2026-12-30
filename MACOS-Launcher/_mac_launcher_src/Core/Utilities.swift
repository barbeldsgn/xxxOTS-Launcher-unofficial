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

func isAllowedHTTPSURL(_ raw: String, allowedPrefixes: [String]) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
          !trimmed.contains("\\"),
          !trimmed.contains("\0"),
          !trimmed.contains("\r"),
          !trimmed.contains("\n"),
          let comps = URLComponents(string: trimmed),
          let url = comps.url,
          comps.scheme?.lowercased() == "https",
          comps.user == nil,
          comps.password == nil,
          comps.port == nil,
          let host = comps.host?.lowercased(),
          !host.isEmpty else {
        return false
    }

    let rawPercentPath = comps.percentEncodedPath
    let lowerPercentPath = rawPercentPath.lowercased()
    if lowerPercentPath.contains("%2f") || lowerPercentPath.contains("%5c") {
        return false
    }
    let rawSegments = rawPercentPath.split(separator: "/", omittingEmptySubsequences: false)
    for seg in rawSegments {
        let decoded = String(seg).removingPercentEncoding ?? String(seg)
        if decoded == "." || decoded == ".." {
            return false
        }
    }
    for comp in url.pathComponents where comp == "." || comp == ".." {
        return false
    }

    let normalizedPath = url.standardized.path
    for prefix in allowedPrefixes {
        guard let prefixComps = URLComponents(string: prefix),
              let prefixURL = prefixComps.url,
              prefixComps.scheme?.lowercased() == "https",
              prefixComps.port == nil,
              let allowedHost = prefixComps.host?.lowercased(),
              host == allowedHost else {
            continue
        }
        var requiredPrefix = prefixURL.standardized.path
        if !requiredPrefix.hasSuffix("/") {
            requiredPrefix += "/"
        }
        if normalizedPath.hasPrefix(requiredPrefix) {
            return true
        }
    }
    return false
}

func isAllowedBarbelModsURL(_ raw: String) -> Bool {
    isAllowedHTTPSURL(raw, allowedPrefixes: Tuning.allowedBarbelModsURLPrefixes)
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

func resolveMainUpdateActionLabel(state: ServerRuntimeState, enableBarbelMods: Bool) -> String {
    guard state.hasClientFiles else { return "Pobierz grę" }

    let hasOfficial = (state.remoteConfig != nil && state.localVersion != state.remoteConfig?.version)
        || state.officialDeltaFilesCount > 0
    let hasBarbel = enableBarbelMods && (state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0)
    let hasEngine = state.gameAppNeedsUpdate

    if !hasOfficial && hasBarbel && !hasEngine {
        let installedVer = state.barbelModsInstalledVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasBarbelInstalled = (installedVer?.isEmpty == false) || state.barbelModsHasFiles
        return hasBarbelInstalled ? "Aktualizuj BarbelMods" : "Pobierz BarbelMods"
    }
    if !hasOfficial && hasEngine && !hasBarbel {
        return state.hasAppBundle ? "Aktualizuj silnik macOS" : "Pobierz silnik macOS"
    }
    if !hasOfficial && hasEngine && hasBarbel {
        return "Aktualizuj pakiet"
    }
    return "Aktualizuj grę"
}

func barbelModsUpdateScopeSummary(state: ServerRuntimeState, enableBarbelMods: Bool) -> String? {
    // Przed zainstalowaniem podstawki nie pokazujemy dodatkowych zakresów ani nakładek.
    guard state.hasClientFiles else { return nil }

    let hasOfficial = (state.remoteConfig != nil && state.localVersion != state.remoteConfig?.version)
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
        return "Silnik macOS"
    }()

    let engineSoloLabel: String = {
        if let ev = state.gameAppRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !ev.isEmpty {
            return ev.lowercased().hasPrefix("v") ? "Silnik macOS \(ev)" : "Silnik macOS v\(ev)"
        }
        return "Silnik macOS"
    }()

    if hasOfficial && hasEngine && hasBarbel {
        return "Pliki gry + Silnik + BarbelMods"
    }
    if hasOfficial && hasBarbel {
        return "Pliki gry + \(barbelLabel)"
    }
    if hasOfficial && hasEngine {
        return "Pliki gry + \(engineShortLabel)"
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
        return "Pliki gry"
    }
    return nil
}

func updateChangelogTabs(state: ServerRuntimeState, enableBarbelMods: Bool) -> [ChangelogTabItem] {
    guard state.hasClientFiles else { return [] }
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

// MARK: - Statusy ekranu glownego (BarbelMods, Launcher, silnik .app)

enum BarbelModsDisplayTone: Equatable {
    case neutral
    case info
    case warning
    case danger
    case muted
}

struct BarbelModsDisplayState: Equatable {
    let visible: Bool
    let versionText: String
    let lastUpdatedText: String
    let statusText: String?
    let tone: BarbelModsDisplayTone
    let tooltip: String
}

func resolveBarbelModsDisplay(state: ServerRuntimeState, enableBarbelMods: Bool) -> BarbelModsDisplayState {
    // Przed zainstalowaniem podstawki nie pokazujemy statusu ani wiersza BarbelMods.
    guard state.hasClientFiles else {
        return BarbelModsDisplayState(
            visible: false,
            versionText: "brak",
            lastUpdatedText: "—",
            statusText: nil,
            tone: .neutral,
            tooltip: ""
        )
    }

    let installedVer = state.barbelModsInstalledVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanInstalled = (installedVer?.isEmpty == false) ? installedVer : nil
    let hasInstalled = (cleanInstalled != nil) || state.barbelModsHasFiles

    if !enableBarbelMods && !hasInstalled {
        return BarbelModsDisplayState(
            visible: false,
            versionText: "brak",
            lastUpdatedText: "—",
            statusText: nil,
            tone: .neutral,
            tooltip: ""
        )
    }

    let versionText: String = {
        if let v = cleanInstalled {
            return v.lowercased().hasPrefix("v") ? v : "v\(v)"
        }
        return hasInstalled ? "lokalne" : "brak"
    }()
    let rawUpdated = state.barbelModsLastUpdatedText.trimmingCharacters(in: .whitespacesAndNewlines)
    let lastUpdatedText = rawUpdated.isEmpty ? "—" : rawUpdated
    let remoteVerRaw = state.barbelModsRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
    let remoteVer = (remoteVerRaw?.isEmpty == false) ? remoteVerRaw : nil

    if !enableBarbelMods {
        let hasNewerRemote: Bool = {
            guard let rv = remoteVer else { return false }
            guard let iv = cleanInstalled else { return true }
            return compareSemver(rv, iv) > 0
        }()
        let statusText = hasNewerRemote ? "Pominięty · wyłączony" : "Wyłączony · lokalne"
        let tooltip: String = {
            if let rv = remoteVer, hasNewerRemote {
                return "BarbelMods wyłączony w ustawieniach — pozostawiono lokalną wersję \(versionText), pominięto aktualizację do v\(rv)."
            }
            return "BarbelMods wyłączony w ustawieniach — pliki nakładki (\(versionText)) pozostały na dysku bez automatycznych aktualizacji."
        }()
        return BarbelModsDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: statusText,
            tone: hasNewerRemote ? .warning : .muted,
            tooltip: tooltip
        )
    }

    if let err = state.barbelModsError, !err.isEmpty {
        return BarbelModsDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Pominięty (błąd)",
            tone: .danger,
            tooltip: "Nie udało się sprawdzić aktualizacji BarbelMods: \(err)"
        )
    }

    let hasDelta = state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0
    if !hasInstalled {
        return BarbelModsDisplayState(
            visible: true,
            versionText: "brak",
            lastUpdatedText: "—",
            statusText: state.isChecking && remoteVer == nil ? "Sprawdzanie..." : "Do pobrania",
            tone: .info,
            tooltip: remoteVer != nil
                ? "BarbelMods v\(remoteVer!) zostanie pobrany razem z aktualizacją klienta."
                : "BarbelMods włączony — zostanie pobrany przy instalacji lub aktualizacji klienta."
        )
    }

    let newerAvailable = (remoteVer != nil && cleanInstalled != nil && compareSemver(remoteVer!, cleanInstalled!) > 0)
    if hasDelta || newerAvailable {
        return BarbelModsDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Aktualizacja",
            tone: .info,
            tooltip: remoteVer != nil
                ? "Dostępna aktualizacja BarbelMods: \(versionText) → v\(remoteVer!)."
                : "Wykryto zmiany w plikach BarbelMods do zsynchronizowania."
        )
    }

    return BarbelModsDisplayState(
        visible: true,
        versionText: versionText,
        lastUpdatedText: lastUpdatedText,
        statusText: nil,
        tone: .neutral,
        tooltip: "BarbelMods \(versionText) (ostatnia aktualizacja: \(lastUpdatedText))."
    )
}

enum LauncherStatusKind: Equatable {
    case upToDate
    case skipped
    case stopped
    case skippedAndStopped
}

struct LauncherStatusDisplay: Equatable {
    let kind: LauncherStatusKind
    let label: String
    let tooltip: String
    let showUpdateButton: Bool
}

func resolveLauncherStatusDisplay(
    autoCheckLauncherUpdates: Bool,
    currentVersion: String,
    availableUpdateVersion: String?,
    skippedLauncherVersion: String?
) -> LauncherStatusDisplay {
    let hasNewerSkipped: Bool = {
        guard let sv = skippedLauncherVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !sv.isEmpty else {
            return false
        }
        return compareSemver(sv, currentVersion) > 0
    }()
    let hasNewerAvailable: Bool = {
        guard let av = availableUpdateVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !av.isEmpty else {
            return false
        }
        return compareSemver(av, currentVersion) > 0
    }()

    if !autoCheckLauncherUpdates {
        if hasNewerSkipped || hasNewerAvailable {
            let targetVer = availableUpdateVersion ?? skippedLauncherVersion ?? ""
            return LauncherStatusDisplay(
                kind: .skippedAndStopped,
                label: "Pominięto i zatrzymano",
                tooltip: "Aktualizacja launchera do v\(targetVer) została pominięta, a automatyczne sprawdzanie aktualizacji launchera jest wyłączone w Ustawieniach.",
                showUpdateButton: false
            )
        }
        return LauncherStatusDisplay(
            kind: .stopped,
            label: "Zatrzymano",
            tooltip: "Automatyczne sprawdzanie aktualizacji launchera jest wyłączone w Ustawieniach.",
            showUpdateButton: false
        )
    }

    if hasNewerAvailable, let av = availableUpdateVersion {
        return LauncherStatusDisplay(
            kind: .skipped,
            label: "Pominięto",
            tooltip: "Dostępna nowa wersja launchera v\(av) (obecnie v\(currentVersion)). Kliknij Aktualizacja, aby zainstalować.",
            showUpdateButton: true
        )
    }

    return LauncherStatusDisplay(
        kind: .upToDate,
        label: "Aktualny",
        tooltip: "Launcher v\(currentVersion) jest aktualny.",
        showUpdateButton: false
    )
}

enum MacGameAppStatusKind: Equatable {
    case upToDate
    case updateAvailable
    case updating
    case deferred
    case stopped
    case skippedAndStopped
}

struct MacGameAppDisplayState: Equatable {
    let visible: Bool
    let versionText: String
    let lastUpdatedText: String
    let statusText: String
    let kind: MacGameAppStatusKind
    let tooltip: String
}

func resolveMacGameAppDisplay(
    appName: String,
    state: ServerRuntimeState,
    autoUpdateGameApp: Bool,
    gameAppUpdateStage: GameAppUpdateStage
) -> MacGameAppDisplayState {
    guard state.hasClientFiles && state.hasAppBundle else {
        return MacGameAppDisplayState(
            visible: false,
            versionText: "brak",
            lastUpdatedText: "—",
            statusText: "Brak",
            kind: .stopped,
            tooltip: "\(appName) nie jest jeszcze zainstalowany."
        )
    }

    let rawVer = state.gameAppInstalledVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
    let versionText: String = {
        if let v = rawVer, !v.isEmpty {
            return v.lowercased().hasPrefix("v") ? v : "v\(v)"
        }
        return "lokalna"
    }()
    let rawDate = state.gameAppLastUpdatedText.trimmingCharacters(in: .whitespacesAndNewlines)
    let lastUpdatedText = rawDate.isEmpty ? "—" : rawDate
    let remoteRaw = state.gameAppRemoteVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
    let remoteSuffix: String = {
        if let rv = remoteRaw, !rv.isEmpty {
            return rv.lowercased().hasPrefix("v") ? " (\(rv))" : " (v\(rv))"
        }
        return ""
    }()

    if gameAppUpdateStage.isActive {
        return MacGameAppDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Aktualizacja...",
            kind: .updating,
            tooltip: "Trwa aktualizacja paczki \(appName)\(remoteSuffix)."
        )
    }

    if gameAppUpdateStage == .deferredRunning {
        return MacGameAppDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Wstrzymana",
            kind: .deferred,
            tooltip: "Aktualizacja \(appName)\(remoteSuffix) czeka na zamknięcie uruchomionych okien gry."
        )
    }

    if !autoUpdateGameApp {
        if state.gameAppHasRemoteUpdate {
            return MacGameAppDisplayState(
                visible: true,
                versionText: versionText,
                lastUpdatedText: lastUpdatedText,
                statusText: "Pominięto i zatrzymano",
                kind: .skippedAndStopped,
                tooltip: "Pominięto aktualizację \(appName)\(remoteSuffix) — automatyczne aktualizacje paczki .app są wyłączone w Ustawieniach."
            )
        }
        return MacGameAppDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Zatrzymana",
            kind: .stopped,
            tooltip: "Automatyczne aktualizacje \(appName) są wyłączone w Ustawieniach (zainstalowano: \(versionText), zaktualizowano: \(lastUpdatedText))."
        )
    }

    if state.gameAppNeedsUpdate {
        return MacGameAppDisplayState(
            visible: true,
            versionText: versionText,
            lastUpdatedText: lastUpdatedText,
            statusText: "Aktualizacja",
            kind: .updateAvailable,
            tooltip: "Dostępna nowa wersja silnika \(appName)\(remoteSuffix) — zostanie podmieniona przy aktualizacji."
        )
    }

    return MacGameAppDisplayState(
        visible: true,
        versionText: versionText,
        lastUpdatedText: lastUpdatedText,
        statusText: "Aktualny",
        kind: .upToDate,
        tooltip: "\(appName) \(versionText) jest aktualny (zaktualizowano: \(lastUpdatedText))."
    )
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
    let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
    let childPath = child.resolvingSymlinksInPath().standardizedFileURL.path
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

/// Czy paczka .app leży bezpośrednio w folderze klienta (a nie jest kopią gry z innego miejsca)
func isAppBundle(_ bundleURL: URL?, directlyIn folder: URL) -> Bool {
    guard let bundleURL else { return false }
    let parent = bundleURL.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path
    return parent.caseInsensitiveCompare(folder.resolvingSymlinksInPath().standardizedFileURL.path) == .orderedSame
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
