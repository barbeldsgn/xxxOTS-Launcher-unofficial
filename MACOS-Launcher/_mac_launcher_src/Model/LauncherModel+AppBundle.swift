import Foundation
import AppKit

extension LauncherModel {
    // MARK: - Rozwiazywanie szablonu klienta macOS (zdalny manifest + cache + lokalny fallback)

    private enum ResolvedTemplateSource {
        case zip(url: URL, sha256: String?, label: String)
        case appBundle(url: URL, label: String)

        var sha256: String? {
            switch self {
            case .zip(_, let sha, _): return sha
            case .appBundle: return nil
            }
        }
    }

    func fetchRemoteClientManifest(forceRefresh: Bool = false, allowWhenCancelled: Bool = false) -> MacClientManifestJSON? {
        let rawURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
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
            let url = try validatedHTTPSURL(rawURL)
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
            _ = try validatedHTTPSURL(decoded.templateUrl)

            templateManifestLock.lock()
            cachedRemoteTemplateManifest = decoded
            templateManifestLock.unlock()
            return decoded
        } catch {
            if !allowWhenCancelled && isCancelled() {
                return nil
            }
            log("OSTRZEŻENIE: Nie udało się pobrać zdalnego manifestu klienta macOS (\(error.localizedDescription)) — używam lokalnego fallbacku.")
            templateManifestLock.lock()
            let existing = cachedRemoteTemplateManifest
            templateManifestLock.unlock()
            return existing
        }
    }

    private func ensureRemoteTemplateDownloaded(
        manifest: MacClientManifestJSON,
        allowWhenCancelled: Bool = false
    ) throws -> URL {
        let fm = FileManager.default
        let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if fm.fileExists(atPath: cachedTemplateZipURL.path),
           let localSha = try? sha256File(at: cachedTemplateZipURL),
           localSha.lowercased() == expectedSha {
            return cachedTemplateZipURL
        }

        let templateURL = try validatedHTTPSURL(manifest.templateUrl)
        try fm.createDirectory(at: templateCacheDirURL, withIntermediateDirectories: true)

        log("Pobieranie zdalnego szablonu klienta macOS v\(manifest.version) (arm64)...")
        let data = try fetchWithRetry(
            url: templateURL,
            maxBytes: Tuning.maxTemplateZipSize,
            allowWhenCancelled: allowWhenCancelled
        )

        if !allowWhenCancelled && isCancelled() {
            throw URLError(.cancelled)
        }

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

        log("Zapisano zweryfikowany szablon w .mac_template_cache/OTClientTemplate.app.zip (v\(manifest.version)).")
        return cachedTemplateZipURL
    }

    private func resolveLocalFallbackTemplate() -> ResolvedTemplateSource? {
        let fm = FileManager.default
        if fm.fileExists(atPath: cachedTemplateZipURL.path) {
            let sha = try? sha256File(at: cachedTemplateZipURL).lowercased()
            return .zip(url: cachedTemplateZipURL, sha256: sha, label: ".mac_template_cache/OTClientTemplate.app.zip")
        }
        if fm.fileExists(atPath: baseDirTemplateZipURL.path) {
            let sha = try? sha256File(at: baseDirTemplateZipURL).lowercased()
            return .zip(url: baseDirTemplateZipURL, sha256: sha, label: "OTClientTemplate.app.zip (katalog launchera)")
        }
        if let zipURL = embeddedZipURL {
            let sha = try? sha256File(at: zipURL).lowercased()
            return .zip(url: zipURL, sha256: sha, label: "wbudowany OTClientTemplate.app.zip")
        }
        if let embApp = embeddedAppURL {
            return .appBundle(url: embApp, label: "wbudowany OTClientTemplate.app")
        }
        return nil
    }

    private func resolveActiveTemplate(
        allowNetworkDownload: Bool,
        forceRefreshManifest: Bool = false,
        allowWhenCancelled: Bool = false
    ) -> ResolvedTemplateSource? {
        let rawManifestURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: forceRefreshManifest, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if FileManager.default.fileExists(atPath: cachedTemplateZipURL.path),
               let localSha = try? sha256File(at: cachedTemplateZipURL),
               localSha.lowercased() == expectedSha {
                return .zip(url: cachedTemplateZipURL, sha256: expectedSha, label: "zdalny cache v\(manifest.version)")
            }
            if allowNetworkDownload {
                do {
                    let cachedURL = try ensureRemoteTemplateDownloaded(manifest: manifest, allowWhenCancelled: allowWhenCancelled)
                    return .zip(url: cachedURL, sha256: expectedSha, label: "zdalny manifest v\(manifest.version)")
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
        let rawManifestURL = Tuning.macClientManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawManifestURL.isEmpty,
           let manifest = fetchRemoteClientManifest(forceRefresh: false, allowWhenCancelled: allowWhenCancelled) {
            let expectedSha = manifest.templateSha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let zipOpt = FileManager.default.fileExists(atPath: cachedTemplateZipURL.path) ? cachedTemplateZipURL : nil
            return (expectedSha, zipOpt, true)
        }
        if let local = resolveLocalFallbackTemplate() {
            switch local {
            case .zip(let url, let sha, _):
                return (sha, url, false)
            case .appBundle:
                return (nil, nil, false)
            }
        }
        return (nil, nil, false)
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
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można naprawić \(p.appName) — najpierw zamknij wszystkie otwarte okna \(p.title).")
            return
        }

        resetCancelState()

        isBusy = true
        activeBusyProfileId = p.id
        downloadBytesTotal = 0
        progressValue = 0.35
        progressLabel = "Odtwarzanie \(p.appName) z szablonu..."

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.syncBuildBlocking(for: p)
            let hasAppNow = FileManager.default.fileExists(atPath: self.appURL(for: p).path)
            self.resetCancelState()
            DispatchQueue.main.async {
                self.isBusy = false
                self.activeBusyProfileId = nil
                self.progressValue = 0
                self.progressLabel = ""
                self.states[p.id]?.hasAppBundle = hasAppNow
                if ok { completion?() }
            }
        }
    }

    @discardableResult
    func syncBuildBlocking(for p: ServerProfile) -> Bool {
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

        guard let templateSource = resolveActiveTemplate(allowNetworkDownload: true, forceRefreshManifest: true, allowWhenCancelled: false) else {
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
        case .zip(let zipURL, _, let label):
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
        case .appBundle(let embApp, let label):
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

            plistDict["CFBundleIdentifier"] = p.bundleId
            plistDict["CFBundleDisplayName"] = p.displayName
            plistDict["CFBundleName"] = p.displayName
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

        if let sha = templateSource.sha256, !sha.isEmpty {
            updateMeta { meta in
                meta.installedTemplateSha256[p.id] = sha.lowercased()
            }
        }

        writeRuntimeOptionsConfig(for: p)
        applyRuntimeClientIcon(for: p)

        log("OK: Gotowe \(p.displayName) (\(p.appName) • Game Mode ON • podpisano)")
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
