# XXXOTS macOS Game Engine (`game.app`) — Dokumentacja Architektury

> **Wersja publiczna (GitHub):** ten dokument opisuje budowę, łatki C++/Objective-C++, kontrakt `mac_options.cfg`, komunikację z launcherem oraz pipeline CI natywnego silnika klienta macOS **`OTClientTemplate.app`** (`game.app`) bez lokalnych ścieżek dyskowych.  
> Powiązane dokumenty: [`../ARCHITEKTURA_macos.md`](../ARCHITEKTURA_macos.md) (launcher SwiftUI/AppKit) · [`../../CHANGELOG.md`](../../CHANGELOG.md) (historia zmian w podsekcjach `game.app`).

---

## 1. Zawartość katalogu `MACOS-Launcher/xxxots-app/`

```text
MACOS-Launcher/xxxots-app/
├── ARCHITEKTURA_game_app.md                # Ten dokument (architektura i lista zmian w silniku)
├── upstream.conf                           # Źródło prawdy: commit OTC, baseline vcpkg, tag game-release
├── build_macos_template.sh                 # Powtarzalny skrypt budowania OTClientTemplate.app.zip + mac_client.json
├── .gitignore                              # Ignoruje lokalne .work/, dist/, .DS_Store
└── patches/                                # 5 izolowanych łatek nakładanych na czystego opentibiabr/otclient
    ├── 01-cocoa-window-and-options.patch   # Okno Cocoa, 14 opcji mac_options.cfg, geometria, SkyLight/CGEventTap, Darwin Notifications
    ├── 02-textedit-mac-focus-and-hotkeys.patch  # Fokus, zaznaczanie i skróty tekstowe w UITextEdit + KeyCodeDescs Control
    ├── 03-client-titlebar-hooks.patch      # Hooki online/offline (Game::processGameStart/End -> otclientSetGameOnline)
    ├── 04-xxxots-server-compat.patch       # Kompatybilność protokołu XXXOTS, CP1250->Unicode TTF, httplogin, g_window.setGeometry
    └── 05-macos-native-perf.patch          # Preload arkuszy .bmp.lzma na Apple Silicon P-cores z limitami RAM i obsługą MC
```

*(Wcześniejszy osobny plik `MACOS-Launcher/xxxots-app/CHANGELOG.md` został scalony do głównego [`CHANGELOG.md`](../../CHANGELOG.md) pod oddzielną sekcją **`🧩 Tylko macOS — game.app (custom OTClient)`** — zmiany `v1.0.0` trafiły do `v1.2.0`, a `v1.1.0` do `v1.2.1`.)*

---

## 2. Konfiguracja bazowa (`upstream.conf`)

Plik celowo ma rozszerzenie `.conf` (nie `.env`), aby nie był filtrowany przez reguły bezpieczeństwa.

| Klucz | Aktualna wartość | Przeznaczenie |
| :--- | :--- | :--- |
| `OTCLIENT_REPO` | `https://github.com/opentibiabr/otclient.git` | Repozytorium bazowe OTClient 4.2 |
| `OTCLIENT_COMMIT` | `bce8cd213cf2e309137f3be5d4431a562626971c` | Przypięty commit bazowy (powtarzalny build) |
| `VCPKG_BASELINE` | `9eec002df1cd109f8f104cd966a763daf9751489` | Przypięty baseline zależności `vcpkg` |
| *(wersja silnika)* | *dynamicznie z `CHANGELOG.md`* | Wyznaczana przez `.github/scripts/changelog_tool.py resolve-game-app` (najnowsza sekcja `## ` zawierająca podsekcję `### 🧩 ... game.app`, np. `1.2.1`) i przekazywana do `Info.plist`, CMake (`-DBUILD_REVISION`), `mac_client.json` oraz opisu `game-release` |
| `MACOS_ARCH` / `VCPKG_TRIPLET` | `arm64` / `arm64-osx` | Architektura docelowa (Apple Silicon) |
| `MACOS_DEPLOYMENT_TARGET` | `14.0` | Minimalna wersja systemu macOS (Sonoma+) |
| `GAME_RELEASE_TAG` | `game-release` | Stały, płaski tag Pre-release (odizolowany od `releases/latest` launchera) |
| `TEMPLATE_ARCHIVE_NAME` | `OTClientTemplate.app.zip` | Nazwa archiwum szablonu klienta |
| `MANIFEST_FILE_NAME` | `mac_client.json` | Nazwa manifestu weryfikowanego po SHA-256 przez launcher |

