import Foundation

// MARK: - Reguly ochrony plikow (schemat v4)

struct ProtectionRuleSet: Codable, Equatable {
    static let currentVersion: Int = 4

    var version: Int = ProtectionRuleSet.currentVersion
    var doNotDelete: [String] = []
    var doNotModify: [String] = []

    enum CodingKeys: String, CodingKey {
        case version
        case doNotDelete = "do_not_delete"
        case doNotModify = "do_not_modify"
    }

    init(version: Int = ProtectionRuleSet.currentVersion, doNotDelete: [String] = [], doNotModify: [String] = []) {
        self.version = version
        self.doNotDelete = doNotDelete
        self.doNotModify = doNotModify
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        doNotDelete = try c.decodeIfPresent([String].self, forKey: .doNotDelete) ?? []
        doNotModify = try c.decodeIfPresent([String].self, forKey: .doNotModify) ?? []
    }

    var totalCount: Int { doNotDelete.count + doNotModify.count }

    static let barbelModsDefaultRules: [String] = [
        "mods/xxxotsrc.lua",
        "mods/barbel_mods/**"
    ]


    static func isLegacyBarbelPattern(_ pattern: String) -> Bool {
        let key = normalizeProtectionPattern(pattern).lowercased()
        return key == "mods/game_barbel"
            || key.hasPrefix("mods/game_barbel/")
    }

    static func isBarbelModsPattern(_ pattern: String) -> Bool {
        let key = normalizeProtectionPattern(pattern).lowercased()
        return key == "mods/xxxotsrc.lua"
            || key == "mods/barbel_mods"
            || key.hasPrefix("mods/barbel_mods/")
    }

    var hasBarbelModsRules: Bool {
        (doNotModify + doNotDelete).contains { ProtectionRuleSet.isBarbelModsPattern($0) }
    }

    /// Domyślne (podstawowe) reguły zapisywane bezpośrednio w protection_rules.local.json,
    /// dzięki czemu gracz może je dowolnie edytować, przełączać lub usuwać.
    /// Uwaga: reguły z `do_not_modify` automatycznie chronią też przed usunięciem.
    static let builtInDefaults = ProtectionRuleSet(
        version: ProtectionRuleSet.currentVersion,
        doNotDelete: [
            "mods/xxx_qol/**",
            "mods/**",
            "screenshots/**"
        ],
        doNotModify: [
            "*.app/**",
            "mac_options.cfg",
            "config.otml",
            "config.ini",
            "hotkeys/**",
            "characterdata/**",
            "minimap/**",
            "**/*.otmm",
            "**/*.otcm",
            "**/*lootlist*",
            "mods/xxxotsrc.lua",
            "mods/barbel_mods/**",
            "data/images/clienticon.png"
        ]
    )

    static let defaultDescriptions: [String: String] = [
        "*.app": "Paczka aplikacji klienta macOS (.app) budowana przez launcher",
        "*.app/**": "Pliki paczki aplikacji klienta macOS (.app) — chroni lokalny plik uruchomieniowy gry",
        "mac_options.cfg": "Opcje launchera macOS (klawisze, mysz, autologin, MC) przekazywane do gry",
        "config.otml": "Główny plik ustawień klienta: hotkeye, okna, czat, grafika i preferencje gracza",
        "config.ini": "Dodatkowy plik konfiguracyjny klienta gry",
        "hotkeys/**": "Zapisane profile i zestawy skrótów klawiszowych (hotkeys)",
        "characterdata/**": "Ustawienia per-postać (actionbary, pozycje okien, filtry i profile)",
        "minimap/**": "Folder zapisanej i odkrytej minimapy",
        "**/*.otmm": "Pliki odkrytej minimapy wraz ze znacznikami (.otmm)",
        "**/*.otcm": "Pliki pamięci podręcznej minimapy (.otcm)",
        "**/*lootlist*": "Twoja własna lista filtrów lootu (lootlist / quick loot)",
        "mods/xxxotsrc.lua": "Punkt startowy nakładki BarbelMods — chroniony przed nadpisaniem przez klienta admina",
        "mods/barbel_mods/**": "Nakładka BarbelMods — chroniona przed nadpisaniem i usunięciem przez klienta admina",
        "mods/xxx_qol/**": "Twój pakiet modów QoL (usprawnienia klienta) — chroniony przed usunięciem",
        "mods/**": "Wszystkie własne mody użytkownika — nie zostaną usunięte przy czyszczeniu plików",
        "screenshots/**": "Zapisane zrzuty ekranu z gry",
        "data/images/clienticon.png": "Własna ikona klienta gry"
    ]

