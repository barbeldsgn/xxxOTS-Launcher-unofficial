import Foundation

// MARK: - Strojenie i stale

let launcherAppVersion: String = {
    var raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.hasPrefix("v") || raw.hasPrefix("V") {
        raw.removeFirst()
        raw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return raw.isEmpty ? "0.0.0-dev" : raw
}()

enum Tuning {
    static let currentLauncherVersion: String = launcherAppVersion
    static let userAgent: String = "XXXOTS-Mac-Launcher/\(launcherAppVersion)"
    static let launcherManifestURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/launcher-manifest.json"
    static let launcherReleasesURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases"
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
    static let barbelModsManifestURL = "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json"
    static let barbelModsRepoURL = "https://github.com/barbeldsgn/xxxOTS-Client-unofficial"
    static let allowedBarbelModsURLPrefixes: [String] = [
        "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/",
        "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/"
    ]
    static let maxBarbelModsManifestBytes: Int64 = 2_097_152
    static let maxBarbelModsFileBytes: Int64 = 67_108_864
    static let maxLogLines = 250
    static let minRefreshDelay: TimeInterval = 0.55
    static let completedBannerDuration: TimeInterval = 2.15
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