---

## 3. Szczegółowy przegląd modyfikacji (łatki `patches/01..05`)

Łatki nakładane są w kolejności numerycznej przez `git apply --check` i `git apply` na czystym klonie przypiętego commitu `opentibiabr/otclient`.

### `01-cocoa-window-and-options.patch` *(1 994 linie — `cocoawindow.h`, `cocoawindow.mm`)*
- **Odczyt konfiguracji `mac_options.cfg`:** `otclientEnsureMacOptionsPath()` (priorytet konstruktora `101` + leniwe wyznaczanie ścieżki przy odczycie) i `otclientLoadMacOptions()` (wywoływane dodatkowo w `CocoaWindow::init()` oraz `applyConfiguredWindowGeometry()`) wczytują 14 kluczy okna, klawiatury i myszy (`fix_mouse_scaling`, `custom_mc_force_exit`, `swap_ctrl_cmd`, `rotate_ctrl_only`, `separate_hotkey_mods`, `keep_cmd_text_shortcuts`, `allow_ctrl_text_shortcuts`, `block_ctrl_arrows`, `window_resolution`, `window_monitor_mode`, `window_monitor_id`, `window_monitor_name`, `window_position`, `window_position_multi_monitor`).
- **Geometria okna, strażnik startowy i wiele monitorów:**
  - Obsługa presetów rozdzielczości w punktach logicznych (`Auto`, `1280x720`, `1600x900`, `1920x1080`, `2560x1440`, `3840x2160`), wyboru monitora (`auto` = ostatni ekran, `primary` = zawsze główny, `mouse`, `display` po ID/nazwie) oraz zawsze aktywnego wyrównania (`auto`, `left`, `center`, `right`).
  - **Strażnik startowej geometrii Lua:** blokuje programowe wywołania `move()`, `resize()` i `maximize()` z `config.otml` od `init()` przez ~2 s po `show()` (lub do pierwszego ręcznego ruchu/zmiany rozmiaru przez gracza), każdorazowo synchronizując `m_size`, `m_position`, `m_maximized` i viewport OpenGL przez `syncWindowMetricsAndGL()`.
  - **Dwuetapowe ustawianie ramki i ochrona re-entrancy (`applyWindowFrameGuarded`):** wyłącza `NSWindowRestoration` (`setRestorable:NO`), przenosi najpierw origin na docelowy ekran przed właściwym `setFrame:`, weryfikuje pozycję po `show()` i po 250 ms (ochrona przed macOS Spaces) oraz izoluje wszystkie programowe `setFrame:` flagą `m_isApplyingConfiguredGeometry` + licznikiem generacji `m_geometryApplyGeneration`.
  - Odświeżanie kontekstu OpenGL przy przenoszeniu okna między monitorami o różnym `backingScaleFactor` (np. Retina `2x` ↔ `1x`).
  - Zapamiętywanie ostatniej pozycji, rozmiaru, monitora i stanu zmaksymalizowania (`OTLastWindowMaximized` w `NSUserDefaults`, `otclientFlushWindowFrameBeforeExit`) bez nadpisywania zapisanej ramki `Auto` przez presety ani przez „Wymuś”.
- **Blokada skrótów systemowych `Control + Strzałki` (MC-safe):**
  - Wykorzystuje prywatny framework **`SkyLight.framework`** (lista ID `kOTArrowHotkeyIds[10] = {32..37, 79..82}`, współdzielona maska stanu w `/tmp/xxxots_hk_mask.bin` oraz 60 ms MC-debounce przy przełączaniu między oknami MC).
  - Opcjonalny **tryb PRO (`CGEventTap`)**: jeśli aplikacja posiada uprawnienie *Dostępność*, tworzy `CGEventTapCreate(kCGHIDEventTap, ...)` na dedykowanej kolejce `com.xxxots.game.hotkeyguard` (z auto-ponownym włączeniem po timeout).
  - Bezpieczne przywracanie skrótów systemowych przy wyjściu z gry (`otclientHotkeyGuardRestoreOnExit()`).