    static func clientBinaryBadge(for pattern: String) -> String? {
        let key = normalizeProtectionPattern(pattern).lowercased()
        if key == "*.app" || key == "*.app/**" || key.hasSuffix(".app") || key.hasSuffix(".app/**") {
            return "Klient (.app)"
        }
        if key == "*.exe" || key.hasSuffix(".exe") {
            return "Klient (.exe)"
        }
        return nil
    }

    static func defaultDescription(for pattern: String) -> String? {
        let key = normalizeProtectionPattern(pattern).lowercased()
        if let known = defaultDescriptions[key] {
            return known
        }
        if key == "*.exe" || key.hasSuffix(".exe") {
            return "Pliki wykonywalne klienta (.exe) — chronione przed nadpisaniem i usunięciem"
        }
        return nil
    }

    static func isDefaultPattern(_ pattern: String) -> Bool {
        let key = normalizeProtectionPattern(pattern).lowercased()
        return defaultDescriptions[key] != nil
    }

    /// Łączy brakujące reguły podstawowe z bieżącą listą (zachowując własne reguły gracza).
    func mergingMissingDefaults() -> ProtectionRuleSet {
        var result = ProtectionRuleSet(
            version: ProtectionRuleSet.currentVersion,
            doNotDelete: [],
            doNotModify: []
        )
        var seenMod = Set<String>()
        var seenDel = Set<String>()

        for raw in self.doNotModify + ProtectionRuleSet.builtInDefaults.doNotModify {
            let norm = normalizeProtectionPattern(raw)
            let key = norm.lowercased()
            if !norm.isEmpty && !ProtectionRuleSet.isLegacyBarbelPattern(norm) && seenMod.insert(key).inserted {
                result.doNotModify.append(norm)
            }
        }
        for raw in self.doNotDelete + ProtectionRuleSet.builtInDefaults.doNotDelete {
            let norm = normalizeProtectionPattern(raw)
            let key = norm.lowercased()
            // Nie duplikuj w doNotDelete ścieżki, która już jest w doNotModify
            if !norm.isEmpty && !ProtectionRuleSet.isLegacyBarbelPattern(norm) && !seenMod.contains(key) && seenDel.insert(key).inserted {
                result.doNotDelete.append(norm)
            }
        }
        return result
    }

    /// Reguły „nie zmieniaj” chronią również przed usunięciem.
    func protectsFromDeletion(_ relPath: String) -> Bool {
        (doNotDelete + doNotModify).contains { matchesProtectionGlob(relPath, pattern: $0) }
    }

    /// Nakłada na bieżące reguły (z dysku) tylko te zmiany, które gracz zrobił w oknie ustawień względem `base`.
    func applyingEdits(base: ProtectionRuleSet, edited: ProtectionRuleSet) -> ProtectionRuleSet {
        func keys(_ list: [String]) -> Set<String> {
            Set(list.map { normalizeProtectionPattern($0).lowercased() })
        }
        let baseMod = keys(base.doNotModify), baseDel = keys(base.doNotDelete)
        let editMod = keys(edited.doNotModify), editDel = keys(edited.doNotDelete)
        let changed = baseMod.union(baseDel).union(editMod).union(editDel).filter {
            baseMod.contains($0) != editMod.contains($0) || baseDel.contains($0) != editDel.contains($0)
        }
        guard !changed.isEmpty else { return self }

        func isChanged(_ pattern: String) -> Bool {
            changed.contains(normalizeProtectionPattern(pattern).lowercased())
        }
        var result = self
        result.doNotModify = doNotModify.filter { !isChanged($0) } + edited.doNotModify.filter { isChanged($0) }
        result.doNotDelete = doNotDelete.filter { !isChanged($0) } + edited.doNotDelete.filter { isChanged($0) }
        return result
    }

    static func decode(from raw: Data) throws -> ProtectionRuleSet {
        let bom = Data([0xEF, 0xBB, 0xBF])
        let data = raw.starts(with: bom) ? raw.dropFirst(bom.count) : raw
        return try JSONDecoder().decode(ProtectionRuleSet.self, from: Data(data))
    }

