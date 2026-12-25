import Foundation

extension LauncherModel {
    // MARK: - Licznik graczy online

    private struct LandingStatusEntryJSON: Decodable {
        let online: Bool?
        let players: Int?
    }

    private struct LandingStatusResponseJSON: Decodable {
        let xxx: LandingStatusEntryJSON?
        let ultra: LandingStatusEntryJSON?
    }

    private static let onlineCountSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 5.0
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    private static func mapLandingEntry(_ entry: LandingStatusEntryJSON?) -> Int? {
        guard let e = entry else { return nil }
        if e.online == false { return 0 }
        guard let p = e.players, p >= 0, p <= 50_000 else { return nil }
        return p
    }

    private static func syncFetchText(urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) XXXOTS-Launcher/\(Tuning.currentLauncherVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let sem = DispatchSemaphore(value: 0)
        var result: String? = nil
        let task = onlineCountSession.dataTask(with: req) { data, response, _ in
            defer { sem.signal() }
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data, let text = String(data: data, encoding: .utf8) {
                result = text
            }
        }
        task.resume()
        if sem.wait(timeout: .now() + 4.5) == .timedOut {
            task.cancel()
            return nil
        }
        return result
    }

    static func parseOnlinePlayersHTML(_ html: String) -> Int? {
        let patterns = [
            #"players-count["'][^>]*>\s*(\d{1,5})"#,
            #"(?:players\s+online|graczy\s+online|players_online|online\s*:)[^0-9]{0,48}(\d{1,5})"#
        ]
        let nsHtml = html as NSString
        let fullRange = NSRange(location: 0, length: nsHtml.length)
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = rx.firstMatch(in: html, options: [], range: fullRange),
               match.numberOfRanges > 1 {
                let numStr = nsHtml.substring(with: match.range(at: 1))
                if let val = Int(numStr), val >= 0, val <= 50_000 {
                    return val
                }
            }
        }
        let lower = html.lowercased()
        if lower.contains("is-offline") || lower.contains("server offline") || lower.contains("serwer offline") {
            return 0
        }
        return nil
    }

    func refreshOnlinePlayers() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var longCount: Int? = nil
            var ultraCount: Int? = nil
            let ts = Int(Date().timeIntervalSince1970 * 1000)

            if let jsonText = Self.syncFetchText(urlString: "https://xxxots.pl/landing-status.php?_t=\(ts)"),
               let jsonData = jsonText.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(LandingStatusResponseJSON.self, from: jsonData) {
                longCount = Self.mapLandingEntry(parsed.xxx)
                ultraCount = Self.mapLandingEntry(parsed.ultra)
            }

            if longCount == nil, let html = Self.syncFetchText(urlString: "https://xxxots.pl/online?_t=\(ts)") {
                longCount = Self.parseOnlinePlayersHTML(html)
            }
            if ultraCount == nil, let html = Self.syncFetchText(urlString: "https://ultra.xxxots.pl/online?_t=\(ts)") {
                ultraCount = Self.parseOnlinePlayersHTML(html)
            }

            DispatchQueue.main.async {
                guard let self = self else { return }
                self.states["long"]?.onlinePlayers = longCount
                self.states["ultra"]?.onlinePlayers = ultraCount
            }
        }
    }

}
