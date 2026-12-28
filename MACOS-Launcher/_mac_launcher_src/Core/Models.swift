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

enum LauncherUpdateStage {
    case idle
    case downloading
    case verifying
    case installing
    case completed

    var label: String {
        switch self {
        case .idle: return ""
        case .downloading: return "Pobieranie zmian..."
        case .verifying: return "Weryfikacja SHA-256..."
        case .installing: return "Instalowanie..."
        case .completed: return "ZAKTUALIZOWANO"
        }
    }

    var isPastDownload: Bool {
        self == .verifying || self == .installing
    }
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

struct ConnectedDisplayInfo: Identifiable, Equatable {
    let displayId: UInt32
    let index: Int
    let localizedName: String
    let visibleWidth: Int
    let visibleHeight: Int
    let backingScaleFactor: Double
    let isPrimary: Bool

    var id: UInt32 { displayId }

    var menuTitle: String {
        let baseName = localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let namePart = baseName.isEmpty ? "Ekran \(index + 1)" : baseName
        let primaryTag = isPrimary ? " • główny" : ""
        return "Monitor \(index + 1) — \(namePart) (\(visibleWidth)×\(visibleHeight) pt\(primaryTag))"
    }
}

enum WindowGeometryPresets {
    struct ResolutionOption: Identifiable, Equatable {
        let id: String
        let label: String
        let width: Int?
        let height: Int?
    }

    struct PositionOption: Identifiable, Equatable {
        let id: String
        let label: String
        let shortHint: String
    }

    static let resolutions: [ResolutionOption] = [
        ResolutionOption(id: "auto", label: "Auto (dopasuj do ekranu)", width: nil, height: nil),
        ResolutionOption(id: "1280x720", label: "1280 × 720 (HD)", width: 1280, height: 720),
        ResolutionOption(id: "1600x900", label: "1600 × 900", width: 1600, height: 900),
        ResolutionOption(id: "1920x1080", label: "1920 × 1080 (Full HD)", width: 1920, height: 1080),
        ResolutionOption(id: "2560x1440", label: "2560 × 1440 (QHD / 2K)", width: 2560, height: 1440),
        ResolutionOption(id: "3840x2160", label: "3840 × 2160 (4K UHD)", width: 3840, height: 2160)
    ]

    static let positions: [PositionOption] = [
        PositionOption(id: "auto", label: "Auto", shortHint: "Zapamiętuje ostatnią pozycję i rozmiar okna przed zamknięciem."),
        PositionOption(id: "left", label: "Lewa", shortHint: "Ustawia okno przy lewej krawędzi wybranego ekranu."),
        PositionOption(id: "center", label: "Środek", shortHint: "Wyśrodkowuje okno w obszarze roboczym wybranego ekranu."),
        PositionOption(id: "right", label: "Prawa", shortHint: "Ustawia okno przy prawej krawędzi wybranego ekranu.")
    ]

    static func normalizeResolution(_ raw: String?) -> String {
        let val = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if resolutions.contains(where: { $0.id == val }) {
            return val
        }
        return "auto"
    }

    static func normalizeMonitorMode(_ raw: String?) -> String {
        let val = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch val {
        case "auto", "primary", "mouse", "display":
            return val
        default:
            return "auto"
        }
    }

    static func normalizePosition(_ raw: String?) -> String {
        let val = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch val {
        case "auto", "left", "center", "right":
            return val
        default:
            return "auto"
        }
    }

    static func sanitizeMonitorName(_ raw: String?) -> String {
        guard let raw = raw else { return "" }
        let cleaned = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(128))
    }

    static func dimensions(for presetId: String) -> (width: Int, height: Int)? {
        guard let opt = resolutions.first(where: { $0.id == presetId }),
              let w = opt.width, let h = opt.height else {
            return nil
        }
        return (w, h)
    }
}

enum MapPreloadPresets {
    struct ModeOption: Identifiable, Equatable {
        let id: String
        let label: String
    }

    static let modes: [ModeOption] = [
        ModeOption(id: "auto", label: "Auto"),
        ModeOption(id: "on", label: "Włączony"),
        ModeOption(id: "off", label: "Wyłączony")
    ]

    static let mainRamOptionsGb: [Int] = [2, 3, 4, 6, 8, 10, 12]
    static let mcRamOptionsGb: [Int] = [0, 1, 2, 3, 4, 6]

    static func systemPhysicalRamGb() -> Int {
        let bytes = ProcessInfo.processInfo.physicalMemory
        return max(1, Int(bytes / (1024 * 1024 * 1024)))
    }

