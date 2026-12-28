import Foundation

// MARK: - Bezpieczne operacje na plikach gracza

/// Kopiuje uszkodzony plik obok jako `.bak`, aby nie przepadł przy następnym zapisie.
func backupCorruptFile(at url: URL) -> URL? {
    let fm = FileManager.default
    var target = url.appendingPathExtension("bak")
    var counter = 1
    while fm.fileExists(atPath: target.path) {
        if fm.contentsEqual(atPath: target.path, andPath: url.path) { return target }
        counter += 1
        target = url.appendingPathExtension("bak\(counter)")
    }
    do {
        try fm.copyItem(at: url, to: target)
        return target
    } catch {
        return nil
    }
}

/// Dozwolone nazwy folderu klienta podawane przez serwer, np. `XXXOTS-OTClient` i `XXXOTSULTRA-OTClient`.
func isAllowedClientFolderName(_ name: String) -> Bool {
    guard name.count <= 80 else { return false }
    return name.range(of: #"^XXXOTS[A-Za-z0-9_-]*OTClient[A-Za-z0-9_-]*$"#, options: .regularExpression) != nil
}

/// Sprawdza przed usunięciem, czy folder zawiera klienta gry (albo jest pusty).
func looksLikeClientFolder(_ dir: URL, appNames: [String]) -> Bool {
    guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return false }
    let visible = items.filter { !$0.hasPrefix(".") }
    if visible.isEmpty { return true }
    let markers = Set(["init.lua", "modules", "data", "mods"] + appNames)
    return visible.contains { markers.contains($0) }
}

/// Pliki w `modules/`, których nie ma już w manifeście serwera i których nie chronią reguły gracza.
/// Pusty lub podejrzanie mały manifest nigdy nie powoduje usuwania.
func findStaleModuleFiles(manifestPaths: [String], root: URL, rules: ProtectionRuleSet) -> [String] {
    let known = Set(manifestPaths.map { $0.lowercased() })
    let moduleCount = known.filter { $0.hasPrefix("modules/") }.count
    guard known.contains("init.lua"), moduleCount > 0 else { return [] }

    let modulesURL = root.appendingPathComponent("modules", isDirectory: true)
    let dirVals = try? modulesURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard dirVals?.isDirectory == true, dirVals?.isSymbolicLink != true,
          let enumerator = FileManager.default.enumerator(atPath: modulesURL.path) else { return [] }

    var stale: [String] = []
    for case let sub as String in enumerator {
        guard enumerator.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
        let rel = "modules/\(sub)"
        if rel.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
        if known.contains(rel.precomposedStringWithCanonicalMapping.lowercased()) || known.contains(rel.lowercased()) { continue }
        if rules.protectsFromDeletion(rel) { continue }
        stale.append(rel)
    }
    return stale.count <= moduleCount ? stale.sorted() : []
}

/// Przenosi pliki do jednego folderu, a potem cały folder do Kosza (można je stamtąd odzyskać).
/// Gdy Kosz jest niedostępny, folder zostaje w `holdingParent`, a funkcja zwraca jego adres.
func moveFilesToTrash(_ relPaths: [String], root: URL, holdingParent: URL, folderName: String) throws -> URL? {
    guard !relPaths.isEmpty else { return nil }
    let fm = FileManager.default
    var holding = holdingParent.appendingPathComponent(folderName, isDirectory: true)
    if fm.fileExists(atPath: holding.path) {
        holding = holdingParent.appendingPathComponent("\(folderName) \(UUID().uuidString.prefix(6))", isDirectory: true)
    }
    try fm.createDirectory(at: holding, withIntermediateDirectories: true)

    for rel in relPaths {
        let src = root.appendingPathComponent(rel)
        guard isInside(src, root: root) else { continue }
        let dst = holding.appendingPathComponent(rel)
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: src, to: dst)

        // rmdir usuwa wyłącznie puste foldery
        var parent = (rel as NSString).deletingLastPathComponent
        while parent.contains("/") {
            if rmdir(root.appendingPathComponent(parent).path) != 0 { break }
            parent = (parent as NSString).deletingLastPathComponent
        }
    }

    do {
        try fm.trashItem(at: holding, resultingItemURL: nil)
        return nil
    } catch {
        return holding
    }
}

struct StagedFile {
    let staged: URL
    let destination: URL
}

struct StageRollbackError: LocalizedError {
    let reason: String
    let backupDir: URL
    var errorDescription: String? {
        "\(reason) Nie udało się też przywrócić wszystkich poprzednich plików. Kopie są w folderze \(backupDir.path)."
    }
}

/// Podmienia komplet plików na zasadzie „wszystko albo nic”: po błędzie przywraca poprzedni stan.
func commitStagedFiles(_ files: [StagedFile], removing: [URL], backupDir: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
    var journal: [(destination: URL, backup: URL?)] = []

    func setAside(_ url: URL) throws {
        guard fm.fileExists(atPath: url.path) else {
            journal.append((url, nil))
            return
        }
        let backup = backupDir.appendingPathComponent("\(journal.count)")
        try fm.moveItem(at: url, to: backup)
        journal.append((url, backup))
    }

    do {
        for file in files {
            try fm.createDirectory(at: file.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try setAside(file.destination)
            try fm.moveItem(at: file.staged, to: file.destination)
        }
        for url in removing {
            try setAside(url)
        }
    } catch {
        var rollbackOk = true
        for item in journal.reversed() {
            do {
                if fm.fileExists(atPath: item.destination.path) {
                    try fm.removeItem(at: item.destination)
                }
                if let backup = item.backup {
                    try fm.moveItem(at: backup, to: item.destination)
                }
            } catch {
                rollbackOk = false
            }
        }
        if !rollbackOk {
            throw StageRollbackError(reason: error.localizedDescription, backupDir: backupDir)
        }
        throw error
    }
}

func isBarbelModsUserFile(_ relPath: String) -> Bool {
    relPath.lowercased().hasPrefix("mods/barbel_mods/barbel_wiki/custom/")
}
