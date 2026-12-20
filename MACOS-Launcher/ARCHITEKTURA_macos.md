# XXXOTS Native macOS Launcher & OTClient — Dokumentacja Architektury (v3.0)

- **Katalog główny:** `/Volumes/WD_Black SN850x/baza/XXXOTS/`
- **Środowisko produkcyjne / gry:** `XXXOTS-Launcher/` (`XXXOTS Launcher for MacOS.app`, `XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`)
- **Środowisko deweloperskie:** `kompilacja/`
  - `klient_cpp/` — źródła silnika C++/Objective-C++ (`OTClient 4.2`) oraz katalog kompilacji `build/macos-release`
  - `launcher_swift/main.swift` — źródła launchera SwiftUI/AppKit
  - `skrypty/build_all.sh` — główny skrypt budujący (z opcjonalnym `--apply-fixes` używanym jednorazowo)
  - `backup/` — kopie zapasowe szablonów `OTClientTemplate_*.app.zip`
  - `dokumentacja/` — notatki i dokumentacja

## 1. Architektura (3 warstwy)

* **Launcher (`XXXOTS Launcher for MacOS.app`, v3.0):** zarządza profilami `long` i `ultra`, wykonuje HTTP Range Delta Update na podstawie `.files.gz`, obsługuje wbudowaną i ręczną ochronę plików (`protection_rules.local.json`), pilnuje stanu paczek `.app` (`verifyAppBundleHealth`, przycisk **`Napraw .app`**) oraz pozwala na **Pełne odinstalowanie** obu klientów i launchera.
* **Silnik klienta macOS (`OTClient` C++ / Objective-C++):** czyta `mac_options.cfg` przy starcie, obsługuje skróty tekstowe (w tym na ekranie logowania *Journey Onwards* i w polach złożonych), wyśrodkowany pasek tytułu (`Nick • LvlVoc • Serwer`) i blokadę `Control + Strzałki` w trybie MC-safe.
* **Zasoby gry (`data/`, `modules/`, `init.lua`):** pobierane z repozytorium serwera i weryfikowane po SHA-256 bez lokalnego psucia bazowych modułów.

## 2. Budowa aplikacji

* **Launcher (`XXXOTS Launcher for MacOS.app`):**
  * `Contents/MacOS/XXXOTS-Mac-Launcher` — skompilowana binarka Swift (`arm64`, `-O -parse-as-library`).
  * `Contents/Info.plist` — metadane aplikacji narzędziowej (`LSSupportsGameMode = false`, `GCSupportsGameMode = false`, `LSApplicationCategoryType = public.app-category.utilities`).
  * `Contents/Resources/OTClientTemplate.app.zip` — przenośny szablon silnika C++.
  * `Contents/Resources/icon_long.icns`, `icon_ultra.icns`, `Launcher.icns` oraz `assets/` — ikony i grafiki UI.
* **Klient gry (`XXXOTS Long.app` / `XXXOTS ULTRA.app`):**
  * Budowany/naprawiany (przycisk **`Napraw .app`**) z szablonu `OTClientTemplate.app.zip` do katalogu roboczego, z podmianą `Info.plist` (`CFBundleIdentifier`, `CFBundleDisplayName`, `LSSupportsGameMode = true`, `GCSupportsGameMode = true`, `LSMultipleInstancesProhibited = false`), ikon `.icns`, `xattr -cr`, `chmod +x`, `codesign` i `lsregister -f`.
  * W trybie DEV (gdy wykryto `build/macos-release`) **`Napraw .app`** dodatkowo uruchamia `ninja` i odświeża szablon portable.
  * W przełączniku `Command + Tab` macOS opiera nazwę przede wszystkim na nazwie pliku `.app` na dysku.

## 3. Co jest potrzebne do kompilacji

* **Źródła C++:** `kompilacja/klient_cpp/` (ze skonfigurowanym katalogiem `build/macos-release` pod `ninja`).
* **Źródła launchera:** `kompilacja/launcher_swift/main.swift`.
* **Narzędzia systemowe:** `xcrun swiftc`, `ninja`, `ditto`, `plutil`, `xattr`, `codesign`, `lsregister`.
* **Skrypt główny:** `kompilacja/skrypty/build_all.sh` (flagę `--apply-fixes` stosuj tylko jednorazowo przy wdrażaniu poprawek z zewnątrz).

## 4. Chronione pliki przy aktualizacji (delta)

System ochrony opiera się na strukturze `ProtectionRuleSet` oraz dopasowaniu wzorców glob (`matchesProtectionGlob`, bezpiecznym wątkowo w `computeNeededEntries` przez `protectionLock` / `protectionMirror`):

* **Rozszerzenia bezwarunkowo pomijane:** `*.app`, `*.exe`, `*.dll`, `*.lnk`, `*.pdb`.
* **Wbudowana ochrona danych gracza (nie nadpisywane, gdy istnieją na dysku):** `*.app`, `*.app/**`, `mac_options.cfg`, `config.otml`, `config.ini`, `hotkeys/**`, `characterdata/**`, `minimap/**`, `**/*.otmm`, `**/*.otcm`, `**/*lootlist*`, `mods/xxxotsrc.lua`, `mods/xxx_qol/**`, `mods/xxx_window_title/**`, `data/images/clienticon.png`.
* **Reguły użytkownika (`protection_rules.local.json`):** plik JSON w katalogu launchera (schemat `version`, `do_not_modify`, `do_not_delete` — w 100% zgodny z wersją Windows), edytowalny bezpośrednio w zakładce **Zaawansowane** lub w zewnętrznym edytorze.