- **Live-Reload bez pollingu (Darwin Notifications):**
  - `com.xxxots.launcher.macOptionsChanged` → wywołuje `reloadMacOptions()`, ponownie wczytuje `mac_options.cfg`, przelicza `internalInitKeyMap()` i synchronizuje strażnika `block_ctrl_arrows`.
  - `com.xxxots.launcher.macWindowGeometryApply` → wywołuje `applyConfiguredWindowGeometry(true)` do natychmiastowego przemieszczenia/przeskalowania otwartych okien.
- **Poprawki myszy / HiDPI i stanu online:** precyzyjne skalowanie kursora na Retina oraz obsługa `otclientSetGameOnline(bool)` (wywoływanej przez łatkę `03`) na potrzeby ochrony `⌘Q` i skrótów tekstowych.

### `02-textedit-mac-focus-and-hotkeys.patch` *(235 linii — `uitextedit.cpp`)*
- **Natywne skróty tekstowe i fokus w `UITextEdit`:** poprawia obsługę zaznaczania, kopiowania, wklejania, wycinania i cofania (`⌘`/`⌃` + `A/C/V/X/Z`) oraz klikania/fokusu myszą w polach tekstowych.
- **Ekran logowania:** automatyczne zaznaczanie i poprawne rozbrajanie zaznaczenia w `accountNameTextEdit` i `accountPasswordTextEdit` (`g_disarmedLoginFields`, `g_pendingLoginSelectOnRelease`, `g_loginEmailSelectedThisShow`).
- **Rozdzielenie `Control` i `Command` w hotkeyach:** aktualizuje `KeyCodeDescs[Fw::KeyCtrl]` na `"Control"`, aby hotkeye w UI rozróżniały fizyczny `Control` od `Command`.

### `03-client-titlebar-hooks.patch` *(31 linii — `game.cpp`)*
- Minimalna łatka pod `#ifdef __APPLE__`: deklaruje `extern "C" void otclientSetGameOnline(bool online);` i wywołuje ją w `Game::processGameStart()` (`true`) oraz `Game::processGameEnd()` (`false`).
- Umożliwia rozróżnienie stanu ekranu logowania od aktywnej rozgrywki (blokada przypadkowego `⌘Q` po zalogowaniu oraz inne zachowanie skrótów tekstowych). *Dynamiczny pasek tytułu okna nie jest tu modyfikowany.*

### `04-xxxots-server-compat.patch` *(459 linii — 11 plików w `src/client/` i `src/framework/`)*
- **Protokół Task Hunting i Reward Chest:**
  - `Game::taskHuntingAction` + `ProtocolGame::sendTaskHuntingAction` (z obsługą parametru `upgrade` przekazanego z Lua jako `bool` lub `uint8_t`), poprawione parsowanie `parseTaskHuntingBasicData` i `parseTaskHuntingData`.
  - `Game::rewardChestCollect` + `ProtocolGame::sendRewardChestCollect` oraz rejestracja w `client/luafunctions.cpp`.
- **HTTP Status (`httplogin.h/.cpp`):** metoda `LoginHttp::statusRequest(host, path, port, requestType)` wysyłająca zapytanie w wątku tła i przekazująca wynik do `EnterGame.onStatusResponse` przez `g_dispatcher` (zarejestrowana w `framework/luafunctions.cpp`).
- **Geometria z Lua (`platformwindow.h` + `framework/luafunctions.cpp`):** udostępnienie `g_window.setGeometry(x, y, w, h)` i `g_window.setRect(rect)`.
- **Polskie znaki w fontach TTF (`ttfloader.cpp`):** dodana funkcja `cp1250ToUnicode(uint32_t c)` dla prawidłowego renderowania znaków kodowania CP1250.

