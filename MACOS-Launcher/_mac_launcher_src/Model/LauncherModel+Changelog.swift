import Foundation
import AppKit

// MARK: - Pobieranie, cache sesyjny i stan modala Changelooga

extension LauncherModel {
    func isAllowedChangelogURL(_ raw: String) -> Bool {
        isAllowedHTTPSURL(raw, allowedPrefixes: Tuning.allowedChangelogURLPrefixes)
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

            let fetched: (data: Data, statusCode: Int)
            do {
                fetched = try RangeHTTPClient.fetchBounded(
                    url: url,
                    maxBytes: Tuning.maxChangelogBytes,
                    timeout: Tuning.changelogTimeout,
                    extraHeaders: ["Cache-Control": "no-cache"],
                    acceptAnyHTTPStatus: true
                )
            } catch {
                let ns = error as NSError
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    if ns.domain == "HTTP" && ns.code == -2 {
                        self.changelogLoadState = .error("Plik CHANGELOG.md przekracza dozwolony rozmiar.")
                    } else if source == .gameEngine {
                        let fallback = ChangelogMarkdownParser.fallbackGameEngineSection(
                            manifest: remoteManifestSnapshot,
                            localVersion: localVerSnapshot,
                            localBuildDate: localDateSnapshot
                        )
                        self.changelogLoadState = .loaded(fallback)
                    } else {
                        self.changelogLoadState = .error("Nie udało się pobrać listy zmian (\(error.localizedDescription)).")
                    }
                }
                return
            }

            guard (200...299).contains(fetched.statusCode) else {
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
                        self.changelogLoadState = .error("Nie udało się pobrać pliku CHANGELOG.md (HTTP \(fetched.statusCode)).")
                    }
                }
                return
            }

            guard let markdown = String(data: fetched.data, encoding: .utf8) else {
                DispatchQueue.main.async {
                    guard self.changelogLoadGeneration == gen else { return }
                    self.changelogLoadState = .error("Plik CHANGELOG.md ma nieprawidłowe kodowanie.")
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