## 5. Ustawienia i pliki stanu

Ekran ustawień (`InlineOptionsView`) posiada dwie zakładki oraz pełną synchronizację motywu kolorystycznego (wybór `Domyślny serwer: XXXOTS Long / XXXOTS ULTRA` zmienia kolory całego ekranu ustawień, kontrolek, przycisku `Wróć` oraz tła launchera):

* **Zakładka `Ogólne` (2 kolumny):**
  * **Lewa kolumna — `KLIENT GRY (.app)` (`mac_options.cfg`):** `fix_mouse_scaling`, `custom_mc_force_exit`, `swap_ctrl_cmd`, `keep_cmd_text_shortcuts`, `block_ctrl_arrows` (ze statusem `SkyLight + opcj. PRO` i skrótem do *Dostępności*).
  * **Prawa kolumna — `LAUNCHER I ZACHOWANIE` (`launcher_mac_options.json`):** `enableAnimations`, `reactivateOnClientsClosed`, `autoCloseOnPlay` z wciętą podopcją `relaunchOnClientsClosed` oraz `defaultServerId` w nagłówku Hero.
* **Zakładka `Zaawansowane`:**
  * Pełnoszerokościowy edytor **`OCHRONA PLIKÓW I FOLDERÓW`** (`protection_rules.local.json`): dodawanie wzorców (`Nie zmieniaj` / `Nie usuwaj`), lista aktywnych reguł z usuwaniem (`✕`), przycisk otwierania pliku JSON oraz rozwijany podgląd wbudowanych reguł domyślnych.
* **Dolny pasek akcji ustawień:**
  * Po lewej: **`Przywróć domyślne`** oraz od razu widoczny **`Pełne odinstalowanie`** (z oknem potwierdzenia, weryfikacją czy gra nie jest uruchomiona i bezpiecznym sprawdzeniem katalogu przed usunięciem obu klientów, konfiguracji i launchera).
  * Na środku (tylko przy zmianach): animowany przycisk **`Zapisz i sprawdź .app`** (zapisuje jednocześnie `launcher_mac_options.json`, `mac_options.cfg` i `protection_rules.local.json`).
* **Metadane i logi:** `launcher_mac_meta.json`, `launcher_otc_xxx.json`, `launcher_otc_ultra.json`, `protection_rules.local.json`, `launcher_update.log`.

## 6. Kluczowe elementy `main.swift` i C++

* **Modele i sieć (`main.swift`):** `LauncherConfigJSON`, `OTClientConfigJSON`, `FileManifestJSON`, `RemoteFileEntry`, `ProtectionRuleSet`, `matchesProtectionGlob`, `RangeBatch` (grupowanie do 8 MB, max przerwa 64 KB), `gunzipInMemory`, `inflateRawDeflate`, `sha256File`.
* **Kontroler i UI (`main.swift`):** `LauncherModel` (`refreshAll`, `updateFiles`, `syncBuild` pod przyciskiem **`Napraw .app`**, `launchClient`, `uninstallClient`, `fullUninstall`, `saveLocalProtectionRules`, `openLocalProtectionFile`, `verifyAppBundleHealth`), `ContentView`, `ServerTileView`, `MainActionButtonView`, `ExeProgressBarView`, `InlineOptionsView`, `SaveHeroButtonView`, `WindowConfigurator`.
* **Warstwa C++ (`kompilacja/klient_cpp/`):**
  * `src/framework/platform/cocoawindow.mm`: `otclientFixMacOSWorkDir`, obsługa `mac_options.cfg`, pasek tytułu, blokada `Control + Strzałki` (`SkyLight` + opcj. `CGEventTap`).
    * **Poprawka ekranu logowania (*Journey Onwards*) i złożonych pól tekstowych:** `isEditableTextWidgetFocused()` sprawdza każdy węzeł na ścieżce fokusu (obsługuje `HiddenTextQtToggleEdit` z ikoną oka) oraz ma fallback `hasActiveEditableTextEdit()` wykrywający aktywny `UITextEdit` (`isActive()`); w `handleKeyDown()` skróty `⌘/⌃ + A, C, V, X, Z` wymuszają `OTModMode::ForceTextPrimary` także poza światem gry (`!g_otGameOnline`), dzięki czemu `⌘A`/`⌃A` i `⌘V`/`⌃V` działają identycznie przy logowaniu i na czacie w grze.
  * `src/framework/ui/uitextedit.cpp`: naprawa łańcucha fokusu przodków w `UITextEdit::onFocusChange()` uruchamia się również dla `Fw::KeyboardFocusReason` (przełączanie pól klawiszem `Tab`), a nie tylko przy kliknięciu myszką.
  * `cocoaview.mm` oraz hooki stanu postaci w `game.cpp`, `localplayer.cpp` i `protocolgameparse.cpp`.

## 7. Komendy robocze

* **Pełny build (przy zamkniętym launcherze i oknach gry):**
  `"/Volumes/WD_Black SN850x/baza/XXXOTS/kompilacja/skrypty/build_all.sh"`
* **Podpis launchera po ręcznej zmianie zasobów w `Contents/Resources/`:**
  `codesign --force --deep --sign - "/Volumes/WD_Black SN850x/baza/XXXOTS/XXXOTS-Launcher/XXXOTS Launcher for MacOS.app"`