### `05-macos-native-perf.patch` *(977 linii — `spriteappearances.h/.cpp`, `thingtypemanager.cpp`)*
- **Równoległy preload arkuszy `.bmp.lzma` na Apple Silicon (P-cores):**
  - Czyta 4 własne klucze z `mac_options.cfg`: `preload_map_sprites` (`auto` / `on` / `off`), `preload_ram_limit_gb` (domyślnie `6 GB`, zakres `2..12 GB`), `preload_mc_reduce_ram`, `preload_mc_ram_limit_gb` (domyślnie `3 GB`, zakres `0..6 GB`, ograniczone do limitu głównego okna).
  - W trybie `auto` automatycznie pomija preload na maszynach z `< 16 GB RAM` (`kAutoMinSystemRamBytes`) lub przy nieznanym rozmiarze pamięci (`ramBytes == 0`).
  - Wykrywa liczbę rdzeni wydajnościowych (`getPerformanceCoreCount()`), uruchamia wątki robocze w kolejce GCD `QOS_CLASS_USER_INITIATED` i priorytetyzuje arkusze powiązane z **Items / Effects / Missiles** (przekazane z `thingtypemanager.cpp` do `startBackgroundPreload`).
  - Kontroluje zużycie pamięci przez `vmInfo.phys_footprint` / `peak_footprint` z marginesem bezpieczeństwa `64 MiB` (`kSoftStopHeadroomBytes`), a dla kolejnych okien MC (`mc_window=#2+`) potrafi obniżyć limit lub wyłączyć preload (`mc_limit=0GB`).
- **Bezpieczeństwo wątkowe i zamykania:**
  - Bezpośredni odczyt arkuszy z dysku w wątkach tła (`std::ifstream`), `thread_local` bufor dekompresji (`threadScratch`), bezpieczne logowanie przez `g_dispatcher` (`logFromBackgroundSafe`).
  - Współdzielony stan sesji i synchronizacji w `std::shared_ptr<SyncState>` / `std::shared_ptr<PreloadSession>`, timeout `waitForInFlight` **2000 ms** (`OT_MAC_PRELOAD_WAIT_TIMEOUT`) oraz pełne zatrzymanie wątków roboczych przy `unload()` i `~SpriteAppearances()` (`stopBackgroundPreload(wait)`, `DISPATCH_TIME_FOREVER`).
  - Logi diagnostyczne: `OT_MAC_PRELOAD_START`, `OT_MAC_PRELOAD_DONE`, `OT_MAC_PRELOAD_SKIP`, `OT_MAC_PRELOAD_WAIT_TIMEOUT`.

---

## 4. Kontrakt `mac_options.cfg` (18 kluczy)

