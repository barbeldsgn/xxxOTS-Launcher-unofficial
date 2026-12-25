import Foundation
import AppKit

// MARK: - Pobieranie, cache sesyjny i stan modala Changelooga

extension LauncherModel {
    func isAllowedChangelogURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil else {
            return false
        }
        for prefix in Tuning.allowedChangelogURLPrefixes {
            if trimmed.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    func invalidateChangelogCache() {
        changelogCacheLock.lock()
        changelogRawCache.removeAll()
        changelogCacheLock.unlock()
    }

    func openChangelog(
        source: ChangelogSource,
        targetVersion: String? = nil,
        isUltraAccent: Bool = false
    ) {
        let tab = ChangelogTabItem(source: source, targetVersion: targetVersion)
        openCombinedChangelog(tabs: [tab], initialSource: source, isUltraAccent: isUltraAccent)
    }

    func openCombinedChangelog(
        tabs: [ChangelogTabItem],
        initialSource: ChangelogSource? = nil,
        isUltraAccent: Bool = false
    ) {
        guard !tabs.isEmpty else { return }
        let active = initialSource ?? tabs[0].source
        let req = ChangelogModalRequest(
            tabs: tabs,
            initialSource: active,
            isUltraAccent: isUltraAccent
        )
        DispatchQueue.main.async {
            self.changelogModalRequest = req
            self.activeChangelogSource = active
            self.loadChangelogForActiveTab(forceRefresh: false)
        }
    }

    func selectChangelogTab(_ source: ChangelogSource) {
        DispatchQueue.main.async {
            guard self.changelogModalRequest != nil else { return }
            self.activeChangelogSource = source
            self.loadChangelogForActiveTab(forceRefresh: false)
        }
    }

    func reloadActiveChangelog() {
        DispatchQueue.main.async {
            self.loadChangelogForActiveTab(forceRefresh: true)
        }
    }

    func closeChangelogModal() {
        DispatchQueue.main.async {
            self.changelogLoadGeneration &+= 1
            self.changelogModalRequest = nil
            self.changelogLoadState = .idle
        }
    }

    func openFullChangelogInBrowser(source: ChangelogSource) {
        if let url = URL(string: source.webURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func loadChangelogForActiveTab(forceRefresh: Bool) {
        guard let request = changelogModalRequest else { return }
        let tab = request.tabs.first(where: { $0.source == activeChangelogSource }) ?? request.tabs[0]
        let source = tab.source
        let targetVersion = tab.targetVersion

        changelogLoadGeneration &+= 1
        let gen = changelogLoadGeneration

        if !forceRefresh {
            changelogCacheLock.lock()
            let cached = changelogRawCache[source]
                ?? changelogRawCache.first(where: { $0.key.rawURLString == source.rawURLString })?.value
            changelogCacheLock.unlock()
            if let md = cached,
               let parsed = ChangelogMarkdownParser.parseLatestSection(
                   markdown: md,
                   source: source,
                   targetVersion: targetVersion
               ) {
                self.changelogLoadState = .loaded(parsed)
                return
            }
        }

        self.changelogLoadState = .loading

        let remoteManifestSnapshot = self.remoteGameAppManifest
        let localVerSnapshot = self.localGameAppVersion
        let localDateSnapshot = self.localGameAppBuildDate

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let rawURL = source.rawURLString
            guard self.isAllowedChangelogURL(rawURL), let url = URL(string: rawURL) else {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    self.changelogLoadState = .error("Niedozwolony adres changeloga.")
                }
                return
            }

            var urlReq = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: Tuning.changelogTimeout)
            urlReq.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")
            urlReq.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

            let sem = DispatchSemaphore(value: 0)
            var responseData: Data?
            var httpStatus: Int?
            var fetchError: Error?

            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = Tuning.changelogTimeout
            cfg.timeoutIntervalForResource = Tuning.changelogTimeout + 2.0
            let session = URLSession(configuration: cfg)

            let task = session.dataTask(with: urlReq) { data, resp, err in
                responseData = data
                httpStatus = (resp as? HTTPURLResponse)?.statusCode
                fetchError = err
                sem.signal()
            }
            task.resume()
            _ = sem.wait(timeout: .now() + Tuning.changelogTimeout + 3.0)
            session.invalidateAndCancel()

            if let err = fetchError {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    if source == .gameEngine {
                        let fallback = ChangelogMarkdownParser.fallbackGameEngineSection(
                            manifest: remoteManifestSnapshot,
                            localVersion: localVerSnapshot,
                            localBuildDate: localDateSnapshot
                        )
                        self.changelogLoadState = .loaded(fallback)
                    } else {
                        self.changelogLoadState = .error("Nie udało się pobrać listy zmian (\(err.localizedDescription)).")
                    }
                }
                return
            }

            guard let status = httpStatus, (200...299).contains(status), let data = responseData else {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    if source == .gameEngine {
                        let fallback = ChangelogMarkdownParser.fallbackGameEngineSection(
                            manifest: remoteManifestSnapshot,
                            localVersion: localVerSnapshot,
                            localBuildDate: localDateSnapshot
                        )
                        self.changelogLoadState = .loaded(fallback)
                    } else {
                        let codeText = httpStatus.map { "HTTP \($0)" } ?? "brak odpowiedzi"
                        self.changelogLoadState = .error("Nie udało się pobrać pliku CHANGELOG.md (\(codeText)).")
                    }
                }
                return
            }

            guard Int64(data.count) <= Tuning.maxChangelogBytes,
                  let markdown = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    self.changelogLoadState = .error("Plik CHANGELOG.md przekracza dozwolony rozmiar lub ma nieprawidłowe kodowanie.")
                }
                return
            }

            self.changelogCacheLock.lock()
            for key in [ChangelogSource.launcher, .barbelMods, .gameEngine] where key.rawURLString == rawURL {
                self.changelogRawCache[key] = markdown
            }
            self.changelogCacheLock.unlock()

            if let parsed = ChangelogMarkdownParser.parseLatestSection(
                markdown: markdown,
                source: source,
                targetVersion: targetVersion
            ) {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    self.changelogLoadState = .loaded(parsed)
                }
            } else {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    if source == .gameEngine {
                        let fallback = ChangelogMarkdownParser.fallbackGameEngineSection(
                            manifest: remoteManifestSnapshot,
                            localVersion: localVerSnapshot,
                            localBuildDate: localDateSnapshot
                        )
                        self.changelogLoadState = .loaded(fallback)
                    } else {
                        self.changelogLoadState = .error("Nie znaleziono czytelnej sekcji wersji w pliku CHANGELOG.md.")
                    }
                }
            }
        }
    }
}