    static func normalizeMode(_ raw: String?) -> String {
        let val = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch val {
        case "auto", "on", "off":
            return val
        case "1", "true":
            return "on"
        case "0", "false":
            return "off"
        default:
            return "auto"
        }
    }

    static func normalizeMainRamGb(_ raw: Int?) -> Int {
        guard let raw = raw else { return 6 }
        if mainRamOptionsGb.contains(raw) { return raw }
        let clamped = max(2, min(12, raw))
        return mainRamOptionsGb.min(by: { abs($0 - clamped) < abs($1 - clamped) }) ?? 6
    }

    static func normalizeMcRamGb(_ raw: Int?, mainLimitGb: Int) -> Int {
        let safeMain = normalizeMainRamGb(mainLimitGb)
        let allowed = mcRamOptionsGb.filter { $0 <= safeMain }
        guard let raw = raw else {
            return allowed.contains(3) ? 3 : (allowed.last ?? 0)
        }
        let clamped = max(0, min(safeMain, raw))
        if allowed.contains(clamped) { return clamped }
        return allowed.min(by: { abs($0 - clamped) < abs($1 - clamped) }) ?? 0
    }

    static func mainRamLabel(for gb: Int) -> String {
        return gb == 6 ? "6 GB (Zalecane)" : "\(gb) GB"
    }

    static func mcRamLabel(for gb: Int) -> String {
        if gb == 0 { return "Wyłącz preload (0 GB)" }
        if gb == 3 { return "3 GB (Zalecane)" }
        return "\(gb) GB"
    }
}

enum BackgroundFpsPresets {
    static let options: [Int] = [0, 60, 30]

    static func normalize(_ raw: Int?) -> Int {
        guard let raw = raw, options.contains(raw) else { return 0 }
        return raw
    }

    static func label(for fps: Int) -> String {
        return fps == 0 ? "Bez limitu" : "\(fps) FPS"
    }
}

struct AppPatchOptions: Codable, Equatable {
    var fixMouseScaling: Bool = true
    var customMcForceExit: Bool = true
    var dynamicWindowTitle: Bool = true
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
    var autoInstallLauncherUpdates: Bool = false
    var autoUpdateGameApp: Bool = true
    var enableBarbelModsLong: Bool = true
    var enableBarbelModsUltra: Bool = false
    var defaultServerId: String = "long"
    var singleServerMode: Bool = false
    var windowResolutionPreset: String = "auto"
    var windowMonitorMode: String = "auto"
    var windowMonitorId: UInt32 = 0
    var windowMonitorName: String = ""
    var windowPositionMode: String = "auto"
    var windowPositionMultiMonitor: Bool = true
    var preloadMapSprites: String = "auto"
    var preloadRamLimitGb: Int = 6
    var preloadMcReduceRam: Bool = true
    var preloadMcRamLimitGb: Int = 3
    var backgroundFpsLimit: Int = 0

    func isBarbelModsEnabled(for serverId: String) -> Bool {
        return (serverId == "ultra") ? enableBarbelModsUltra : enableBarbelModsLong
    }

    var anyBarbelModsEnabled: Bool {
        return enableBarbelModsLong || enableBarbelModsUltra
    }

    func hasSameWindowGeometry(as other: AppPatchOptions) -> Bool {
        return windowResolutionPreset == other.windowResolutionPreset
            && windowMonitorMode == other.windowMonitorMode
            && windowMonitorId == other.windowMonitorId
            && windowMonitorName == other.windowMonitorName
            && windowPositionMode == other.windowPositionMode
    }

    enum CodingKeys: String, CodingKey {
        case fixMouseScaling, customMcForceExit, dynamicWindowTitle, swapCtrlCmd, rotateCtrlOnly, separateHotkeyMods, keepCmdTextShortcuts, allowCtrlTextShortcuts, blockCtrlArrows, autoCloseOnPlay, reactivateOnClientsClosed, relaunchOnClientsClosed, enableAnimations, autoCheckLauncherUpdates, autoInstallLauncherUpdates, autoUpdateGameApp, enableBarbelModsLong, enableBarbelModsUltra, defaultServerId, singleServerMode
        case windowResolutionPreset, windowMonitorMode, windowMonitorId, windowMonitorName, windowPositionMode, windowPositionMultiMonitor
        case preloadMapSprites, preloadRamLimitGb, preloadMcReduceRam, preloadMcRamLimitGb, backgroundFpsLimit
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case enableBarbelMods
    }

