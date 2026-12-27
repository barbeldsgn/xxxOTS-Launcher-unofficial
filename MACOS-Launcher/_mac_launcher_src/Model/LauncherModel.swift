import Foundation
import AppKit
import Combine
import Darwin

// MARK: - Glowny kontroler launchera

final class LauncherModel: ObservableObject {
    let baseDir: String = Bundle.main.bundleURL.deletingLastPathComponent().path

    var templateCacheDirURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent(".mac_template_cache", isDirectory: true)
    }

    var cachedTemplateZipURL: URL {
        templateCacheDirURL.appendingPathComponent("OTClientTemplate.app.zip")
    }

    var baseDirTemplateZipURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("OTClientTemplate.app.zip")
    }

    var embeddedZipURL: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let z = res.appendingPathComponent("OTClientTemplate.app.zip")
        return FileManager.default.fileExists(atPath: z.path) ? z : nil
    }

    var embeddedAppURL: URL? {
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
    @Published var isBusy = false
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
    @Published var launcherUpdateRestartCountdown: Int = 0
    @Published var launcherUpdateError: String? = nil
    @Published var launcherUpdateDismissedVersion: String? = nil
    @Published var skippedLauncherVersion: String? = nil
    @Published var startupPhase: LauncherStartupPhase = .checking
    @Published var celebrationVersion: String = ""
    @Published var pendingLayoutTransition: String? = nil
    @Published var gameAppUpdateStage: GameAppUpdateStage = .idle
    @Published var gameAppUpdateProgress: Double = 0
    @Published var gameAppUpdateStatusText: String = ""
    @Published var gameAppUpdateBytesDone: Int64 = 0
    @Published var gameAppUpdateBytesTotal: Int64 = 0
    @Published var remoteGameAppManifest: MacClientManifestJSON? = nil
    @Published var hasRemoteGameAppUpdateAvailable: Bool = false
    @Published var localGameAppVersion: String? = nil
    @Published var localGameAppBuildDate: String? = nil
    @Published var showAccessibilityReminder: Bool = false
    @Published var accessibilityReminderApps: [String] = []
    @Published var changelogModalRequest: ChangelogModalRequest? = nil
    @Published var activeChangelogSource: ChangelogSource = .launcher
    @Published var changelogLoadState: ChangelogLoadState = .idle
    @Published var connectedScreens: [ConnectedDisplayInfo] = []

    let httpClient = RangeHTTPClient()
    let launchedFromGameExit: Bool = CommandLine.arguments.contains("--from-game-exit")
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
    private var busyProfileIdMirror: String? = nil

    let buildLock = NSRecursiveLock()
    private let metaLock = NSLock()
    let templateManifestLock = NSLock()
    var cachedRemoteTemplateManifest: MacClientManifestJSON? = nil
    let gameAppUpdateLock = NSLock()
    var isUpdatingGameApp = false
    var hasLoggedGameRelease404 = false
    var deferredGameAppManifest: MacClientManifestJSON? = nil
    let barbelModsManifestLock = NSLock()
    var cachedBarbelModsManifest: BarbelModsManifestJSON? = nil
    var cachedBarbelModsManifestAt: Date? = nil
    let launcherUpdateCheckLock = NSLock()
    var isCheckingLauncherUpdate = false
    let startupCheckLock = NSLock()
    var isRunningStartupCheck = false
    var hasStartedInitialServerRefresh = false
    let changelogCacheLock = NSLock()
    var changelogRawCache: [ChangelogSource: String] = [:]
    var changelogLoadGeneration: UInt64 = 0

    private let cancelLock = NSLock()
    private var cancelRequested = false

    private let processLock = NSLock()
    private var activeProcesses: [ObjectIdentifier: Process] = [:]

    let generationLock = NSLock()
    var refreshGeneration: [String: UInt64] = [:]

    var workspaceTokens: [NSObjectProtocol] = []
    private var screenParametersToken: NSObjectProtocol? = nil
    var runningFallbackTimer: Timer? = nil
    var offlineRetryTimer: Timer? = nil
    var pendingRunningWorkItem: DispatchWorkItem? = nil
    var previousTotalRunningCount: Int = 0

    var totalRunningClientCount: Int {
        profiles.reduce(0) { $0 + (runningCounts[$1.id] ?? 0) }
    }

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
        refreshConnectedScreens()
        setupScreenParametersObserver()
        refreshLocalGameAppVersionDisplay()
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

        if let skipped = initialMeta.skippedLauncherVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
           !skipped.isEmpty {
            if compareSemver(skipped, Tuning.currentLauncherVersion) <= 0 {
                updateMeta { $0.skippedLauncherVersion = nil }
                skippedLauncherVersion = nil
            } else {
                skippedLauncherVersion = skipped
            }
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
        httpClient.invalidate()
        runningFallbackTimer?.invalidate()
        offlineRetryTimer?.invalidate()
        pendingRunningWorkItem?.cancel()
        let wsnc = NSWorkspace.shared.notificationCenter
        for tok in workspaceTokens {
            wsnc.removeObserver(tok)
        }
        if let screenTok = screenParametersToken {
            NotificationCenter.default.removeObserver(screenTok)
        }
    }

    private func setupScreenParametersObserver() {
        screenParametersToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshConnectedScreens()
        }
    }

    func refreshConnectedScreens() {
        let buildList = { () -> [ConnectedDisplayInfo] in
            let screens = NSScreen.screens
            return screens.enumerated().map { idx, screen in
                let rawNum = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                let displayId = rawNum?.uint32Value ?? UInt32(idx + 1)
                let vis = screen.visibleFrame
                let name = WindowGeometryPresets.sanitizeMonitorName(screen.localizedName)
                return ConnectedDisplayInfo(
                    displayId: displayId,
                    index: idx,
                    localizedName: name.isEmpty ? "Monitor \(idx + 1)" : name,
                    visibleWidth: max(1, Int(floor(vis.size.width))),
                    visibleHeight: max(1, Int(floor(vis.size.height))),
                    backingScaleFactor: Double(screen.backingScaleFactor),
                    isPrimary: idx == 0
                )
            }
        }
        if Thread.isMainThread {
            let next = buildList()
            if connectedScreens != next {
                connectedScreens = next
            }
        } else {
            DispatchQueue.main.async {
                let next = buildList()
                if self.connectedScreens != next {
                    self.connectedScreens = next
                }
            }
        }
    }

    var knownPidCleanMode: [pid_t: Bool] = [:]

    func isBaseDirWritable() -> Bool {
        !baseDir.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: baseDir)
    }

    func currentOptions() -> AppPatchOptions {
        optionsLock.lock()
        defer { optionsLock.unlock() }
        return optionsMirror
    }

    func isBusyNow() -> Bool {
        busyLock.lock()
        defer { busyLock.unlock() }
        return isBusyMirror
    }

    /// Atomowo rezerwuje stan zajętości (bez wyścigu między wątkami roboczymi a głównym).
    func tryAcquireBusy(profileId: String? = nil) -> Bool {
        busyLock.lock()
        if isBusyMirror {
            busyLock.unlock()
            return false
        }
        isBusyMirror = true
        busyProfileIdMirror = profileId
        busyLock.unlock()

        let apply = {
            self.busyLock.lock()
            let currentBusy = self.isBusyMirror
            let currentProfile = self.busyProfileIdMirror
            self.busyLock.unlock()
            self.isBusy = currentBusy
            self.activeBusyProfileId = currentBusy ? currentProfile : nil
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
        return true
    }

    func releaseBusy() {
        busyLock.lock()
        isBusyMirror = false
        busyProfileIdMirror = nil
        busyLock.unlock()

        let apply = {
            self.busyLock.lock()
            let currentBusy = self.isBusyMirror
            let currentProfile = self.busyProfileIdMirror
            self.busyLock.unlock()
            self.isBusy = currentBusy
            self.activeBusyProfileId = currentBusy ? currentProfile : nil
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    func sanitizeFolderName(_ raw: String?, fallback: String) -> String {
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

    private var optionsMetaURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_mac_options.json")
    }

    private var localProtectionURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("protection_rules.local.json")
    }

    func currentLocalProtection() -> ProtectionRuleSet {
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
                // Migracja ze starszej wersji schematu (np. v1/v2/v3) do v4 z dopisaniem brakujących reguł i usunięciem legacy
                let migrated = loaded.mergingMissingDefaults()
                saveLocalProtectionRules(migrated, silent: true)
            } else {
                let hasLegacy = (loaded.doNotModify + loaded.doNotDelete).contains { ProtectionRuleSet.isLegacyBarbelPattern($0) }
                if hasLegacy {
                    saveLocalProtectionRules(loaded, silent: true)
                } else {
                    localProtection = loaded
                }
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
            if !norm.isEmpty && !ProtectionRuleSet.isLegacyBarbelPattern(norm) && seenMod.insert(norm.lowercased()).inserted {
                clean.doNotModify.append(norm)
            }
        }
        var seenDel = Set<String>()
        for r in rules.doNotDelete {
            let norm = normalizeProtectionPattern(r)
            let key = norm.lowercased()
            if !norm.isEmpty && !ProtectionRuleSet.isLegacyBarbelPattern(norm) && !seenMod.contains(key) && seenDel.insert(key).inserted {
                clean.doNotDelete.append(norm)
            }
        }
        if Thread.isMainThread {
            localProtection = clean
        } else {
            protectionLock.lock()
            protectionMirror = clean
            protectionLock.unlock()
            DispatchQueue.main.async {
                self.localProtection = clean
            }
        }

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

    func postMacOptionsChangedDarwinNotification() {
        let name = CFNotificationName(rawValue: Tuning.macOptionsChangedNotification as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            name,
            nil,
            nil,
            true
        )
        log("Live-Reload: wysłano Darwin Notification (\(Tuning.macOptionsChangedNotification)).")
    }

    func postMacWindowGeometryApplyDarwinNotification() {
        let name = CFNotificationName(rawValue: Tuning.macWindowGeometryApplyNotification as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            name,
            nil,
            nil,
            true
        )
        log("Okno gry: wysłano Darwin Notification (\(Tuning.macWindowGeometryApplyNotification)) do otwartych okien.")
    }

    func openAccessibilitySettings() {
        if let url = URL(string: Tuning.accessibilitySettingsURL) {
            NSWorkspace.shared.open(url)
        }
    }

    func dismissAccessibilityReminder() {
        DispatchQueue.main.async {
            self.showAccessibilityReminder = false
            self.accessibilityReminderApps = []
        }
    }

    func markAccessibilityReminderNeeded(for appNames: [String]) {
        var uniqueNames: [String] = []
        for raw in appNames where !raw.isEmpty && !uniqueNames.contains(raw) {
            uniqueNames.append(raw)
        }
        let label = uniqueNames.isEmpty ? "klienta gry (.app)" : uniqueNames.joined(separator: ", ")
        log("WAŻNE (Dostępność): Podmieniono \(label) — zmienił się podpis ad-hoc (CDHash). Jeśli używasz blokady Ctrl+Strzałki w trybie CGEventTap, odznacz i zaznacz ponownie grę w: Ustawienia systemowe → Prywatność i ochrona → Dostępność.")
        DispatchQueue.main.async {
            var merged = self.accessibilityReminderApps
            for name in uniqueNames where !merged.contains(name) {
                merged.append(name)
            }
            self.accessibilityReminderApps = merged
            self.showAccessibilityReminder = true
        }
    }

    func applyAndSaveAppOptions(_ nextOptions: AppPatchOptions) {
        let prevSingle = appOptions.singleServerMode
        let prevDefault = appOptions.defaultServerId
        let prevAutoGameApp = appOptions.autoUpdateGameApp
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
        if prevAutoGameApp != nextOptions.autoUpdateGameApp {
            refreshAll(includeLauncherUpdate: false)
        }
    }

    func saveAndApplyAppOptions() {
        let optsSnapshot = appOptions
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(optsSnapshot)
            try data.write(to: optionsMetaURL, options: .atomic)
            log("Zapisano ustawienia (mysz=\(optsSnapshot.fixMouseScaling ? "ON" : "OFF"), MC/XLog=\(optsSnapshot.customMcForceExit ? "ON" : "OFF"), dynTitle=\(optsSnapshot.dynamicWindowTitle ? "ON" : "OFF"), Ctrl↔Cmd=\(optsSnapshot.swapCtrlCmd ? "ON" : "OFF"), rotCtrl=\(optsSnapshot.rotateCtrlOnly ? "ON" : "OFF"), sepHK=\(optsSnapshot.separateHotkeyMods ? "ON" : "OFF"), ⌘Text=\(optsSnapshot.keepCmdTextShortcuts ? "ON" : "OFF"), ⌃Text=\(optsSnapshot.allowCtrlTextShortcuts ? "ON" : "OFF"), Ctrl+Strzałki=\(optsSnapshot.blockCtrlArrows ? "ON" : "OFF"), okno=\(optsSnapshot.windowResolutionPreset)/\(optsSnapshot.windowMonitorMode)/\(optsSnapshot.windowPositionMode), preload=\(optsSnapshot.preloadMapSprites)/\(optsSnapshot.preloadRamLimitGb)GB/mcRed=\(optsSnapshot.preloadMcReduceRam ? "\(optsSnapshot.preloadMcRamLimitGb)GB" : "OFF"), autoClose=\(optsSnapshot.autoCloseOnPlay ? "ON" : "OFF"), relaunch=\(optsSnapshot.relaunchOnClientsClosed ? "ON" : "OFF"), reactivate=\(optsSnapshot.reactivateOnClientsClosed ? "ON" : "OFF"), autoUpd=\(optsSnapshot.autoCheckLauncherUpdates ? "ON" : "OFF"), autoInstallUpd=\(optsSnapshot.autoInstallLauncherUpdates ? "ON" : "OFF"), autoGameApp=\(optsSnapshot.autoUpdateGameApp ? "ON" : "OFF"), barbelLong=\(optsSnapshot.enableBarbelModsLong ? "ON" : "OFF"), barbelUltra=\(optsSnapshot.enableBarbelModsUltra ? "ON" : "OFF"), def=\(optsSnapshot.defaultServerId), single=\(optsSnapshot.singleServerMode ? "ON" : "OFF"))")
        } catch {
            log("BŁĄD zapisu launcher_mac_options.json: \(error.localizedDescription)")
        }

        if !optsSnapshot.autoCheckLauncherUpdates && !isApplyingLauncherUpdate {
            availableLauncherUpdate = nil
            launcherUpdateError = nil
        }

        if !optsSnapshot.autoUpdateGameApp {
            gameAppUpdateLock.lock()
            deferredGameAppManifest = nil
            gameAppUpdateLock.unlock()
            invalidateRemoteGameAppManifestCache()
            remoteGameAppManifest = nil
            hasRemoteGameAppUpdateAvailable = false
            if !gameAppUpdateStage.isActive {
                gameAppUpdateStage = .idle
                gameAppUpdateStatusText = ""
            }
            for p in profiles {
                if var st = states[p.id], st.gameAppNeedsUpdate {
                    st.deltaDownloadBytes = max(0, st.deltaDownloadBytes - st.gameAppDeltaDownloadBytes)
                    st.deltaFilesCount = max(0, st.deltaFilesCount - 1)
                    st.gameAppHasRemoteUpdate = true
                    st.gameAppNeedsUpdate = false
                    st.gameAppDeltaDownloadBytes = 0
                    states[p.id] = st
                }
            }
        } else {
            refreshRemoteGameAppUpdateAvailability()
        }

        for p in profiles {
            writeRuntimeOptionsConfig(for: p)
        }
        postMacOptionsChangedDarwinNotification()
    }

    func writeRuntimeOptionsConfig(for p: ServerProfile) {
        let dir = folderURL(for: p)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        let opts = currentOptions()
        let res = WindowGeometryPresets.normalizeResolution(opts.windowResolutionPreset)
        let monMode = WindowGeometryPresets.normalizeMonitorMode(opts.windowMonitorMode)
        let monId: UInt32 = (monMode == "display") ? opts.windowMonitorId : 0
        let monName: String = (monMode == "display") ? WindowGeometryPresets.sanitizeMonitorName(opts.windowMonitorName) : ""
        let posMode = WindowGeometryPresets.normalizePosition(opts.windowPositionMode)
        let posMulti = 1
        let preloadMode = MapPreloadPresets.normalizeMode(opts.preloadMapSprites)
        let preloadMainGb = MapPreloadPresets.normalizeMainRamGb(opts.preloadRamLimitGb)
        let preloadMcReduce = opts.preloadMcReduceRam ? 1 : 0
        let preloadMcGb = MapPreloadPresets.normalizeMcRamGb(opts.preloadMcRamLimitGb, mainLimitGb: preloadMainGb)
        let cfg = """
fix_mouse_scaling=\(opts.fixMouseScaling ? 1 : 0)
custom_mc_force_exit=\(opts.customMcForceExit ? 1 : 0)
dynamic_window_title=\(opts.dynamicWindowTitle ? 1 : 0)
swap_ctrl_cmd=\(opts.swapCtrlCmd ? 1 : 0)
rotate_ctrl_only=\(opts.rotateCtrlOnly ? 1 : 0)
separate_hotkey_mods=\(opts.separateHotkeyMods ? 1 : 0)
keep_cmd_text_shortcuts=\(opts.keepCmdTextShortcuts ? 1 : 0)
allow_ctrl_text_shortcuts=\(opts.allowCtrlTextShortcuts ? 1 : 0)
block_ctrl_arrows=\(opts.blockCtrlArrows ? 1 : 0)
window_resolution=\(res)
window_monitor_mode=\(monMode)
window_monitor_id=\(monId)
window_monitor_name=\(monName)
window_position=\(posMode)
window_position_multi_monitor=\(posMulti)
preload_map_sprites=\(preloadMode)
preload_ram_limit_gb=\(preloadMainGb)
preload_mc_reduce_ram=\(preloadMcReduce)
preload_mc_ram_limit_gb=\(preloadMcGb)
"""
        do {
            try cfg.write(to: dir.appendingPathComponent("mac_options.cfg"), atomically: true, encoding: .utf8)
        } catch {
            log("BŁĄD zapisu mac_options.cfg (\(p.title)): \(error.localizedDescription)")
        }
    }

    func log(_ msg: String) {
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

    func isCancelled() -> Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return cancelRequested
    }

    func resetCancelState() {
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
        let procs = Array(activeProcesses.values)
        processLock.unlock()
        for proc in procs where proc.isRunning {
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

    func appURL(for p: ServerProfile) -> URL {
        folderURL(for: p).appendingPathComponent(p.appName)
    }

    func stateFileURL(for p: ServerProfile) -> URL {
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

    func readMacMeta() -> MacMetaJSON {
        metaLock.lock()
        defer { metaLock.unlock() }
        return loadMacMetaUnlocked()
    }

    func updateMeta(_ block: (inout MacMetaJSON) -> Void) {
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

    func loadLocalState(for p: ServerProfile) -> (version: String, updatedAt: String) {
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

    func saveLocalVersion(_ version: String, for p: ServerProfile) {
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

    func appendUpdateLog(_ entry: String) {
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
    func runShell(_ args: [String], timeout: TimeInterval = Tuning.defaultShellTimeout) -> (Int32, String) {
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

        let taskId = ObjectIdentifier(task)
        processLock.lock()
        if isCancelled() {
            processLock.unlock()
            return (-3, "Anulowano")
        }
        do {
            try task.run()
            activeProcesses[taskId] = task
            processLock.unlock()
        } catch {
            processLock.unlock()
            return (-1, error.localizedDescription)
        }

        defer {
            processLock.lock()
            activeProcesses.removeValue(forKey: taskId)
            processLock.unlock()
        }

        try? writeHandle.close()

        let outputLock = NSLock()
        var outputData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = (try? readHandle.readToEnd()) ?? Data()
            outputLock.lock()
            outputData = data
            outputLock.unlock()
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

        let readResult = readGroup.wait(timeout: .now() + 5.0)
        if readResult == .timedOut {
            return (task.terminationStatus, "")
        }
        outputLock.lock()
        let finalData = outputData
        outputLock.unlock()
        return (task.terminationStatus, String(data: finalData, encoding: .utf8) ?? "")
    }
}
