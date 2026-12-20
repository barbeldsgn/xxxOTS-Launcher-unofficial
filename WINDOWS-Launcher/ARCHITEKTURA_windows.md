# XXXOTS Native Windows Launcher (Tauri v2) — Dokumentacja Architektury (v3.0)

- **Katalog projektu (repozytorium):** `WINDOWS/` (samodzielny projekt Tauri v2 + Vite/React/TypeScript)
- **Środowisko produkcyjne / gry (tryb portable na Windows):** dowolny folder `XXXOTS\` zawierający `XXXOTS-Launcher.exe` obok katalogów klientów (`XXXOTS-OTClient\`, `XXXOTSULTRA-OTClient\`)
- **Środowisko deweloperskie (`WINDOWS/`):**
  - `src/` — interfejs użytkownika (React 19 + TypeScript + Tailwind CSS, 1:1 parytet wizualny i animacyjny względem wersji macOS)
  - `src-tauri/src/` — natywny backend Rust (aktualizator HTTP Range Delta SHA-256, ochrona plików, uruchamianie MC, zarządzanie modem tytułu okna)
  - `public/assets/` — grafiki UI launchera (te same zasoby co w wersji macOS)
  - `scripts/build-windows.ps1` — lokalny skrypt budujący portable `XXXOTS-Launcher.exe` i instalator NSIS
  - `../.github/workflows/build.yml` — automatyczny build CI na `windows-latest` (GitHub Actions + publikacja Release)

## 1. Architektura (3 warstwy)

* **Launcher (`XXXOTS-Launcher.exe`, Tauri v2 / Rust + WebView2, v3.0):** zarządza profilami `long` (`XXXOTS Long`, motyw złoto-pomarańczowy) i `ultra` (`XXXOTS ULTRA`, motyw zielony), wykonuje **HTTP Range Delta Update** na podstawie `.files.gz` (z automatycznym fallbackiem do pełnej paczki `.zip`), chroni pliki gracza (`protection_rules.json` + `protection_rules.local.json`), weryfikuje i naprawia pliki gry (przycisk **`Napraw .exe`**) oraz wspiera **Pełne odinstalowanie**.
* **Oficjalny klient Windows (`otclient.exe` / plik `.exe` z manifestu serwera):** uruchamiany bezpośrednio bez jakiegokolwiek patchowania binarnego, z pełnym wsparciem Multi-Client (MC) oraz monitorowaniem uruchomionych procesów i bezpieczną, atomową podmianą plików przy aktualizacjach.
* **Zasoby gry (`data/`, `modules/`, `init.lua`) + lekki mod Lua (`mods/xxx_window_title/`):** bazowe pliki pobierane są bezpośrednio z repozytorium serwera i weryfikowane po SHA-256; opcjonalny, dynamiczny tytuł okna gry (`Nick • LvlVoc • XXXOTS Long/ULTRA`) realizowany jest czystym modem Lua zarządzanym przez launcher i chronionym przed aktualizacjami.

## 2. Budowa aplikacji

* **Launcher (`XXXOTS-Launcher.exe`):**
  * Bezramkowe okno (`880 × 552`, z wysuwanym panelem logów `880 × 708`) z własnym paskiem tytułu (`XXXOTS Launcher for Windows`, minimalizacja i zamknięcie), pełnym klikalnym obszarem kafelków serwerów i animacjami (efekt shine, pulsujące kropki statusu, przejścia sprężynowe, tibijski pasek postępu).
  * Ikona `.exe` i okna generowana ze wspólnego źródła `MACOS/_mac_launcher_src/assets/icon_launcher.png` → `WINDOWS/src-tauri/icons/icon.ico`.
  * Tryb **Portable Root (`resolve_portable_root`)**: katalog roboczy wyznaczany względem położenia `XXXOTS-Launcher.exe`, dzięki czemu cały folder `XXXOTS\` można przenosić bez instalacji.
* **Klient gry (`XXXOTS-OTClient\` / `XXXOTSULTRA-OTClient\`):**
  * Korzysta z oficjalnego `.exe` dostarczanego przez serwer (bez modyfikacji binarnych, pełna zgodność z aktualizacjami admina).
  * Przycisk **`Napraw .exe`** na dolnym pasku czyści bufor manifestu, weryfikuje sumy SHA-256 wszystkich niechronionych plików i pobiera ponownie uszkodzony lub brakujący plik `.exe` oraz zasoby gry (z blokadą, gdy okno klienta jest uruchomione).
  * Zarządzany przez launcher mod `mods/xxx_window_title/` (`xxx_window_title.otmod`, `xxx_window_title.lua`, `title_config.lua`) ustawia tytuł okna gry, paska zadań i `Alt+Tab` w formacie `<Nick> • <Poziom><Profesja> • <Serwer>` przez `g_window.setTitle(...)`.

## 3. Co jest potrzebne do kompilacji

* **Lokalnie na Windows:** Node.js 22+, Rust (`stable`, target `x86_64-pc-windows-msvc`), Visual Studio Build Tools (C++), WebView2 (wbudowany w Windows 10/11).
* **Źródła projektu:** katalog `WINDOWS/` (`package.json`, `src/`, `src-tauri/`).
* **Skrypt lokalny:** `WINDOWS/scripts/build-windows.ps1` (generuje ikonę `.ico`, instaluje zależności, buduje Tauri v2 i kopiuje gotowy plik do `WINDOWS/dist-windows/XXXOTS-Launcher.exe`).
* **Automatyczny build (GitHub Actions):** `.github/workflows/build.yml` (`windows-latest`, katalog roboczy `WINDOWS`), generuje artefakt `XXXOTS-Launcher-Windows` (portable `XXXOTS-Launcher.exe` + instalator NSIS) oraz publikuje Release przy tagach `v*`.

## 4. Chronione pliki przy aktualizacji (delta)

System ochrony działa w modelu dwupoziomowym (`src-tauri/src/protection.rs`, `ProtectionMatcher` z obsługą wzorców glob):

* **Wbudowane reguły domyślne (`protection_rules.json`):**
  * **`do_not_modify` (chronione przed nadpisaniem, gdy istnieją na dysku):** `config.otml`, `config.ini`, `hotkeys/**`, `characterdata/**`, `**/*.otmm`, `**/*.otcm`, `minimap/**`, `**/*lootlist*`, `mods/xxxotsrc.lua`, `mods/xxx_window_title/**`, `data/images/clienticon.png`.
  * **`do_not_delete` (chronione przed usunięciem):** `mods/**`, `mods/xxx_window_title/**`, `screenshots/**`, `characterdata/**`, `minimap/**`, `hotkeys/**`, `**/*.otmm`, `**/*.otcm`, `**/*lootlist*`, `config.otml`, `config.ini`, `protection_rules.json`, `protection_rules.local.json`, `launcher_settings.json`.
* **Reguły użytkownika (`protection_rules.local.json`):** plik JSON w katalogu launchera (schemat `version`, `do_not_modify`, `do_not_delete` — w 100% zgodny z wersją macOS), edytowalny w zakładce **Zaawansowane** lub w domyślnym edytorze tekstu Windows.

## 5. Ustawienia i pliki stanu

Ekran ustawień (`InlineSettingsView.tsx`) odpowiada układowi z macOS (dwie zakładki i pełna synchronizacja kolorystyki całego ekranu + tła po zmianie domyślnego serwera `XXXOTS Long` ↔ `XXXOTS ULTRA`):

* **Zakładka `Ogólne` (2 kolumny):**
  * **Lewa kolumna — `KLIENT GRY (.exe)`:** przełącznik **`customWindowTitle`** (*Pokazuj nick, poziom i profesję w nazwie okna* — steruje modem `mods/xxx_window_title/title_config.lua` bez ingerencji w `.exe`).
  * **Prawa kolumna — `LAUNCHER I ZACHOWANIE` (`launcher_settings.json`):** `enableAnimations`, `reactivateOnClientsClosed`, `autoCloseOnPlay` z wciętą podopcją `relaunchOnClientsClosed` oraz `defaultServerId` w nagłówku Hero.
* **Zakładka `Zaawansowane`:**
  * Pełnoszerokościowy edytor **`OCHRONA PLIKÓW I FOLDERÓW`** (`protection_rules.local.json`): dodawanie wzorców (`Nie zmieniaj` / `Nie usuwaj`), lista reguł z usuwaniem (`✕`), otwieranie pliku JSON w edytorze i podgląd wbudowanych reguł domyślnych.
* **Dolny pasek akcji ustawień:**
  * Po lewej: **`Przywróć domyślne`** oraz od razu widoczny **`Pełne odinstalowanie`** (z modalem potwierdzenia, weryfikacją brakujących uruchomionych procesów i skryptem czyszczącym folder po zamknięciu launchera).
  * Na środku (animowane pojawianie/znikanie przy niezapisanych zmianach): przycisk **`Zapisz ustawienia`** (zapisuje jednocześnie `launcher_settings.json`, synchronizuje `mods/xxx_window_title/` oraz zapisuje `protection_rules.local.json`).
* **Metadane i pliki stanu:** `launcher_settings.json`, `launcher_meta.json`, `launcher_otc_xxx.json`, `launcher_otc_ultra.json`, `protection_rules.json`, `protection_rules.local.json`.

## 6. Kluczowe elementy Frontend (React/TS) i Backend (Rust/Tauri)

* **Frontend (`WINDOWS/src/`):**
  * `App.tsx` — główny kontroler UI (kafelki serwerów, centralne logo z animacją przejścia, dolny pasek `Ustawienia` / `Napraw .exe` / `Log`, modale potwierdzeń).
  * `components/ServerTile.tsx` — w pełni klikalne karty serwerów (`Status`, `Wersja`, `Rozmiar klienta`, `Do pobrania`, `Ostatni update`, `Otwarte MC`, stopka z nazwą `.exe`).
  * `components/MainActionButton.tsx` — główny przycisk CTA (`Graj` / `Aktualizuj` / `Instaluj` / `Gotowe!`) z efektem shine i tibijskim paskiem postępu.
  * `components/InlineSettingsView.tsx` — wbudowany ekran ustawień z zakładkami `Ogólne` i `Zaawansowane`, animowanym przyciskiem zapisu i edytorem ochrony plików.
  * `components/RadarDot.tsx`, `components/ConfirmModal.tsx` — pulsujące wskaźniki statusu i modale potwierdzeń.
  * `services/bridge.ts` — warstwa komunikacji z Tauri (`invoke` / `listen`) oraz tryb podglądu przeglądarkowego z timeoutem sieciowym dla `Odśwież`.
* **Backend Rust (`WINDOWS/src-tauri/src/`):**
  * `lib.rs` — stan współdzielony (`SharedRuntime`), monitor procesów gry w tle (`start_running_client_monitor`), komendy Tauri (`get_initial_state`, `refresh_all`, `start_update`, `repair_executable`, `cancel_update`, `launch_client`, `open_server_folder`, `open_protection_file`, `open_external_url`, `uninstall_server`, `full_uninstall`, `save_settings`, `save_local_protection_rules`, `set_log_drawer_open`).
  * `updater.rs` — pobieranie `launcher.json` i `.files.gz`, dekompresja GZIP / raw DEFLATE, grupowanie zakresów HTTP `Range` (równoległe pobieranie), weryfikacja SHA-256, atomowa podmiana plików z retry przy blokadach Windows oraz fallback pełnego `.zip`.
  * `protection.rs` — obsługa `protection_rules.json` + `protection_rules.local.json` i dopasowanie wzorców glob (`ProtectionMatcher`).
  * `window_title_mod.rs` — tworzenie i synchronizacja chronionego modu Lua `mods/xxx_window_title/`.
  * `windows_ops.rs` — detekcja katalogu portable, uruchamianie instancji `.exe` (MC), zliczanie procesów klientów, obserwator ponownego uruchomienia po zamknięciu ostatniego klienta (`spawn_relaunch_watcher_windows`) oraz pełne odinstalowanie (`execute_full_uninstall_windows`).
  * `models.rs` — struktury profili (`PROFILES`), konfiguracji, manifestu, stanu serwerów i zdarzeń Tauri.

## 7. Komendy robocze

* **Lokalny build na Windows (PowerShell z katalogu głównego repozytorium):**
  `powershell -ExecutionPolicy Bypass -File .\WINDOWS\scripts\build-windows.ps1`
* **Tryb developerski (podgląd UI / Tauri z katalogu `WINDOWS/`):**
  `npm install && npx tauri dev`
* **Automatyczny build w chmurze (bez Windowsa lokalnie):**
  Wypchnięcie zmian na gałąź `main` (lub tag `v*`) uruchamia `.github/workflows/build.yml` i udostępnia gotowy `XXXOTS-Launcher.exe` w zakładce **Actions / Releases**.
