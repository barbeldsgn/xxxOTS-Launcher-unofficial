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
                    if isInside(dstURL, root: destRoot) && fm.fileExists(atPath: dstURL.path) {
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

    func restoreOfficialXxxotsrcIfAvailable(for p: ServerProfile) {
        let fm = FileManager.default
        let destRoot = folderURL(for: p)
        guard fm.fileExists(atPath: destRoot.appendingPathComponent("init.lua").path) else { return }

        guard let configURL = try? validatedHTTPSURL(p.launcherJsonURL),
              let cfgData = try? fetchWithRetry(url: configURL, allowWhenCancelled: true),
              let decoded = try? JSONDecoder().decode(LauncherConfigJSON.self, from: cfgData),
              let fUrl = decoded.otclient.filesUrl,
              let zipURL = try? validatedHTTPSURL(decoded.otclient.url),
              let manifest = try? fetchGzipManifest(from: fUrl, expectedSha256: decoded.otclient.filesSha256, allowWhenCancelled: true),
              let entry = manifest.files.first(where: { $0.p.replacingOccurrences(of: "\\", with: "/").lowercased() == "mods/xxxotsrc.lua" }) else {
            return
        }

        let dstURL = destRoot.appendingPathComponent("mods/xxxotsrc.lua")
        guard isInside(dstURL, root: destRoot) else { return }

        do {
            try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if entry.s == 0 {
                if entry.h.lowercased() == Tuning.emptySHA256 {
                    try Data().write(to: dstURL, options: .atomic)
                    log("BarbelMods (\(p.title)): przywrócono podstawowy mods/xxxotsrc.lua z manifestu serwera.")
                }
                return
            }
            let cdnURL = httpClient.resolve(zipURL)
            let endOffset = entry.o + Int64(entry.c) - 1
            let slice = try fetchWithRetry(
                url: cdnURL,
                resolveSourceURL: zipURL,
                range: (entry.o, endOffset),
                maxBytes: Int64(entry.c),
                allowWhenCancelled: true
            )
            let rawData: Data
            if entry.m == 0 {
                rawData = slice
            } else if entry.m == 8 {
                guard let inflated = inflateRawDeflate(slice, expectedSize: entry.s) else { return }
                rawData = inflated
            } else {
                return
            }
            guard sha256Data(rawData).lowercased() == entry.h.lowercased() else { return }
            try rawData.write(to: dstURL, options: .atomic)
            log("BarbelMods (\(p.title)): przywrócono podstawowy mods/xxxotsrc.lua z manifestu serwera.")
        } catch {
            log("OSTRZEŻENIE BarbelMods (\(p.title)): nie udało się przywrócić podstawowego mods/xxxotsrc.lua: \(error.localizedDescription)")
        }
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

        applyAndSaveAppOptions(opts)
        let updatedRules = removeSharedRules
            ? newProtection.removingBarbelModsRules()
            : newProtection.ensuringBarbelModsRules()
        saveLocalProtectionRules(updatedRules)

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            for p in targetProfiles {
                let destRoot = self.folderURL(for: p)
                let barbelDir = destRoot.appendingPathComponent("mods/barbel_mods", isDirectory: true)
                let rcURL = destRoot.appendingPathComponent("mods/xxxotsrc.lua")
                let stateURL = self.barbelModsStateURL(for: p)

                if isInside(barbelDir, root: destRoot) && fm.fileExists(atPath: barbelDir.path) {
                    try? fm.removeItem(at: barbelDir)
                }
                if isInside(rcURL, root: destRoot) && fm.fileExists(atPath: rcURL.path) {
                    try? fm.removeItem(at: rcURL)
                }
                if fm.fileExists(atPath: stateURL.path) {
                    try? fm.removeItem(at: stateURL)
                }

                self.restoreOfficialXxxotsrcIfAvailable(for: p)
            }

            if removeSharedRules {
                self.log("SUKCES BarbelMods (\(targetNames)): usunięto pliki nakładki, reguły ochrony oraz przywrócono podstawowy plik mods/xxxotsrc.lua.")
            } else {
                self.log("SUKCES BarbelMods (\(targetNames)): usunięto pliki nakładki i przywrócono podstawowy mods/xxxotsrc.lua (wspólne reguły ochrony zachowano dla drugiego serwera).")
            }
            DispatchQueue.main.async {
                self.refreshAll(includeLauncherUpdate: false)
                completion(true)
            }
        }
    }

}
