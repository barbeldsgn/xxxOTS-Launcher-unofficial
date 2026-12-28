import Foundation
import AppKit

extension LauncherModel {
    // MARK: - BarbelMods (nakładka modów SHA-256)

    func barbelModsStateURL(for p: ServerProfile) -> URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("barbel_mods_state_\(p.id).json")
    }

    func loadBarbelModsLocalState(for p: ServerProfile) -> BarbelModsLocalState? {
        let url = barbelModsStateURL(for: p)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BarbelModsLocalState.self, from: data)
    }

    func saveBarbelModsLocalState(_ state: BarbelModsLocalState, for p: ServerProfile) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(state)
            try data.write(to: barbelModsStateURL(for: p), options: .atomic)
        } catch {
            log("BŁĄD zapisu barbel_mods_state_\(p.id).json: \(error.localizedDescription)")
        }
    }

    func invalidateBarbelModsManifestCache() {
        barbelModsManifestLock.lock()
        cachedBarbelModsManifest = nil
        cachedBarbelModsManifestAt = nil
        barbelModsManifestLock.unlock()
    }

    func fetchBarbelModsManifest(forceRefresh: Bool = false, allowWhenCancelled: Bool = false) throws -> BarbelModsManifestJSON {
        if !forceRefresh {
            barbelModsManifestLock.lock()
            if let cached = cachedBarbelModsManifest,
               let ts = cachedBarbelModsManifestAt,
               Date().timeIntervalSince(ts) < 20.0 {
                barbelModsManifestLock.unlock()
                return cached
            }
            barbelModsManifestLock.unlock()
        }

        guard let url = try? validatedHTTPSURL(Tuning.barbelModsManifestURL),
              isAllowedBarbelModsURL(Tuning.barbelModsManifestURL) else {
            throw NSError(domain: "BARBELMODS", code: -10, userInfo: [NSLocalizedDescriptionKey: "Niedozwolony URL manifestu BarbelMods."])
        }

        let data = try fetchWithRetry(
            url: url,
            maxBytes: Tuning.maxBarbelModsManifestBytes,
            allowWhenCancelled: allowWhenCancelled
        )
        let manifest = try JSONDecoder().decode(BarbelModsManifestJSON.self, from: data)

        for entry in manifest.files {
            guard normalizeBarbelModsRelPath(entry.path) != nil else {
                throw NSError(domain: "BARBELMODS", code: -11, userInfo: [NSLocalizedDescriptionKey: "Niedozwolona ścieżka w mods-manifest.json: \(entry.path)"])
            }
            guard isAllowedBarbelModsURL(entry.url) else {
                throw NSError(domain: "BARBELMODS", code: -12, userInfo: [NSLocalizedDescriptionKey: "Niedozwolony host URL w mods-manifest.json: \(entry.url)"])
            }
            guard entry.size >= 0 && entry.size <= Tuning.maxBarbelModsFileBytes else {
                throw NSError(domain: "BARBELMODS", code: -13, userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowy rozmiar pliku w mods-manifest.json: \(entry.path)"])
            }
            let sha = entry.sha256.trimmingCharacters(in: .whitespacesAndNewlines)
            guard sha.count == 64 else {
                throw NSError(domain: "BARBELMODS", code: -14, userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowy SHA-256 w mods-manifest.json: \(entry.path)"])
            }
        }

        barbelModsManifestLock.lock()
        cachedBarbelModsManifest = manifest
        cachedBarbelModsManifestAt = Date()
        barbelModsManifestLock.unlock()
        return manifest
    }

    /// Plik w `barbel_wiki/custom/` zmieniony przez gracza po ostatniej aktualizacji — takich nie nadpisujemy.
    private func isUserModifiedCustomFile(at url: URL, relPath: String, localState: BarbelModsLocalState?) -> Bool {
        guard isBarbelModsUserFile(relPath),
              let installedSha = localState?.managedHashes?[relPath.lowercased()],
              FileManager.default.fileExists(atPath: url.path),
              let actualSha = try? sha256File(at: url) else { return false }
        return actualSha.lowercased() != installedSha.lowercased()
    }

    func makeBarbelModsLocalState(from manifest: BarbelModsManifestJSON, updatedAt: String) -> BarbelModsLocalState {
        var managed: [String] = []
        var hashes: [String: String] = [:]
        for entry in manifest.files {
            guard let rel = normalizeBarbelModsRelPath(entry.path) else { continue }
            managed.append(rel)
            if isBarbelModsUserFile(rel) { hashes[rel.lowercased()] = entry.sha256.lowercased() }
        }
        return BarbelModsLocalState(
            version: manifest.version,
            tag: manifest.tag,
            wikiGenerated: manifest.wikiGenerated,
            updatedAt: updatedAt,
            managedPaths: managed,
            managedHashes: hashes
        )
    }

    func computeBarbelModsDiff(
        manifest: BarbelModsManifestJSON,
        destRoot: URL,
        localState: BarbelModsLocalState?,
        checkCancellation: Bool
    ) -> (needed: [(entry: BarbelModsFileEntry, relPath: String)], stalePaths: [String]) {
        let fm = FileManager.default
        var needed: [(entry: BarbelModsFileEntry, relPath: String)] = []
        var manifestRelSet = Set<String>()

        for entry in manifest.files {
            if checkCancellation && isCancelled() {
                return ([], [])
            }
            guard let relPath = normalizeBarbelModsRelPath(entry.path) else { continue }
            manifestRelSet.insert(relPath.lowercased())

            let dstURL = destRoot.appendingPathComponent(relPath)
            guard isInside(dstURL, root: destRoot) else { continue }

            var needsDownload = true
            if fm.fileExists(atPath: dstURL.path),
               let attrs = try? fm.attributesOfItem(atPath: dstURL.path),
               let fSize = (attrs[.size] as? NSNumber)?.int64Value,
               fSize == entry.size,
               let actualSha = try? sha256File(at: dstURL),
               actualSha.lowercased() == entry.sha256.lowercased() {
                needsDownload = false
            }

            if needsDownload && isUserModifiedCustomFile(at: dstURL, relPath: relPath, localState: localState) {
                needsDownload = false
            }
            if needsDownload {
                needed.append((entry: entry, relPath: relPath))
            }
        }

        var stalePaths: [String] = []
        if let managed = localState?.managedPaths {
            for rawPath in managed {
                guard let relPath = normalizeBarbelModsRelPath(rawPath) else { continue }
                if !manifestRelSet.contains(relPath.lowercased()) {
                    let dstURL = destRoot.appendingPathComponent(relPath)
                    if isInside(dstURL, root: destRoot) && fm.fileExists(atPath: dstURL.path)
                        && !isUserModifiedCustomFile(at: dstURL, relPath: relPath, localState: localState) {
                        stalePaths.append(relPath)
                    }
                }
            }
        }

        return (needed, stalePaths)
    }

    func ensureBarbelModsProtectionRules() {
        let current = currentLocalProtection()
        let updated = current.ensuringBarbelModsRules()
        if !current.matchesSemantically(updated) {
            saveLocalProtectionRules(updated, silent: true)
            log("BarbelMods: automatycznie zabezpieczono mods/xxxotsrc.lua oraz mods/barbel_mods/** w regułach ochrony.")
        }
    }

    private func isBarbelModsXxxotsrcFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 65_536), !data.isEmpty else { return false }
        let content = String(decoding: data, as: UTF8.self).lowercased()
        return content.contains("barbel_mods") || content.contains("barbelmods")
    }

    func hasBarbelModsLeftovers(for serverIds: [String], checkSharedRules: Bool) -> Bool {
        let fm = FileManager.default
        if checkSharedRules && currentLocalProtection().hasBarbelModsRules {
            return true
        }
        let targetSet = Set(serverIds)
        for p in profiles where targetSet.contains(p.id) {
            let dir = folderURL(for: p)
            if fm.fileExists(atPath: dir.appendingPathComponent("mods/barbel_mods").path) {
                return true
            }
            let rcURL = dir.appendingPathComponent("mods/xxxotsrc.lua")
            if fm.fileExists(atPath: rcURL.path), isBarbelModsXxxotsrcFile(at: rcURL) {
                return true
            }
            if fm.fileExists(atPath: barbelModsStateURL(for: p).path) {
                return true
            }
        }
        return false
    }

    /// Zwraca true tylko gdy faktyczne pliki nakładki BarbelMods (`mods/barbel_mods`) lub jej plik stanu istnieją na dysku.
    func hasBarbelModsInstalledFiles(for p: ServerProfile, destRoot: URL? = nil) -> Bool {
        let fm = FileManager.default
        let dir = destRoot ?? folderURL(for: p)
        if fm.fileExists(atPath: dir.appendingPathComponent("mods/barbel_mods").path) {
            return true
        }
        return fm.fileExists(atPath: barbelModsStateURL(for: p).path)
    }

    /// Pobiera oficjalny `mods/xxxotsrc.lua`. Zwraca `nil`, gdy klient serwera nie ma takiego pliku.
    private func fetchOfficialXxxotsrc(for p: ServerProfile) throws -> Data? {
        func failure(_ msg: String) -> NSError {
            NSError(domain: "BARBELMODS", code: -20, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        let cfgData = try fetchWithRetry(url: validatedHTTPSURL(p.launcherJsonURL), allowWhenCancelled: true)
        let otc = try JSONDecoder().decode(LauncherConfigJSON.self, from: cfgData).otclient
        guard let filesUrl = otc.filesUrl else { throw failure("Brak listy plików serwera.") }
        let zipURL = try validatedHTTPSURL(otc.url)
        let manifest = try fetchGzipManifest(from: filesUrl, expectedSha256: otc.filesSha256, allowWhenCancelled: true)
        guard let entry = manifest.files.first(where: { $0.p.lowercased() == "mods/xxxotsrc.lua" }) else { return nil }

        var rawData = Data()
        if entry.s > 0 {
            let slice = try fetchWithRetry(
                url: httpClient.resolve(zipURL),
                resolveSourceURL: zipURL,
                range: (entry.o, entry.o + Int64(entry.c) - 1),
                maxBytes: Int64(entry.c),
                allowWhenCancelled: true
            )
            if entry.m == 0 {
                rawData = slice
            } else if let inflated = inflateRawDeflate(slice, expectedSize: entry.s) {
                rawData = inflated
            } else {
                throw failure("Błąd dekompresji mods/xxxotsrc.lua.")
            }
        }
        guard sha256Data(rawData).lowercased() == entry.h.lowercased() else {
            throw failure("Zły SHA-256 dla mods/xxxotsrc.lua.")
        }
        return rawData
    }

    /// Przenosi nakładkę do Kosza i przywraca oficjalny plik startowy. Zwraca opis wyniku i listę problemów.
    private func removeBarbelModsFiles(for p: ServerProfile) -> (removed: Bool, details: String, problems: [String]) {
        let fm = FileManager.default
        let destRoot = folderURL(for: p)
        let barbelDir = destRoot.appendingPathComponent("mods/barbel_mods", isDirectory: true)
        let rcURL = destRoot.appendingPathComponent("mods/xxxotsrc.lua")
        var problems: [String] = []

        if fm.fileExists(atPath: barbelDir.path) {
            guard isInside(barbelDir, root: destRoot) else {
                return (false, "", ["\(p.title): folder mods/barbel_mods prowadzi poza klienta, więc go nie ruszono."])
            }
            do {
                try fm.trashItem(at: barbelDir, resultingItemURL: nil)
            } catch {
                return (false, "", ["\(p.title): nie udało się przenieść mods/barbel_mods do Kosza (\(error.localizedDescription))."])
            }
        }

        var details = "pliki nakładki są w Koszu"
        if fm.fileExists(atPath: rcURL.path), isInside(rcURL, root: destRoot), isBarbelModsXxxotsrcFile(at: rcURL) {
            do {
                try fm.trashItem(at: rcURL, resultingItemURL: nil)
                if fm.fileExists(atPath: destRoot.appendingPathComponent("init.lua").path) {
                    do {
                        if let official = try fetchOfficialXxxotsrc(for: p) {
                            try official.write(to: rcURL, options: .atomic)
                            details += ", przywrócono oficjalny mods/xxxotsrc.lua"
                        } else {
                            details += " (oficjalny klient nie używa mods/xxxotsrc.lua, więc nie było czego przywracać)"
                        }
                    } catch {
                        problems.append("\(p.title): nie udało się przywrócić oficjalnego mods/xxxotsrc.lua (\(error.localizedDescription)). Gdy wróci sieć, użyj „Sprawdź pliki” w Ustawienia → Aktualizacje.")
                    }
                }
            } catch {
                problems.append("\(p.title): nie udało się przenieść mods/xxxotsrc.lua do Kosza (\(error.localizedDescription)).")
            }
        }

        let stateURL = barbelModsStateURL(for: p)
        if fm.fileExists(atPath: stateURL.path) {
            do {
                try fm.removeItem(at: stateURL)
            } catch {
                problems.append("\(p.title): nie udało się usunąć \(stateURL.lastPathComponent) (\(error.localizedDescription)).")
            }
        }
        return (true, "\(p.title): \(details)", problems)
    }

    func disableBarbelModsAndCleanup(
        for serverIds: [String],
        newOptions: AppPatchOptions,
        newProtection: ProtectionRuleSet,
        removeFiles: Bool,
        completion: @escaping (Bool) -> Void
    ) {
        let targetSet = Set(serverIds)
        let targetProfiles = profiles.filter { targetSet.contains($0.id) }
        let targetNames = targetProfiles.map(\.title).joined(separator: " i ")

        var opts = newOptions
        if targetSet.contains("long") { opts.enableBarbelModsLong = false }
        if targetSet.contains("ultra") { opts.enableBarbelModsUltra = false }
        let removeSharedRules = !opts.anyBarbelModsEnabled

        if !removeFiles {
            let finalRules = opts.anyBarbelModsEnabled ? newProtection.ensuringBarbelModsRules() : newProtection
            applyAndSaveAppOptions(opts)
            saveLocalProtectionRules(finalRules)
            log("BarbelMods (\(targetNames)): wyłączono automatyczne aktualizacje (pozostawiono istniejące pliki i reguły ochrony).")
            refreshAll(includeLauncherUpdate: false)
            completion(true)
            return
        }

        for p in targetProfiles {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                log("BŁĄD BarbelMods: zamknij wszystkie uruchomione okna \(p.title), zanim usuniesz pliki BarbelMods.")
                completion(false)
                return
            }
        }

        guard !hasInvalidProtectionFile() else {
            showProtectionFileAlert = true
            completion(false)
            return
        }
        guard tryAcquireBusy() else {
            showNotice(title: "Nie usunięto BarbelMods", message: "Trwa inna operacja na plikach. Poczekaj, aż się skończy, i spróbuj ponownie.")
            completion(false)
            return
        }

        applyAndSaveAppOptions(opts)
        saveLocalProtectionRules(newProtection.ensuringBarbelModsRules(), silent: true)

        DispatchQueue.global(qos: .userInitiated).async {
            let results = targetProfiles.map { self.removeBarbelModsFiles(for: $0) }
            let allRemoved = results.allSatisfy(\.removed)
            let problems = results.flatMap(\.problems)

            // Reguły zdejmujemy dopiero wtedy, gdy nie ma już czego chronić
            if removeSharedRules && allRemoved {
                self.saveLocalProtectionRules(newProtection.removingBarbelModsRules())
            }
            self.releaseBusy()

            let summary = results.filter(\.removed).map(\.details).joined(separator: "; ")
            if problems.isEmpty {
                self.log("SUKCES BarbelMods (\(targetNames)): \(summary).")
            } else {
                if !summary.isEmpty { self.log("BarbelMods: \(summary).") }
                self.showNotice(title: "BarbelMods usunięto tylko częściowo", message: problems.joined(separator: "\n"))
            }
            DispatchQueue.main.async {
                self.refreshAll(includeLauncherUpdate: false)
                completion(true)
            }
        }
    }

}