Plik `mac_options.cfg` jest zapisywany atomowo przez launcher do katalogu klienta (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`) i chroniony regułą `do_not_modify`.

| Grupa | Klucze | Odbiorca w silniku | Live-Reload |
| :--- | :--- | :--- | :--- |
| **Mysz i MC** | `fix_mouse_scaling`, `custom_mc_force_exit` | Łatka `01` | Tak (`macOptionsChanged`) |
| **Klawiatura** | `swap_ctrl_cmd`, `rotate_ctrl_only`, `separate_hotkey_mods`, `keep_cmd_text_shortcuts`, `allow_ctrl_text_shortcuts`, `block_ctrl_arrows` | Łatki `01`, `02`, `03` | Tak (`macOptionsChanged`) |
| **Okno gry** | `window_resolution`, `window_monitor_mode`, `window_monitor_id`, `window_monitor_name`, `window_position`, `window_position_multi_monitor` | Łatka `01` | Tak — przycisk **„Wymuś na otwartych oknach”** (`macWindowGeometryApply`) |
| **Preload mapy** | `preload_map_sprites`, `preload_ram_limit_gb`, `preload_mc_reduce_ram`, `preload_mc_ram_limit_gb` | Łatka `05` | Od następnego uruchomienia okna gry |

---

## 5. Budowanie, podpis i kanał publikacji (`game-release`)

### Skrypt `build_macos_template.sh` (6 kroków)
1. Klonuje/aktualizuje przypięty commit `opentibiabr/otclient` (`upstream.conf`).
2. Weryfikuje (`--check`) i nakłada wszystkie łatki `patches/[0-9][0-9]-*.patch` (tryb `--verify-patches-only` działa również na Linuxie).
3. Wykrywa lub klonuje `vcpkg` (`VCPKG_BASELINE`) z obsługą binarnego cache (`VCPKG_DEFAULT_BINARY_CACHE`).
4. Konfiguruje CMake + Ninja (`Release`, `arm64`, C++23, `MACOSX_DEPLOYMENT_TARGET=14.0`, `BUILD_STATIC_LIBRARY=ON`, `SPEED_UP_BUILD_UNITY=ON`, `TOGGLE_BOT_PROTECTION=OFF`, `ccache` gdy dostępny).
5. Kompiluje cel `otclient`.
6. Weryfikuje binarkę (`lipo -archs`, `otool -L` — brak niesystemowych zależności spoza `/System/Library/`, `/usr/lib/`, `@rpath`, `@executable_path`, `@loader_path`), uzupełnia `Info.plist` (m.in. `XXXOTSBuildDate`, `LSSupportsGameMode = true`, `GCSupportsGameMode = true`, `LSMultipleInstancesProhibited = false`), czyści kwarantannę (`xattr -cr`), podpisuje ad-hoc (`codesign --force --deep --sign -` + `--verify --deep --strict`), pakuje `OTClientTemplate.app.zip` (`ditto`) oraz generuje `mac_client.json` z `templateSha256`, `templateSize` i `patchesSha256`.

### Workflow CI `.github/workflows/build-macos-game-engine.yml`
- **Wyzwalanie:** `push` na `main` przy zmianach w `MACOS-Launcher/xxxots-app/**` (z wyłączeniem plików dokumentacji `!MACOS-Launcher/xxxots-app/*.md`) lub w pliku workflowa, oraz ręcznie przez `workflow_dispatch` (`publish_release`, `force_clean_cache`, `verify_swift_launcher`).
- **Dynamiczna wersja i opis zmian:** workflow pobiera wersję (`resolve-game-app`) oraz opis zmian (`extract-game-app`) bezpośrednio z głównego `CHANGELOG.md` — identycznie jak wydania launcherów macOS i Windows (możliwe nadpisanie lokalne przez `--version` lub zmienną `MAC_CLIENT_VERSION` w `build_macos_template.sh`).
- **Etap Fail-Fast (~15 s):** pełna kompilacja wszystkich plików `.swift` launchera (`arm64-apple-macos14.0`) przed startem kompilacji C++.
- **Cache:** binarny cache `vcpkg` + `ccache` (twardy limit **2 GB**). Klucz cache liczy się wyłącznie z czystych plików zależności OTC (nigdy z `patches/*.patch`).
- **Atomowa publikacja:** najpierw `OTClientTemplate.app.zip`, a dopiero po sukcesie `mac_client.json` pod stały, płaski tag Pre-release **`game-release`** (`--prerelease --latest=false` — nigdy nie narusza `releases/latest` launchera ani Windowsa).

### Współpraca z Admin EXE Radar (`.github/workflows/watch-admin-exe.yml`)
- Co 12 godzin porównuje SHA-256 oficjalnych binarek `.exe` serwerów **Naroxx Long** i **Naroxx ULTRA** (`.github/scripts/exe_radar.py`).
- Przy zmianie binarki ekstraktuje nazwy symboli C++/Lua/protokołu, zakłada/aktualizuje alerty w GitHub Issues z etykietami `exe-radar` i `game-app`, ułatwiając wczesne wykrywanie zmian wymagających aktualizacji łatek `04-xxxots-server-compat.patch`.

---

## 6. Szybkie komendy lokalne

```bash
# Tylko weryfikacja, czy łatki nakładają się czysto na commit z upstream.conf (macOS lub Linux)
bash MACOS-Launcher/xxxots-app/build_macos_template.sh --verify-patches-only

# Pełny build szablonu na Apple Silicon Mac
bash MACOS-Launcher/xxxots-app/build_macos_template.sh

# Czysta konfiguracja CMake (np. po aktualizacji upstream.conf)
bash MACOS-Launcher/xxxots-app/build_macos_template.sh --clean-build
```

> **Uwaga o Dostępności (Accessibility):** każda przebudowa i podpis ad-hoc zmienia `CDHash` binarki `.app`. Jeśli użytkownik korzysta z opcjonalnego trybu PRO `CGEventTap` dla `block_ctrl_arrows`, macOS wymaga ponownego zaznaczenia aplikacji w *Ustawienia systemowe → Prywatność i ochrona → Dostępność* — launcher przypomina o tym automatycznie po podmianie paczki.
