import SwiftUI
import AppKit
import Foundation
import Combine
import CryptoKit
import Compression
import Darwin

// MARK: - Strojenie i stale

private enum Tuning {
    static var currentLauncherVersion: String {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "1.1.0" : raw
    }
    static var userAgent: String { "XXXOTS-Mac-Launcher/\(currentLauncherVersion)" }
    static let launcherManifestURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/launcher-manifest.json"
    static let launcherReleasesURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest"
    static let maxLauncherManifestBytes: Int64 = 1_048_576
    static let maxLauncherZipBytes: Int64 = 536_870_912
    static let startupCheckTimeout: TimeInterval = 5.0
    static let offlineRetryInterval: TimeInterval = 4.0
    static let celebrationDuration: TimeInterval = 1.65
    static let minSelfUpdateStageDuration: TimeInterval = 0.35
    /// URL zdalnego manifestu szablonu klienta macOS (`mac_client.json`, np. GitHub Releases / raw).
    /// Pozostaw pusty (""), aby korzystać wyłącznie z lokalnego szablonu (`OTClientTemplate.app.zip`).
    ///
    /// Docelowy format JSON (`mac_client.json`):
    /// {
    ///   "version": "1.0.0",
    ///   "arch": "arm64",
    ///   "templateUrl": "https://...",
    ///   "templateSha256": "...",
    ///   "supportedExeSha256": { "long": "...", "ultra": "..." } // lub pojedynczy String
    /// }
    static let macClientManifestURL: String = ""
    static let emptySHA256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    static let maxLogLines = 250
    static let minRefreshDelay: TimeInterval = 0.55
    static let completedBannerDuration: TimeInterval = 1.4
    static let batchMaxGapBytes: Int64 = 65_536
    static let batchMaxSizeBytes: Int64 = 8_388_608
    static let maxConcurrentDownloads = 6
    static let maxManifestFileSize: Int64 = 4_294_967_296
    static let maxGunzipSize = 268_435_456
    static let maxTemplateZipSize: Int64 = 536_870_912
    static let maxRelativePathLength = 1024
    static let httpRequestTimeout: TimeInterval = 45
    static let httpResourceTimeout: TimeInterval = 900
    static let resolveTimeout: TimeInterval = 20
    static let defaultShellTimeout: TimeInterval = 120
    static let dittoShellTimeout: TimeInterval = 600
    static let codesignVerifyTimeout: TimeInterval = 60
    static let runningFallbackInterval: TimeInterval = 15.0
    static let runningFallbackTolerance: TimeInterval = 3.0
    static let runningDebounceDelay: TimeInterval = 0.2
    static let updateLogTailBytes: UInt64 = 65_536
    static let shaChunkSize = 1024 * 1024
    static let streamDecodeBufferSize = 262_144
    static let progressThrottleInterval: TimeInterval = 0.1
    static let retryBackoffs: [TimeInterval] = [0.6, 1.8]
    static let launchActivateDelay: TimeInterval = 0.45
}

// MARK: - Modele JSON i logow

struct LauncherConfigJSON: Decodable {
    let otclient: OTClientConfigJSON
}

struct OTClientConfigJSON: Decodable {
    let version: String
    let url: String
    let sha256: String
    let filesUrl: String?
    let filesSha256: String?
    let executable: String?
    let folder: String?
    let sizeMb: Int?
}

struct FileManifestJSON: Decodable {
    let emptyDirs: [String]?
    let files: [RemoteFileEntry]
}

struct RemoteFileEntry: Decodable {
    let p: String
    let s: Int
    let h: String
    let o: Int64
    let c: Int
    let m: Int
}

struct VersionStateJSON: Codable {
    var version: String
    var updatedAt: String?
}

enum SupportedExeSha256Value: Decodable {
    case single(String)
    case map([String: String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let dict = try? container.decode([String: String].self) {
            self = .map(dict)
        } else if let str = try? container.decode(String.self) {
            self = .single(str)
        } else {
            self = .map([:])
        }
    }

    func sha256(for serverId: String) -> String? {
        switch self {
        case .single(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .map(let dict):
            if let direct = dict[serverId]?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
                return direct
            }
            let lowerId = serverId.lowercased()
            for (k, v) in dict where k.lowercased() == lowerId {
                let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            return nil
        }
    }
}

struct MacClientManifestJSON: Decodable {
    let version: String
    let arch: String
    let templateUrl: String
    let templateSha256: String
    let supportedExeSha256: SupportedExeSha256Value?
}

struct LauncherManifestJSON: Decodable {
    let version: String
    let macos: LauncherMacOSAssetJSON?
}

struct LauncherMacOSAssetJSON: Decodable {
    let zipUrl: String
    let zipSha256: String
    let zipSize: Int64?
    let filesUrl: String
    let filesSha256: String
}

struct LauncherUpdateInfo: Equatable {
    let version: String
    let currentVersion: String
    let zipUrl: String
    let zipSha256: String
    let zipSize: Int64?
    let filesUrl: String
    let filesSha256: String
    let estimatedDeltaBytes: Int64?

    var downloadBytes: Int64 {
        if let delta = estimatedDeltaBytes, delta > 0 { return delta }
        if let full = zipSize, full > 0 { return full }
        return 0
    }
}

struct PendingUpdateCelebration: Codable, Equatable {
    var fromVersion: String
    var toVersion: String
}

enum LauncherStartupPhase: Equatable {
    case celebration
    case checking
    case offline
    case updateAvailable
    case updating
    case ready
}

func compareSemver(_ lhs: String, _ rhs: String) -> Int {
    func parse(_ raw: String) -> (nums: [Int], prerelease: String?) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        let mainPart: String
        let pre: String?
        if let dashIdx = s.firstIndex(of: "-") {
            mainPart = String(s[..<dashIdx])
            let p = String(s[s.index(after: dashIdx)...])
            pre = p.isEmpty ? nil : p
        } else {
            mainPart = s
            pre = nil
        }
        let nums = mainPart.split(separator: ".").map { Int($0) ?? 0 }
        return (nums.isEmpty ? [0] : nums, pre)
    }

    let a = parse(lhs)
    let b = parse(rhs)
    let count = max(a.nums.count, b.nums.count)
    for i in 0..<count {
        let av = i < a.nums.count ? a.nums[i] : 0
        let bv = i < b.nums.count ? b.nums[i] : 0
        if av != bv {
            return av < bv ? -1 : 1
        }
    }
    switch (a.prerelease, b.prerelease) {
    case (nil, nil): return 0
    case (.some, nil): return -1
    case (nil, .some): return 1
    case (.some(let ap), .some(let bp)):
        if ap == bp { return 0 }
        return ap < bp ? -1 : 1
    }
}

struct AppPatchOptions: Codable, Equatable {
    var fixMouseScaling: Bool = true
    var customMcForceExit: Bool = true
    var swapCtrlCmd: Bool = true
    var rotateCtrlOnly: Bool = true
    var separateHotkeyMods: Bool = true
    var keepCmdTextShortcuts: Bool = true
    var allowCtrlTextShortcuts: Bool = true
    var blockCtrlArrows: Bool = true
    var autoCloseOnPlay: Bool = false
    var reactivateOnClientsClosed: Bool = true
    var relaunchOnClientsClosed: Bool = false
    var enableAnimations: Bool = true
    var autoCheckLauncherUpdates: Bool = true
    var defaultServerId: String = "long"
    var singleServerMode: Bool = false

    enum CodingKeys: String, CodingKey {
        case fixMouseScaling, customMcForceExit, swapCtrlCmd, rotateCtrlOnly, separateHotkeyMods, keepCmdTextShortcuts, allowCtrlTextShortcuts, blockCtrlArrows, autoCloseOnPlay, reactivateOnClientsClosed, relaunchOnClientsClosed, enableAnimations, autoCheckLauncherUpdates, defaultServerId, singleServerMode
    }

    init(
        fixMouseScaling: Bool = true,
        customMcForceExit: Bool = true,
        swapCtrlCmd: Bool = true,
        rotateCtrlOnly: Bool = true,
        separateHotkeyMods: Bool = true,
        keepCmdTextShortcuts: Bool = true,
        allowCtrlTextShortcuts: Bool = true,
        blockCtrlArrows: Bool = true,
        autoCloseOnPlay: Bool = false,
        reactivateOnClientsClosed: Bool = true,
        relaunchOnClientsClosed: Bool = false,
        enableAnimations: Bool = true,
        autoCheckLauncherUpdates: Bool = true,
        defaultServerId: String = "long",
        singleServerMode: Bool = false
    ) {
        self.fixMouseScaling = fixMouseScaling
        self.customMcForceExit = customMcForceExit
        self.swapCtrlCmd = swapCtrlCmd
        self.rotateCtrlOnly = rotateCtrlOnly
        self.separateHotkeyMods = separateHotkeyMods
        self.keepCmdTextShortcuts = keepCmdTextShortcuts
        self.allowCtrlTextShortcuts = allowCtrlTextShortcuts
        self.blockCtrlArrows = blockCtrlArrows
        self.autoCloseOnPlay = autoCloseOnPlay
        self.reactivateOnClientsClosed = reactivateOnClientsClosed
        self.relaunchOnClientsClosed = relaunchOnClientsClosed
        self.enableAnimations = enableAnimations
        self.autoCheckLauncherUpdates = autoCheckLauncherUpdates
        self.defaultServerId = (defaultServerId == "ultra") ? "ultra" : "long"
        self.singleServerMode = singleServerMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fixMouseScaling = try c.decodeIfPresent(Bool.self, forKey: .fixMouseScaling) ?? true
        customMcForceExit = try c.decodeIfPresent(Bool.self, forKey: .customMcForceExit) ?? true
        swapCtrlCmd = try c.decodeIfPresent(Bool.self, forKey: .swapCtrlCmd) ?? true
        rotateCtrlOnly = try c.decodeIfPresent(Bool.self, forKey: .rotateCtrlOnly) ?? true
        separateHotkeyMods = try c.decodeIfPresent(Bool.self, forKey: .separateHotkeyMods) ?? true
        keepCmdTextShortcuts = try c.decodeIfPresent(Bool.self, forKey: .keepCmdTextShortcuts) ?? true
        allowCtrlTextShortcuts = try c.decodeIfPresent(Bool.self, forKey: .allowCtrlTextShortcuts) ?? true
        blockCtrlArrows = try c.decodeIfPresent(Bool.self, forKey: .blockCtrlArrows) ?? true
        autoCloseOnPlay = try c.decodeIfPresent(Bool.self, forKey: .autoCloseOnPlay) ?? false
        reactivateOnClientsClosed = try c.decodeIfPresent(Bool.self, forKey: .reactivateOnClientsClosed) ?? true
        relaunchOnClientsClosed = try c.decodeIfPresent(Bool.self, forKey: .relaunchOnClientsClosed) ?? false
        enableAnimations = try c.decodeIfPresent(Bool.self, forKey: .enableAnimations) ?? true
        autoCheckLauncherUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckLauncherUpdates) ?? true
        let rawDef = try c.decodeIfPresent(String.self, forKey: .defaultServerId) ?? "long"
        defaultServerId = (rawDef == "ultra") ? "ultra" : "long"
        singleServerMode = try c.decodeIfPresent(Bool.self, forKey: .singleServerMode) ?? false
    }
}

struct ProtectionRuleSet: Codable, Equatable {
    static let currentVersion: Int = 3

    var version: Int = ProtectionRuleSet.currentVersion
    var doNotDelete: [String] = []
    var doNotModify: [String] = []

    enum CodingKeys: String, CodingKey {
        case version
        case doNotDelete = "do_not_delete"
        case doNotModify = "do_not_modify"
    }

    init(version: Int = ProtectionRuleSet.currentVersion, doNotDelete: [String] = [], doNotModify: [String] = []) {
        self.version = version
        self.doNotDelete = doNotDelete
        self.doNotModify = doNotModify
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        doNotDelete = try c.decodeIfPresent([String].self, forKey: .doNotDelete) ?? []
        doNotModify = try c.decodeIfPresent([String].self, forKey: .doNotModify) ?? []
    }

    var totalCount: Int { doNotDelete.count + doNotModify.count }

    /// Domyślne (podstawowe) reguły zapisywane bezpośrednio w protection_rules.local.json,
    /// dzięki czemu gracz może je dowolnie edytować, przełączać lub usuwać.
    /// Uwaga: reguły z `do_not_modify` automatycznie chronią też przed usunięciem.
    static let builtInDefaults = ProtectionRuleSet(
        version: ProtectionRuleSet.currentVersion,
        doNotDelete: [
            "mods/xxx_qol/**",
            "mods/**",
            "screenshots/**"
        ],
        doNotModify: [
            "*.app/**",
            "mac_options.cfg",
            "config.otml",
            "config.ini",
            "hotkeys/**",
            "characterdata/**",
            "minimap/**",
            "**/*.otmm",
            "**/*.otcm",
            "**/*lootlist*",
            "mods/xxxotsrc.lua",
            "mods/game_barbel/**",
            "data/images/clienticon.png"
        ]
    )

    static let defaultDescriptions: [String: String] = [
        "*.app": "Paczka aplikacji klienta macOS (.app) budowana przez launcher",
        "*.app/**": "Pliki paczki aplikacji klienta macOS (.app) — chroni lokalny plik uruchomieniowy gry",
        "mac_options.cfg": "Opcje launchera macOS (klawisze, mysz, autologin, MC) przekazywane do gry",
        "config.otml": "Główny plik ustawień klienta: hotkeye, okna, czat, grafika i preferencje gracza",
        "config.ini": "Dodatkowy plik konfiguracyjny klienta gry",
        "hotkeys/**": "Zapisane profile i zestawy skrótów klawiszowych (hotkeys)",
        "characterdata/**": "Ustawienia per-postać (actionbary, pozycje okien, filtry i profile)",
        "minimap/**": "Folder zapisanej i odkrytej minimapy",
        "**/*.otmm": "Pliki odkrytej minimapy wraz ze znacznikami (.otmm)",
        "**/*.otcm": "Pliki pamięci podręcznej minimapy (.otcm)",
        "**/*lootlist*": "Twoja własna lista filtrów lootu (lootlist / quick loot)",
        "mods/xxxotsrc.lua": "Lokalny skrypt konfiguracyjny klienta XXXOTS",
        "mods/game_barbel/**": "Prywatne mody BarbelMods — chronione przed nadpisaniem i usunięciem",
        "mods/xxx_qol/**": "Twój pakiet modów QoL (usprawnienia klienta) — chroniony przed usunięciem",
        "mods/**": "Wszystkie własne mody użytkownika — nie zostaną usunięte przy czyszczeniu plików",
        "screenshots/**": "Zapisane zrzuty ekranu z gry",
        "data/images/clienticon.png": "Własna ikona klienta gry"
    ]

    static func clientBinaryBadge(for pattern: String) -> String? {
        let key = normalizeProtectionPattern(pattern).lowercased()
        if key == "*.app" || key == "*.app/**" || key.hasSuffix(".app") || key.hasSuffix(".app/**") {
            return "Klient (.app)"
        }
        if key == "*.exe" || key.hasSuffix(".exe") {
            return "Klient (.exe)"
        }
        return nil
    }

    static func defaultDescription(for pattern: String) -> String? {
        let key = normalizeProtectionPattern(pattern).lowercased()
        if let known = defaultDescriptions[key] {
            return known
        }
        if key == "*.exe" || key.hasSuffix(".exe") {
            return "Pliki wykonywalne klienta (.exe) — chronione przed nadpisaniem i usunięciem"
        }
        return nil
    }

    static func isDefaultPattern(_ pattern: String) -> Bool {
        let key = normalizeProtectionPattern(pattern).lowercased()
        return defaultDescriptions[key] != nil
    }

    /// Łączy brakujące reguły podstawowe z bieżącą listą (zachowując własne reguły gracza).
    func mergingMissingDefaults() -> ProtectionRuleSet {
        var result = ProtectionRuleSet(
            version: ProtectionRuleSet.currentVersion,
            doNotDelete: [],
            doNotModify: []
        )
        var seenMod = Set<String>()
        var seenDel = Set<String>()

        for raw in self.doNotModify + ProtectionRuleSet.builtInDefaults.doNotModify {
            let norm = normalizeProtectionPattern(raw)
            let key = norm.lowercased()
            if !norm.isEmpty && seenMod.insert(key).inserted {
                result.doNotModify.append(norm)
            }
        }
        for raw in self.doNotDelete + ProtectionRuleSet.builtInDefaults.doNotDelete {
            let norm = normalizeProtectionPattern(raw)
            let key = norm.lowercased()
            // Nie duplikuj w doNotDelete ścieżki, która już jest w doNotModify
            if !norm.isEmpty && !seenMod.contains(key) && seenDel.insert(key).inserted {
                result.doNotDelete.append(norm)
            }
        }
        return result
    }

    var missingDefaultCount: Int {
        let present = Set((doNotModify + doNotDelete).map { normalizeProtectionPattern($0).lowercased() })
        let allDefaults = ProtectionRuleSet.builtInDefaults.doNotModify + ProtectionRuleSet.builtInDefaults.doNotDelete
        return allDefaults.filter { !present.contains(normalizeProtectionPattern($0).lowercased()) }.count
    }

    /// Semantyczne porównanie zbiorów reguł (niezależne od kolejności w tablicy, wielkości liter i wersji schematu).
    func matchesSemantically(_ other: ProtectionRuleSet) -> Bool {
        let modA = Set(doNotModify.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let modB = Set(other.doNotModify.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let delA = Set(doNotDelete.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let delB = Set(other.doNotDelete.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        return modA == modB && delA == delB
    }
}

private func normalizeProtectionPattern(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\\", with: "/")
    while s.hasPrefix("./") { s.removeFirst(2) }
    while s.hasPrefix("/") { s.removeFirst() }
    while s.hasSuffix("/") { s.removeLast() }
    return s
}

private func matchesProtectionGlob(_ relPath: String, pattern rawPattern: String) -> Bool {
    let normPath = normalizeProtectionPattern(relPath).lowercased()
    let normPat = normalizeProtectionPattern(rawPattern).lowercased()
    if normPat.isEmpty || normPath.isEmpty { return false }

    if normPath == normPat || normPath.hasPrefix(normPat + "/") {
        return true
    }

    var regexStr = "^"
    let chars = Array(normPat)
    var i = 0
    while i < chars.count {
        let ch = chars[i]
        if ch == "*" {
            if i + 1 < chars.count && chars[i + 1] == "*" {
                if i + 2 < chars.count && chars[i + 2] == "/" {
                    regexStr += "(?:.*/)?"
                    i += 3
                    continue
                } else {
                    regexStr += ".*"
                    i += 2
                    continue
                }
            } else {
                regexStr += "[^/]*"
                i += 1
                continue
            }
        } else if ch == "?" {
            regexStr += "[^/]"
            i += 1
            continue
        } else {
            regexStr += NSRegularExpression.escapedPattern(for: String(ch))
            i += 1
        }
    }
    regexStr += "(?:/.*)?$"

    guard let rx = try? NSRegularExpression(pattern: regexStr, options: [.caseInsensitive]) else {
        return false
    }
    let range = NSRange(normPath.startIndex..<normPath.endIndex, in: normPath)
    return rx.firstMatch(in: normPath, options: [], range: range) != nil
}

struct MacMetaJSON: Codable {
    var exeSha256: [String: String] = [:]
    var lastUpdated: [String: String] = [:]
    var installedTemplateSha256: [String: String] = [:]
    var pendingUpdateCelebration: PendingUpdateCelebration? = nil
    var skippedLauncherVersion: String? = nil
    var pendingLayoutTransition: String? = nil

    enum CodingKeys: String, CodingKey {
        case exeSha256
        case lastUpdated
        case installedTemplateSha256
        case pendingUpdateCelebration
        case skippedLauncherVersion
        case pendingLayoutTransition
    }

    init(
        exeSha256: [String: String] = [:],
        lastUpdated: [String: String] = [:],
        installedTemplateSha256: [String: String] = [:],
        pendingUpdateCelebration: PendingUpdateCelebration? = nil,
        skippedLauncherVersion: String? = nil,
        pendingLayoutTransition: String? = nil
    ) {
        self.exeSha256 = exeSha256
        self.lastUpdated = lastUpdated
        self.installedTemplateSha256 = installedTemplateSha256
        self.pendingUpdateCelebration = pendingUpdateCelebration
        self.skippedLauncherVersion = skippedLauncherVersion
        self.pendingLayoutTransition = pendingLayoutTransition
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exeSha256 = try c.decodeIfPresent([String: String].self, forKey: .exeSha256) ?? [:]
        lastUpdated = try c.decodeIfPresent([String: String].self, forKey: .lastUpdated) ?? [:]
        installedTemplateSha256 = try c.decodeIfPresent([String: String].self, forKey: .installedTemplateSha256) ?? [:]
        pendingUpdateCelebration = try c.decodeIfPresent(PendingUpdateCelebration.self, forKey: .pendingUpdateCelebration)
        skippedLauncherVersion = try c.decodeIfPresent(String.self, forKey: .skippedLauncherVersion)
        pendingLayoutTransition = try c.decodeIfPresent(String.self, forKey: .pendingLayoutTransition)
    }
}

struct LogLine: Identifiable {
    let id: Int
    let text: String
}

struct ServerProfile: Identifiable {
    let id: String
    let title: String
    let displayName: String
    let subtitleLine1: String
    let subtitleLine2: String
    let launcherJsonURL: String
    let defaultFolderName: String
    let appName: String
    let legacyAppNames: [String]
    let bundleId: String
    let stateFileName: String
    let isUltra: Bool
}

struct ServerRuntimeState {
    var localVersion: String = "brak"
    var lastUpdatedText: String = "—"
    var remoteConfig: OTClientConfigJSON? = nil
    var remoteManifest: FileManifestJSON? = nil
    var hasAppBundle: Bool = false
    var hasClientFiles: Bool = false
    var deltaFilesCount: Int = 0
    var deltaDownloadBytes: Int64 = 0
    var cppExeChangedWarning: Bool = false
    var isChecking: Bool = false
    var errorText: String? = nil
    var onlinePlayers: Int? = nil

    var needsUpdate: Bool {
        if !hasClientFiles { return true }
        if let r = remoteConfig, localVersion != r.version || deltaFilesCount > 0 {
            return true
        }
        return false
    }
}

struct RunningClientBreakdown: Equatable {
    var modded: Int = 0
    var clean: Int = 0

    var total: Int { modded + clean }
}

struct RangeBatch {
    var start: Int64
    var end: Int64
    var entries: [RemoteFileEntry]
}

// MARK: - Formatery dat (watkowo bezpieczne)

private enum DateFormatters {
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

// MARK: - Klient HTTP z obsluga Range i anulowaniem

private final class RangeHTTPClient: NSObject, URLSessionDataDelegate {
    private struct ExpectedRange {
        let start: Int64
        let end: Int64
    }

    private final class TaskState {
        let semaphore = DispatchSemaphore(value: 0)
        var buffer = Data()
        var customError: Error? = nil
        var error: Error? = nil
        let expectedRange: ExpectedRange?
        let maxBytes: Int64
        let isResolveOnly: Bool
        var resolvedURL: URL
        let onBytesReceived: ((Int64) -> Void)?

        init(
            url: URL,
            expectedRange: ExpectedRange?,
            maxBytes: Int64,
            isResolveOnly: Bool,
            onBytesReceived: ((Int64) -> Void)?
        ) {
            self.resolvedURL = url
            self.expectedRange = expectedRange
            self.maxBytes = maxBytes
            self.isResolveOnly = isResolveOnly
            self.onBytesReceived = onBytesReceived
        }
    }

    private let lock = NSLock()
    private var tasks: [Int: (task: URLSessionDataTask, state: TaskState)] = [:]
    private var cancelled = false
    private let delegateQueue: OperationQueue
    private var session: URLSession!

    override init() {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "com.xxxots.launcher.http.delegate"
        self.delegateQueue = q
        super.init()

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = Tuning.httpRequestTimeout
        cfg.timeoutIntervalForResource = Tuning.httpResourceTimeout
        cfg.httpMaximumConnectionsPerHost = Tuning.maxConcurrentDownloads
        cfg.waitsForConnectivity = false
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: q)
    }

    deinit {
        session?.invalidateAndCancel()
    }

    func resetCancellation() {
        lock.lock()
        cancelled = false
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        cancelled = true
        let active = tasks.values.map { $0.task }
        lock.unlock()
        for t in active {
            t.cancel()
        }
    }

    func fetch(
        url: URL,
        range: (start: Int64, end: Int64)? = nil,
        maxBytes: Int64 = Int64(Tuning.maxGunzipSize),
        allowWhenCancelled: Bool = false,
        onBytesReceived: ((Int64) -> Void)? = nil
    ) throws -> Data {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Tuning.httpRequestTimeout)
        req.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")
        let expRange: ExpectedRange?
        if let r = range {
            req.setValue("bytes=\(r.start)-\(r.end)", forHTTPHeaderField: "Range")
            expRange = ExpectedRange(start: r.start, end: r.end)
        } else {
            expRange = nil
        }

        let state = TaskState(
            url: url,
            expectedRange: expRange,
            maxBytes: maxBytes,
            isResolveOnly: false,
            onBytesReceived: onBytesReceived
        )

        lock.lock()
        if !allowWhenCancelled && cancelled {
            lock.unlock()
            throw URLError(.cancelled)
        }
        let task = session.dataTask(with: req)
        tasks[task.taskIdentifier] = (task, state)
        lock.unlock()

        task.resume()
        state.semaphore.wait()

        if let err = state.error {
            throw err
        }
        return state.buffer
    }

    func resolve(_ url: URL) -> URL {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Tuning.resolveTimeout)
        req.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")

        let state = TaskState(
            url: url,
            expectedRange: nil,
            maxBytes: 1,
            isResolveOnly: true,
            onBytesReceived: nil
        )

        lock.lock()
        if cancelled {
            lock.unlock()
            return url
        }
        let task = session.dataTask(with: req)
        tasks[task.taskIdentifier] = (task, state)
        lock.unlock()

        task.resume()
        state.semaphore.wait()
        return state.resolvedURL
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        let state = tasks[dataTask.taskIdentifier]?.state
        lock.unlock()
        guard let state = state else {
            completionHandler(.cancel)
            return
        }

        if state.isResolveOnly {
            if let finalURL = response.url {
                state.resolvedURL = finalURL
            }
            completionHandler(.cancel)
            return
        }

        guard let http = response as? HTTPURLResponse else {
            state.customError = NSError(domain: "HTTP", code: -1, userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowa odpowiedź serwera"])
            completionHandler(.cancel)
            return
        }

        if let exp = state.expectedRange {
            guard http.statusCode == 206 else {
                if (400...599).contains(http.statusCode) {
                    state.customError = NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                } else {
                    state.customError = NSError(domain: "RANGE", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Oczekiwano HTTP 206, otrzymano \(http.statusCode)"])
                }
                completionHandler(.cancel)
                return
            }
            let rawRange = (http.value(forHTTPHeaderField: "Content-Range") ?? "")
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            let expectedPrefix = "bytes \(exp.start)-\(exp.end)/"
            guard rawRange.hasPrefix(expectedPrefix) else {
                state.customError = NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Niezgodny Content-Range: \(rawRange)"])
                completionHandler(.cancel)
                return
            }
        } else {
            guard (200...299).contains(http.statusCode) else {
                state.customError = NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                completionHandler(.cancel)
                return
            }
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let state = tasks[dataTask.taskIdentifier]?.state
        lock.unlock()
        guard let state = state, !state.isResolveOnly else { return }

        let nextCount = Int64(state.buffer.count) + Int64(data.count)
        if nextCount > state.maxBytes {
            state.customError = NSError(domain: "RANGE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Przekroczono maksymalny rozmiar odpowiedzi (\(state.maxBytes) B)"])
            dataTask.cancel()
            return
        }
        state.buffer.append(data)
        state.onBytesReceived?(Int64(data.count))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let entry = tasks.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let state = entry?.state else { return }

        if state.isResolveOnly {
            if let finalURL = task.response?.url {
                state.resolvedURL = finalURL
            }
            state.semaphore.signal()
            return
        }

        if let custom = state.customError {
            state.error = custom
        } else if let err = error {
            state.error = err
        }
        state.semaphore.signal()
    }
}

// MARK: - Akumulator postepu pobierania (watkowo bezpieczny)

private final class ProgressAccumulator {
    private let lock = NSLock()
    private var downloadedBytes: Int64 = 0
    private var writtenFiles: Int
    private var firstError: Error? = nil
    private var lastPublishUptime: TimeInterval = 0
    private let totalBytes: Int64
    private let totalFiles: Int
    private let startTime: Date
    private let onPublish: (Double, Int64, Int64, Double, String) -> Void

    init(
        totalBytes: Int64,
        totalFiles: Int,
        initialWrittenFiles: Int = 0,
        startTime: Date = Date(),
        onPublish: @escaping (Double, Int64, Int64, Double, String) -> Void
    ) {
        self.totalBytes = totalBytes
        self.totalFiles = totalFiles
        self.writtenFiles = initialWrittenFiles
        self.startTime = startTime
        self.onPublish = onPublish
    }

    func hasError() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return firstError != nil
    }

    func getError() -> Error? {
        lock.lock()
        defer { lock.unlock() }
        return firstError
    }

    func recordError(_ error: Error) {
        lock.lock()
        if firstError == nil { firstError = error }
        lock.unlock()
    }

    func currentWrittenFiles() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return writtenFiles
    }

    func addBytes(_ delta: Int64, forcePublish: Bool = false) {
        lock.lock()
        downloadedBytes = max(0, downloadedBytes + delta)
        let now = ProcessInfo.processInfo.systemUptime
        let shouldPublish = forcePublish || (now - lastPublishUptime >= Tuning.progressThrottleInterval)
        if !shouldPublish {
            lock.unlock()
            return
        }
        lastPublishUptime = now
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    func incrementWrittenFiles(forcePublish: Bool = false) {
        lock.lock()
        writtenFiles += 1
        let now = ProcessInfo.processInfo.systemUptime
        let shouldPublish = forcePublish || (now - lastPublishUptime >= Tuning.progressThrottleInterval)
        if !shouldPublish {
            lock.unlock()
            return
        }
        lastPublishUptime = now
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    func publishFinal() {
        lock.lock()
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    private func emit(curB: Int64, curF: Int) {
        let elapsed = max(0.05, Date().timeIntervalSince(startTime))
        let speed = (Double(curB) / 1_048_576.0) / elapsed
        let frac = totalBytes > 0 ? Double(curB) / Double(totalBytes) : 1.0
        let label = "Delta: \(formatBytes(curB)) / \(formatBytes(totalBytes)) (\(curF)/\(totalFiles))"
        onPublish(min(max(frac, 0), 1), curB, totalBytes, speed, label)
    }
}

// MARK: - Pomocnicze (SHA-256, raw DEFLATE, gunzip, sciezki, zasoby, animacje, okno)

private let hexLookup: [UInt8] = Array("0123456789abcdef".utf8)

private func digestToHex(_ digest: SHA256.Digest) -> String {
    var out = [UInt8]()
    out.reserveCapacity(64)
    for byte in digest {
        out.append(hexLookup[Int(byte >> 4)])
        out.append(hexLookup[Int(byte & 0x0F)])
    }
    return String(decoding: out, as: UTF8.self)
}

func sha256Data(_ data: Data) -> String {
    digestToHex(SHA256.hash(data: data))
}

func sha256File(at url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
        let chunk = try autoreleasepool { try handle.read(upToCount: Tuning.shaChunkSize) }
        guard let data = chunk, !data.isEmpty else { break }
        hasher.update(data: data)
    }
    return digestToHex(hasher.finalize())
}

func inflateRawDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
    guard expectedSize >= 0, expectedSize <= Int(Int32.max) - 64 else { return nil }
    if expectedSize == 0 { return Data() }
    let dstCap = expectedSize + 64
    var dst = Data(count: dstCap)
    let decodedCount: Int = compressed.withUnsafeBytes { srcBuf in
        guard let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return dst.withUnsafeMutableBytes { dstBuf in
            guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                dstPtr, dstCap,
                srcPtr, compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
    }
    guard decodedCount == expectedSize else { return nil }
    dst.count = decodedCount
    return dst
}

func gunzipInMemory(_ gz: Data) throws -> Data {
    let makeErr: (String) -> NSError = { msg in
        NSError(domain: "GZIP", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
    }
    guard gz.count >= 18 else {
        throw makeErr("Za krotkie dane GZIP")
    }
    guard gz.count <= Tuning.maxGunzipSize else {
        throw makeErr("Przekroczony limit rozmiaru danych GZIP")
    }

    let payloadRange: Range<Int> = try gz.withUnsafeBytes { rawBuf in
        let bytes = rawBuf.bindMemory(to: UInt8.self)
        guard bytes[0] == 0x1F, bytes[1] == 0x8B else {
            throw makeErr("Nieprawidlowy naglowek GZIP (magic)")
        }
        guard bytes[2] == 8 else {
            throw makeErr("Nieobslugiwana metoda kompresji GZIP")
        }
        let flg = bytes[3]
        let endOfPayload = bytes.count - 8
        var idx = 10

        if (flg & 0x04) != 0 {
            guard idx + 2 <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FEXTRA)") }
            let xlen = Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
            idx += 2 + xlen
            guard idx <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FEXTRA len)") }
        }
        if (flg & 0x08) != 0 {
            while idx < endOfPayload && bytes[idx] != 0 { idx += 1 }
            guard idx < endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FNAME)") }
            idx += 1
        }
        if (flg & 0x10) != 0 {
            while idx < endOfPayload && bytes[idx] != 0 { idx += 1 }
            guard idx < endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FCOMMENT)") }
            idx += 1
        }
        if (flg & 0x02) != 0 {
            idx += 2
            guard idx <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FHCRC)") }
        }
        guard idx <= endOfPayload else {
            throw makeErr("Uszkodzony strumien GZIP")
        }
        return idx..<endOfPayload
    }

    let deflatePayload = gz.subdata(in: payloadRange)
    do {
        let out = try (deflatePayload as NSData).decompressed(using: .zlib) as Data
        guard out.count <= Tuning.maxGunzipSize else {
            throw makeErr("Rozpakowany manifest przekracza limit \(Tuning.maxGunzipSize) B")
        }
        return out
    } catch let err as NSError where err.domain == "GZIP" {
        throw err
    } catch {
        throw makeErr("Blad dekompresji .files.gz: \(error.localizedDescription)")
    }
}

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

private func readProcessCleanModeEnv(pid: pid_t) -> Bool? {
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

struct LauncherAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var launcherAnimationsEnabled: Bool {
        get { self[LauncherAnimationsEnabledKey.self] }
        set { self[LauncherAnimationsEnabledKey.self] = newValue }
    }
}

struct LauncherButtonHoverModifier: ViewModifier {
    let glowColor: Color
    let isEnabled: Bool
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let active = isHovered && isEnabled
        content
            .scaleEffect(active && animOn ? 1.045 : 1.0)
            .brightness(active ? 0.08 : 0.0)
            .shadow(
                color: active ? glowColor.opacity(animOn ? 0.50 : 0.18) : .clear,
                radius: active ? 7 : 0,
                y: active ? 1 : 0
            )
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: active)
            .onHover { isHovered = $0 }
    }
}

extension View {
    func launcherHover(_ glowColor: Color = .white, enabled: Bool = true) -> some View {
        modifier(LauncherButtonHoverModifier(glowColor: glowColor, isEnabled: enabled))
    }
}

struct SpinningSymbolView: View {
    let systemName: String
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

struct SpinningAssetView: View {
    let image: NSImage
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.95).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

final class PassThroughTitleField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct WindowConfigurator: NSViewRepresentable {
    let onVisibilityChange: (Bool) -> Void

    final class Coordinator {
        var onVisibilityChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?

        init(onVisibilityChange: @escaping (Bool) -> Void) {
            self.onVisibilityChange = onVisibilityChange
        }

        func attach(to win: NSWindow) {
            if observedWindow === win { return }
            detach()
            observedWindow = win
            let nc = NotificationCenter.default
            let reportVisibility: () -> Void = { [weak self, weak win] in
                guard let self = self, let win = win else { return }
                let visible = win.occlusionState.contains(.visible) && !win.isMiniaturized
                DispatchQueue.main.async {
                    self.onVisibilityChange(visible)
                }
            }
            let names: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification
            ]
            for name in names {
                let tok = nc.addObserver(forName: name, object: win, queue: .main) { _ in
                    reportVisibility()
                }
                tokens.append(tok)
            }
            reportVisibility()
        }

        func detach() {
            let nc = NotificationCenter.default
            for tok in tokens {
                nc.removeObserver(tok)
            }
            tokens.removeAll()
            observedWindow = nil
        }

        deinit {
            detach()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onVisibilityChange: onVisibilityChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            guard let win = view.window else { return }
            Self.configureWindow(win)
            coordinator.attach(to: win)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                Self.centerOnMouseScreen(win)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onVisibilityChange = onVisibilityChange
        if let win = nsView.window {
            context.coordinator.attach(to: win)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private static func configureWindow(_ win: NSWindow) {
        let titleText = "XXXOTS Launcher for MacOS"
        win.title = titleText
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = false
        win.styleMask.remove(.fullSizeContentView)
        win.isMovableByWindowBackground = true
        win.backgroundColor = .black
        win.appearance = NSAppearance(named: .darkAqua)
        win.isRestorable = false
        win.setFrameAutosaveName("")

        if let closeBtn = win.standardWindowButton(.closeButton),
           let titlebarView = closeBtn.superview {
            if titlebarView.subviews.first(where: { $0 is PassThroughTitleField }) == nil {
                let lbl = PassThroughTitleField(labelWithString: titleText)
                lbl.translatesAutoresizingMaskIntoConstraints = false
                lbl.alignment = .center
                lbl.lineBreakMode = .byTruncatingMiddle
                lbl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
                lbl.textColor = NSColor.white.withAlphaComponent(0.88)
                titlebarView.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.centerXAnchor.constraint(equalTo: titlebarView.centerXAnchor),
                    lbl.centerYAnchor.constraint(equalTo: titlebarView.centerYAnchor),
                    lbl.leadingAnchor.constraint(greaterThanOrEqualTo: titlebarView.leadingAnchor, constant: 76),
                    lbl.trailingAnchor.constraint(lessThanOrEqualTo: titlebarView.trailingAnchor, constant: -76)
                ])
            }
        }
        centerOnMouseScreen(win)
    }

    static func centerOnMouseScreen(_ win: NSWindow) {
        let mouseLoc = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? win.screen
            ?? NSScreen.main
        guard let screen = targetScreen else { return }
        let vis = screen.visibleFrame
        let size = win.frame.size
        let x = floor(vis.origin.x + (vis.size.width - size.width) * 0.5)
        let y = floor(vis.origin.y + (vis.size.height - size.height) * 0.5)
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

// MARK: - Glowny kontroler launchera

final class LauncherModel: ObservableObject {
    private let baseDir: String = Bundle.main.bundleURL.deletingLastPathComponent().path

    private var templateCacheDirURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent(".mac_template_cache", isDirectory: true)
    }

    private var cachedTemplateZipURL: URL {
        templateCacheDirURL.appendingPathComponent("OTClientTemplate.app.zip")
    }

    private var baseDirTemplateZipURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("OTClientTemplate.app.zip")
    }

    private var embeddedZipURL: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let z = res.appendingPathComponent("OTClientTemplate.app.zip")
        return FileManager.default.fileExists(atPath: z.path) ? z : nil
    }

    private var embeddedAppURL: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let a = res.appendingPathComponent("OTClientTemplate.app")
        return FileManager.default.fileExists(atPath: a.path) ? a : nil
    }

    let profiles: [ServerProfile] = [
        ServerProfile(
            id: "long",
            title: "XXXOTS",
            displayName: "XXXOTS Long",
            subtitleLine1: "No Resets • NO-PVP",
            subtitleLine2: "Klient OTClient (LONG)",
            launcherJsonURL: "https://raw.githubusercontent.com/Naroxx/xxxots/main/config/launcher.json",
            defaultFolderName: "XXXOTS-OTClient",
            appName: "XXXOTS Long.app",
            legacyAppNames: ["XXXOTS-OTClient.app"],
            bundleId: "com.xxxots.otclient.long",
            stateFileName: "launcher_otc_xxx.json",
            isUltra: false
        ),
        ServerProfile(
            id: "ultra",
            title: "XXXOTS ULTRA",
            displayName: "XXXOTS ULTRA",
            subtitleLine1: "Fast Attack • -50% CD • PVP",
            subtitleLine2: "Klient OTClient (ULTRA)",
            launcherJsonURL: "https://raw.githubusercontent.com/Naroxx/xxxotsultra/main/config/launcher.json",
            defaultFolderName: "XXXOTSULTRA-OTClient",
            appName: "XXXOTS ULTRA.app",
            legacyAppNames: ["ULTRA-XXXOTS-OTClient.app"],
            bundleId: "com.xxxots.otclient.ultra",
            stateFileName: "launcher_otc_ultra.json",
            isUltra: true
        )
    ]

    @Published var selectedId: String = "long"
    @Published var states: [String: ServerRuntimeState] = [:] {
        didSet {
            folderLock.lock()
            var next: [String: String] = [:]
            for (id, st) in states {
                if let folder = st.remoteConfig?.folder {
                    next[id] = folder
                }
            }
            folderNameMirror = next
            folderLock.unlock()
        }
    }
    @Published var runningCounts: [String: Int] = [:]
    @Published var runningBreakdowns: [String: RunningClientBreakdown] = [:]
    @Published var isBusy = false {
        didSet {
            busyLock.lock()
            isBusyMirror = isBusy
            busyLock.unlock()
        }
    }
    @Published var activeBusyProfileId: String? = nil
    @Published var recentlyCompletedId: String? = nil
    @Published var progressValue: Double = 0
    @Published var progressLabel: String = ""
    @Published var downloadBytesDone: Int64 = 0
    @Published var downloadBytesTotal: Int64 = 0
    @Published var downloadSpeedMBps: Double = 0
    @Published var showAppOptions = false
    @Published var appOptions = AppPatchOptions() {
        didSet {
            optionsLock.lock()
            optionsMirror = appOptions
            optionsLock.unlock()
        }
    }
    @Published var localProtection = ProtectionRuleSet() {
        didSet {
            protectionLock.lock()
            protectionMirror = localProtection
            protectionLock.unlock()
        }
    }
    @Published var logs: [LogLine] = []
    @Published var windowIsVisible = true
    @Published var availableLauncherUpdate: LauncherUpdateInfo? = nil
    @Published var isApplyingLauncherUpdate = false
    @Published var launcherUpdateProgress: Double = 0
    @Published var launcherUpdateStatus: String = ""
    @Published var launcherUpdateBytesDone: Int64 = 0
    @Published var launcherUpdateBytesTotal: Int64 = 0
    @Published var launcherUpdateSpeedMBps: Double = 0
    @Published var launcherUpdateError: String? = nil
    @Published var launcherUpdateDismissedVersion: String? = nil
    @Published var startupPhase: LauncherStartupPhase = .checking
    @Published var celebrationVersion: String = ""
    @Published var pendingLayoutTransition: String? = nil

    private let httpClient = RangeHTTPClient()
    private let launchedFromGameExit: Bool = CommandLine.arguments.contains("--from-game-exit")
    private var nextLogId: Int = 1

    private let folderLock = NSLock()
    private var folderNameMirror: [String: String] = [:]

    private let invalidFolderLogLock = NSLock()
    private var loggedInvalidFolders: Set<String> = []

    private let optionsLock = NSLock()
    private var optionsMirror = AppPatchOptions()

    private let protectionLock = NSLock()
    private var protectionMirror = ProtectionRuleSet()

    private let busyLock = NSLock()
    private var isBusyMirror = false

    private let buildLock = NSRecursiveLock()
    private let metaLock = NSLock()
    private let templateManifestLock = NSLock()
    private var cachedRemoteTemplateManifest: MacClientManifestJSON? = nil
    private let launcherUpdateCheckLock = NSLock()
    private var isCheckingLauncherUpdate = false
    private let startupCheckLock = NSLock()
    private var isRunningStartupCheck = false
    private var hasStartedInitialServerRefresh = false

    private let cancelLock = NSLock()
    private var cancelRequested = false

    private let processLock = NSLock()
    private var activeProcess: Process? = nil

    private let generationLock = NSLock()
    private var refreshGeneration: [String: UInt64] = [:]

    private var workspaceTokens: [NSObjectProtocol] = []
    private var runningFallbackTimer: Timer? = nil
    private var offlineRetryTimer: Timer? = nil
    private var pendingRunningWorkItem: DispatchWorkItem? = nil
    private var previousTotalRunningCount: Int = 0

    var selectedProfile: ServerProfile {
        profiles.first(where: { $0.id == selectedId }) ?? profiles[0]
    }

    var selectedState: ServerRuntimeState {
        states[selectedId] ?? ServerRuntimeState()
    }

    var isAnyChecking: Bool {
        profiles.contains { states[$0.id]?.isChecking == true }
    }

    var canWriteBaseDir: Bool {
        isBaseDirWritable()
    }

    init() {
        for p in profiles {
            states[p.id] = ServerRuntimeState()
            runningCounts[p.id] = 0
            runningBreakdowns[p.id] = RunningClientBreakdown()
        }
        log("XXXOTS Native macOS Launcher v\(Tuning.currentLauncherVersion) (TRYB PORTABLE • SkyLight 0ms • myszka bezpieczna)")
        if !isBaseDirWritable() {
            log("OSTRZEŻENIE: Folder launchera znajduje się w AppTranslocation lub brak w nim praw zapisu (\(baseDir)).")
            log("Przenieś launcher do zwykłego folderu (np. Applications / Pulpit) i wykonaj w Terminalu: xattr -cr \"\(Bundle.main.bundleURL.path)\"")
        }
        loadAppOptions()
        loadProtectionRules()
        selectedId = (appOptions.defaultServerId == "ultra") ? "ultra" : "long"
        updateRunningCounts(notifyOnAllClosed: false)
        setupRunningObservers()

        let initialMeta = readMacMeta()
        pendingLayoutTransition = initialMeta.pendingLayoutTransition
        var shouldShowCelebration = false
        if let pending = initialMeta.pendingUpdateCelebration {
            // Zawsze usuń flagę od razu z dysku, aby nigdy nie powtórzyła się przy kolejnym starcie
            updateMeta { $0.pendingUpdateCelebration = nil }
            let targetVer = pending.toVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            if compareSemver(targetVer, Tuning.currentLauncherVersion) == 0 {
                shouldShowCelebration = true
                celebrationVersion = targetVer
                startupPhase = .celebration
                log("SUKCES: Launcher zaktualizowano do v\(targetVer) (z v\(pending.fromVersion)).")
            } else {
                log("OSTRZEŻENIE: Niezgodność wersji po aktualizacji (oczekiwano v\(targetVer), uruchomiono v\(Tuning.currentLauncherVersion)) — pomijam ekran sukcesu.")
            }
        }

        if !launchedFromGameExit && initialMeta.skippedLauncherVersion != nil {
            updateMeta { $0.skippedLauncherVersion = nil }
        }

        if shouldShowCelebration {
            startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.celebrationDuration) { [weak self] in
                guard let self = self, self.startupPhase == .celebration else { return }
                self.startupPhase = .ready
            }
        } else {
            startupPhase = .checking
            runStartupCheck(isAutoRetry: false)
        }
    }

    deinit {
        runningFallbackTimer?.invalidate()
        offlineRetryTimer?.invalidate()
        pendingRunningWorkItem?.cancel()
        let wsnc = NSWorkspace.shared.notificationCenter
        for tok in workspaceTokens {
            wsnc.removeObserver(tok)
        }
    }

    private func setupRunningObservers() {
        let wsnc = NSWorkspace.shared.notificationCenter
        let scheduleCheck: (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pendingRunningWorkItem?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    self?.updateRunningCounts()
                }
                self.pendingRunningWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.runningDebounceDelay, execute: item)
            }
        }
        workspaceTokens.append(wsnc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil, using: scheduleCheck))
        workspaceTokens.append(wsnc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil, using: scheduleCheck))

        let timer = Timer.scheduledTimer(withTimeInterval: Tuning.runningFallbackInterval, repeats: true) { [weak self] _ in
            self?.updateRunningCounts()
        }
        timer.tolerance = Tuning.runningFallbackTolerance
        runningFallbackTimer = timer
    }

    private func isBaseDirWritable() -> Bool {
        !baseDir.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: baseDir)
    }

    private func currentOptions() -> AppPatchOptions {
        optionsLock.lock()
        defer { optionsLock.unlock() }
        return optionsMirror
    }

    private func isBusyNow() -> Bool {
        busyLock.lock()
        defer { busyLock.unlock() }
        return isBusyMirror
    }

    private func sanitizeFolderName(_ raw: String?, fallback: String) -> String {
        guard let raw = raw else { return fallback }
        let isInvalid = raw.isEmpty
            || raw == "."
            || raw == ".."
            || raw.contains("/")
            || raw.contains("\\")
            || raw.contains(":")
            || raw.contains("\0")
        if isInvalid {
            var shouldLog = false
            invalidFolderLogLock.lock()
            if !loggedInvalidFolders.contains(raw) {
                loggedInvalidFolders.insert(raw)
                shouldLog = true
            }
            invalidFolderLogLock.unlock()
            if shouldLog {
                log("OSTRZEŻENIE: Nieprawidłowa nazwa folderu '\(raw)' — używam '\(fallback)'.")
            }
            return fallback
        }
        return raw
    }

    private var knownPidCleanMode: [pid_t: Bool] = [:]

    private func updateRunningCounts(notifyOnAllClosed: Bool = true) {
        var total = 0
        var activePids = Set<pid_t>()

        for p in profiles {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId)
            var breakdown = RunningClientBreakdown()

            for app in apps {
                let pid = app.processIdentifier
                activePids.insert(pid)

                let isClean: Bool
                if let cached = knownPidCleanMode[pid] {
                    isClean = cached
                } else {
                    let detected = readProcessCleanModeEnv(pid: pid) ?? false
                    knownPidCleanMode[pid] = detected
                    isClean = detected
                }

                if isClean {
                    breakdown.clean += 1
                } else {
                    breakdown.modded += 1
                }
            }

            total += breakdown.total
            if runningCounts[p.id] != breakdown.total {
                runningCounts[p.id] = breakdown.total
            }
            if runningBreakdowns[p.id] != breakdown {
                runningBreakdowns[p.id] = breakdown
            }
        }

        if !knownPidCleanMode.isEmpty {
            knownPidCleanMode = knownPidCleanMode.filter { activePids.contains($0.key) }
        }

        let hadRunning = previousTotalRunningCount > 0
        previousTotalRunningCount = total
        if notifyOnAllClosed && hadRunning && total == 0 && currentOptions().reactivateOnClientsClosed {
            bringLauncherToFrontAndCenter()
        }
    }

    private func bringLauncherToFrontAndCenter() {
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            let targetWin = NSApp.windows.first(where: { $0.title == "XXXOTS Launcher for MacOS" })
                ?? NSApp.windows.first(where: { $0.canBecomeKey })
                ?? NSApp.windows.first
            if let win = targetWin {
                if win.isMiniaturized {
                    win.deminiaturize(nil)
                }
                WindowConfigurator.centerOnMouseScreen(win)
                win.makeKeyAndOrderFront(nil)
                win.orderFrontRegardless()
            }
            NSApp.activate()
            NSRunningApplication.current.activate()
        }
    }

    private var optionsMetaURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_mac_options.json")
    }

    private var localProtectionURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("protection_rules.local.json")
    }

    private func currentLocalProtection() -> ProtectionRuleSet {
        protectionLock.lock()
        let snap = protectionMirror
        protectionLock.unlock()
        return snap
    }

    private func loadAppOptions() {
        if let data = try? Data(contentsOf: optionsMetaURL),
           let loaded = try? JSONDecoder().decode(AppPatchOptions.self, from: data) {
            appOptions = loaded
        }
    }

    private func loadProtectionRules() {
        let fm = FileManager.default
        if fm.fileExists(atPath: localProtectionURL.path),
           let data = try? Data(contentsOf: localProtectionURL),
           let loaded = try? JSONDecoder().decode(ProtectionRuleSet.self, from: data) {
            if loaded.version < ProtectionRuleSet.currentVersion {
                // Migracja ze starszej wersji schematu (np. v1/v2) do bieżącej z dopisaniem brakujących reguł podstawowych
                let migrated = loaded.mergingMissingDefaults()
                saveLocalProtectionRules(migrated, silent: true)
            } else {
                localProtection = loaded
            }
        } else {
            // Brak pliku — utwórz protection_rules.local.json od razu z pełną listą reguł podstawowych
            saveLocalProtectionRules(ProtectionRuleSet.builtInDefaults, silent: true)
        }
    }

    func saveLocalProtectionRules(_ rules: ProtectionRuleSet, silent: Bool = false) {
        var clean = ProtectionRuleSet(version: ProtectionRuleSet.currentVersion, doNotDelete: [], doNotModify: [])
        var seenMod = Set<String>()
        for r in rules.doNotModify {
            let norm = normalizeProtectionPattern(r)
            if !norm.isEmpty && seenMod.insert(norm.lowercased()).inserted {
                clean.doNotModify.append(norm)
            }
        }
        var seenDel = Set<String>()
        for r in rules.doNotDelete {
            let norm = normalizeProtectionPattern(r)
            let key = norm.lowercased()
            if !norm.isEmpty && !seenMod.contains(key) && seenDel.insert(key).inserted {
                clean.doNotDelete.append(norm)
            }
        }
        localProtection = clean

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(clean)
            try data.write(to: localProtectionURL, options: .atomic)
            if !silent {
                log("Zapisano protection_rules.local.json (nie zmieniaj: \(clean.doNotModify.count), nie usuwaj: \(clean.doNotDelete.count)).")
            }
        } catch {
            log("BŁĄD zapisu protection_rules.local.json: \(error.localizedDescription)")
        }
    }

    func openLocalProtectionFile(fallbackRules: ProtectionRuleSet? = nil) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: localProtectionURL.path) {
            saveLocalProtectionRules(fallbackRules ?? localProtection)
        }
        NSWorkspace.shared.open(localProtectionURL)
    }

    func browseProtectionPath(preferredServerId: String) -> String? {
        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: baseDir).standardizedFileURL

        // Wybierz startowy folder: folder aktywnego serwera, jeśli istnieje, w przeciwnym razie folder launchera
        let preferredProfile = profiles.first(where: { $0.id == preferredServerId }) ?? profiles.first
        var startURL = baseURL
        if let prof = preferredProfile {
            let folderName = states[prof.id]?.remoteConfig?.folder ?? prof.defaultFolderName
            let candidate = baseURL.appendingPathComponent(folderName)
            if fm.fileExists(atPath: candidate.path) {
                startURL = candidate
            }
        }

        let panel = NSOpenPanel()
        panel.title = "Wybierz plik lub folder do ochrony"
        panel.message = "Wybierz plik lub folder z katalogu klienta gry (ścieżka zostanie zapisana względnie)."
        panel.prompt = "Wybierz"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = startURL

        guard panel.runModal() == .OK, let pickedRaw = panel.url else {
            return nil
        }

        let picked = pickedRaw.standardizedFileURL
        let pickedPath = picked.path

        // Sprawdź czy wskazany element to folder lub paczka .app
        var isDirObj: ObjCBool = false
        fm.fileExists(atPath: pickedPath, isDirectory: &isDirObj)
        let isDirectory = isDirObj.boolValue

        // Zbuduj listę kandydatów na katalog główny (najpierw foldery serwerów, potem sam baseDir)
        var candidateRoots: [URL] = []
        for prof in profiles {
            let dynFolder = states[prof.id]?.remoteConfig?.folder ?? prof.defaultFolderName
            candidateRoots.append(baseURL.appendingPathComponent(dynFolder).standardizedFileURL)
            if dynFolder != prof.defaultFolderName {
                candidateRoots.append(baseURL.appendingPathComponent(prof.defaultFolderName).standardizedFileURL)
            }
        }
        candidateRoots.append(baseURL)

        var relative: String? = nil
        for root in candidateRoots {
            let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            if pickedPath == root.path {
                log("Wskazano główny folder launchera/klienta — wybierz konkretny plik lub podfolder wewnątrz.")
                return nil
            }
            if pickedPath.hasPrefix(rootPrefix) {
                relative = String(pickedPath.dropFirst(rootPrefix.count))
                break
            }
        }

        let basePattern: String
        if let rel = relative {
            basePattern = normalizeProtectionPattern(rel)
        } else {
            // Jeśli użytkownik wybrał spoza katalogu launchera, użyj samej nazwy pliku/folderu
            basePattern = normalizeProtectionPattern(picked.lastPathComponent)
        }

        guard !basePattern.isEmpty else { return nil }
        return isDirectory ? "\(basePattern)/**" : basePattern
    }

    func clearPendingLayoutTransition() {
        if pendingLayoutTransition != nil {
            pendingLayoutTransition = nil
        }
        updateMeta { $0.pendingLayoutTransition = nil }
    }

    func applyAndSaveAppOptions(_ nextOptions: AppPatchOptions) {
        let prevSingle = appOptions.singleServerMode
        let prevDefault = appOptions.defaultServerId
        appOptions = nextOptions
        if nextOptions.singleServerMode {
            selectedId = (nextOptions.defaultServerId == "ultra") ? "ultra" : "long"
        }
        if prevSingle != nextOptions.singleServerMode {
            let dir = nextOptions.singleServerMode ? "toSingle" : "toDual"
            pendingLayoutTransition = dir
            updateMeta { $0.pendingLayoutTransition = dir }
        } else if nextOptions.singleServerMode && prevDefault != nextOptions.defaultServerId {
            let dir = (nextOptions.defaultServerId == "ultra") ? "switchToUltra" : "switchToLong"
            pendingLayoutTransition = dir
            updateMeta { $0.pendingLayoutTransition = dir }
        }
        saveAndApplyAppOptions()
    }

    func saveAndApplyAppOptions() {
        let optsSnapshot = appOptions
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(optsSnapshot)
            try data.write(to: optionsMetaURL, options: .atomic)
            log("Zapisano ustawienia (mysz=\(optsSnapshot.fixMouseScaling ? "ON" : "OFF"), MC/XLog=\(optsSnapshot.customMcForceExit ? "ON" : "OFF"), Ctrl↔Cmd=\(optsSnapshot.swapCtrlCmd ? "ON" : "OFF"), rotCtrl=\(optsSnapshot.rotateCtrlOnly ? "ON" : "OFF"), sepHK=\(optsSnapshot.separateHotkeyMods ? "ON" : "OFF"), ⌘Text=\(optsSnapshot.keepCmdTextShortcuts ? "ON" : "OFF"), ⌃Text=\(optsSnapshot.allowCtrlTextShortcuts ? "ON" : "OFF"), Ctrl+Strzałki=\(optsSnapshot.blockCtrlArrows ? "ON" : "OFF"), autoClose=\(optsSnapshot.autoCloseOnPlay ? "ON" : "OFF"), relaunch=\(optsSnapshot.relaunchOnClientsClosed ? "ON" : "OFF"), reactivate=\(optsSnapshot.reactivateOnClientsClosed ? "ON" : "OFF"), autoUpd=\(optsSnapshot.autoCheckLauncherUpdates ? "ON" : "OFF"), def=\(optsSnapshot.defaultServerId), single=\(optsSnapshot.singleServerMode ? "ON" : "OFF"))")
        } catch {
            log("BŁĄD zapisu launcher_mac_options.json: \(error.localizedDescription)")
        }

        if !optsSnapshot.autoCheckLauncherUpdates && !isApplyingLauncherUpdate {
            availableLauncherUpdate = nil
            launcherUpdateError = nil
        }

        for p in profiles {
            writeRuntimeOptionsConfig(for: p)
            ensureBarbelModsScaffold(for: p)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            if self.isBusyNow() {
                self.log("Inna operacja w toku — pomijam weryfikację/przebudowę .app po zmianie opcji.")
                return
            }
            let fm = FileManager.default
            for p in self.profiles {
                if self.isBusyNow() {
                    self.log("Inna operacja w toku — pomijam weryfikację/przebudowę \(p.appName).")
                    return
                }
                let dir = self.folderURL(for: p)
                if fm.fileExists(atPath: dir.appendingPathComponent("init.lua").path) {
                    _ = self.ensureHealthyApp(for: p, rebuildLog: "Przebudowa \(p.appName) po zmianie opcji...")
                    self.writeRuntimeOptionsConfig(for: p)
                    self.ensureBarbelModsScaffold(for: p)
                }
            }
        }
    }

    private func writeRuntimeOptionsConfig(for p: ServerProfile) {
        let dir = folderURL(for: p)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        let opts = currentOptions()
        let cfg = """
fix_mouse_scaling=\(opts.fixMouseScaling ? 1 : 0)
custom_mc_force_exit=\(opts.customMcForceExit ? 1 : 0)
swap_ctrl_cmd=\(opts.swapCtrlCmd ? 1 : 0)
rotate_ctrl_only=\(opts.rotateCtrlOnly ? 1 : 0)
separate_hotkey_mods=\(opts.separateHotkeyMods ? 1 : 0)
keep_cmd_text_shortcuts=\(opts.keepCmdTextShortcuts ? 1 : 0)
allow_ctrl_text_shortcuts=\(opts.allowCtrlTextShortcuts ? 1 : 0)
block_ctrl_arrows=\(opts.blockCtrlArrows ? 1 : 0)
"""
        do {
            try cfg.write(to: dir.appendingPathComponent("mac_options.cfg"), atomically: true, encoding: .utf8)
        } catch {
            log("BŁĄD zapisu mac_options.cfg (\(p.title)): \(error.localizedDescription)")
        }
    }

    private func ensureBarbelModsScaffold(for p: ServerProfile) {
        let dir = folderURL(for: p)
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path),
              fm.fileExists(atPath: dir.appendingPathComponent("init.lua").path) else {
            return
        }

        let modsDir = dir.appendingPathComponent("mods", isDirectory: true)
        let barbelDir = modsDir.appendingPathComponent("game_barbel", isDirectory: true)
        let rcURL = modsDir.appendingPathComponent("xxxotsrc.lua")
        let loaderURL = barbelDir.appendingPathComponent("loader.lua")

        do {
            if !fm.fileExists(atPath: barbelDir.path) {
                try fm.createDirectory(at: barbelDir, withIntermediateDirectories: true)
            }
        } catch {
            log("BŁĄD tworzenia katalogu mods/game_barbel (\(p.title)): \(error.localizedDescription)")
            return
        }

        var created: [String] = []

        if !fm.fileExists(atPath: rcURL.path) {
            let rcContent = #"""
if os.getenv("XXXOTS_CLEAN") == "1" then
  g_logger.info('[BarbelMods] Tryb czystego klienta (PPM) - pominieto.')
  return
end

dofile('/mods/game_barbel/loader.lua')
"""# + "\n"
            do {
                try rcContent.write(to: rcURL, atomically: true, encoding: .utf8)
                created.append("mods/xxxotsrc.lua")
            } catch {
                log("BŁĄD tworzenia mods/xxxotsrc.lua (\(p.title)): \(error.localizedDescription)")
            }
        }

        if !fm.fileExists(atPath: loaderURL.path) {
            let loaderContent = #"""
local ROOT_DIR = '/mods/game_barbel'

local function loadFolder(dir, stats)
  local entries = g_resources.listDirectoryFiles(dir)
  table.sort(entries)

  for _, name in ipairs(entries) do
    local path = dir .. '/' .. name
    if g_resources.directoryExists(path) then
      loadFolder(path, stats)
    elseif name:ends('.lua') and path ~= (ROOT_DIR .. '/loader.lua') then
      local ok, err = pcall(dofile, path)
      if ok then
        stats.ok = stats.ok + 1
      else
        stats.fail = stats.fail + 1
        g_logger.error('[BarbelMods] BLAD w ' .. path .. ': ' .. tostring(err))
      end
    end
  end
end

function init()
  if _G.BARBEL_MODS_LOADED then
    return
  end

  if os.getenv("XXXOTS_CLEAN") == "1" then
    g_logger.info('[BarbelMods] Tryb czystego klienta - pominieto.')
    return
  end

  _G.BARBEL_MODS_LOADED = true
  local stats = { ok = 0, fail = 0 }
  loadFolder(ROOT_DIR, stats)
  g_logger.info(string.format('[BarbelMods] Zaladowano %d plikow (bledow: %d).', stats.ok, stats.fail))
end

init()
"""# + "\n"
            do {
                try loaderContent.write(to: loaderURL, atomically: true, encoding: .utf8)
                created.append("mods/game_barbel/loader.lua")
            } catch {
                log("BŁĄD tworzenia mods/game_barbel/loader.lua (\(p.title)): \(error.localizedDescription)")
            }
        }

        if !created.isEmpty {
            log("BarbelMods (\(p.title)): utworzono domyślną bazę (\(created.joined(separator: ", "))).")
        }
    }

    private func log(_ msg: String) {
        let lineText = "[\(DateFormatters.logTime())] \(msg)"
        DispatchQueue.main.async {
            let entry = LogLine(id: self.nextLogId, text: lineText)
            self.nextLogId += 1
            self.logs.append(entry)
            if self.logs.count > Tuning.maxLogLines {
                self.logs.removeFirst(self.logs.count - Tuning.maxLogLines)
            }
        }
    }

    func clearLogs() {
        DispatchQueue.main.async {
            self.logs.removeAll()
        }
    }

    private func isCancelled() -> Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return cancelRequested
    }

    private func resetCancelState() {
        cancelLock.lock()
        cancelRequested = false
        cancelLock.unlock()
        httpClient.resetCancellation()
    }

    func cancelActive() {
        cancelLock.lock()
        cancelRequested = true
        cancelLock.unlock()
        httpClient.cancelAll()
        processLock.lock()
        let proc = activeProcess
        processLock.unlock()
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
        log("Przerywanie aktualizacji...")
    }

    func folderURL(for p: ServerProfile) -> URL {
        folderLock.lock()
        let rawFolder = folderNameMirror[p.id]
        folderLock.unlock()
        let name = sanitizeFolderName(rawFolder, fallback: p.defaultFolderName)
        return URL(fileURLWithPath: baseDir).appendingPathComponent(name)
    }

    private func appURL(for p: ServerProfile) -> URL {
        folderURL(for: p).appendingPathComponent(p.appName)
    }

    private func stateFileURL(for p: ServerProfile) -> URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent(p.stateFileName)
    }

    private var metaFileURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_mac_meta.json")
    }

    private func loadMacMetaUnlocked() -> MacMetaJSON {
        guard let data = try? Data(contentsOf: metaFileURL),
              let m = try? JSONDecoder().decode(MacMetaJSON.self, from: data) else {
            return MacMetaJSON()
        }
        return m
    }

    private func readMacMeta() -> MacMetaJSON {
        metaLock.lock()
        defer { metaLock.unlock() }
        return loadMacMetaUnlocked()
    }

    private func updateMeta(_ block: (inout MacMetaJSON) -> Void) {
        metaLock.lock()
        defer { metaLock.unlock() }
        var meta = loadMacMetaUnlocked()
        block(&meta)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(meta)
            try data.write(to: metaFileURL, options: .atomic)
        } catch {
            log("BŁĄD zapisu launcher_mac_meta.json: \(error.localizedDescription)")
        }
    }

    private func readTailString(at url: URL, maxBytes: UInt64 = Tuning.updateLogTailBytes) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let endOffset = try? handle.seekToEnd() else { return nil }
        let startOffset = endOffset > maxBytes ? (endOffset - maxBytes) : 0
        do {
            try handle.seek(toOffset: startOffset)
            guard let data = try handle.readToEnd() else { return nil }
            return String(decoding: data, as: UTF8.self)
        } catch {
            return nil
        }
    }

    private func loadLocalState(for p: ServerProfile) -> (version: String, updatedAt: String) {
        let meta = readMacMeta()
        var ver = "brak"
        var upd = meta.lastUpdated[p.id] ?? ""

        if let data = try? Data(contentsOf: stateFileURL(for: p)),
           let st = try? JSONDecoder().decode(VersionStateJSON.self, from: data) {
            ver = st.version
            if upd.isEmpty, let u = st.updatedAt, !u.isEmpty { upd = u }
        }

        if upd.isEmpty {
            let logURL = URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_update.log")
            let tokens = p.isUltra ? ["ultra"] : ["long", "xxx"]
            if let txt = readTailString(at: logURL) {
                for line in txt.split(separator: "\n").reversed() {
                    let lower = line.lowercased()
                    if tokens.contains(where: { lower.contains($0) }) && line.count >= 16 {
                        upd = String(line.prefix(16))
                        break
                    }
                }
            }
        }
        if upd.isEmpty {
            let initURL = folderURL(for: p).appendingPathComponent("init.lua")
            if let attrs = try? FileManager.default.attributesOfItem(atPath: initURL.path),
               let dt = attrs[.modificationDate] as? Date {
                upd = DateFormatters.stateTime(dt)
            }
        }
        return (ver, upd.isEmpty ? "—" : upd)
    }

    private func saveLocalVersion(_ version: String, for p: ServerProfile) {
        let nowStr = DateFormatters.stateTime()

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(VersionStateJSON(version: version, updatedAt: nowStr))
            try data.write(to: stateFileURL(for: p), options: .atomic)
        } catch {
            log("BŁĄD zapisu \(p.stateFileName): \(error.localizedDescription)")
        }
        updateMeta { meta in
            meta.lastUpdated[p.id] = nowStr
        }
    }

    private func appendUpdateLog(_ entry: String) {
        let logURL = URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_update.log")
        let line = "\(DateFormatters.updateLogTime())  \(entry)\n"
        guard let data = line.data(using: .utf8) else { return }
        do {
            if FileManager.default.fileExists(atPath: logURL.path) {
                let h = try FileHandle(forWritingTo: logURL)
                defer { try? h.close() }
                _ = try h.seekToEnd()
                try h.write(contentsOf: data)
            } else {
                try data.write(to: logURL, options: .atomic)
            }
        } catch {
            log("OSTRZEŻENIE: nie udało się zapisać launcher_update.log: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func runShell(_ args: [String], timeout: TimeInterval = Tuning.defaultShellTimeout) -> (Int32, String) {
        guard !args.isEmpty else { return (-1, "Brak argumentów") }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: args[0])
        task.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        let readHandle = pipe.fileHandleForReading
        let writeHandle = pipe.fileHandleForWriting

        defer {
            try? readHandle.close()
            try? writeHandle.close()
        }

        let exitSem = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in
            exitSem.signal()
        }

        processLock.lock()
                if isCancelled() {
                    processLock.unlock()
                    return (-3, "Anulowano")
                }
                do {
                    try task.run()
                    activeProcess = task
                    processLock.unlock()
                } catch {
                    processLock.unlock()
                    return (-1, error.localizedDescription)
                }

        defer {
            processLock.lock()
            if activeProcess === task { activeProcess = nil }
            processLock.unlock()
        }

        try? writeHandle.close()

        var outputData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outputData = (try? readHandle.readToEnd()) ?? Data()
            readGroup.leave()
        }

        let waitResult = exitSem.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            if task.isRunning {
                task.terminate()
            }
            _ = exitSem.wait(timeout: .now() + 2.0)
            if task.isRunning {
                kill(task.processIdentifier, SIGKILL)
            }
            _ = readGroup.wait(timeout: .now() + 2.0)
            return (-2, "Przekroczono limit czasu")
        }

        _ = readGroup.wait(timeout: .now() + 5.0)
        return (task.terminationStatus, String(data: outputData, encoding: .utf8) ?? "")
    }

    // MARK: - Rozwiazywanie szablonu klienta macOS (zdalny manifest + cache + lokalny fallback)

    private enum ResolvedTemplateSource {
        case zip(url: URL, sha256: String?, label: String)
        case appBundle(url: URL, label: String)

        var sha256: String? {
            switch self {
            case .zip(_, let sha, _): return sha
            case .appBundle: return nil
            }
        }
    }

    private func fetchRemoteClientManifest(forceRefresh: Bool = false, allowWhenCancelled: Bool = false) -> MacClientManifestJSON? {
        let rawURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else { return nil }

        if !forceRefresh {
            templateManifestLock.lock()
            let existing = cachedRemoteTemplateManifest
            templateManifestLock.unlock()
            if let existing = existing {
                return existing
            }
        }

        do {
            let url = try validatedHTTPSURL(rawURL)
            let data = try fetchWithRetry(url: url, maxBytes: 1_048_576, allowWhenCancelled: allowWhenCancelled)
            let decoded = try JSONDecoder().decode(MacClientManifestJSON.self, from: data)
            let arch = decoded.arch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard arch == "arm64" else {
                log("OSTRZEŻENIE: Zdalny manifest klienta ma nieobsługiwaną architekturę '\(decoded.arch)' (oczekiwano arm64).")
                return nil
            }
            let sha = decoded.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sha.isEmpty else {
                log("OSTRZEŻENIE: Zdalny manifest klienta nie zawiera templateSha256.")
                return nil
            }
            _ = try validatedHTTPSURL(decoded.templateUrl)

            templateManifestLock.lock()
            cachedRemoteTemplateManifest = decoded
            templateManifestLock.unlock()
            return decoded
        } catch {
            if !allowWhenCancelled && isCancelled() {
                return nil
            }
            log("OSTRZEŻENIE: Nie udało się pobrać zdalnego manifestu klienta macOS (\(error.localizedDescription)) — używam lokalnego fallbacku.")
            templateManifestLock.lock()
            let existing = cachedRemoteTemplateManifest
            templateManifestLock.unlock()
            return existing
        }
    }

    private func ensureRemoteTemplateDownloaded(
        manifest: MacClientManifestJSON,
        allowWhenCancelled: Bool = false
    ) throws -> URL {
        let fm = FileManager.default
        let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if fm.fileExists(atPath: cachedTemplateZipURL.path),
           let localSha = try? sha256File(at: cachedTemplateZipURL),
           localSha.lowercased() == expectedSha {
            return cachedTemplateZipURL
        }

        let templateURL = try validatedHTTPSURL(manifest.templateUrl)
        try fm.createDirectory(at: templateCacheDirURL, withIntermediateDirectories: true)

        log("Pobieranie zdalnego szablonu klienta macOS v\(manifest.version) (arm64)...")
        let data = try fetchWithRetry(
            url: templateURL,
            maxBytes: Tuning.maxTemplateZipSize,
            allowWhenCancelled: allowWhenCancelled
        )

        if !allowWhenCancelled && isCancelled() {
            throw URLError(.cancelled)
        }

        let actualSha = sha256Data(data).lowercased()
        guard actualSha == expectedSha else {
            throw NSError(
                domain: "SHA256",
                code: -12,
                userInfo: [NSLocalizedDescriptionKey: "Niezgodny SHA-256 szablonu OTClientTemplate.app.zip (oczekiwano \(expectedSha.prefix(12))..., otrzymano \(actualSha.prefix(12))...)"]
            )
        }

        let tmpURL = templateCacheDirURL.appendingPathComponent(".OTClientTemplate.app.zip.tmp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmpURL) }

        try data.write(to: tmpURL, options: .atomic)
        let _ = runShell(["/usr/bin/xattr", "-cr", tmpURL.path])

        if fm.fileExists(atPath: cachedTemplateZipURL.path) {
            _ = try fm.replaceItemAt(cachedTemplateZipURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: cachedTemplateZipURL)
        }
        let _ = runShell(["/usr/bin/xattr", "-cr", cachedTemplateZipURL.path])

        log("Zapisano zweryfikowany szablon w .mac_template_cache/OTClientTemplate.app.zip (v\(manifest.version)).")
        return cachedTemplateZipURL
    }

    private func resolveLocalFallbackTemplate() -> ResolvedTemplateSource? {
        let fm = FileManager.default
        if fm.fileExists(atPath: cachedTemplateZipURL.path) {
            let sha = try? sha256File(at: cachedTemplateZipURL).lowercased()
            return .zip(url: cachedTemplateZipURL, sha256: sha, label: ".mac_template_cache/OTClientTemplate.app.zip")
        }
        if fm.fileExists(atPath: baseDirTemplateZipURL.path) {
            let sha = try? sha256File(at: baseDirTemplateZipURL).lowercased()
            return .zip(url: baseDirTemplateZipURL, sha256: sha, label: "OTClientTemplate.app.zip (katalog launchera)")
        }
        if let zipURL = embeddedZipURL {
            let sha = try? sha256File(at: zipURL).lowercased()
            return .zip(url: zipURL, sha256: sha, label: "wbudowany OTClientTemplate.app.zip")
        }
        if let embApp = embeddedAppURL {
            return .appBundle(url: embApp, label: "wbudowany OTClientTemplate.app")
        }
        return nil
    }

    private func resolveActiveTemplate(
        allowNetworkDownload: Bool,
        forceRefreshManifest: Bool = false,
        allowWhenCancelled: Bool = false
    ) -> ResolvedTemplateSource? {
        let rawManifestURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: forceRefreshManifest, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if FileManager.default.fileExists(atPath: cachedTemplateZipURL.path),
               let localSha = try? sha256File(at: cachedTemplateZipURL),
               localSha.lowercased() == expectedSha {
                return .zip(url: cachedTemplateZipURL, sha256: expectedSha, label: "zdalny cache v\(manifest.version)")
            }
            if allowNetworkDownload {
                do {
                    let cachedURL = try ensureRemoteTemplateDownloaded(manifest: manifest, allowWhenCancelled: allowWhenCancelled)
                    return .zip(url: cachedURL, sha256: expectedSha, label: "zdalny manifest v\(manifest.version)")
                } catch {
                    if !allowWhenCancelled && isCancelled() {
                        return nil
                    }
                    log("OSTRZEŻENIE: Pobieranie zdalnego szablonu nie powiodło się (\(error.localizedDescription)) — próbuję lokalnego fallbacku.")
                }
            }
        }
        return resolveLocalFallbackTemplate()
    }

    private func resolveExpectedTemplateInfo(allowWhenCancelled: Bool = true) -> (sha256: String?, zipURL: URL?, fromRemote: Bool) {
        let rawManifestURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let zipOpt = FileManager.default.fileExists(atPath: cachedTemplateZipURL.path) ? cachedTemplateZipURL : nil
            return (expectedSha, zipOpt, true)
        }
        if let local = resolveLocalFallbackTemplate() {
            switch local {
            case .zip(let url, let sha, _):
                return (sha, url, false)
            case .appBundle:
                return (nil, nil, false)
            }
        }
        return (nil, nil, false)
    }

    // MARK: - Weryfikacja integralnosci .app (Self-Heal)

    private func verifyAppBundleHealth(for p: ServerProfile) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }

        let fm = FileManager.default
        let app = appURL(for: p)
        let bin = app.appendingPathComponent("Contents/MacOS/OTClient").path
        let plistURL = app.appendingPathComponent("Contents/Info.plist")

        guard fm.fileExists(atPath: app.path),
              fm.isExecutableFile(atPath: bin),
              fm.fileExists(atPath: plistURL.path) else {
            return false
        }

        let expectedTemplate = resolveExpectedTemplateInfo(allowWhenCancelled: true)
        if let expectedSha = expectedTemplate.sha256, !expectedSha.isEmpty {
            let meta = readMacMeta()
            if let installedSha = meta.installedTemplateSha256[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !installedSha.isEmpty {
                if installedSha.lowercased() != expectedSha.lowercased() {
                    return false
                }
            } else if expectedTemplate.fromRemote {
                return false
            }
        }

        if let zipURL = expectedTemplate.zipURL,
           let zipAttrs = try? fm.attributesOfItem(atPath: zipURL.path),
           let binAttrs = try? fm.attributesOfItem(atPath: bin),
           let zipDate = zipAttrs[.modificationDate] as? Date,
           let binDate = binAttrs[.modificationDate] as? Date,
           zipDate > binDate.addingTimeInterval(2.0) {
            return false
        }

        do {
            let plistData = try Data(contentsOf: plistURL)
            guard let dict = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
                return false
            }
            guard (dict["CFBundleDisplayName"] as? String) == p.displayName else {
                return false
            }
            let gmRaw = dict["LSSupportsGameMode"]
            let gameModeEnabled: Bool
            if let b = gmRaw as? Bool {
                gameModeEnabled = b
            } else if let s = gmRaw as? String {
                gameModeEnabled = (s.lowercased() == "true")
            } else {
                gameModeEnabled = false
            }
            guard gameModeEnabled else {
                return false
            }
        } catch {
            return false
        }

        let (csCode, _) = runShell(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", app.path],
            timeout: Tuning.codesignVerifyTimeout
        )
        return csCode == 0
    }

    @discardableResult
    private func ensureHealthyApp(for p: ServerProfile, rebuildLog: String) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }
        if isCancelled() { return false }
        if verifyAppBundleHealth(for: p) {
            writeRuntimeOptionsConfig(for: p)
            return true
        }
        if isCancelled() { return false }
        log(rebuildLog)
        return syncBuildBlocking(for: p)
    }

    // MARK: - Siec, walidacja i manifest .files.gz

    private func validatedHTTPSURL(_ urlStr: String) throws -> URL {
        guard let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host != nil else {
            throw NSError(domain: "URL", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bledny URL"])
        }
        return url
    }

    private func isTransientError(_ error: Error) -> Bool {
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet:
                return true
            default:
                return false
            }
        }
        let ns = error as NSError
        if ns.domain == "HTTP" {
            return ns.code == 429 || (500...599).contains(ns.code)
        }
        return false
    }

    private func isAuthOrExpiredHTTP(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "HTTP" && (ns.code == 401 || ns.code == 403 || ns.code == 410)
    }

    private func sleepCheckingCancel(_ seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if isCancelled() { return false }
            Thread.sleep(forTimeInterval: min(0.05, max(0, deadline.timeIntervalSinceNow)))
        }
        return !isCancelled()
    }

    private func fetchWithRetry(
        url: URL,
        resolveSourceURL: URL? = nil,
        range: (start: Int64, end: Int64)? = nil,
        maxBytes: Int64 = Int64(Tuning.maxGunzipSize),
        allowWhenCancelled: Bool = false,
        onBytesReceived: ((Int64) -> Void)? = nil
    ) throws -> Data {
        var currentURL = url
        var didReResolve = false
        var attempt = 0

        while true {
            if !allowWhenCancelled && isCancelled() {
                throw URLError(.cancelled)
            }
            var attemptBytes: Int64 = 0
            do {
                return try httpClient.fetch(
                    url: currentURL,
                    range: range,
                    maxBytes: maxBytes,
                    allowWhenCancelled: allowWhenCancelled,
                    onBytesReceived: onBytesReceived == nil ? nil : { delta in
                        attemptBytes += delta
                        onBytesReceived?(delta)
                    }
                )
            } catch {
                if attemptBytes > 0 {
                    onBytesReceived?(-attemptBytes)
                }
                if !allowWhenCancelled && isCancelled() {
                    throw URLError(.cancelled)
                }
                if isAuthOrExpiredHTTP(error), let src = resolveSourceURL, !didReResolve {
                    didReResolve = true
                    currentURL = httpClient.resolve(src)
                    continue
                }
                let ns = error as NSError
                if ns.domain == "HTTP" && (400...499).contains(ns.code) && ns.code != 429 {
                    throw error
                }
                if isTransientError(error) && attempt < Tuning.retryBackoffs.count {
                    let delay = Tuning.retryBackoffs[attempt]
                    attempt += 1
                    if !allowWhenCancelled {
                        guard sleepCheckingCancel(delay) else {
                            throw URLError(.cancelled)
                        }
                    } else {
                        Thread.sleep(forTimeInterval: delay)
                    }
                    continue
                }
                throw error
            }
        }
    }

    private func normalizeManifest(_ m: FileManifestJSON) throws -> FileManifestJSON {
        let makeManifestErr: (String) -> NSError = { msg in
            NSError(domain: "MANIFEST", code: -10, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        var normalizedFiles: [RemoteFileEntry] = []
        normalizedFiles.reserveCapacity(m.files.count)

        for entry in m.files {
            guard let normP = sanitizeRelativePath(entry.p) else {
                throw makeManifestErr("Nieprawidlowa sciezka w manifescie: \(entry.p)")
            }
            guard !entry.h.isEmpty else {
                throw makeManifestErr("Brak sumy SHA-256 w manifescie dla: \(normP)")
            }
            guard entry.s >= 0,
                  entry.c >= 0,
                  entry.o >= 0,
                  Int64(entry.s) <= Tuning.maxManifestFileSize,
                  Int64(entry.c) <= Tuning.maxManifestFileSize,
                  (entry.m == 0 || entry.m == 8) else {
                throw makeManifestErr("Nieprawidlowe parametry rozmiaru/metody dla: \(normP)")
            }
            if entry.m == 0 && entry.c != entry.s {
                throw makeManifestErr("Niespojny rozmiar store (m=0) dla: \(normP)")
            }
            if entry.s > 0 && entry.c <= 0 {
                throw makeManifestErr("Zerowy rozmiar skompresowany dla niepustego pliku: \(normP)")
            }
            let (_, overflow) = entry.o.addingReportingOverflow(Int64(entry.c))
            if overflow {
                throw makeManifestErr("Przepelnienie offsetu dla: \(normP)")
            }

            normalizedFiles.append(RemoteFileEntry(
                p: normP,
                s: entry.s,
                h: entry.h,
                o: entry.o,
                c: entry.c,
                m: entry.m
            ))
        }

        var normalizedDirs: [String]? = nil
        if let rawDirs = m.emptyDirs {
            var cleanDirs: [String] = []
            cleanDirs.reserveCapacity(rawDirs.count)
            var skippedCount = 0
            for d in rawDirs {
                if let normD = sanitizeRelativePath(d) {
                    cleanDirs.append(normD)
                } else {
                    skippedCount += 1
                }
            }
            if skippedCount > 0 {
                log("OSTRZEŻENIE: Pominięto \(skippedCount) nieprawidłowych wpisów w emptyDirs manifestu.")
            }
            normalizedDirs = cleanDirs
        }

        return FileManifestJSON(emptyDirs: normalizedDirs, files: normalizedFiles)
    }

    private func fetchGzipManifest(from urlStr: String, expectedSha256: String?, allowWhenCancelled: Bool = false) throws -> FileManifestJSON {
        let url = try validatedHTTPSURL(urlStr)
        let gzData = try fetchWithRetry(url: url, allowWhenCancelled: allowWhenCancelled)
        if let exp = expectedSha256, !exp.isEmpty {
            let actual = sha256Data(gzData)
            if actual.lowercased() != exp.lowercased() {
                throw NSError(domain: "SHA256", code: -2, userInfo: [NSLocalizedDescriptionKey: "Niezgodny SHA-256 dla .files.gz"])
            }
        } else {
            log("Manifest bez SHA-256 — brak weryfikacji integralności")
        }

        let jsonData = try gunzipInMemory(gzData)
        let decoded = try JSONDecoder().decode(FileManifestJSON.self, from: jsonData)
        return try normalizeManifest(decoded)
    }

    // MARK: - Filtry ochrony plikow

    private func shouldSkipEntry(_ entry: RemoteFileEntry, destRoot: URL) -> Bool {
        let rel = entry.p
        let comps = rel.split(separator: "/").map(String.init)
        if comps.contains(where: { $0.lowercased().hasSuffix(".app") }) { return true }
        let ext = URL(fileURLWithPath: rel).pathExtension.lowercased()
        if ["exe", "dll", "lnk", "pdb"].contains(ext) { return true }

        let dst = destRoot.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: dst.path) else {
            return false
        }

        let userRules = currentLocalProtection()
        for pat in userRules.doNotModify {
            if matchesProtectionGlob(rel, pattern: pat) {
                return true
            }
        }
        return false
    }

    private func computeNeededEntries(manifest: FileManifestJSON, destRoot: URL, checkCancellation: Bool = true) -> [RemoteFileEntry] {
        let files = manifest.files
        let count = files.count
        if count == 0 { return [] }

        let neededFlags = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        neededFlags.initialize(repeating: 0, count: count)
        defer { neededFlags.deallocate() }

        let rootPath = destRoot.path
        DispatchQueue.concurrentPerform(iterations: count) { i in
            if checkCancellation && self.isCancelled() { return }
            let entry = files[i]
            if self.shouldSkipEntry(entry, destRoot: destRoot) { return }
            let fullPath = rootPath + "/" + entry.p
            var st = stat()
            if stat(fullPath, &st) != 0 {
                neededFlags[i] = 1
                return
            }
            if (st.st_mode & S_IFMT) != S_IFREG {
                neededFlags[i] = 1
                return
            }
            if st.st_size != Int64(entry.s) {
                neededFlags[i] = 1
                return
            }
            let dstURL = URL(fileURLWithPath: fullPath)
            if let h = try? sha256File(at: dstURL), h.lowercased() == entry.h.lowercased() {
                return
            }
            neededFlags[i] = 1
        }

        if checkCancellation && isCancelled() {
            return []
        }

        var needed: [RemoteFileEntry] = []
        needed.reserveCapacity(count / 4)
        for i in 0..<count where neededFlags[i] != 0 {
            needed.append(files[i])
        }
        return needed
    }

    // MARK: - Generacje odswiezania i odswiezanie

    private func nextRefreshGeneration(for profileId: String) -> UInt64 {
        generationLock.lock()
        defer { generationLock.unlock() }
        let next = (refreshGeneration[profileId] ?? 0) &+ 1
        refreshGeneration[profileId] = next
        return next
    }

    private func isCurrentRefreshGeneration(_ gen: UInt64, for profileId: String) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return refreshGeneration[profileId] == gen
    }

    private func invalidateRefreshGeneration(for profileId: String) {
        generationLock.lock()
        refreshGeneration[profileId] = (refreshGeneration[profileId] ?? 0) &+ 1
        generationLock.unlock()
    }

    // MARK: - Delta Self-Updater launchera macOS (.app)

    func openLauncherReleasesPage() {
        if let url = URL(string: Tuning.launcherReleasesURL) {
            NSWorkspace.shared.open(url)
        }
    }

    func dismissLauncherUpdate() {
        skipLauncherUpdate()
    }

    func skipLauncherUpdate() {
        if let ver = availableLauncherUpdate?.version {
            launcherUpdateDismissedVersion = ver
            updateMeta { $0.skippedLauncherVersion = ver }
        }
        launcherUpdateError = nil
        stopOfflineRetryTimer()
        startupPhase = .ready
        startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
    }

    func cancelLauncherUpdate() {
        guard isApplyingLauncherUpdate else {
            skipLauncherUpdate()
            return
        }
        cancelActive()
    }

    func reopenLauncherUpdateScreen() {
        guard availableLauncherUpdate != nil, !isBusy, !isApplyingLauncherUpdate else { return }
        showAppOptions = false
        launcherUpdateError = nil
        startupPhase = .updateAvailable
    }

    private func startInitialServerRefreshIfNeeded(includeLauncherUpdate: Bool) {
        if hasStartedInitialServerRefresh { return }
        hasStartedInitialServerRefresh = true
        refreshAll(includeLauncherUpdate: includeLauncherUpdate)
    }

    private func startOfflineRetryTimer() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.offlineRetryTimer == nil else { return }
            let timer = Timer.scheduledTimer(withTimeInterval: Tuning.offlineRetryInterval, repeats: true) { [weak self] _ in
                guard let self = self, self.startupPhase == .offline else {
                    self?.stopOfflineRetryTimer()
                    return
                }
                self.runStartupCheck(isAutoRetry: true)
            }
            timer.tolerance = 0.5
            self.offlineRetryTimer = timer
        }
    }

    private func stopOfflineRetryTimer() {
        DispatchQueue.main.async {
            self.offlineRetryTimer?.invalidate()
            self.offlineRetryTimer = nil
        }
    }

    private func fetchShortTimeout(url: URL, maxBytes: Int64, timeout: TimeInterval = Tuning.startupCheckTimeout) throws -> (data: Data, statusCode: Int) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 1.0
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")

        let sem = DispatchSemaphore(value: 0)
        var outData: Data?
        var outResp: URLResponse?
        var outErr: Error?

        let task = session.dataTask(with: req) { data, resp, err in
            outData = data
            outResp = resp
            outErr = err
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + timeout + 1.5) == .timedOut {
            task.cancel()
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: [
                NSLocalizedDescriptionKey: "Przekroczono czas oczekiwania na połączenie"
            ])
        }

        if let err = outErr {
            throw err
        }
        guard let http = outResp as? HTTPURLResponse else {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse, userInfo: [
                NSLocalizedDescriptionKey: "Nieprawidłowa odpowiedź serwera"
            ])
        }
        let payload = outData ?? Data()
        if Int64(payload.count) > maxBytes {
            throw NSError(domain: "HTTP", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Odpowiedź przekracza dozwolony limit"
            ])
        }
        return (payload, http.statusCode)
    }

    private func isOfflineNetworkError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet,
                 NSURLErrorTimedOut,
                 NSURLErrorCannotFindHost,
                 NSURLErrorCannotConnectToHost,
                 NSURLErrorNetworkConnectionLost,
                 NSURLErrorDNSLookupFailed,
                 NSURLErrorInternationalRoamingOff,
                 NSURLErrorCallIsActive,
                 NSURLErrorDataNotAllowed,
                 NSURLErrorSecureConnectionFailed:
                return true
            default:
                return true
            }
        }
        return false
    }

    private func checkFastConnectivity() -> Bool {
        guard let firstURL = try? validatedHTTPSURL(profiles[0].launcherJsonURL) else { return true }
        do {
            let res = try fetchShortTimeout(url: firstURL, maxBytes: 1_048_576, timeout: Tuning.startupCheckTimeout)
            return res.statusCode >= 200 && res.statusCode < 500
        } catch {
            return !isOfflineNetworkError(error)
        }
    }

    private func evaluateLauncherManifestData(_ raw: Data) throws -> LauncherUpdateInfo? {
        let manifest = try JSONDecoder().decode(LauncherManifestJSON.self, from: raw)
        let currentVer = Tuning.currentLauncherVersion
        let remoteVer = manifest.version.trimmingCharacters(in: .whitespacesAndNewlines)

        guard compareSemver(remoteVer, currentVer) > 0 else {
            return nil
        }

        guard let macAsset = manifest.macos else { return nil }
        _ = try validatedHTTPSURL(macAsset.zipUrl)
        _ = try validatedHTTPSURL(macAsset.filesUrl)
        let zipSha = macAsset.zipSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filesSha = macAsset.filesSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard zipSha.count == 64, filesSha.count == 64 else { return nil }

        // Zabezpieczenie przed zapętleniem i wyliczenie dokładnego rozmiaru delty
        var estimatedDelta: Int64? = nil
        if let fileManifest = try? fetchGzipManifest(
            from: macAsset.filesUrl,
            expectedSha256: filesSha,
            allowWhenCancelled: true
        ) {
            let bundleURL = Bundle.main.bundleURL
            let needed = computeNeededLauncherEntries(manifest: fileManifest, bundleRoot: bundleURL)
            if needed.isEmpty {
                return nil
            }
            estimatedDelta = needed.reduce(Int64(0)) { $0 + Int64($1.c) }
        }

        return LauncherUpdateInfo(
            version: remoteVer,
            currentVersion: currentVer,
            zipUrl: macAsset.zipUrl,
            zipSha256: zipSha,
            zipSize: macAsset.zipSize,
            filesUrl: macAsset.filesUrl,
            filesSha256: filesSha,
            estimatedDeltaBytes: estimatedDelta
        )
    }

    func runStartupCheck(isAutoRetry: Bool = false) {
        startupCheckLock.lock()
        if isRunningStartupCheck {
            startupCheckLock.unlock()
            return
        }
        isRunningStartupCheck = true
        startupCheckLock.unlock()

        if !isAutoRetry {
            DispatchQueue.main.async {
                if self.startupPhase != .celebration && self.startupPhase != .updating {
                    self.startupPhase = .checking
                }
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            defer {
                self.startupCheckLock.lock()
                self.isRunningStartupCheck = false
                self.startupCheckLock.unlock()
            }

            let autoCheck = self.currentOptions().autoCheckLauncherUpdates

            if !autoCheck {
                let online = self.checkFastConnectivity()
                DispatchQueue.main.async {
                    if online {
                        self.stopOfflineRetryTimer()
                        self.startupPhase = .ready
                        self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                    } else {
                        self.startupPhase = .offline
                        self.startOfflineRetryTimer()
                    }
                }
                return
            }

            do {
                let manifestURL = try self.validatedHTTPSURL(Tuning.launcherManifestURL)
                let res = try self.fetchShortTimeout(
                    url: manifestURL,
                    maxBytes: Tuning.maxLauncherManifestBytes,
                    timeout: Tuning.startupCheckTimeout
                )

                if res.statusCode == 404 {
                    let online = self.checkFastConnectivity()
                    DispatchQueue.main.async {
                        if online {
                            self.stopOfflineRetryTimer()
                            self.availableLauncherUpdate = nil
                            self.startupPhase = .ready
                            self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                        } else {
                            self.startupPhase = .offline
                            self.startOfflineRetryTimer()
                        }
                    }
                    return
                }

                guard res.statusCode == 200 else {
                    let online = self.checkFastConnectivity()
                    DispatchQueue.main.async {
                        if online {
                            self.stopOfflineRetryTimer()
                            self.startupPhase = .ready
                            self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                        } else {
                            self.startupPhase = .offline
                            self.startOfflineRetryTimer()
                        }
                    }
                    return
                }

                if let info = try self.evaluateLauncherManifestData(res.data) {
                    let meta = self.readMacMeta()
                    let shouldSkipForGameExit = self.launchedFromGameExit && (meta.skippedLauncherVersion == info.version)
                    DispatchQueue.main.async {
                        self.stopOfflineRetryTimer()
                        let isNewNotice = self.availableLauncherUpdate?.version != info.version
                        self.availableLauncherUpdate = info
                        self.launcherUpdateError = nil
                        if isNewNotice {
                            let sizeHint = info.downloadBytes > 0 ? " (do pobrania: \(formatBytes(info.downloadBytes)))" : ""
                            self.log("Dostępna aktualizacja launchera: v\(info.version) (obecna v\(info.currentVersion))\(sizeHint).")
                        }
                        if shouldSkipForGameExit {
                            self.launcherUpdateDismissedVersion = info.version
                            self.startupPhase = .ready
                            self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                        } else {
                            self.startupPhase = .updateAvailable
                        }
                    }
                } else {
                    DispatchQueue.main.async {
                        self.stopOfflineRetryTimer()
                        self.availableLauncherUpdate = nil
                        self.startupPhase = .ready
                        self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                    }
                }
            } catch {
                if self.isOfflineNetworkError(error) {
                    DispatchQueue.main.async {
                        self.startupPhase = .offline
                        self.startOfflineRetryTimer()
                    }
                } else {
                    self.log("Sprawdzanie aktualizacji launchera: \(error.localizedDescription)")
                    let online = self.checkFastConnectivity()
                    DispatchQueue.main.async {
                        if online {
                            self.stopOfflineRetryTimer()
                            self.startupPhase = .ready
                            self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                        } else {
                            self.startupPhase = .offline
                            self.startOfflineRetryTimer()
                        }
                    }
                }
            }
        }
    }

    private func isLauncherCodeSignaturePath(_ rel: String) -> Bool {
        let lower = rel.lowercased()
        return lower == "contents/_codesignature" || lower.hasPrefix("contents/_codesignature/")
    }

    private func computeNeededLauncherEntries(manifest: FileManifestJSON, bundleRoot: URL) -> [RemoteFileEntry] {
        let fm = FileManager.default
        var needed: [RemoteFileEntry] = []
        for entry in manifest.files {
            if isLauncherCodeSignaturePath(entry.p) { continue }
            let localURL = bundleRoot.appendingPathComponent(entry.p)
            guard isInside(localURL, root: bundleRoot) else { continue }
            var st = stat()
            if stat(localURL.path, &st) != 0 || (st.st_mode & S_IFMT) != S_IFREG || st.st_size != Int64(entry.s) {
                needed.append(entry)
                continue
            }
            if !fm.fileExists(atPath: localURL.path) {
                needed.append(entry)
                continue
            }
            if let localSha = try? sha256File(at: localURL), localSha.lowercased() == entry.h.lowercased() {
                continue
            }
            needed.append(entry)
        }
        return needed
    }

    func checkForLauncherUpdate() {
        guard currentOptions().autoCheckLauncherUpdates else { return }

        launcherUpdateCheckLock.lock()
        if isCheckingLauncherUpdate {
            launcherUpdateCheckLock.unlock()
            return
        }
        isCheckingLauncherUpdate = true
        launcherUpdateCheckLock.unlock()

        DispatchQueue.global(qos: .utility).async {
            defer {
                self.launcherUpdateCheckLock.lock()
                self.isCheckingLauncherUpdate = false
                self.launcherUpdateCheckLock.unlock()
            }

            guard self.currentOptions().autoCheckLauncherUpdates else { return }

            do {
                let manifestURL = try self.validatedHTTPSURL(Tuning.launcherManifestURL)
                let res = try self.fetchShortTimeout(
                    url: manifestURL,
                    maxBytes: Tuning.maxLauncherManifestBytes,
                    timeout: Tuning.startupCheckTimeout
                )
                guard res.statusCode == 200 else { return }

                if let info = try self.evaluateLauncherManifestData(res.data) {
                    DispatchQueue.main.async {
                        let isNewNotice = self.availableLauncherUpdate?.version != info.version
                        self.availableLauncherUpdate = info
                        if isNewNotice {
                            let sizeHint = info.downloadBytes > 0 ? " (do pobrania: \(formatBytes(info.downloadBytes)))" : ""
                            self.log("Dostępna aktualizacja launchera: v\(info.version) (obecna v\(info.currentVersion))\(sizeHint).")
                        }
                        // Odśwież w tej samej sesji NIGDY nie wyrzuca z powrotem na pełny ekran,
                        // jeśli użytkownik pominął lub anulował tę wersję — zostaje tylko pigułka „Aktualizacja” w stopce.
                    }
                } else {
                    DispatchQueue.main.async {
                        if !self.isApplyingLauncherUpdate {
                            self.availableLauncherUpdate = nil
                        }
                    }
                }
            } catch {
                let ns = error as NSError
                if ns.domain != "HTTP" || ns.code != 404 {
                    self.log("Sprawdzanie aktualizacji launchera: \(error.localizedDescription)")
                }
            }
        }
    }

    private func applyLauncherDeltaToStaging(
        info: LauncherUpdateInfo,
        stagedAppURL: URL
    ) throws -> (downloadedBytes: Int64, updatedFiles: Int, alreadyUpToDate: Bool) {
        let fm = FileManager.default
        let bundleURL = Bundle.main.bundleURL

        DispatchQueue.main.async {
            self.launcherUpdateStatus = "Pobieranie zmian..."
            self.launcherUpdateProgress = 0.05
        }

        if isCancelled() {
            throw NSError(domain: "CANCEL", code: -999, userInfo: [NSLocalizedDescriptionKey: "Anulowano przez użytkownika"])
        }

        let manifest = try fetchGzipManifest(
            from: info.filesUrl,
            expectedSha256: info.filesSha256,
            allowWhenCancelled: false
        )

        if isCancelled() {
            throw NSError(domain: "CANCEL", code: -999, userInfo: [NSLocalizedDescriptionKey: "Anulowano przez użytkownika"])
        }

        let needed = computeNeededLauncherEntries(manifest: manifest, bundleRoot: bundleURL)
        if needed.isEmpty {
            return (0, 0, true)
        }

        DispatchQueue.main.async {
            self.launcherUpdateStatus = "Pobieranie zmian..."
            self.launcherUpdateProgress = 0.12
        }

        if fm.fileExists(atPath: stagedAppURL.path) {
            try? fm.removeItem(at: stagedAppURL)
        }

        let (cowCode, _) = runShell(["/bin/cp", "-cR", bundleURL.path, stagedAppURL.path], timeout: Tuning.defaultShellTimeout)
        if cowCode != 0 {
            try? fm.removeItem(at: stagedAppURL)
            let (cpCode, cpOut) = runShell(["/bin/cp", "-R", bundleURL.path, stagedAppURL.path], timeout: Tuning.defaultShellTimeout)
            guard cpCode == 0 else {
                throw NSError(domain: "SELFUPDATE", code: -10, userInfo: [
                    NSLocalizedDescriptionKey: "Nie udało się skopiować paczki .app do staging: \(cpOut)"
                ])
            }
        }

        // Usuń stary podpis (zostanie wygenerowany na nowo) oraz pliki nieobecne w nowym manifescie
        let stagedSigDir = stagedAppURL.appendingPathComponent("Contents/_CodeSignature")
        if fm.fileExists(atPath: stagedSigDir.path) {
            try? fm.removeItem(at: stagedSigDir)
        }

        let allowedRelPaths = Set(manifest.files.map { $0.p.lowercased() })
        let stagedRootPath = stagedAppURL.standardizedFileURL.path
        let stagedPrefix = stagedRootPath.hasSuffix("/") ? stagedRootPath : stagedRootPath + "/"
        if let enumerator = fm.enumerator(
            at: stagedAppURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: []
        ) {
            var toRemove: [URL] = []
            for case let fileURL as URL in enumerator {
                let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard vals?.isRegularFile == true || vals?.isSymbolicLink == true else { continue }
                let fullPath = fileURL.standardizedFileURL.path
                guard fullPath.hasPrefix(stagedPrefix) else { continue }
                let rel = String(fullPath.dropFirst(stagedPrefix.count))
                if isLauncherCodeSignaturePath(rel) { continue }
                if !allowedRelPaths.contains(rel.lowercased()) {
                    toRemove.append(fileURL)
                }
            }
            for rmURL in toRemove {
                try? fm.removeItem(at: rmURL)
            }
        }

        if let dirs = manifest.emptyDirs {
            for d in dirs {
                if isLauncherCodeSignaturePath(d) { continue }
                let dirURL = stagedAppURL.appendingPathComponent(d)
                guard isInside(dirURL, root: stagedAppURL) else {
                    throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza paczką .app: \(d)"])
                }
                try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
            }
        }

        let emptyEntries = needed.filter { $0.s == 0 }
        let nonEmptyEntries = needed.filter { $0.s > 0 }
        var emptyWritten = 0
        for entry in emptyEntries {
            guard entry.h.lowercased() == Tuning.emptySHA256 else {
                throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
            }
            let dstURL = stagedAppURL.appendingPathComponent(entry.p)
            guard isInside(dstURL, root: stagedAppURL) else {
                throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza paczką .app: \(entry.p)"])
            }
            let parentURL = dstURL.deletingLastPathComponent()
            if parentURL.standardizedFileURL.path != stagedRootPath {
                try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
            }
            try Data().write(to: dstURL, options: .atomic)
            emptyWritten += 1
        }

        var totalDownloaded: Int64 = 0
        if !nonEmptyEntries.isEmpty {
            let zipURL = try validatedHTTPSURL(info.zipUrl)
            let cdnURL = httpClient.resolve(zipURL)
            let sorted = nonEmptyEntries.sorted { $0.o < $1.o }

            var batches: [RangeBatch] = []
            var largeEntries: [RemoteFileEntry] = []
            for e in sorted {
                if Int64(e.c) > Tuning.batchMaxSizeBytes {
                    largeEntries.append(e)
                    continue
                }
                let eEnd = e.o + Int64(e.c) - 1
                if var last = batches.last,
                   e.o >= last.end,
                   (e.o - last.end) <= Tuning.batchMaxGapBytes,
                   (eEnd - last.start + 1) <= Tuning.batchMaxSizeBytes {
                    last.end = max(last.end, eEnd)
                    last.entries.append(e)
                    batches[batches.count - 1] = last
                } else {
                    batches.append(RangeBatch(start: e.o, end: eEnd, entries: [e]))
                }
            }

            let totalBatchBytes: Int64 = batches.reduce(0) { $0 + ($1.end - $1.start + 1) }
            let totalLargeBytes: Int64 = largeEntries.reduce(0) { $0 + Int64($1.c) }
            totalDownloaded = totalBatchBytes + totalLargeBytes

            log("Self-update macOS: pobieranie delty (\(needed.count) plików, \(formatBytes(totalDownloaded)))...")
            DispatchQueue.main.async {
                self.launcherUpdateBytesTotal = totalDownloaded
                self.launcherUpdateBytesDone = 0
            }

            let accumulator = ProgressAccumulator(
                totalBytes: totalDownloaded,
                totalFiles: needed.count,
                initialWrittenFiles: emptyWritten,
                startTime: Date()
            ) { frac, curB, totB, mbps, _ in
                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 0.14 + min(1.0, max(0.0, frac)) * 0.66
                    self.launcherUpdateBytesDone = curB
                    self.launcherUpdateBytesTotal = totB
                    self.launcherUpdateSpeedMBps = mbps
                    self.launcherUpdateStatus = "Pobieranie zmian..."
                }
            }

            let sem = DispatchSemaphore(value: Tuning.maxConcurrentDownloads)
            let group = DispatchGroup()

            for batch in batches {
                if accumulator.hasError() || isCancelled() { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer {
                        sem.signal()
                        group.leave()
                    }
                    if accumulator.hasError() { return }
                    do {
                        let expectedLen64 = batch.end - batch.start + 1
                        let batchData = try self.fetchWithRetry(
                            url: cdnURL,
                            resolveSourceURL: zipURL,
                            range: (batch.start, batch.end),
                            maxBytes: expectedLen64,
                            onBytesReceived: { delta in accumulator.addBytes(delta) }
                        )
                        guard batchData.count == Int(expectedLen64) else {
                            throw NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Niezgodny rozmiar odpowiedzi HTTP Range"])
                        }
                        for entry in batch.entries {
                            let relStart = Int(entry.o - batch.start)
                            let relEnd = relStart + entry.c
                            guard relStart >= 0 && relEnd >= relStart && relEnd <= batchData.count else {
                                throw NSError(domain: "SLICE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Błędny offset dla \(entry.p)"])
                            }
                            let slice = batchData.subdata(in: relStart..<relEnd)
                            let rawData: Data
                            if entry.m == 0 {
                                rawData = slice
                            } else if entry.m == 8 {
                                guard let inflated = inflateRawDeflate(slice, expectedSize: entry.s) else {
                                    throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                                }
                                rawData = inflated
                            } else {
                                throw NSError(domain: "METHOD", code: entry.m, userInfo: [NSLocalizedDescriptionKey: "Nieobsługiwana metoda kompresji \(entry.m)"])
                            }

                            guard sha256Data(rawData).lowercased() == entry.h.lowercased() else {
                                throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Niezgodny SHA-256 dla \(entry.p)"])
                            }

                            let dstURL = stagedAppURL.appendingPathComponent(entry.p)
                            guard isInside(dstURL, root: stagedAppURL) else {
                                throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza paczką .app: \(entry.p)"])
                            }
                            let parentURL = dstURL.deletingLastPathComponent()
                            if parentURL.standardizedFileURL.path != stagedRootPath {
                                try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                            }
                            try rawData.write(to: dstURL, options: .atomic)
                            accumulator.incrementWrittenFiles()
                        }
                    } catch {
                        accumulator.recordError(error)
                    }
                }
            }

            for largeEntry in largeEntries {
                if accumulator.hasError() { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer {
                        sem.signal()
                        group.leave()
                    }
                    if accumulator.hasError() { return }
                    do {
                        try self.downloadLargeEntry(
                            largeEntry,
                            cdnURL: cdnURL,
                            zipURL: zipURL,
                            destRoot: stagedAppURL,
                            accumulator: accumulator
                        )
                    } catch {
                        accumulator.recordError(error)
                    }
                }
            }

            group.wait()
            if let err = accumulator.getError() {
                throw err
            }
        }

        // Upewnij się, że główna binarka ma bit wykonywalności +x
        let execURL = stagedAppURL.appendingPathComponent("Contents/MacOS/XXXOTS-Mac-Launcher")
        if fm.fileExists(atPath: execURL.path) {
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
        }

        return (totalDownloaded, needed.count, false)
    }

    private func applyLauncherFullZipToStaging(
        info: LauncherUpdateInfo,
        stagingDir: URL,
        stagedAppURL: URL
    ) throws {
        let fm = FileManager.default
        let zipURL = try validatedHTTPSURL(info.zipUrl)
        let fullZipURL = stagingDir.appendingPathComponent("XXXOTS-Launcher-macOS.zip")
        let unpackDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)

        if isCancelled() {
            throw NSError(domain: "CANCEL", code: -999, userInfo: [NSLocalizedDescriptionKey: "Anulowano przez użytkownika"])
        }

        let expectedTotal = info.zipSize ?? 0
        let dlStart = Date()
        var dlDone: Int64 = 0
        DispatchQueue.main.async {
            self.launcherUpdateStatus = "Pobieranie zmian..."
            self.launcherUpdateBytesDone = 0
            self.launcherUpdateBytesTotal = expectedTotal
            self.launcherUpdateSpeedMBps = 0
            self.launcherUpdateProgress = 0.18
        }

        let data = try fetchWithRetry(
            url: zipURL,
            maxBytes: Tuning.maxLauncherZipBytes,
            allowWhenCancelled: false,
            onBytesReceived: { delta in
                dlDone += delta
                let elapsed = max(0.15, Date().timeIntervalSince(dlStart))
                let mbps = (Double(dlDone) / (1024.0 * 1024.0)) / elapsed
                let frac = expectedTotal > 0 ? min(1.0, Double(dlDone) / Double(expectedTotal)) : 0.45
                DispatchQueue.main.async {
                    self.launcherUpdateBytesDone = dlDone
                    self.launcherUpdateBytesTotal = expectedTotal > 0 ? expectedTotal : dlDone
                    self.launcherUpdateSpeedMBps = mbps
                    self.launcherUpdateProgress = 0.18 + frac * 0.56
                }
            }
        )
        if isCancelled() {
            throw NSError(domain: "CANCEL", code: -999, userInfo: [NSLocalizedDescriptionKey: "Anulowano przez użytkownika"])
        }
        try data.write(to: fullZipURL, options: .atomic)

        let verifyStageStart = Date()
        DispatchQueue.main.async {
            self.launcherUpdateStatus = "Weryfikacja SHA-256..."
            self.launcherUpdateProgress = 0.78
        }

        let actualSha = try sha256File(at: fullZipURL).lowercased()
        let verifyElapsed = Date().timeIntervalSince(verifyStageStart)
        if verifyElapsed < Tuning.minSelfUpdateStageDuration {
            Thread.sleep(forTimeInterval: Tuning.minSelfUpdateStageDuration - verifyElapsed)
        }
        guard actualSha == info.zipSha256.lowercased() else {
            throw NSError(domain: "SHA256", code: -11, userInfo: [
                NSLocalizedDescriptionKey: "Niezgodny SHA-256 pełnej paczki launchera"
            ])
        }

        try? fm.removeItem(at: unpackDir)
        try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true)
        let (dittoCode, dittoOut) = runShell(["/usr/bin/ditto", "-xk", fullZipURL.path, unpackDir.path], timeout: Tuning.dittoShellTimeout)
        guard dittoCode == 0 else {
            throw NSError(domain: "DITTO", code: -12, userInfo: [
                NSLocalizedDescriptionKey: "Błąd rozpakowania pełnej paczki: \(dittoOut)"
            ])
        }

        let items = (try? fm.contentsOfDirectory(at: unpackDir, includingPropertiesForKeys: nil)) ?? []
        guard let extractedApp = items.first(where: { $0.pathExtension.lowercased() == "app" }) else {
            throw NSError(domain: "SELFUPDATE", code: -13, userInfo: [
                NSLocalizedDescriptionKey: "Nie znaleziono paczki .app w archiwum aktualizacji"
            ])
        }

        if fm.fileExists(atPath: stagedAppURL.path) {
            try? fm.removeItem(at: stagedAppURL)
        }
        try fm.moveItem(at: extractedApp, to: stagedAppURL)
        let execURL = stagedAppURL.appendingPathComponent("Contents/MacOS/XXXOTS-Mac-Launcher")
        if fm.fileExists(atPath: execURL.path) {
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
        }
    }

    private func spawnDetachedLauncherSwap(
        targetAppURL: URL,
        stagedAppURL: URL,
        stagingDir: URL
    ) throws {
        let scriptURL = stagingDir.appendingPathComponent("swap_launcher.sh")
        let scriptContent = """
        #!/bin/sh
        set -u
        OLD_PID="$1"
        TARGET_APP="$2"
        STAGED_APP="$3"
        STAGING_DIR="$4"
        BACKUP_APP="${TARGET_APP}.old_update_${OLD_PID}"

        i=0
        while kill -0 "$OLD_PID" 2>/dev/null; do
          i=$((i + 1))
          if [ "$i" -ge 150 ]; then
            break
          fi
          sleep 0.2
        done

        rm -rf "$BACKUP_APP" 2>/dev/null || true
        if mv "$TARGET_APP" "$BACKUP_APP"; then
          if mv "$STAGED_APP" "$TARGET_APP"; then
            rm -rf "$BACKUP_APP" "$STAGING_DIR" 2>/dev/null || true
            /usr/bin/open -a "$TARGET_APP" >/dev/null 2>&1 || true
            exit 0
          else
            mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
          fi
        fi
        rm -rf "$STAGING_DIR" 2>/dev/null || true
        exit 1
        """
        try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            scriptURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            targetAppURL.path,
            stagedAppURL.path,
            stagingDir.path
        ]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    func applyLauncherUpdate() {
        guard let info = availableLauncherUpdate else { return }
        guard !isApplyingLauncherUpdate else { return }
        guard !isBusy else {
            let msg = "Nie można zaktualizować launchera podczas aktywnej aktualizacji gry — poczekaj na zakończenie."
            log(msg)
            launcherUpdateError = msg
            return
        }
        guard isBaseDirWritable() else {
            let msg = "Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś aplikację lub pobierz wydanie ręcznie z GitHub."
            log("BŁĄD self-update: \(msg)")
            launcherUpdateError = msg
            return
        }

        resetCancelState()
        stopOfflineRetryTimer()
        isBusy = true
        isApplyingLauncherUpdate = true
        startupPhase = .updating
        launcherUpdateError = nil
        launcherUpdateProgress = 0.03
        launcherUpdateBytesDone = 0
        launcherUpdateBytesTotal = info.downloadBytes
        launcherUpdateSpeedMBps = 0
        launcherUpdateStatus = "Pobieranie zmian..."

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let stagingDir = fm.temporaryDirectory.appendingPathComponent(
                "xxxots_launcher_update_\(UUID().uuidString)",
                isDirectory: true
            )
            let targetAppURL = Bundle.main.bundleURL
            let stagedAppURL = stagingDir.appendingPathComponent(targetAppURL.lastPathComponent, isDirectory: true)
            var handoffStarted = false
            var wasCancelled = false

            func ensureMinStageDuration(_ start: Date) {
                let elapsed = Date().timeIntervalSince(start)
                if elapsed < Tuning.minSelfUpdateStageDuration {
                    Thread.sleep(forTimeInterval: Tuning.minSelfUpdateStageDuration - elapsed)
                }
            }

            defer {
                if !handoffStarted {
                    try? fm.removeItem(at: stagingDir)
                    DispatchQueue.main.async {
                        self.isApplyingLauncherUpdate = false
                        self.isBusy = false
                        self.launcherUpdateProgress = 0
                        self.launcherUpdateStatus = ""
                        self.launcherUpdateBytesDone = 0
                        self.launcherUpdateBytesTotal = 0
                        self.launcherUpdateSpeedMBps = 0
                        if wasCancelled {
                            self.skipLauncherUpdate()
                        } else if self.startupPhase == .updating {
                            self.startupPhase = .updateAvailable
                        }
                    }
                }
            }

            do {
                try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

                var alreadyUpToDate = false
                do {
                    let deltaRes = try self.applyLauncherDeltaToStaging(info: info, stagedAppURL: stagedAppURL)
                    alreadyUpToDate = deltaRes.alreadyUpToDate
                    if !alreadyUpToDate {
                        self.log("Self-update macOS (delta): zaktualizowano \(deltaRes.updatedFiles) plików (\(formatBytes(deltaRes.downloadedBytes))).")
                    }
                } catch {
                    let ns = error as NSError
                    if self.isCancelled() || ns.domain == "CANCEL" {
                        wasCancelled = true
                        return
                    }
                    self.log("OSTRZEŻENIE self-update (delta nie powiodła się): \(error.localizedDescription) — przełączam na pełną paczkę .zip...")
                    try? fm.removeItem(at: stagedAppURL)
                    try self.applyLauncherFullZipToStaging(info: info, stagingDir: stagingDir, stagedAppURL: stagedAppURL)
                    self.log("Self-update macOS: pobrano i rozpakowano pełną paczkę .zip.")
                }

                if self.isCancelled() {
                    wasCancelled = true
                    return
                }

                if alreadyUpToDate {
                    self.log("Launcher jest już w pełni aktualny (wszystkie pliki odpowiadają v\(info.version)).")
                    DispatchQueue.main.async {
                        self.availableLauncherUpdate = nil
                        self.startupPhase = .ready
                        self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                    }
                    return
                }

                let verifyStart = Date()
                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 0.84
                    self.launcherUpdateStatus = "Weryfikacja SHA-256..."
                }
                ensureMinStageDuration(verifyStart)

                if self.isCancelled() {
                    wasCancelled = true
                    return
                }

                let installStart = Date()
                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 0.90
                    self.launcherUpdateStatus = "Instalowanie..."
                }

                _ = self.runShell(["/usr/bin/xattr", "-cr", stagedAppURL.path], timeout: Tuning.defaultShellTimeout)
                let (signCode, signOut) = self.runShell(["/usr/bin/codesign", "--force", "--deep", "--sign", "-", stagedAppURL.path], timeout: Tuning.defaultShellTimeout)
                guard signCode == 0 else {
                    throw NSError(domain: "CODESIGN", code: Int(signCode), userInfo: [
                        NSLocalizedDescriptionKey: "Błąd podpisywania nowej wersji launchera: \(signOut)"
                    ])
                }

                let (verCode, verOut) = self.runShell(["/usr/bin/codesign", "--verify", "--deep", "--strict", stagedAppURL.path], timeout: Tuning.codesignVerifyTimeout)
                guard verCode == 0 else {
                    throw NSError(domain: "CODESIGN", code: Int(verCode), userInfo: [
                        NSLocalizedDescriptionKey: "Weryfikacja podpisu nowej paczki nie powiodła się: \(verOut)"
                    ])
                }
                ensureMinStageDuration(installStart)

                if self.isCancelled() {
                    wasCancelled = true
                    return
                }

                let restartStart = Date()
                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 1.0
                    self.launcherUpdateStatus = "Restartowanie..."
                }
                ensureMinStageDuration(restartStart)

                self.updateMeta { meta in
                    meta.pendingUpdateCelebration = PendingUpdateCelebration(
                        fromVersion: info.currentVersion,
                        toVersion: info.version
                    )
                    meta.skippedLauncherVersion = nil
                }

                self.appendUpdateLog("SELF-UPDATE MAC \(info.currentVersion) -> \(info.version)")
                try self.spawnDetachedLauncherSwap(
                    targetAppURL: targetAppURL,
                    stagedAppURL: stagedAppURL,
                    stagingDir: stagingDir
                )
                handoffStarted = true

                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                let ns = error as NSError
                if self.isCancelled() || ns.domain == "CANCEL" {
                    wasCancelled = true
                    self.log("Anulowano aktualizację launchera v\(info.version).")
                    return
                }
                self.log("BŁĄD self-update macOS: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.launcherUpdateError = error.localizedDescription
                }
            }
        }
    }

    private struct LandingStatusEntryJSON: Decodable {
        let online: Bool?
        let players: Int?
    }

    private struct LandingStatusResponseJSON: Decodable {
        let xxx: LandingStatusEntryJSON?
        let ultra: LandingStatusEntryJSON?
    }

    private static let onlineCountSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 5.0
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    private static func mapLandingEntry(_ entry: LandingStatusEntryJSON?) -> Int? {
        guard let e = entry else { return nil }
        if e.online == false { return 0 }
        guard let p = e.players, p >= 0, p <= 50_000 else { return nil }
        return p
    }

    private static func syncFetchText(urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) XXXOTS-Launcher/\(Tuning.currentLauncherVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let sem = DispatchSemaphore(value: 0)
        var result: String? = nil
        let task = onlineCountSession.dataTask(with: req) { data, response, _ in
            defer { sem.signal() }
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data, let text = String(data: data, encoding: .utf8) {
                result = text
            }
        }
        task.resume()
        if sem.wait(timeout: .now() + 4.5) == .timedOut {
            task.cancel()
            return nil
        }
        return result
    }

    static func parseOnlinePlayersHTML(_ html: String) -> Int? {
        let patterns = [
            #"players-count["'][^>]*>\s*(\d{1,5})"#,
            #"(?:players\s+online|graczy\s+online|players_online|online\s*:)[^0-9]{0,48}(\d{1,5})"#
        ]
        let nsHtml = html as NSString
        let fullRange = NSRange(location: 0, length: nsHtml.length)
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = rx.firstMatch(in: html, options: [], range: fullRange),
               match.numberOfRanges > 1 {
                let numStr = nsHtml.substring(with: match.range(at: 1))
                if let val = Int(numStr), val >= 0, val <= 50_000 {
                    return val
                }
            }
        }
        let lower = html.lowercased()
        if lower.contains("is-offline") || lower.contains("server offline") || lower.contains("serwer offline") {
            return 0
        }
        return nil
    }

    func refreshOnlinePlayers() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var longCount: Int? = nil
            var ultraCount: Int? = nil
            let ts = Int(Date().timeIntervalSince1970 * 1000)

            if let jsonText = Self.syncFetchText(urlString: "https://xxxots.pl/landing-status.php?_t=\(ts)"),
               let jsonData = jsonText.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(LandingStatusResponseJSON.self, from: jsonData) {
                longCount = Self.mapLandingEntry(parsed.xxx)
                ultraCount = Self.mapLandingEntry(parsed.ultra)
            }

            if longCount == nil, let html = Self.syncFetchText(urlString: "https://xxxots.pl/online?_t=\(ts)") {
                longCount = Self.parseOnlinePlayersHTML(html)
            }
            if ultraCount == nil, let html = Self.syncFetchText(urlString: "https://ultra.xxxots.pl/online?_t=\(ts)") {
                ultraCount = Self.parseOnlinePlayersHTML(html)
            }

            DispatchQueue.main.async {
                guard let self = self else { return }
                self.states["long"]?.onlinePlayers = longCount
                self.states["ultra"]?.onlinePlayers = ultraCount
            }
        }
    }

    func refreshAll(includeLauncherUpdate: Bool = true) {
        refreshOnlinePlayers()
        if !Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DispatchQueue.global(qos: .utility).async {
                _ = self.fetchRemoteClientManifest(forceRefresh: true, allowWhenCancelled: true)
            }
        }
        if includeLauncherUpdate {
            checkForLauncherUpdate()
        }
        for p in profiles {
            refresh(profile: p)
        }
    }

    private func refresh(profile p: ServerProfile) {
        let startedAt = Date()
        let gen = nextRefreshGeneration(for: p.id)

        DispatchQueue.main.async {
            guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
            var st = self.states[p.id] ?? ServerRuntimeState()
            st.isChecking = true
            st.errorText = nil
            self.states[p.id] = st
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let finishWithMinDelay: (@escaping () -> Void) -> Void = { block in
                let elapsed = Date().timeIntervalSince(startedAt)
                let delay = max(0, Tuning.minRefreshDelay - elapsed)
                let guardedBlock = {
                    guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
                    block()
                }
                if delay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: guardedBlock)
                } else {
                    DispatchQueue.main.async(execute: guardedBlock)
                }
            }

            let fm = FileManager.default
            let local = self.loadLocalState(for: p)
            let curFolder = self.folderURL(for: p)
            let hasApp = fm.fileExists(atPath: curFolder.appendingPathComponent(p.appName).path)
            let hasInit = fm.fileExists(atPath: curFolder.appendingPathComponent("init.lua").path)

            DispatchQueue.main.async {
                guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
                var st = self.states[p.id] ?? ServerRuntimeState()
                st.localVersion = local.version
                st.lastUpdatedText = local.updatedAt
                st.hasAppBundle = hasApp
                st.hasClientFiles = hasInit
                self.states[p.id] = st
            }

            guard let url = try? self.validatedHTTPSURL(p.launcherJsonURL) else {
                self.log("BLAD (\(p.title)): Bledny URL")
                finishWithMinDelay {
                    self.states[p.id]?.isChecking = false
                    self.states[p.id]?.errorText = "Błąd sieci"
                }
                return
            }

            do {
                let data = try self.fetchWithRetry(url: url, allowWhenCancelled: true)
                let decoded = try JSONDecoder().decode(LauncherConfigJSON.self, from: data)
                let otc = decoded.otclient
                let folderName = self.sanitizeFolderName(otc.folder, fallback: p.defaultFolderName)
                let destRoot = URL(fileURLWithPath: self.baseDir).appendingPathComponent(folderName)
                let hasFiles = fm.fileExists(atPath: destRoot.appendingPathComponent("init.lua").path)
                let hasBundle = fm.fileExists(atPath: destRoot.appendingPathComponent(p.appName).path)

                var manifest: FileManifestJSON? = nil
                var deltaCount = 0
                var deltaBytes: Int64 = 0
                var exeChanged = false

                if let fUrl = otc.filesUrl {
                    do {
                        let m = try self.fetchGzipManifest(from: fUrl, expectedSha256: otc.filesSha256, allowWhenCancelled: true)
                        manifest = m

                        if let exeName = otc.executable,
                           let exeEntry = m.files.first(where: { $0.p.lowercased() == exeName.lowercased() }) {
                            let meta = self.readMacMeta()
                            if let prev = meta.exeSha256[p.id], prev.lowercased() != exeEntry.h.lowercased() {
                                exeChanged = true
                            }
                        }

                        if !hasFiles {
                            let allNonExe = m.files.filter { !self.shouldSkipEntry($0, destRoot: destRoot) }
                            deltaCount = allNonExe.count
                            deltaBytes = allNonExe.reduce(0) { $0 + Int64($1.c) }
                        } else if local.version != otc.version {
                            let diff = self.computeNeededEntries(manifest: m, destRoot: destRoot, checkCancellation: false)
                            deltaCount = diff.count
                            deltaBytes = diff.reduce(0) { $0 + Int64($1.c) }
                        }
                    } catch {
                        self.log("OSTRZEŻENIE manifestu (\(p.title)): \(error.localizedDescription)")
                    }
                }

                finishWithMinDelay {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.remoteConfig = otc
                    st.remoteManifest = manifest
                    st.localVersion = local.version
                    st.lastUpdatedText = local.updatedAt
                    st.hasClientFiles = hasFiles
                    st.hasAppBundle = hasBundle
                    st.deltaFilesCount = deltaCount
                    st.deltaDownloadBytes = deltaBytes
                    st.cppExeChangedWarning = exeChanged
                    st.isChecking = false
                    st.errorText = nil
                    self.states[p.id] = st
                }

                if deltaCount > 0 {
                    self.log("\(p.title): v\(otc.version) • do pobrania \(deltaCount) plikow (\(formatBytes(deltaBytes)))")
                } else {
                    self.log("\(p.title): aktualny (v\(otc.version), calosc ~\(otc.sizeMb ?? 0) MB)")
                }
            } catch {
                self.log("BLAD (\(p.title)): \(error.localizedDescription)")
                finishWithMinDelay {
                    self.states[p.id]?.isChecking = false
                    self.states[p.id]?.errorText = "Błąd sieci"
                }
            }
        }
    }

    // MARK: - Strumieniowe pobieranie duzych plikow (> 8 MB)

    private func downloadLargeEntry(
        _ entry: RemoteFileEntry,
        cdnURL: URL,
        zipURL: URL,
        destRoot: URL,
        accumulator: ProgressAccumulator
    ) throws {
        let fm = FileManager.default
        let dstURL = destRoot.appendingPathComponent(entry.p)
        guard isInside(dstURL, root: destRoot) else {
            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
        }
        let parentURL = dstURL.deletingLastPathComponent()
        if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
            guard isInside(parentURL, root: destRoot) else {
                throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
            }
            try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
        }

        let tmpURL = parentURL.appendingPathComponent(".\(dstURL.lastPathComponent).tmp-\(UUID().uuidString)")
        guard isInside(tmpURL, root: destRoot) else {
            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Plik tymczasowy poza katalogiem docelowym: \(entry.p)"])
        }
        defer { try? fm.removeItem(at: tmpURL) }

        guard fm.createFile(atPath: tmpURL.path, contents: nil) else {
            throw NSError(domain: "IO", code: -8, userInfo: [NSLocalizedDescriptionKey: "Nie można utworzyć pliku tymczasowego dla \(entry.p)"])
        }

        let totalCompressed = Int64(entry.c)

        if entry.m == 0 {
            let outHandle = try FileHandle(forWritingTo: tmpURL)
            var closed = false
            defer { if !closed { try? outHandle.close() } }

            var offset: Int64 = 0
            while offset < totalCompressed {
                if isCancelled() { throw URLError(.cancelled) }
                let chunkLen = min(Tuning.batchMaxSizeBytes, totalCompressed - offset)
                let start = entry.o + offset
                let end = start + chunkLen - 1
                let chunk = try fetchWithRetry(
                    url: cdnURL,
                    resolveSourceURL: zipURL,
                    range: (start, end),
                    maxBytes: chunkLen,
                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                )
                guard Int64(chunk.count) == chunkLen else {
                    throw NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Otrzymano \(chunk.count) B zamiast \(chunkLen) B"])
                }
                try outHandle.write(contentsOf: chunk)
                offset += chunkLen
            }
            try outHandle.close()
            closed = true
        } else if entry.m == 8 {
            let outHandle = try FileHandle(forWritingTo: tmpURL)
            var closed = false
            defer { if !closed { try? outHandle.close() } }

            let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
            memset(streamPtr, 0, MemoryLayout<compression_stream>.stride)
            defer { streamPtr.deallocate() }

            guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Nie udało się zainicjować dekompresora dla \(entry.p)"])
            }
            defer { compression_stream_destroy(streamPtr) }

            let outBufSize = Tuning.streamDecodeBufferSize
            let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outBufSize)
            defer { outBuf.deallocate() }

            var totalWritten: Int64 = 0
            var offset: Int64 = 0
            var reachedEnd = false

            while offset < totalCompressed {
                if isCancelled() { throw URLError(.cancelled) }
                let chunkLen = min(Tuning.batchMaxSizeBytes, totalCompressed - offset)
                let start = entry.o + offset
                let end = start + chunkLen - 1
                let isLast = (offset + chunkLen >= totalCompressed)

                let chunk = try fetchWithRetry(
                    url: cdnURL,
                    resolveSourceURL: zipURL,
                    range: (start, end),
                    maxBytes: chunkLen,
                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                )
                guard Int64(chunk.count) == chunkLen else {
                    throw NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Otrzymano \(chunk.count) B zamiast \(chunkLen) B"])
                }

                let flags: Int32 = isLast ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                try chunk.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
                    streamPtr.pointee.src_ptr = base
                    streamPtr.pointee.src_size = chunk.count

                    while true {
                        streamPtr.pointee.dst_ptr = outBuf
                        streamPtr.pointee.dst_size = outBufSize
                        let status = compression_stream_process(streamPtr, flags)
                        let produced = outBufSize - streamPtr.pointee.dst_size
                        if produced > 0 {
                            totalWritten += Int64(produced)
                            if totalWritten > Int64(entry.s) {
                                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                            }
                            let outSlice = Data(bytesNoCopy: outBuf, count: produced, deallocator: .none)
                            try outHandle.write(contentsOf: outSlice)
                        }
                        if status == COMPRESSION_STATUS_ERROR {
                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                        }
                        if status == COMPRESSION_STATUS_END {
                            reachedEnd = true
                            break
                        }
                        if !isLast && streamPtr.pointee.src_size == 0 && streamPtr.pointee.dst_size > 0 {
                            break
                        }
                        if isLast && streamPtr.pointee.src_size == 0 && produced == 0 {
                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Niekompletny strumień DEFLATE dla \(entry.p)"])
                        }
                    }
                }
                offset += chunkLen
            }

            try outHandle.close()
            closed = true

            guard reachedEnd && totalWritten == Int64(entry.s) else {
                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Niezgodny rozmiar po dekompresji \(entry.p)"])
            }
        } else {
            throw NSError(domain: "METHOD", code: entry.m, userInfo: [NSLocalizedDescriptionKey: "Nieobsługiwana metoda kompresji \(entry.m)"])
        }

        if isCancelled() { throw URLError(.cancelled) }
        let hash = try sha256File(at: tmpURL)
        guard hash.lowercased() == entry.h.lowercased() else {
            throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
        }

        if fm.fileExists(atPath: dstURL.path) {
            _ = try fm.replaceItemAt(dstURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: dstURL)
        }
        accumulator.incrementWrittenFiles()
    }

    // MARK: - Delta-Update HTTP Range + animacja zakonczenia

    func updateFiles(for p: ServerProfile) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        guard let otc = states[p.id]?.remoteConfig else {
            log("Brak danych manifestu dla \(p.title) — kliknij Odśwież.")
            return
        }
        let zipURL: URL
        do {
            zipURL = try validatedHTTPSURL(otc.url)
        } catch {
            log("Bledny URL dla \(p.title) — kliknij Odśwież.")
            return
        }

        let cachedManifest = states[p.id]?.remoteManifest
        resetCancelState()

        isBusy = true
        activeBusyProfileId = p.id
        recentlyCompletedId = nil
        progressValue = 0
        downloadBytesDone = 0
        downloadBytesTotal = 0
        downloadSpeedMBps = 0
        progressLabel = "Analiza różnic (.files.gz)..."

        DispatchQueue.global(qos: .userInitiated).async {
            var completedSuccess = false
            defer {
                self.resetCancelState()
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.activeBusyProfileId = nil
                    self.progressValue = 0
                    self.downloadBytesDone = 0
                    self.downloadBytesTotal = 0
                    self.downloadSpeedMBps = 0
                    self.progressLabel = ""
                    if completedSuccess {
                        self.recentlyCompletedId = p.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.completedBannerDuration) {
                            if self.recentlyCompletedId == p.id {
                                self.recentlyCompletedId = nil
                            }
                        }
                    }
                }
            }

            let fm = FileManager.default
            let destRoot = self.folderURL(for: p)
            do {
                try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
            } catch {
                self.log("BŁĄD tworzenia katalogu \(destRoot.lastPathComponent): \(error.localizedDescription)")
                return
            }

            do {
                let manifest: FileManifestJSON
                if let cached = cachedManifest {
                    manifest = cached
                } else if let fUrl = otc.filesUrl {
                    manifest = try self.fetchGzipManifest(from: fUrl, expectedSha256: otc.filesSha256, allowWhenCancelled: false)
                } else {
                    throw NSError(domain: "MANIFEST", code: -1, userInfo: [NSLocalizedDescriptionKey: "Brak filesUrl w launcher.json"])
                }

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                var exeChanged = false
                if let exeName = otc.executable,
                   let exeEntry = manifest.files.first(where: { $0.p.lowercased() == exeName.lowercased() }) {
                    self.updateMeta { meta in
                        if let prev = meta.exeSha256[p.id], prev.lowercased() != exeEntry.h.lowercased() {
                            exeChanged = true
                        }
                        meta.exeSha256[p.id] = exeEntry.h
                    }
                    if exeChanged {
                        self.log("⚠️ WATCHDOG C++ (\(p.title)): Admin zaktualizował \(exeName)!")
                    }
                }

                DispatchQueue.main.async { self.progressLabel = "Sprawdzanie sum SHA-256 na dysku..." }
                let needed = self.computeNeededEntries(manifest: manifest, destRoot: destRoot, checkCancellation: true)

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                if let dirs = manifest.emptyDirs {
                    for d in dirs {
                        let dirURL = destRoot.appendingPathComponent(d)
                        guard isInside(dirURL, root: destRoot) else {
                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(d)"])
                        }
                        try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
                    }
                }

                let emptyEntries = needed.filter { $0.s == 0 }
                let nonEmptyEntries = needed.filter { $0.s > 0 }

                var emptyWritten = 0
                for entry in emptyEntries {
                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }
                    guard entry.h.lowercased() == Tuning.emptySHA256 else {
                        throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
                    }
                    let dstURL = destRoot.appendingPathComponent(entry.p)
                    guard isInside(dstURL, root: destRoot) else {
                        throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
                    }
                    let parentURL = dstURL.deletingLastPathComponent()
                    if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
                        guard isInside(parentURL, root: destRoot) else {
                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
                        }
                        try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                    }
                    try Data().write(to: dstURL, options: .atomic)
                    emptyWritten += 1
                }

                if needed.isEmpty {
                    self.log("\(p.title): Wszystkie pliki są identyczne z wersją \(otc.version) (0 B do pobrania).")
                } else if nonEmptyEntries.isEmpty {
                    self.appendUpdateLog("MAC DELTA \(p.id) \(otc.version): zmienione \(emptyWritten), pobrane \(formatBytes(0))")
                    self.log("SUKCES (\(p.title) v\(otc.version)): pobrano \(formatBytes(0)) (\(emptyWritten) plików).")
                } else {
                    let sorted = nonEmptyEntries.sorted { $0.o < $1.o }
                    let totalCompressed: Int64 = sorted.reduce(0) { $0 + Int64($1.c) }
                    self.log("\(p.title): Pobieranie delty — \(needed.count) plików (\(formatBytes(totalCompressed)))...")

                    var batches: [RangeBatch] = []
                    var largeEntries: [RemoteFileEntry] = []

                    for e in sorted {
                        if Int64(e.c) > Tuning.batchMaxSizeBytes {
                            largeEntries.append(e)
                            continue
                        }
                        let eEnd = e.o + Int64(e.c) - 1
                        if var last = batches.last,
                           e.o >= last.end,
                           (e.o - last.end) <= Tuning.batchMaxGapBytes,
                           (eEnd - last.start + 1) <= Tuning.batchMaxSizeBytes {
                            last.end = max(last.end, eEnd)
                            last.entries.append(e)
                            batches[batches.count - 1] = last
                        } else {
                            batches.append(RangeBatch(start: e.o, end: eEnd, entries: [e]))
                        }
                    }

                    let totalBatchBytes: Int64 = batches.reduce(0) { $0 + ($1.end - $1.start + 1) }
                    let totalLargeBytes: Int64 = largeEntries.reduce(0) { $0 + Int64($1.c) }
                    let totalDownloadBytes = totalBatchBytes + totalLargeBytes
                    let totalRequestCount = batches.count + largeEntries.reduce(0) { acc, e in
                        acc + Int((Int64(e.c) + Tuning.batchMaxSizeBytes - 1) / Tuning.batchMaxSizeBytes)
                    }
                    self.log("\(p.title): Zoptymalizowano do \(totalRequestCount) zapytań HTTP Range (\(formatBytes(totalDownloadBytes))).")

                    DispatchQueue.main.async {
                        self.downloadBytesTotal = totalDownloadBytes
                        self.downloadBytesDone = 0
                        self.progressLabel = "Łączenie z serwerem plików..."
                    }
                    let cdnURL = self.httpClient.resolve(zipURL)
                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }

                    let accumulator = ProgressAccumulator(
                        totalBytes: totalDownloadBytes,
                        totalFiles: needed.count,
                        initialWrittenFiles: emptyWritten,
                        startTime: Date()
                    ) { frac, curB, totB, speed, label in
                        DispatchQueue.main.async {
                            self.progressValue = frac
                            self.downloadBytesDone = curB
                            self.downloadBytesTotal = totB
                            self.downloadSpeedMBps = speed
                            self.progressLabel = label
                        }
                    }

                    let sem = DispatchSemaphore(value: Tuning.maxConcurrentDownloads)
                    let group = DispatchGroup()

                    for batch in batches {
                        if self.isCancelled() || accumulator.hasError() { break }

                        sem.wait()
                        group.enter()
                        DispatchQueue.global(qos: .userInitiated).async {
                            defer {
                                sem.signal()
                                group.leave()
                            }
                            if self.isCancelled() || accumulator.hasError() { return }

                            do {
                                let expectedLen64 = batch.end - batch.start + 1
                                let batchData = try self.fetchWithRetry(
                                    url: cdnURL,
                                    resolveSourceURL: zipURL,
                                    range: (batch.start, batch.end),
                                    maxBytes: expectedLen64,
                                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                                )

                                let expectedLen = Int(expectedLen64)
                                guard batchData.count == expectedLen else {
                                    throw NSError(domain: "RANGE", code: -3, userInfo: [
                                        NSLocalizedDescriptionKey: "Otrzymano \(batchData.count) B zamiast \(expectedLen) B"
                                    ])
                                }

                                for entry in batch.entries {
                                    if self.isCancelled() { return }
                                    let relStart = Int(entry.o - batch.start)
                                    let relEnd = relStart + entry.c
                                    guard relStart >= 0 && relEnd >= relStart && relEnd <= batchData.count else {
                                        throw NSError(domain: "SLICE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Błędny offset dla \(entry.p)"])
                                    }
                                    let slice = batchData.subdata(in: relStart..<relEnd)
                                    let rawData: Data
                                    if entry.m == 0 {
                                        rawData = slice
                                    } else if entry.m == 8 {
                                        guard let inflated = inflateRawDeflate(slice, expectedSize: entry.s) else {
                                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                                        }
                                        rawData = inflated
                                    } else {
                                        throw NSError(domain: "METHOD", code: entry.m, userInfo: [NSLocalizedDescriptionKey: "Nieobsługiwana metoda kompresji \(entry.m)"])
                                    }

                                    let hash = sha256Data(rawData)
                                    guard hash.lowercased() == entry.h.lowercased() else {
                                        throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
                                    }

                                    let dstURL = destRoot.appendingPathComponent(entry.p)
                                    guard isInside(dstURL, root: destRoot) else {
                                        throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
                                    }
                                    let parentURL = dstURL.deletingLastPathComponent()
                                    if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
                                        guard isInside(parentURL, root: destRoot) else {
                                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
                                        }
                                        try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                                    }
                                    try rawData.write(to: dstURL, options: .atomic)

                                    accumulator.incrementWrittenFiles()
                                }
                            } catch {
                                accumulator.recordError(error)
                            }
                        }
                    }

                    for largeEntry in largeEntries {
                        if self.isCancelled() || accumulator.hasError() { break }

                        sem.wait()
                        group.enter()
                        DispatchQueue.global(qos: .userInitiated).async {
                            defer {
                                sem.signal()
                                group.leave()
                            }
                            if self.isCancelled() || accumulator.hasError() { return }

                            do {
                                try self.downloadLargeEntry(
                                    largeEntry,
                                    cdnURL: cdnURL,
                                    zipURL: zipURL,
                                    destRoot: destRoot,
                                    accumulator: accumulator
                                )
                            } catch {
                                accumulator.recordError(error)
                            }
                        }
                    }

                    group.wait()

                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }
                    if let err = accumulator.getError() {
                        throw err
                    }

                    accumulator.publishFinal()
                    let writtenFiles = accumulator.currentWrittenFiles()
                    self.appendUpdateLog("MAC DELTA \(p.id) \(otc.version): zmienione \(writtenFiles), pobrane \(formatBytes(totalDownloadBytes))")
                    self.log("SUKCES (\(p.title) v\(otc.version)): pobrano \(formatBytes(totalDownloadBytes)) (\(writtenFiles) plików).")
                }

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                DispatchQueue.main.async {
                    self.downloadBytesTotal = 0
                    self.progressValue = 0.96
                    self.progressLabel = "Weryfikacja i przygotowanie \(p.appName)..."
                }
                _ = self.ensureHealthyApp(for: p, rebuildLog: "Przebudowa i podpis \(p.appName) po aktualizacji...")

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                self.writeRuntimeOptionsConfig(for: p)
                self.ensureBarbelModsScaffold(for: p)
                self.applyRuntimeClientIcon(for: p)
                self.saveLocalVersion(otc.version, for: p)
                let updated = self.loadLocalState(for: p)
                self.invalidateRefreshGeneration(for: p.id)

                completedSuccess = true
                let hasAppNow = fm.fileExists(atPath: self.appURL(for: p).path)
                DispatchQueue.main.async {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.localVersion = otc.version
                    st.lastUpdatedText = updated.updatedAt
                    st.hasClientFiles = true
                    st.hasAppBundle = hasAppNow
                    st.deltaFilesCount = 0
                    st.deltaDownloadBytes = 0
                    st.cppExeChangedWarning = exeChanged
                    self.states[p.id] = st
                }
            } catch {
                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                } else {
                    self.log("BŁĄD aktualizacji \(p.title): \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Odtwarzanie i podpisywanie .app z szablonu portable

    func syncBuild(for p: ServerProfile, completion: (() -> Void)? = nil) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można naprawić \(p.appName) — najpierw zamknij wszystkie otwarte okna \(p.title).")
            return
        }

        resetCancelState()

        isBusy = true
        activeBusyProfileId = p.id
        downloadBytesTotal = 0
        progressValue = 0.35
        progressLabel = "Odtwarzanie \(p.appName) z szablonu..."

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.syncBuildBlocking(for: p)
            let hasAppNow = FileManager.default.fileExists(atPath: self.appURL(for: p).path)
            self.resetCancelState()
            DispatchQueue.main.async {
                self.isBusy = false
                self.activeBusyProfileId = nil
                self.progressValue = 0
                self.progressLabel = ""
                self.states[p.id]?.hasAppBundle = hasAppNow
                if ok { completion?() }
            }
        }
    }

    @discardableResult
    private func syncBuildBlocking(for p: ServerProfile) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }

        let fm = FileManager.default
        let targetDir = folderURL(for: p)
        let targetApp = appURL(for: p)

        if isCancelled() { return false }

        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Gra (\(p.title)) jest uruchomiona — zamknij wszystkie okna klienta przed naprawą \(p.appName).")
            return false
        }

        guard let templateSource = resolveActiveTemplate(allowNetworkDownload: true, forceRefreshManifest: true, allowWhenCancelled: false) else {
            log("BŁĄD: Brak szablonu OTClientTemplate.app.zip (sprawdź .mac_template_cache, katalog launchera lub paczkę launchera)!")
            return false
        }

        if isCancelled() { return false }

        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } catch {
            log("BŁĄD tworzenia katalogu docelowego \(targetDir.lastPathComponent): \(error.localizedDescription)")
            return false
        }

        if let staleItems = try? fm.contentsOfDirectory(atPath: targetDir.path) {
            for item in staleItems where item.hasPrefix(".xxxots_stage_") || (item.hasPrefix(".") && item.contains(".replaced-")) {
                try? fm.removeItem(at: targetDir.appendingPathComponent(item))
            }
        }

        let stageDir = targetDir.appendingPathComponent(".xxxots_stage_\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        } catch {
            log("BŁĄD tworzenia katalogu staging \(stageDir.lastPathComponent): \(error.localizedDescription)")
            return false
        }
        defer { try? fm.removeItem(at: stageDir) }

        var stagedApp = stageDir.appendingPathComponent("OTClient.app")

        switch templateSource {
        case .zip(let zipURL, _, let label):
            log("Odtwarzanie \(p.appName) ze źródła: \(label)...")
            let (uCode, uOut) = runShell(
                ["/usr/bin/ditto", "-x", "-k", zipURL.path, stageDir.path],
                timeout: Tuning.dittoShellTimeout
            )
            if uCode != 0 {
                log("BŁĄD rozpakowania OTClientTemplate.app.zip: \(uOut)")
                return false
            }
            if !fm.fileExists(atPath: stagedApp.path),
               let items = try? fm.contentsOfDirectory(atPath: stageDir.path),
               let firstApp = items.first(where: { $0.lowercased().hasSuffix(".app") }) {
                stagedApp = stageDir.appendingPathComponent(firstApp)
            }
            guard fm.fileExists(atPath: stagedApp.path) else {
                log("BŁĄD rozpakowania OTClientTemplate.app.zip: brak paczki .app w archiwum.")
                return false
            }
        case .appBundle(let embApp, let label):
            log("Odtwarzanie \(p.appName) ze źródła: \(label)...")
            let (cpCode, cpOut) = runShell(
                ["/bin/cp", "-R", embApp.path, stagedApp.path],
                timeout: Tuning.dittoShellTimeout
            )
            guard cpCode == 0 else {
                log("BŁĄD kopiowania wbudowanego .app: \(cpOut)")
                return false
            }
        }

        if isCancelled() { return false }

        var appliedIcon = false
        let iconResName = p.isUltra ? "icon_ultra.icns" : "icon_long.icns"
        if let resPath = Bundle.main.resourcePath {
            let srcIcns = "\(resPath)/\(iconResName)"
            if fm.fileExists(atPath: srcIcns) {
                let targetRes = stagedApp.appendingPathComponent("Contents/Resources")
                do {
                    try fm.createDirectory(at: targetRes, withIntermediateDirectories: true)
                    let dstIcns = targetRes.appendingPathComponent("AppIcon.icns")
                    if fm.fileExists(atPath: dstIcns.path) {
                        try fm.removeItem(at: dstIcns)
                    }
                    try fm.copyItem(atPath: srcIcns, toPath: dstIcns.path)
                    if let resItems = try? fm.contentsOfDirectory(atPath: targetRes.path) {
                        for fName in resItems where fName.lowercased().hasSuffix(".icns") && fName != "AppIcon.icns" {
                            let extraIcns = targetRes.appendingPathComponent(fName)
                            try fm.removeItem(at: extraIcns)
                            try fm.copyItem(atPath: srcIcns, toPath: extraIcns.path)
                        }
                    }
                    appliedIcon = true
                } catch {
                    log("BŁĄD kopiowania ikon .icns: \(error.localizedDescription)")
                    return false
                }
            }
        }

        let plistURL = stagedApp.appendingPathComponent("Contents/Info.plist")
        do {
            let plistData = try Data(contentsOf: plistURL)
            var plistFormat = PropertyListSerialization.PropertyListFormat.xml
            guard var plistDict = try PropertyListSerialization.propertyList(
                from: plistData,
                options: [],
                format: &plistFormat
            ) as? [String: Any] else {
                log("BŁĄD odczytu Info.plist: nieprawidłowy słownik")
                return false
            }

            plistDict["CFBundleIdentifier"] = p.bundleId
            plistDict["CFBundleDisplayName"] = p.displayName
            plistDict["CFBundleName"] = p.displayName
            plistDict["LSApplicationCategoryType"] = "public.app-category.role-playing-games"
            plistDict["LSSupportsGameMode"] = true
            plistDict["GCSupportsGameMode"] = true
            plistDict["LSMinimumSystemVersion"] = "14.0"
            plistDict["NSHighResolutionCapable"] = true
            plistDict["LSMultipleInstancesProhibited"] = false
            if appliedIcon {
                plistDict["CFBundleIconFile"] = "AppIcon"
                plistDict.removeValue(forKey: "CFBundleIconName")
            }

            let outPlist = try PropertyListSerialization.data(fromPropertyList: plistDict, format: plistFormat, options: 0)
            try outPlist.write(to: plistURL, options: .atomic)
        } catch {
            log("BŁĄD modyfikacji Info.plist: \(error.localizedDescription)")
            return false
        }

        if isCancelled() { return false }

        let stagedBin = stagedApp.appendingPathComponent("Contents/MacOS/OTClient").path
        let (xCode, xOut) = runShell(["/usr/bin/xattr", "-cr", stagedApp.path])
        if xCode != 0 {
            log("BŁĄD xattr -cr: \(xOut)")
            return false
        }

        let (chCode, chOut) = runShell(["/bin/chmod", "+x", stagedBin])
        if chCode != 0 {
            log("BŁĄD chmod +x: \(chOut)")
            return false
        }

        if isCancelled() { return false }

        let (csCode, csOut) = runShell(["/usr/bin/codesign", "--force", "--deep", "--sign", "-", stagedApp.path])
        guard csCode == 0 else {
            log("BŁĄD codesign: \(csOut)")
            return false
        }

        let (vCode, vOut) = runShell(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", stagedApp.path],
            timeout: Tuning.codesignVerifyTimeout
        )
        guard vCode == 0 else {
            log("BŁĄD weryfikacji codesign: \(vOut)")
            return false
        }

        if isCancelled() { return false }

        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Gra jest uruchomiona — pomijam podmianę .app")
            return false
        }

        let backupURL = targetDir.appendingPathComponent(".\(p.appName).replaced-\(UUID().uuidString)")
        let hadExisting = fm.fileExists(atPath: targetApp.path)
        if hadExisting {
            do {
                try fm.moveItem(at: targetApp, to: backupURL)
            } catch {
                log("BŁĄD przenoszenia istniejącej paczki \(p.appName): \(error.localizedDescription)")
                return false
            }
        }

        do {
            try fm.moveItem(at: stagedApp, to: targetApp)
        } catch {
            log("BŁĄD podmiany \(p.appName): \(error.localizedDescription)")
            if hadExisting {
                do {
                    try fm.moveItem(at: backupURL, to: targetApp)
                } catch {
                    log("BŁĄD przywracania poprzedniej paczki \(p.appName): \(error.localizedDescription)")
                }
            }
            return false
        }

        if hadExisting {
            do {
                try fm.removeItem(at: backupURL)
            } catch {
                log("OSTRZEŻENIE: nie udało się usunąć kopii zapasowej \(backupURL.lastPathComponent): \(error.localizedDescription)")
            }
        }

        for legacy in p.legacyAppNames {
            let legacyURL = targetDir.appendingPathComponent(legacy)
            if fm.fileExists(atPath: legacyURL.path) {
                do {
                    try fm.removeItem(at: legacyURL)
                } catch {
                    log("OSTRZEŻENIE: nie udało się usunąć starej paczki \(legacy): \(error.localizedDescription)")
                }
            }
        }

        let (lsCode, lsOut) = runShell([
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            "-f", targetApp.path
        ])
        if lsCode != 0 {
            log("OSTRZEŻENIE lsregister: \(lsOut)")
        }

        if let sha = templateSource.sha256, !sha.isEmpty {
            updateMeta { meta in
                meta.installedTemplateSha256[p.id] = sha.lowercased()
            }
        }

        writeRuntimeOptionsConfig(for: p)
        ensureBarbelModsScaffold(for: p)
        applyRuntimeClientIcon(for: p)

        log("OK: Gotowe \(p.displayName) (\(p.appName) • Game Mode ON • podpisano)")
        return true
    }

    // MARK: - Uruchamianie (MC + aktywne okno nad launcherem)

    private func applyRuntimeClientIcon(for p: ServerProfile) {
        guard let resPath = Bundle.main.resourcePath else { return }
        let srcName = p.isUltra ? "clienticon_ultra.png" : "clienticon_long.png"
        let srcURL = URL(fileURLWithPath: resPath).appendingPathComponent("assets/\(srcName)")
        let dstURL = folderURL(for: p).appendingPathComponent("data/images/clienticon.png")
        let dstDir = dstURL.deletingLastPathComponent()
        let fm = FileManager.default
        guard fm.fileExists(atPath: srcURL.path),
              fm.fileExists(atPath: dstDir.path) else { return }
        let tmpURL = dstDir.appendingPathComponent(".clienticon.tmp-\(UUID().uuidString).png")
        defer { try? fm.removeItem(at: tmpURL) }
        do {
            try fm.copyItem(at: srcURL, to: tmpURL)
            if fm.fileExists(atPath: dstURL.path) {
                _ = try fm.replaceItemAt(dstURL, withItemAt: tmpURL)
            } else {
                try fm.moveItem(at: tmpURL, to: dstURL)
            }
        } catch {
            log("BŁĄD kopiowania clienticon.png (\(p.title)): \(error.localizedDescription)")
        }
    }

    func launchClient(for p: ServerProfile, cleanMode: Bool = false) {
        let app = appURL(for: p)

        DispatchQueue.global(qos: .userInitiated).async {
            self.writeRuntimeOptionsConfig(for: p)
            self.ensureBarbelModsScaffold(for: p)
            self.applyRuntimeClientIcon(for: p)
            let healthy = self.verifyAppBundleHealth(for: p)
            DispatchQueue.main.async {
                if !healthy {
                    if self.isBusy {
                        self.log("Inna operacja w toku — spróbuj ponownie za chwilę.")
                        return
                    }
                    self.log("Wykryto brak lub nieaktualne \(p.appName) — automatyczna naprawa...")
                    self.syncBuild(for: p) {
                        self.writeRuntimeOptionsConfig(for: p)
                        self.openNewInstance(app, label: p.displayName, cleanMode: cleanMode)
                    }
                } else {
                    self.openNewInstance(app, label: p.displayName, cleanMode: cleanMode)
                }
            }
        }
    }

    private func openNewInstance(_ url: URL, label: String, cleanMode: Bool = false) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        cfg.activates = true
        cfg.environment["XXXOTS_CLEAN"] = cleanMode ? "1" : "0"
        let modeLabel = cleanMode ? "clean / PPM" : "normal / LPM"
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { runningApp, error in
            if let error = error {
                self.log("BŁĄD uruchomienia \(label) [tryb: \(modeLabel)]: \(error.localizedDescription)")
            } else {
                self.log("Uruchomiono \(label) [tryb: \(modeLabel)] (przenoszenie okna gry na wierzch)")
                DispatchQueue.main.async {
                    if let app = runningApp {
                        self.knownPidCleanMode[app.processIdentifier] = cleanMode
                        self.updateRunningCounts(notifyOnAllClosed: false)
                        NSApp.yieldActivation(to: app)
                        app.activate()
                    }
                    NSApp.windows.forEach { $0.orderBack(nil) }

                    DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.launchActivateDelay) {
                        runningApp?.activate()
                        self.updateRunningCounts()
                        if self.appOptions.autoCloseOnPlay {
                            if self.appOptions.relaunchOnClientsClosed {
                                self.spawnRelaunchWatcher()
                            }
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }
    }

    private func spawnRelaunchWatcher() {
        let launcherAppPath = Bundle.main.bundleURL.standardizedFileURL.path
        let launcherBinPath = Bundle.main.executableURL?.standardizedFileURL.path ?? ""
        let clientBins = profiles.map {
            appURL(for: $0).appendingPathComponent("Contents/MacOS/OTClient").standardizedFileURL.path
        }
        guard !clientBins.isEmpty else { return }

        let script = #"""
trap '' HUP
LAUNCHER_APP="$1"
LAUNCHER_BIN="$2"
shift 2

i=0
while [ "$i" -lt 20 ]; do
  found=0
  for bin in "$@"; do
    if /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$bin"; then
      found=1
      break
    fi
  done
  if [ "$found" -eq 1 ]; then break; fi
  /bin/sleep 0.5
  i=$((i + 1))
done

while :; do
  found=0
  for bin in "$@"; do
    if /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$bin"; then
      found=1
      break
    fi
  done
  if [ "$found" -eq 0 ]; then break; fi
  /bin/sleep 1.2
done

if [ -z "$LAUNCHER_BIN" ] || ! /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$LAUNCHER_BIN"; then
  /usr/bin/open -a "$LAUNCHER_APP" --args --from-game-exit
fi
"""#

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", script, "xxxots_relaunch_watcher", launcherAppPath, launcherBinPath] + clientBins
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
    }

    func uninstallClient(for p: ServerProfile) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)).")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można odinstalować \(p.title) — najpierw zamknij wszystkie otwarte okna gry.")
            return
        }

        isBusy = true
        activeBusyProfileId = p.id
        recentlyCompletedId = nil
        progressValue = 0.5
        downloadBytesDone = 0
        downloadBytesTotal = 0
        downloadSpeedMBps = 0
        progressLabel = "Odinstalowywanie \(p.title)..."

        let cachedManifest = states[p.id]?.remoteManifest
        DispatchQueue.global(qos: .userInitiated).async {
            self.buildLock.lock()
            defer {
                self.buildLock.unlock()
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.activeBusyProfileId = nil
                    self.progressValue = 0
                    self.progressLabel = ""
                }
            }

            let fm = FileManager.default
            let baseURL = URL(fileURLWithPath: self.baseDir)
            let dir = self.folderURL(for: p)

            guard isInside(dir, root: baseURL) else {
                self.log("BŁĄD: Nieprawidłowa ścieżka odinstalowania dla \(p.title).")
                return
            }

            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                self.log("Nie można odinstalować \(p.title) — gra jest nadal uruchomiona.")
                return
            }

            var removedAny = false
            if fm.fileExists(atPath: dir.path) {
                do {
                    try fm.removeItem(at: dir)
                    removedAny = true
                } catch {
                    self.log("BŁĄD usuwania folderu \(dir.lastPathComponent): \(error.localizedDescription)")
                    return
                }
            }

            let stateURL = self.stateFileURL(for: p)
            if fm.fileExists(atPath: stateURL.path) {
                do {
                    try fm.removeItem(at: stateURL)
                } catch {
                    self.log("OSTRZEŻENIE: nie udało się usunąć \(p.stateFileName): \(error.localizedDescription)")
                }
            }

            self.updateMeta { meta in
                meta.lastUpdated.removeValue(forKey: p.id)
                meta.exeSha256.removeValue(forKey: p.id)
                meta.installedTemplateSha256.removeValue(forKey: p.id)
            }

            self.invalidateRefreshGeneration(for: p.id)

            var deltaCount = 0
            var deltaBytes: Int64 = 0
            if let m = cachedManifest {
                let allNonExe = m.files.filter { !self.shouldSkipEntry($0, destRoot: dir) }
                deltaCount = allNonExe.count
                deltaBytes = allNonExe.reduce(0) { $0 + Int64($1.c) }
            }

            DispatchQueue.main.async {
                var st = self.states[p.id] ?? ServerRuntimeState()
                st.localVersion = "brak"
                st.lastUpdatedText = "—"
                st.hasClientFiles = false
                st.hasAppBundle = false
                st.deltaFilesCount = deltaCount
                st.deltaDownloadBytes = deltaBytes
                st.cppExeChangedWarning = false
                st.errorText = nil
                self.states[p.id] = st
            }

            if removedAny {
                self.log("Odinstalowano \(p.title) (usunięto \(dir.lastPathComponent)).")
            } else {
                self.log("Wyczyszczono stan \(p.title) (folder był już pusty).")
            }
        }
    }

    func fullUninstall() {
        guard !isBusy else {
            log("Inna operacja w toku — nie można rozpocząć pełnego odinstalowania.")
            return
        }
        for p in profiles {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                log("Nie można odinstalować — najpierw zamknij wszystkie otwarte okna \(p.title).")
                return
            }
        }

        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: baseDir).standardizedFileURL
        let homeURL = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL

        let forbiddenRoots: Set<String> = [
            "/",
            "/Applications",
            "/Users",
            homeURL.path,
            homeURL.appendingPathComponent("Desktop").path,
            homeURL.appendingPathComponent("Downloads").path,
            homeURL.appendingPathComponent("Documents").path,
            homeURL.appendingPathComponent("Applications").path
        ]

        var targetsToRemove: [String] = []
        let isDedicatedBaseDir = !forbiddenRoots.contains(baseURL.path) && baseURL.pathComponents.count >= 3

        if isDedicatedBaseDir {
            targetsToRemove.append(baseURL.path)
            if bundleURL.pathExtension.lowercased() == "app" && !isInside(bundleURL, root: baseURL) {
                targetsToRemove.append(bundleURL.path)
            }
        } else {
            for p in profiles {
                let dir = folderURL(for: p)
                if fm.fileExists(atPath: dir.path) {
                    targetsToRemove.append(dir.path)
                }
                let st = stateFileURL(for: p)
                if fm.fileExists(atPath: st.path) {
                    targetsToRemove.append(st.path)
                }
            }
            for extra in [
                "launcher_mac_options.json",
                "protection_rules.local.json",
                "launcher_mac_meta.json",
                "launcher_update.log",
                ".mac_template_cache"
            ] {
                let u = baseURL.appendingPathComponent(extra)
                if fm.fileExists(atPath: u.path) {
                    targetsToRemove.append(u.path)
                }
            }
            if bundleURL.pathExtension.lowercased() == "app" {
                targetsToRemove.append(bundleURL.path)
            }
        }

        guard !targetsToRemove.isEmpty else {
            log("Brak plików do usunięcia.")
            return
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 2; for p in \"$@\"; do rm -rf \"$p\"; done", "_"] + targetsToRemove
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            log("Rozpoczęto pełne odinstalowanie XXXOTS Launcher — zamykanie aplikacji...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.terminate(nil)
            }
        } catch {
            log("BŁĄD pełnego odinstalowania: \(error.localizedDescription)")
        }
    }
}

// MARK: - Komponenty UI

struct TileInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .white.opacity(0.92)
    var dotColor: Color? = nil
    var pulseGlow: Bool = false

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        let shouldPulse = pulseGlow && animOn
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let dot = dotColor {
                    ZStack {
                        if shouldPulse {
                            // Fala radarowa 1 (ostra rozchodzaca sie obrecz)
                            Circle()
                                .stroke(dot, lineWidth: 1.5)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave1 ? 3.1 : 0.9)
                                .opacity(radarWave1 ? 0.0 : 0.95)

                            // Fala radarowa 2 (miekkie echo)
                            Circle()
                                .stroke(dot.opacity(0.75), lineWidth: 1.2)
                                .blur(radius: 1.2)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave2 ? 2.6 : 0.9)
                                .opacity(radarWave2 ? 0.0 : 0.72)

                            // Stale oddychajace jadro syreny
                            Circle()
                                .fill(dot.opacity(glowOn ? 0.72 : 0.18))
                                .frame(width: 12, height: 12)
                                .blur(radius: 2.6)
                        }
                        Circle()
                            .fill(dot)
                            .frame(width: 6.5, height: 6.5)
                            .shadow(
                                color: shouldPulse ? dot.opacity(glowOn ? 0.95 : 0.35) : .clear,
                                radius: shouldPulse ? (glowOn ? 5.5 : 2.0) : 0
                            )
                    }
                    .frame(width: 10, height: 10)
                }
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(valueColor)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .shadow(
                        color: shouldPulse ? valueColor.opacity(glowOn ? 0.78 : 0.16) : .clear,
                        radius: shouldPulse ? (glowOn ? 7.5 : 2.0) : 0
                    )
            }
            .id(shouldPulse)
            .onAppear {
                guard shouldPulse else {
                    glowOn = false
                    radarWave1 = false
                    radarWave2 = false
                    return
                }
                glowOn = false
                radarWave1 = false
                radarWave2 = false
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    glowOn = true
                }
                withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                    radarWave1 = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    guard shouldPulse else { return }
                    withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                        radarWave2 = true
                    }
                }
            }
        }
    }
}

private final class FastAssetCache {
    static let shared = FastAssetCache()

    private struct CacheKey: Hashable {
        let name: String
        let maxPixel: Int
    }

    private let lock = NSLock()
    private var cache: [CacheKey: NSImage] = [:]

    func image(_ name: String, maxPixel: CGFloat? = nil) -> NSImage? {
        let key = CacheKey(name: name, maxPixel: maxPixel.map { Int($0) } ?? 0)
        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let raw = bundleImage(name) else { return nil }
        let out = maxPixel.map { Self.resized(raw, maxPixel: $0) } ?? raw
        lock.lock()
        cache[key] = out
        lock.unlock()
        return out
    }

    func prewarm() {
        _ = image("background.jpg", maxPixel: 1760)
        _ = image("background_ultra.jpg", maxPixel: 1760)
        _ = image("logo_long.png", maxPixel: 480) ?? image("logo.png", maxPixel: 480)
        _ = image("icon_ultra.png", maxPixel: 480) ?? image("logo_ultra.png", maxPixel: 480)
        _ = image("logo_long.png", maxPixel: 260) ?? image("logo.png", maxPixel: 260) ?? image("logo_tile.png", maxPixel: 260)
        _ = image("icon_ultra.png", maxPixel: 260) ?? image("logo_ultra.png", maxPixel: 260)
        for name in [
            "button_play.png", "button_hover_play.png",
            "button_update.png", "button_hover_update.png",
            "button_play_ultra.png", "button_hover_play_ultra.png",
            "button_update_ultra.png", "button_hover_update_ultra.png",
            "bg_button_update.png", "bg_button_update_ultra.png",
            "icon_play.png", "icon_update.png", "logo_company.png"
        ] {
            _ = image(name)
        }
    }

    private static func resized(_ img: NSImage, maxPixel: CGFloat) -> NSImage {
        let srcSize = img.size
        guard srcSize.width > 0 && srcSize.height > 0 else { return img }
        let repW = img.representations.first.map { CGFloat($0.pixelsWide) } ?? srcSize.width
        let repH = img.representations.first.map { CGFloat($0.pixelsHigh) } ?? srcSize.height
        let baseW = repW > 0 ? repW : srcSize.width
        let baseH = repH > 0 ? repH : srcSize.height
        let longest = max(baseW, baseH)
        guard longest > maxPixel else { return img }

        let scale = maxPixel / longest
        let dstW = max(1, Int((baseW * scale).rounded()))
        let dstH = max(1, Int((baseH * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dstW,
            pixelsHigh: dstH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return img }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            ctx.imageInterpolation = .high
            NSGraphicsContext.current = ctx
            img.draw(
                in: NSRect(x: 0, y: 0, width: dstW, height: dstH),
                from: NSRect(origin: .zero, size: srcSize),
                operation: .copy,
                fraction: 1.0
            )
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: dstW, height: dstH))
        out.addRepresentation(rep)
        return out
    }
}

struct ServerTileButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovered: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed {
                return isSelected ? 0.994 : 0.970
            }
            return isSelected ? 1.022 : (isHovered ? 1.004 : 0.988)
        }()

        configuration.label
            .brightness(pressed ? 0.04 : 0.0)
            .scaleEffect(targetScale)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.075)
                        : .spring(response: 0.34, dampingFraction: 0.62))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.36, dampingFraction: 0.62) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
    }
}

struct OnlinePlayersBadgeView: View {
    let count: Int?
    let isCapsule: Bool

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    private var statusColor: Color {
        guard let c = count else { return Color.white.opacity(0.50) }
        if c > 0 {
            return Color(red: 0.35, green: 0.90, blue: 0.42)
        }
        return Color(red: 1.0, green: 0.30, blue: 0.30)
    }

    private var labelText: String {
        if let c = count {
            return "Online: \(c)"
        }
        return "Online: —"
    }

    private var helpText: String {
        guard let c = count else { return "Nie udało się pobrać liczby graczy online" }
        if c == 0 { return "Aktualnie 0 graczy online (lub serwer offline)" }
        return "Aktualnie online: \(c) graczy"
    }

    private func syncPulse(_ shouldPulse: Bool) {
        guard shouldPulse else {
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            return
        }
        glowOn = false
        radarWave1 = false
        radarWave2 = false
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
            glowOn = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
            radarWave1 = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).delay(0.42).repeatForever(autoreverses: false)) {
            radarWave2 = true
        }
    }

    var body: some View {
        let isKnown = (count != nil)
        let shouldPulse = isKnown && animOn
        let dotSize: CGFloat = isCapsule ? 6.5 : 5.8
        let content = HStack(spacing: isCapsule ? 6 : 5) {
            ZStack {
                if shouldPulse {
                    Circle()
                        .stroke(statusColor, lineWidth: 1.35)
                        .frame(width: dotSize, height: dotSize)
                        .scaleEffect(radarWave1 ? 3.0 : 0.9)
                        .opacity(radarWave1 ? 0.0 : 0.92)

                    Circle()
                        .stroke(statusColor.opacity(0.70), lineWidth: 1.0)
                        .blur(radius: 1.0)
                        .frame(width: dotSize, height: dotSize)
                        .scaleEffect(radarWave2 ? 2.5 : 0.9)
                        .opacity(radarWave2 ? 0.0 : 0.68)

                    Circle()
                        .fill(statusColor.opacity(glowOn ? 0.68 : 0.18))
                        .frame(width: dotSize + 5, height: dotSize + 5)
                        .blur(radius: 2.2)
                }
                Circle()
                    .fill(statusColor)
                    .frame(width: dotSize, height: dotSize)
                    .shadow(
                        color: shouldPulse ? statusColor.opacity(glowOn ? 0.92 : 0.32) : .clear,
                        radius: shouldPulse ? (glowOn ? 5.0 : 1.8) : 0
                    )
            }
            .frame(width: isCapsule ? 10 : 9, height: isCapsule ? 10 : 9)

            Image(systemName: "person.2.fill")
                .font(.system(size: isCapsule ? 11 : 10, weight: .semibold))
                .foregroundColor(statusColor)
                .shadow(color: isKnown ? statusColor.opacity(0.55) : .clear, radius: 3)

            Text(labelText)
                .font(.system(size: isCapsule ? 11.5 : 10.8, weight: .bold))
                .monospacedDigit()
                .foregroundColor(statusColor)
                .shadow(
                    color: shouldPulse ? statusColor.opacity(glowOn ? 0.72 : 0.18) : .clear,
                    radius: shouldPulse ? (glowOn ? 6.5 : 1.8) : 0
                )
        }
        .id(shouldPulse)
        .onAppear { syncPulse(shouldPulse) }
        .onChange(of: shouldPulse) { _, newVal in syncPulse(newVal) }
        .help(helpText)

        if isCapsule {
            content
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.56))
                )
                .overlay(
                    Capsule()
                        .stroke(statusColor.opacity(isKnown ? 0.34 : 0.16), lineWidth: 1)
                )
                .shadow(color: isKnown ? statusColor.opacity(0.18) : Color.black.opacity(0.35), radius: 9)
        } else {
            content
                .padding(.top, 1)
        }
    }
}

struct LayoutDissolveParticlesView: View {
    let hiddenServerId: String
    let isGather: Bool
    let startDate: Date

    private struct ShardSpec {
        let xFrac: Double
        let yFrac: Double
        let size: Double
        let dx: Double
        let dy: Double
        let rot: Double
        let delay: Double
        let duration: Double
        let isSpark: Bool
    }

    private static let shards: [ShardSpec] = [
        ShardSpec(xFrac: 0.10, yFrac: 0.08, size: 7, dx: -58, dy: -48, rot: -55, delay: 0.000, duration: 1.08, isSpark: false),
        ShardSpec(xFrac: 0.26, yFrac: 0.12, size: 5, dx: -32, dy: -68, rot: 42, delay: 0.035, duration: 1.12, isSpark: true),
        ShardSpec(xFrac: 0.48, yFrac: 0.09, size: 8, dx: -4, dy: -72, rot: 68, delay: 0.070, duration: 1.15, isSpark: false),
        ShardSpec(xFrac: 0.72, yFrac: 0.11, size: 6, dx: 38, dy: -60, rot: 85, delay: 0.025, duration: 1.06, isSpark: false),
        ShardSpec(xFrac: 0.89, yFrac: 0.16, size: 5, dx: 66, dy: -42, rot: -74, delay: 0.090, duration: 1.18, isSpark: true),
        ShardSpec(xFrac: 0.15, yFrac: 0.22, size: 9, dx: -72, dy: -24, rot: -62, delay: 0.050, duration: 1.14, isSpark: false),
        ShardSpec(xFrac: 0.37, yFrac: 0.24, size: 6, dx: -24, dy: -44, rot: 30, delay: 0.120, duration: 1.20, isSpark: true),
        ShardSpec(xFrac: 0.61, yFrac: 0.21, size: 7, dx: 26, dy: -48, rot: 54, delay: 0.045, duration: 1.10, isSpark: false),
        ShardSpec(xFrac: 0.83, yFrac: 0.27, size: 8, dx: 64, dy: -22, rot: 78, delay: 0.110, duration: 1.16, isSpark: false),
        ShardSpec(xFrac: 0.08, yFrac: 0.36, size: 6, dx: -78, dy: -6, rot: -90, delay: 0.080, duration: 1.12, isSpark: true),
        ShardSpec(xFrac: 0.29, yFrac: 0.35, size: 8, dx: -42, dy: -18, rot: -45, delay: 0.015, duration: 1.08, isSpark: false),
        ShardSpec(xFrac: 0.52, yFrac: 0.34, size: 10, dx: 4, dy: -38, rot: 45, delay: 0.060, duration: 1.18, isSpark: false),
        ShardSpec(xFrac: 0.74, yFrac: 0.37, size: 5, dx: 48, dy: -14, rot: 60, delay: 0.145, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.92, yFrac: 0.41, size: 7, dx: 78, dy: -4, rot: 82, delay: 0.040, duration: 1.09, isSpark: false),
        ShardSpec(xFrac: 0.18, yFrac: 0.48, size: 7, dx: -64, dy: 8, rot: -68, delay: 0.130, duration: 1.21, isSpark: false),
        ShardSpec(xFrac: 0.40, yFrac: 0.47, size: 5, dx: -18, dy: -16, rot: 36, delay: 0.190, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.63, yFrac: 0.49, size: 8, dx: 34, dy: 10, rot: 58, delay: 0.085, duration: 1.15, isSpark: false),
        ShardSpec(xFrac: 0.85, yFrac: 0.52, size: 6, dx: 72, dy: 14, rot: 92, delay: 0.165, duration: 1.20, isSpark: true),
        ShardSpec(xFrac: 0.11, yFrac: 0.60, size: 8, dx: -74, dy: 24, rot: -76, delay: 0.055, duration: 1.13, isSpark: false),
        ShardSpec(xFrac: 0.32, yFrac: 0.58, size: 6, dx: -36, dy: 22, rot: -42, delay: 0.175, duration: 1.23, isSpark: true),
        ShardSpec(xFrac: 0.54, yFrac: 0.61, size: 9, dx: 8, dy: 32, rot: 28, delay: 0.100, duration: 1.17, isSpark: false),
        ShardSpec(xFrac: 0.77, yFrac: 0.63, size: 7, dx: 56, dy: 26, rot: 72, delay: 0.030, duration: 1.09, isSpark: false),
        ShardSpec(xFrac: 0.22, yFrac: 0.71, size: 5, dx: -62, dy: 44, rot: -84, delay: 0.155, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.44, yFrac: 0.72, size: 8, dx: -18, dy: 52, rot: -38, delay: 0.075, duration: 1.14, isSpark: false),
        ShardSpec(xFrac: 0.68, yFrac: 0.74, size: 6, dx: 36, dy: 48, rot: 49, delay: 0.205, duration: 1.25, isSpark: true),
        ShardSpec(xFrac: 0.88, yFrac: 0.76, size: 7, dx: 68, dy: 42, rot: 88, delay: 0.095, duration: 1.16, isSpark: false),
        ShardSpec(xFrac: 0.14, yFrac: 0.84, size: 6, dx: -54, dy: 60, rot: -60, delay: 0.140, duration: 1.19, isSpark: false),
        ShardSpec(xFrac: 0.36, yFrac: 0.86, size: 5, dx: -26, dy: 66, rot: -32, delay: 0.225, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.58, yFrac: 0.85, size: 7, dx: 20, dy: 64, rot: 40, delay: 0.115, duration: 1.17, isSpark: false),
        ShardSpec(xFrac: 0.80, yFrac: 0.88, size: 5, dx: 54, dy: 58, rot: 65, delay: 0.185, duration: 1.22, isSpark: true),
        ShardSpec(xFrac: 0.49, yFrac: 0.18, size: 4, dx: 10, dy: -82, rot: 22, delay: 0.210, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.24, yFrac: 0.42, size: 4, dx: -52, dy: -36, rot: -52, delay: 0.240, duration: 1.25, isSpark: true),
        ShardSpec(xFrac: 0.72, yFrac: 0.44, size: 4, dx: 54, dy: -30, rot: 52, delay: 0.220, duration: 1.23, isSpark: true),
        ShardSpec(xFrac: 0.46, yFrac: 0.54, size: 5, dx: -6, dy: -26, rot: 18, delay: 0.255, duration: 1.26, isSpark: true),
        ShardSpec(xFrac: 0.30, yFrac: 0.78, size: 4, dx: -46, dy: 34, rot: -44, delay: 0.200, duration: 1.21, isSpark: true),
        ShardSpec(xFrac: 0.66, yFrac: 0.81, size: 4, dx: 46, dy: 38, rot: 44, delay: 0.235, duration: 1.24, isSpark: true),
        ShardSpec(xFrac: 0.19, yFrac: 0.92, size: 5, dx: -40, dy: 72, rot: -58, delay: 0.160, duration: 1.18, isSpark: false),
        ShardSpec(xFrac: 0.75, yFrac: 0.93, size: 5, dx: 44, dy: 70, rot: 62, delay: 0.170, duration: 1.19, isSpark: false)
    ]

    var body: some View {
        let isUltra = (hiddenServerId == "ultra")
        let accent = isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let core = isUltra ? Color(red: 0.85, green: 1.0, blue: 0.74) : Color(red: 1.0, green: 0.94, blue: 0.76)

        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { ctx, size in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                let maxLife = isGather ? 0.92 : 0.98
                guard elapsed >= 0, elapsed <= maxLife else { return }

                let cardW: Double = 256
                let cardTop: Double = 16
                let cardH: Double = max(120, Double(size.height) - 30)
                let cardLeft: Double = isUltra ? (Double(size.width) - 22 - cardW) : 22

                // Soft energy flash over card bounds (dissolve outline fades quickly right with the exiting card)
                let flashDur = isGather ? 0.54 : 0.34
                if elapsed < flashDur {
                    let fp = elapsed / flashDur
                    let peak = isGather ? 0.44 : 0.24
                    let maxA = isGather ? 0.34 : 0.32
                    let flashAlpha = fp < peak ? (fp / peak) * maxA : (1.0 - (fp - peak) / (1.0 - peak)) * maxA
                    let scale = isGather ? (0.94 + 0.06 * fp) : (1.0 - 0.045 * fp)
                    let scaledW = cardW * scale
                    let scaledH = cardH * scale
                    let rect = CGRect(
                        x: cardLeft + (cardW - scaledW) * 0.5,
                        y: cardTop + (cardH - scaledH) * 0.5,
                        width: scaledW,
                        height: scaledH
                    )
                    let path = Path(roundedRect: rect, cornerRadius: 10)
                    ctx.opacity = max(0, flashAlpha)
                    ctx.fill(path, with: .color(accent.opacity(0.28)))
                    ctx.stroke(path, with: .color(accent.opacity(0.90)), lineWidth: 1.5)
                }

                for s in Self.shards {
                    let delay = s.delay * 0.55
                    let dur = isGather ? (s.duration * 0.62) : (s.duration * 0.64)
                    let localT = elapsed - delay
                    guard localT > 0, localT < dur else { continue }
                    let p = min(1.0, localT / dur)

                    let eased: Double
                    let alpha: Double
                    let scale: Double
                    let x: Double
                    let y: Double
                    let angle: Double

                    if isGather {
                        eased = 1.0 - pow(1.0 - p, 2.6)
                        let inv = 1.0 - eased
                        alpha = p < 0.26 ? (p / 0.26) * 0.95 : max(0.0, (1.0 - (p - 0.26) / 0.74) * 0.95)
                        scale = p < 0.26 ? (0.30 + (p / 0.26) * 0.75) : max(0.20, 1.05 - (p - 0.26) * 0.85)
                        x = cardLeft + s.xFrac * cardW + s.dx * 0.92 * inv
                        y = cardTop + s.yFrac * cardH + s.dy * 0.92 * inv
                        angle = s.rot * inv
                    } else {
                        eased = 1.0 - pow(1.0 - p, 3.0)
                        alpha = p < 0.14 ? (p / 0.14) : (p < 0.58 ? (1.0 - (p - 0.14) * 0.30) : max(0.0, 0.86 * (1.0 - (p - 0.58) / 0.42)))
                        scale = p < 0.14 ? (0.42 + (p / 0.14) * 0.74) : max(0.16, 1.16 - (p - 0.14) * 1.06)
                        x = cardLeft + s.xFrac * cardW + s.dx * 1.18 * eased
                        y = cardTop + s.yFrac * cardH + (s.dy * 1.18 - 10.0) * eased
                        angle = s.rot * 1.12 * eased
                    }

                    let w = (s.isSpark ? s.size * 0.85 : s.size) * scale
                    let h = (s.isSpark ? s.size * 0.85 : s.size * 1.15) * scale

                    var shardCtx = ctx
                    shardCtx.opacity = alpha
                    shardCtx.translateBy(x: x, y: y)
                    shardCtx.rotate(by: .degrees(angle))

                    let glowRect = CGRect(x: -w * 1.25, y: -h * 1.25, width: w * 2.5, height: h * 2.5)
                    shardCtx.fill(Path(ellipseIn: glowRect), with: .color(accent.opacity(0.38)))

                    let bodyRect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                    let shape = s.isSpark ? Path(ellipseIn: bodyRect) : Path(roundedRect: bodyRect, cornerRadius: 1.8)
                    shardCtx.fill(shape, with: .color(s.isSpark ? core : accent))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SingleServerTelemetryDockView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var statusInfo: (text: String, color: Color) {
        if state.isChecking { return ("Sprawdzanie...", Color.cyan) }
        if let err = state.errorText { return (err, .red) }
        if !state.hasClientFiles { return ("Do pobrania", Color.orange) }
        if state.needsUpdate { return ("Aktualizacja", Color.yellow) }
        if running.total > 0 {
            let cleanOnly = (running.clean > 0 && running.modded == 0)
            return ("W grze (\(running.total) MC)", cleanOnly ? .white : accentColor)
        }
        return ("Aktualny", Color(red: 0.35, green: 0.90, blue: 0.42))
    }

    private var clientSizeText: String {
        if let mb = state.remoteConfig?.sizeMb {
            return "~\(mb) MB"
        }
        return "—"
    }

    private var showPatchDelta: Bool {
        state.deltaFilesCount > 0 && state.hasClientFiles
    }

    private func syncPulse() {
        guard animOn else {
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            return
        }
        glowOn = false
        radarWave1 = false
        radarWave2 = false
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
            glowOn = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
            radarWave1 = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).delay(0.42).repeatForever(autoreverses: false)) {
            radarWave2 = true
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: 30)
    }

    var body: some View {
        let mcHelp: String = running.total > 0
            ? "Aktywne okna: \(formatWindowsCount(running.total)) (BarbelMods: \(running.modded), Czysty klient: \(running.clean))"
            : profile.appName

        HStack(spacing: 0) {
            // 1. Status
            VStack(spacing: 3) {
                Text("Status")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.54))
                HStack(spacing: 6) {
                    ZStack {
                        if animOn {
                            Circle()
                                .stroke(statusInfo.color, lineWidth: 1.35)
                                .frame(width: 6.5, height: 6.5)
                                .scaleEffect(radarWave1 ? 2.9 : 0.9)
                                .opacity(radarWave1 ? 0.0 : 0.92)
                            Circle()
                                .stroke(statusInfo.color.opacity(0.70), lineWidth: 1.0)
                                .blur(radius: 1.0)
                                .frame(width: 6.5, height: 6.5)
                                .scaleEffect(radarWave2 ? 2.4 : 0.9)
                                .opacity(radarWave2 ? 0.0 : 0.68)
                            Circle()
                                .fill(statusColorFill)
                                .frame(width: 11, height: 11)
                                .blur(radius: 2.2)
                        }
                        Circle()
                            .fill(statusInfo.color)
                            .frame(width: 6.2, height: 6.2)
                    }
                    .frame(width: 9, height: 9)

                    Text(statusInfo.text)
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(statusInfo.color)
                        .lineLimit(1)
                        .shadow(
                            color: animOn ? statusInfo.color.opacity(glowOn ? 0.72 : 0.18) : .clear,
                            radius: animOn ? (glowOn ? 6.5 : 1.8) : 0
                        )
                }
                .id(animOn)
                .onAppear { syncPulse() }
                .onChange(of: animOn) { _, _ in syncPulse() }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .help(mcHelp)

            divider

            // 2. Wersja
            VStack(spacing: 3) {
                Text("Wersja")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.54))
                Text(state.remoteConfig?.version ?? "—")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1)
            }
            .frame(width: 118)
            .padding(.horizontal, 6)

            divider

            // 3. Rozmiar klienta / Patch
            VStack(spacing: 2) {
                Text(showPatchDelta ? "Rozmiar / Patch" : "Rozmiar klienta")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.54))
                HStack(spacing: 5) {
                    Text(clientSizeText)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)
                    if showPatchDelta {
                        Text(formatBytes(state.deltaDownloadBytes))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.08))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.42), lineWidth: 0.8)
                            )
                            .cornerRadius(4)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)

            divider

            // 4. Ostatni update
            VStack(spacing: 3) {
                Text("Ostatni update")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.54))
                Text(state.lastUpdatedText)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
            }
            .frame(width: 158)
            .padding(.horizontal, 6)

            divider

            // 5. Klient (.app)
            VStack(spacing: 3) {
                Text("Klient")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.54))
                HStack(spacing: 5) {
                    Image(systemName: state.hasAppBundle ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 11))
                        .foregroundColor(state.hasAppBundle ? Color(red: 0.29, green: 0.87, blue: 0.50) : Color.orange)
                    Text(profile.appName)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.84))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(width: 214)
            .padding(.horizontal, 6)
            .help(mcHelp)
        }
        .frame(width: 832, height: 56)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.62))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accentColor.opacity(0.64), lineWidth: 1.2)
        )
        .shadow(color: accentColor.opacity(0.28), radius: 14)
    }

    private var statusColorFill: Color {
        statusInfo.color.opacity(glowOn ? 0.68 : 0.18)
    }
}

struct SingleSwitchParticlesView: View {
    let fromServerId: String
    let toServerId: String
    let startDate: Date

    private struct SwitchSpark {
        let xFrac: Double
        let yFrac: Double
        let size: Double
        let driftX: Double
        let driftY: Double
        let rot: Double
        let delay: Double
        let isSpark: Bool
    }

    private static let sparks: [SwitchSpark] = [
        SwitchSpark(xFrac: 0.42, yFrac: 0.14, size: 6, driftX: 84, driftY: -26, rot: 48, delay: 0.00, isSpark: true),
        SwitchSpark(xFrac: 0.56, yFrac: 0.16, size: 7, driftX: 98, driftY: -18, rot: -54, delay: 0.03, isSpark: false),
        SwitchSpark(xFrac: 0.48, yFrac: 0.22, size: 5, driftX: 76, driftY: -12, rot: 36, delay: 0.06, isSpark: true),
        SwitchSpark(xFrac: 0.36, yFrac: 0.28, size: 8, driftX: 112, driftY: -8, rot: -62, delay: 0.02, isSpark: false),
        SwitchSpark(xFrac: 0.62, yFrac: 0.30, size: 5, driftX: 92, driftY: 6, rot: 44, delay: 0.08, isSpark: true),
        SwitchSpark(xFrac: 0.45, yFrac: 0.38, size: 7, driftX: 108, driftY: 14, rot: 58, delay: 0.04, isSpark: false),
        SwitchSpark(xFrac: 0.54, yFrac: 0.42, size: 5, driftX: 88, driftY: -10, rot: -42, delay: 0.10, isSpark: true),
        SwitchSpark(xFrac: 0.38, yFrac: 0.48, size: 6, driftX: 118, driftY: 18, rot: 66, delay: 0.05, isSpark: false),
        SwitchSpark(xFrac: 0.60, yFrac: 0.52, size: 7, driftX: 102, driftY: -6, rot: -50, delay: 0.07, isSpark: false),
        SwitchSpark(xFrac: 0.49, yFrac: 0.56, size: 5, driftX: 82, driftY: 22, rot: 38, delay: 0.12, isSpark: true),
        SwitchSpark(xFrac: 0.34, yFrac: 0.62, size: 6, driftX: 106, driftY: 12, rot: -64, delay: 0.03, isSpark: true),
        SwitchSpark(xFrac: 0.65, yFrac: 0.64, size: 6, driftX: 96, driftY: 24, rot: 52, delay: 0.09, isSpark: false),
        SwitchSpark(xFrac: 0.44, yFrac: 0.70, size: 5, driftX: 86, driftY: 16, rot: -34, delay: 0.11, isSpark: true),
        SwitchSpark(xFrac: 0.56, yFrac: 0.74, size: 7, driftX: 100, driftY: -14, rot: 46, delay: 0.04, isSpark: false),
        SwitchSpark(xFrac: 0.30, yFrac: 0.84, size: 5, driftX: 124, driftY: 10, rot: -48, delay: 0.06, isSpark: true),
        SwitchSpark(xFrac: 0.50, yFrac: 0.86, size: 6, driftX: 94, driftY: 14, rot: 40, delay: 0.08, isSpark: false),
        SwitchSpark(xFrac: 0.70, yFrac: 0.85, size: 5, driftX: 118, driftY: 8, rot: 56, delay: 0.05, isSpark: true),
        SwitchSpark(xFrac: 0.51, yFrac: 0.25, size: 4, driftX: 74, driftY: -22, rot: 28, delay: 0.14, isSpark: true)
    ]

    var body: some View {
        let toUltra = (toServerId == "ultra")
        let dirSign: Double = toUltra ? -1.0 : 1.0
        let fromAccent = (fromServerId == "ultra") ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let toAccent = toUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let toCore = toUltra ? Color(red: 0.85, green: 1.0, blue: 0.74) : Color(red: 1.0, green: 0.94, blue: 0.76)

        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { ctx, size in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                guard elapsed >= 0, elapsed <= 0.92 else { return }

                // Soft central aura flash during swap midpoint
                if elapsed >= 0.14 && elapsed <= 0.62 {
                    let fp = (elapsed - 0.14) / 0.48
                    let peak = 0.42
                    let maxA = 0.26
                    let alpha = fp < peak ? (fp / peak) * maxA : (1.0 - (fp - peak) / (1.0 - peak)) * maxA
                    let cx = Double(size.width) * 0.5 + (-dirSign) * (1.0 - fp) * 28.0
                    let cy = Double(size.height) * 0.40
                    let r = 138.0 + fp * 44.0
                    let auraRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                    ctx.opacity = max(0, alpha)
                    ctx.fill(
                        Path(ellipseIn: auraRect),
                        with: .radialGradient(
                            Gradient(colors: [(fp < 0.36 ? fromAccent : toAccent).opacity(0.62), .clear]),
                            center: CGPoint(x: cx, y: cy),
                            startRadius: 6,
                            endRadius: r
                        )
                    )
                }

                // Directional sweeping embers (first half dissolves old server, second half ushers in new server)
                for sp in Self.sparks {
                    // Outgoing burst (0.00..0.42)
                    let tOut = elapsed - sp.delay * 0.5
                    if tOut > 0 && tOut < 0.38 {
                        let p = tOut / 0.38
                        let eased = 1.0 - pow(1.0 - p, 2.5)
                        let alpha = p < 0.22 ? (p / 0.22) * 0.88 : max(0.0, (1.0 - (p - 0.22) / 0.78) * 0.88)
                        let sc = 0.45 + 0.65 * (1.0 - p * 0.55)
                        let x = sp.xFrac * Double(size.width) + dirSign * sp.driftX * eased
                        let y = sp.yFrac * Double(size.height) + sp.driftY * eased
                        let w = sp.size * sc
                        var sCtx = ctx
                        sCtx.opacity = alpha
                        sCtx.translateBy(x: x, y: y)
                        sCtx.rotate(by: .degrees(sp.rot * eased))
                        let r = CGRect(x: -w * 0.5, y: -w * 0.5, width: w, height: w * (sp.isSpark ? 1.0 : 1.2))
                        sCtx.fill(sp.isSpark ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: 1.6), with: .color(fromAccent))
                    }

                    // Incoming sweep (0.28..0.88)
                    let tIn = elapsed - (0.28 + sp.delay * 0.65)
                    if tIn > 0 && tIn < 0.52 {
                        let p = tIn / 0.52
                        let eased = 1.0 - pow(1.0 - p, 2.8)
                        let inv = 1.0 - eased
                        let alpha = p < 0.24 ? (p / 0.24) * 0.92 : max(0.0, (1.0 - (p - 0.24) / 0.76) * 0.92)
                        let sc = p < 0.24 ? (0.35 + (p / 0.24) * 0.72) : max(0.2, 1.07 - (p - 0.24) * 0.85)
                        let x = sp.xFrac * Double(size.width) + (-dirSign) * sp.driftX * 0.95 * inv
                        let y = sp.yFrac * Double(size.height) + sp.driftY * 0.75 * inv
                        let w = sp.size * sc
                        var sCtx = ctx
                        sCtx.opacity = alpha
                        sCtx.translateBy(x: x, y: y)
                        sCtx.rotate(by: .degrees(sp.rot * inv))
                        let glow = CGRect(x: -w * 1.2, y: -w * 1.2, width: w * 2.4, height: w * 2.4)
                        sCtx.fill(Path(ellipseIn: glow), with: .color(toAccent.opacity(0.36)))
                        let body = CGRect(x: -w * 0.5, y: -w * 0.5, width: w, height: w * (sp.isSpark ? 1.0 : 1.2))
                        sCtx.fill(sp.isSpark ? Path(ellipseIn: body) : Path(roundedRect: body, cornerRadius: 1.6), with: .color(sp.isSpark ? toCore : toAccent))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SingleServerMainView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown
    let isBusy: Bool
    let isRecentlyCompleted: Bool
    let progressValue: Double
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedMBps: Double
    let statusText: String
    let isAnyBusy: Bool
    let isAnyChecking: Bool
    let isInstalled: Bool
    let canUninstall: Bool
    let transitionPhase: Int
    let transitionDirection: String?
    let enterReady: Bool
    let onTapMain: () -> Void
    let onRightTapMain: () -> Void
    let onCancelUpdate: () -> Void
    let onRefresh: () -> Void
    let onOpenFolder: () -> Void
    let onRequestUninstall: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var auraPulse = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var isSwitchDirection: Bool {
        transitionDirection == "switchToUltra" || transitionDirection == "switchToLong"
    }

    /// -1 when switching Long -> Ultra (exits left, enters from right), +1 when Ultra -> Long (exits right, enters from left)
    private var switchExitSign: CGFloat {
        transitionDirection == "switchToUltra" ? -1.0 : 1.0
    }

    private var exitingSingle: Bool {
        animOn && (transitionDirection == "toDual" || isSwitchDirection) && transitionPhase == 2
    }

    private var enteringSinglePre: Bool {
        animOn && (transitionDirection == "toSingle" || isSwitchDirection) && transitionPhase == 3 && !enterReady
    }

    private var singleAnimKey: Int {
        if exitingSingle { return 1 }
        if enteringSinglePre { return 2 }
        return 0
    }

    private func singleElementAnim(inDur: Double, inDelay: Double, outDur: Double) -> Animation? {
        guard animOn else { return nil }
        if enteringSinglePre { return nil }
        if exitingSingle {
            return .timingCurve(0.4, 0.0, 0.2, 1.0, duration: outDur)
        }
        return .timingCurve(0.16, 1.0, 0.30, 1.0, duration: inDur).delay(inDelay)
    }

    private func elemOffsetX(mag: CGFloat) -> CGFloat {
        guard isSwitchDirection else { return 0 }
        if exitingSingle { return switchExitSign * mag }
        if enteringSinglePre { return -switchExitSign * (mag + 6) }
        return 0
    }

    private func elemOffsetY(exitY: CGFloat, enterY: CGFloat) -> CGFloat {
        guard !isSwitchDirection else { return 0 }
        if exitingSingle { return exitY }
        if enteringSinglePre { return enterY }
        return 0
    }

    var body: some View {
        let isUltra = profile.isUltra
        let runCnt = running.total

        ZStack {
            RadialGradient(
                colors: [Color.black.opacity(0.32), Color.black.opacity(0.08), Color.black.opacity(0.26)],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 20,
                endRadius: 420
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // Top Centered Hero (slightly larger emblem for balanced upper presence)
                VStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [accentColor.opacity(0.36), accentColor.opacity(0.10), .clear],
                                    center: .center,
                                    startRadius: 4,
                                    endRadius: 62
                                )
                            )
                            .frame(width: 116, height: 116)
                            .blur(radius: 10)
                            .scaleEffect(animOn ? (auraPulse ? 1.07 : 0.94) : 1.0)
                            .opacity(animOn ? (auraPulse ? 0.92 : 0.56) : 0.72)

                        if let img = isUltra
                            ? (FastAssetCache.shared.image("icon_ultra.png", maxPixel: 480) ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 480))
                            : (FastAssetCache.shared.image("logo_long.png", maxPixel: 480) ?? FastAssetCache.shared.image("logo.png", maxPixel: 480)) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 106)
                                .scaleEffect(isUltra ? 1.14 : 1.03)
                                .shadow(color: .black.opacity(0.72), radius: 10, y: 4)
                                .shadow(color: accentColor.opacity(0.28), radius: 10)
                        }
                    }
                    .frame(width: 128, height: 106)
                    .allowsHitTesting(false)

                    Text(profile.title)
                        .font(.system(size: 21, weight: .heavy))
                        .tracking(0.4)
                        .foregroundColor(accentColor)
                        .shadow(color: .black.opacity(0.75), radius: 8, y: 2)
                        .shadow(color: accentColor.opacity(0.32), radius: 10)
                        .padding(.top, 1)

                    Text(profile.subtitleLine1)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.84))
                        .padding(.top, 1)

                    OnlinePlayersBadgeView(count: state.onlinePlayers, isCapsule: true)
                        .padding(.top, 5)
                }
                .scaleEffect(exitingSingle ? 0.92 : (enteringSinglePre ? 0.90 : 1.0))
                .offset(x: elemOffsetX(mag: 40), y: elemOffsetY(exitY: -14, enterY: -16))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.52, inDelay: 0.0, outDur: 0.30), value: singleAnimKey)
                .onAppear {
                    if animOn {
                        withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                            auraPulse = true
                        }
                    }
                }

                // Snug fixed gap between Online badge and MainActionButton (no empty void)
                MainActionButtonView(
                    profile: profile,
                    state: state,
                    isBusy: isBusy,
                    isRecentlyCompleted: isRecentlyCompleted,
                    progressValue: progressValue,
                    downloadedBytes: downloadedBytes,
                    totalBytes: totalBytes,
                    speedMBps: speedMBps,
                    statusText: statusText,
                    onCancel: onCancelUpdate,
                    runningCount: runCnt,
                    onTap: onTapMain,
                    onRightTap: onRightTapMain
                )
                .padding(.top, 12)
                .zIndex(2)
                .scaleEffect(exitingSingle ? 0.90 : (enteringSinglePre ? 0.88 : 1.0))
                .offset(x: elemOffsetX(mag: 32), y: elemOffsetY(exitY: 10, enterY: 14))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.52, inDelay: 0.045, outDur: 0.32), value: singleAnimKey)

                // Equal Spacers keep utility buttons dynamically dead-center between MainActionButton & Bottom Dock (even when drawer expands!)
                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    Button(action: onRefresh) {
                        HStack(spacing: 5) {
                            if isAnyChecking {
                                SpinningSymbolView(systemName: "arrow.clockwise", size: 11.5)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .bold))
                            }
                            Text("Odśwież")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isUltra ? .green : .orange)
                    .controlSize(.small)
                    .disabled(isAnyBusy || isAnyChecking)
                    .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange, enabled: !(isAnyBusy || isAnyChecking))

                    Button(action: onOpenFolder) {
                        Label("Folder", systemImage: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(minWidth: 76)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .launcherHover(.white)

                    if isInstalled {
                        Button(action: onRequestUninstall) {
                            Label("Odinstaluj", systemImage: "trash")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(canUninstall ? Color(red: 1.0, green: 0.48, blue: 0.48) : .secondary)
                                .frame(minWidth: 86)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!canUninstall)
                        .launcherHover(.red, enabled: canUninstall)
                        .help(
                            runCnt > 0
                                ? "Zamknij uruchomione okna \(profile.title), aby odinstalować klienta"
                                : "Odinstaluj \(profile.title) (usuwa pliki gry i \(profile.appName))"
                        )
                    }
                }
                .zIndex(1)
                .scaleEffect(exitingSingle ? 0.93 : (enteringSinglePre ? 0.92 : 1.0))
                .offset(x: elemOffsetX(mag: 24), y: elemOffsetY(exitY: 14, enterY: 18))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.48, inDelay: 0.09, outDur: 0.30), value: singleAnimKey)

                Spacer(minLength: 6)

                // Bottom Wide Glass Telemetry Dock
                SingleServerTelemetryDockView(
                    profile: profile,
                    state: state,
                    running: running
                )
                .scaleEffect(exitingSingle ? 0.94 : (enteringSinglePre ? 0.94 : 1.0))
                .offset(x: elemOffsetX(mag: 34), y: elemOffsetY(exitY: 18, enterY: 22))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.54, inDelay: 0.065, outDur: 0.32), value: singleAnimKey)
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }
}

struct ServerTileView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var statusInfo: (text: String, color: Color) {
        if state.isChecking { return ("Sprawdzanie...", Color.cyan) }
        if let err = state.errorText { return (err, .red) }
        if !state.hasClientFiles { return ("Do pobrania", Color.orange) }
        if state.needsUpdate {
            return ("Aktualizacja", Color.yellow)
        }
        return ("Aktualny", Color(red: 0.35, green: 0.90, blue: 0.42))
    }

    private var clientSizeText: String {
        if let mb = state.remoteConfig?.sizeMb {
            return "~\(mb) MB"
        }
        return "—"
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 10) {
                VStack(spacing: 6) {
                    if let img = profile.isUltra
                        ? (FastAssetCache.shared.image("icon_ultra.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 260))
                        : (FastAssetCache.shared.image("logo_long.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_tile.png", maxPixel: 260)) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 96)
                            .scaleEffect(profile.isUltra ? 1.16 : 1.0)
                            .shadow(color: .black.opacity(0.65), radius: 5, y: 3)
                    }

                    Text(profile.title)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(accentColor)

                    VStack(spacing: 2) {
                        Text(profile.subtitleLine1)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        OnlinePlayersBadgeView(count: state.onlinePlayers, isCapsule: false)
                    }
                }
                .padding(.top, 6)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1)
                    .padding(.vertical, 2)

                VStack(spacing: 8) {
                    TileInfoRow(
                        label: "Status",
                        value: statusInfo.text,
                        valueColor: statusInfo.color,
                        dotColor: statusInfo.color,
                        pulseGlow: true
                    )

                    TileInfoRow(
                        label: "Wersja",
                        value: state.remoteConfig?.version ?? "—"
                    )

                    TileInfoRow(
                        label: "Rozmiar klienta",
                        value: clientSizeText
                    )

                    if state.deltaFilesCount > 0 && state.hasClientFiles {
                        TileInfoRow(
                            label: "Do pobrania",
                            value: formatBytes(state.deltaDownloadBytes),
                            valueColor: .yellow
                        )
                    }

                    TileInfoRow(
                        label: "Ostatni update",
                        value: state.lastUpdatedText,
                        valueColor: .white.opacity(0.78)
                    )

                    if running.total > 0 {
                        let isCleanOnly = (running.modded == 0 && running.clean > 0)
                        let mcColor: Color = isCleanOnly ? .white : accentColor
                        VStack(spacing: 5) {
                            TileInfoRow(
                                label: "Otwarte MC",
                                value: formatWindowsCount(running.total),
                                valueColor: mcColor,
                                dotColor: mcColor,
                                pulseGlow: true
                            )

                            HStack(spacing: 6) {
                                if running.modded > 0 {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(accentColor)
                                            .frame(width: 5, height: 5)
                                        Text(running.clean > 0 ? "Mody:" : "BarbelMods:")
                                            .font(.system(size: 9.8, weight: .medium))
                                            .foregroundColor(.white.opacity(0.68))
                                            .lineLimit(1)
                                        Text("\(running.modded)")
                                            .font(.system(size: 10.2, weight: .bold, design: .monospaced))
                                            .foregroundColor(accentColor)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity)
                                    .background(accentColor.opacity(0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(accentColor.opacity(0.32), lineWidth: 0.8)
                                    )
                                    .cornerRadius(5)
                                }

                                if running.clean > 0 {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 5, height: 5)
                                        Text(running.modded > 0 ? "Czysty:" : "Czysty klient:")
                                            .font(.system(size: 9.8, weight: .medium))
                                            .foregroundColor(.white.opacity(0.74))
                                            .lineLimit(1)
                                        Text("\(running.clean)")
                                            .font(.system(size: 10.2, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.white.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                                    )
                                    .cornerRadius(5)
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 10))
                        .foregroundColor(state.hasAppBundle ? .green : .orange)
                    Text(profile.appName)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.38))
                .cornerRadius(6)
            }
            .padding(14)
            .frame(width: 256)
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(isSelected ? 0.72 : (isHovered ? 0.56 : 0.48)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        isSelected ? accentColor : (isHovered ? accentColor.opacity(0.42) : Color.white.opacity(0.18)),
                        lineWidth: isSelected ? 2.2 : 1
                    )
            )
            .shadow(color: isSelected ? accentColor.opacity(0.32) : .clear, radius: 12)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
        }
        .buttonStyle(ServerTileButtonStyle(isSelected: isSelected, isHovered: isHovered, animOn: animOn))
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

// MARK: - Czysto animowany glowny kafelek akcji (120Hz, zero nakladania tekstow i znikania ikon)

struct ExeProgressBarView: View {
    let progress: Double
    let totalBytes: Int64
    let speedMBps: Double
    let isUltra: Bool

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var sweepPhase: CGFloat = -0.45
    @State private var indeterminatePhase: CGFloat = -0.68

    private var accentBright: Color {
        isUltra
            ? Color(red: 0.72, green: 1.00, blue: 0.46)
            : Color(red: 0.965, green: 0.812, blue: 0.478)
    }

    private var accentMain: Color {
        isUltra
            ? Color(red: 0.545, green: 0.890, blue: 0.227)
            : Color(red: 0.867, green: 0.576, blue: 0.137)
    }

    private var accentDeep: Color {
        isUltra
            ? Color(red: 0.26, green: 0.48, blue: 0.12)
            : Color(red: 0.420, green: 0.278, blue: 0.067)
    }

    private var fillStops: [Gradient.Stop] {
        [
            .init(color: accentBright, location: 0.0),
            .init(color: accentMain, location: 0.42),
            .init(color: accentDeep, location: 0.88)
        ]
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let percent = Int((clamped * 100).rounded())
        let isDeterminate = totalBytes > 0

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.06, green: 0.063, blue: 0.068), Color(red: 0.11, green: 0.115, blue: 0.125)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Tryb pobierania (determinate)
                ZStack(alignment: .top) {
                    Rectangle()
                        .fill(LinearGradient(stops: fillStops, startPoint: .top, endPoint: .bottom))

                    Rectangle()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: (h - 2) * 0.42)

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(0.34), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 64)
                            .offset(x: sweepPhase * w)
                    }
                }
                .frame(width: max(0, (w - 2) * clamped), height: h - 2)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 1 : 0)
                .animation(animOn ? .easeOut(duration: 0.16) : nil, value: clamped)

                // Tryb szukania / weryfikacji (pelen pasek 100%)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [accentMain.opacity(0.14), accentMain.opacity(0.26), accentMain.opacity(0.14)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        accentMain.opacity(0.42),
                                        accentBright.opacity(0.92),
                                        accentMain.opacity(0.42),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: w * 0.64, height: h - 2)
                            .offset(x: indeterminatePhase * w)
                    }

                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: (h - 2) * 0.42)
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: w - 2, height: h - 2, alignment: .leading)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 0 : 1)

                // Napisy na pasku
                ZStack {
                    VStack(spacing: 1) {
                        Text("\(percent)%")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        if speedMBps > 0.05 {
                            Text(String(format: "%.1f MB/s", speedMBps))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color(white: 0.90))
                        }
                    }
                    .opacity(isDeterminate ? 1 : 0)

                    HStack(spacing: 6) {
                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 13)
                            .foregroundColor(accentBright)
                        Text(progress >= 0.9 ? "Weryfikacja..." : "Sprawdzanie...")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .opacity(isDeterminate ? 0 : 1)
                }
                .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animOn ? .easeOut(duration: 0.14) : nil, value: isDeterminate)
            }
        }
        .frame(width: 184, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isUltra ? accentMain.opacity(0.55) : Color(red: 0.251, green: 0.263, blue: 0.282), lineWidth: 1.2)
        )
        .id(animOn)
        .onAppear {
            guard animOn else { return }
            sweepPhase = -0.45
            indeterminatePhase = -0.68
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                sweepPhase = 1.45
            }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                indeterminatePhase = 1.06
            }
        }
    }
}

struct MainPlatePressModifier: ViewModifier {
    let isPressed: Bool
    let isHovered: Bool
    let isInteractive: Bool
    let bounceKick: Bool
    let animOn: Bool

    func body(content: Content) -> some View {
        let pressed = isPressed && isInteractive
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.925 }
            if bounceKick { return 1.075 }
            if isHovered && isInteractive { return 1.045 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 2.0 }
            if isHovered && isInteractive { return -1.5 }
            return 0
        }()

        content
            .brightness(pressed ? -0.05 : (isHovered && isInteractive ? 0.06 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : (bounceKick
                            ? .spring(response: 0.18, dampingFraction: 0.42)
                            : .spring(response: 0.28, dampingFraction: 0.56)))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.26, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
    }
}

struct MainActionButtonView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let isBusy: Bool
    let isRecentlyCompleted: Bool
    let progressValue: Double
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedMBps: Double
    let statusText: String
    let onCancel: () -> Void
    let runningCount: Int
    let onTap: () -> Void
    let onRightTap: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isRightPressed = false
    @State private var cleanBleachActive = false
    @State private var cleanWashOpacity: Double = 0.0
    @State private var cleanResetWorkItem: DispatchWorkItem? = nil
    @State private var isCancelHovered = false
    @State private var bounceKick = false
    @State private var hoverSweepX: CGFloat = -165
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0.0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0.0
    @State private var isCleanWave = false
    @State private var burstColor: Color = .yellow
    @State private var pulseGlow = false
    @State private var idleGlow = false
    @State private var shineOffset: CGFloat = -170
    private static let shineTimer = Timer.publish(every: 5.2, on: .main, in: .common).autoconnect()

    private enum Mode: Equatable {
        case checking, working, completed, download, update, play
    }

    private var mode: Mode {
        if isBusy { return .working }
        if isRecentlyCompleted { return .completed }
        if state.isChecking { return .checking }
        if !state.hasClientFiles { return .download }
        if state.needsUpdate {
            return .update
        }
        return .play
    }

    private var ultraGreen: Color { Color(red: 0.545, green: 0.890, blue: 0.227) }
    private var ultraGreenBright: Color { Color(red: 0.74, green: 1.00, blue: 0.46) }
    private var longAmber: Color { Color(red: 0.910, green: 0.690, blue: 0.290) }
    private var launcherThemeColor: Color {
        profile.isUltra ? ultraGreen : Color(red: 0.98, green: 0.62, blue: 0.16)
    }
    private var completedColor: Color {
        profile.isUltra ? ultraGreen : Color(red: 0.30, green: 0.95, blue: 0.45)
    }

    private var label: String {
        switch mode {
        case .checking: return "Sprawdzanie..."
        case .working:
            if totalBytes > 0 { return "Pobieranie plików..." }
            return statusText.isEmpty ? "Przygotowanie..." : statusText
        case .completed: return "Gotowe!"
        case .download: return "Pobierz grę"
        case .update: return "Aktualizuj grę"
        case .play: return runningCount > 0 ? "Graj (+ MC)" : "Graj"
        }
    }

    private var drawerBadgeText: String? {
        switch mode {
        case .update: return "WYKRYTO AKTUALIZACJĘ"
        case .completed: return "KLIENT GOTOWY DO GRY"
        default: return nil
        }
    }

    private var drawerSubText: String? {
        switch mode {
        case .update:
            return state.deltaDownloadBytes > 0
                ? "Do pobrania: \(formatBytes(state.deltaDownloadBytes))"
                : "Nowa wersja na serwerze"
        case .download:
            if state.deltaDownloadBytes > 0 {
                return "Do pobrania: \(formatBytes(state.deltaDownloadBytes))"
            } else if let mb = state.remoteConfig?.sizeMb {
                return "Do pobrania: ~\(mb) MB"
            }
            return nil
        default:
            return nil
        }
    }

    private var drawerTargetHeight: CGFloat {
        if mode == .working { return 66 }
        if drawerBadgeText != nil && drawerSubText != nil { return 58 }
        if drawerBadgeText != nil { return 38 }
        if drawerSubText != nil { return 32 }
        return 0
    }

    private var accentForMode: Color {
        switch mode {
        case .completed: return completedColor
        case .update: return profile.isUltra ? ultraGreen : .yellow
        case .download: return profile.isUltra ? ultraGreen : longAmber
        case .working: return profile.isUltra ? ultraGreen : Color(red: 0.867, green: 0.576, blue: 0.137)
        case .play: return launcherThemeColor
        default: return .white.opacity(0.18)
        }
    }

    private func triggerShine() {
        guard animOn, (mode == .play || mode == .download || mode == .update) else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineOffset = -170
        }
        withAnimation(.easeInOut(duration: 0.95)) {
            shineOffset = 235
        }
    }

    private func triggerHoverSweep() {
        guard animOn, (mode == .play || mode == .download || mode == .update) else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            hoverSweepX = -165
        }
        withAnimation(.easeOut(duration: 0.46)) {
            hoverSweepX = 220
        }
    }

    private func fireShockwave(color: Color, cleanStyle: Bool = false) {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            isCleanWave = cleanStyle
            burstColor = color
            wave1Expand = 0
            wave1Opacity = cleanStyle ? 1.0 : 0.92
            wave2Expand = 0
            wave2Opacity = 0.0
        }

        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: cleanStyle ? 0.96 : 0.88)) {
            wave1Expand = cleanStyle ? 30 : 24
            wave1Opacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + (cleanStyle ? 0.12 : 0.15)) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = cleanStyle ? 0.86 : 0.64
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: cleanStyle ? 0.90 : 0.82)) {
                wave2Expand = cleanStyle ? 22 : 16
                wave2Opacity = 0.0
            }
        }
    }

    private func triggerCleanBleachEffect() {
        cleanResetWorkItem?.cancel()
        if animOn {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                cleanBleachActive = true
                cleanWashOpacity = 0.68
            }
            withAnimation(.easeOut(duration: 0.72)) {
                cleanWashOpacity = 0.0
            }
        } else {
            cleanBleachActive = true
            cleanWashOpacity = 0.0
        }

        let work = DispatchWorkItem {
            withAnimation(animOn ? .easeInOut(duration: 0.38) : nil) {
                cleanBleachActive = false
            }
        }
        cleanResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.92, execute: work)
    }

    private func triggerBounceKick() {
        guard animOn else { return }
        bounceKick = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            bounceKick = false
        }
    }

    private func handlePrimaryTap() {
        cleanResetWorkItem?.cancel()
        cleanBleachActive = false
        cleanWashOpacity = 0.0
        if animOn {
            if mode == .download || mode == .update {
                fireShockwave(color: profile.isUltra ? ultraGreen : .yellow, cleanStyle: false)
            } else if mode == .play {
                fireShockwave(color: profile.isUltra ? ultraGreen : longAmber, cleanStyle: false)
            }
            triggerBounceKick()
        }
        onTap()
    }

    private func handleCleanTap() {
        guard mode == .play else { return }
        triggerCleanBleachEffect()
        if animOn {
            fireShockwave(color: .white, cleanStyle: true)
            triggerBounceKick()
        }
        onRightTap()
    }

    private func syncAmbientAnimations() {
        if animOn {
            pulseGlow = false
            idleGlow = false
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                idleGlow = true
            }
        } else {
            withAnimation(.linear(duration: 0.01)) {
                pulseGlow = false
                idleGlow = false
                wave1Opacity = 0
                wave2Opacity = 0
                shineOffset = -170
                hoverSweepX = -165
            }
        }
    }

    var body: some View {
        let isPlayPlate = (mode == .play || mode == .completed)
        let showLongPlay = !profile.isUltra && isPlayPlate
        let showLongUpd  = !profile.isUltra && !isPlayPlate
        let showUltraPlay = profile.isUltra && isPlayPlate
        let showUltraUpd  = profile.isUltra && !isPlayPlate
        let isActiveAccentMode = (mode == .update || mode == .completed || mode == .download || mode == .working)
        let isInteractive = (mode != .checking && mode != .working && mode != .completed)
        let isCleanVisual = (mode == .play) && (isRightPressed || cleanBleachActive)
        let effectiveAccent = isCleanVisual ? Color.white : accentForMode

        VStack(spacing: 0) {
            ZStack {
                ZStack {
                        if let img = FastAssetCache.shared.image(isHovered && showLongPlay ? "button_hover_play.png" : "button_play.png") {
                            Image(nsImage: img).resizable().opacity(showLongPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showLongUpd ? "button_hover_update.png" : "button_update.png") {
                            Image(nsImage: img).resizable().opacity(showLongUpd ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraPlay ? "button_hover_play_ultra.png" : "button_play_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraUpd ? "button_hover_update_ultra.png" : "button_update_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraUpd ? 1 : 0)
                        }

                        // Rzadki szeroki shine pod katem co ~5s
                        if animOn && (mode == .play || mode == .download || mode == .update) {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.05),
                                            Color.white.opacity(0.24),
                                            Color.white.opacity(0.05),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 64, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: shineOffset)
                                .allowsHitTesting(false)

                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.08),
                                            Color.white.opacity(0.32),
                                            Color.white.opacity(0.08),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 48, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: hoverSweepX)
                                .allowsHitTesting(false)
                        }

                        LinearGradient(
                            colors: [
                                completedColor.opacity(0.45),
                                completedColor.opacity(0.22)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(mode == .completed ? 1 : 0)

                        // Biały/srebrny wyplowiały nalot dla trybu czystego klienta (PPM)
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isRightPressed ? 0.34 : 0.22),
                                Color(white: 0.86).opacity(isRightPressed ? 0.24 : 0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(isCleanVisual ? 1 : 0)
                        .allowsHitTesting(false)

                        // Błysk czystej bieli w momencie kliknięcia PPM
                        Color.white
                            .opacity(cleanWashOpacity)
                            .allowsHitTesting(false)

                        ZStack {
                            if let icPlay = FastAssetCache.shared.image("icon_play.png") {
                                Image(nsImage: icPlay)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isCleanVisual
                                            ? Color.white.opacity(0.95)
                                            : (isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45)),
                                        radius: isCleanVisual ? 8 : (isHovered && isInteractive && animOn ? 6 : 2)
                                    )
                                    .opacity(mode == .play ? 1 : 0)
                                    .scaleEffect(mode == .play ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                Image(nsImage: icUpd)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45),
                                        radius: isHovered && isInteractive && animOn ? 6 : 2
                                    )
                                    .opacity((mode == .download || mode == .update) ? 1 : 0)
                                    .scaleEffect((mode == .download || mode == .update) ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if mode == .checking {
                                if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                    SpinningAssetView(image: icUpd, size: 28)
                                        .shadow(color: .black.opacity(0.45), radius: 2)
                                } else {
                                    SpinningSymbolView(systemName: "arrow.clockwise", size: 22)
                                        .foregroundColor(.white)
                                }
                            }

                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundColor(.white)
                                .shadow(color: completedColor, radius: 10)
                                .opacity(mode == .completed ? 1 : 0)
                                .scaleEffect(mode == .completed ? 1.0 : 0.45)
                                .animation(animOn ? .spring(response: 0.36, dampingFraction: 0.58) : nil, value: mode == .completed)
                        }
                    }
                    .frame(width: 184, height: 54)
                    .clipped()
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(
                                isCleanVisual
                                    ? Color.white.opacity(0.96)
                                    : effectiveAccent.opacity(isHovered && isInteractive ? (animOn ? 0.85 : 0.55) : 0),
                                lineWidth: isCleanVisual ? 2.0 : 1.5
                            )
                    )
                    .shadow(
                        color: isCleanVisual
                            ? Color.white.opacity(0.75)
                            : (isHovered && isInteractive && animOn ? accentForMode.opacity(0.55) : .clear),
                        radius: isCleanVisual ? 12 : (isHovered && isInteractive && animOn ? 10 : 0),
                        y: isHovered && isInteractive && animOn ? 2 : 0
                    )
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: showLongPlay)
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: showUltraUpd)
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: mode)
                    .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
                .modifier(
                    MainPlatePressModifier(
                        isPressed: isPressed,
                        isHovered: isHovered,
                        isInteractive: isInteractive,
                        bounceKick: bounceKick,
                        animOn: animOn
                    )
                )
                .opacity(mode == .working ? 0 : (mode == .checking ? 0.92 : 1.0))
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)

                if mode != .working {
                    NativeClickOverlay(
                        isEnabled: isInteractive,
                        onClick: {
                            handlePrimaryTap()
                        },
                        onRightClick: mode == .play ? {
                            handleCleanTap()
                        } : nil,
                        onHoverChange: { hovering in
                            isHovered = hovering
                            if hovering {
                                triggerHoverSweep()
                            }
                        },
                        onPressChange: { pressed in
                            isPressed = pressed
                        },
                        onRightPressChange: { rightPressed in
                            withAnimation(animOn ? .easeOut(duration: 0.14) : nil) {
                                isRightPressed = rightPressed
                            }
                        }
                    )
                }

                if mode == .working {
                    ExeProgressBarView(
                        progress: progressValue,
                        totalBytes: totalBytes,
                        speedMBps: speedMBps,
                        isUltra: profile.isUltra
                    )
                    .transition(.opacity)
                }
            }
            .frame(width: 184, height: 54)
            .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: mode == .working)

            // Podpis pod przyciskiem (z animowanymi kropkami dla "Pobieranie plików")
            Group {
                if mode == .working && totalBytes > 0 {
                    if animOn {
                        TimelineView(.periodic(from: .now, by: 0.36)) { ctx in
                            let step = (Int(floor(ctx.date.timeIntervalSinceReferenceDate / 0.36)) % 3) + 1
                            HStack(spacing: 0) {
                                Text("Pobieranie plików")
                                HStack(spacing: 0) {
                                    Text(".").opacity(step >= 1 ? 1 : 0)
                                    Text(".").opacity(step >= 2 ? 1 : 0)
                                    Text(".").opacity(step >= 3 ? 1 : 0)
                                }
                                .animation(.easeInOut(duration: 0.12), value: step)
                            }
                            .padding(.leading, 4)
                        }
                    } else {
                        Text("Pobieranie plików...")
                    }
                } else {
                    Text(isCleanVisual ? "Czysty klient" : label)
                }
            }
            .font(.system(size: (mode == .working && totalBytes == 0) ? 11.5 : 13.5, weight: .bold))
            .foregroundColor(
                isCleanVisual
                    ? .white
                    : (mode == .completed ? (profile.isUltra ? ultraGreenBright : Color(red: 0.45, green: 1.0, blue: 0.55)) : (mode == .working ? Color(white: 0.86) : .white))
            )
            .shadow(color: isCleanVisual ? Color.white.opacity(0.75) : .black, radius: isCleanVisual ? 6 : 3)
            .lineLimit(1)
            .minimumScaleFactor(0.76)
            .frame(width: 184, height: 20)
            .padding(.top, 8)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: label)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isCleanVisual)

            // Szufladka pod podpisem (poszerzony obszar klipowania 208pt -> zero ucinania hovera i badge)
            VStack(spacing: 6) {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, accentForMode.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 176, height: 1)
                    .padding(.top, 6)

                if mode == .working {
                    VStack(spacing: 7) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(accentForMode)
                                .frame(width: 6, height: 6)
                                .shadow(color: accentForMode, radius: 3.5)

                            if totalBytes > 0 {
                                HStack(spacing: 3) {
                                    Text(formatBytes(downloadedBytes))
                                        .foregroundColor(.white.opacity(0.98))
                                    Text("/")
                                        .foregroundColor(.white.opacity(0.45))
                                    Text(formatBytes(totalBytes))
                                        .foregroundColor(.white.opacity(0.76))
                                }
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            } else {
                                Text(progressValue >= 0.9 ? "Finalizacja..." : "Inicjalizacja...")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            }
                        }
                        .frame(maxWidth: 196)

                        Button(action: onCancel) {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .heavy))
                                Text("Anuluj")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(
                                        LinearGradient(
                                            colors: isCancelHovered
                                                ? [Color(red: 0.96, green: 0.24, blue: 0.24), Color(red: 0.76, green: 0.12, blue: 0.14)]
                                                : [Color(red: 0.82, green: 0.18, blue: 0.18), Color(red: 0.62, green: 0.10, blue: 0.12)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color(red: 1.0, green: 0.48, blue: 0.48).opacity(isCancelHovered ? 0.88 : 0.44), lineWidth: 0.9)
                            )
                            .scaleEffect(isCancelHovered && animOn ? 1.055 : 1.0)
                            .shadow(
                                color: Color.red.opacity(isCancelHovered ? (animOn ? 0.58 : 0.28) : 0.20),
                                radius: isCancelHovered ? 7 : 3
                            )
                            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: isCancelHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { isCancelHovered = $0 }
                    }
                    .frame(width: 196)
                } else {
                    if let badge = drawerBadgeText {
                        HStack(spacing: 4) {
                            Image(systemName: mode == .completed ? "checkmark.seal.fill" : "arrow.down.circle.fill")
                                .font(.system(size: 9.5))
                            Text(badge)
                                .font(.system(size: 9.2, weight: .heavy))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(mode == .completed ? completedColor : (profile.isUltra ? ultraGreen : Color.yellow))
                        .cornerRadius(4)
                    }

                    if let sub = drawerSubText {
                        Text(sub)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(mode == .update ? (profile.isUltra ? ultraGreen : .yellow) : accentForMode)
                            .shadow(color: .black, radius: 2)
                    }
                }
            }
            .frame(width: 208, height: drawerTargetHeight, alignment: .top)
            .opacity(drawerTargetHeight > 0 ? 1 : 0)
            .clipped()
            .padding(.horizontal, -12)
            .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background {
            tileBackgroundView(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                accentForMode: accentForMode,
                launcherThemeColor: launcherThemeColor,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow,
                animOn: animOn,
                isUltra: profile.isUltra,
                cleanWashOpacity: cleanWashOpacity
            )
        }
        .overlay {
            tileBorderOverlay(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                isThickMode: mode == .update || mode == .completed || mode == .working,
                accentForMode: accentForMode,
                launcherThemeColor: launcherThemeColor,
                animOn: animOn,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow
            )
        }
        .saturation(isCleanVisual ? 0.0 : 1.0)
        .brightness(isCleanVisual ? 0.07 : 0.0)
        .overlay {
            shockwaveOverlay(
                burstColor: burstColor,
                isCleanWave: isCleanWave,
                wave1Expand: wave1Expand,
                wave1Opacity: wave1Opacity,
                wave2Expand: wave2Expand,
                wave2Opacity: wave2Opacity
            )
        }
        .modifier(
            TileDualShadow(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                isCompletedMode: mode == .completed,
                accentForMode: accentForMode,
                launcherThemeColor: launcherThemeColor,
                animOn: animOn,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow
            )
        )
        .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        .animation(animOn ? .easeOut(duration: 0.20) : nil, value: isCleanVisual)
        .onChange(of: mode) { oldMode, newMode in
            if newMode == .working || newMode == .checking || newMode == .completed {
                isPressed = false
                isRightPressed = false
                isHovered = false
                cleanResetWorkItem?.cancel()
                cleanBleachActive = false
                cleanWashOpacity = 0.0
            }
            if newMode == .completed {
                fireShockwave(color: completedColor, cleanStyle: false)
            } else if oldMode == .completed && newMode == .play {
                fireShockwave(color: profile.isUltra ? ultraGreen : longAmber, cleanStyle: false)
            }
        }
        .onChange(of: animOn) { _, _ in
            syncAmbientAnimations()
        }
        .onReceive(Self.shineTimer) { _ in
            triggerShine()
        }
        .onAppear(perform: handleOnAppear)
    }

    private func handleOnAppear() {
        syncAmbientAnimations()
        _ = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { (_: Timer) in
            triggerShine()
        }
    }

    private func tileBackgroundView(
        isCleanVisual: Bool,
        isActiveAccentMode: Bool,
        isPlayMode: Bool,
        accentForMode: Color,
        launcherThemeColor: Color,
        pulseGlow: Bool,
        idleGlow: Bool,
        animOn: Bool,
        isUltra: Bool,
        cleanWashOpacity: Double
    ) -> some View {
        let glowColor: Color = isCleanVisual ? .white : (isActiveAccentMode ? accentForMode : launcherThemeColor)
        let glowWidth: CGFloat = isCleanVisual ? 3.8 : 3.0
        let glowBlur: CGFloat
        if isCleanVisual {
            glowBlur = 12
        } else if isActiveAccentMode {
            glowBlur = pulseGlow ? 10 : 4
        } else {
            glowBlur = idleGlow ? 11 : 4
        }
        let glowOpacity: Double
        if isCleanVisual {
            glowOpacity = 0.92
        } else if !animOn {
            glowOpacity = 0
        } else if isActiveAccentMode {
            glowOpacity = pulseGlow ? 0.72 : 0.24
        } else if isPlayMode {
            glowOpacity = idleGlow ? 0.68 : 0.18
        } else {
            glowOpacity = 0
        }
        let washGradient = LinearGradient(
            colors: [Color.white.opacity(0.24), Color(white: 0.75).opacity(0.16)],
            startPoint: .top,
            endPoint: .bottom
        )

        return ZStack {
            RoundedRectangle(cornerRadius: 8)
                .stroke(glowColor, lineWidth: glowWidth)
                .blur(radius: glowBlur)
                .opacity(glowOpacity)
                .allowsHitTesting(false)

            if let fLong = FastAssetCache.shared.image("bg_button_update.png") {
                Image(nsImage: fLong).resizable().opacity(isUltra ? 0 : 0.92).cornerRadius(8)
            }
            if let fUltra = FastAssetCache.shared.image("bg_button_update_ultra.png") {
                Image(nsImage: fUltra).resizable().opacity(isUltra ? 0.92 : 0).cornerRadius(8)
            }

            RoundedRectangle(cornerRadius: 8)
                .fill(washGradient)
                .opacity(isCleanVisual ? 1 : 0)
                .allowsHitTesting(false)

            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(cleanWashOpacity * 0.55))
                .allowsHitTesting(false)
        }
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isUltra)
    }

    private func tileBorderOverlay(
        isCleanVisual: Bool,
        isActiveAccentMode: Bool,
        isPlayMode: Bool,
        isThickMode: Bool,
        accentForMode: Color,
        launcherThemeColor: Color,
        animOn: Bool,
        pulseGlow: Bool,
        idleGlow: Bool
    ) -> some View {
        let strokeColor: Color
        if isCleanVisual {
            strokeColor = Color.white.opacity(0.95)
        } else if isActiveAccentMode {
            strokeColor = accentForMode.opacity(animOn ? (pulseGlow ? 0.90 : 0.40) : 0.60)
        } else if isPlayMode {
            strokeColor = launcherThemeColor.opacity(animOn ? (idleGlow ? 0.86 : 0.34) : 0.42)
        } else {
            strokeColor = Color.white.opacity(0.18)
        }

        let width: CGFloat
        if isCleanVisual {
            width = 2.0
        } else if isThickMode {
            width = 1.6
        } else if isPlayMode {
            width = 1.5
        } else {
            width = 1.0
        }

        return RoundedRectangle(cornerRadius: 8)
            .stroke(strokeColor, lineWidth: width)
    }

    private func shockwaveOverlay(
        burstColor: Color,
        isCleanWave: Bool,
        wave1Expand: CGFloat,
        wave1Opacity: Double,
        wave2Expand: CGFloat,
        wave2Opacity: Double
    ) -> some View {
        let r1: CGFloat = 8 + wave1Expand * 0.45
        let r2: CGFloat = 8 + wave2Expand * 0.45
        let w1Base: CGFloat = isCleanWave ? 4.2 : 2.6
        let w1Outer: CGFloat = max(0.8, w1Base - wave1Expand * 0.1)
        let w1InnerBase: CGFloat = isCleanWave ? 2.6 : 1.8
        let w1Inner: CGFloat = max(0.6, w1InnerBase - wave1Expand * 0.06)
        let w2Base: CGFloat = isCleanWave ? 2.0 : 1.4
        let w2Width: CGFloat = max(0.5, w2Base - wave2Expand * 0.06)
        let w1Blur: CGFloat = isCleanWave ? 7.0 : 4.5
        let w2Blur: CGFloat = isCleanWave ? 2.2 : 1.5
        let w1OuterOpacity: Double = wave1Opacity * (isCleanWave ? 0.95 : 0.85)
        let w1InnerColor: Color = burstColor.opacity(isCleanWave ? 1.0 : 0.95)
        let w2Color: Color = isCleanWave ? Color(white: 0.90).opacity(0.92) : burstColor.opacity(0.75)

        return ZStack {
            RoundedRectangle(cornerRadius: r1)
                .stroke(burstColor, lineWidth: w1Outer)
                .blur(radius: w1Blur)
                .padding(-wave1Expand)
                .opacity(w1OuterOpacity)

            RoundedRectangle(cornerRadius: r1)
                .stroke(w1InnerColor, lineWidth: w1Inner)
                .padding(-wave1Expand)
                .opacity(wave1Opacity)

            RoundedRectangle(cornerRadius: r2)
                .stroke(w2Color, lineWidth: w2Width)
                .blur(radius: w2Blur)
                .padding(-wave2Expand)
                .opacity(wave2Opacity)
        }
        .allowsHitTesting(false)
    }

    private struct TileDualShadow: ViewModifier {
        let isCleanVisual: Bool
        let isActiveAccentMode: Bool
        let isPlayMode: Bool
        let isCompletedMode: Bool
        let accentForMode: Color
        let launcherThemeColor: Color
        let animOn: Bool
        let pulseGlow: Bool
        let idleGlow: Bool

        func body(content: Content) -> some View {
            let c1: Color
            let c2: Color
            if isCleanVisual {
                c1 = Color.white.opacity(0.62)
                c2 = Color.white.opacity(0.36)
            } else if isActiveAccentMode {
                c1 = accentForMode.opacity(animOn ? (pulseGlow ? 0.50 : 0.18) : 0.22)
                c2 = accentForMode.opacity(animOn ? (pulseGlow ? 0.30 : 0.08) : 0)
            } else if isPlayMode && animOn {
                c1 = launcherThemeColor.opacity(idleGlow ? 0.52 : 0.15)
                c2 = launcherThemeColor.opacity(idleGlow ? 0.36 : 0.07)
            } else {
                c1 = .clear
                c2 = .clear
            }

            let r1: CGFloat
            let r2: CGFloat
            if isCleanVisual {
                r1 = 18
                r2 = 32
            } else if isCompletedMode {
                r1 = 16
                r2 = 28
            } else if isPlayMode {
                r1 = idleGlow ? 14 : 5
                r2 = idleGlow ? 28 : 10
            } else {
                r1 = 12
                r2 = 22
            }

            return content
                .shadow(color: c1, radius: r1)
                .shadow(color: c2, radius: r2)
        }
    }
}

struct LauncherToggleStyle: ToggleStyle {
    let accentColor: Color
    let animOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button {
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    configuration.isOn.toggle()
                }
            } else {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? accentColor.opacity(0.92) : Color.white.opacity(0.14))
                    .overlay(
                        Capsule()
                            .stroke(on ? accentColor.opacity(0.95) : Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .shadow(color: on && isEnabled ? accentColor.opacity(0.45) : .clear, radius: 5)

                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                    .padding(2)
            }
            .frame(width: 34, height: 19)
            .opacity(isEnabled ? 1.0 : 0.42)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

struct SettingsOptionRow<ExtraContent: View>: View {
    @Binding var isOn: Bool
    let title: String
    let subtitle: String
    let accentColor: Color
    let animOn: Bool
    var disabled: Bool = false
    var isSubOption: Bool = false
    @ViewBuilder let extra: () -> ExtraContent

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(LauncherToggleStyle(accentColor: accentColor, animOn: animOn))
                .disabled(disabled)
                .padding(.top, 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: isSubOption ? 11.0 : 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(disabled ? 0.44 : (isSubOption ? 0.88 : 0.94)))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 9.8))
                    .foregroundColor(.white.opacity(disabled ? 0.32 : 0.56))
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !disabled else { return }
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    isOn.toggle()
                }
            } else {
                isOn.toggle()
            }
        }
    }
}

struct PulsingUnsavedBadgeView: View {
    let color: Color
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                if animOn {
                    Circle()
                        .stroke(color, lineWidth: 1.5)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave1 ? 3.1 : 0.9)
                        .opacity(radarWave1 ? 0.0 : 0.95)

                    Circle()
                        .stroke(color.opacity(0.75), lineWidth: 1.2)
                        .blur(radius: 1.2)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave2 ? 2.6 : 0.9)
                        .opacity(radarWave2 ? 0.0 : 0.72)

                    Circle()
                        .fill(color.opacity(glowOn ? 0.74 : 0.18))
                        .frame(width: 12, height: 12)
                        .blur(radius: 2.6)
                }
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(
                        color: animOn ? color.opacity(glowOn ? 0.95 : 0.35) : .clear,
                        radius: animOn ? (glowOn ? 5.5 : 2.0) : 0
                    )
            }
            .frame(width: 12, height: 12)

            Text("Niezapisane zmiany")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(color)
                .shadow(
                    color: animOn ? color.opacity(glowOn ? 0.80 : 0.18) : .clear,
                    radius: animOn ? (glowOn ? 7.5 : 2.0) : 0
                )
        }
        .id(animOn)
        .onAppear {
            guard animOn else {
                glowOn = false
                radarWave1 = false
                radarWave2 = false
                return
            }
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                glowOn = true
            }
            withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                radarWave1 = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                guard animOn else { return }
                withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                    radarWave2 = true
                }
            }
        }
    }
}

struct SaveHeroButtonStyle: ButtonStyle {
    let isHovered: Bool
    let bounceKick: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.94 }
            if bounceKick { return 1.06 }
            if isHovered { return 1.035 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 1.5 }
            if isHovered { return -1.0 }
            return 0
        }()

        configuration.label
            .brightness(pressed ? -0.04 : (isHovered ? 0.08 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : .spring(response: 0.24, dampingFraction: 0.56))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.24, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)
    }
}

struct SaveHeroButtonView: View {
    let isVisible: Bool
    let isSavedPhase: Bool
    let isUltraAccent: Bool
    let accentColor: Color
    let onTap: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var bounceKick = false
    @State private var pulseGlow = false
    @State private var savedFlashRing = false
    @State private var savedCheckPop = false
    @State private var shineX: CGFloat = -190

    private var plateColors: [Color] {
        if isSavedPhase {
            return [
                Color(red: 0.13, green: 0.77, blue: 0.37),
                Color(red: 0.08, green: 0.50, blue: 0.24)
            ]
        }
        if isUltraAccent {
            return [
                Color(red: 0.42, green: 0.78, blue: 0.16),
                Color(red: 0.24, green: 0.52, blue: 0.08)
            ]
        } else {
            return [
                Color(red: 0.94, green: 0.58, blue: 0.12),
                Color(red: 0.66, green: 0.32, blue: 0.05)
            ]
        }
    }

    private var activeBorderColor: Color {
        if isSavedPhase {
            return Color(red: 0.53, green: 0.94, blue: 0.67).opacity(0.96)
        }
        return accentColor.opacity(isHovered ? 0.98 : (animOn && pulseGlow ? 0.88 : 0.56))
    }

    private var activeShadowColor: Color {
        if isSavedPhase {
            return Color(red: 0.13, green: 0.77, blue: 0.37).opacity(savedFlashRing ? 0.78 : 0.44)
        }
        return accentColor.opacity(animOn ? (isHovered ? 0.65 : (pulseGlow ? 0.52 : 0.22)) : 0.26)
    }

    private func triggerShine() {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineX = -190
        }
        withAnimation(.easeOut(duration: 0.62)) {
            shineX = 240
        }
    }

    private func triggerSavedCelebration() {
        guard animOn else { return }
        savedFlashRing = true
        savedCheckPop = true
        bounceKick = true
        triggerShine()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            bounceKick = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                savedCheckPop = false
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            withAnimation(.easeOut(duration: 0.55)) {
                savedFlashRing = false
            }
        }
    }

    var body: some View {
        Button {
            guard isVisible && !isSavedPhase else { return }
            if animOn {
                bounceKick = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    bounceKick = false
                }
            }
            onTap()
        } label: {
            ZStack {
                LinearGradient(colors: plateColors, startPoint: .top, endPoint: .bottom)

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 16)
                    Spacer(minLength: 0)
                }

                if animOn {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.white.opacity(isSavedPhase ? 0.18 : 0.10),
                                    Color.white.opacity(isSavedPhase ? 0.58 : 0.36),
                                    Color.white.opacity(isSavedPhase ? 0.18 : 0.10),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: isSavedPhase ? 64 : 56, height: 100)
                        .rotationEffect(.degrees(24))
                        .offset(x: shineX)
                        .allowsHitTesting(false)
                }

                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .scaleEffect(savedCheckPop && animOn ? 1.28 : 1.0)
                        .rotationEffect(.degrees(savedCheckPop && animOn ? 10 : 0))
                    Text(isSavedPhase ? "Zapisano!" : "Zapisz ustawienia")
                        .font(.system(size: 12.5, weight: .heavy))
                }
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.68), radius: 2, y: 1)
            }
            .frame(width: 214, height: 36)
            .clipped()
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(activeBorderColor, lineWidth: 1.5)
            )
            .shadow(
                color: activeShadowColor,
                radius: isSavedPhase ? (savedFlashRing ? 18 : 10) : (isHovered ? 14 : (pulseGlow ? 11 : 5)),
                y: 1
            )
        }
        .buttonStyle(SaveHeroButtonStyle(isHovered: !isSavedPhase && isHovered, bounceKick: bounceKick, animOn: animOn))
        .focusEffectDisabled()
        .opacity(isVisible ? 1.0 : 0.0)
        .scaleEffect(isVisible ? 1.0 : (animOn ? 0.85 : 1.0))
        .offset(y: isVisible ? 0 : (animOn ? 10 : 0))
        .allowsHitTesting(isVisible && !isSavedPhase)
        .animation(
            animOn
                ? (isVisible ? .spring(response: 0.34, dampingFraction: 0.74) : .easeIn(duration: 0.20))
                : nil,
            value: isVisible
        )
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isSavedPhase)
        .onHover { hovering in
            if !isSavedPhase {
                isHovered = hovering
                if hovering && isVisible {
                    triggerShine()
                }
            } else {
                isHovered = false
            }
        }
        .onChange(of: isVisible) { _, nowVisible in
            if nowVisible && animOn {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    triggerShine()
                }
            } else if !nowVisible {
                isHovered = false
            }
        }
        .onChange(of: isSavedPhase) { _, nowSaved in
            if nowSaved {
                isHovered = false
                triggerSavedCelebration()
            } else {
                savedFlashRing = false
                savedCheckPop = false
            }
        }
        .onAppear {
            guard animOn else { return }
            pulseGlow = false
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
        }
    }
}

final class NonDraggableClickNSView: NSView {
    var isEnabled: Bool = true {
        didSet {
            if oldValue != isEnabled {
                if !isEnabled {
                    if isTrackingPress || isTrackingRightPress {
                        let wasRight = isTrackingRightPress
                        isTrackingPress = false
                        isTrackingRightPress = false
                        onPressChange?(false)
                        if wasRight {
                            onRightPressChange?(false)
                        }
                    }
                    onHoverChange?(false)
                }
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    var onPressChange: ((Bool) -> Void)?
    var onRightPressChange: ((Bool) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isTrackingPress = false
    private var isTrackingRightPress = false

    override var mouseDownCanMoveWindow: Bool { false }
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled else { return nil }
        return super.hitTest(point)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        return nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea {
            removeTrackingArea(ta)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, !isTrackingRightPress else { return }
        isTrackingPress = true
        onPressChange?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingPress else { return }
        let pt = convert(event.locationInWindow, from: nil)
        onPressChange?(bounds.contains(pt))
    }

    override func mouseUp(with event: NSEvent) {
        guard isTrackingPress else { return }
        isTrackingPress = false
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(false)
        if inside && isEnabled {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled, !isTrackingPress, onRightClick != nil else { return }
        isTrackingRightPress = true
        onPressChange?(true)
        onRightPressChange?(true)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard isTrackingRightPress else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(inside)
        onRightPressChange?(inside)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard isTrackingRightPress else { return }
        isTrackingRightPress = false
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(false)
        onRightPressChange?(false)
        if inside && isEnabled {
            onRightClick?()
        }
    }
}

struct NativeClickOverlay: NSViewRepresentable {
    var isEnabled: Bool = true
    let onClick: () -> Void
    var onRightClick: (() -> Void)? = nil
    var onHoverChange: ((Bool) -> Void)? = nil
    var onPressChange: ((Bool) -> Void)? = nil
    var onRightPressChange: ((Bool) -> Void)? = nil

    init(
        isEnabled: Bool = true,
        onClick: @escaping () -> Void,
        onHoverChange: ((Bool) -> Void)? = nil,
        onPressChange: ((Bool) -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.onClick = onClick
        self.onRightClick = nil
        self.onHoverChange = onHoverChange
        self.onPressChange = onPressChange
        self.onRightPressChange = nil
    }

    init(
        isEnabled: Bool = true,
        onClick: @escaping () -> Void,
        onRightClick: (() -> Void)?,
        onHoverChange: ((Bool) -> Void)? = nil,
        onPressChange: ((Bool) -> Void)? = nil,
        onRightPressChange: ((Bool) -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.onClick = onClick
        self.onRightClick = onRightClick
        self.onHoverChange = onHoverChange
        self.onPressChange = onPressChange
        self.onRightPressChange = onRightPressChange
    }

    func makeNSView(context: Context) -> NonDraggableClickNSView {
        let view = NonDraggableClickNSView()
        view.isEnabled = isEnabled
        view.onClick = onClick
        view.onRightClick = onRightClick
        view.onHoverChange = onHoverChange
        view.onPressChange = onPressChange
        view.onRightPressChange = onRightPressChange
        return view
    }

    func updateNSView(_ nsView: NonDraggableClickNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onClick = onClick
        nsView.onRightClick = onRightClick
        nsView.onHoverChange = onHoverChange
        nsView.onPressChange = onPressChange
        nsView.onRightPressChange = onRightPressChange
    }
}

struct SettingsTabButton: View {
    let icon: String
    let title: String
    let badgeCount: Int?
    let isActive: Bool
    let accentColor: Color
    let animOn: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(title)
                .font(.system(size: 11.5, weight: isActive ? .bold : .medium))
            if let count = badgeCount, count > 0 {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(isActive ? accentColor.opacity(0.28) : Color.white.opacity(0.12))
                    )
                    .foregroundColor(isActive ? accentColor : .white.opacity(0.78))
            }
        }
        .foregroundColor(
            isActive
                ? accentColor
                : (isHovered ? .white.opacity(0.92) : .white.opacity(0.66))
        )
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isActive
                        ? accentColor.opacity(isHovered ? 0.26 : 0.20)
                        : (isHovered ? Color.white.opacity(0.09) : Color.white.opacity(0.02))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isActive
                        ? accentColor.opacity(0.86)
                        : (isHovered ? Color.white.opacity(0.20) : Color.clear),
                    lineWidth: 1.15
                )
                .allowsHitTesting(false)
        )
        .shadow(color: isActive ? accentColor.opacity(0.26) : .clear, radius: 5)
        .scaleEffect(isPressed && animOn ? 0.97 : 1.0)
        .animation(animOn ? .easeOut(duration: 0.12) : nil, value: isHovered)
        .animation(animOn ? .easeOut(duration: 0.08) : nil, value: isPressed)
        .overlay(
            NativeClickOverlay(
                isEnabled: true,
                onClick: action,
                onHoverChange: { hovering in
                    isHovered = hovering
                },
                onPressChange: { pressed in
                    isPressed = pressed
                }
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct InlineOptionsView: View {
    @Binding var draft: AppPatchOptions
    let savedOptions: AppPatchOptions
    @Binding var protectionDraft: ProtectionRuleSet
    let savedProtection: ProtectionRuleSet
    let isUltraTheme: Bool
    let anyClientRunning: Bool
    let logs: [LogLine]
    let onClearLogs: () -> Void
    let onSelectServerTheme: (String) -> Void
    let onOpenProtectionFile: () -> Void
    let onBrowseProtectionPath: () -> String?
    let repairServerTitle: String
    let canRepairApp: Bool
    let repairHelpText: String
    let onRepairApp: () -> Void
    let onRequestFullUninstall: () -> Void
    let onSave: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var activeTab: Int = 0
    @State private var newRulePattern: String = ""
    @State private var newRuleMode: Int = 0
    @State private var showRestoreProtectionModal: Bool = false
    @State private var logCopiedFeedback: Bool = false
    /// 0 = idle, 1 = savedVisible ("Zapisano!"), 2 = savedHiding (fading out while staying green)
    @State private var savePhase: Int = 0
    @State private var savedDismissWorkItem: DispatchWorkItem? = nil
    @State private var savedResetWorkItem: DispatchWorkItem? = nil

    private func logLineColor(_ text: String) -> Color {
        if text.contains("BŁĄD") || text.contains("BLAD") {
            return Color(red: 1.0, green: 0.56, blue: 0.56)
        }
        if text.contains("OSTRZEŻENIE") {
            return Color(red: 1.0, green: 0.82, blue: 0.42)
        }
        if text.contains("SUKCES") || text.contains("OK:") {
            return Color(red: 0.50, green: 0.94, blue: 0.58)
        }
        if text.contains("clean / PPM") {
            return Color(red: 0.82, green: 0.95, blue: 1.0)
        }
        return .white.opacity(0.88)
    }

    private func copyAllLogs() {
        let joined = logs.map { $0.text }.joined(separator: "\n")
        guard !joined.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(joined, forType: .string)
        logCopiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            logCopiedFeedback = false
        }
    }

    private var accentColor: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var longColor: Color { Color(red: 0.94, green: 0.72, blue: 0.28) }
    private var ultraColor: Color { Color(red: 0.49, green: 0.94, blue: 0.25) }

    private var hasUnsavedChanges: Bool {
        draft != savedOptions || !protectionDraft.matchesSemantically(savedProtection)
    }

    private func cancelSavedTimers() {
        savedDismissWorkItem?.cancel()
        savedDismissWorkItem = nil
        savedResetWorkItem?.cancel()
        savedResetWorkItem = nil
    }

    private func triggerSaveInPlace() {
        cancelSavedTimers()
        onSave()
        if animOn {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.76)) {
                savePhase = 1
            }
        } else {
            savePhase = 1
        }
        let fadeWork = DispatchWorkItem {
            savedDismissWorkItem = nil
            // Keep green "Zapisano!" appearance throughout the entire fade-out
            if animOn {
                withAnimation(.easeIn(duration: 0.22)) {
                    savePhase = 2
                }
            } else {
                savePhase = 2
            }
            let resetWork = DispatchWorkItem {
                savedResetWorkItem = nil
                if savePhase == 2 {
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) {
                        savePhase = 0
                    }
                }
            }
            savedResetWorkItem = resetWork
            DispatchQueue.main.asyncAfter(deadline: .now() + (animOn ? 0.28 : 0.02), execute: resetWork)
        }
        savedDismissWorkItem = fadeWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: fadeWork)
    }

    private struct RuleEntryItem: Identifiable {
        let id: String
        let pattern: String
        let isDeleteRule: Bool
        let isDefault: Bool
        let clientBinaryBadge: String?
        let descriptionText: String
    }

    private var combinedUserRules: [RuleEntryItem] {
        var list: [RuleEntryItem] = []
        for pat in protectionDraft.doNotModify {
            let desc = ProtectionRuleSet.defaultDescription(for: pat)
                ?? "Własna reguła — plik/folder nie będzie nadpisywany ani usuwany podczas aktualizacji"
            list.append(RuleEntryItem(
                id: "mod:\(pat)",
                pattern: pat,
                isDeleteRule: false,
                isDefault: ProtectionRuleSet.isDefaultPattern(pat),
                clientBinaryBadge: ProtectionRuleSet.clientBinaryBadge(for: pat),
                descriptionText: desc
            ))
        }
        for pat in protectionDraft.doNotDelete {
            let desc = ProtectionRuleSet.defaultDescription(for: pat)
                ?? "Własna reguła — chroniony przed usunięciem (może otrzymać aktualizacje z serwera)"
            list.append(RuleEntryItem(
                id: "del:\(pat)",
                pattern: pat,
                isDeleteRule: true,
                isDefault: ProtectionRuleSet.isDefaultPattern(pat),
                clientBinaryBadge: ProtectionRuleSet.clientBinaryBadge(for: pat),
                descriptionText: desc
            ))
        }
        // Wyróżnij i przypnij reguły plików wykonywalnych klienta (.app / .exe) na górze listy
        let binaryRules = list.filter { $0.clientBinaryBadge != nil }
        let otherRules = list.filter { $0.clientBinaryBadge == nil }
        return binaryRules + otherRules
    }

    private func addProtectionRule() {
        let norm = normalizeProtectionPattern(newRulePattern)
        guard !norm.isEmpty else { return }
        let apply = {
            if newRuleMode == 0 {
                protectionDraft.doNotDelete.removeAll { $0.lowercased() == norm.lowercased() }
                if !protectionDraft.doNotModify.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotModify.append(norm)
                }
            } else {
                protectionDraft.doNotModify.removeAll { $0.lowercased() == norm.lowercased() }
                if !protectionDraft.doNotDelete.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotDelete.append(norm)
                }
            }
            newRulePattern = ""
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func toggleProtectionRuleMode(_ item: RuleEntryItem) {
        let apply = {
            if item.isDeleteRule {
                protectionDraft.doNotDelete.removeAll { $0 == item.pattern }
                if !protectionDraft.doNotModify.contains(where: { $0.lowercased() == item.pattern.lowercased() }) {
                    protectionDraft.doNotModify.append(item.pattern)
                }
            } else {
                protectionDraft.doNotModify.removeAll { $0 == item.pattern }
                if !protectionDraft.doNotDelete.contains(where: { $0.lowercased() == item.pattern.lowercased() }) {
                    protectionDraft.doNotDelete.append(item.pattern)
                }
            }
        }
        if animOn {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func removeProtectionRule(_ item: RuleEntryItem) {
        let apply = {
            if item.isDeleteRule {
                protectionDraft.doNotDelete.removeAll { $0 == item.pattern }
            } else {
                protectionDraft.doNotModify.removeAll { $0 == item.pattern }
            }
        }
        if animOn {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func restoreProtectionKeepCustom() {
        let apply = {
            protectionDraft = protectionDraft.mergingMissingDefaults()
            showRestoreProtectionModal = false
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func restoreProtectionClearCustom() {
        let apply = {
            protectionDraft = ProtectionRuleSet.builtInDefaults
            showRestoreProtectionModal = false
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func defaultServerPill(id: String, title: String, iconName: String, fallbackIcon: String, pillAccent: Color) -> some View {
        let selected = (draft.defaultServerId == id)
        return HStack(spacing: 5) {
            if let img = FastAssetCache.shared.image(iconName, maxPixel: 64)
                ?? FastAssetCache.shared.image(fallbackIcon, maxPixel: 64) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
            Text(title)
                .font(.system(size: 11, weight: selected ? .bold : .medium))
                .foregroundColor(selected ? pillAccent : .white.opacity(0.62))
        }
        .padding(.horizontal, 11)
        .frame(height: 27)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? pillAccent.opacity(0.22) : Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(selected ? pillAccent.opacity(0.92) : Color.white.opacity(0.10), lineWidth: selected ? 1.3 : 1)
                .allowsHitTesting(false)
        )
        .shadow(color: selected ? pillAccent.opacity(0.32) : .clear, radius: 6)
        .overlay(
            NativeClickOverlay(isEnabled: true) {
                if animOn {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                        draft.defaultServerId = id
                    }
                } else {
                    draft.defaultServerId = id
                }
                onSelectServerTheme(id)
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func tabButton(index: Int, icon: String, title: String, badgeCount: Int? = nil) -> some View {
        SettingsTabButton(
            icon: icon,
            title: title,
            badgeCount: badgeCount,
            isActive: activeTab == index,
            accentColor: accentColor,
            animOn: animOn
        ) {
            if animOn {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                    activeTab = index
                }
            } else {
                activeTab = index
            }
        }
    }

    private func sectionCard<Content: View>(
        icon: String,
        title: String,
        subtitlePill: String? = nil,
        badge: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.92))
                Text(title)
                    .font(.system(size: 10.3, weight: .heavy))
                    .tracking(0.55)
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
                if let subtitlePill = subtitlePill, !subtitlePill.isEmpty {
                    Text(subtitlePill)
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.78))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(accentColor.opacity(0.28), lineWidth: 0.8)
                        )
                        .cornerRadius(4)
                }
                Spacer(minLength: 4)
                if let badge = badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9.0, weight: .medium, design: .monospaced))
                        .foregroundColor(accentColor.opacity(0.78))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(accentColor.opacity(0.26), lineWidth: 0.8)
                        )
                        .cornerRadius(4)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7.5)
            .background(
                LinearGradient(
                    colors: [accentColor.opacity(0.08), Color.white.opacity(0.025)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )

            Rectangle()
                .fill(accentColor.opacity(0.20))
                .frame(height: 1)

            content()
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.64))
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accentColor.opacity(0.26), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    var body: some View {
        VStack(spacing: 8.5) {
            // Wyrozniony gorny naglowek Hero + wybor domyslnego serwera
            HStack(spacing: 12) {
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(
                            LinearGradient(
                                colors: [accentColor, accentColor.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 3.5, height: 30)
                        .shadow(color: accentColor.opacity(0.75), radius: 5)

                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(accentColor.opacity(0.22))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(accentColor.opacity(0.72), lineWidth: 1.2)
                            )
                            .frame(width: 32, height: 32)
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundColor(accentColor)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("USTAWIENIA KLIENTA .APP I LAUNCHERA")
                            .font(.system(size: 13, weight: .heavy))
                            .tracking(0.5)
                            .foregroundColor(.white)
                            .shadow(color: accentColor.opacity(0.32), radius: 6)
                        Text("Zapisuje mac_options.cfg, reguły ochrony plików i weryfikuje podpis .app")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundColor(.white.opacity(0.68))
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 7) {
                        Text("Domyślny serwer:")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.72))

                        HStack(spacing: 4) {
                            defaultServerPill(
                                id: "long",
                                title: "XXXOTS Long",
                                iconName: "logo_long.png",
                                fallbackIcon: "logo.png",
                                pillAccent: longColor
                            )
                            defaultServerPill(
                                id: "ultra",
                                title: "XXXOTS ULTRA",
                                iconName: "icon_ultra.png",
                                fallbackIcon: "logo_ultra.png",
                                pillAccent: ultraColor
                            )
                        }
                        .padding(2.5)
                        .background(Color.black.opacity(0.46))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(accentColor.opacity(0.28), lineWidth: 1)
                        )
                        .cornerRadius(8)
                    }

                    HStack(spacing: 7) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(draft.singleServerMode ? accentColor : .white.opacity(0.56))
                        Text("Ukryj drugi serwer")
                            .font(.system(size: 10.2, weight: .semibold))
                            .foregroundColor(draft.singleServerMode ? .white : .white.opacity(0.74))
                        Text("• tylko \(draft.defaultServerId == "ultra" ? "ULTRA" : "Long")")
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundColor(.white.opacity(0.46))

                        ZStack(alignment: draft.singleServerMode ? .trailing : .leading) {
                            Capsule()
                                .fill(draft.singleServerMode ? accentColor : Color.white.opacity(0.18))
                                .frame(width: 28, height: 15)
                                .shadow(color: draft.singleServerMode ? accentColor.opacity(0.45) : .clear, radius: 5)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 11, height: 11)
                                .padding(2)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(draft.singleServerMode ? accentColor.opacity(0.14) : Color.black.opacity(0.34))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(draft.singleServerMode ? accentColor.opacity(0.65) : Color.white.opacity(0.11), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        NativeClickOverlay(isEnabled: true) {
                            if animOn {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                                    draft.singleServerMode.toggle()
                                }
                            } else {
                                draft.singleServerMode.toggle()
                            }
                        }
                    )
                    .help(
                        draft.defaultServerId == "ultra"
                            ? "Ukrywa XXXOTS Long i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS ULTRA)"
                            : "Ukrywa XXXOTS ULTRA i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS Long)"
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6.5)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.black.opacity(0.78))
                    RoundedRectangle(cornerRadius: 11)
                        .fill(
                            LinearGradient(
                                colors: [
                                    accentColor.opacity(0.25),
                                    accentColor.opacity(0.08),
                                    accentColor.opacity(0.14)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(
                        LinearGradient(
                            colors: [accentColor.opacity(0.82), accentColor.opacity(0.30), accentColor.opacity(0.64)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.4
                    )
            )
            .shadow(color: accentColor.opacity(0.22), radius: 10, y: 2)
            .zIndex(15)

            // Zakladki: Ogolne | Zaawansowane | Log
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    tabButton(index: 0, icon: "slider.horizontal.3", title: "Ogólne")
                    tabButton(
                        index: 1,
                        icon: "shield.lefthalf.filled",
                        title: "Zaawansowane",
                        badgeCount: protectionDraft.totalCount
                    )
                    tabButton(
                        index: 2,
                        icon: "terminal",
                        title: "Log",
                        badgeCount: logs.count
                    )
                }
                .padding(3)
                .background(Color.black.opacity(0.56))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(accentColor.opacity(0.28), lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .cornerRadius(8)

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                        .foregroundColor(accentColor.opacity(0.72))
                    Text("ESC lub Wróć zamyka ustawienia")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.50))
                }
            }
            .zIndex(20)

            // Zawartosc aktywnej zakladki
            ZStack {
                if activeTab == 0 {
                    // Zakladka OGOLNE: 2 kolumny — Klient gry (.app) | Launcher i zachowanie
                    HStack(alignment: .top, spacing: 12) {
                        sectionCard(icon: "gamecontroller.fill", title: "KLIENT GRY (.app)", badge: "mac_options.cfg") {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 5.5) {
                                    SettingsOptionRow(
                                        isOn: $draft.fixMouseScaling,
                                        title: "Skalowanie myszki (Retina / HiDPI)",
                                        subtitle: "Dopasowuje precyzję kursora i rozdzielczość OpenGL na ekranach Retina.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.customMcForceExit,
                                        title: "Menu MC (⌃⇧N), X-Log (⌃⇧⌘Q) i blokada ⌘Q",
                                        subtitle: "Szybkie Multi-Client / Force Exit z paska oraz ochrona przed przypadkowym ⌘Q.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    VStack(alignment: .leading, spacing: 6.5) {
                                        SettingsOptionRow(
                                            isOn: $draft.swapCtrlCmd,
                                            title: "Zamiana Control ↔ Command w grze",
                                            subtitle: "Zamienia Control i Command miejscami (m.in. tibijskie Ctrl + PPM); wyłącz podopcje dla czystej zamiany 1:1.",
                                            accentColor: accentColor,
                                            animOn: animOn
                                        ) { EmptyView() }

                                        if draft.swapCtrlCmd {
                                            VStack(alignment: .leading, spacing: 6) {
                                                HStack(alignment: .top, spacing: 8) {
                                                    Image(systemName: "arrow.turn.down.right")
                                                        .font(.system(size: 10.5, weight: .bold))
                                                        .foregroundColor(accentColor.opacity(0.85))
                                                        .padding(.top, 3.5)

                                                    SettingsOptionRow(
                                                        isOn: $draft.rotateCtrlOnly,
                                                        title: "Obracanie postaci tylko pod Control",
                                                        subtitle: "Fizyczny Control + Strzałki/WASD obraca postać; blokuje przypadkowy obrót pod Command.",
                                                        accentColor: accentColor,
                                                        animOn: animOn,
                                                        isSubOption: true
                                                    ) { EmptyView() }
                                                }

                                                HStack(alignment: .top, spacing: 8) {
                                                    Image(systemName: "arrow.turn.down.right")
                                                        .font(.system(size: 10.5, weight: .bold))
                                                        .foregroundColor(accentColor.opacity(0.85))
                                                        .padding(.top, 3.5)

                                                    SettingsOptionRow(
                                                        isOn: $draft.separateHotkeyMods,
                                                        title: "Rozdziel Control i Command w hotkeyach",
                                                        subtitle: "Osobne bindy Control+klawisz i Command+klawisz (z zachowaniem Ctrl + PPM).",
                                                        accentColor: accentColor,
                                                        animOn: animOn,
                                                        isSubOption: true
                                                    ) { EmptyView() }
                                                }
                                            }
                                            .padding(.leading, 14)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                        }
                                    }
                                    .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.swapCtrlCmd)

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    VStack(alignment: .leading, spacing: 6.5) {
                                        SettingsOptionRow(
                                            isOn: $draft.keepCmdTextShortcuts,
                                            title: "Natywne skróty tekstowe (⌘ + A, C, V, X, Z)",
                                            subtitle: "Zaznaczanie, kopiowanie, wklejanie, wycinanie i cofanie w czacie oraz na ekranie logowania.",
                                            accentColor: accentColor,
                                            animOn: animOn
                                        ) { EmptyView() }

                                        if draft.keepCmdTextShortcuts {
                                            HStack(alignment: .top, spacing: 8) {
                                                Image(systemName: "arrow.turn.down.right")
                                                    .font(.system(size: 10.5, weight: .bold))
                                                    .foregroundColor(accentColor.opacity(0.85))
                                                    .padding(.top, 3.5)

                                                SettingsOptionRow(
                                                    isOn: $draft.allowCtrlTextShortcuts,
                                                    title: "Działaj też z Control (⌃ + A, C, V, X, Z)",
                                                    subtitle: "Pozwala używać również skrótów z Control; gdy OFF = 100% natywnie tylko Command.",
                                                    accentColor: accentColor,
                                                    animOn: animOn,
                                                    isSubOption: true
                                                ) { EmptyView() }
                                            }
                                            .padding(.leading, 14)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                        }
                                    }
                                    .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.keepCmdTextShortcuts)

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.blockCtrlArrows,
                                        title: "Blokada Control + Strzałki w grze (0 ms, MC-safe)",
                                        subtitle: "Wbudowany silnik blokuje przełączanie biurek macOS nawet po zamknięciu launchera.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) {
                                        HStack(spacing: 8) {
                                            HStack(spacing: 4) {
                                                Circle()
                                                    .fill(Color.green)
                                                    .frame(width: 5.5, height: 5.5)
                                                Text("SkyLight + opcj. PRO")
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .foregroundColor(Color(red: 0.45, green: 0.92, blue: 0.50))
                                            }
                                            Spacer(minLength: 4)
                                            Button("Dostępność (PRO)") {
                                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                                    NSWorkspace.shared.open(url)
                                                }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                            .launcherHover(.green)
                                        }
                                        .padding(.top, 2)
                                    }
                                }
                            }
                        }

                        sectionCard(icon: "macwindow", title: "LAUNCHER I ZACHOWANIE", badge: "macOS") {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 7.5) {
                                    SettingsOptionRow(
                                        isOn: $draft.enableAnimations,
                                        title: "Animacje i efekty wizualne launchera",
                                        subtitle: "Pulsujące poświaty, efekt shine na przycisku, płynne przejścia i animacje hover.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.autoCheckLauncherUpdates,
                                        title: "Automatyczne aktualizacje launchera",
                                        subtitle: "Sprawdza nowe wersje launchera przy uruchomieniu i po kliknięciu Odśwież.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.reactivateOnClientsClosed,
                                        title: "Aktywuj launcher po zamknięciu ostatniego klienta",
                                        subtitle: draft.autoCloseOnPlay
                                            ? "Działa, gdy launcher pozostaje otwarty w tle (wyłącz auto-zamykanie poniżej)."
                                            : "Gdy zamkniesz wszystkie okna gry, launcher wraca na wierzch i centruje się pod kursorem.",
                                        accentColor: accentColor,
                                        animOn: animOn,
                                        disabled: draft.autoCloseOnPlay
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    VStack(alignment: .leading, spacing: 7.5) {
                                        SettingsOptionRow(
                                            isOn: $draft.autoCloseOnPlay,
                                            title: "Zamykaj launcher automatycznie po kliknięciu Graj",
                                            subtitle: "Gra pilnuje opcji samodzielnie — zamyka launcher w tle (zostaw OFF pod szybkie MC).",
                                            accentColor: accentColor,
                                            animOn: animOn
                                        ) { EmptyView() }

                                        HStack(alignment: .top, spacing: 8) {
                                            Image(systemName: "arrow.turn.down.right")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(draft.autoCloseOnPlay ? accentColor.opacity(0.88) : .white.opacity(0.24))
                                                .padding(.top, 4)

                                            SettingsOptionRow(
                                                isOn: $draft.relaunchOnClientsClosed,
                                                title: "Uruchom launcher ponownie po zamknięciu ostatniego klienta",
                                                subtitle: "Lekki obserwator w tle automatycznie otworzy launcher na nowo po wyjściu ze wszystkich okien gry.",
                                                accentColor: accentColor,
                                                animOn: animOn,
                                                disabled: !draft.autoCloseOnPlay,
                                                isSubOption: true
                                            ) { EmptyView() }
                                        }
                                        .padding(.leading, 14)
                                        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.autoCloseOnPlay)
                                    }
                                }
                            }
                        }
                    }
                    .transition(animOn ? .opacity.combined(with: .offset(x: -10)) : .identity)
                } else if activeTab == 1 {
                    // Zakladka ZAAWANSOWANE: 2-kolumnowy układ (lewo: dodawanie i narzędzia | prawo: czysta lista wyjątków)
                    HStack(alignment: .top, spacing: 12) {
                        // Lewa kolumna: Dodawanie reguly + Przegladaj + narzedzia JSON
                        sectionCard(
                            icon: "shield.lefthalf.filled",
                            title: "DODAJ REGUŁĘ I NARZĘDZIA"
                        ) {
                            VStack(alignment: .leading, spacing: 7) {
                                Text("Wpisz ścieżkę lub wybierz z katalogu klienta. Wszystkie reguły zapisują się w protection_rules.local.json.")
                                    .font(.system(size: 9.4))
                                    .foregroundColor(.white.opacity(0.64))
                                    .fixedSize(horizontal: false, vertical: true)

                                VStack(spacing: 5) {
                                    TextField("np. mods/moj_mod/** lub data/custom.otml", text: $newRulePattern)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 10.6, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5.5)
                                        .background(Color.black.opacity(0.54))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(accentColor.opacity(0.36), lineWidth: 1)
                                        )
                                        .cornerRadius(6)
                                        .onSubmit { addProtectionRule() }

                                    HStack(spacing: 6) {
                                        Image(systemName: "folder.badge.plus")
                                            .font(.system(size: 11.2, weight: .semibold))
                                        Text("Przeglądaj plik / folder")
                                            .font(.system(size: 10.3, weight: .semibold))
                                    }
                                    .foregroundColor(.white.opacity(0.92))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 25)
                                    .background(Color.white.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.white.opacity(0.17), lineWidth: 1)
                                            .allowsHitTesting(false)
                                    )
                                    .cornerRadius(6)
                                    .overlay(
                                        NativeClickOverlay(isEnabled: true) {
                                            if let picked = onBrowseProtectionPath() {
                                                newRulePattern = picked
                                            }
                                        }
                                    )
                                    .help("Otwórz folder klienta i wskaż plik lub podfolder do ochrony")
                                }

                                VStack(alignment: .leading, spacing: 3.5) {
                                    HStack(spacing: 4) {
                                        Text("Nie zmieniaj")
                                            .font(.system(size: 10, weight: newRuleMode == 0 ? .bold : .medium))
                                            .foregroundColor(newRuleMode == 0 ? accentColor : .white.opacity(0.58))
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 22)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .fill(newRuleMode == 0 ? accentColor.opacity(0.24) : Color.white.opacity(0.02))
                                            )
                                            .overlay(
                                                NativeClickOverlay(isEnabled: true) {
                                                    newRuleMode = 0
                                                }
                                            )

                                        Text("Nie usuwaj")
                                            .font(.system(size: 10, weight: newRuleMode == 1 ? .bold : .medium))
                                            .foregroundColor(newRuleMode == 1 ? Color(red: 0.56, green: 0.84, blue: 1.0) : .white.opacity(0.58))
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 22)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .fill(newRuleMode == 1 ? Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.22) : Color.white.opacity(0.02))
                                            )
                                            .overlay(
                                                NativeClickOverlay(isEnabled: true) {
                                                    newRuleMode = 1
                                                }
                                            )
                                    }
                                    .padding(2)
                                    .background(Color.black.opacity(0.50))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                            .allowsHitTesting(false)
                                    )
                                    .cornerRadius(6)

                                    Text(
                                        newRuleMode == 0
                                            ? "Pełna ochrona — aktualizator nigdy nie nadpisze ani nie usunie."
                                            : "Chroni przed usunięciem, ale pozwala pobrać nowszą wersję z serwera."
                                    )
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.48))
                                    .fixedSize(horizontal: false, vertical: true)
                                }

                                let canAddRule = !normalizeProtectionPattern(newRulePattern).isEmpty
                                HStack(spacing: 5) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("Dodaj regułę")
                                        .font(.system(size: 10.6, weight: .bold))
                                }
                                .foregroundColor(accentColor)
                                .frame(maxWidth: .infinity)
                                .frame(height: 27)
                                .background(accentColor.opacity(0.20))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                        .allowsHitTesting(false)
                                )
                                .cornerRadius(6)
                                .opacity(canAddRule ? 1.0 : 0.42)
                                .overlay(
                                    NativeClickOverlay(isEnabled: canAddRule) {
                                        addProtectionRule()
                                    }
                                )

                                Spacer(minLength: 2)

                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "cursorarrow.click.2")
                                        .font(.system(size: 10.2, weight: .semibold))
                                        .foregroundColor(accentColor.opacity(0.86))
                                        .padding(.top, 1)
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text("Tryb uruchamiania (przycisk „Graj”)")
                                            .font(.system(size: 9.3, weight: .bold))
                                            .foregroundColor(.white.opacity(0.84))
                                        Text("LPM: standardowo z BarbelMods · PPM: czysty klient bez modów (można uruchamiać równolegle).")
                                            .font(.system(size: 8.9))
                                            .foregroundColor(.white.opacity(0.56))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.04))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.white.opacity(0.09), lineWidth: 1)
                                        .allowsHitTesting(false)
                                )
                                .cornerRadius(6)

                                VStack(alignment: .leading, spacing: 6) {
                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    HStack(spacing: 6) {
                                        VStack(spacing: 2) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "wrench.and.screwdriver")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundColor(.cyan)
                                                Text("Napraw .app")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(.white.opacity(0.92))
                                            }
                                            Text(repairServerTitle)
                                                .font(.system(size: 8.4, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.54))
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(Color.white.opacity(0.08))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                                                .allowsHitTesting(false)
                                        )
                                        .cornerRadius(6)
                                        .opacity(canRepairApp ? 1.0 : 0.42)
                                        .overlay(
                                            NativeClickOverlay(isEnabled: canRepairApp) {
                                                onRepairApp()
                                            }
                                        )
                                        .launcherHover(.cyan, enabled: canRepairApp)
                                        .help(repairHelpText)

                                        VStack(spacing: 2) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "doc.text")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundColor(accentColor)
                                                Text("Otwórz reguły")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(.white.opacity(0.90))
                                            }
                                            Text("protection_rules.json")
                                                .font(.system(size: 8.4, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.54))
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(Color.white.opacity(0.07))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                                                .allowsHitTesting(false)
                                        )
                                        .cornerRadius(6)
                                        .overlay(
                                            NativeClickOverlay(isEnabled: true) {
                                                onOpenProtectionFile()
                                            }
                                        )
                                        .launcherHover(accentColor)
                                        .help("Otwórz protection_rules.local.json")
                                    }
                                }
                            }
                        }
                        .frame(width: 318)

                        // Prawa kolumna: Czysta przewijana lista wyjatkow
                        sectionCard(
                            icon: "list.bullet.rectangle",
                            title: "LISTA OCHRONY",
                            subtitlePill: "\(combinedUserRules.count) reguł · \(protectionDraft.doNotModify.count) nie zmieniaj · \(protectionDraft.doNotDelete.count) nie usuwaj",
                            badge: "Kliknij tryb, aby zmienić"
                        ) {
                            Group {
                                if combinedUserRules.isEmpty {
                                    VStack(spacing: 5) {
                                        Image(systemName: "shield.slash")
                                            .font(.system(size: 18))
                                            .foregroundColor(accentColor.opacity(0.55))
                                        Text("Brak aktywnych reguł ochrony")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.74))
                                        Text("Aktualizator może nadpisywać wszystkie pliki. Użyj przycisku „Przywróć domyślne” na dolnym pasku, aby odtworzyć zalecaną listę launchera.")
                                            .font(.system(size: 9.6))
                                            .foregroundColor(.white.opacity(0.48))
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 18)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    ScrollView(.vertical, showsIndicators: true) {
                                        LazyVStack(spacing: 5) {
                                            ForEach(combinedUserRules) { item in
                                                let isClientBinary = item.clientBinaryBadge != nil
                                                HStack(alignment: .center, spacing: 8) {
                                                    Text(item.isDeleteRule ? "NIE USUWAJ" : "NIE ZMIENIAJ")
                                                        .font(.system(size: 8.7, weight: .heavy, design: .monospaced))
                                                        .foregroundColor(item.isDeleteRule ? Color(red: 0.56, green: 0.84, blue: 1.0) : (isClientBinary ? Color(red: 0.42, green: 0.94, blue: 0.62) : accentColor))
                                                        .frame(width: 78, height: 21)
                                                        .background(
                                                            RoundedRectangle(cornerRadius: 4)
                                                                .fill((item.isDeleteRule ? Color(red: 0.35, green: 0.72, blue: 1.0) : (isClientBinary ? Color(red: 0.20, green: 0.82, blue: 0.48) : accentColor)).opacity(0.16))
                                                        )
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 4)
                                                                .stroke((item.isDeleteRule ? Color(red: 0.35, green: 0.72, blue: 1.0) : (isClientBinary ? Color(red: 0.28, green: 0.88, blue: 0.54) : accentColor)).opacity(0.38), lineWidth: 0.8)
                                                                .allowsHitTesting(false)
                                                        )
                                                        .overlay(
                                                            NativeClickOverlay(isEnabled: true) {
                                                                toggleProtectionRuleMode(item)
                                                            }
                                                        )
                                                        .help("Kliknij, aby przełączyć między „Nie zmieniaj” a „Nie usuwaj”")

                                                    VStack(alignment: .leading, spacing: 1.5) {
                                                        HStack(spacing: 5) {
                                                            if isClientBinary {
                                                                Image(systemName: "checkmark.shield.fill")
                                                                    .font(.system(size: 10))
                                                                    .foregroundColor(Color(red: 0.42, green: 0.94, blue: 0.62))
                                                            }

                                                            Text(item.pattern)
                                                                .font(.system(size: 10.6, weight: .semibold, design: .monospaced))
                                                                .foregroundColor(isClientBinary ? Color(red: 0.86, green: 1.0, blue: 0.92) : .white.opacity(0.92))
                                                                .lineLimit(1)
                                                                .truncationMode(.middle)

                                                            if let binaryBadge = item.clientBinaryBadge {
                                                                Text("· \(binaryBadge)")
                                                                    .font(.system(size: 8.8, weight: .bold))
                                                                    .foregroundColor(Color(red: 0.42, green: 0.94, blue: 0.62))
                                                                    .lineLimit(1)
                                                                    .help("Chroniony plik uruchomieniowy klienta — aktualizacje nie nadpiszą tej paczki")
                                                            } else if item.isDefault {
                                                                Text("· Podstawowe")
                                                                    .font(.system(size: 8.8, weight: .semibold))
                                                                    .foregroundColor(Color(red: 0.98, green: 0.82, blue: 0.42).opacity(0.88))
                                                                    .lineLimit(1)
                                                                    .help("Reguła dostarczona z launcherem — ważna dla ustawień klienta, ale możesz ją zmienić lub usunąć")
                                                            }
                                                        }

                                                        Text(item.descriptionText)
                                                            .font(.system(size: 9.2))
                                                            .foregroundColor(.white.opacity(isClientBinary ? 0.64 : 0.54))
                                                            .lineLimit(1)
                                                            .truncationMode(.tail)
                                                    }

                                                    Spacer(minLength: 4)

                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundColor(.white.opacity(0.62))
                                                        .frame(width: 22, height: 22)
                                                        .background(Color.white.opacity(0.06))
                                                        .cornerRadius(4)
                                                        .overlay(
                                                            NativeClickOverlay(isEnabled: true) {
                                                                removeProtectionRule(item)
                                                            }
                                                        )
                                                        .help("Usuń regułę")
                                                }
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 5)
                                                .background(
                                                    isClientBinary
                                                        ? Color(red: 0.16, green: 0.72, blue: 0.42).opacity(0.09)
                                                        : Color.white.opacity(item.isDefault ? 0.036 : 0.052)
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 5)
                                                        .stroke(
                                                            isClientBinary
                                                                ? Color(red: 0.32, green: 0.88, blue: 0.56).opacity(0.32)
                                                                : Color.white.opacity(item.isDefault ? 0.08 : 0.12),
                                                            lineWidth: 1
                                                        )
                                                        .allowsHitTesting(false)
                                                )
                                                .cornerRadius(5)
                                            }
                                        }
                                        .padding(2)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .transition(animOn ? .opacity.combined(with: .offset(x: 10)) : .identity)
                } else {
                    // Zakladka LOG: Pelny widok logow launchera
                    sectionCard(
                        icon: "terminal",
                        title: "LOG LAUNCHERA",
                        badge: "\(logs.count) wpisów"
                    ) {
                        Group {
                            if logs.isEmpty {
                                VStack(spacing: 6) {
                                    Image(systemName: "terminal")
                                        .font(.system(size: 18))
                                        .foregroundColor(accentColor.opacity(0.55))
                                    Text("Brak wpisów w logu")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.74))
                                    Text("Tutaj pojawią się komunikaty z aktualizacji, uruchamiania klienta (LPM/PPM) i zmian ustawień.")
                                        .font(.system(size: 9.6))
                                        .foregroundColor(.white.opacity(0.48))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 24)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollViewReader { proxy in
                                    ScrollView(.vertical, showsIndicators: true) {
                                        LazyVStack(alignment: .leading, spacing: 2.5) {
                                            ForEach(logs) { line in
                                                Text(line.text)
                                                    .font(.system(size: 10.4, design: .monospaced))
                                                    .foregroundColor(logLineColor(line.text))
                                                    .textSelection(.enabled)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .id(line.id)
                                            }
                                        }
                                        .padding(.vertical, 3)
                                    }
                                    .onAppear {
                                        if let last = logs.last {
                                            proxy.scrollTo(last.id, anchor: .bottom)
                                        }
                                    }
                                    .onChange(of: logs.last?.id) { _, newId in
                                        if let lastId = newId {
                                            proxy.scrollTo(lastId, anchor: .bottom)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.opacity(0.36))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .cornerRadius(6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(animOn ? .opacity.combined(with: .offset(x: 10)) : .identity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .zIndex(1)
            .animation(animOn ? .spring(response: 0.28, dampingFraction: 0.80) : nil, value: activeTab)

            // Dolny pasek akcji: Kontekstowe Przywroc / Log + Pelne odinstalowanie (lewo) | Zapisz/Zapisano (srodek) | Status (prawo)
            ZStack {
                HStack(spacing: 6) {
                    if activeTab == 2 {
                        Button {
                            copyAllLogs()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: logCopiedFeedback ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(logCopiedFeedback ? "Skopiowano!" : "Kopiuj log")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(logCopiedFeedback ? Color(red: 0.45, green: 0.96, blue: 0.56) : .white.opacity(0.90))
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(logs.isEmpty)
                        .opacity(logs.isEmpty ? 0.42 : 1.0)
                        .launcherHover(accentColor, enabled: !logs.isEmpty)
                        .help("Kopiuje całą zawartość logu do schowka")

                        Button {
                            onClearLogs()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.bin")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Wyczyść")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.86))
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(logs.isEmpty)
                        .opacity(logs.isEmpty ? 0.42 : 1.0)
                        .launcherHover(.white, enabled: !logs.isEmpty)
                        .help("Czyści bieżącą listę wpisów w logu")
                    } else {
                        Button {
                            if activeTab == 0 {
                                if animOn {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                        draft = AppPatchOptions()
                                    }
                                } else {
                                    draft = AppPatchOptions()
                                }
                                onSelectServerTheme("long")
                            } else {
                                if animOn {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        showRestoreProtectionModal = true
                                    }
                                } else {
                                    showRestoreProtectionModal = true
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Przywróć domyślne")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.90))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .launcherHover(.white)
                        .help(
                            activeTab == 0
                                ? "Przywraca domyślne ustawienia ogólne klienta i launchera"
                                : "Przywraca domyślną listę wyjątków ochrony plików (z wyborem zachowania lub usunięcia własnych)"
                        )

                        Button {
                            onRequestFullUninstall()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Pełne odinstalowanie")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundColor(anyClientRunning ? .secondary : Color(red: 1.0, green: 0.56, blue: 0.56))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Color.red.opacity(anyClientRunning ? 0.08 : 0.16))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.red.opacity(anyClientRunning ? 0.18 : 0.42), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(anyClientRunning)
                        .opacity(anyClientRunning ? 0.45 : 1.0)
                        .launcherHover(.red, enabled: !anyClientRunning)
                        .help(
                            anyClientRunning
                                ? "Zamknij wszystkie uruchomione okna gry przed pełnym odinstalowaniem"
                                : "Usuwa launcher, pliki klientów i ustawienia"
                        )
                    }

                    Spacer()

                    ZStack(alignment: .trailing) {
                        PulsingUnsavedBadgeView(color: accentColor)
                            .opacity(hasUnsavedChanges ? 1.0 : 0.0)
                            .scaleEffect(hasUnsavedChanges ? 1.0 : (animOn ? 0.88 : 1.0))
                            .offset(x: hasUnsavedChanges ? 0 : (animOn ? 8 : 0))
                            .allowsHitTesting(false)

                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 11))
                            Text("Brak niezapisanych zmian")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.34))
                        .opacity(hasUnsavedChanges ? 0.0 : 1.0)
                        .allowsHitTesting(false)
                    }
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: hasUnsavedChanges)
                }

                SaveHeroButtonView(
                    isVisible: hasUnsavedChanges || savePhase == 1,
                    isSavedPhase: !hasUnsavedChanges && (savePhase == 1 || savePhase == 2),
                    isUltraAccent: isUltraTheme,
                    accentColor: accentColor,
                    onTap: triggerSaveInPlace
                )
            }
            .frame(height: 38)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isUltraTheme)
        }
        .padding(.horizontal, 22)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .overlay {
            if showRestoreProtectionModal {
                ZStack {
                    Color.black.opacity(0.68)
                        .ignoresSafeArea()
                        .onTapGesture {
                            showRestoreProtectionModal = false
                        }

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 11) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(accentColor.opacity(0.20))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                    )
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(accentColor)
                            }
                            .frame(width: 34, height: 34)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Przywrócić domyślne wyjątki ochrony?")
                                    .font(.system(size: 13.5, weight: .heavy))
                                    .foregroundColor(.white)
                                Text("Wybierz, czy chcesz zachować swoje własne dopisane ścieżki, czy wyczyścić całą listę i wstawić czyste reguły podstawowe launchera.")
                                    .font(.system(size: 10.8))
                                    .foregroundColor(.white.opacity(0.68))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 12)

                        Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

                        VStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Przywróć domyślne i zostaw własne")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Dopisze brakujące reguły podstawowe, zachowując Twoje własne wpisy.")
                                    .font(.system(size: 9.8))
                                    .foregroundColor(.white.opacity(0.62))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(accentColor.opacity(0.20))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(7)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    restoreProtectionKeepCustom()
                                }
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Przywróć domyślne i usuń własne")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.78))
                                Text("Wyczyści wszystkie własne reguły i przywróci fabryczną listę launchera.")
                                    .font(.system(size: 9.8))
                                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.78).opacity(0.72))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.red.opacity(0.16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Color.red.opacity(0.45), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(7)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    restoreProtectionClearCustom()
                                }
                            )

                            HStack {
                                Spacer()
                                Button("Anuluj") {
                                    showRestoreProtectionModal = false
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .keyboardShortcut(.cancelAction)
                            }
                            .padding(.top, 2)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .background(Color.black.opacity(0.28))
                    }
                    .frame(width: 440)
                    .background(Color(red: 0.08, green: 0.085, blue: 0.105))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.82), radius: 28, y: 12)
                }
                .transition(.opacity)
            }
        }
        .onChange(of: hasUnsavedChanges) { _, dirty in
            if dirty && savePhase != 0 {
                cancelSavedTimers()
                savePhase = 0
            }
        }
        .onDisappear {
            cancelSavedTimers()
            savePhase = 0
            showRestoreProtectionModal = false
        }
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isUltraTheme)
    }
}

// MARK: - Pelnoekranowy widok startowy i delta self-updater launchera

struct LauncherSelfUpdateOverlayView: View {
    let phase: LauncherStartupPhase
    let isUltraTheme: Bool
    let celebrationVersion: String
    let updateInfo: LauncherUpdateInfo?
    let canWriteBaseDir: Bool
    let progress: Double
    let bytesDone: Int64
    let bytesTotal: Int64
    let speedMBps: Double
    let statusText: String
    let errorMessage: String?
    let onRetryOnline: () -> Void
    let onStartUpdate: () -> Void
    let onCancelUpdate: () -> Void
    let onSkipUpdate: () -> Void
    let onOpenReleases: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isCancelHovered = false
    @State private var idleGlow = false
    @State private var checkPulse = false
    @State private var shineOffset: CGFloat = -170
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0
    @State private var celebScale: CGFloat = 0.84
    @State private var celebRingExpand: CGFloat = 0
    @State private var celebRingOpacity: Double = 0
    private static let shineTimer = Timer.publish(every: 4.8, on: .main, in: .common).autoconnect()

    private var accentColor: Color {
        isUltraTheme ? Color(red: 0.545, green: 0.890, blue: 0.227) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var accentWarmGlow: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.98, green: 0.62, blue: 0.16)
    }

    private var isRestartingStage: Bool {
        statusText.lowercased().contains("restart")
    }

    private func triggerShine() {
        guard animOn, phase == .updateAvailable else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shineOffset = -170 }
        withAnimation(.easeInOut(duration: 0.92)) { shineOffset = 235 }
    }

    private func fireShockwave() {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            wave1Expand = 0
            wave1Opacity = 0.90
            wave2Expand = 0
            wave2Opacity = 0.0
        }
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.82)) {
            wave1Expand = 26
            wave1Opacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = 0.62
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.76)) {
                wave2Expand = 18
                wave2Opacity = 0
            }
        }
    }

    private func syncPhaseAnimations() {
        if animOn {
            idleGlow = false
            checkPulse = false
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                idleGlow = true
            }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                checkPulse = true
            }
            if phase == .celebration {
                celebScale = 0.82
                celebRingExpand = 0
                celebRingOpacity = 0.95
                withAnimation(.spring(response: 0.52, dampingFraction: 0.64)) {
                    celebScale = 1.0
                }
                withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 1.05)) {
                    celebRingExpand = 64
                    celebRingOpacity = 0.0
                }
            }
        } else {
            idleGlow = false
            checkPulse = false
            celebScale = 1.0
            celebRingOpacity = 0.0
        }
    }

    private func launcherIconView(size: CGFloat, dimmed: Bool = false, glowing: Bool = true) -> some View {
        ZStack {
            if glowing {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                accentWarmGlow.opacity(animOn ? (idleGlow ? 0.34 : 0.18) : 0.24),
                                accentWarmGlow.opacity(0.0)
                            ],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.86
                        )
                    )
                    .frame(width: size * 1.65, height: size * 1.65)
            }

            if let icon = FastAssetCache.shared.image("icon_launcher.png", maxPixel: 512) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
                    .saturation(dimmed ? 0.25 : 1.0)
                    .opacity(dimmed ? 0.62 : 1.0)
                    .shadow(color: .black.opacity(0.68), radius: 14, y: 6)
            } else {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: size * 0.55, weight: .bold))
                    .foregroundColor(dimmed ? .gray : accentColor)
                    .frame(width: size, height: size)
            }
        }
    }

    var body: some View {
        ZStack {
            // Tlo domyslnego serwera + przyciemnienie / rozmycie
            if let bg = FastAssetCache.shared.image(isUltraTheme ? "background_ultra.jpg" : "background.jpg", maxPixel: 1760) {
                Image(nsImage: bg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 880, height: 520)
                    .clipped()
                    .blur(radius: animOn ? (phase == .checking || phase == .offline ? 7 : 3.5) : 0)
                    .scaleEffect(1.04)
            } else {
                Color.black
            }

            RadialGradient(
                colors: [
                    Color.black.opacity(phase == .offline ? 0.58 : 0.42),
                    Color.black.opacity(0.84)
                ],
                center: .center,
                startRadius: 80,
                endRadius: 520
            )

            // Tresc poszczegolnych faz
            Group {
                switch phase {
                case .celebration:
                    VStack(spacing: 14) {
                        ZStack {
                            if animOn && celebRingOpacity > 0.005 {
                                Circle()
                                    .stroke(accentWarmGlow.opacity(celebRingOpacity), lineWidth: 2.5)
                                    .frame(width: 112 + celebRingExpand * 2, height: 112 + celebRingExpand * 2)
                                    .blur(radius: 0.6)
                            }
                            launcherIconView(size: 112, dimmed: false, glowing: true)
                                .scaleEffect(celebScale)
                        }

                        Text("AKTUALIZACJA ZAKOŃCZONA")
                            .font(.system(size: 10.5, weight: .black))
                            .tracking(1.6)
                            .foregroundColor(accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(accentColor.opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(accentColor.opacity(0.45), lineWidth: 1)
                            )
                            .cornerRadius(4)

                        Text("Zaktualizowano do v\(celebrationVersion)!")
                            .font(.system(size: 24, weight: .black))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.75), radius: 6, y: 2)

                        Text("Uruchamianie launchera...")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.68))
                    }

                case .checking:
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .stroke(accentColor.opacity(0.22), lineWidth: 2)
                                .frame(width: 124, height: 124)
                            if animOn {
                                Circle()
                                    .trim(from: 0.0, to: 0.34)
                                    .stroke(accentWarmGlow, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                                    .frame(width: 124, height: 124)
                                    .rotationEffect(.degrees(checkPulse ? 360 : 0))
                                    .animation(.linear(duration: 1.25).repeatForever(autoreverses: false), value: checkPulse)
                            }
                            launcherIconView(size: 98, dimmed: false, glowing: true)
                                .scaleEffect(animOn && checkPulse ? 1.03 : 0.99)
                        }

                        VStack(spacing: 5) {
                            Text("Sprawdzanie połączenia i aktualizacji...")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white.opacity(0.94))
                            Text("XXXOTS Launcher • v\(Tuning.currentLauncherVersion)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.50))
                        }
                    }

                case .offline:
                    VStack(spacing: 15) {
                        ZStack(alignment: .bottomTrailing) {
                            launcherIconView(size: 96, dimmed: true, glowing: false)
                            Image(systemName: "wifi.slash")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.42))
                                .padding(7)
                                .background(Color(red: 0.14, green: 0.08, blue: 0.08).opacity(0.95))
                                .overlay(Circle().stroke(Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75), lineWidth: 1.2))
                                .clipShape(Circle())
                                .offset(x: 6, y: 6)
                        }

                        VStack(spacing: 5) {
                            Text("Brak połączenia z internetem")
                                .font(.system(size: 19, weight: .black))
                                .foregroundColor(.white)
                            Text("Oczekiwanie na powrót połączenia...")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.68))
                        }

                        Button {
                            onRetryOnline()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .bold))
                                Text("Sprawdź teraz")
                                    .font(.system(size: 12.5, weight: .bold))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isUltraTheme ? .green : .orange)
                        .controlSize(.regular)
                        .launcherHover(accentColor)
                    }

                case .updateAvailable, .updating:
                    let info = updateInfo
                    let isUpdating = (phase == .updating)
                    let showError = (!isUpdating && (errorMessage != nil || !canWriteBaseDir))
                    let effectiveError: String? = errorMessage ?? (!canWriteBaseDir
                        ? "Brak praw zapisu w katalogu launchera. Przenieś aplikację (np. do Applications) lub pobierz nową wersję ręcznie."
                        : nil)

                    VStack(spacing: 12) {
                        launcherIconView(size: 86, dimmed: false, glowing: true)

                        // Kamienna ramka wzorowana na MainActionButtonView
                        VStack(spacing: 0) {
                            ZStack {
                                // Tekstura przycisku aktualizacji
                                let normalAsset = isUltraTheme ? "button_update_ultra.png" : "button_update.png"
                                let hoverAsset = isUltraTheme ? "button_hover_update_ultra.png" : "button_hover_update.png"
                                ZStack {
                                    if let img = FastAssetCache.shared.image(isHovered && !isUpdating && canWriteBaseDir ? hoverAsset : normalAsset) {
                                        Image(nsImage: img)
                                            .resizable()
                                    } else {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color(red: 0.14, green: 0.14, blue: 0.15))
                                    }

                                    if animOn && !isUpdating && canWriteBaseDir {
                                        Rectangle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [.clear, Color.white.opacity(0.06), Color.white.opacity(0.24), Color.white.opacity(0.06), .clear],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: 64, height: 120)
                                            .rotationEffect(.degrees(22))
                                            .offset(x: shineOffset)
                                            .allowsHitTesting(false)
                                    }
                                }
                                .frame(width: 288, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(
                                            accentColor.opacity(isUpdating ? 0.65 : (isHovered ? 0.95 : (idleGlow ? 0.72 : 0.42))),
                                            lineWidth: isHovered ? 1.8 : 1.2
                                        )
                                )
                                .shadow(color: accentWarmGlow.opacity(animOn ? (idleGlow ? 0.45 : 0.22) : 0.28), radius: isHovered ? 18 : 12, y: 2)
                                .scaleEffect(isPressed && animOn ? 0.96 : (isHovered && !isUpdating && canWriteBaseDir && animOn ? 1.02 : 1.0))
                                .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.72) : nil, value: isHovered)
                                .animation(animOn ? .easeOut(duration: 0.10) : nil, value: isPressed)

                                HStack(spacing: 8) {
                                    if isUpdating {
                                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 15)
                                            .foregroundColor(accentColor)
                                    } else {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(accentColor)
                                    }
                                    Text(isUpdating ? (statusText.isEmpty ? "Aktualizowanie..." : statusText) : "Aktualizuj launcher")
                                        .font(.system(size: 15.5, weight: .black))
                                        .foregroundColor(.white)
                                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                                }
                                .allowsHitTesting(false)

                                if animOn && wave1Opacity > 0.005 {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(accentWarmGlow.opacity(wave1Opacity), lineWidth: 2.2)
                                        .frame(width: 288 + wave1Expand * 2, height: 64 + wave1Expand * 1.4)
                                        .allowsHitTesting(false)
                                }
                                if animOn && wave2Opacity > 0.005 {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(accentColor.opacity(wave2Opacity), lineWidth: 1.5)
                                        .frame(width: 288 + wave2Expand * 2, height: 64 + wave2Expand * 1.4)
                                        .allowsHitTesting(false)
                                }
                            }
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                isHovered = hovering
                                if hovering && !isUpdating && canWriteBaseDir {
                                    NSCursor.pointingHand.set()
                                } else {
                                    NSCursor.arrow.set()
                                }
                            }
                            .onTapGesture {
                                guard !isUpdating, canWriteBaseDir else { return }
                                isPressed = true
                                fireShockwave()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    isPressed = false
                                    onStartUpdate()
                                }
                            }

                            // Dolna szuflada w ramce (info wersji lub pasek postepu Tibia-style)
                            VStack(spacing: 6) {
                                if isUpdating {
                                    ExeProgressBarView(
                                        progress: progress,
                                        totalBytes: bytesTotal,
                                        speedMBps: speedMBps,
                                        isUltra: isUltraTheme
                                    )
                                    .frame(width: 266, height: 22)

                                    HStack {
                                        Text(bytesTotal > 0 ? "\(formatBytes(bytesDone)) / \(formatBytes(bytesTotal))" : (statusText.isEmpty ? "Przetwarzanie..." : statusText))
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.80))
                                        Spacer()
                                        Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundColor(accentColor)
                                    }
                                    .frame(width: 266)
                                } else if let info = info {
                                    Text("WYKRYTO AKTUALIZACJĘ")
                                        .font(.system(size: 9.5, weight: .black))
                                        .tracking(1.3)
                                        .foregroundColor(accentColor)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(accentColor.opacity(0.14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(accentColor.opacity(0.45), lineWidth: 1)
                                        )
                                        .cornerRadius(4)

                                    Text("v\(info.currentVersion)  →  v\(info.version)")
                                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)

                                    if info.downloadBytes > 0 {
                                        Text("Do pobrania: \(formatBytes(info.downloadBytes))")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.white.opacity(0.70))
                                    }
                                }
                            }
                            .padding(.top, 10)
                            .padding(.bottom, 12)
                            .padding(.horizontal, 14)
                            .frame(width: 288)
                            .background(Color.black.opacity(0.68))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                            .cornerRadius(6)
                            .padding(.top, 6)
                        }

                        if isUpdating {
                            Button {
                                onCancelUpdate()
                            } label: {
                                Label("Anuluj", systemImage: "xmark.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(isRestartingStage ? .white.opacity(0.38) : Color(red: 1.0, green: 0.48, blue: 0.46))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                            .disabled(isRestartingStage)
                            .onHover { isCancelHovered = $0 }
                            .launcherHover(.red, enabled: !isRestartingStage)
                        } else if showError, let errMsg = effectiveError {
                            VStack(spacing: 8) {
                                Text(errMsg)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(red: 1.0, green: 0.64, blue: 0.56))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 460)

                                HStack(spacing: 8) {
                                    if canWriteBaseDir {
                                        Button("Spróbuj ponownie") {
                                            onStartUpdate()
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(isUltraTheme ? .green : .orange)
                                        .controlSize(.small)
                                    }
                                    Button("Pobierz ręcznie (GitHub)") {
                                        onOpenReleases()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("Pomiń") {
                                        onSkipUpdate()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(red: 0.16, green: 0.05, blue: 0.05).opacity(0.88))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Color(red: 1.0, green: 0.38, blue: 0.34).opacity(0.55), lineWidth: 1)
                            )
                            .cornerRadius(7)
                        } else {
                            VStack(spacing: 6) {
                                Button {
                                    onSkipUpdate()
                                } label: {
                                    Text("Pomiń")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.80))
                                        .frame(minWidth: 84)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .launcherHover(.white)

                                Text("Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe możesz je wyłączyć w Ustawieniach.")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.white.opacity(0.48))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 420)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 24)

                case .ready:
                    EmptyView()
                }
            }
        }
        .frame(width: 880, height: 520)
        .clipped()
        .onAppear { syncPhaseAnimations() }
        .onChange(of: phase) { _, _ in syncPhaseAnimations() }
        .onChange(of: animOn) { _, _ in syncPhaseAnimations() }
        .onReceive(Self.shineTimer) { _ in triggerShine() }
    }
}

struct ContentView: View {
    @StateObject private var model = LauncherModel()
    @State private var showUninstallConfirm = false
    @State private var showFullUninstallConfirm = false
    @State private var optionsDraft = AppPatchOptions()
    @State private var protectionDraft = ProtectionRuleSet()
    @State private var settingsThemeId: String = "long"
    @State private var showDiscardOptionsAlert = false
    @State private var updatePillPulse = false
    @State private var renderedSingleMode: Bool = false
    @State private var renderedSingleServerId: String = "long"
    @State private var layoutTransitionDirection: String? = nil
    /// 0 = idle, 1 = hold, 2 = dissolving, 3 = entering
    @State private var layoutTransitionPhase: Int = 0
    @State private var layoutTransitionHiddenId: String = "ultra"
    @State private var layoutTransitionStartDate: Date = Date()
    @State private var layoutEnterReady: Bool = true
    @State private var layoutTransitionWorkItems: [DispatchWorkItem] = []
    @State private var hasInitializedLayoutMode: Bool = false

    private func cancelLayoutTransitionWorkItems() {
        for item in layoutTransitionWorkItems {
            item.cancel()
        }
        layoutTransitionWorkItems.removeAll()
    }

    private func triggerLayoutTransition(direction: String, targetServerId: String, animated: Bool) {
        cancelLayoutTransitionWorkItems()
        model.clearPendingLayoutTransition()
        let normalizedTarget = (targetServerId == "ultra") ? "ultra" : "long"
        let hiddenId = (normalizedTarget == "ultra") ? "long" : "ultra"

        guard animated else {
            layoutTransitionDirection = nil
            layoutTransitionPhase = 0
            layoutEnterReady = true
            renderedSingleServerId = normalizedTarget
            renderedSingleMode = (direction == "toSingle" || direction == "switchToUltra" || direction == "switchToLong")
            return
        }

        layoutTransitionHiddenId = hiddenId
        layoutTransitionDirection = direction
        layoutEnterReady = true

        if direction == "toSingle" {
            // Clean 2-step per-element transition: dissolve outgoing dual elements -> mount single at start pose -> stagger slide+scale+opacity in
            renderedSingleMode = false
            layoutTransitionStartDate = Date()
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                renderedSingleServerId = normalizedTarget
                layoutEnterReady = false
                renderedSingleMode = true
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.16, execute: w2)
        } else if direction == "switchToUltra" || direction == "switchToLong" {
            // Directional 1 Long <-> 1 Ultra switch: slide old server out -> cross-fade bg & swap server -> stagger slide+scale+opacity new server in
            let nextServerId = (direction == "switchToUltra") ? "ultra" : "long"
            let prevServerId = (nextServerId == "ultra") ? "long" : "ultra"
            renderedSingleMode = true
            renderedSingleServerId = prevServerId
            layoutTransitionStartDate = Date()
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                layoutEnterReady = false
                renderedSingleServerId = nextServerId
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.04, execute: w2)
        } else {
            // Clean 2-step per-element transition: exit all single elements (incl. Graj button) -> mount dual at start pose -> stagger slide+scale+opacity in
            renderedSingleMode = true
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                layoutTransitionStartDate = Date()
                layoutEnterReady = false
                renderedSingleMode = false
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: w2)
        }
    }

    private func consumeStartupLayoutTransitionIfNeeded(animated: Bool) {
        guard model.startupPhase == .ready else { return }
        guard let pending = model.pendingLayoutTransition else { return }
        let isValid = (pending == "toSingle" && model.appOptions.singleServerMode)
            || (pending == "toDual" && !model.appOptions.singleServerMode)
            || (pending == "switchToUltra" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "ultra")
            || (pending == "switchToLong" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "long")
        guard isValid else {
            model.clearPendingLayoutTransition()
            renderedSingleMode = model.appOptions.singleServerMode
            renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
            return
        }
        let targetId = model.appOptions.defaultServerId
        if !animated {
            triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: false)
            return
        }
        let w = DispatchWorkItem {
            triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: true)
        }
        layoutTransitionWorkItems.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    private func openOptions(animated: Bool) {
        optionsDraft = model.appOptions
        protectionDraft = model.localProtection
        settingsThemeId = model.selectedId
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = true
            }
        } else {
            model.showAppOptions = true
        }
    }

    private func closeOptionsNow(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = false
            }
        } else {
            model.showAppOptions = false
        }

        let targetId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
        let enableAnim = model.appOptions.enableAnimations && model.windowIsVisible

        // Resolve final effective transition against what is currently rendered (handles toggling back & forth inside Settings)
        var effectiveDir: String? = model.pendingLayoutTransition
        if renderedSingleMode != model.appOptions.singleServerMode {
            effectiveDir = model.appOptions.singleServerMode ? "toSingle" : "toDual"
        } else if renderedSingleMode && renderedSingleServerId != targetId {
            effectiveDir = (targetId == "ultra") ? "switchToUltra" : "switchToLong"
        } else if effectiveDir != nil {
            model.clearPendingLayoutTransition()
            effectiveDir = nil
        }

        if let pending = effectiveDir {
            if !enableAnim {
                triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: false)
            } else {
                let w = DispatchWorkItem {
                    triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: true)
                }
                layoutTransitionWorkItems.append(w)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.31, execute: w)
            }
        }
    }

    private func attemptCloseOptions(animated: Bool) {
        if optionsDraft != model.appOptions || !protectionDraft.matchesSemantically(model.localProtection) {
            showDiscardOptionsAlert = true
        } else {
            closeOptionsNow(animated: animated)
        }
    }

    var body: some View {
        let p = model.selectedProfile
        let st = model.selectedState
        let singleP = model.profiles.first(where: { $0.id == renderedSingleServerId }) ?? p
        let singleSt = model.states[singleP.id] ?? st
        let singleRunCnt = model.runningCounts[singleP.id] ?? 0
        let singleIsInstalled = singleSt.hasClientFiles || singleSt.hasAppBundle
        let singleCanUninstall = singleIsInstalled && !model.isBusy && singleRunCnt == 0
        let runCnt = model.runningCounts[p.id] ?? 0
        let isUltra = p.isUltra
        let displayIsUltra = model.showAppOptions ? (settingsThemeId == "ultra") : (renderedSingleMode ? singleP.isUltra : isUltra)
        let animOn = model.appOptions.enableAnimations && model.windowIsVisible
        let isInstalled = st.hasClientFiles || st.hasAppBundle
        let canUninstall = isInstalled && !model.isBusy && runCnt == 0
        let canRepairApp = isInstalled && !model.isBusy && runCnt == 0
        let repairHelpText: String = {
            if !isInstalled {
                return "Najpierw zainstaluj \(p.title), aby móc naprawić \(p.appName)"
            }
            if runCnt > 0 {
                return "Zamknij uruchomione okna \(p.title), aby naprawić \(p.appName)"
            }
            return "Odtwarza, konfiguruje i ponownie podpisuje \(p.appName) z aktywnego szablonu OTClientTemplate.app.zip"
        }()
        let anyClientRunning = model.profiles.contains { (model.runningCounts[$0.id] ?? 0) > 0 }
        let themeAccent = displayIsUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let isReady = (model.startupPhase == .ready)
        let defaultIsUltra = (model.appOptions.defaultServerId == "ultra")

        VStack(spacing: 0) {
            ZStack {
                ZStack {
                    if let bgLong = FastAssetCache.shared.image("background.jpg", maxPixel: 1760) {
                        Image(nsImage: bgLong)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 0.0 : 1.0)
                    }
                    if let bgUltra = FastAssetCache.shared.image("background_ultra.jpg", maxPixel: 1760) {
                        Image(nsImage: bgUltra)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 1.0 : 0.0)
                    }
                }
                .background(Color.black)
                .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: displayIsUltra)

                LinearGradient(
                    colors: [Color.black.opacity(0.32), Color.black.opacity(0.20), Color.black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Color.black
                    .opacity(model.showAppOptions ? 0.56 : 0.0)
                    .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: model.showAppOptions)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    ZStack {
                        // Glowny widok launchera (2 serwery lub tryb 1 serwera + animacja rozpadu)
                        ZStack(alignment: .bottom) {
                            if renderedSingleMode {
                                SingleServerMainView(
                                    profile: singleP,
                                    state: singleSt,
                                    running: model.runningBreakdowns[singleP.id] ?? RunningClientBreakdown(),
                                    isBusy: model.isBusy && model.activeBusyProfileId == singleP.id,
                                    isRecentlyCompleted: model.recentlyCompletedId == singleP.id,
                                    progressValue: model.progressValue,
                                    downloadedBytes: model.downloadBytesDone,
                                    totalBytes: model.downloadBytesTotal,
                                    speedMBps: model.downloadSpeedMBps,
                                    statusText: model.progressLabel,
                                    isAnyBusy: model.isBusy,
                                    isAnyChecking: model.isAnyChecking,
                                    isInstalled: singleIsInstalled,
                                    canUninstall: singleCanUninstall,
                                    transitionPhase: layoutTransitionPhase,
                                    transitionDirection: layoutTransitionDirection,
                                    enterReady: layoutEnterReady,
                                    onTapMain: {
                                        if singleSt.needsUpdate {
                                            model.updateFiles(for: singleP)
                                        } else {
                                            model.launchClient(for: singleP, cleanMode: false)
                                        }
                                    },
                                    onRightTapMain: {
                                        if !singleSt.needsUpdate {
                                            model.launchClient(for: singleP, cleanMode: true)
                                        }
                                    },
                                    onCancelUpdate: { model.cancelActive() },
                                    onRefresh: { model.refreshAll() },
                                    onOpenFolder: { NSWorkspace.shared.open(model.folderURL(for: singleP)) },
                                    onRequestUninstall: { showUninstallConfirm = true }
                                )
                                .transition(.identity)
                            } else {
                                let exitingDual = animOn && (layoutTransitionDirection == "toSingle" && layoutTransitionPhase == 2)
                                let enteringDualPre = animOn && (layoutTransitionDirection == "toDual" && layoutTransitionPhase == 3 && !layoutEnterReady)
                                let dualAnimKey: Int = exitingDual ? 1 : (enteringDualPre ? 2 : 0)
                                let dualAnim: (Double, Double, Double) -> Animation? = { inDur, inDelay, outDur in
                                    guard animOn else { return nil }
                                    if exitingDual {
                                        return .timingCurve(0.4, 0.0, 0.2, 1.0, duration: outDur)
                                    }
                                    return .timingCurve(0.16, 1.0, 0.30, 1.0, duration: inDur).delay(inDelay)
                                }

                                HStack(alignment: .center, spacing: 18) {
                                    ServerTileView(
                                        profile: model.profiles[0],
                                        state: model.states["long"] ?? ServerRuntimeState(),
                                        running: model.runningBreakdowns["long"] ?? RunningClientBreakdown(),
                                        isSelected: model.selectedId == "long",
                                        onSelect: { model.selectedId = "long" }
                                    )
                                    .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.91 : 1.0))
                                    .offset(x: exitingDual ? -28 : (enteringDualPre ? -34 : 0), y: exitingDual ? 6 : (enteringDualPre ? 8 : 0))
                                    .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                    .animation(dualAnim(0.56, 0.0, 0.34), value: dualAnimKey)
                                    .zIndex(2)

                                    Spacer(minLength: 0)

                                    VStack(spacing: 0) {
                                        ZStack {
                                            if let longImg = FastAssetCache.shared.image("logo_long.png", maxPixel: 480)
                                                ?? FastAssetCache.shared.image("logo.png", maxPixel: 480) {
                                                Image(nsImage: longImg)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(height: 162)
                                                    .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                    .opacity(isUltra ? 0.0 : 1.0)
                                                    .blur(radius: (isUltra && animOn) ? 9 : 0)
                                                    .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                    .scaleEffect((isUltra && animOn) ? 0.78 : 1.0)
                                                    .offset(x: (isUltra && animOn) ? -155 : 0)
                                                    .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                    .allowsHitTesting(false)
                                            }

                                            if let ultraImg = FastAssetCache.shared.image("icon_ultra.png", maxPixel: 480)
                                                ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 480) {
                                                Image(nsImage: ultraImg)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(height: 162)
                                                    .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                    .opacity(isUltra ? 1.0 : 0.0)
                                                    .blur(radius: (!isUltra && animOn) ? 9 : 0)
                                                    .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                    .scaleEffect(isUltra ? 1.14 : (animOn ? 1.14 * 0.78 : 1.14))
                                                    .offset(x: (!isUltra && animOn) ? 155 : 0)
                                                    .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                        .frame(width: 280, height: 162)
                                        .mask(Rectangle().frame(width: 292, height: 260))
                                        .padding(.top, 6)
                                        .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.90 : 1.0))
                                        .offset(y: exitingDual ? -12 : (enteringDualPre ? -18 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.50, 0.03, 0.32), value: dualAnimKey)

                                        MainActionButtonView(
                                            profile: p,
                                            state: st,
                                            isBusy: model.isBusy && model.activeBusyProfileId == p.id,
                                            isRecentlyCompleted: model.recentlyCompletedId == p.id,
                                            progressValue: model.progressValue,
                                            downloadedBytes: model.downloadBytesDone,
                                            totalBytes: model.downloadBytesTotal,
                                            speedMBps: model.downloadSpeedMBps,
                                            statusText: model.progressLabel,
                                            onCancel: { model.cancelActive() },
                                            runningCount: runCnt,
                                            onTap: {
                                                if st.needsUpdate {
                                                    model.updateFiles(for: p)
                                                } else {
                                                    model.launchClient(for: p, cleanMode: false)
                                                }
                                            },
                                            onRightTap: {
                                                if !st.needsUpdate {
                                                    model.launchClient(for: p, cleanMode: true)
                                                }
                                            }
                                        )
                                        .padding(.top, 8)
                                        .scaleEffect(exitingDual ? 0.91 : (enteringDualPre ? 0.88 : 1.0))
                                        .offset(y: exitingDual ? 10 : (enteringDualPre ? 14 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.52, 0.06, 0.32), value: dualAnimKey)

                                        Spacer(minLength: 8)

                                        VStack(spacing: 7) {
                                            Button {
                                                model.refreshAll()
                                            } label: {
                                                HStack(spacing: 5) {
                                                    if model.isAnyChecking {
                                                        SpinningSymbolView(systemName: "arrow.clockwise", size: 11.5)
                                                    } else {
                                                        Image(systemName: "arrow.clockwise")
                                                            .font(.system(size: 11.5, weight: .bold))
                                                    }
                                                    Text("Odśwież")
                                                        .font(.system(size: 12, weight: .semibold))
                                                }
                                                .frame(minWidth: 102)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(isUltra ? .green : .orange)
                                            .controlSize(.regular)
                                            .disabled(model.isBusy || model.isAnyChecking)
                                            .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange, enabled: !(model.isBusy || model.isAnyChecking))

                                            HStack(spacing: 6) {
                                                Button {
                                                    NSWorkspace.shared.open(model.folderURL(for: p))
                                                } label: {
                                                    Label("Folder", systemImage: "folder")
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .frame(minWidth: isInstalled ? 74 : 102)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .launcherHover(.white)

                                                if isInstalled {
                                                    Button {
                                                        showUninstallConfirm = true
                                                    } label: {
                                                        Label("Odinstaluj", systemImage: "trash")
                                                            .font(.system(size: 11.5, weight: .medium))
                                                            .foregroundColor(canUninstall ? Color(red: 1.0, green: 0.48, blue: 0.48) : .secondary)
                                                            .frame(minWidth: 84)
                                                    }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                    .disabled(!canUninstall)
                                                    .launcherHover(.red, enabled: canUninstall)
                                                    .help(
                                                        runCnt > 0
                                                            ? "Zamknij uruchomione okna \(p.title), aby odinstalować klienta"
                                                            : "Odinstaluj \(p.title) (usuwa pliki gry i \(p.appName))"
                                                    )
                                                }
                                            }
                                            .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: isInstalled)
                                        }
                                        .padding(.bottom, 14)
                                        .scaleEffect(exitingDual ? 0.94 : (enteringDualPre ? 0.92 : 1.0))
                                        .offset(y: exitingDual ? 12 : (enteringDualPre ? 18 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.48, 0.10, 0.30), value: dualAnimKey)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .zIndex(0)

                                    Spacer(minLength: 0)

                                    ServerTileView(
                                        profile: model.profiles[1],
                                        state: model.states["ultra"] ?? ServerRuntimeState(),
                                        running: model.runningBreakdowns["ultra"] ?? RunningClientBreakdown(),
                                        isSelected: model.selectedId == "ultra",
                                        onSelect: { model.selectedId = "ultra" }
                                    )
                                    .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.91 : 1.0))
                                    .offset(x: exitingDual ? 28 : (enteringDualPre ? 34 : 0), y: exitingDual ? 6 : (enteringDualPre ? 8 : 0))
                                    .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                    .animation(dualAnim(0.56, 0.0, 0.34), value: dualAnimKey)
                                    .zIndex(2)
                                }
                                .padding(.horizontal, 22)
                                .padding(.top, 16)
                                .padding(.bottom, 14)
                                .transition(.identity)
                            }

                            if animOn && ((layoutTransitionDirection == "toSingle" && (layoutTransitionPhase == 2 || layoutTransitionPhase == 3))
                                || (layoutTransitionDirection == "toDual" && layoutTransitionPhase == 3)) {
                                LayoutDissolveParticlesView(
                                    hiddenServerId: layoutTransitionHiddenId,
                                    isGather: layoutTransitionDirection == "toDual",
                                    startDate: layoutTransitionStartDate
                                )
                                .zIndex(30)
                            }

                            if animOn && (layoutTransitionDirection == "switchToUltra" || layoutTransitionDirection == "switchToLong") && (layoutTransitionPhase == 2 || layoutTransitionPhase == 3) {
                                SingleSwitchParticlesView(
                                    fromServerId: layoutTransitionDirection == "switchToUltra" ? "long" : "ultra",
                                    toServerId: layoutTransitionDirection == "switchToUltra" ? "ultra" : "long",
                                    startDate: layoutTransitionStartDate
                                )
                                .zIndex(30)
                            }

                            if st.cppExeChangedWarning {
                                Text("⚠️ Watchdog C++: Admin zaktualizował .exe dla \(p.title) — sprawdź ewentualne nowe funkcje C++!")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.yellow)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.88))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange, lineWidth: 1))
                                    .cornerRadius(6)
                                    .padding(.bottom, renderedSingleMode ? 76 : 10)
                            }
                        }
                        .opacity(model.showAppOptions ? 0.0 : 1.0)
                        .scaleEffect(model.showAppOptions && animOn ? 0.955 : 1.0)
                        .blur(radius: model.showAppOptions && animOn ? 6 : 0)
                        .allowsHitTesting(!model.showAppOptions && isReady)
                        .environment(\.launcherAnimationsEnabled, animOn && !model.showAppOptions && isReady)

                        // Wbudowany ekran ustawien
                        if model.showAppOptions {
                            InlineOptionsView(
                                draft: $optionsDraft,
                                savedOptions: model.appOptions,
                                protectionDraft: $protectionDraft,
                                savedProtection: model.localProtection,
                                isUltraTheme: displayIsUltra,
                                anyClientRunning: anyClientRunning,
                                logs: model.logs,
                                onClearLogs: {
                                    model.clearLogs()
                                },
                                onSelectServerTheme: { newId in
                                    if animOn {
                                        withAnimation(.easeInOut(duration: 0.24)) {
                                            settingsThemeId = newId
                                        }
                                    } else {
                                        settingsThemeId = newId
                                    }
                                },
                                onOpenProtectionFile: {
                                    model.openLocalProtectionFile(fallbackRules: protectionDraft)
                                },
                                onBrowseProtectionPath: {
                                    model.browseProtectionPath(preferredServerId: settingsThemeId)
                                },
                                repairServerTitle: p.title,
                                canRepairApp: canRepairApp,
                                repairHelpText: repairHelpText,
                                onRepairApp: {
                                    closeOptionsNow(animated: animOn)
                                    model.syncBuild(for: p)
                                },
                                onRequestFullUninstall: {
                                    showFullUninstallConfirm = true
                                },
                                onSave: {
                                    model.applyAndSaveAppOptions(optionsDraft)
                                    model.saveLocalProtectionRules(protectionDraft)
                                    protectionDraft = model.localProtection
                                }
                            )
                            .transition(
                                animOn
                                    ? .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.96)).combined(with: .offset(y: 12)),
                                        removal: .opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: 8))
                                    )
                                    : .identity
                            )
                            .zIndex(10)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(animOn ? .spring(response: 0.34, dampingFraction: 0.84) : nil, value: model.showAppOptions)

                    // Dolny pasek widoczny wylacznie w fazie .ready
                    ZStack {
                        if let smallLogo = FastAssetCache.shared.image("logo_company.png") {
                            Button {
                                if let url = URL(string: "https://xxxots.pl") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Image(nsImage: smallLogo)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 28)
                                    .opacity(0.95)
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange)
                            .help("Otwórz stronę https://xxxots.pl")
                            .onHover { hovering in
                                if hovering {
                                    NSCursor.pointingHand.set()
                                } else {
                                    NSCursor.arrow.set()
                                }
                            }
                            .zIndex(1)
                        }

                        HStack {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("macOS Native Launcher • v\(Tuning.currentLauncherVersion)")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.76))
                                    Text("made by @barbeldesign")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.45))
                                }

                                if let upd = model.availableLauncherUpdate {
                                    Button {
                                        model.reopenLauncherUpdateScreen()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(themeAccent)
                                                .frame(width: 5.5, height: 5.5)
                                                .opacity(animOn ? (updatePillPulse ? 1.0 : 0.38) : 0.95)
                                            Text("Aktualizacja")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundColor(themeAccent)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(themeAccent.opacity(0.14))
                                        .overlay(
                                            Capsule()
                                                .stroke(themeAccent.opacity(animOn ? (updatePillPulse ? 0.82 : 0.42) : 0.65), lineWidth: 1)
                                        )
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model.isBusy)
                                    .opacity(model.isBusy ? 0.45 : 1.0)
                                    .launcherHover(themeAccent, enabled: !model.isBusy)
                                    .help("Dostępna nowa wersja launchera v\(upd.version) — kliknij, aby zaktualizować")
                                    .onAppear {
                                        if animOn {
                                            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                                                updatePillPulse = true
                                            }
                                        }
                                    }
                                }
                            }

                            Spacer()

                            Button {
                                if model.showAppOptions {
                                    attemptCloseOptions(animated: animOn)
                                } else {
                                    openOptions(animated: animOn)
                                }
                            } label: {
                                Label(
                                    model.showAppOptions ? "Wróć" : "Ustawienia",
                                    systemImage: model.showAppOptions ? "chevron.left" : "gearshape"
                                )
                                .font(.system(size: 11, weight: model.showAppOptions ? .bold : .medium))
                                .foregroundColor(model.showAppOptions ? themeAccent : .white)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(themeAccent.opacity(model.showAppOptions ? 0.78 : 0.0), lineWidth: 1)
                            )
                            .launcherHover(themeAccent)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.62))
                }
                .opacity(isReady ? 1.0 : 0.0)
                .scaleEffect(!isReady && animOn ? 0.965 : 1.0)
                .blur(radius: !isReady && animOn ? 8 : 0)
                .allowsHitTesting(isReady)
                .animation(animOn ? .easeOut(duration: 0.34) : nil, value: isReady)

                // Pelnoekranowa warstwa startowa / offline / delta self-updatera
                if !isReady {
                    LauncherSelfUpdateOverlayView(
                        phase: model.startupPhase,
                        isUltraTheme: defaultIsUltra,
                        celebrationVersion: model.celebrationVersion,
                        updateInfo: model.availableLauncherUpdate,
                        canWriteBaseDir: model.canWriteBaseDir,
                        progress: model.launcherUpdateProgress,
                        bytesDone: model.launcherUpdateBytesDone,
                        bytesTotal: model.launcherUpdateBytesTotal,
                        speedMBps: model.launcherUpdateSpeedMBps,
                        statusText: model.launcherUpdateStatus,
                        errorMessage: model.launcherUpdateError,
                        onRetryOnline: { model.runStartupCheck(isAutoRetry: false) },
                        onStartUpdate: { model.applyLauncherUpdate() },
                        onCancelUpdate: { model.cancelLauncherUpdate() },
                        onSkipUpdate: { model.skipLauncherUpdate() },
                        onOpenReleases: { model.openLauncherReleasesPage() }
                    )
                    .transition(animOn ? .opacity.combined(with: .scale(scale: 1.02)) : .identity)
                    .zIndex(50)
                }
            }
            .frame(width: 880, height: 520)
            .clipped()
            .animation(animOn ? .easeInOut(duration: 0.32) : nil, value: model.startupPhase)
        }
        .frame(width: 880, height: 520, alignment: .top)
        .environment(\.launcherAnimationsEnabled, animOn)
        .background(
            WindowConfigurator { visible in
                if model.windowIsVisible != visible {
                    model.windowIsVisible = visible
                }
            }
        )
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .onExitCommand {
            guard model.showAppOptions else { return }
            attemptCloseOptions(animated: animOn)
        }
        .onAppear {
            FastAssetCache.shared.prewarm()
            if !hasInitializedLayoutMode {
                hasInitializedLayoutMode = true
                if let pending = model.pendingLayoutTransition, model.appOptions.enableAnimations {
                    let valid = (pending == "toSingle" && model.appOptions.singleServerMode)
                        || (pending == "toDual" && !model.appOptions.singleServerMode)
                        || (pending == "switchToUltra" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "ultra")
                        || (pending == "switchToLong" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "long")
                    if valid {
                        if pending == "switchToUltra" || pending == "switchToLong" {
                            renderedSingleMode = true
                            renderedSingleServerId = (pending == "switchToUltra") ? "long" : "ultra"
                        } else {
                            renderedSingleMode = (pending == "toSingle") ? false : true
                            renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                        }
                    } else {
                        renderedSingleMode = model.appOptions.singleServerMode
                        renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                        model.clearPendingLayoutTransition()
                    }
                } else {
                    renderedSingleMode = model.appOptions.singleServerMode
                    renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                    if model.pendingLayoutTransition != nil {
                        model.clearPendingLayoutTransition()
                    }
                }
                consumeStartupLayoutTransitionIfNeeded(animated: animOn)
            }
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onChange(of: model.startupPhase) { _, newPhase in
            if newPhase == .ready {
                consumeStartupLayoutTransitionIfNeeded(animated: animOn)
            }
        }
        .onDisappear {
            cancelLayoutTransitionWorkItems()
        }
        .alert("Odinstalować \(p.title)?", isPresented: $showUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Odinstaluj", role: .destructive) {
                model.uninstallClient(for: p)
            }
        } message: {
            Text("Usunie folder \(model.folderURL(for: p).lastPathComponent) (pliki gry i \(p.appName)) oraz zapisany stan wersji. Tej operacji nie można cofnąć.")
        }
        .alert("Pełne odinstalowanie XXXOTS Launcher?", isPresented: $showFullUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Usuń wszystko", role: .destructive) {
                model.fullUninstall()
            }
        } message: {
            Text("Usunie oba klienty (XXXOTS Long i XXXOTS ULTRA), zapisane ustawienia oraz aplikację launchera. Tej operacji nie można cofnąć.")
        }
        .alert("Niezapisane zmiany", isPresented: $showDiscardOptionsAlert) {
            Button("Nie", role: .cancel) { }
            Button("Tak", role: .destructive) {
                closeOptionsNow(animated: animOn)
            }
        } message: {
            Text("Czy na pewno chcesz wyjść z ustawień bez zapisywania zmian?")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct XXXOTSMacLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        WindowGroup("XXXOTS Launcher for MacOS") {
            ContentView()
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
