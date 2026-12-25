import Foundation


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

enum SupportedExeSha256Value: Codable, Equatable {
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

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .single(let value):
            try container.encode(value)
        case .map(let dict):
            try container.encode(dict)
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

struct MacClientManifestJSON: Codable, Equatable {
    let version: String
    let buildDate: String?
    let arch: String
    let minMacOS: String?
    let otclientCommit: String?
    let patchesSha256: String?
    let templateUrl: String
    let templateSha256: String
    let templateSize: Int64?
    let supportedExeSha256: SupportedExeSha256Value?
}

enum GameAppUpdateStage: Equatable {
    case idle
    case checking
    case downloading
    case verifying
    case replacing
    case done
    case deferredRunning
    case unavailable
    case failed(String)

    var isActive: Bool {
        switch self {
        case .checking, .downloading, .verifying, .replacing:
            return true
        default:
            return false
        }
    }

    var stageIndex: Int {
        switch self {
        case .downloading: return 0
        case .verifying: return 1
        case .replacing: return 2
        case .done: return 3
        default: return -1
        }
    }
}

struct LauncherManifestJSON: Decodable {
    let version: String?
    let macos: LauncherMacOSAssetJSON?
}

struct LauncherMacOSAssetJSON: Decodable {
    let version: String?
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
        let aParts = ap.split(separator: ".")
        let bParts = bp.split(separator: ".")
        let preCount = max(aParts.count, bParts.count)
        for i in 0..<preCount {
            if i >= aParts.count { return -1 }
            if i >= bParts.count { return 1 }
            let asSeg = String(aParts[i])
            let bsSeg = String(bParts[i])
            if asSeg == bsSeg { continue }
            if let ai = Int(asSeg), let bi = Int(bsSeg) {
                return ai < bi ? -1 : 1
            }
            return asSeg < bsSeg ? -1 : 1
        }
        return 0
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
    var autoUpdateGameApp: Bool = true
    var enableBarbelModsLong: Bool = true
    var enableBarbelModsUltra: Bool = false
    var defaultServerId: String = "long"
    var singleServerMode: Bool = false

    func isBarbelModsEnabled(for serverId: String) -> Bool {
        return (serverId == "ultra") ? enableBarbelModsUltra : enableBarbelModsLong
    }

    var anyBarbelModsEnabled: Bool {
        return enableBarbelModsLong || enableBarbelModsUltra
    }

    enum CodingKeys: String, CodingKey {
        case fixMouseScaling, customMcForceExit, swapCtrlCmd, rotateCtrlOnly, separateHotkeyMods, keepCmdTextShortcuts, allowCtrlTextShortcuts, blockCtrlArrows, autoCloseOnPlay, reactivateOnClientsClosed, relaunchOnClientsClosed, enableAnimations, autoCheckLauncherUpdates, autoUpdateGameApp, enableBarbelModsLong, enableBarbelModsUltra, defaultServerId, singleServerMode
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case enableBarbelMods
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
        autoUpdateGameApp: Bool = true,
        enableBarbelModsLong: Bool = true,
        enableBarbelModsUltra: Bool = false,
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
        self.autoUpdateGameApp = autoUpdateGameApp
        self.enableBarbelModsLong = enableBarbelModsLong
        self.enableBarbelModsUltra = enableBarbelModsUltra
        self.defaultServerId = (defaultServerId == "ultra") ? "ultra" : "long"
        self.singleServerMode = singleServerMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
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
        autoUpdateGameApp = try c.decodeIfPresent(Bool.self, forKey: .autoUpdateGameApp) ?? true
        let legacyBarbel = try legacy.decodeIfPresent(Bool.self, forKey: .enableBarbelMods)
        enableBarbelModsLong = try c.decodeIfPresent(Bool.self, forKey: .enableBarbelModsLong) ?? legacyBarbel ?? true
        enableBarbelModsUltra = try c.decodeIfPresent(Bool.self, forKey: .enableBarbelModsUltra) ?? false
        let rawDef = try c.decodeIfPresent(String.self, forKey: .defaultServerId) ?? "long"
        defaultServerId = (rawDef == "ultra") ? "ultra" : "long"
        singleServerMode = try c.decodeIfPresent(Bool.self, forKey: .singleServerMode) ?? false
    }
}

// MARK: - Metadane, logi i profile serwerow

struct MacMetaJSON: Codable {
    var exeSha256: [String: String] = [:]
    var lastUpdated: [String: String] = [:]
    var installedTemplateSha256: [String: String] = [:]
    var installedTemplateVersion: [String: String] = [:]
    var installedTemplateBuildDate: [String: String] = [:]
    var cachedTemplateVersion: String? = nil
    var cachedTemplateBuildDate: String? = nil
    var cachedTemplateSha256: String? = nil
    var pendingUpdateCelebration: PendingUpdateCelebration? = nil
    var skippedLauncherVersion: String? = nil
    var pendingLayoutTransition: String? = nil

