import Foundation
import AppKit
import Darwin

extension LauncherModel {
    // MARK: - Obserwatory procesow i okna klienta

    func setupRunningObservers() {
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

    func updateRunningCounts(notifyOnAllClosed: Bool = true) {
        var total = 0
        var ownTotal = 0
        var activePids = Set<pid_t>()

        for p in profiles {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId)
            let clientFolder = folderURL(for: p)
            var breakdown = RunningClientBreakdown()

            for app in apps {
                let pid = app.processIdentifier
                activePids.insert(pid)
                if isAppBundle(app.bundleURL, directlyIn: clientFolder) { ownTotal += 1 }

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
        // Kopie gry spoza folderu launchera (np. testowe w tle) nie mogą wyciągać okna na wierzch
        let hadOwnRunning = previousOwnRunningCount > 0
        previousOwnRunningCount = ownTotal
        if notifyOnAllClosed && hadOwnRunning && ownTotal == 0 && currentOptions().reactivateOnClientsClosed {
            bringLauncherToFrontAndCenter()
        }
        if notifyOnAllClosed && hadRunning && total == 0 {
            applyDeferredGameAppUpdateIfReady()
        }
    }

    func bringLauncherToFrontAndCenter() {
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

    // MARK: - Uruchamianie (MC + aktywne okno nad launcherem) i odinstalowywanie

    func launchClient(for p: ServerProfile, cleanMode: Bool = false) {
        let app = appURL(for: p)

        DispatchQueue.global(qos: .userInitiated).async {
            self.writeRuntimeOptionsConfig(for: p)
            self.applyRuntimeClientIcon(for: p)
            let autoGameApp = self.currentOptions().autoUpdateGameApp
            let appExists = FileManager.default.fileExists(atPath: app.path)
            // Przy otwartej grze .app nie można podmienić, więc kolejne okno startuje z obecnej paczki
            let binaryPath = app.appendingPathComponent("Contents/MacOS/OTClient").path
            let canReuseRunningApp = self.isAnyGameRunning(for: [p]) && FileManager.default.isExecutableFile(atPath: binaryPath)
            let healthy = canReuseRunningApp || (autoGameApp ? self.verifyAppBundleHealth(for: p) : appExists)
            DispatchQueue.main.async {
                if !healthy {
                    if self.isBusyNow() {
                        self.log("Inna operacja w toku — spróbuj ponownie za chwilę.")
                        return
                    }
                    if autoGameApp {
                        self.log("Wykryto brak lub nieaktualne \(p.appName) — automatyczna naprawa...")
                    } else {
                        self.log("Brak paczki \(p.appName) — odtwarzam z lokalnego szablonu...")
                    }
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
                        if self.appOptions.autoCloseOnPlay && self.isBusyNow() {
                            self.log("Launcher pozostaje otwarty, bo trwa inna operacja na plikach.")
                        } else if self.appOptions.autoCloseOnPlay {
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

    private func trashClientFolder(_ dir: URL, for p: ServerProfile) throws {
        guard looksLikeClientFolder(dir, appNames: [p.appName] + p.legacyAppNames) else {
            throw NSError(domain: "UNINSTALL", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Folder \(dir.lastPathComponent) nie wygląda na klienta gry, więc go nie ruszono."
            ])
        }
        do {
            try FileManager.default.trashItem(at: dir, resultingItemURL: nil)
        } catch {
            throw NSError(domain: "UNINSTALL", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Nie udało się przenieść folderu \(dir.lastPathComponent) do Kosza: \(error.localizedDescription)"
            ])
        }
    }

    func uninstallClient(for p: ServerProfile) {
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)).")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można odinstalować \(p.title) — najpierw zamknij wszystkie otwarte okna gry.")
            return
        }
        guard tryAcquireBusy(profileId: p.id) else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }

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
                self.releaseBusy()
                DispatchQueue.main.async {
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
                    try self.trashClientFolder(dir, for: p)
                    removedAny = true
                } catch {
                    self.showNotice(title: "Nie odinstalowano \(p.title)", message: error.localizedDescription)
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

            let bmStateURL = self.barbelModsStateURL(for: p)
            if fm.fileExists(atPath: bmStateURL.path) {
                try? fm.removeItem(at: bmStateURL)
            }

            self.updateMeta { meta in
                meta.lastUpdated.removeValue(forKey: p.id)
                meta.exeSha256.removeValue(forKey: p.id)
                meta.installedTemplateSha256.removeValue(forKey: p.id)
                meta.installedTemplateVersion.removeValue(forKey: p.id)
                meta.installedTemplateBuildDate.removeValue(forKey: p.id)
                meta.installedTemplateUpdatedAt.removeValue(forKey: p.id)
            }
            self.refreshLocalGameAppVersionDisplay()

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
                st.officialDeltaFilesCount = deltaCount
                st.officialDeltaDownloadBytes = deltaBytes
                st.barbelModsDeltaFilesCount = 0
                st.barbelModsDeltaDownloadBytes = 0
                st.barbelModsStaleCount = 0
                st.barbelModsInstalledVersion = nil
                st.barbelModsLastUpdatedText = "—"
                st.barbelModsHasFiles = false
                st.gameAppNeedsUpdate = false
                st.gameAppHasRemoteUpdate = false
                st.gameAppDeltaDownloadBytes = 0
                st.gameAppInstalledVersion = nil
                st.gameAppLastUpdatedText = "—"
                st.cppExeChangedWarning = false
                st.errorText = nil
                self.states[p.id] = st
            }

            if removedAny {
                self.log("Odinstalowano \(p.title) (folder \(dir.lastPathComponent) jest w Koszu).")
            } else {
                self.log("Wyczyszczono stan \(p.title) (folder był już pusty).")
            }
        }
    }

