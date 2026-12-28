import Foundation
import AppKit

extension LauncherModel {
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
            skippedLauncherVersion = ver
            updateMeta { $0.skippedLauncherVersion = ver }
        }
        launcherUpdateError = nil
        stopOfflineRetryTimer()
        startupPhase = .ready
        startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
    }

    func cancelLauncherUpdate() {
        guard launcherUpdateRestartCountdown == 0 else { return }
        guard isApplyingLauncherUpdate else {
            skipLauncherUpdate()
            return
        }
        cancelActive()
    }

    func reopenLauncherUpdateScreen() {
        guard availableLauncherUpdate != nil, !isBusyNow(), !isApplyingLauncherUpdate else { return }
        showAppOptions = false
        launcherUpdateError = nil
        startupPhase = .updateAvailable
    }

    func startInitialServerRefreshIfNeeded(includeLauncherUpdate: Bool) {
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

    func stopOfflineRetryTimer() {
        DispatchQueue.main.async {
            self.offlineRetryTimer?.invalidate()
            self.offlineRetryTimer = nil
        }
    }

    private func fetchShortTimeout(url: URL, maxBytes: Int64, timeout: TimeInterval = Tuning.startupCheckTimeout) throws -> (data: Data, statusCode: Int) {
        try RangeHTTPClient.fetchBounded(
            url: url,
            maxBytes: maxBytes,
            timeout: timeout,
            acceptAnyHTTPStatus: true
        )
    }

    private enum StartupConnectivity {
        case online
        case noInternet
        case serverUnreachable
    }

    private func classifyConnectivity(_ error: Error) -> StartupConnectivity {
        let ns = error as NSError
        // Każda inna odpowiedź (HTTP, certyfikat) oznacza, że połączenie działa
        guard ns.domain == NSURLErrorDomain else { return .online }
        switch ns.code {
        case NSURLErrorNotConnectedToInternet,
             NSURLErrorCannotFindHost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorInternationalRoamingOff,
             NSURLErrorCallIsActive,
             NSURLErrorDataNotAllowed:
            return .noInternet
        case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost:
            return .serverUnreachable
        default:
            return .online
        }
    }

    private func checkFastConnectivity() -> StartupConnectivity {
        guard let firstURL = try? validatedHTTPSURL(profiles[0].launcherJsonURL) else { return .online }
        do {
            _ = try fetchShortTimeout(url: firstURL, maxBytes: 1_048_576, timeout: Tuning.startupCheckTimeout)
            return .online
        } catch {
            return classifyConnectivity(error)
        }
    }

    /// Kończy sprawdzanie startowe bez aktualizacji: ekran główny albo ekran braku połączenia.
    private func finishStartupCheck(_ connectivity: StartupConnectivity) {
        DispatchQueue.main.async {
            guard !self.hasBypassedStartupCheck else { return }
            if connectivity == .online {
                self.stopOfflineRetryTimer()
                self.startupPhase = .ready
                self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
            } else {
                self.startupServerUnreachable = (connectivity == .serverUnreachable)
                self.startupPhase = .offline
                self.startOfflineRetryTimer()
            }
        }
    }

    func continueWithoutStartupCheck() {
        guard startupPhase == .offline || startupPhase == .checking else { return }
        hasBypassedStartupCheck = true
        stopOfflineRetryTimer()
        log("Pominięto sprawdzanie połączenia — launcher działa bez aktualizacji.")
        startupPhase = .ready
        startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
    }

    private func evaluateLauncherManifestData(_ raw: Data) throws -> LauncherUpdateInfo? {
        let manifest = try JSONDecoder().decode(LauncherManifestJSON.self, from: raw)
        guard let macAsset = manifest.macos else { return nil }

        let currentVer = launcherAppVersion
        var remoteVer = (macAsset.version ?? manifest.version ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if remoteVer.hasPrefix("v") || remoteVer.hasPrefix("V") {
            remoteVer.removeFirst()
            remoteVer = remoteVer.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !remoteVer.isEmpty, compareSemver(remoteVer, currentVer) > 0 else {
            return nil
        }
        for url in [macAsset.zipUrl, macAsset.filesUrl] {
            guard isAllowedHTTPSURL(url, allowedPrefixes: Tuning.allowedLauncherUpdateURLPrefixes) else {
                throw NSError(domain: "URL", code: -2, userInfo: [NSLocalizedDescriptionKey: "Niedozwolony adres aktualizacji launchera: \(url)"])
            }
        }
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
                self.finishStartupCheck(self.checkFastConnectivity())
                return
            }

            do {
                let manifestURL = try self.validatedHTTPSURL(Tuning.launcherManifestURL)
                let res = try self.fetchShortTimeout(
                    url: manifestURL,
                    maxBytes: Tuning.maxLauncherManifestBytes,
                    timeout: Tuning.startupCheckTimeout
                )

                guard res.statusCode == 200 else {
                    if res.statusCode != 404 {
                        self.log("Sprawdzanie aktualizacji launchera: serwer odpowiedział HTTP \(res.statusCode).")
                    }
                    self.finishStartupCheck(.online)
                    return
                }

                if let info = try self.evaluateLauncherManifestData(res.data) {
                    let meta = self.readMacMeta()
                    let shouldSkipForGameExit = self.launchedFromGameExit && (meta.skippedLauncherVersion == info.version)
                    DispatchQueue.main.async {
                        guard !self.hasBypassedStartupCheck else { return }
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
                        } else if self.canAutoInstall(info) && !self.isBusyNow() && !self.isApplyingLauncherUpdate {
                            self.startupPhase = .updating
                            self.applyLauncherUpdate()
                        } else {
                            self.startupPhase = .updateAvailable
                        }
                    }
                } else {
                    if self.currentOptions().autoCheckLauncherUpdates {
                        self.updateMeta { $0.skippedLauncherVersion = nil }
                    }
                    DispatchQueue.main.async {
                        guard !self.hasBypassedStartupCheck else { return }
                        self.stopOfflineRetryTimer()
                        self.availableLauncherUpdate = nil
                        if self.currentOptions().autoCheckLauncherUpdates {
                            self.skippedLauncherVersion = nil
                        }
                        self.startupPhase = .ready
                        self.startInitialServerRefreshIfNeeded(includeLauncherUpdate: false)
                    }
                }
            } catch {
                if !isAutoRetry {
                    self.log("Sprawdzanie aktualizacji launchera: \(error.localizedDescription)")
                }
                let connectivity = self.classifyConnectivity(error)
                // Awaria samego GitHub Releases nie blokuje launchera, jeśli konfiguracja serwera jest dostępna
                self.finishStartupCheck(connectivity == .noInternet ? .noInternet : self.checkFastConnectivity())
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

    func checkForLauncherUpdate(showOverlayIfAvailable: Bool = false) {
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
                        self.launcherUpdateError = nil
                        if isNewNotice {
                            let sizeHint = info.downloadBytes > 0 ? " (do pobrania: \(formatBytes(info.downloadBytes)))" : ""
                            self.log("Dostępna aktualizacja launchera: v\(info.version) (obecna v\(info.currentVersion))\(sizeHint).")
                        }
                        if showOverlayIfAvailable && !self.isBusyNow() && !self.isApplyingLauncherUpdate {
                            self.launcherUpdateDismissedVersion = nil
                            self.showAppOptions = false
                            if self.canAutoInstall(info) {
                                self.startupPhase = .updating
                                self.applyLauncherUpdate()
                            } else {
                                self.startupPhase = .updateAvailable
                            }
                        }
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
            self.launcherUpdateStage = .downloading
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
            self.launcherUpdateStage = .downloading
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
                    self.launcherUpdateStage = .downloading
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
                    if accumulator.hasError() || self.isCancelled() { return }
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
                if accumulator.hasError() || isCancelled() { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer {
                        sem.signal()
                        group.leave()
                    }
                    if accumulator.hasError() || self.isCancelled() { return }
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
            if isCancelled() {
                throw NSError(domain: "CANCEL", code: -999, userInfo: [NSLocalizedDescriptionKey: "Anulowano przez użytkownika"])
            }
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
            self.launcherUpdateStage = .downloading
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
            self.launcherUpdateStage = .verifying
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

    private var selfUpdateErrorURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent(Tuning.selfUpdateErrorFileName)
    }

    /// Po nieudanej podmianie pokazuje powód i wstrzymuje automatyczną instalację tej wersji.
    func consumeSelfUpdateError() {
        guard let raw = try? String(contentsOf: selfUpdateErrorURL, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: selfUpdateErrorURL)
        updateMeta { meta in
            if let pending = meta.pendingUpdateCelebration {
                meta.failedAutoInstallVersion = pending.toVersion
            }
            meta.pendingUpdateCelebration = nil
        }
        appendUpdateLog("SELF-UPDATE MAC: nieudana podmiana")
        showNotice(
            title: "Aktualizacja launchera się nie powiodła",
            message: raw.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func canAutoInstall(_ info: LauncherUpdateInfo) -> Bool {
        currentOptions().autoInstallLauncherUpdates
            && isBaseDirWritable()
            && readMacMeta().failedAutoInstallVersion != info.version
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
        ERROR_FILE="$5"
        BACKUP_APP="${TARGET_APP}.old_update_${OLD_PID}"

        fail() {
          printf '%s\\n' "$1" > "$ERROR_FILE" 2>/dev/null || true
          rm -rf "$STAGING_DIR" 2>/dev/null || true
          /usr/bin/open -a "$TARGET_APP" >/dev/null 2>&1 || true
          exit 1
        }

        i=0
        while kill -0 "$OLD_PID" 2>/dev/null; do
          i=$((i + 1))
          if [ "$i" -ge 150 ]; then
            fail "Poprzednia wersja launchera nie zamknęła się na czas."
          fi
          sleep 0.2
        done

        rm -rf "$BACKUP_APP" 2>/dev/null || true
        if ! mv "$TARGET_APP" "$BACKUP_APP"; then
          fail "Nie udało się odłożyć poprzedniej wersji launchera (brak praw lub plik jest zablokowany)."
        fi
        if ! mv "$STAGED_APP" "$TARGET_APP"; then
          rm -rf "$TARGET_APP" 2>/dev/null || true
          if ! mv "$BACKUP_APP" "$TARGET_APP"; then
            fail "Nie udało się wgrać nowej wersji. Poprzednia wersja jest zapisana jako: $BACKUP_APP"
          fi
          fail "Nie udało się wgrać nowej wersji. Przywrócono poprzednią."
        fi
        rm -rf "$BACKUP_APP" "$STAGING_DIR" 2>/dev/null || true
        /usr/bin/open -a "$TARGET_APP" >/dev/null 2>&1 || true
        exit 0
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
            stagingDir.path,
            selfUpdateErrorURL.path
        ]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    func applyLauncherUpdate() {
        guard let info = availableLauncherUpdate else { return }
        guard !isApplyingLauncherUpdate else { return }
        guard isBaseDirWritable() else {
            let msg = "Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś aplikację lub pobierz wydanie ręcznie z GitHub."
            log("BŁĄD self-update: \(msg)")
            launcherUpdateError = msg
            return
        }
        guard tryAcquireBusy(profileId: nil) else {
            let msg = "Nie można zaktualizować launchera podczas aktywnej aktualizacji gry — poczekaj na zakończenie."
            log(msg)
            launcherUpdateError = msg
            return
        }

        resetCancelState()
        stopOfflineRetryTimer()
        isApplyingLauncherUpdate = true
        startupPhase = .updating
        launcherUpdateError = nil
        launcherUpdateProgress = 0.03
        launcherUpdateBytesDone = 0
        launcherUpdateBytesTotal = info.downloadBytes
        launcherUpdateSpeedMBps = 0
        launcherUpdateRestartCountdown = 0
        launcherUpdateStage = .downloading

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let targetAppURL = Bundle.main.bundleURL
            // Staging na tym samym wolumenie co docelowy .app gwarantuje szybkie klonowanie APFS i atomowe mv
            let stagingParentDir = targetAppURL.deletingLastPathComponent()
            if let staleItems = try? fm.contentsOfDirectory(atPath: stagingParentDir.path) {
                for item in staleItems where item.hasPrefix(".xxxots_launcher_update_") {
                    try? fm.removeItem(at: stagingParentDir.appendingPathComponent(item))
                }
            }
            let stagingDir = stagingParentDir.appendingPathComponent(
                ".xxxots_launcher_update_\(UUID().uuidString)",
                isDirectory: true
            )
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
                    self.resetCancelState()
                    self.releaseBusy()
                    DispatchQueue.main.async {
                        self.isApplyingLauncherUpdate = false
                        self.launcherUpdateProgress = 0
                        self.launcherUpdateStage = .idle
                        self.launcherUpdateBytesDone = 0
                        self.launcherUpdateBytesTotal = 0
                        self.launcherUpdateSpeedMBps = 0
                        self.launcherUpdateRestartCountdown = 0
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
                    self.launcherUpdateStage = .verifying
                }
                ensureMinStageDuration(verifyStart)

                if self.isCancelled() {
                    wasCancelled = true
                    return
                }

                let installStart = Date()
                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 0.90
                    self.launcherUpdateStage = .installing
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

                DispatchQueue.main.async {
                    self.launcherUpdateProgress = 1.0
                    self.launcherUpdateSpeedMBps = 0
                    self.launcherUpdateStage = .completed
                    self.launcherUpdateRestartCountdown = 3
                }

                for secondsLeft in stride(from: 3, through: 1, by: -1) {
                    DispatchQueue.main.async {
                        self.launcherUpdateRestartCountdown = secondsLeft
                    }
                    Thread.sleep(forTimeInterval: 1.0)
                }

                try? fm.removeItem(at: self.selfUpdateErrorURL)
                try self.spawnDetachedLauncherSwap(
                    targetAppURL: targetAppURL,
                    stagedAppURL: stagedAppURL,
                    stagingDir: stagingDir
                )
                handoffStarted = true

                self.updateMeta { meta in
                    meta.pendingUpdateCelebration = PendingUpdateCelebration(
                        fromVersion: info.currentVersion,
                        toVersion: info.version
                    )
                    meta.skippedLauncherVersion = nil
                }
                self.appendUpdateLog("SELF-UPDATE MAC \(info.currentVersion) -> \(info.version)")

                DispatchQueue.main.async {
                    TerminationGuard.shared.allowsTermination = true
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

}
