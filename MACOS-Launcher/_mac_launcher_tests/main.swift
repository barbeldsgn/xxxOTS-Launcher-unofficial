import Foundation

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print((condition ? "OK    " : "BŁĄD  ") + name)
    if !condition { failures += 1 }
}

let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("xxxots-tests-\(UUID().uuidString)", isDirectory: true)
defer { try? fm.removeItem(at: tmp) }

@discardableResult
func write(_ text: String, _ rel: String, in root: URL) -> URL {
    let url = root.appendingPathComponent(rel)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(text.utf8).write(to: url)
    return url
}
func read(_ rel: String, in root: URL) -> String? {
    try? String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
}

// MARK: Reguły ochrony

let validRules = #"{"version":4,"do_not_modify":["config.ini"],"do_not_delete":["mods/**"]}"#
check((try? ProtectionRuleSet.decode(from: Data(validRules.utf8)))?.doNotModify == ["config.ini"], "reguły: poprawny plik")
check((try? ProtectionRuleSet.decode(from: Data([0xEF, 0xBB, 0xBF]) + Data(validRules.utf8))) != nil, "reguły: plik z BOM")
do {
    _ = try ProtectionRuleSet.decode(from: Data("{\n\"version\": 4,\n\"do_not_modify\": [\"a\" \"b\"]\n}".utf8))
    check(false, "reguły: brak przecinka jest błędem")
} catch {
    check(ProtectionRuleSet.describeReadError(error).contains("linii 3"), "reguły: błąd wskazuje linię (\(ProtectionRuleSet.describeReadError(error)))")
}

let base = ProtectionRuleSet(doNotDelete: ["mods/**"], doNotModify: ["config.ini", "a.lua"])
let disk = ProtectionRuleSet(doNotDelete: ["mods/**"], doNotModify: ["config.ini", "a.lua", "z-edytora.lua"])
var edited = base
edited.doNotModify = ["config.ini", "z-okna.lua"]
let merged = disk.applyingEdits(base: base, edited: edited)
check(Set(merged.doNotModify) == ["config.ini", "z-edytora.lua", "z-okna.lua"], "reguły: łączy zmiany z edytora i z okna")
check(disk.applyingEdits(base: base, edited: base) == disk, "reguły: bez zmian w oknie wygrywa plik")
check(merged.applyingEdits(base: base, edited: merged).matchesSemantically(merged), "reguły: ponowne łączenie nic nie psuje")
var moved = base
moved.doNotModify = ["config.ini"]
moved.doNotDelete = ["mods/**", "a.lua"]
let movedResult = disk.applyingEdits(base: base, edited: moved)
check(movedResult.doNotDelete.contains("a.lua") && !movedResult.doNotModify.contains("a.lua"), "reguły: przeniesienie między listami")

check(matchesProtectionGlob("mods/barbel_mods/a/b.lua", pattern: "mods/barbel_mods/**"), "glob: podfoldery")
check(matchesProtectionGlob("data/x/map.otmm", pattern: "**/*.otmm"), "glob: rozszerzenie w podfolderze")
check(!matchesProtectionGlob("modules/a.lua", pattern: "mods/**"), "glob: inny folder")
check(ProtectionRuleSet.builtInDefaults.protectsFromDeletion("mods/xxxotsrc.lua"), "domyślne reguły chronią xxxotsrc.lua")

// MARK: Ścieżki, adresy i wersje

check(sanitizeRelativePath("a/../../b") == nil, "ścieżka: blokada ..")
check(sanitizeRelativePath("C:/x") == nil, "ścieżka: blokada dysku")
check(sanitizeRelativePath("data\\a.txt") == "data/a.txt", "ścieżka: ukośniki Windows")
check(normalizeBarbelModsRelPath("barbel_mods/loader.lua") == "mods/barbel_mods/loader.lua", "BarbelMods: ścieżka")
check(normalizeBarbelModsRelPath("init.lua") == nil, "BarbelMods: plik spoza nakładki")

let updatePrefixes = Tuning.allowedLauncherUpdateURLPrefixes
check(isAllowedHTTPSURL("https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/download/v1.2.6/XXXOTS-Launcher-macOS.zip", allowedPrefixes: updatePrefixes), "samoaktualizacja: właściwy adres")
check(!isAllowedHTTPSURL("https://example.com/XXXOTS-Launcher-macOS.zip", allowedPrefixes: updatePrefixes), "samoaktualizacja: obcy serwer")

for name in ["XXXOTS-OTClient", "XXXOTSULTRA-OTClient"] {
    check(isAllowedClientFolderName(name), "folder dozwolony: \(name)")
}
for name in ["Documents", "XXXOTS Launcher for MacOS.app", "XXXOTS", "XXXOTS-OTClient/..", ".mac_template_cache"] {
    check(!isAllowedClientFolderName(name), "folder odrzucony: \(name)")
}