    func fullUninstall() {
        for p in profiles {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                log("Nie można odinstalować — najpierw zamknij wszystkie otwarte okna \(p.title).")
                return
            }
        }
        guard tryAcquireBusy() else {
            log("Inna operacja w toku — nie można rozpocząć pełnego odinstalowania.")
            return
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

        // Usuwamy wyłącznie znane pliki launchera (foldery klientów trafiają do Kosza) — nigdy rm -rf na całym baseURL.
        var targetsToRemove: [String] = []
        for p in profiles {
            let dir = folderURL(for: p)
            if isInside(dir, root: baseURL) && fm.fileExists(atPath: dir.path) {
                do {
                    try trashClientFolder(dir, for: p)
                } catch {
                    releaseBusy()
                    showNotice(title: "Przerwano pełne odinstalowanie", message: error.localizedDescription)
                    refreshAll(includeLauncherUpdate: false)
                    return
                }
            }
            let st = stateFileURL(for: p)
            if fm.fileExists(atPath: st.path) {
                targetsToRemove.append(st.path)
            }
            let bmSt = barbelModsStateURL(for: p)
            if fm.fileExists(atPath: bmSt.path) {
                targetsToRemove.append(bmSt.path)
            }
        }
        for extra in [
            "launcher_mac_options.json",
            "protection_rules.local.json",
            "launcher_mac_meta.json",
            "launcher_update.log",
            Tuning.selfUpdateErrorFileName,
            ".mac_template_cache"
        ] {
            let u = baseURL.appendingPathComponent(extra)
            if fm.fileExists(atPath: u.path) {
                targetsToRemove.append(u.path)
            }
        }
        if let items = try? fm.contentsOfDirectory(atPath: baseURL.path) {
            let prefixes = [".xxxots_launcher_update_", "launcher_mac_options.json.bak", "protection_rules.local.json.bak"]
            for item in items where prefixes.contains(where: { item.hasPrefix($0) }) {
                let u = baseURL.appendingPathComponent(item)
                if isInside(u, root: baseURL) {
                    targetsToRemove.append(u.path)
                }
            }
        }
        if bundleURL.pathExtension.lowercased() == "app" {
            targetsToRemove.append(bundleURL.path)
        }

        guard !targetsToRemove.isEmpty else {
            releaseBusy()
            log("Brak plików do usunięcia.")
            return
        }

        let canRemoveEmptyBaseDir = !forbiddenRoots.contains(baseURL.path) && baseURL.pathComponents.count >= 3
        let optionalEmptyBaseDir = canRemoveEmptyBaseDir ? baseURL.path : ""
        let script = """
        sleep 2
        BASE_DIR="$1"
        shift 1
        for p in "$@"; do
          rm -rf "$p"
        done
        if [ -n "$BASE_DIR" ]; then
          rmdir "$BASE_DIR" 2>/dev/null || true
        fi
        """

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", script, "_", optionalEmptyBaseDir] + targetsToRemove
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            log("Rozpoczęto pełne odinstalowanie XXXOTS Launcher — zamykanie aplikacji...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                TerminationGuard.shared.allowsTermination = true
                NSApp.terminate(nil)
            }
        } catch {
            releaseBusy()
            log("BŁĄD pełnego odinstalowania: \(error.localizedDescription)")
        }
    }
}
