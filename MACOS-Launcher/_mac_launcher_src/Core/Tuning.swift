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
    static let allowedLauncherUpdateURLPrefixes: [String] = [
        "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/download/"
    ]
    /// Powód nieudanej podmiany launchera, zapisywany przez skrypt i pokazywany po starcie.
    static let selfUpdateErrorFileName = "launcher_update_error.txt"
    static let maxLauncherManifestBytes: Int64 = 1_048_576
    static let maxLauncherZipBytes: Int64 = 536_870_912
    static let startupCheckTimeout: TimeInterval = 5.0
    static let terminationWaitLimit: TimeInterval = 20.0
    static let offlineRetryInterval: TimeInterval = 4.0
    static let celebrationDuration: TimeInterval = 1.65
    static let minSelfUpdateStageDuration: TimeInterval = 0.35
    static let minGameAppUpdateStageDuration: TimeInterval = 0.25
    /// Stały, płaski tag Pre-release dla silnika macOS (`game.app` + `mac_client.json`).
    static let gameReleaseTag = "game-release"
    /// Domyślny URL manifestu silnika macOS z kanału `game-release`.
    static let macClientManifestURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/download/game-release/mac_client.json"
    /// Opcjonalna zmienna środowiskowa nadpisująca URL `mac_client.json` (np. do lokalnych testów na `http://127.0.0.1:8080/mac_client.json`).
    static let macClientManifestEnvVar = "XXXOTS_MAC_CLIENT_JSON_URL"
    /// Nazwa Darwin Notification dla natychmiastowego Live-Reload opcji `mac_options.cfg` w działającym `game.app`.
    static let macOptionsChangedNotification = "com.xxxots.launcher.macOptionsChanged"
    /// Nazwa Darwin Notification dla przycisku „Wymuś na otwartych oknach” (rozmiar, pozycja i monitor okna gry).
    static let macWindowGeometryApplyNotification = "com.xxxots.launcher.macWindowGeometryApply"
    /// Bezpośredni link do panelu Ustawienia systemowe → Prywatność i ochrona → Dostępność.
    static let accessibilitySettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"

    static var isUsingMacClientManifestOverride: Bool {
        guard let raw = ProcessInfo.processInfo.environment[macClientManifestEnvVar]?
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !raw.isEmpty
    }

    static var activeMacClientManifestURL: String {
        if let override = ProcessInfo.processInfo.environment[macClientManifestEnvVar]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return override
        }
        return macClientManifestURL
    }

    static func isLoopbackHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    static let emptySHA256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    static let barbelModsManifestURL = "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json"
    static let barbelModsRepoURL = "https://github.com/barbeldsgn/xxxOTS-Client-unofficial"
    static let launcherChangelogRawURL = "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md"
    static let launcherChangelogWebURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/blob/main/CHANGELOG.md"
    static let barbelModsChangelogRawURL = "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/main/CHANGELOG.md"
    static let barbelModsChangelogWebURL = "https://github.com/barbeldsgn/xxxOTS-Client-unofficial/blob/main/CHANGELOG.md"
    static let gameEngineChangelogRawURL = "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md"
    static let gameEngineChangelogWebURL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/blob/main/CHANGELOG.md"
    static let allowedChangelogURLPrefixes: [String] = [
        "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/",
        "https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/"
    ]
    static let maxChangelogBytes: Int64 = 524_288
    static let maxOnlineStatusBytes: Int64 = 524_288
    static let changelogTimeout: TimeInterval = 8.0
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
