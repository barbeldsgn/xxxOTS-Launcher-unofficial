import Foundation
import AppKit

extension LauncherModel {
    // MARK: - Rozwiazywanie szablonu klienta macOS (zdalny manifest + cache + lokalny fallback)

    private enum ResolvedTemplateSource {
        case zip(url: URL, sha256: String?, version: String?, buildDate: String?, label: String)
        case appBundle(url: URL, version: String?, buildDate: String?, label: String)

        var sha256: String? {
            switch self {
            case .zip(_, let sha, _, _, _): return sha
            case .appBundle: return nil
            }
        }

        var version: String? {
            switch self {
            case .zip(_, _, let v, _, _): return v
            case .appBundle(_, let v, _, _): return v
            }
        }

        var buildDate: String? {
            switch self {
            case .zip(_, _, _, let d, _): return d
            case .appBundle(_, _, let d, _): return d
            }
        }
    }

    func isAnyGameRunning(for targetProfiles: [ServerProfile]? = nil) -> Bool {
        let list = targetProfiles ?? profiles
        for p in list {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                return true
            }
        }
        return false
    }

    private func readBundleVersionAndBuildDate(at appURL: URL) -> (version: String?, buildDate: String?) {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return (nil, nil)
        }
        let ver = (dict["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let buildDate = (dict["XXXOTSBuildDate"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (ver?.isEmpty == false ? ver : nil, buildDate?.isEmpty == false ? buildDate : nil)
    }

    func resolveLocalGameAppInfo(
        for p: ServerProfile,
        meta existingMeta: MacMetaJSON? = nil,
        destRoot: URL? = nil
    ) -> (hasBundle: Bool, version: String?, updatedAt: String) {
        let fm = FileManager.default
        let app = (destRoot ?? folderURL(for: p)).appendingPathComponent(p.appName)
        guard fm.fileExists(atPath: app.path) else {
            return (false, nil, "—")
        }

        let meta = existingMeta ?? readMacMeta()
        let metaVer = meta.installedTemplateVersion[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let plistInfo = readBundleVersionAndBuildDate(at: app)
        let resolvedVersion: String? = (metaVer?.isEmpty == false) ? metaVer : plistInfo.version

        var resolvedUpdatedAt = meta.installedTemplateUpdatedAt[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if resolvedUpdatedAt.isEmpty {
            let plistURL = app.appendingPathComponent("Contents/Info.plist")
            if let attrs = try? fm.attributesOfItem(atPath: plistURL.path),
               let dt = attrs[.modificationDate] as? Date {
                resolvedUpdatedAt = DateFormatters.stateTime(dt)
            } else if let attrs = try? fm.attributesOfItem(atPath: app.path),
                      let dt = attrs[.modificationDate] as? Date {
                resolvedUpdatedAt = DateFormatters.stateTime(dt)
            }
        }
        return (true, resolvedVersion, resolvedUpdatedAt.isEmpty ? "—" : resolvedUpdatedAt)
    }

    func refreshLocalGameAppVersionDisplay() {
        let meta = readMacMeta()
        let preferredId = currentOptions().defaultServerId
        let orderedProfiles = profiles.sorted { ($0.id == preferredId ? 0 : 1) < ($1.id == preferredId ? 0 : 1) }

        var resolvedVersion: String? = nil
        var resolvedBuildDate: String? = nil
        var perServerAppInfo: [String: (hasBundle: Bool, version: String?, updatedAt: String)] = [:]

        for p in orderedProfiles {
            let info = resolveLocalGameAppInfo(for: p, meta: meta)
            perServerAppInfo[p.id] = info
            let app = appURL(for: p)
            if info.hasBundle {
                let metaDate = meta.installedTemplateBuildDate[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let plistInfo = readBundleVersionAndBuildDate(at: app)
                if resolvedVersion == nil, let v = info.version {
                    resolvedVersion = v
                }
                if resolvedBuildDate == nil, let d = (metaDate?.isEmpty == false ? metaDate : plistInfo.buildDate) {
                    resolvedBuildDate = d
                }
            }
        }

        if resolvedVersion == nil, let cachedV = meta.cachedTemplateVersion, !cachedV.isEmpty {
            resolvedVersion = cachedV
            if resolvedBuildDate == nil {
                resolvedBuildDate = meta.cachedTemplateBuildDate
            }
        }

        DispatchQueue.main.async {
            self.localGameAppVersion = resolvedVersion
            self.localGameAppBuildDate = resolvedBuildDate
            for (pid, info) in perServerAppInfo {
                guard var st = self.states[pid] else { continue }
                st.hasAppBundle = info.hasBundle
                st.gameAppInstalledVersion = info.version
                st.gameAppLastUpdatedText = info.updatedAt
                self.states[pid] = st
            }
        }
        refreshRemoteGameAppUpdateAvailability()
    }

    func invalidateRemoteGameAppManifestCache() {
        templateManifestLock.lock()
        cachedRemoteTemplateManifest = nil
        templateManifestLock.unlock()
        DispatchQueue.main.async {
            self.hasRemoteGameAppUpdateAvailable = false
        }
    }

    func fetchRemoteClientManifest(
        forceRefresh: Bool = false,
        allowWhenCancelled: Bool = false,
        ignoreAutoUpdateToggle: Bool = false
    ) -> MacClientManifestJSON? {
        guard ignoreAutoUpdateToggle || currentOptions().autoUpdateGameApp else {
            return nil
        }

        let rawURL = Tuning.activeMacClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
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
            let url = try validatedMacClientURL(rawURL)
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
            _ = try validatedMacClientURL(decoded.templateUrl)

            templateManifestLock.lock()
            cachedRemoteTemplateManifest = decoded
            hasLoggedGameRelease404 = false
            templateManifestLock.unlock()

            DispatchQueue.main.async {
                self.remoteGameAppManifest = decoded
                if self.gameAppUpdateStage == .unavailable {
                    self.gameAppUpdateStage = .idle
                    self.gameAppUpdateStatusText = ""
                }
            }
            refreshRemoteGameAppUpdateAvailability()
            return decoded
        } catch {
            if !allowWhenCancelled && isCancelled() {
                return nil
            }
            let ns = error as NSError
            if ns.domain == "HTTP" && ns.code == 404 {
                templateManifestLock.lock()
                let shouldLog = !hasLoggedGameRelease404
                hasLoggedGameRelease404 = true
                cachedRemoteTemplateManifest = nil
                templateManifestLock.unlock()

                if shouldLog {
                    log("Kanał \(Tuning.gameReleaseTag): brak opublikowanego mac_client.json (HTTP 404) — używam lokalnego szablonu.")
                }
                DispatchQueue.main.async {
                    self.remoteGameAppManifest = nil
                    self.hasRemoteGameAppUpdateAvailable = false
                    if !self.gameAppUpdateStage.isActive && self.gameAppUpdateStage != .done {
                        self.gameAppUpdateStage = .unavailable
                        self.gameAppUpdateStatusText = "Kanał \(Tuning.gameReleaseTag) oczekuje na publikację"
                    }
                }
                return nil
            }

            log("OSTRZEŻENIE: Nie udało się pobrać mac_client.json (\(error.localizedDescription)) — używam lokalnego fallbacku.")
            templateManifestLock.lock()
            let existing = cachedRemoteTemplateManifest
            templateManifestLock.unlock()
            return existing
        }
    }

    func ensureRemoteTemplateDownloaded(
        manifest: MacClientManifestJSON,
        allowWhenCancelled: Bool = false,
        onDownloadProgress: ((Int64, Int64) -> Void)? = nil,
        onBeforeVerify: (() -> Void)? = nil
    ) throws -> URL {
        let fm = FileManager.default
        let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if fm.fileExists(atPath: cachedTemplateZipURL.path),
           let localSha = try? sha256File(at: cachedTemplateZipURL),
           localSha.lowercased() == expectedSha {
            let attrs = try? fm.attributesOfItem(atPath: cachedTemplateZipURL.path)
            let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? (manifest.templateSize ?? 0)
            onDownloadProgress?(fileSize, fileSize)
            onBeforeVerify?()
            updateMeta { meta in
                meta.cachedTemplateVersion = manifest.version
                meta.cachedTemplateBuildDate = manifest.buildDate
                meta.cachedTemplateSha256 = expectedSha
            }
            return cachedTemplateZipURL
        }

        let templateURL = try validatedMacClientURL(manifest.templateUrl)
        try fm.createDirectory(at: templateCacheDirURL, withIntermediateDirectories: true)

        let expectedTotal: Int64 = max(0, manifest.templateSize ?? 0)
        var bytesDone: Int64 = 0
        let progressLock = NSLock()

        log("Pobieranie zdalnego szablonu klienta macOS v\(manifest.version) (\(manifest.arch))...")
        let data = try fetchWithRetry(
            url: templateURL,
            maxBytes: Tuning.maxTemplateZipSize,
            allowWhenCancelled: allowWhenCancelled,
            onBytesReceived: onDownloadProgress == nil ? nil : { delta in
                progressLock.lock()
                bytesDone = max(0, bytesDone + delta)
                let cur = bytesDone
                progressLock.unlock()
                onDownloadProgress?(cur, max(expectedTotal, cur))
            }
        )

        if !allowWhenCancelled && isCancelled() {
            throw URLError(.cancelled)
        }

        onDownloadProgress?(Int64(data.count), max(expectedTotal, Int64(data.count)))
        onBeforeVerify?()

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

        updateMeta { meta in
            meta.cachedTemplateVersion = manifest.version
            meta.cachedTemplateBuildDate = manifest.buildDate
            meta.cachedTemplateSha256 = expectedSha
        }

        log("Zapisano zweryfikowany szablon w .mac_template_cache/OTClientTemplate.app.zip (v\(manifest.version)).")
        return cachedTemplateZipURL
    }

    private func resolveLocalFallbackTemplate() -> ResolvedTemplateSource? {
        let fm = FileManager.default
        let meta = readMacMeta()
        if fm.fileExists(atPath: cachedTemplateZipURL.path) {
            let sha = try? sha256File(at: cachedTemplateZipURL).lowercased()
            let matchesMeta = (sha != nil && meta.cachedTemplateSha256?.lowercased() == sha)
            return .zip(
                url: cachedTemplateZipURL,
                sha256: sha,
                version: matchesMeta ? meta.cachedTemplateVersion : nil,
                buildDate: matchesMeta ? meta.cachedTemplateBuildDate : nil,
                label: ".mac_template_cache/OTClientTemplate.app.zip"
            )
        }
        if fm.fileExists(atPath: baseDirTemplateZipURL.path) {
            let sha = try? sha256File(at: baseDirTemplateZipURL).lowercased()
            return .zip(url: baseDirTemplateZipURL, sha256: sha, version: nil, buildDate: nil, label: "OTClientTemplate.app.zip (katalog launchera)")
        }
        if let zipURL = embeddedZipURL {
            let sha = try? sha256File(at: zipURL).lowercased()
            return .zip(url: zipURL, sha256: sha, version: nil, buildDate: nil, label: "wbudowany OTClientTemplate.app.zip")
        }
        if let embApp = embeddedAppURL {
            let info = readBundleVersionAndBuildDate(at: embApp)
            return .appBundle(url: embApp, version: info.version, buildDate: info.buildDate, label: "wbudowany OTClientTemplate.app")
        }
        return nil
    }

    private func resolveActiveTemplate(
        allowNetworkDownload: Bool,
        forceRefreshManifest: Bool = false,
        allowWhenCancelled: Bool = false,
        explicitManifest: MacClientManifestJSON? = nil
    ) -> ResolvedTemplateSource? {
        if let explicit = explicitManifest {
            let expectedSha = explicit.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if FileManager.default.fileExists(atPath: cachedTemplateZipURL.path),
               let localSha = try? sha256File(at: cachedTemplateZipURL),
               localSha.lowercased() == expectedSha {
                return .zip(
                    url: cachedTemplateZipURL,
                    sha256: expectedSha,
                    version: explicit.version,
                    buildDate: explicit.buildDate,
                    label: "zweryfikowany szablon v\(explicit.version)"
                )
            }
            if allowNetworkDownload {
                do {
                    let cachedURL = try ensureRemoteTemplateDownloaded(manifest: explicit, allowWhenCancelled: allowWhenCancelled)
                    return .zip(
                        url: cachedURL,
                        sha256: expectedSha,
                        version: explicit.version,
                        buildDate: explicit.buildDate,
                        label: "zdalny manifest v\(explicit.version)"
                    )
                } catch {
                    if !allowWhenCancelled && isCancelled() {
                        return nil
                    }
                    log("OSTRZEŻENIE: Pobieranie zdalnego szablonu nie powiodło się (\(error.localizedDescription)) — próbuję lokalnego fallbacku.")
                }
            }
        }

        let autoEnabled = currentOptions().autoUpdateGameApp
        let rawManifestURL = Tuning.activeMacClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if autoEnabled,
           !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: forceRefreshManifest, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if FileManager.default.fileExists(atPath: cachedTemplateZipURL.path),
               let localSha = try? sha256File(at: cachedTemplateZipURL),
               localSha.lowercased() == expectedSha {
                return .zip(
                    url: cachedTemplateZipURL,
                    sha256: expectedSha,
                    version: manifest.version,
                    buildDate: manifest.buildDate,
                    label: "zdalny cache v\(manifest.version)"
                )
            }
            if allowNetworkDownload {
                do {
                    let cachedURL = try ensureRemoteTemplateDownloaded(manifest: manifest, allowWhenCancelled: allowWhenCancelled)
                    return .zip(
                        url: cachedURL,
                        sha256: expectedSha,
                        version: manifest.version,
                        buildDate: manifest.buildDate,
                        label: "zdalny manifest v\(manifest.version)"
                    )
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

    func resolveExpectedTemplateInfo(allowWhenCancelled: Bool = true) -> (sha256: String?, zipURL: URL?, fromRemote: Bool) {
        let autoEnabled = currentOptions().autoUpdateGameApp
        let rawManifestURL = Tuning.activeMacClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        // Po „Kontynuuj mimo to” start gry nie czeka na serwer, który nie odpowiada
        templateManifestLock.lock()
        let mayAskServer = !hasBypassedStartupCheck || cachedRemoteTemplateManifest != nil
        templateManifestLock.unlock()
        if autoEnabled,
           mayAskServer,
           !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let zipOpt = FileManager.default.fileExists(atPath: cachedTemplateZipURL.path) ? cachedTemplateZipURL : nil
            return (expectedSha, zipOpt, true)
        }
        if let local = resolveLocalFallbackTemplate() {
            switch local {
            case .zip(let url, let sha, _, _, _):
                return (sha, url, false)
            case .appBundle:
                return (nil, nil, false)
            }
        }
        return (nil, nil, false)
    }

    // MARK: - Bezpieczna animowana aktualizacja silnika game.app (game-release)

    func installedProfilesNeedingTemplateUpdate(for manifest: MacClientManifestJSON) -> [ServerProfile] {
        let fm = FileManager.default
        let meta = readMacMeta()
        let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !expectedSha.isEmpty else { return [] }

        var targets: [ServerProfile] = []
        for p in profiles {
            let dir = folderURL(for: p)
            let app = appURL(for: p)
            let hasFiles = fm.fileExists(atPath: dir.appendingPathComponent("init.lua").path)
            let hasApp = fm.fileExists(atPath: app.path)
            guard hasFiles || hasApp else { continue }

            let installedSha = meta.installedTemplateSha256[p.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            if installedSha != expectedSha || !hasApp {
                targets.append(p)
            }
        }
        return targets
    }

    func refreshRemoteGameAppUpdateAvailability() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            guard self.currentOptions().autoUpdateGameApp else {
                DispatchQueue.main.async {
                    if self.hasRemoteGameAppUpdateAvailable {
                        self.hasRemoteGameAppUpdateAvailable = false
                    }
                }
                return
            }

            self.templateManifestLock.lock()
            let manifest = self.cachedRemoteTemplateManifest
            self.templateManifestLock.unlock()

            let available: Bool
            if let manifest = manifest {
                available = !self.installedProfilesNeedingTemplateUpdate(for: manifest).isEmpty
            } else {
                available = false
            }

            DispatchQueue.main.async {
                if self.hasRemoteGameAppUpdateAvailable != available {
                    self.hasRemoteGameAppUpdateAvailable = available
                }
            }
        }
    }

    func checkAndApplyGameAppUpdateIfNeeded(forceRefresh: Bool = true, isManual: Bool = false) {
        guard currentOptions().autoUpdateGameApp else {
            return
        }

        DispatchQueue.global(qos: .utility).async {
            if isManual {
                DispatchQueue.main.async {
                    if !self.gameAppUpdateStage.isActive {
                        self.gameAppUpdateStage = .checking
                        self.gameAppUpdateProgress = 0
                        self.gameAppUpdateStatusText = "Sprawdzanie kanału \(Tuning.gameReleaseTag)..."
                    }
                }
            }

            guard let manifest = self.fetchRemoteClientManifest(forceRefresh: forceRefresh, allowWhenCancelled: true) else {
                if isManual {
                    DispatchQueue.main.async {
                        if self.gameAppUpdateStage == .checking {
                            self.gameAppUpdateStage = .unavailable
                            self.gameAppUpdateStatusText = "Kanał \(Tuning.gameReleaseTag) oczekuje na publikację"
                        }
                    }
                }
                return
            }

            let targets = self.installedProfilesNeedingTemplateUpdate(for: manifest)
            if targets.isEmpty {
                self.gameAppUpdateLock.lock()
                self.deferredGameAppManifest = nil
                self.gameAppUpdateLock.unlock()

                DispatchQueue.main.async {
                    self.hasRemoteGameAppUpdateAvailable = false
                    if self.gameAppUpdateStage == .checking || self.gameAppUpdateStage == .deferredRunning || self.gameAppUpdateStage == .unavailable {
                        self.gameAppUpdateStage = .idle
                        self.gameAppUpdateProgress = 0
                        self.gameAppUpdateStatusText = ""
                    }
                }
                if isManual {
                    self.log("Silnik game.app jest aktualny (v\(manifest.version)\(manifest.buildDate.map { " • \($0)" } ?? "")).")
                }
                return
            }

            self.performAnimatedGameAppUpdate(manifest: manifest, targetProfiles: targets)
        }
    }

    func applyDeferredGameAppUpdateIfReady() {
        guard currentOptions().autoUpdateGameApp else { return }
        gameAppUpdateLock.lock()
        let pending = deferredGameAppManifest
        gameAppUpdateLock.unlock()
        guard let manifest = pending else { return }
        guard !isAnyGameRunning() else { return }

        DispatchQueue.global(qos: .userInitiated).async {
            let targets = self.installedProfilesNeedingTemplateUpdate(for: manifest)
            guard !targets.isEmpty else {
                self.gameAppUpdateLock.lock()
                self.deferredGameAppManifest = nil
                self.gameAppUpdateLock.unlock()
                DispatchQueue.main.async {
                    if self.gameAppUpdateStage == .deferredRunning {
                        self.gameAppUpdateStage = .idle
                        self.gameAppUpdateStatusText = ""
                    }
                }
                return
            }
            self.log("Wszystkie okna gry zamknięte — uruchamiam odroczoną aktualizację silnika game.app v\(manifest.version)...")
            self.performAnimatedGameAppUpdate(manifest: manifest, targetProfiles: targets)
        }
    }

    private func performAnimatedGameAppUpdate(manifest: MacClientManifestJSON, targetProfiles: [ServerProfile]) {
        // Ręczne sprawdzanie ustawia „Sprawdzanie”; każde wczesne wyjście musi ten stan zakończyć
        func finishChecking(_ stage: GameAppUpdateStage, text: String = "") {
            DispatchQueue.main.async {
                guard self.gameAppUpdateStage == .checking else { return }
                self.gameAppUpdateStage = stage
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = text
            }
        }

        guard currentOptions().autoUpdateGameApp, !targetProfiles.isEmpty else {
            finishChecking(.idle)
            return
        }

        guard isBaseDirWritable() else {
            finishChecking(.failed("Brak praw zapisu"), text: "Brak praw zapisu w folderze launchera")
            log("OSTRZEŻENIE: Brak praw zapisu w katalogu launchera — nie można zaktualizować silnika game.app.")
            return
        }

        if isAnyGameRunning(for: targetProfiles) {
            gameAppUpdateLock.lock()
            let alreadyDeferredSame = (deferredGameAppManifest?.templateSha256.lowercased() == manifest.templateSha256.lowercased())
            deferredGameAppManifest = manifest
            gameAppUpdateLock.unlock()

            if !alreadyDeferredSame {
                log("Wykryto aktualizację silnika game.app v\(manifest.version) — gra jest uruchomiona, podmiana .app nastąpi automatycznie po zamknięciu okien gry.")
            }
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .deferredRunning
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateBytesDone = 0
                self.gameAppUpdateBytesTotal = manifest.templateSize ?? 0
                self.gameAppUpdateStatusText = "Aktualizacja v\(manifest.version) czeka na zamknięcie okien gry"
            }
            return
        }

        gameAppUpdateLock.lock()
        if isUpdatingGameApp {
            gameAppUpdateLock.unlock()
            finishChecking(.idle)
            return
        }
        isUpdatingGameApp = true
        gameAppUpdateLock.unlock()

        guard tryAcquireBusy(profileId: nil) else {
            gameAppUpdateLock.lock()
            isUpdatingGameApp = false
            deferredGameAppManifest = manifest
            gameAppUpdateLock.unlock()
            log("Aktualizacja silnika game.app odłożona — trwa inna operacja. Spróbuj ponownie po jej zakończeniu.")
            finishChecking(.idle)
            return
        }

        resetCancelState()
        let stageMin = Tuning.minGameAppUpdateStageDuration

        DispatchQueue.main.async {
            self.gameAppUpdateStage = .downloading
            self.gameAppUpdateProgress = 0.05
            self.gameAppUpdateBytesDone = 0
            self.gameAppUpdateBytesTotal = manifest.templateSize ?? 0
            self.gameAppUpdateStatusText = "Pobieranie szablonu v\(manifest.version)..."
        }

        defer {
            gameAppUpdateLock.lock()
            isUpdatingGameApp = false
            gameAppUpdateLock.unlock()
            resetCancelState()
            releaseBusy()
        }

        let downloadStageStart = Date()
        do {
            _ = try ensureRemoteTemplateDownloaded(
                manifest: manifest,
                allowWhenCancelled: false,
                onDownloadProgress: { done, total in
                    let frac: Double
                    if total > 0 {
                        frac = 0.05 + 0.53 * min(1.0, Double(done) / Double(total))
                    } else {
                        frac = 0.30
                    }
                    DispatchQueue.main.async {
                        self.gameAppUpdateBytesDone = done
                        self.gameAppUpdateBytesTotal = total
                        self.gameAppUpdateProgress = frac
                    }
                },
                onBeforeVerify: {
                    let elapsed = Date().timeIntervalSince(downloadStageStart)
                    if elapsed < stageMin {
                        Thread.sleep(forTimeInterval: stageMin - elapsed)
                    }
                    DispatchQueue.main.async {
                        self.gameAppUpdateStage = .verifying
                        self.gameAppUpdateProgress = 0.64
                        self.gameAppUpdateStatusText = "Weryfikacja SHA-256 szablonu..."
                    }
                }
            )
        } catch {
            if isCancelled() {
                log("Anulowano aktualizację silnika game.app.")
                DispatchQueue.main.async {
                    self.gameAppUpdateStage = .idle
                    self.gameAppUpdateProgress = 0
                    self.gameAppUpdateStatusText = ""
                }
                return
            }
            log("BŁĄD aktualizacji silnika game.app v\(manifest.version): \(error.localizedDescription)")
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .failed(error.localizedDescription)
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = "Błąd weryfikacji/pobierania: \(error.localizedDescription)"
            }
            return
        }

        Thread.sleep(forTimeInterval: stageMin)

        // Ponowna weryfikacja, czy użytkownik nie uruchomił gry w trakcie pobierania
        if isAnyGameRunning(for: targetProfiles) {
            gameAppUpdateLock.lock()
            deferredGameAppManifest = manifest
            gameAppUpdateLock.unlock()
            log("Szablon v\(manifest.version) został zweryfikowany i zapisany w cache — podmiana .app nastąpi po zamknięciu okien gry.")
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .deferredRunning
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = "Szablon v\(manifest.version) gotowy — czeka na zamknięcie okien gry"
            }
            return
        }

        DispatchQueue.main.async {
            self.gameAppUpdateStage = .replacing
            self.gameAppUpdateProgress = 0.78
            self.gameAppUpdateStatusText = "Podmiana paczek .app i podpisywanie ad-hoc..."
        }

        let replaceStageStart = Date()
        var replacedApps: [String] = []
        var anyFailed = false

        for (idx, p) in targetProfiles.enumerated() {
            if isCancelled() { break }
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                gameAppUpdateLock.lock()
                deferredGameAppManifest = manifest
                gameAppUpdateLock.unlock()
                log("Pominięto podmianę \(p.appName) — okno gry zostało uruchomione.")
                anyFailed = true
                continue
            }

            let stepProgress = 0.78 + 0.18 * (Double(idx) / Double(max(1, targetProfiles.count)))
            DispatchQueue.main.async {
                self.gameAppUpdateProgress = stepProgress
                self.gameAppUpdateStatusText = "Podmiana \(p.appName)..."
            }

            let ok = syncBuildBlocking(
                for: p,
                allowNetworkDownload: false,
                explicitManifest: manifest,
                suppressAccessibilityLog: true
            )
            if ok {
                replacedApps.append(p.appName)
                DispatchQueue.main.async {
                    if var st = self.states[p.id] {
                        st.hasAppBundle = true
                        if st.gameAppNeedsUpdate {
                            st.deltaDownloadBytes = max(0, st.deltaDownloadBytes - st.gameAppDeltaDownloadBytes)
                            st.deltaFilesCount = max(0, st.deltaFilesCount - 1)
                            st.gameAppNeedsUpdate = false
                            st.gameAppDeltaDownloadBytes = 0
                        }
                        self.states[p.id] = st
                    }
                }
            } else {
                anyFailed = true
            }
        }

        let replaceElapsed = Date().timeIntervalSince(replaceStageStart)
        if replaceElapsed < stageMin {
            Thread.sleep(forTimeInterval: stageMin - replaceElapsed)
        }

        refreshLocalGameAppVersionDisplay()

        if !replacedApps.isEmpty {
            markAccessibilityReminderNeeded(for: replacedApps)
        }

        if !anyFailed && !replacedApps.isEmpty {
            gameAppUpdateLock.lock()
            deferredGameAppManifest = nil
            gameAppUpdateLock.unlock()
            log("SUKCES: Zaktualizowano silnik game.app do v\(manifest.version) (\(replacedApps.joined(separator: ", "))).")
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .done
                self.gameAppUpdateProgress = 1.0
                self.gameAppUpdateStatusText = "Gotowe — silnik v\(manifest.version)"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                guard let self = self, self.gameAppUpdateStage == .done else { return }
                self.gameAppUpdateStage = .idle
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = ""
            }
        } else if isAnyGameRunning(for: targetProfiles) {
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .deferredRunning
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = "Aktualizacja v\(manifest.version) czeka na zamknięcie okien gry"
            }
        } else {
            DispatchQueue.main.async {
                self.gameAppUpdateStage = .failed("Nie udało się podmienić wszystkich paczek .app")
                self.gameAppUpdateProgress = 0
                self.gameAppUpdateStatusText = "Nie udało się podmienić wszystkich paczek .app"
            }
        }
    }

    // MARK: - Weryfikacja integralnosci .app (Self-Heal)

    func verifyAppBundleHealth(for p: ServerProfile) -> Bool {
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
    func ensureHealthyApp(for p: ServerProfile, rebuildLog: String) -> Bool {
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

    // MARK: - Odtwarzanie i podpisywanie .app z szablonu portable

    func syncBuild(for p: ServerProfile, completion: (() -> Void)? = nil) {
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można naprawić \(p.appName) — najpierw zamknij wszystkie otwarte okna \(p.title).")
            return
        }
        guard tryAcquireBusy(profileId: p.id) else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }

        resetCancelState()

        downloadBytesTotal = 0
        progressValue = 0.35
        progressLabel = "Odtwarzanie \(p.appName) z szablonu..."

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.syncBuildBlocking(for: p)
            let hasAppNow = FileManager.default.fileExists(atPath: self.appURL(for: p).path)
            self.resetCancelState()
            self.releaseBusy()
            self.refreshLocalGameAppVersionDisplay()
            DispatchQueue.main.async {
                self.progressValue = 0
                self.progressLabel = ""
                self.states[p.id]?.hasAppBundle = hasAppNow
                if ok { completion?() }
            }
        }
    }

    @discardableResult
    func syncBuildBlocking(
        for p: ServerProfile,
        allowNetworkDownload: Bool = true,
        explicitManifest: MacClientManifestJSON? = nil,
        suppressAccessibilityLog: Bool = false
    ) -> Bool {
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

        let effectiveAllowNetwork = allowNetworkDownload && currentOptions().autoUpdateGameApp
        guard let templateSource = resolveActiveTemplate(
            allowNetworkDownload: effectiveAllowNetwork,
            forceRefreshManifest: effectiveAllowNetwork,
            allowWhenCancelled: false,
            explicitManifest: explicitManifest
        ) else {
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
        case .zip(let zipURL, _, _, _, let label):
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
        case .appBundle(let embApp, _, _, let label):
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
        var resolvedInstalledVersion: String? = templateSource.version
        var resolvedInstalledBuildDate: String? = templateSource.buildDate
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

            if resolvedInstalledVersion == nil,
               let existingVer = (plistDict["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !existingVer.isEmpty {
                resolvedInstalledVersion = existingVer
            }
            if resolvedInstalledBuildDate == nil,
               let existingDate = (plistDict["XXXOTSBuildDate"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !existingDate.isEmpty {
                resolvedInstalledBuildDate = existingDate
            }

            plistDict["CFBundleIdentifier"] = p.bundleId
            plistDict["CFBundleDisplayName"] = p.displayName
            plistDict["CFBundleName"] = p.displayName
            if let v = resolvedInstalledVersion, !v.isEmpty {
                plistDict["CFBundleShortVersionString"] = v
            }
            if let d = resolvedInstalledBuildDate, !d.isEmpty {
                plistDict["XXXOTSBuildDate"] = d
            }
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

        let updatedNow = DateFormatters.stateTime()
        updateMeta { meta in
            if let sha = templateSource.sha256, !sha.isEmpty {
                meta.installedTemplateSha256[p.id] = sha.lowercased()
            }
            if let ver = resolvedInstalledVersion, !ver.isEmpty {
                meta.installedTemplateVersion[p.id] = ver
            }
            if let buildDate = resolvedInstalledBuildDate, !buildDate.isEmpty {
                meta.installedTemplateBuildDate[p.id] = buildDate
            }
            meta.installedTemplateUpdatedAt[p.id] = updatedNow
        }

        writeRuntimeOptionsConfig(for: p)
        applyRuntimeClientIcon(for: p)
        refreshLocalGameAppVersionDisplay()

        log("OK: Gotowe \(p.displayName) (\(p.appName) • Game Mode ON • podpisano)")
        if !suppressAccessibilityLog {
            markAccessibilityReminderNeeded(for: [p.appName])
        }
        return true
    }

    // MARK: - Uruchamianie (MC + aktywne okno nad launcherem)

    func applyRuntimeClientIcon(for p: ServerProfile) {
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

}