    init(
        fixMouseScaling: Bool = true,
        customMcForceExit: Bool = true,
        dynamicWindowTitle: Bool = true,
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
        autoInstallLauncherUpdates: Bool = false,
        autoUpdateGameApp: Bool = true,
        enableBarbelModsLong: Bool = true,
        enableBarbelModsUltra: Bool = false,
        defaultServerId: String = "long",
        singleServerMode: Bool = false,
        windowResolutionPreset: String = "auto",
        windowMonitorMode: String = "auto",
        windowMonitorId: UInt32 = 0,
        windowMonitorName: String = "",
        windowPositionMode: String = "auto",
        windowPositionMultiMonitor: Bool = true,
        preloadMapSprites: String = "auto",
        preloadRamLimitGb: Int = 6,
        preloadMcReduceRam: Bool = true,
        preloadMcRamLimitGb: Int = 3,
        backgroundFpsLimit: Int = 0
    ) {
        self.fixMouseScaling = fixMouseScaling
        self.customMcForceExit = customMcForceExit
        self.dynamicWindowTitle = dynamicWindowTitle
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
        self.autoInstallLauncherUpdates = autoInstallLauncherUpdates
        self.autoUpdateGameApp = autoUpdateGameApp
        self.enableBarbelModsLong = enableBarbelModsLong
        self.enableBarbelModsUltra = enableBarbelModsUltra
        self.defaultServerId = (defaultServerId == "ultra") ? "ultra" : "long"
        self.singleServerMode = singleServerMode
        self.windowResolutionPreset = WindowGeometryPresets.normalizeResolution(windowResolutionPreset)
        self.windowMonitorMode = WindowGeometryPresets.normalizeMonitorMode(windowMonitorMode)
        self.windowMonitorId = (self.windowMonitorMode == "display") ? windowMonitorId : 0
        self.windowMonitorName = (self.windowMonitorMode == "display") ? WindowGeometryPresets.sanitizeMonitorName(windowMonitorName) : ""
        self.windowPositionMode = WindowGeometryPresets.normalizePosition(windowPositionMode)
        self.windowPositionMultiMonitor = windowPositionMultiMonitor
        self.preloadMapSprites = MapPreloadPresets.normalizeMode(preloadMapSprites)
        let normMainRam = MapPreloadPresets.normalizeMainRamGb(preloadRamLimitGb)
        self.preloadRamLimitGb = normMainRam
        self.preloadMcReduceRam = preloadMcReduceRam
        self.preloadMcRamLimitGb = MapPreloadPresets.normalizeMcRamGb(preloadMcRamLimitGb, mainLimitGb: normMainRam)
        self.backgroundFpsLimit = BackgroundFpsPresets.normalize(backgroundFpsLimit)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        fixMouseScaling = try c.decodeIfPresent(Bool.self, forKey: .fixMouseScaling) ?? true
        customMcForceExit = try c.decodeIfPresent(Bool.self, forKey: .customMcForceExit) ?? true
        dynamicWindowTitle = try c.decodeIfPresent(Bool.self, forKey: .dynamicWindowTitle) ?? true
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
        autoInstallLauncherUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoInstallLauncherUpdates) ?? false
        autoUpdateGameApp = try c.decodeIfPresent(Bool.self, forKey: .autoUpdateGameApp) ?? true
        let legacyBarbel = try legacy.decodeIfPresent(Bool.self, forKey: .enableBarbelMods)
        enableBarbelModsLong = try c.decodeIfPresent(Bool.self, forKey: .enableBarbelModsLong) ?? legacyBarbel ?? true
        enableBarbelModsUltra = try c.decodeIfPresent(Bool.self, forKey: .enableBarbelModsUltra) ?? false
        let rawDef = try c.decodeIfPresent(String.self, forKey: .defaultServerId) ?? "long"
        defaultServerId = (rawDef == "ultra") ? "ultra" : "long"
        singleServerMode = try c.decodeIfPresent(Bool.self, forKey: .singleServerMode) ?? false
        windowResolutionPreset = WindowGeometryPresets.normalizeResolution(
            try c.decodeIfPresent(String.self, forKey: .windowResolutionPreset)
        )
        windowMonitorMode = WindowGeometryPresets.normalizeMonitorMode(
            try c.decodeIfPresent(String.self, forKey: .windowMonitorMode)
        )
        let rawMonId = try c.decodeIfPresent(UInt32.self, forKey: .windowMonitorId) ?? 0
        windowMonitorId = (windowMonitorMode == "display") ? rawMonId : 0
        let rawMonName = try c.decodeIfPresent(String.self, forKey: .windowMonitorName)
        windowMonitorName = (windowMonitorMode == "display") ? WindowGeometryPresets.sanitizeMonitorName(rawMonName) : ""
        windowPositionMode = WindowGeometryPresets.normalizePosition(
            try c.decodeIfPresent(String.self, forKey: .windowPositionMode)
        )
        _ = try c.decodeIfPresent(Bool.self, forKey: .windowPositionMultiMonitor)
        windowPositionMultiMonitor = true
        preloadMapSprites = MapPreloadPresets.normalizeMode(
            try c.decodeIfPresent(String.self, forKey: .preloadMapSprites)
        )
        let normMainRam = MapPreloadPresets.normalizeMainRamGb(
            try c.decodeIfPresent(Int.self, forKey: .preloadRamLimitGb)
        )
        preloadRamLimitGb = normMainRam
        preloadMcReduceRam = try c.decodeIfPresent(Bool.self, forKey: .preloadMcReduceRam) ?? true
        preloadMcRamLimitGb = MapPreloadPresets.normalizeMcRamGb(
            try c.decodeIfPresent(Int.self, forKey: .preloadMcRamLimitGb),
            mainLimitGb: normMainRam
        )
        backgroundFpsLimit = BackgroundFpsPresets.normalize(
            try c.decodeIfPresent(Int.self, forKey: .backgroundFpsLimit)
        )
    }
}

