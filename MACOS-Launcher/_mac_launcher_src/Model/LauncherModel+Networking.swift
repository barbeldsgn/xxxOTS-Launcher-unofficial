import Foundation
import Compression
import Darwin

extension LauncherModel {
    // MARK: - Siec, walidacja i manifest .files.gz

    func validatedHTTPSURL(_ urlStr: String) throws -> URL {
        guard let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host != nil else {
            throw NSError(domain: "URL", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bledny URL"])
        }
        return url
    }

    func validatedMacClientURL(_ urlStr: String) throws -> URL {
        guard let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              url.host != nil else {
            throw NSError(domain: "URL", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bledny URL"])
        }
        if scheme == "https" {
            return url
        }
        if Tuning.isUsingMacClientManifestOverride && Tuning.isLoopbackHTTPURL(url) {
            return url
        }
        throw NSError(
            domain: "URL",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "Dozwolony jest wyłącznie HTTPS (lub loopback HTTP z XXXOTS_MAC_CLIENT_JSON_URL)"]
        )
    }

    func isTransientError(_ error: Error) -> Bool {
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

    func isAuthOrExpiredHTTP(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "HTTP" && (ns.code == 401 || ns.code == 403 || ns.code == 410)
    }

    func sleepCheckingCancel(_ seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if isCancelled() { return false }
            Thread.sleep(forTimeInterval: min(0.05, max(0, deadline.timeIntervalSinceNow)))
        }
        return !isCancelled()
    }

    func fetchWithRetry(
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

    func normalizeManifest(_ m: FileManifestJSON) throws -> FileManifestJSON {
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

    func fetchGzipManifest(from urlStr: String, expectedSha256: String?, allowWhenCancelled: Bool = false) throws -> FileManifestJSON {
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

    func shouldSkipEntry(_ entry: RemoteFileEntry, destRoot: URL) -> Bool {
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

    func computeNeededEntries(manifest: FileManifestJSON, destRoot: URL, checkCancellation: Bool = true) -> [RemoteFileEntry] {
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

    func nextRefreshGeneration(for profileId: String) -> UInt64 {
        generationLock.lock()
        defer { generationLock.unlock() }
        let next = (refreshGeneration[profileId] ?? 0) &+ 1
        refreshGeneration[profileId] = next
        return next
    }

    func isCurrentRefreshGeneration(_ gen: UInt64, for profileId: String) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return refreshGeneration[profileId] == gen
    }

    func invalidateRefreshGeneration(for profileId: String) {
        generationLock.lock()
        refreshGeneration[profileId] = (refreshGeneration[profileId] ?? 0) &+ 1
        generationLock.unlock()
    }

    func refreshAll(includeLauncherUpdate: Bool = true) {
        refreshOnlinePlayers()
        invalidateBarbelModsManifestCache()
        invalidateChangelogCache()
        invalidateRemoteGameAppManifestCache()
        refreshLocalGameAppVersionDisplay()
        if includeLauncherUpdate {
            checkForLauncherUpdate(showOverlayIfAvailable: true)
        }
        for p in profiles {
            refresh(profile: p)
        }
    }

    func refresh(profile p: ServerProfile) {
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
            let localBarbel = self.loadBarbelModsLocalState(for: p)
            let curFolder = self.folderURL(for: p)
            let hasBarbelFilesNow = self.hasBarbelModsInstalledFiles(for: p, destRoot: curFolder)
            let barbelUpdatedNow = (localBarbel?.updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? localBarbel!.updatedAt
                : "—"
            let localAppInfoNow = self.resolveLocalGameAppInfo(for: p, destRoot: curFolder)
            let hasApp = localAppInfoNow.hasBundle
            let hasInit = fm.fileExists(atPath: curFolder.appendingPathComponent("init.lua").path)

            DispatchQueue.main.async {
                guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
                var st = self.states[p.id] ?? ServerRuntimeState()
                st.localVersion = local.version
                st.lastUpdatedText = local.updatedAt
                st.hasAppBundle = hasApp
                st.hasClientFiles = hasInit
                st.barbelModsInstalledVersion = localBarbel?.version
                st.barbelModsLastUpdatedText = barbelUpdatedNow
                st.barbelModsHasFiles = hasBarbelFilesNow
                st.gameAppInstalledVersion = localAppInfoNow.version
                st.gameAppLastUpdatedText = localAppInfoNow.updatedAt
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
                var officialDeltaCount = 0
                var officialDeltaBytes: Int64 = 0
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
                            officialDeltaCount = allNonExe.count
                            officialDeltaBytes = allNonExe.reduce(0) { $0 + Int64($1.c) }
                        } else if local.version != otc.version {
                            let diff = self.computeNeededEntries(manifest: m, destRoot: destRoot, checkCancellation: false)
                            officialDeltaCount = diff.count
                            officialDeltaBytes = diff.reduce(0) { $0 + Int64($1.c) }
                        }
                    } catch {
                        self.log("OSTRZEŻENIE manifestu (\(p.title)): \(error.localizedDescription)")
                    }
                }

                // Niezależne sprawdzanie SHA-256 BarbelMods — również wtedy, gdy oficjalny klient Naroxx jest już aktualny!
                let barbelEnabled = self.currentOptions().isBarbelModsEnabled(for: p.id)
                let hasBarbelFiles = self.hasBarbelModsInstalledFiles(for: p, destRoot: destRoot)
                let barbelUpdatedAt = (localBarbel?.updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? localBarbel!.updatedAt
                    : "—"
                var barbelDeltaCount = 0
                var barbelDeltaBytes: Int64 = 0
                var barbelStaleCount = 0
                var barbelRemoteVer: String? = nil
                var barbelWikiDate: String? = localBarbel?.wikiGenerated
                var barbelErr: String? = nil

                if barbelEnabled && hasFiles {
                    do {
                        let bm = try self.fetchBarbelModsManifest(forceRefresh: false, allowWhenCancelled: true)
                        barbelRemoteVer = bm.version
                        barbelWikiDate = bm.wikiGenerated
                        let bmDiff = self.computeBarbelModsDiff(
                            manifest: bm,
                            destRoot: destRoot,
                            localState: localBarbel,
                            checkCancellation: false
                        )
                        barbelDeltaCount = bmDiff.needed.count
                        barbelDeltaBytes = bmDiff.needed.reduce(0) { $0 + $1.entry.size }
                        barbelStaleCount = bmDiff.stalePaths.count
                    } catch {
                        barbelErr = error.localizedDescription
                        self.log("OSTRZEŻENIE BarbelMods (\(p.title)): \(error.localizedDescription)")
                    }
                } else if hasFiles && (hasBarbelFiles || localBarbel != nil) {
                    // Pasywny odczyt manifestu tylko do wyświetlenia statusu (Pominięty · wyłączony) — bez modyfikowania delty
                    if let bm = try? self.fetchBarbelModsManifest(forceRefresh: false, allowWhenCancelled: true) {
                        barbelRemoteVer = bm.version
                        if let wd = bm.wikiGenerated, !wd.isEmpty {
                            barbelWikiDate = wd
                        }
                    }
                }

                let localAppInfo = self.resolveLocalGameAppInfo(for: p, destRoot: destRoot)
                var gameAppNeedsUpdate = false
                var gameAppHasRemoteUpdate = false
                var gameAppDeltaBytes: Int64 = 0
                var gameAppRemoteVer: String? = nil

                if self.currentOptions().autoUpdateGameApp, hasFiles {
                    if let gm = self.fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: true) {
                        gameAppRemoteVer = gm.version
                        let expectedSha = gm.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let meta = self.readMacMeta()
                        let installedSha = meta.installedTemplateSha256[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                        if !expectedSha.isEmpty && (installedSha != expectedSha || !hasBundle) {
                            gameAppNeedsUpdate = true
                            gameAppHasRemoteUpdate = true
                            let fmCheck = FileManager.default
                            let alreadyCachedZip: Bool = {
                                guard fmCheck.fileExists(atPath: self.cachedTemplateZipURL.path),
                                      let localZipSha = try? sha256File(at: self.cachedTemplateZipURL) else {
                                    return false
                                }
                                return localZipSha.lowercased() == expectedSha
                            }()
                            gameAppDeltaBytes = alreadyCachedZip ? 0 : max(0, gm.templateSize ?? 0)
                        }
                    }
                } else if !self.currentOptions().autoUpdateGameApp, hasFiles && hasBundle {
                    // Pasywne sprawdzenie wersji .app gdy auto-aktualizacja jest zatrzymana (bez wywoływania aktualizacji)
                    if let gm = self.fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: true, ignoreAutoUpdateToggle: true) {
                        gameAppRemoteVer = gm.version
                        let expectedSha = gm.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let meta = self.readMacMeta()
                        let installedSha = meta.installedTemplateSha256[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                        if !expectedSha.isEmpty && installedSha != expectedSha {
                            gameAppHasRemoteUpdate = true
                        }
                    }
                }

                let totalDeltaCount = officialDeltaCount + barbelDeltaCount + (gameAppNeedsUpdate ? 1 : 0)
                let totalDeltaBytes = officialDeltaBytes + barbelDeltaBytes + gameAppDeltaBytes

                finishWithMinDelay {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.remoteConfig = otc
                    st.remoteManifest = manifest
                    st.localVersion = local.version
                    st.lastUpdatedText = local.updatedAt
                    st.hasClientFiles = hasFiles
                    st.hasAppBundle = hasBundle
                    st.officialDeltaFilesCount = officialDeltaCount
                    st.officialDeltaDownloadBytes = officialDeltaBytes
                    st.barbelModsDeltaFilesCount = barbelDeltaCount
                    st.barbelModsDeltaDownloadBytes = barbelDeltaBytes
                    st.barbelModsStaleCount = barbelStaleCount
                    st.barbelModsInstalledVersion = localBarbel?.version
                    st.barbelModsLastUpdatedText = barbelUpdatedAt
                    st.barbelModsHasFiles = hasBarbelFiles
                    st.barbelModsRemoteVersion = barbelRemoteVer
                    st.barbelModsWikiDate = barbelWikiDate
                    st.barbelModsError = barbelErr
                    st.gameAppNeedsUpdate = gameAppNeedsUpdate
                    st.gameAppHasRemoteUpdate = gameAppHasRemoteUpdate
                    st.gameAppDeltaDownloadBytes = gameAppDeltaBytes
                    st.gameAppInstalledVersion = localAppInfo.version
                    st.gameAppLastUpdatedText = localAppInfo.updatedAt
                    st.gameAppRemoteVersion = gameAppRemoteVer
                    st.deltaFilesCount = totalDeltaCount
                    st.deltaDownloadBytes = totalDeltaBytes
                    st.cppExeChangedWarning = exeChanged
                    st.isChecking = false
                    st.errorText = nil
                    self.states[p.id] = st
                }

                var summaryParts: [String] = []
                if officialDeltaCount > 0 { summaryParts.append("\(officialDeltaCount) plików gry") }
                if gameAppNeedsUpdate { summaryParts.append("Silnik macOS v\(gameAppRemoteVer ?? "?")") }
                if barbelDeltaCount > 0 || barbelStaleCount > 0 { summaryParts.append("BarbelMods v\(barbelRemoteVer ?? "?") (\(barbelDeltaCount) plików)") }

                if !summaryParts.isEmpty {
                    self.log("\(p.title): do aktualizacji \(summaryParts.joined(separator: " + ")) (\(formatBytes(totalDeltaBytes)))")
                } else {
                    self.log("\(p.title): aktualny (v\(otc.version), całość ~\(otc.sizeMb ?? 0) MB)")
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

    func downloadLargeEntry(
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

}