check(compareSemver("1.2.10", "1.2.9") > 0, "wersje: 1.2.10 > 1.2.9")
check(compareSemver("v1.2.6", "1.2.6") == 0, "wersje: prefiks v")

// MARK: Folder klienta i stare moduły

let client = tmp.appendingPathComponent("client", isDirectory: true)
write("x", "init.lua", in: client)
write("x", "modules/game_a/a.lua", in: client)
write("x", "modules/game_old/old.lua", in: client)
write("x", "modules/game_mine/mine.lua", in: client)
write("x", "data/extra.png", in: client)
check(looksLikeClientFolder(client, appNames: []), "folder klienta rozpoznany")
let foreign = tmp.appendingPathComponent("foreign", isDirectory: true)
write("x", "praca.docx", in: foreign)
check(!looksLikeClientFolder(foreign, appNames: ["XXXOTS Long.app"]), "obcy folder odrzucony")

let manifestPaths = ["init.lua", "modules/game_a/a.lua", "modules/game_b/b.lua"]
let mineRules = ProtectionRuleSet(doNotDelete: ["modules/game_mine/**"])
check(findStaleModuleFiles(manifestPaths: manifestPaths, root: client, rules: mineRules) == ["modules/game_old/old.lua"], "stare moduły: tylko niechronione z modules/")
check(findStaleModuleFiles(manifestPaths: [], root: client, rules: mineRules).isEmpty, "stare moduły: pusty manifest nic nie usuwa")
check(findStaleModuleFiles(manifestPaths: ["init.lua", "modules/x.lua"], root: client, rules: ProtectionRuleSet()).isEmpty, "stare moduły: podejrzanie mały manifest nic nie usuwa")

// MARK: Podmiana „wszystko albo nic” i kopie

let root = tmp.appendingPathComponent("commit", isDirectory: true)
write("stary-a", "a.lua", in: root)
write("stary-b", "b.lua", in: root)
let stagedA = write("nowy-a", "stage/a", in: root)
do {
    try commitStagedFiles(
        [StagedFile(staged: stagedA, destination: root.appendingPathComponent("a.lua")),
         StagedFile(staged: root.appendingPathComponent("stage/brak"), destination: root.appendingPathComponent("b.lua"))],
        removing: [], backupDir: root.appendingPathComponent("backup1"))
    check(false, "podmiana: brakujący plik jest błędem")
} catch {
    check(read("a.lua", in: root) == "stary-a" && read("b.lua", in: root) == "stary-b", "podmiana: błąd przywraca poprzednie pliki")
}
let stagedA2 = write("nowy-a", "stage/a2", in: root)
let stagedC = write("nowy-c", "stage/c", in: root)
try commitStagedFiles(
    [StagedFile(staged: stagedA2, destination: root.appendingPathComponent("a.lua")),
     StagedFile(staged: stagedC, destination: root.appendingPathComponent("sub/c.lua"))],
    removing: [root.appendingPathComponent("b.lua")], backupDir: root.appendingPathComponent("backup2"))
check(read("a.lua", in: root) == "nowy-a" && read("sub/c.lua", in: root) == "nowy-c" && read("b.lua", in: root) == nil, "podmiana: komplet zmian")

let corrupt = write("{zepsuty", "opcje.json", in: tmp)
let first = backupCorruptFile(at: corrupt)
write("{inny", "opcje.json", in: tmp)
let second = backupCorruptFile(at: corrupt)
check(first != nil && second != nil && first != second && read(first!.lastPathComponent, in: tmp) == "{zepsuty", "kopia uszkodzonego pliku nie nadpisuje poprzedniej")

// MARK: Rozpoznawanie własnych okien gry

let clientDir = tmp.appendingPathComponent("XXXOTS-OTClient", isDirectory: true)
check(isAppBundle(clientDir.appendingPathComponent("XXXOTS Long.app"), directlyIn: clientDir), "gra: paczka z folderu klienta jest własna")
check(!isAppBundle(tmp.appendingPathComponent("test/game/XXXOTS Long.app"), directlyIn: clientDir), "gra: kopia z innego folderu nie jest własna")
check(!isAppBundle(nil, directlyIn: clientDir), "gra: brak ścieżki nie jest własny")

// MARK: Zgodność ustawień

let options = try JSONDecoder().decode(AppPatchOptions.self, from: Data("{}".utf8))
check(options == AppPatchOptions(), "ustawienia: brakujące pola mają wartości domyślne")
let state = try JSONDecoder().decode(BarbelModsLocalState.self, from: Data(#"{"version":"1","updatedAt":"","managedPaths":[]}"#.utf8))
check(state.managedHashes == nil, "stan BarbelMods: stary plik się wczytuje")

print(failures == 0 ? "\nWszystkie testy przeszły." : "\nNieudane testy: \(failures)")
exit(failures == 0 ? 0 : 1)
