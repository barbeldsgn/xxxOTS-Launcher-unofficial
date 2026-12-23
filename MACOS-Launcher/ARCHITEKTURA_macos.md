# XXXOTS Native macOS Launcher & OTClient — Dokumentacja Architektury (v1.1.0)

> **Wersja publiczna (GitHub):** ten dokument nie zawiera lokalnych ścieżek dyskowych. Lokalna notatka deweloperska ze ścieżkami dysku roboczego znajduje się w ignorowanym przez Git pliku `MACOS-Launcher/ARCHITEKTURA_macos.local.md`.

- **Katalog projektu (repozytorium):** `MACOS-Launcher/`
  - `_mac_launcher_src/main.swift` — źródła launchera SwiftUI/AppKit (jeden plik, `arm64`, macOS 14.0+)
  - `_mac_launcher_src/assets/` — grafiki UI launchera (wspólne źródło m.in. dla `icon_launcher.png`)
  - `XXXOTS Launcher for MacOS.app/` — szablon paczki `.app` (`Info.plist`, ikony `.icns`, opcjonalnie wbudowany `OTClientTemplate.app.zip`)
- **Środowisko uruchomieniowe (zawsze `TRYB PORTABLE`):** dowolny katalog użytkownika zawierający `XXXOTS Launcher for MacOS.app` obok katalogów klientów (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`) oraz opcjonalnego lokalnego cache szablonu (`.mac_template_cache/OTClientTemplate.app.zip`). Launcher nie uruchamia lokalnej kompilacji C++ ani zewnętrznych narzędzi budowania — silnik C++ klienta macOS rozwijany jest w osobnym repozytorium i dostarczany jako gotowy szablon `OTClientTemplate.app.zip`.

## 1. Architektura (3 warstwy)

* **Launcher (`XXXOTS Launcher for MacOS.app`, v1.1.0):** działa wyłącznie w trybie **PORTABLE**. Zarządza profilami `long` (`XXXOTS Long`, motyw bursztynowo-pomarańczowy) i `ultra` (`XXXOTS ULTRA`, motyw zielony), posiada pełnoekranowy **flow startowy i delta self-updater** (`celebration` → `checking` → `offline` / `updateAvailable` → `updating` → `ready`), wykonuje **HTTP Range Delta Update** na podstawie `.files.gz` (z fallbackiem do pełnego `.zip`), obsługuje dwutrybowe uruchamianie gry (**LPM: normalny z modami** / **PPM: czysty klient**), zarządza ochroną plików (`ProtectionRuleSet` v3 + `protection_rules.local.json`), automatycznie uzupełnia bazę **BarbelMods** gdy brakuje plików, rozwiązuje aktywny szablon silnika (`mac_client.json` + lokalny fallback), wykonuje self-heal paczek `.app` (`verifyAppBundleHealth`, `ensureHealthyApp`, przycisk **`Napraw .app`** w `Ustawienia → Zaawansowane`) oraz wspiera **Pełne odinstalowanie**.
* **Silnik klienta macOS (`OTClient` C++ / Objective-C++):** dostarczany z osobnego repozytorium jako przenośny szablon `OTClientTemplate.app.zip`; czyta `mac_options.cfg` (8 kluczy) przy starcie, obsługuje skróty tekstowe (w tym na ekranie logowania *Journey Onwards* i w polach złożonych), dynamiczny pasek tytułu okna (realizowany wyłącznie wewnątrz klienta `game.app`, bez modu launchera `mods/xxx_window_title/`) i blokadę `Control + Strzałki` w trybie MC-safe.
* **Zasoby gry (`data/`, `modules/`, `init.lua`):** pobierane wyłącznie z publicznego manifestu serwera i weryfikowane po SHA-256 bez lokalnej ingerencji w bazowe moduły gry.

## 2. Budowa aplikacji i zdalny manifest szablonu (`mac_client.json`)

* **Launcher (`XXXOTS Launcher for MacOS.app`):**
  * `Contents/MacOS/XXXOTS-Mac-Launcher` — skompilowana binarka Swift (`arm64`, `-O -parse-as-library`, `-target arm64-apple-macos14.0`).
  * `Contents/Info.plist` — metadane aplikacji narzędziowej (`CFBundleShortVersionString = 1.1.0`, `LSMinimumSystemVersion = 14.0`, `LSSupportsGameMode = false`, `GCSupportsGameMode = false`, `LSApplicationCategoryType = public.app-category.utilities`).
  * `Contents/Resources/icon_long.icns`, `icon_ultra.icns`, `Launcher.icns`, `assets/` oraz opcjonalnie `OTClientTemplate.app.zip` (jako lokalny fallback).
* **Deterministyczne rozwiązywanie szablonu `OTClientTemplate.app.zip`:**
  * Stała konfiguracyjna `Tuning.macClientManifestURL` w `_mac_launcher_src/main.swift` wskazuje docelowy manifest JSON (`mac_client.json`):
    ```json
    {
      "version": "1.0.0",
      "arch": "arm64",
      "templateUrl": "https://...",
      "templateSha256": "...",
      "supportedExeSha256": { "long": "...", "ultra": "..." }
    }
    ```
    (`supportedExeSha256` obsługuje opcjonalnie słownik `[String: String]` lub pojedynczy `String`).
  * **1. Zdalny manifest (gdy `macClientManifestURL` jest ustawione):** pobiera `mac_client.json` przez HTTPS, sprawdza `arch == "arm64"`, weryfikuje lokalny cache `.mac_template_cache/OTClientTemplate.app.zip` po `templateSha256`; jeśli plik nie istnieje lub suma jest inna, pobiera go atomowo, sprawdza SHA-256 i usuwa kwarantannę (`xattr -cr`).
  * **2. Lokalny fallback (gdy URL jest pusty lub przy błędzie sieci):** po kolei `.mac_template_cache/OTClientTemplate.app.zip`, `OTClientTemplate.app.zip` obok launchera (`baseDir`) oraz wbudowany `Bundle.main.resourceURL/OTClientTemplate.app.zip` (lub `OTClientTemplate.app`).
* **Klient gry (`XXXOTS Long.app` / `XXXOTS ULTRA.app`) i self-heal:**
  * `verifyAppBundleHealth(for:)` i `ensureHealthyApp(for:)` sprawdzają integralność paczki `.app` oraz zgodność `installedTemplateSha256[p.id]` w `launcher_mac_meta.json` z aktywnym SHA-256 szablonu.
  * Gdy `.app` brakuje, jest uszkodzone albo zmienił się `templateSha256`, launcher automatycznie odtwarza paczkę z aktywnego szablonu, podmienia `Info.plist` (`CFBundleIdentifier`, `CFBundleDisplayName`, `LSSupportsGameMode = true`, `GCSupportsGameMode = true`, `LSMultipleInstancesProhibited = false`) i ikony `.icns`, wykonuje `xattr -cr`, `chmod +x`, `codesign` i `lsregister -f`, zapisuje `installedTemplateSha256[p.id]` oraz wszystkie 8 kluczy do `mac_options.cfg` przed startem gry.
  * Przycisk **`Napraw .app`** (`XXXOTS Long / ULTRA`) znajduje się w zakładce **`Ustawienia → Zaawansowane`** (lewa kolumna narzędzi, obok **`Otwórz reguły`** w jednym wyższym dwukolumnowym rzędzie, bez przewijania lewego panelu; zablokowany gdy serwer nie jest zainstalowany, działa okno gry lub trwa operacja) i ręcznie wykonuje pełne odtworzenie, konfigurację i ponowne podpisanie `.app` z aktywnego szablonu `OTClientTemplate.app.zip`.
* **Pełnoekranowy flow startowy i Delta Self-Updater launchera:**
  * Maszyna stanów `LauncherStartupPhase` (`celebration`, `checking`, `offline`, `updateAvailable`, `updating`, `ready`) w widoku `LauncherSelfUpdateOverlayView` (najwyższa warstwa nad oknem — **brak mignięcia** ekranu głównego przed zakończeniem sprawdzania, ukryty dolny pasek poza stanem `ready`).
  * **Celebracja po restarcie (`celebration`):** po udanej aktualizacji zapisywany jest `pendingUpdateCelebration` w `launcher_mac_meta.json`; po starcie nowej wersji pole jest natychmiast usuwane z dysku, a realna wersja binarki weryfikowana względem `toVersion` (przy niezgodności fałszywa celebracja jest pomijana).
  * **Sprawdzanie sieci i aktualizacji (`checking` / `offline`):** krótki timeout 5 s; przy braku internetu wyświetla pełnoekranowy widok `offline` z przyciskiem `Sprawdź teraz` i automatycznym ponawianiem co 4 s. Gdy `autoCheckLauncherUpdates == false`, launcher nie pobiera `launcher-manifest.json` i wykonuje wyłącznie szybki test łączności.
  * **Aktualizacja różnicowa (`updateAvailable` / `updating`):** korzysta z `launcher-manifest.json` (`zipSize`, `filesUrl`, `filesSha256`), klonuje lokalne `.app` przez APFS Copy-on-Write, pobiera przez **HTTP Range** tylko zmienione pliki z `XXXOTS-Launcher-macOS-arm64.zip` (z fallbackiem do pełnego `.zip`), weryfikuje SHA-256 i wymienia wyłącznie paczkę `XXXOTS Launcher for MacOS.app` (bez ruszania folderów klientów ani konfiguracji). Wyświetla etapy (`Pobieranie zmian...` → `Weryfikacja SHA-256...` → `Instalowanie...` → `Restartowanie...`), postęp w bajtach/MB/s i czerwony przycisk `Anuluj`.
  * **Pominięcie i `--from-game-exit`:** kliknięcie `Pomiń` lub `Anuluj` zapisuje `skippedLauncherVersion` w `launcher_mac_meta.json`, przechodzi do ekranu głównego i pokazuje kompaktową pulsującą pigułkę **`Aktualizacja`** na dolnym pasku obok wersji launchera. Obserwator `relaunchOnClientsClosed` przekazuje `--from-game-exit`, dzięki czemu pominięta wersja nie wyskakuje ponownie pełnoekranowo po wyjściu z gry (a ręczne uruchomienie czyści `skippedLauncherVersion`).

## 3. Tryb normalny (LPM) vs Czysty klient (PPM) i BarbelMods

* **Uruchamianie równoległe (MC):** obie ścieżki uruchamiają niezależne instancje (`createsNewApplicationInstance = true`) bez przenoszenia, usuwania ani zmieniania nazw żadnych plików na dysku:
  * **LPM na „Graj”:** uruchamia klienta ze zmienną środowiskową `XXXOTS_CLEAN="0"` (ładuje **BarbelMods**), z serwerową falą uderzeniową na przycisku (bursztyn dla Long / zieleń dla ULTRA).
  * **PPM na „Graj” (tylko w trybie gotowości do gry):** obsługiwany przez `NonDraggableClickNSView` / `NativeClickOverlay` (blokada systemowego menu kontekstowego); uruchamia klienta z `XXXOTS_CLEAN="1"` (pomija **BarbelMods**), całkowicie odbarwiając przycisk do monochromatycznej, biało-srebrnej animacji z podpisem **`Czysty klient`** i podwójną białą falą uderzeniową.
* **Rozbicie licznika `Otwarte MC`:** kafelki serwerów oraz `RunningClientBreakdown` rozróżniają instancje uruchomione z modami od instancji czystych (`Mody` / `Czysty`).
* **Automatyczny szkielet BarbelMods (`ensureBarbelModsScaffold`):** uruchamiany po aktualizacji plików oraz przed startem gry (wyłącznie gdy istnieje folder klienta z `init.lua`). Jeśli brakuje `mods/game_barbel/`, `mods/xxxotsrc.lua` lub `mods/game_barbel/loader.lua`, tworzy wyłącznie brakujące pliki — istniejących plików użytkownika nigdy nie nadpisuje.

## 4. Co jest potrzebne do kompilacji

* **Lokalnie na macOS (Apple Silicon, macOS 14.0+):** Xcode Command Line Tools (`xcrun swiftc`, `plutil`, `xattr`, `codesign`, `ditto`, `lsregister`).
* **Źródła launchera:** `MACOS-Launcher/_mac_launcher_src/main.swift` oraz zasoby z `MACOS-Launcher/_mac_launcher_src/assets/` i `MACOS-Launcher/XXXOTS Launcher for MacOS.app/Contents/`.
* **Automatyczny build i Release (GitHub Actions):** `.github/workflows/release.yml` (`macos-latest`) kompiluje `main.swift` z `-target arm64-apple-macos14.0`, generuje lub kopiuje `Info.plist` z `LSMinimumSystemVersion = 14.0`, składa czyste `.app` (zarówno z wbudowanym `OTClientTemplate.app.zip`, jak i bez niego), podpisuje ad-hoc (`codesign --force --deep --sign -`), buduje `XXXOTS-Launcher-macOS-arm64.zip` + indeks `.files.gz` do aktualizacji różnicowej, wpisuje rozmiary (`zipSize`, `exeSize`, `patchSize`) oraz sumy SHA-256 do `launcher-manifest.json` i przy tagach `v*` automatycznie publikuje GitHub Release obok wersji Windows.

## 5. Chronione pliki przy aktualizacji (delta)

System ochrony opiera się na strukturze `ProtectionRuleSet` (`currentVersion = 3`, automatyczna migracja starszych plików przez `mergingMissingDefaults()`) oraz dopasowaniu wzorców glob (`matchesProtectionGlob`, bezpiecznym wątkowo przez `protectionLock` / `protectionMirror`):

* **Rozszerzenia bezwarunkowo pomijane:** `*.app`, `*.exe`, `*.dll`, `*.lnk`, `*.pdb`.
* **Wbudowana ochrona binarek i danych gracza (`do_not_modify`):** `*.app`, `*.app/**`, `mac_options.cfg`, `config.otml`, `config.ini`, `hotkeys/**`, `characterdata/**`, `minimap/**`, `**/*.otmm`, `**/*.otcm`, `**/*lootlist*`, `mods/xxxotsrc.lua`, `mods/game_barbel/**`, `mods/xxx_qol/**`, `data/images/clienticon.png`.
* **Reguły użytkownika (`protection_rules.local.json`):** plik JSON w katalogu launchera (schemat `version: 3`, `do_not_modify`, `do_not_delete` — w 100% zgodny z wersją Windows), edytowalny w zakładce **Zaawansowane** lub w zewnętrznym edytorze. Ochrona paczek `.app` (`*.app` / `*.app/**`) jest przypięta i wyróżniona na górze listy aktywnej ochrony.
* **Brak modu tytułu okna po stronie launchera:** dynamiczny tytuł okna jest obsługiwany wyłącznie przez klienta gry (`game.app`), więc launcher nie generuje ani nie synchronizuje `mods/xxx_window_title/`.

## 6. Ustawienia, Log i pliki stanu

Ekran ustawień (`InlineOptionsView`) posiada **trzy zakładki** (`Ogólne`, `Zaawansowane`, `Log`) oraz pełną synchronizację motywu kolorystycznego po zmianie domyślnego serwera (`XXXOTS Long` ↔ `XXXOTS ULTRA`). Dolny pasek okna głównego (widoczny wyłącznie w stanie `ready`) zawiera po lewej wersję launchera oraz opcjonalną pulsującą pigułkę **`Aktualizacja`** (po pominięciu/anulowaniu), na środku logo XXXOTS, a po prawej wyłącznie przycisk **`Ustawienia` / `Wróć`**.

* **Zakładka `Ogólne` (2 kolumny):**
  * **Lewa kolumna — `KLIENT GRY (.app)` (`mac_options.cfg`):** `fix_mouse_scaling`, `custom_mc_force_exit`, `swap_ctrl_cmd`, `keep_cmd_text_shortcuts`, `block_ctrl_arrows` (ze statusem `SkyLight + opcj. PRO` i skrótem do *Dostępności*).
  * **Prawa kolumna — `LAUNCHER I ZACHOWANIE` (`launcher_mac_options.json`):** `enableAnimations`, `reactivateOnClientsClosed`, `autoCheckLauncherUpdates` (domyślnie `true`), `autoCloseOnPlay` z podopcją `relaunchOnClientsClosed` oraz w nagłówku Hero wybór domyślnego serwera (`defaultServerId`) i przełącznik **`Ukryj drugi serwer`** (`singleServerMode`, domyślnie `false`).
* **Tryb jednego serwera (`singleServerMode`), animacja przejścia 2 ↔ 1 i licznik graczy Online:**
  * Gdy `singleServerMode == true`, główny ekran przełącza się w symetryczny układ **`SingleServerMainView`** (wyśrodkowane logo z aurą, tytuł, podtytuł, kapsuła `Online:`, centralny `MainActionButtonView`, pojedynczy rząd `Odśwież / Folder / Odinstaluj` i dolny 5-kolumnowy **`SingleServerTelemetryDockView`** z polami `Status`, `Wersja`, `Rozmiar klienta` / `Patch`, `Ostatni update` i `Klient .app`).
  * Zmiana `singleServerMode` zapisuje jednorazową flagę `pendingLayoutTransition` (`"toSingle"` / `"toDual"`) w `launcher_mac_meta.json`: symetryczna dwuetapowa animacja 2 ↔ 1 (`0.36 s` wyjście + `0.56 s` wejście, bez nakładania się widoków i bez animowanego bluru) z efektem rozpadu/składania cząsteczek (`LayoutDissolveParticlesView`, 38 lekkich iskier i odłamków w kolorze ukrywanego serwera) odtwarza się zarówno po zamknięciu Ustawień, jak i jednorazowo po restarcie launchera (natychmiast kasując flagę na dysku), z pełnym poszanowaniem `enableAnimations`.
  * **Licznik graczy Online (`OnlinePlayersBadgeView`):** asynchroniczne zapytanie w tle (`refreshOnlinePlayers`, timeout 4 s, równolegle przy starcie i kliknięciu `Odśwież`) do lekkiego JSON `https://xxxots.pl/landing-status.php?_t=<ms>` (z parametrem anty-cache) oraz fallbackiem HTML (`https://xxxots.pl/online`, `https://ultra.xxxots.pl/online`); widoczny na kafelkach w trybie 2 serwerów oraz w kapsule Hero w trybie 1 serwera (zielony `#59E66B` + pulsacja dla `> 0`, czerwony `#FF4D4D` + pulsacja dla `0`, szary `Online: —` przy błędzie sieci).
* **Zakładka `Zaawansowane`:**
  * Układ 2-kolumnowy: po lewej (bez przewijania) dodawanie reguł, krótka informacja o trybie **LPM (BarbelMods) / PPM (Czysty klient)** oraz dolny dwukolumnowy rząd wyższych przycisków narzędziowych (**`Napraw .app`** obok **`Otwórz reguły`** `protection_rules.json`); po prawej **`LISTA OCHRONY`** z pigułką podsumowania liczby reguł (`X reguł · Y nie zmieniaj · Z nie usuwaj`) w nagłówku obok tytułu, przypiętym i wyróżnionym blokiem ochrony `.app`, listą reguł podstawowych i użytkownika oraz dwuwariantowym modalem **`Przywróć domyślne`**.
* **Zakładka `Log`:**
  * Pełnoekranowa konsola zdarzeń launchera (z wpisami o trybie uruchomienia `normal / LPM` i `clean / PPM`, sprawdzaniu i delta auto-aktualizacji launchera, tworzeniu szkieletu BarbelMods, pobieraniu/weryfikacji szablonu `.app`, aktualizacjach i czyszczeniem logu).
* **Dolny pasek akcji ustawień:**
  * Po lewej: **`Przywróć domyślne`** i **`Pełne odinstalowanie`** (z potwierdzeniem, weryfikacją uruchomionych procesów oraz czyszczeniem m.in. `launcher_mac_meta.json`, `launcher_update.log` i `.mac_template_cache`).
  * Na środku (tylko przy zmianach): animowany przycisk **`Zapisz i sprawdź .app`**.
* **Metadane, cache i logi:** `launcher_mac_meta.json` (wstecznie kompatybilne `installedTemplateSha256`, `pendingUpdateCelebration`, `skippedLauncherVersion`, `pendingLayoutTransition`), `launcher_mac_options.json` (`singleServerMode`), `launcher_otc_xxx.json`, `launcher_otc_ultra.json`, `protection_rules.local.json`, `launcher_update.log`, `.mac_template_cache/OTClientTemplate.app.zip`.

## 7. Kluczowe elementy `main.swift`

* **Modele i sieć:** `LauncherConfigJSON`, `OTClientConfigJSON`, `FileManifestJSON`, `RemoteFileEntry`, `MacClientManifestJSON`, `SupportedExeSha256Value`, `LauncherManifestJSON`, `LauncherMacOSAssetJSON` (`zipSize`), `LauncherUpdateInfo` (`downloadBytes`), `PendingUpdateCelebration`, `LauncherStartupPhase`, `MacMetaJSON` (z wstecznie kompatybilnym `decodeIfPresent`, w tym `pendingLayoutTransition`), `AppPatchOptions` (`singleServerMode`), `ServerRuntimeState` (`onlinePlayers`), `ProtectionRuleSet` (v3), `RunningClientBreakdown`, `matchesProtectionGlob`, `RangeBatch` (grupowanie do 8 MB, max przerwa 64 KB), `gunzipInMemory`, `inflateRawDeflate`, `sha256File`.
* **Kontroler i UI:** `LauncherModel` (`runStartupCheck`, `checkForLauncherUpdate`, `applyLauncherUpdate`, `skipLauncherUpdate`, `cancelLauncherUpdate`, `reopenLauncherUpdateScreen`, `refreshAll`, `refreshOnlinePlayers`, `applyAndSaveAppOptions`, `clearPendingLayoutTransition`, `updateFiles`, `ensureBarbelModsScaffold`, `resolveActiveTemplate`, `fetchRemoteClientManifest`, `ensureRemoteTemplateDownloaded`, `syncBuild`, `launchClient(for:cleanMode:)`, `uninstallClient`, `fullUninstall`, `saveLocalProtectionRules`, `openLocalProtectionFile`, `verifyAppBundleHealth`, `ensureHealthyApp`), `ContentView`, `LauncherSelfUpdateOverlayView`, `ServerTileView`, `SingleServerMainView`, `SingleServerTelemetryDockView`, `OnlinePlayersBadgeView`, `LayoutDissolveParticlesView`, `MainActionButtonView`, `NonDraggableClickNSView` / `NativeClickOverlay` (obsługa LPM + PPM), `ExeProgressBarView`, `InlineOptionsView`, `SaveHeroButtonView`, `WindowConfigurator`.
