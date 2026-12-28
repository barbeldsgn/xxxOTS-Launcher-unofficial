import Foundation
import AppKit

extension LauncherModel {
    // MARK: - Delta-Update HTTP Range + animacja zakonczenia

    /// `verifyAllFiles` sprawdza sumy wszystkich plików klienta także przy tym samym numerze wersji.
    func updateFiles(for p: ServerProfile, verifyAllFiles: Bool = false) {
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można zaktualizować \(p.title) — najpierw zamknij wszystkie uruchomione okna gry.")
            return
        }
        guard reloadProtectionRules() else {
            log("Aktualizacja \(p.title) wstrzymana: najpierw popraw plik protection_rules.local.json.")
            showProtectionFileAlert = true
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
        guard tryAcquireBusy(profileId: p.id) else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }

        let cachedManifest = states[p.id]?.remoteManifest
        let initialOfficialDeltaCount = states[p.id]?.officialDeltaFilesCount ?? 0
        let initialGameAppNeedsUpdate = states[p.id]?.gameAppNeedsUpdate ?? false
        let initialBarbelRemoteVersion = states[p.id]?.barbelModsRemoteVersion
        let initialBarbelWikiDate = states[p.id]?.barbelModsWikiDate
        let optsSnapshot = currentOptions()
        let barbelEnabled = optsSnapshot.isBarbelModsEnabled(for: p.id)
        let autoUpdateGameAppEnabled = optsSnapshot.autoUpdateGameApp
        resetCancelState()

        recentlyCompletedId = nil
        progressValue = 0
        downloadBytesDone = 0
        downloadBytesTotal = 0
        downloadSpeedMBps = 0
        progressLabel = "Analiza różnic..."