    enum CodingKeys: String, CodingKey {
        case exeSha256
        case lastUpdated
        case installedTemplateSha256
        case installedTemplateVersion
        case installedTemplateBuildDate
        case cachedTemplateVersion
        case cachedTemplateBuildDate
        case cachedTemplateSha256
        case pendingUpdateCelebration
        case skippedLauncherVersion
        case pendingLayoutTransition
    }

    init(
        exeSha256: [String: String] = [:],
        lastUpdated: [String: String] = [:],
        installedTemplateSha256: [String: String] = [:],
        installedTemplateVersion: [String: String] = [:],
        installedTemplateBuildDate: [String: String] = [:],
        cachedTemplateVersion: String? = nil,
        cachedTemplateBuildDate: String? = nil,
        cachedTemplateSha256: String? = nil,
        pendingUpdateCelebration: PendingUpdateCelebration? = nil,
        skippedLauncherVersion: String? = nil,
        pendingLayoutTransition: String? = nil
    ) {
        self.exeSha256 = exeSha256
        self.lastUpdated = lastUpdated
        self.installedTemplateSha256 = installedTemplateSha256
        self.installedTemplateVersion = installedTemplateVersion
        self.installedTemplateBuildDate = installedTemplateBuildDate
        self.cachedTemplateVersion = cachedTemplateVersion
        self.cachedTemplateBuildDate = cachedTemplateBuildDate
        self.cachedTemplateSha256 = cachedTemplateSha256
        self.pendingUpdateCelebration = pendingUpdateCelebration
        self.skippedLauncherVersion = skippedLauncherVersion
        self.pendingLayoutTransition = pendingLayoutTransition
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exeSha256 = try c.decodeIfPresent([String: String].self, forKey: .exeSha256) ?? [:]
        lastUpdated = try c.decodeIfPresent([String: String].self, forKey: .lastUpdated) ?? [:]
        installedTemplateSha256 = try c.decodeIfPresent([String: String].self, forKey: .installedTemplateSha256) ?? [:]
        installedTemplateVersion = try c.decodeIfPresent([String: String].self, forKey: .installedTemplateVersion) ?? [:]
        installedTemplateBuildDate = try c.decodeIfPresent([String: String].self, forKey: .installedTemplateBuildDate) ?? [:]
        cachedTemplateVersion = try c.decodeIfPresent(String.self, forKey: .cachedTemplateVersion)
        cachedTemplateBuildDate = try c.decodeIfPresent(String.self, forKey: .cachedTemplateBuildDate)
        cachedTemplateSha256 = try c.decodeIfPresent(String.self, forKey: .cachedTemplateSha256)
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

struct BarbelModsFileEntry: Codable {
    let path: String
    let sha256: String
    let size: Int64
    let url: String
}

struct BarbelModsManifestJSON: Codable {
    let version: String
    let tag: String?
    let wikiGenerated: String?
    let fileCount: Int?
    let totalSize: Int64?
    let files: [BarbelModsFileEntry]
}

struct BarbelModsLocalState: Codable {
    var version: String
    var tag: String?
    var wikiGenerated: String?
    var updatedAt: String
    var managedPaths: [String]
}

// MARK: - Stan runtime serwerow i paczki Range

struct ServerRuntimeState {
    var localVersion: String = "brak"
    var lastUpdatedText: String = "—"
    var remoteConfig: OTClientConfigJSON? = nil
    var remoteManifest: FileManifestJSON? = nil
    var hasAppBundle: Bool = false
    var hasClientFiles: Bool = false
    var deltaFilesCount: Int = 0
    var deltaDownloadBytes: Int64 = 0
    var officialDeltaFilesCount: Int = 0
    var officialDeltaDownloadBytes: Int64 = 0
    var barbelModsDeltaFilesCount: Int = 0
    var barbelModsDeltaDownloadBytes: Int64 = 0
    var barbelModsStaleCount: Int = 0
    var barbelModsInstalledVersion: String? = nil
    var barbelModsRemoteVersion: String? = nil
    var barbelModsWikiDate: String? = nil
    var barbelModsError: String? = nil
    var cppExeChangedWarning: Bool = false
    var isChecking: Bool = false
    var errorText: String? = nil
    var onlinePlayers: Int? = nil

    var needsUpdate: Bool {
        if !hasClientFiles { return true }
        if let r = remoteConfig, localVersion != r.version || deltaFilesCount > 0 {
            return true
        }
        if barbelModsDeltaFilesCount > 0 || barbelModsStaleCount > 0 {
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
