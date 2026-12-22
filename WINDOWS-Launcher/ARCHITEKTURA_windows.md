# XXXOTS Native Windows Launcher (Tauri v2) — Dokumentacja Architektury (v1.1.0)

- **Katalog projektu (repozytorium):** `WINDOWS-Launcher/` (samodzielny projekt Tauri v2 + Vite/React/TypeScript)
- **Środowisko produkcyjne / gry (tryb portable na Windows):** dowolny folder `XXXOTS\` zawierający `XXXOTS-Launcher.exe` obok katalogów klientów (`XXXOTS-OTClient\`, `XXXOTSULTRA-OTClient\`)
- **Środowisko deweloperskie (`WINDOWS-Launcher/`):**
  - `src/` — interfejs użytkownika (React 19 + TypeScript + Tailwind CSS, 1:1 parytet wizualny i animacyjny względem wersji macOS)
  - `src-tauri/src/` — natywny backend Rust (aktualizator HTTP Range Delta SHA-256, fallback pełnego `.zip`, ochrona plików v3, uruchamianie MC w trybie normalnym/czystym, szkielet BarbelMods)
  - `public/assets/` — grafiki UI launchera (te same zasoby co w wersji macOS)
  - `scripts/build-windows.ps1` — lokalny skrypt budujący portable `XXXOTS-Launcher.exe` i instalator NSIS
  - `../.github/workflows/release.yml` — automatyczny build CI na `windows-latest` i `macos-latest` (GitHub Actions + automatyczna publikacja Release na tagach `v*`)

## 1. Architektura (3 warstwy)

* **Launcher (`XXXOTS-Launcher.exe`, Tauri v2 / Rust + WebView2, v1.1.0):** zarządza profilami `long` (`XXXOTS Long`, motyw bursztynowo-pomarańczowy) i `ultra` (`XXXOTS ULTRA`, motyw zielony), posiada pełnoekranowy **flow startowy i delta self-updater** (`celebration` → `checking` → `offline` / `updateAvailable` → `updating` → `ready`), wykonuje **HTTP Range Delta Update** na podstawie `.files.gz` (z automatycznym fallbackiem do pełnej paczki `.zip`), wspiera uruchamianie **LPM (normalny z BarbelMods)** i **PPM (czysty klient)**, automatycznie tworzy brakującą bazę **BarbelMods**, chroni pliki gracza (`protection_rules.local.json`, schemat `v3`), weryfikuje i naprawia pliki gry (przycisk **`Napraw .exe`** w `Ustawienia → Zaawansowane`) oraz wspiera **Pełne odinstalowanie**.
* **Oficjalny klient Windows (`XXXOTS-OTClient.exe` / `XXXOTSULTRA-OTClient.exe` z manifestu serwera):** pobierany w 100% oryginalnej postaci z repozytoriów admina (`Naroxx/xxxots` i `Naroxx/xxxotsultra`), weryfikowany po SHA-256 i uruchamiany bez jakiegokolwiek patchowania binarnego, z pełnym wsparciem Multi-Client (MC), rozbiciem uruchomionych instancji na normalne/czyste oraz bezpieczną, atomową podmianą plików przy aktualizacjach.
* **Zasoby gry (`data/`, `modules/`, `init.lua`):** pobierane bezpośrednio z publicznego repozytorium serwera i weryfikowane po SHA-256. Launcher **nie generuje i nie synchronizuje modu tytułu okna (`mods/xxx_window_title/`)** — dynamiczny tytuł okna jest obsługiwany wyłącznie po stronie samego klienta gry.

## 2. Budowa aplikacji

* **Launcher (`XXXOTS-Launcher.exe`):**
  * Bezramkowe okno stałego rozmiaru (`880 × 552`) z własnym paskiem tytułu (`XXXOTS Launcher for Windows`, minimalizacja i zamknięcie), pełnym klikalnym obszarem kafelków serwerów i animacjami (efekt shine, pulsujące kropki statusu, przejścia sprężynowe, serwerowa fala uderzeniowa LPM, całkowicie odbarwiona biało-srebrna animacja PPM i tibijski pasek postępu).
  * Ikona `.exe` i okna generowana ze wspólnego źródła `MACOS-Launcher/_mac_launcher_src/assets/icon_launcher.png` → `WINDOWS-Launcher/src-tauri/icons/icon.ico`.
  * Tryb **Portable Root (`resolve_portable_root`)**: katalog roboczy wyznaczany względem położenia `XXXOTS-Launcher.exe`, dzięki czemu cały folder `XXXOTS\` można przenosić bez instalacji.
* **Klient gry (`XXXOTS-OTClient\` / `XXXOTSULTRA-OTClient\`):**
  * Korzysta z w 100% oryginalnego `.exe` dostarczanego przez serwer (bez modyfikacji binarnych, pełna zgodność z aktualizacjami admina).
  * Przycisk **`Napraw .exe`** (`XXXOTS Long / ULTRA`) znajduje się w zakładce **`Ustawienia → Zaawansowane`** (lewa kolumna narzędzi, obok **`Otwórz reguły`** w jednym wyższym dwukolumnowym rzędzie, bez przewijania lewego panelu; zablokowany gdy serwer nie jest zainstalowany, działa okno gry lub trwa operacja) — zamyka ustawienia, czyści bufor manifestu, weryfikuje sumy SHA-256 wszystkich niechronionych plików i pobiera ponownie uszkodzony lub brakujący plik `.exe` oraz zasoby gry.
* **Pełnoekranowy flow startowy i Delta Self-Updater launchera:**
  * Maszyna stanów `StartupPhase` (`celebration`, `checking`, `offline`, `updateAvailable`, `updating`, `ready`) w dedykowanym nakładkowym komponencie `SelfUpdateOverlay.tsx` (**zero mignięcia** kafelków serwerów przed zakończeniem sprawdzania; dolny pasek ukryty poza stanem `ready`).
  * **Celebracja po restarcie (`celebration`):** przed podmianą `.exe` zapisywany jest `pending_update_celebration` w `launcher_meta.json`; po uruchomieniu nowej wersji pole jest natychmiast kasowane z dysku, a realna wersja `CARGO_PKG_VERSION` weryfikowana względem `toVersion` (przy niezgodności celebracja jest pomijana).
  * **Sprawdzanie sieci i aktualizacji (`checking` / `offline`):** krótki timeout 5 s; przy braku internetu pojawia się pełnoekranowy widok `offline` z przyciskiem `Sprawdź teraz` i automatycznym ponawianiem co 4 s. Gdy `autoCheckLauncherUpdates == false`, backend nie pobiera `launcher-manifest.json` i wykonuje wyłącznie lekki test połączenia (`check_connectivity_only`).
  * **Aktualizacja różnicowa (`updateAvailable` / `updating`):** pobiera `launcher-manifest.json` (`exeSize`, `patchSize`, `patchFromSha256`), stosuje łatkę **Zstd dictionary delta (`.zstpatch`)** przy zgodnym SHA-256 obecnego `.exe` (lub pobiera pełne `.exe` jako fallback), weryfikuje końcowe SHA-256 i uruchamia PowerShell swapper podmieniający wyłącznie `XXXOTS-Launcher.exe` (nigdy nie dotyka folderów klientów ani konfiguracji). Raportuje etapy (`Pobieranie zmian...` → `Weryfikacja SHA-256...` → `Instalowanie...` → `Restartowanie...`), bajty/MB/s oraz obsługuje anulowanie (`cancel_launcher_update`).
  * **Pominięcie i `--from-game-exit`:** `Pomiń` lub `Anuluj` zapisuje `skipped_launcher_version` w `launcher_meta.json`, przechodzi do ekranu głównego i pokazuje kompaktową pulsującą pigułkę **`Aktualizacja`** na dolnym pasku obok wersji launchera. Obserwator `spawn_relaunch_watcher_windows` uruchamia launcher z flagą `--from-game-exit`, więc pominięta wersja nie wyskakuje pełnoekranowo po zamknięciu gry (a ręczne uruchomienie czyści `skipped_launcher_version`).

## 3. Tryb normalny (LPM) vs Czysty klient (PPM) i BarbelMods

* **Uruchamianie równoległe (MC):** obie ścieżki uruchamiają osobne procesy klienta bez przenoszenia, usuwania ani zmieniania nazw plików na dysku:
  * **LPM na „Graj”:** ustawia zmienną środowiskową `XXXOTS_CLEAN="0"` (ładuje **BarbelMods**) i wyzwala serwerową falę uderzeniową.
  * **PPM na „Graj” (tylko w trybie gotowości do gry):** blokuje domyślne menu kontekstowe (`onContextMenu`), ustawia `XXXOTS_CLEAN="1"` (pomija **BarbelMods**), całkowicie odbarwia przycisk i ramkę (`grayscale(1) brightness(1.12)` + biały rozbłysk i podwójna biało-srebrna fala uderzeniowa) oraz wyświetla podpis **`Czysty klient`**.
* **Rozbicie licznika `Otwarte MC`:** backend Rust śledzi PID uruchomionych procesów (`known_pid_clean_mode`) i raportuje osobno liczbę otwartych klientów z modami oraz czystych (`RunningClientBreakdown`: `modded`, `clean`).
* **Automatyczny szkielet BarbelMods (`ensure_barbel_mods_scaffold`):** wywoływany przy starcie, po aktualizacji i przed uruchomieniem gry (wyłącznie gdy w folderze klienta istnieje `init.lua`). Tworzy `mods/game_barbel/`, `mods/xxxotsrc.lua` oraz `mods/game_barbel/loader.lua` tylko wtedy, gdy jeszcze nie istnieją — nigdy nie nadpisuje plików użytkownika.

## 4. Co jest potrzebne do kompilacji

* **Lokalnie na Windows:** Node.js 22+, Rust (`stable`, target `x86_64-pc-windows-msvc`), Visual Studio Build Tools (C++), WebView2 (wbudowany w Windows 10/11).
* **Źródła projektu:** katalog `WINDOWS-Launcher/` (`package.json`, `src/`, `src-tauri/`).
* **Skrypt lokalny:** `WINDOWS-Launcher/scripts/build-windows.ps1` (generuje ikonę `.ico`, instaluje zależności, buduje Tauri v2 i kopiuje gotowy plik do `WINDOWS-Launcher/dist-windows/XXXOTS-Launcher.exe`).
* **Automatyczny build i Release (GitHub Actions):** `.github/workflows/release.yml` (`windows-latest`, katalog roboczy `WINDOWS-Launcher`), generuje artefakt `XXXOTS-Launcher-Windows` (portable `XXXOTS-Launcher.exe`, opcjonalną łatkę delta `.zstpatch` względem poprzedniego release'u oraz instalator NSIS), generuje `launcher-manifest.json` z rozmiarami (`exeSize`, `patchSize`, `zipSize`) oraz automatycznie publikuje GitHub Release przy tagach `v*` razem z paczką macOS.

## 5. Chronione pliki przy aktualizacji (delta)

System ochrony działa w modelu `ProtectionRuleSet` v3 (`src-tauri/src/protection.rs`, `ProtectionMatcher` z obsługą wzorców glob i automatyczną migracją starszych plików):

* **Wbudowane reguły domyślne (`builtin_default_rules()` → `protection_rules.local.json`):**
  * **`do_not_modify` (chronione przed nadpisaniem, gdy istnieją na dysku):** `config.otml`, `config.ini`, `hotkeys/**`, `characterdata/**`, `minimap/**`, `**/*.otmm`, `**/*.otcm`, `**/*lootlist*`, `mods/xxxotsrc.lua`, `mods/game_barbel/**`, `data/images/clienticon.png`.
  * **`do_not_delete` (chronione przed usunięciem):** `mods/**`, `screenshots/**`, `protection_rules.local.json`, `launcher_settings.json` (plus wszystkie ścieżki z `do_not_modify`).
* **Reguły użytkownika (`protection_rules.local.json`):** plik JSON w katalogu launchera (schemat `version: 3`, `do_not_modify`, `do_not_delete` — w 100% zgodny z wersją macOS), edytowalny w zakładce **Zaawansowane** lub w domyślnym edytorze tekstu Windows.
* **Wyróżniona ochrona `.exe`:** w zakładce **Zaawansowane** na górze listy **`LISTA OCHRONY`** widoczny jest przypięty wiersz statusu `*.exe` — domyślnie `.exe` aktualizuje się automatycznie z serwera, ale można je jednym kliknięciem (`Chroń *.exe`) dodać do ochrony `do_not_modify` (lub usunąć z powrotem).

## 6. Ustawienia, Log i pliki stanu

Ekran ustawień (`InlineSettingsView.tsx`) odpowiada układowi z macOS (**trzy zakładki**: `Ogólne`, `Zaawansowane`, `Log` oraz pełna synchronizacja kolorystyki całego ekranu i tła po zmianie domyślnego serwera `XXXOTS Long` ↔ `XXXOTS ULTRA`). Dolny pasek okna głównego (widoczny wyłącznie w stanie `ready`) zawiera po lewej wersję launchera oraz opcjonalną pulsującą pigułkę **`Aktualizacja`** (po pominięciu/anulowaniu), na środku logo XXXOTS, a po prawej wyłącznie przycisk **`Ustawienia` / `Wróć`**.

* **Zakładka `Ogólne` (pełna szerokość — `LAUNCHER I ZACHOWANIE`):**
  * Pełnoszerokościowa sekcja **`LAUNCHER I ZACHOWANIE`** (`launcher_settings.json`) z dwupanelowym układem wewnętrznym:
    * *Interfejs, aktualizacje i okno:* `enableAnimations`, `reactivateOnClientsClosed`, `autoCheckLauncherUpdates` (domyślnie `true`).
    * *Zachowanie po kliknięciu Graj:* `autoCloseOnPlay` oraz wcięta podopcja `relaunchOnClientsClosed`.
  * Dolny pasek informacyjny o nienaruszalności oficjalnego `.exe` (SHA-256) oraz automatycznej ochronie plików gracza; w nagłówku Hero wybór domyślnego serwera (`defaultServerId`) i przełącznik **`Ukryj drugi serwer`** (`singleServerMode`, domyślnie `false`).
  * Pełna kompatybilność wsteczna odczytu `launcher_settings.json` i `launcher_meta.json` (`#[serde(default)]`).
* **Tryb jednego serwera (`singleServerMode`), animacja przejścia 2 ↔ 1 i licznik graczy Online:**
  * Gdy `singleServerMode == true`, główny ekran wyświetla symetryczny widok **`SingleServerView.tsx`** (wyśrodkowane logo z aurą, tytuł, podtytuł, kapsuła `Online:`, centralny `MainActionButton`, pojedynczy rząd `Odśwież / Folder / Odinstaluj` oraz dolny 5-kolumnowy **Glass Telemetry Dock**: `Status`, `Wersja`, `Rozmiar klienta` / `Patch`, `Ostatni update`, `Klient .exe`).
  * Zapis zmiany `singleServerMode` odkłada jednorazową flagę `pendingLayoutTransition` (`"toSingle"` / `"toDual"`) w `launcher_meta.json`: symetryczna dwuetapowa animacja 2 ↔ 1 (`0.36 s` wyjście + `0.56 s` wejście, bez nakładania się widoków i bez animowanego bluru) z efektem rozpadu/składania cząsteczek (`LayoutTransitionFX.tsx`, 38 lekkich iskier i odłamków w kolorze serwera) odgrywa się po wyjściu z Ustawień albo jednorazowo po restarcie launchera (czyszczona natychmiast komendą `clear_pending_layout_transition`), respektując `enableAnimations`.
  * **Licznik graczy Online (`online.rs` + `OnlineBadge.tsx`):** równoległe, nieblokujące zapytanie w backendzie Rust (timeout 4 s, `https://xxxots.pl/landing-status.php?_t=<ms>` z nagłówkami anty-cache oraz fallbackiem HTML `https://xxxots.pl/online` i `https://ultra.xxxots.pl/online`) przy starcie i każdym kliknięciu `Odśwież`. W trybie podglądu przeglądarkowego (Vite dev server) podgląd korzysta z lokalnego endpointu proxy `/api/online-status` w `vite.config.ts` (realne dane na żywo bez błędów CORS). Wyświetlany na kafelkach w trybie 2 serwerów i w kapsule Hero w trybie 1 serwera (zielony `#59E66B` + pulsacja dla `> 0`, czerwony `#FF4D4D` + pulsacja dla `0`, szary `Online: —` przy błędzie).
* **Zakładka `Zaawansowane`:**
  * Układ 2-kolumnowy: po lewej (bez przewijania) dodawanie wzorców (`Nie zmieniaj` / `Nie usuwaj`), krótka informacja o uruchamianiu **LPM (BarbelMods) / PPM (Czysty klient)** oraz dolny dwukolumnowy rząd wyższych przycisków narzędziowych (**`Napraw .exe`** obok **`Otwórz reguły`** `protection_rules.json`); po prawej **`LISTA OCHRONY`** z pigułką podsumowania liczby reguł (`X reguł · Y nie zmieniaj · Z nie usuwaj`) w nagłówku obok tytułu, przypiętym wierszem `*.exe`, regułami podstawowymi i własnymi oraz dwuwariantowym modalem **`Przywróć domyślne`**.
* **Zakładka `Log`:**
  * Pełny widok logów launchera z czyszczeniem i wpisami o trybie uruchomienia (`normal / LPM`, `clean / PPM`), sprawdzaniu i delta auto-aktualizacji launchera, tworzeniu szkieletu BarbelMods oraz aktualizacjach.
* **Dolny pasek akcji ustawień:**
  * Po lewej: **`Przywróć domyślne`** oraz **`Pełne odinstalowanie`** (z modalem potwierdzenia, weryfikacją uruchomionych procesów i skryptem czyszczącym folder po zamknięciu launchera).
  * Na środku (pojawia się przy niezapisanych zmianach): animowany przycisk **`Zapisz ustawienia`**.
* **Metadane i pliki stanu:** `launcher_settings.json` (`singleServerMode`), `launcher_meta.json` (z wstecznie kompatybilnymi polami `pending_update_celebration`, `skipped_launcher_version` i `pending_layout_transition`), `launcher_otc_xxx.json`, `launcher_otc_ultra.json`, `protection_rules.local.json`.

## 7. Kluczowe elementy Frontend (React/TS) i Backend (Rust/Tauri)

* **Frontend (`WINDOWS-Launcher/src/`):**
  * `App.tsx` — główny kontroler UI (maszyna stanów startowych `StartupPhase`, tryb 2 serwerów oraz tryb 1 serwera z choreografią przejścia 2 ↔ 1, dolny pasek z pulsującą pigułką `Aktualizacja` i przyciskiem `Ustawienia`, modale potwierdzeń).
  * `components/SelfUpdateOverlay.tsx` — pełnoekranowy widok startowy i self-updatera (`celebration`, `checking`, `offline` z 4-sekundowym auto-retry, `updateAvailable` z ramką w stylu `MainActionButton`, `updating` z tibijskim paskiem postępu i czerwonym `Anuluj`).
  * `components/ServerTile.tsx` — w pełni klikalne karty serwerów (`OnlineBadge`, `Status`, `Wersja`, `Rozmiar klienta`, `Do pobrania`, `Ostatni update`, `Otwarte MC` z podziałem na mody/czyste, stopka z nazwą `.exe`).
  * `components/SingleServerView.tsx` — symetryczny widok jednego serwera (`Centered Hero` + `MainActionButton` + pasek `Odśwież / Folder / Odinstaluj` + 5-kolumnowy `Glass Telemetry Dock`).
  * `components/OnlineBadge.tsx`, `components/LayoutTransitionFX.tsx` — wskaźnik graczy `Online:` (wariant inline i kapsuła) oraz warstwa 38 iskier rozpadu i składania ukrywanej karty (`dissolve` / `gather`).
  * `components/MainActionButton.tsx` — główny przycisk CTA (`Graj` / `Aktualizuj` / `Pobierz grę` / `Gotowe!`) z obsługą LPM/PPM, serwerową falą uderzeniową, wyblakłą biało-srebrną animacją czystego klienta i tibijskim paskiem postępu.
  * `components/InlineSettingsView.tsx` — wbudowany ekran ustawień z nagłówkiem Hero (`Domyślny serwer` + `Ukryj drugi serwer`), zakładkami `Ogólne`, `Zaawansowane` (lewy panel bez scrolla z rzędem `Napraw .exe` + `Otwórz reguły`, prawy panel `LISTA OCHRONY` z pigułką liczby reguł i przypiętą ochroną `*.exe`) i `Log` oraz animowanym przyciskiem zapisu.
  * `components/RadarDot.tsx`, `components/ConfirmModal.tsx` — pulsujące wskaźniki statusu i modale potwierdzeń.
  * `services/bridge.ts` — warstwa komunikacji z Tauri (`invoke` / `listen`) oraz tryb podglądu przeglądarkowego (w tym proxy `/api/online-status` na żywo oraz parametry `?previewPhase=...`, `?previewSingle=1`, `?previewOnline=0`, `?previewTransition=toSingle|toDual`).
* **Backend Rust (`WINDOWS-Launcher/src-tauri/src/`):**
  * `lib.rs` — stan współdzielony (`SharedRuntime` z obsługą `--from-game-exit`, celebracją, flagą anulowania self-updatera i jednorazowym `pending_layout_transition`), monitor procesów gry w tle (`start_running_client_monitor`), śledzenie trybu MC (`known_pid_clean_mode`), szkielet BarbelMods (`ensure_barbel_mods_scaffold`) i komendy Tauri (`get_initial_state`, `clear_pending_layout_transition`, `startup_check_launcher_update`, `check_launcher_update`, `skip_launcher_update`, `cancel_launcher_update`, `apply_launcher_update`, `refresh_all`, `start_update`, `repair_executable`, `cancel_update`, `launch_client`, `clear_logs`, `open_server_folder`, `open_protection_file`, `pick_protection_path`, `open_external_url`, `uninstall_server`, `full_uninstall`, `save_settings`, `save_local_protection_rules`).
  * `online.rs` — asynchroniczne pobieranie liczby graczy online (`landing-status.php?_t=` z nagłówkami anty-cache + fallback HTML `/online` z testami jednostkowymi parsera).
  * `self_update.rs` — sprawdzanie łączności i manifestu (timeout 5 s), pobieranie z raportowaniem bajtów/prędkości i anulowaniem, aplikowanie łatek Zstd delta (`.zstpatch`) lub pełnego `.exe`, weryfikacja SHA-256 i bezpieczna atomowa podmiana `.exe` przez PowerShell.
  * `updater.rs` — pobieranie `launcher.json` i `.files.gz`, dekompresja GZIP / raw DEFLATE, grupowanie zakresów HTTP `Range` (równoległe pobieranie), weryfikacja SHA-256, atomowa podmiana plików z retry przy blokadach Windows oraz fallback pełnego `.zip`.
  * `protection.rs` — obsługa `protection_rules.local.json` (schemat `v3`) i dopasowanie wzorców glob (`ProtectionMatcher`).
  * `windows_ops.rs` — detekcja katalogu portable, uruchamianie instancji `.exe` (MC) z przekazywaniem `XXXOTS_CLEAN`, zliczanie procesów klientów, obserwator ponownego uruchomienia po zamknięciu ostatniego klienta (`spawn_relaunch_watcher_windows` z `--from-game-exit`) oraz pełne odinstalowanie (`execute_full_uninstall_windows`).
  * `models.rs` — struktury profili (`PROFILES`), konfiguracji, manifestu launchera i serwerów, `PendingUpdateCelebration`, `StartupCheckResult`, `RunningClientBreakdown`, stanu serwerów (`online_players`), `LauncherSettings` (`single_server_mode`), `LauncherMetaJson` (`pending_layout_transition`) i zdarzeń Tauri.

## 8. Komendy robocze

* **Lokalny build na Windows (PowerShell z katalogu głównego repozytorium):**
  `powershell -ExecutionPolicy Bypass -File .\WINDOWS-Launcher\scripts\build-windows.ps1`
* **Weryfikacja backendu Rust (z katalogu `WINDOWS-Launcher/src-tauri`):**
  `cargo check`
* **Tryb developerski (podgląd UI / Tauri z katalogu `WINDOWS-Launcher/`):**
  `npm install && npx tauri dev`
* **Automatyczny build w chmurze (bez Windowsa lokalnie):**
  Wypchnięcie zmian na gałąź `main` (lub tag `v*`) uruchamia `.github/workflows/release.yml` i udostępnia gotowy `XXXOTS-Launcher.exe` (oraz paczkę macOS `.app`) w zakładce **Actions / Releases**.