    /// Krótki opis błędu pliku dla gracza (z numerem linii, jeśli jest znany).
    static func describeReadError(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return error.localizedDescription }
        if case .dataCorrupted(let ctx) = decoding {
            let detail = (ctx.underlyingError as NSError?)?.userInfo["NSDebugDescription"] as? String ?? ""
            if let range = detail.range(of: #"line \d+"#, options: .regularExpression) {
                return "błąd zapisu w okolicy linii \(detail[range].dropFirst(5)) (np. brakujący przecinek lub cudzysłów)"
            }
            return "plik nie jest poprawnym JSON (np. brakuje przecinka lub cudzysłowu)"
        }
        return "reguły mają nieprawidłowy format (listy muszą zawierać teksty w cudzysłowach)"
    }

    func ensuringBarbelModsRules() -> ProtectionRuleSet {
        var copy = self
        copy.version = ProtectionRuleSet.currentVersion
        for rule in ProtectionRuleSet.barbelModsDefaultRules {
            let key = normalizeProtectionPattern(rule).lowercased()
            copy.doNotDelete.removeAll { normalizeProtectionPattern($0).lowercased() == key }
            if !copy.doNotModify.contains(where: { normalizeProtectionPattern($0).lowercased() == key }) {
                copy.doNotModify.append(rule)
            }
        }
        return copy
    }

    func removingBarbelModsRules() -> ProtectionRuleSet {
        var copy = self
        copy.version = ProtectionRuleSet.currentVersion
        copy.doNotModify.removeAll { ProtectionRuleSet.isBarbelModsPattern($0) }
        copy.doNotDelete.removeAll { ProtectionRuleSet.isBarbelModsPattern($0) }
        return copy
    }

    var missingDefaultCount: Int {
        let present = Set((doNotModify + doNotDelete).map { normalizeProtectionPattern($0).lowercased() })
        let allDefaults = ProtectionRuleSet.builtInDefaults.doNotModify + ProtectionRuleSet.builtInDefaults.doNotDelete
        return allDefaults.filter { !present.contains(normalizeProtectionPattern($0).lowercased()) }.count
    }

    /// Semantyczne porównanie zbiorów reguł (niezależne od kolejności w tablicy, wielkości liter i wersji schematu).
    func matchesSemantically(_ other: ProtectionRuleSet) -> Bool {
        let modA = Set(doNotModify.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let modB = Set(other.doNotModify.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let delA = Set(doNotDelete.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        let delB = Set(other.doNotDelete.map { normalizeProtectionPattern($0).lowercased() }.filter { !$0.isEmpty })
        return modA == modB && delA == delB
    }
}

func normalizeProtectionPattern(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\\", with: "/")
    while s.hasPrefix("./") { s.removeFirst(2) }
    while s.hasPrefix("/") { s.removeFirst() }
    while s.hasSuffix("/") { s.removeLast() }
    return s
}

private final class ProtectionGlobRegexCache {
    static let shared = ProtectionGlobRegexCache()
    private let lock = NSLock()
    private var cache: [String: NSRegularExpression] = [:]
    private let maxEntries = 512

    private init() {}

    func regex(forNormalizedPattern normPat: String) -> NSRegularExpression? {
        lock.lock()
        if let cached = cache[normPat] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var regexStr = "^"
        let chars = Array(normPat)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "*" {
                if i + 1 < chars.count && chars[i + 1] == "*" {
                    if i + 2 < chars.count && chars[i + 2] == "/" {
                        regexStr += "(?:.*/)?"
                        i += 3
                        continue
                    } else {
                        regexStr += ".*"
                        i += 2
                        continue
                    }
                } else {
                    regexStr += "[^/]*"
                    i += 1
                    continue
                }
            } else if ch == "?" {
                regexStr += "[^/]"
                i += 1
                continue
            } else {
                regexStr += NSRegularExpression.escapedPattern(for: String(ch))
                i += 1
            }
        }
        regexStr += "(?:/.*)?$"

        guard let rx = try? NSRegularExpression(pattern: regexStr, options: [.caseInsensitive]) else {
            return nil
        }

        lock.lock()
        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[normPat] = rx
        lock.unlock()
        return rx
    }
}

func matchesProtectionGlob(_ relPath: String, pattern rawPattern: String) -> Bool {
    let normPath = normalizeProtectionPattern(relPath).lowercased()
    let normPat = normalizeProtectionPattern(rawPattern).lowercased()
    if normPat.isEmpty || normPath.isEmpty { return false }

    if normPath == normPat || normPath.hasPrefix(normPat + "/") {
        return true
    }

    guard let rx = ProtectionGlobRegexCache.shared.regex(forNormalizedPattern: normPat) else {
        return false
    }
    let range = NSRange(normPath.startIndex..<normPath.endIndex, in: normPath)
    return rx.firstMatch(in: normPath, options: [], range: range) != nil
}