// MARK: - Metadane, logi i profile serwerow

struct MacMetaJSON: Codable {
    var exeSha256: [String: String] = [:]
    var lastUpdated: [String: String] = [:]
    var installedTemplateSha256: [String: String] = [:]
    var installedTemplateVersion: [String: String] = [:]
    var installedTemplateBuildDate: [String: String] = [:]
    var installedTemplateUpdatedAt: [String: String] = [:]
    var cachedTemplateVersion: String? = nil
    var cachedTemplateBuildDate: String? = nil
    var cachedTemplateSha256: String? = nil
    var pendingUpdateCelebration: PendingUpdateCelebration? = nil
    var skippedLauncherVersion: String? = nil
    var pendingLayoutTransition: String? = nil
    var failedAutoInstallVersion: String? = nil

    enum CodingKeys: String, CodingKey {
        case exeSha256
        case lastUpdated
        case installedTemplateSha256
        case installedTemplateVersion
        case installedTemplateBuildDate
        case installedTemplateUpdatedAt
        case cachedTemplateVersion
        case cachedTemplateBuildDate
        case cachedTemplateSha256
        case pendingUpdateCelebration
        case skippedLauncherVersion
        case pendingLayoutTransition
        case failedAutoInstallVersion
    }

    init(
        exeSha256: [String: String] = [:],
        lastUpdated: [String: String] = [:],
        installedTemplateSha256: [String: String] = [:],
        installedTemplateVersion: [String: String] = [:],
        installedTemplateBuildDate: [String: String] = [:],
        installedTemplateUpdatedAt: [String: String] = [:],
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
        self.installedTemplateUpdatedAt = installedTemplateUpdatedAt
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
        installedTemplateUpdatedAt = try c.decodeIfPresent([String: String].self, forKey: .installedTemplateUpdatedAt) ?? [:]
        cachedTemplateVersion = try c.decodeIfPresent(String.self, forKey: .cachedTemplateVersion)
        cachedTemplateBuildDate = try c.decodeIfPresent(String.self, forKey: .cachedTemplateBuildDate)
        cachedTemplateSha256 = try c.decodeIfPresent(String.self, forKey: .cachedTemplateSha256)
        pendingUpdateCelebration = try c.decodeIfPresent(PendingUpdateCelebration.self, forKey: .pendingUpdateCelebration)
        skippedLauncherVersion = try c.decodeIfPresent(String.self, forKey: .skippedLauncherVersion)
        pendingLayoutTransition = try c.decodeIfPresent(String.self, forKey: .pendingLayoutTransition)
        failedAutoInstallVersion = try c.decodeIfPresent(String.self, forKey: .failedAutoInstallVersion)
    }
}

struct UserNotice: Equatable {
    let title: String
    let message: String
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
    /// SHA-256 plików z `barbel_wiki/custom/` z chwili instalacji (rozpoznawanie zmian gracza).
    var managedHashes: [String: String]? = nil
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
    var barbelModsLastUpdatedText: String = "—"
    var barbelModsHasFiles: Bool = false
    var barbelModsRemoteVersion: String? = nil
    var barbelModsWikiDate: String? = nil
    var barbelModsError: String? = nil
    var gameAppNeedsUpdate: Bool = false
    var gameAppHasRemoteUpdate: Bool = false
    var gameAppDeltaDownloadBytes: Int64 = 0
    var gameAppInstalledVersion: String? = nil
    var gameAppLastUpdatedText: String = "—"
    var gameAppRemoteVersion: String? = nil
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
        if gameAppNeedsUpdate {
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