        DispatchQueue.global(qos: .userInitiated).async {
            var completedSuccess = false
            defer {
                self.resetCancelState()
                self.releaseBusy()
                DispatchQueue.main.async {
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

            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                self.log("Nie można zaktualizować \(p.title) — gra jest uruchomiona.")
                return
            }

            let fm = FileManager.default
            let destRoot = self.folderURL(for: p)
            do {
                try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
            } catch {
                self.log("BŁĄD tworzenia katalogu \(destRoot.lastPathComponent): \(error.localizedDescription)")
                return
            }

            if barbelEnabled {
                self.ensureBarbelModsProtectionRules()
            }

            do {
                let hasFilesOnDisk = fm.fileExists(atPath: destRoot.appendingPathComponent("init.lua").path)
                let localStateBefore = self.loadLocalState(for: p)
                let needOfficialCheck = verifyAllFiles || !hasFilesOnDisk || localStateBefore.version != otc.version || initialOfficialDeltaCount > 0
                let gameAppPendingNow = autoUpdateGameAppEnabled
                    && (initialGameAppNeedsUpdate || !fm.fileExists(atPath: self.appURL(for: p).path))

                var exeChanged = false
                if needOfficialCheck {
                    DispatchQueue.main.async { self.progressLabel = "Analiza różnic (.files.gz)..." }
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
                        self.log("\(p.title): Wszystkie pliki klienta są identyczne z wersją \(otc.version) (0 B do pobrania).")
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

                    if !gameAppPendingNow {
                        DispatchQueue.main.async {
                            self.downloadBytesTotal = 0
                            self.progressValue = 0.92
                            self.progressLabel = "Weryfikacja i przygotowanie \(p.appName)..."
                        }
                        let appAlreadyExists = fm.fileExists(atPath: self.appURL(for: p).path)
                        if autoUpdateGameAppEnabled {
                            let appOk = self.ensureHealthyApp(for: p, rebuildLog: "Przebudowa i podpis \(p.appName) po aktualizacji...")
                            if self.isCancelled() {
                                self.log("Aktualizacja \(p.title) została anulowana.")
                                return
                            }
                            if !appOk {
                                throw NSError(domain: "GAMEAPP", code: -18, userInfo: [NSLocalizedDescriptionKey: "Nie udało się przebudować lub podpisać paczki \(p.appName)."])
                            }
                        } else if !appAlreadyExists {
                            let appOk = self.syncBuildBlocking(for: p, allowNetworkDownload: false)
                            if self.isCancelled() {
                                self.log("Aktualizacja \(p.title) została anulowana.")
                                return
                            }
                            if !appOk {
                                throw NSError(domain: "GAMEAPP", code: -18, userInfo: [NSLocalizedDescriptionKey: "Nie udało się zbudować lub podpisać paczki \(p.appName)."])
                            }
                        }
                    }

                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }

                    self.removeStaleClientModules(for: p, manifest: manifest, destRoot: destRoot)
                    self.writeRuntimeOptionsConfig(for: p)
                    self.applyRuntimeClientIcon(for: p)
                    if !needed.isEmpty || localStateBefore.version != otc.version {
                        self.saveLocalVersion(otc.version, for: p)
                    }
                }

                // Faza aktualizacji silnika game.app (gdy wykryto nową wersję w game-release lub brakuje .app)
                if gameAppPendingNow {
                    if let gm = self.fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: false) {
                        let expectedSha = gm.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let prevSha = self.readMacMeta().installedTemplateSha256[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                        if prevSha != expectedSha || !fm.fileExists(atPath: self.appURL(for: p).path) {
                            let expectedBytes = max(0, gm.templateSize ?? 0)
                            let downloadStart = Date()
                            DispatchQueue.main.async {
                                self.progressValue = 0
                                self.downloadBytesDone = 0
                                self.downloadBytesTotal = expectedBytes
                                self.downloadSpeedMBps = 0
                                self.progressLabel = "Silnik game.app v\(gm.version)..."
                            }

                            _ = try self.ensureRemoteTemplateDownloaded(
                                manifest: gm,
                                allowWhenCancelled: false,
                                onDownloadProgress: { done, total in
                                    let elapsed = max(0.05, Date().timeIntervalSince(downloadStart))
                                    let mbps = (Double(done) / (1024.0 * 1024.0)) / elapsed
                                    let frac = total > 0 ? min(max(Double(done) / Double(total), 0), 1) : 0
                                    DispatchQueue.main.async {
                                        self.downloadBytesDone = done
                                        self.downloadBytesTotal = total
                                        self.progressValue = frac * 0.85
                                        self.downloadSpeedMBps = mbps
                                    }
                                },
                                onBeforeVerify: {
                                    DispatchQueue.main.async {
                                        self.downloadBytesTotal = 0
                                        self.progressValue = 0.88
                                        self.progressLabel = "Weryfikacja SHA-256 i podmiana \(p.appName)..."
                                    }
                                }
                            )

                            if self.isCancelled() {
                                self.log("Aktualizacja silnika game.app (\(p.title)) została anulowana.")
                                return
                            }

                            DispatchQueue.main.async {
                                self.downloadBytesTotal = 0
                                self.progressValue = 0.94
                                self.progressLabel = "Podmiana i podpis \(p.appName)..."
                            }
                            let rebuilt = self.syncBuildBlocking(
                                for: p,
                                allowNetworkDownload: false,
                                explicitManifest: gm,
                                suppressAccessibilityLog: true
                            )
                            if self.isCancelled() {
                                self.log("Aktualizacja silnika game.app (\(p.title)) została anulowana.")
                                return
                            }
                            if rebuilt {
                                self.writeRuntimeOptionsConfig(for: p)
                                self.applyRuntimeClientIcon(for: p)
                                self.refreshLocalGameAppVersionDisplay()
                                self.markAccessibilityReminderNeeded(for: [p.appName])
                                self.log("SUKCES (\(p.title)): Zaktualizowano silnik game.app do v\(gm.version).")
                            } else {
                                throw NSError(domain: "GAMEAPP", code: -18, userInfo: [NSLocalizedDescriptionKey: "Nie udało się podmienić paczki \(p.appName)."])
                            }
                        }
                    } else if !fm.fileExists(atPath: self.appURL(for: p).path) {
                        let appOk = self.syncBuildBlocking(for: p, allowNetworkDownload: false)
                        if self.isCancelled() {
                            self.log("Aktualizacja \(p.title) została anulowana.")
                            return
                        }
                        if !appOk {
                            throw NSError(domain: "GAMEAPP", code: -18, userInfo: [NSLocalizedDescriptionKey: "Nie udało się zbudować lub podpisać paczki \(p.appName)."])
                        }
                    }
                }

                // Faza BarbelMods (niezależny aktualizator nakładki SHA-256)
                let initialBarbelState = self.loadBarbelModsLocalState(for: p)
                var installedBarbelVersion = initialBarbelState?.version
                var installedBarbelUpdatedAt: String = (initialBarbelState?.updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? initialBarbelState!.updatedAt
                    : "—"
                var remoteBarbelVersion = initialBarbelRemoteVersion
                var remoteBarbelWiki = initialBarbelWikiDate

                if barbelEnabled {
                    DispatchQueue.main.async {
                        self.downloadBytesDone = 0
                        self.downloadBytesTotal = 0
                        self.progressLabel = "Sprawdzanie BarbelMods..."
                    }
                    let bmManifest = try self.fetchBarbelModsManifest(forceRefresh: true, allowWhenCancelled: false)
                    remoteBarbelVersion = bmManifest.version
                    remoteBarbelWiki = bmManifest.wikiGenerated
                    let localBarbel = self.loadBarbelModsLocalState(for: p)
                    let bmDiff = self.computeBarbelModsDiff(
                        manifest: bmManifest,
                        destRoot: destRoot,
                        localState: localBarbel,
                        checkCancellation: true
                    )

                    if self.isCancelled() {
                        self.log("Aktualizacja BarbelMods (\(p.title)) została anulowana.")
                        return
                    }

                    if !bmDiff.needed.isEmpty || !bmDiff.stalePaths.isEmpty {
                        let totalBmBytes: Int64 = bmDiff.needed.reduce(0) { $0 + $1.entry.size }
                        self.log("\(p.title): Aktualizacja BarbelMods v\(bmManifest.version) — \(bmDiff.needed.count) plików (\(formatBytes(totalBmBytes))), usuwanie \(bmDiff.stalePaths.count)...")

                        let bmAcc = ProgressAccumulator(
                            totalBytes: max(1, totalBmBytes),
                            totalFiles: max(1, bmDiff.needed.count),
                            initialWrittenFiles: 0,
                            startTime: Date()
                        ) { frac, curB, totB, speed, _ in
                            DispatchQueue.main.async {
                                self.progressValue = frac
                                self.downloadBytesDone = curB
                                self.downloadBytesTotal = totalBmBytes > 0 ? totB : 0
                                self.downloadSpeedMBps = speed
                                self.progressLabel = "BarbelMods v\(bmManifest.version)..."
                            }
                        }

                        // Najpierw komplet plików obok, dopiero potem podmiana — błąd w połowie nie zostawia mieszanki wersji
                        let stagePrefix = ".xxxots_barbel_stage_"
                        for item in (try? fm.contentsOfDirectory(atPath: destRoot.path)) ?? [] where item.hasPrefix(stagePrefix) {
                            try? fm.removeItem(at: destRoot.appendingPathComponent(item))
                        }
                        let stageRoot = destRoot.appendingPathComponent("\(stagePrefix)\(UUID().uuidString)", isDirectory: true)
                        let stagedFilesRoot = stageRoot.appendingPathComponent("files", isDirectory: true)
                        var keepStage = false
                        defer { if !keepStage { try? fm.removeItem(at: stageRoot) } }

                        let bmSem = DispatchSemaphore(value: Tuning.maxConcurrentDownloads)
                        let bmGroup = DispatchGroup()

                        for item in bmDiff.needed {
                            if self.isCancelled() || bmAcc.hasError() { break }
                            bmSem.wait()
                            bmGroup.enter()
                            DispatchQueue.global(qos: .userInitiated).async {
                                defer {
                                    bmSem.signal()
                                    bmGroup.leave()
                                }
                                if self.isCancelled() || bmAcc.hasError() { return }
                                do {
                                    guard isAllowedBarbelModsURL(item.entry.url),
                                          let fileURL = URL(string: item.entry.url) else {
                                        throw NSError(domain: "BARBELMODS", code: -15, userInfo: [NSLocalizedDescriptionKey: "Niedozwolony URL pliku BarbelMods: \(item.entry.url)"])
                                    }
                                    let rawData = try self.fetchWithRetry(
                                        url: fileURL,
                                        maxBytes: Tuning.maxBarbelModsFileBytes,
                                        onBytesReceived: { delta in bmAcc.addBytes(delta) }
                                    )
                                    let actualSha = sha256Data(rawData)
                                    guard actualSha.lowercased() == item.entry.sha256.lowercased() else {
                                        throw NSError(domain: "SHA256", code: -16, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 BarbelMods dla \(item.relPath)"])
                                    }
                                    let dstURL = destRoot.appendingPathComponent(item.relPath)
                                    guard isInside(dstURL, root: destRoot) else {
                                        throw NSError(domain: "PATH", code: -17, userInfo: [NSLocalizedDescriptionKey: "Ścieżka BarbelMods poza katalogiem klienta: \(item.relPath)"])
                                    }
                                    let stagedURL = stagedFilesRoot.appendingPathComponent(item.relPath)
                                    try fm.createDirectory(at: stagedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                                    try rawData.write(to: stagedURL, options: .atomic)
                                    bmAcc.incrementWrittenFiles()
                                } catch {
                                    bmAcc.recordError(error)
                                }
                            }
                        }

                        bmGroup.wait()

                        if self.isCancelled() {
                            self.log("Aktualizacja BarbelMods (\(p.title)) została anulowana.")
                            return
                        }
                        if let err = bmAcc.getError() {
                            throw err
                        }

                        // Bez zapisanych sum nie wiadomo, czy gracz zmienił plik w custom/, więc zostaje jego kopia
                        if localBarbel?.managedHashes == nil {
                            for item in bmDiff.needed where isBarbelModsUserFile(item.relPath) {
                                let current = destRoot.appendingPathComponent(item.relPath)
                                guard fm.fileExists(atPath: current.path) else { continue }
                                guard let copy = backupCorruptFile(at: current) else {
                                    throw NSError(domain: "BARBELMODS", code: -19, userInfo: [NSLocalizedDescriptionKey: "Nie udało się zrobić kopii \(item.relPath) przed aktualizacją."])
                                }
                                self.log("BarbelMods (\(p.title)): kopia poprzedniego pliku \(item.relPath) → \(copy.lastPathComponent).")
                            }
                        }

                        do {
                            try commitStagedFiles(
                                bmDiff.needed.map {
                                    StagedFile(
                                        staged: stagedFilesRoot.appendingPathComponent($0.relPath),
                                        destination: destRoot.appendingPathComponent($0.relPath)
                                    )
                                },
                                removing: bmDiff.stalePaths.map { destRoot.appendingPathComponent($0) }.filter { isInside($0, root: destRoot) },
                                backupDir: stageRoot.appendingPathComponent("backup", isDirectory: true)
                            )
                        } catch {
                            keepStage = error is StageRollbackError
                            throw error
                        }

                        let newState = self.makeBarbelModsLocalState(from: bmManifest, updatedAt: DateFormatters.stateTime())
                        self.saveBarbelModsLocalState(newState, for: p)
                        installedBarbelVersion = bmManifest.version
                        installedBarbelUpdatedAt = newState.updatedAt
                        self.appendUpdateLog("MAC BARBELMODS \(p.id) v\(bmManifest.version): pobrane \(bmDiff.needed.count) (\(formatBytes(totalBmBytes))), usuniete \(bmDiff.stalePaths.count)")
                        self.log("SUKCES BarbelMods (\(p.title) v\(bmManifest.version)): zaktualizowano \(bmDiff.needed.count) plików (\(formatBytes(totalBmBytes))).")
                    } else if localBarbel?.version != bmManifest.version || localBarbel?.managedHashes == nil {
                        let newState = self.makeBarbelModsLocalState(from: bmManifest, updatedAt: DateFormatters.stateTime())
                        self.saveBarbelModsLocalState(newState, for: p)
                        installedBarbelVersion = bmManifest.version
                        installedBarbelUpdatedAt = newState.updatedAt
                    }
                }

                let updated = self.loadLocalState(for: p)
                let localAppInfo = self.resolveLocalGameAppInfo(for: p, destRoot: destRoot)
                let hasBarbelFilesAfter = self.hasBarbelModsInstalledFiles(for: p, destRoot: destRoot)
                self.invalidateRefreshGeneration(for: p.id)
                self.refreshRemoteGameAppUpdateAvailability()

                completedSuccess = true
                let hasAppNow = localAppInfo.hasBundle
                DispatchQueue.main.async {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.localVersion = updated.version
                    st.lastUpdatedText = updated.updatedAt
                    st.hasClientFiles = true
                    st.hasAppBundle = hasAppNow
                    st.deltaFilesCount = 0
                    st.deltaDownloadBytes = 0
                    st.officialDeltaFilesCount = 0
                    st.officialDeltaDownloadBytes = 0
                    st.barbelModsDeltaFilesCount = 0
                    st.barbelModsDeltaDownloadBytes = 0
                    st.barbelModsStaleCount = 0
                    st.barbelModsInstalledVersion = installedBarbelVersion
                    st.barbelModsLastUpdatedText = installedBarbelUpdatedAt
                    st.barbelModsHasFiles = hasBarbelFilesAfter
                    st.barbelModsRemoteVersion = remoteBarbelVersion
                    st.barbelModsWikiDate = remoteBarbelWiki
                    st.barbelModsError = nil
                    st.gameAppNeedsUpdate = false
                    if self.currentOptions().autoUpdateGameApp {
                        st.gameAppHasRemoteUpdate = false
                    }
                    st.gameAppDeltaDownloadBytes = 0
                    st.gameAppInstalledVersion = localAppInfo.version
                    st.gameAppLastUpdatedText = localAppInfo.updatedAt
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

    /// Przenosi do Kosza stare moduły serwera, których nie ma już w manifeście (z poszanowaniem reguł ochrony).
    private func removeStaleClientModules(for p: ServerProfile, manifest: FileManifestJSON, destRoot: URL) {
        let stale = findStaleModuleFiles(
            manifestPaths: manifest.files.map(\.p),
            root: destRoot,
            rules: currentLocalProtection()
        )
        guard !stale.isEmpty else { return }
        let stamp = DateFormatters.stateTime().replacingOccurrences(of: ":", with: "-")
        do {
            let leftover = try moveFilesToTrash(
                stale,
                root: destRoot,
                holdingParent: URL(fileURLWithPath: baseDir),
                folderName: "XXXOTS stare moduły \(p.id) \(stamp)"
            )
            appendUpdateLog("MAC STARE MODULY \(p.id): \(stale.count)")
            let place = leftover.map { "folderu \($0.path) (Kosz jest niedostępny)" } ?? "Kosza"
            log("\(p.title): przeniesiono do \(place) \(stale.count) starych plików z modules/, których serwer już nie używa.")
        } catch {
            log("OSTRZEŻENIE (\(p.title)): nie udało się usunąć starych modułów: \(error.localizedDescription)")
        }
    }

}
