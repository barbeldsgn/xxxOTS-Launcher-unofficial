# 📋 Changelog — XXXOTS Launcher

| System | Najnowsza wersja | Data | Link |
| :--- | :---: | :---: | :--- |
| 🍎 **macOS** | `v1.2.1` | 2026-12-25 | [Przejdź do zmian](#v1-2-1) |
| 🪟 **Windows** | `v1.2.1` | 2026-12-25 | [Przejdź do zmian](#v1-2-1) |

---

<a id="v1-2-1"></a>
## 🌐 macOS & Windows — `v1.2.1` [2026-12-25]

**Ujednolicone wydania GitHub Releases (`xxxOTS-Launcher-unofficial-vX.Y.Z`), spójne wykrywanie aktualizacji pod przyciskiem `Odśwież` (1:1 z restartem) oraz sztywna blokada wysokości okna Ustawień na macOS**

### 🌐 Wspólne zmiany (macOS & Windows)

#### 🔧 Zmieniono i naprawiono

* **Wspólne wydania `xxxOTS-Launcher-unofficial-vX.Y.Z` ze wspólnymi plikami (macOS + Windows):**
  * Zamiast osobnych wydań per system workflow `.github/workflows/release.yml` publikuje teraz jeden wspólny **GitHub Release** pod tagiem `vX.Y.Z` i nazwą **`xxxOTS-Launcher-unofficial-vX.Y.Z`** z kompletem paczek (`XXXOTS-Launcher-macOS.zip`, `launcher-macos.files.gz`, `XXXOTS-Launcher-PORTABLE.exe`, `XXXOTS-Launcher.exe`, łatką `.zstpatch` oraz zbiorczym `launcher-manifest.json`).
  * Przy wydaniach jednosystemowych niezmienione paczki drugiej platformy są automatycznie przenoszone do najnowszego wydania (z zachowaniem ich prawdziwych numerów wersji w `launcher-manifest.json`).
* **Przycisk `Odśwież` daje efekt 1:1 jak ponowne uruchomienie launchera:**
  * Ręczne kliknięcie **`Odśwież`** (zarówno w trybie 2 serwerów, jak i 1 serwera) przy dostępnej nowszej wersji launchera otwiera teraz pełnoekranowy widok aktualizacji identycznie jak przy starcie aplikacji.

### 🍎 Tylko macOS

* **Zablokowana wysokość okna Ustawień (`880 × 520`) i poprawiona zakładka `Zaawansowane`:**
  * Zablokowano na sztywno wysokość sekcji głównej oraz dolnego paska stopki, skompaktowano odstępy i wysokości kontrolek w lewej kolumnie **`DODAJ REGUŁĘ I NARZĘDZIA`** oraz dodano bezpieczne przewijanie (`ScrollView`) w kartach **`Zaawansowane`** i **`Aktualizacje`**, całkowicie eliminując wystawanie zawartości poza górną i dolną krawędź okna.
* **Naprawiony pipeline silnika gry `game.app`:**
  * Przeniesiono konfigurację źródeł silnika do `MACOS-Launcher/xxxots-app/upstream.conf`, naprawiono obsługę ścieżek roboczych w `.github/workflows/build-macos-game-engine.yml` oraz zaktualizowano akcje CI do Node.js 24.

### 🪟 Tylko Windows

* **Czysta kompilacja CI bez ostrzeżeń:**
  * Zaktualizowano `vite.config.ts` (`import.meta.dirname`), usunięto nieużywaną stałą z `self_update.rs` oraz zaktualizowano akcje GitHub Actions do Node.js 24.

---

<a id="v1-2-0"></a>
## 🌐 macOS & Windows — `v1.2.0` [2026-12-25]

**Automatyczny aktualizator nakładki BarbelMods (SHA-256), nowa zakładka Ustawienia → Aktualizacje, natywny silnik macOS `game.app` (`game-release`) z Live-Reload 8/8 oraz pełna zielona animacja „Zaktualizowano!”**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano

* **Automatyczny aktualizator nakładki BarbelMods (SHA-256) z osobnymi przełącznikami per serwer:**
  * Dwa niezależne przełączniki: **XXXOTS Long** domyślnie włączony (`enableBarbelModsLong = true`) oraz **XXXOTS ULTRA** domyślnie wyłączony (`enableBarbelModsUltra = false`), wraz z automatyczną migracją starszego ustawienia `enableBarbelMods` i wyraźnym ostrzeżeniem o kompatybilności (nakładka powstaje głównie pod **XXXOTS Long**, więc na **XXXOTS ULTRA** część funkcji może nie działać lub być niepożądana).
  * Pobiera manifest `mods-manifest.json` z repozytorium `barbeldsgn/xxxOTS-Client-unofficial` i niezależnie wylicza diff SHA-256 plików nakładki (`mods/xxxotsrc.lua` oraz `mods/barbel_mods/**`) dla włączonych serwerów — nawet wtedy, gdy bazowy klient admina (Naroxx) jest już w najnowszej wersji.
  * Pobiera wyłącznie brakujące lub zmienione pliki nakładki równolegle (maksymalnie 6 połączeń z retry/backoff i obsługą anulowania), weryfikuje ich sumy SHA-256, zapisuje atomowo, usuwa przestarzałe pliki nakładki i zapisuje stan lokalny w `barbel_mods_state_<server>.json`.
  * Podstawowy aktualizator klienta admina (Naroxx) działa jak dotąd i nie usuwa ani nie nadpisuje plików BarbelMods dzięki automatycznym regułom ochrony.

* **3-opcjowe czyszczenie pozostałości per serwer po wyłączeniu BarbelMods:**
  * Wyłączenie BarbelMods dla wybranego serwera (Long, ULTRA lub obu) i zapisanie ustawień, gdy wykryte zostaną pozostałości, wyświetla okno wyboru wskazujące dokładnie wyłączany serwer:
    * **`Tak, usuń i przywróć`** — usuwa `mods/barbel_mods/`, `mods/xxxotsrc.lua` i plik stanu tylko dla wyłączanego serwera oraz przywraca oryginalny plik serwera z manifestu admina (wspólne reguły ochrony usuwane są wyłącznie wtedy, gdy BarbelMods jest wyłączone na obu serwerach; akcja zablokowana, gdy działa otwarte okno gry danego serwera).
    * **`Nie, zostaw pliki`** — wyłącza wyłącznie automatyczne pobieranie aktualizacji nakładki dla tego serwera bez ruszania plików na dysku.
    * **`Anuluj`** — cofa zapis bez zmian.

* **Nowa zakładka `Aktualizacje` w Ustawieniach (4 zakładki w jednym rzędzie):**
  * Przeniesiono opcję **`Automatyczne aktualizacje launchera`** (z zakładki `Ogólne`) oraz przycisk naprawy klienta (z zakładki `Zaawansowane`) do nowej zakładki **`Aktualizacje`** (`Ogólne` · `Aktualizacje` · `Zaawansowane` · `Log`) obok karty zarządzania nakładką **BarbelMods**.
  * Przycisk naprawy wyświetla teraz wyraźnie nazwę naprawianego serwera (**`Napraw .app / .exe (Long)`** oraz **`Napraw .app / .exe (ULTRA)`**), zmieniając się dynamicznie wraz z wyborem serwera w nagłówku Ustawień.

* **Zakres aktualizacji i zielona animacja `Zaktualizowano!` na głównym przycisku:**
  * Pod głównym przyciskiem aktualizacji wyświetla się teraz czytelny opis zakresu aktualizacji (`Klient gry + BarbelMods vX`, `BarbelMods vX` lub `Klient gry`) bez zmiany wyglądu i animacji przycisków.
  * Po zakończeniu pobierania i instalacji aktualizacji główny przycisk (w tym w trybie jednego serwera) zamienia się w pełną, szmaragdowo-zieloną płytę **`Zaktualizowano!`** (spójną z przyciskiem `Zapisano!`), po czym płynnie przechodzi z powrotem w standardowy przycisk **`Graj`** w kolorze serwera.

#### 🔒 Bezpieczeństwo i stabilność

* **Walidacja źródeł i ścieżek `mods-manifest.json`:** każdy URL pliku w manifeście nakładki jest weryfikowany względem ścisłej białej listy (`https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/` oraz `https://github.com/barbeldsgn/xxxOTS-Client-unofficial/`), a ścieżki docelowe są ściśle ograniczone do `mods/xxxotsrc.lua` i `mods/barbel_mods/**` (ochrona przed traversal `..`).
* **Bezpieczniejsze pełne odinstalowanie (macOS & Windows):** zablokowano możliwość usunięcia katalogów systemowych i współdzielonych katalogów użytkownika (m.in. Pulpit, Pobrane, Dokumenty, katalog główny dysku, OneDrive, AppData); na Windows całkowicie usunięto wywołania `cmd.exe` (zastąpione skryptem PowerShell z `-LiteralPath`, usuwającym wyłącznie znane pliki i foldery XXXOTS).
* **Atomowy zapis z rollbackiem, limity pobierania i CSP:** zabezpieczono zapisy plików gry, konfiguracji i podmianę paczek `.app` przed utratą danych przy awarii (kopie zapasowe z automatycznym przywracaniem), dodano twarde limity rozmiaru manifestów i plików z ochroną przed bombami dekompresji, ścisłą walidację adresów HTTPS/domen w self-updaterze oraz jawną politykę Content Security Policy (CSP) w aplikacji Windows.
* **Strumieniowe pobieranie `.zip` i stabilniejsza obsługa błędów:** na Windows pełny fallback `.zip` pobiera się strumieniowo prosto na dysk (eliminując szczyt ~600 MB w RAM); dodano czytelne sygnalizowanie błędów sieciowych BarbelMods (`błąd sieci`) oraz baner błędów akcji w interfejsie zamiast cichych błędów.
* **Blokada aktualizacji przy uruchomionej grze:** uruchomienie jakiejkolwiek aktualizacji (klienta bazowego lub samego BarbelMods) jest blokowane zarówno w UI (`GRA JEST URUCHOMIONA` / `Zamknij grę`), jak i w logice/backendzie launchera, dopóki dla danego serwera działa otwarte okno klienta.
* **System ochrony plików `ProtectionRuleSet` v4:** zaktualizowano wbudowane reguły domyślne do schematu `v4` z ochroną `mods/xxxotsrc.lua` i `mods/barbel_mods/**` (z automatycznym przywracaniem reguł przy ponownym włączeniu BarbelMods).

#### 🔧 Zmieniono i uporządkowano

* **Dynamiczne wersjonowanie launchera (`v1.2.0`):** usunięto wpisane na sztywno numery wersji z kodu źródłowego obu platform — macOS odczytuje wersję z `Contents/Info.plist`, a Windows z `Cargo.toml` / `package.json`, które workflow wydawniczy `.github/workflows/release.yml` automatycznie uzupełnia na podstawie `CHANGELOG.md`.
* **Wspólny katalog zasobów `assets/`:** ujednolicono grafiki UI launchera w jednym wspólnym katalogu dla macOS i Windows (z obsługą w `vite.config.ts` i `scripts/build-windows.ps1`).
* **Niezależne wersjonowanie per-OS w self-updaterze:** zachowano pełną obsługę niezależnych wersji platformowych (`macos.version` / `windows.version`) w manifeście `launcher-manifest.json`.
* **Poprawki UI i trybu jednego serwera:** naprawiono wskazywanie aktywnego serwera w oknie odinstalowania w trybie jednego serwera oraz przeniesiono okna dialogowe bezpośrednio do głównej ramki launchera (`880 × 520`), eliminując ucinanie przez warstwy animowane.

#### 🗑️ Usunięto

* **Usunięcie starego `mods/game_barbel/`:** całkowicie usunięto z kodu (`MACOS-Launcher/_mac_launcher_src/`, `windows_ops.rs`, `protection.rs`) i domyślnych reguł ochrony archiwalny generator szkieletu oraz reguły `mods/game_barbel/**`.

### 🍎 Tylko macOS

* Przeprowadzono czysty refaktor monolitycznego `main.swift` na modularną strukturę 27 plików `.swift` w `MACOS-Launcher/_mac_launcher_src/` (`AppEntry.swift`, `Core/`, `Networking/`, `Model/`, `UI/`, `UI/Settings/`) z automatycznym zbieraniem plików podczas kompilacji w CI.
* Dodano modele `BarbelModsManifestJSON`, `BarbelModsFileEntry` i `BarbelModsLocalState`, per-serwerowe pola `enableBarbelModsLong` / `enableBarbelModsUltra` (z migracją starszego `enableBarbelMods`), dynamiczne źródło wersji `launcherAppVersion`, walidację `isAllowedBarbelModsURL` / `normalizeBarbelModsRelPath`, równoległe pobieranie przez `DispatchSemaphore` (max 6 połączeń) z retry/backoff oraz metody `hasBarbelModsLeftovers(for:checkSharedRules:)` i `disableBarbelModsAndCleanup(for:newOptions:newProtection:removeFiles:completion:)`.
* Utwardzono warstwę sieciową i plikową: weryfikacja zakresu `RangeHTTPClient` z twardymi limitami `maxBytes` i zwalnianiem sesji (`finishTasksAndInvalidate`), strumieniowe SHA-256, atomowa podmiana paczki `.app` z rollbackiem kopii zapasowej, wątkowo bezpieczne `DateFormatters` oraz ochrona `forbiddenRoots` w `fullUninstall()`.
* Zaktualizowano `InlineOptionsView` i `SettingsTabButton` do układu 4 zakładek w jednym rzędzie z zakładką **`Aktualizacje`**, przyciskiem **`Napraw .app (Long)` / `Napraw .app (ULTRA)`**, kartą BarbelMods z dwoma niezależnymi przełącznikami (`XXXOTS Long` / `XXXOTS ULTRA`), per-serwerowym statusem wersji / błędów sieciowych oraz 3-opcjowym modalem czyszczenia w `ContentView`.
* Zaktualizowano `MainActionButtonView` o pełną szmaragdowo-zieloną płytę **`Zaktualizowano!`** z efektem shine i płynnym przejściem w **`Graj`**, etykietę zakresu aktualizacji oraz stan blokady przy uruchomionym kliencie.
* Usunięto przestarzałą metodę `ensureBarbelModsScaffold` i zaktualizowano `ProtectionRuleSet` do wersji `4` z metodami `ensuringBarbelModsRules()` i `removingBarbelModsRules()`.
* **Natywny silnik `game.app` w repozytorium (`MACOS-Launcher/xxxots-app/`) i dedykowany workflow CI (`.github/workflows/build-macos-game-engine.yml`):**
  * Dodano powtarzalny pipeline budowania natywnego klienta OTClient (`arm64`, C++23, macOS 14.0+, `vcpkg` `arm64-osx`) oparty na przypiętym commicie `opentibiabr/otclient` (`upstream.env`) oraz 4 izolowanych łatkach (`01-cocoa-window-and-options.patch`, `02-textedit-mac-focus-and-hotkeys.patch`, `03-client-titlebar-hooks.patch`, `04-xxxots-server-compat.patch`, w tym pełna obsługa protokołu XXXOTS: `rewardChestCollect`, `taskHuntingAction`, `httplogin` i poprawki fontów/grafiki).
  * Dodano skrypt `build_macos_template.sh` automatycznie budujący podpisany ad-hoc szablon `OTClientTemplate.app.zip` (z weryfikacją `lipo`, `otool -L`, `codesign --verify --strict`, osadzonym `XXXOTSBuildDate` w `Info.plist` i generowaniem `mac_client.json`).
  * Dodano odizolowany workflow `.github/workflows/build-macos-game-engine.yml` z szybkim etapem Fail-Fast kompilacji Swift (`macos-latest`), cache'owaniem `vcpkg` + `ccache` (limit 2 GB), trybem dry-run (`publish_release: false`) oraz atomową publikacją (`OTClientTemplate.app.zip` → `mac_client.json`) wyłącznie pod stałym, płaskim tagiem Pre-release **`game-release`** (bez dotykania głównego `releases/latest`, `launcher-manifest.json` ani buildów Windowsa).
* **Live-Reload 8/8 opcji klienta bez restartu gry (Darwin Notification):**
  * Zapisanie zmian w ustawieniach launchera (`applyAndSaveAppOptions`) aktualizuje `mac_options.cfg` i rozsyła natywną notyfikację Darwin `com.xxxots.launcher.macOptionsChanged` (`CFNotificationCenterGetDarwinNotifyCenter()`, 0% narzutu CPU/GPU, bez pollingu).
  * Uruchomione okna `game.app` natychmiast przeładowują wszystkie 8 opcji na żywo (ponowne wczytanie `mac_options.cfg`, wywołanie `internalInitKeyMap()` na aktywnym oknie oraz przełączenie strażnika `block_ctrl_arrows` przez SkyLight / `CGEventTap`), a launcher pomija przebudowę paczek `.app`, gdy gra jest uruchomiona.
* **Kanał `game-release`, przełącznik aktualizacji `.app`, animacja i przypomnienie o Dostępności (Accessibility):**
  * Podłączono pełny schemat `MacClientManifestJSON` (`version`, `buildDate`, `arch`, `minMacOS`, `otclientCommit`, `patchesSha256`, `templateUrl`, `templateSha256`, `templateSize`) wskazujący na Pre-release `game-release`, z cichą obsługą HTTP 404 (brak opublikowanego jeszcze silnika) oraz opcjonalnym nadpisaniem testowym `XXXOTS_MAC_CLIENT_JSON_URL` (z obsługą loopback `http://127.0.0.1` / `localhost`).
  * Dodano w **`Ustawienia → Aktualizacje`** przełącznik **`Automatyczne aktualizacje klienta (.app)`** (`autoUpdateGameApp`, domyślnie `true`, zapis w `launcher_mac_options.json` z pełną kompatybilnością wsteczną), status zainstalowanej i dostępnej wersji/daty `game.app` oraz ręczne wywołanie aktualizacji/naprawy.
  * Dodano 4-etapową, animowaną aktualizację `.app` (`downloading` → `verifying` → `replacing` → `done`) z weryfikacją SHA-256 i automatycznym odroczeniem (`.deferredRunning`), gdy działa okno klienta gry.
  * Po każdej podmianie lub naprawie binarki `.app` (zmiana podpisu ad-hoc / `CDHash` dla `CGEventTap`) launcher wyświetla dyskretny baner z przyciskiem szybkiego otwarcia **Ustawienia systemowe → Prywatność i ochrona → Dostępność** (`Privacy_Accessibility`) oraz zapisuje przypomnienie w logu.

### 🪟 Tylko Windows

* Dodano nowy moduł backendu Rust `src-tauri/src/barbel_mods.rs` (pobieranie `mods-manifest.json`, walidacja białej listy URL i ścieżek, niezależny diff SHA-256, semafor max 6 równoległych pobrań z retry/backoff, atomowy zapis, sprzątanie starych plików oraz odinstalowanie z przywróceniem wyłącznie bazowego `mods/xxxotsrc.lua` przez `restore_specific_manifest_entries`) oraz komendy Tauri `has_barbel_mods_leftovers` i `disable_barbel_mods_and_cleanup` działające w zakresie wybranego serwera.
* Utwardzono backend Rust i wydajność: strumieniowy fallback `.zip` prosto na dysk (`run_full_zip_fallback`), atomowy zapis z rollbackiem (`atomic_write_file_windows`), całkowite usunięcie `cmd.exe` (natywny `tauri-plugin-opener` + bezpieczny skrypt PowerShell z `-LiteralPath` i walidacją katalogu docelowego z testami jednostkowymi), ścisła walidacja URL w `self_update.rs` i `open_external_url`, jawne CSP w `tauri.conf.json`, cache `ProtectionMatcher` po `mtime`, lekkie skanowanie uruchomionych okien gry (`sysinfo`), RAII-blokada `BusyGuard` oraz równoległe odświeżanie BarbelMods przez `tokio::sync::watch`.
* Dodano moduł `src/utils/barbelMods.ts` wraz z testami jednostkowymi `src/utils/barbelMods.test.ts` (12 testów w `node:test`), globalny zamykalny baner błędów akcji w `App.tsx`, automatyczne sprawdzanie `tsc`, testów frontendu i `cargo test` w zadaniu Windows CI (`.github/workflows/release.yml`) oraz dev-proxy `/api/barbel-mods-manifest` w `vite.config.ts`.
* Zaktualizowano `InlineSettingsView.tsx`, `MainActionButton.tsx`, `SingleServerView.tsx`, `App.tsx`, `bridge.ts`, `protection.rs` i `models.rs` z zachowaniem pełnego 1:1 parytetu wizualnego i funkcjonalnego względem wersji macOS.

---

<a id="v1-1-0"></a>
## 🌐 macOS & Windows — `v1.1.0` [2026-12-21]

**Tryb LPM/PPM (Czysty klient), Delta Self-Updater, widok jednego serwera, licznik graczy Online oraz pełny parytet 1:1 macOS i Windows**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano

* **Tryb normalny (LPM) vs Czysty klient (PPM) na przycisku „Graj”:**
  * **LPM** uruchamia klienta gry standardowo z modami **BarbelMods** (`XXXOTS_CLEAN=0`).
  * **PPM** (aktywny w trybie gotowości do gry) uruchamia **czystego klienta** bez ładowania BarbelMods (`XXXOTS_CLEAN=1`) — bez przenoszenia, usuwania ani zmieniania nazw plików na dysku.
  * Oba tryby mogą działać równolegle jako osobne instancje Multi-Client (MC), a tryb uruchomienia (`normal / LPM` lub `clean / PPM`) jest zapisywany w logu launchera.

* **Nowe animacje kliknięcia przycisku „Graj”:**
  * **LPM:** serwerowa fala uderzeniowa (bursztynowa dla **XXXOTS Long**, zielona dla **XXXOTS ULTRA**).
  * **PPM (Czysty klient):** całkowicie odbarwiona, monochromatyczna biało-srebrna animacja całego przycisku i ramki (zero koloru serwera), rozbłysk bieli, szersza podwójna biało-srebrna fala uderzeniowa oraz chwilowy podpis **`Czysty klient`**.

* **Automatyczny szkielet BarbelMods (bez nadpisywania):**
  * Po aktualizacji plików oraz przed uruchomieniem gry launcher sprawdza, czy w folderze klienta istnieje `init.lua`, i tworzy brakującą bazę (`mods/game_barbel/`, `mods/xxxotsrc.lua`, `mods/game_barbel/loader.lua`). Istniejących plików użytkownika nigdy nie nadpisuje.

* **Ochrona plików `ProtectionRuleSet` v3:**
  * Domyślna ochrona `mods/game_barbel/**` dodana do `do_not_modify` z opisem i oznaczeniem jako reguła podstawowa.
  * Automatyczna migracja istniejących plików `protection_rules.local.json` z wersji `v2` do `v3` bez utraty własnych reguł użytkownika.

* **Rozdzielenie licznika `Otwarte MC`:**
  * Kafelki serwerów rozróżniają uruchomione instancje gry na klientów **z modami** oraz **czystych** (`Mody` / `Czysty`).

* **Nowa zakładka `Log` w Ustawieniach:**
  * Cała konsola zdarzeń launchera została przeniesiona z dolnej wysuwanej szuflady do osobnej zakładki **`Log`** obok `Ogólne` i `Zaawansowane`.

* **Wyróżniona ochrona binarek klienta (`.app` / `.exe`) w zakładce `Zaawansowane`:**
  * Reguły ochrony plików uruchamialnych klienta są przypięte i wyróżnione na samej górze sekcji **`AKTYWNA LISTA OCHRONY`**.

* **Wzmianka o trybie LPM/PPM w zakładce `Zaawansowane`:**
  * Krótka podpowiedź o uruchamianiu z modami (LPM) i czystego klienta (PPM) zamiast tooltipa na głównym przycisku „Graj”.

* **Automatyczne wydania GitHub Actions (macOS + Windows):**
  * Workflow `.github/workflows/build.yml` buduje automatycznie `XXXOTS-Launcher.exe` (+ instalator NSIS) na `windows-latest` oraz `XXXOTS-Launcher-macOS-arm64.zip` na `macos-latest` i dołącza oba pliki do GitHub Release przy wypchnięciu taga `v*`.

* **Delta auto-aktualizator launchera z pełnoekranowym flow startowym:**
  * Pełnoekranowa maszyna stanów przy uruchomieniu (`celebration` → `checking` → `offline` / `updateAvailable` → `updating` → `ready`) bez mignięcia głównego ekranu przed zakończeniem sprawdzania.
  * Tryb `offline` z ręcznym przyciskiem **`Sprawdź teraz`** oraz automatycznym ponawianiem co 4 s; opcja **`Automatyczne aktualizacje launchera`** (`autoCheckLauncherUpdates`, domyślnie włączona).
  * Różnicowe aktualizacje samego launchera (`.files.gz` / HTTP Range + APFS CoW na macOS, łatki Zstd `.zstpatch` na Windows z fallbackiem do pełnej binarki), weryfikacja SHA-256, możliwość pominięcia/anulowania oraz ekran celebracji po restarcie nowej wersji — nigdy nie modyfikuje folderów klientów ani konfiguracji gracza.
  * Po pominięciu lub anulowaniu aktualizacji w dolnym pasku obok wersji pojawia się kompaktowa, pulsująca pigułka **`Aktualizacja`**; wyjście z gry (`--from-game-exit`) nie wymusza ponownie pełnego ekranu aktualizacji dla pominiętej wersji.

* **Tryb jednego serwera („Ukryj drugi serwer”):**
  * Nowy przełącznik **`Ukryj drugi serwer`** (`singleServerMode`) w nagłówku Ustawień oraz przeprojektowany, symetryczny widok jednego serwera: wyśrodkowane logo z aurą, tytuł, podtytuł, kapsuła `Online:`, centralny przycisk akcji, pojedynczy rząd `Odśwież / Folder / Odinstaluj` i dolny 5-kolumnowy pasek telemetrii (`Status`, `Wersja`, `Rozmiar klienta` / `Patch`, `Ostatni update`, `Klient`).
  * Symetryczna, płynna dwuetapowa animacja przejścia **2 serwery ↔ 1 serwer** z efektem 38 iskier rozpadu i składania ukrywanej karty (działająca po wyjściu z Ustawień oraz jednorazowo po restarcie launchera przez `pendingLayoutTransition`, z pełnym poszanowaniem ustawienia `enableAnimations`).

* **Licznik graczy `Online:` na żywo:**
  * Zastępuje napis `Klient OTClient (LONG / ULTRA)` na kafelkach w trybie 2 serwerów oraz wyświetla się w kapsule Hero w trybie 1 serwera.
  * Pobierany asynchronicznie w tle z `https://xxxots.pl/landing-status.php` (z parametrem anty-cache `?_t=` i fallbackiem HTML `/online`) przy starcie oraz kliknięciu **`Odśwież`**, z pulsującym wskaźnikiem (zielony dla `> 0`, czerwony dla `0`, szary `Online: —` przy błędzie sieci).

#### 🔧 Zmieniono i uporządkowano

* **Ujednolicenie wersji do `v1.1.0`** w obu launcherach (`Info.plist`, `main.swift`, `package.json`, `Cargo.toml`, `tauri.conf.json`, nagłówki User-Agent i stopki UI).

* **Dolny pasek okna głównego:**
  * Przycisk **`Napraw .app`** / **`Napraw .exe`** wyświetla się wyłącznie wtedy, gdy wybrany serwer jest zainstalowany (w przeciwnym razie jest całkowicie ukryty).
  * Przycisk **`Ustawienia` / `Wróć`** został zakotwiczony na stałe najbardziej po prawej stronie, dzięki czemu nie przesuwa się przy przełączaniu serwerów.

* **Przebudowa zakładki `Ustawienia → Zaawansowane` i przeniesienie `Napraw .app` / `Napraw .exe`:**
  * Przycisk **`Napraw .app`** (macOS) / **`Napraw .exe`** (Windows) przeniesiono z dolnej stopki okna głównego do lewej kolumny zakładki **`Ustawienia → Zaawansowane`** obok **`Otwórz reguły`** (`protection_rules.json`) w jednym wyższym, dwukolumnowym rzędzie — cała lewa kolumna mieści się bez przewijania.
  * Nagłówek prawej kolumny zmieniono na **`LISTA OCHRONY`** i przeniesiono obok niego pigułkę z podsumowaniem liczby reguł (`X reguł · Y nie zmieniaj · Z nie usuwaj`).

### 🍎 Tylko macOS

* Rozszerzono `NonDraggableClickNSView` oraz `NativeClickOverlay` o pełną obsługę `rightMouseDown` / `rightMouseDragged` / `rightMouseUp` (`onRightClick` i `onRightPressChange`) z blokadą systemowego menu kontekstowego.
* Usunięto starszy wskaźnik **`Chroń .app`** z dolnego paska okna — ochrona paczek `*.app` / `*.app/**` jest teraz czytelnie przypięta i opisana na górze aktywnej listy w zakładce **Zaawansowane**.
* Zaktualizowano wywołania `.onChange(of:)` w `main.swift` do składni macOS 14+ (eliminacja wszystkich ostrzeżeń kompilatora Swift).
* Rozdzielono dokumentację architektury na wersję publiczną bez ścieżek dyskowych (`MACOS/ARCHITEKTURA_macos.md`) oraz ignorowaną przez Git notatkę lokalną (`MACOS/ARCHITEKTURA_macos.local.md`).
* Dodano natywne widoki SwiftUI: `LauncherSelfUpdateOverlayView`, `SingleServerMainView`, `SingleServerTelemetryDockView`, `OnlinePlayersBadgeView` oraz `LayoutDissolveParticlesView` (38 iskier rozpadu i składania w `Canvas` 60 FPS) oraz wstecznie kompatybilne pola w `launcher_mac_options.json` i `launcher_mac_meta.json` (`decodeIfPresent`).

### 🪟 Tylko Windows

* Wprowadzono pełny **1:1 parytet UI, animacji i funkcji** względem wersji macOS w Tauri v2 (Rust + React): tryb LPM/PPM (`XXXOTS_CLEAN`), wyblakła animacja PPM, automatyczny szkielet BarbelMods, migracja ochrony `v3`, rozbicie MC (`Mody` / `Czysty`), zakładka `Log` w Ustawieniach oraz uporządkowany dolny pasek.
* Okno launchera ma teraz stały wymiar `880 × 552` (usunięto rozszerzanie okna dla dolnej szuflady logów).
* Na górze listy **`AKTYWNA LISTA OCHRONY`** w zakładce **Zaawansowane** dodano przypięty wiersz statusu `*.exe` z możliwością włączenia ochrony jednym kliknięciem (**`Chroń *.exe`**) lub pozostawienia trybu automatycznej aktualizacji pliku `.exe` z serwera.
* Dodano komponenty `SelfUpdateOverlay.tsx`, `SingleServerView.tsx`, `OnlineBadge.tsx`, `LayoutTransitionFX.tsx` oraz moduły backendu Rust `self_update.rs` i `online.rs` (z pełną kompatybilnością wsteczną `#[serde(default)]`); w podglądzie przeglądarkowym dodano lokalny dev-proxy `/api/online-status` w `vite.config.ts` pobierający realne dane graczy online bez błędów CORS.
