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
    ├── 01-cocoa-window-and-options.patch   # Okno Cocoa, opcje mac_options.cfg, skróty tekstowe Cmd/Ctrl, menu Quit/MC, dynamiczny tytuł okna, geometria, SkyLight/CGEventTap, Darwin Notifications
    ├── 02-textedit-mac-focus-and-hotkeys.patch  # Fokus/zaznaczanie w UITextEdit (ekran logowania) + dwukierunkowa synchronizacja KeyCodeDescs Control/Ctrl
    ├── 03-client-titlebar-hooks.patch      # Hooki online/offline + odświeżanie dynamicznego tytułu okna (game.cpp, localplayer.cpp, player.cpp)
    ├── 04-xxxots-server-compat.patch       # Kompatybilność protokołu XXXOTS, CP1250->Unicode TTF, httplogin (TLS + g_asyncDispatcher), g_window.setGeometry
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

### `01-cocoa-window-and-options.patch` *(`cocoawindow.*`, `platformwindow.h`, `graphicalapplication.*`, `adaptativeframecounter.*`)*
- **Odczyt konfiguracji `mac_options.cfg`:** `otclientEnsureMacOptionsPath()` (wywoływane w konstruktorze `101` z ustawieniem `cwd` oraz leniwie bez `chdir` przy kolejnych odczytach, ze wsparciem dla `XXXOTS-OTClient` i `XXXOTSULTRA-OTClient`) oraz `otclientLoadMacOptions()` wczytują 15 aktywnych kluczy okna, klawiatury i myszy (`fix_mouse_scaling`, `custom_mc_force_exit`, `dynamic_window_title`, `swap_ctrl_cmd`, `rotate_ctrl_only`, `separate_hotkey_mods`, `keep_cmd_text_shortcuts`, `allow_ctrl_text_shortcuts`, `block_ctrl_arrows`, `background_fps_limit`, `window_resolution`, `window_monitor_mode`, `window_monitor_id`, `window_monitor_name`, `window_position`). Przestarzały klucz `window_position_multi_monitor` jest jawnie ignorowany (no-op dla kompatybilności wstecznej). Współdzielone między wątkami przełączniki (`dynamic_window_title`, `swap_ctrl_cmd`, `separate_hotkey_mods`, `block_ctrl_arrows`) są przechowywane w `std::atomic<bool>`.
- **Dynamiczny tytuł okna macOS (`dynamic_window_title`, domyślnie ON):**
  - Format online w UTF-8 (`NSUTF8StringEncoding`): `<Świat> • <Nick> <Level> <Profesja>` (np. `XXXOTS Long • Barbel 450 EK`, środkowa kropka `•` U+2022 / `\xE2\x80\xA2`, fallback świata z `CFBundleDisplayName` / `XXXOTS Long`).
  - Mapowanie skrótów profesji: `EK`/`K`, `RP`/`P`, `ED`/`D`, `MS`/`S`, `EM`/`M`, czysta obsługa braku profesji (Rookgaard) oraz bezpieczny fallback dla nieznanego ID bez wiszącej spacji.
  - Ochrona przed nadpisywaniem w `CocoaWindow::setTitle`: w trakcie gry online ignoruje próby nadpisania tytułu przez wbudowane skrypty klienta (`OTClient - Nick`), zachowując jednocześnie bazowy tytuł offline i przywracając go czysto po wylogowaniu (`otclientSetGameOnline(false)`).
  - Pełny Live-Reload po Darwin Notification `com.xxxots.launcher.macOptionsChanged` (`otclientSyncDynamicTitleWithOptions()`).
- **Menu aplikacji, skróty tekstowe i ikona Docka:**
  - `appMenu` udostępnia standardową akcję `Quit` (`⌘Q` → `@selector(terminate:)`) obok `New Client (MC)` (`⌃⇧N`) i `Force Exit (X-Log)` (`⌃⇧⌘Q`); lokalny monitor klawiatury blokuje `⌘Q` wyłącznie gdy `custom_mc_force_exit` jest aktywne i postać jest online (`g_otGameOnline`).
  - Mapowanie natywnych skrótów tekstowych (`⌘` + `A/C/V/X/Z` przez `keep_cmd_text_shortcuts` oraz podopcja `⌃` + `A/C/V/X/Z` przez `allow_ctrl_text_shortcuts`) na `Fw::KeyCtrl` odbywa się w `CocoaWindow::handleKeyEvent`.
  - `CocoaWindow::setIcon` jest celowo pustą operacją (`(void)file;`), aby nie nadpisywać dedykowanej ikony `.icns` pakietu `.app` (Long / ULTRA) w Docku i App Switcherze.
- **Geometria okna, strażnik startowy i wiele monitorów:**
  - Obsługa presetów rozdzielczości w punktach logicznych (`Auto`, `1280x720`, `1600x900`, `1920x1080`, `2560x1440`, `3840x2160`), wyboru monitora (`auto` = ostatni ekran, `primary` = zawsze główny, `mouse`, `display` po ID/nazwie) oraz zawsze aktywnego wyrównania (`auto`, `left`, `center`, `right`).
  - **Strażnik startowej geometrii Lua:** blokuje programowe wywołania `move()`, `resize()` i `maximize()` z `config.otml` od `init()` przez ~2 s po `show()` (lub do pierwszego ręcznego ruchu/zmiany rozmiaru przez gracza), każdorazowo synchronizując `m_size`, `m_position`, `m_maximized` i viewport OpenGL przez `syncWindowMetricsAndGL()`.
  - **Dwuetapowe ustawianie ramki i ochrona re-entrancy (`applyWindowFrameGuarded`):** wyłącza `NSWindowRestoration` (`setRestorable:NO`), przenosi najpierw origin na docelowy ekran przed właściwym `setFrame:`, weryfikuje pozycję po `show()` i po 250 ms (ochrona przed macOS Spaces) oraz izoluje wszystkie programowe `setFrame:` flagą `m_isApplyingConfiguredGeometry` + licznikiem generacji `m_geometryApplyGeneration`.
  - Odświeżanie kontekstu OpenGL przy przenoszeniu okna między monitorami o różnym `backingScaleFactor` (np. Retina `2x` ↔ `1x`).
  - Zapamiętywanie ostatniej pozycji, rozmiaru, monitora i stanu zmaksymalizowania (`OTLastWindowMaximized` w `NSUserDefaults`, `otclientFlushWindowFrameBeforeExit`) bez nadpisywania zapisanej ramki `Auto` przez presety ani przez „Wymuś”.
- **Blokada skrótów systemowych `Control + Strzałki` (MC-safe):**
  - Wykorzystuje prywatny framework **`SkyLight.framework`** na kolejce szeregowej `com.xxxots.game.hotkeyguard` (lista ID `kOTArrowHotkeyIds[10] = {32..37, 79..82}`, per-użytkownikowa współdzielona maska stanu w `NSTemporaryDirectory()` jako `xxxots_hk_mask_<uid>.bin` oraz 60 ms MC-debounce przy przełączaniu między oknami MC).
  - Opcjonalny **tryb PRO (`CGEventTap`)**: jeśli aplikacja posiada uprawnienie *Dostępność*, tworzy `CGEventTapCreate(kCGHIDEventTap, ...)` na dedykowanym wątku `std::thread` z własną pętlą `CFRunLoop` bez cyklicznego budzenia (auto-ponowne włączenie po timeout, wyłączenie tapu po utracie fokusu, zatrzymanie przez `CFRunLoopPerformBlock` + `join()`).
  - Bezpieczne sprzątanie przy wyjściu: `CocoaWindow::terminate()` zwalnia monitor klawiatury (`g_otKeyMonitor`) i token `g_otGameplayActivity`, a pojedynczy obserwator `NSApplicationWillTerminateNotification` zapisuje ramkę okna i przywraca skróty systemowe (`otclientHotkeyGuardRestoreOnExit()`).
- **Live-Reload bez pollingu (Darwin Notifications):**
  - `com.xxxots.launcher.macOptionsChanged` → wywołuje `reloadMacOptions()`, ponownie wczytuje `mac_options.cfg`, przelicza `internalInitKeyMap()`, synchronizuje strażnika `block_ctrl_arrows`, aktualizuje dynamiczny tytuł okna i wywołuje zarejestrowany hook wątku Lua (`otclientRegisterMacOptionsReloadLuaHook`) dla synchronizacji etykiet hotkeyów.
  - `com.xxxots.launcher.macWindowGeometryApply` → wywołuje `applyConfiguredWindowGeometry(true)` do natychmiastowego przemieszczenia/przeskalowania otwartych okien.
- **Wydajność okna (`graphicalapplication.*`, `adaptativeframecounter.*`, `platformwindow.h`):**
  - Rysowanie jest wstrzymane, gdy okna nie widać (minimalizacja, pełne zasłonięcie, inny Space) — `NSWindowDidChangeOcclusionStateNotification` ustawia `m_occluded`, a obie pętle sprawdzają `canRender()`. Sieć i skrypty działają dalej (odpytywanie co 10 ms).
  - `background_fps_limit` (`0` = bez limitu, `15..240`) ogranicza FPS widocznego okna bez fokusu.
  - Token `NSProcessInfo` (ochrona przed App Nap) jest trzymany tylko, gdy postać jest online, i nie blokuje usypiania Maca.
  - Wątek gry zapisuje informację o aktywnym polu tekstowym do `std::atomic<bool>`; obsługa klawiszy nie czyta drzewa UI. `move()`/`resize()`/`maximize()` wywołane z wątku gry są przenoszone na wątek główny.
- **Poprawki myszy / HiDPI i stanu online:** bezpieczne skalowanie kursora na Retina (`m_displayDensity > 0.0f`) oraz obsługa `otclientSetGameOnline(bool)` i `otclientUpdateDynamicWindowTitle(...)` (wywoływanych przez łatkę `03`) na potrzeby ochrony `⌘Q` i paska tytułu.

### `02-textedit-mac-focus-and-hotkeys.patch` *(`uitextedit.h`, `uitextedit.cpp`)*
- **Fokus i zaznaczanie w `UITextEdit`:** poprawia klikanie myszą i obsługę fokusu w polach tekstowych (mapowanie samych skrótów `⌘`/`⌃` + `A/C/V/X/Z` realizuje łatka `01` w `cocoawindow.mm`). Destruktor `~UITextEdit()` czyści surowe wskaźniki ze zbioru `g_disarmedLoginFields` i `g_pendingLoginSelectOnRelease`.
- **Ekran logowania:** automatyczne zaznaczanie `accountNameTextEdit` wyzwalane wyłącznie w `UITextEdit::onVisibilityChange(true)` (przez jednorazowe zdarzenie `g_dispatcher` z `std::weak_ptr`), bez nadpisywania fokusu, jeśli fokus posiada już inne widoczne pole edycyjne w tym samym oknie (np. `accountPasswordTextEdit`).
- **Dwukierunkowe rozdzielenie `Control` i `Command` w hotkeyach:** `syncMacSeparateHotkeyModsOnLuaThread()` przełącza `KeyCodeDescs[Fw::KeyCtrl]` pomiędzy `"Control"` i `"Ctrl"` przy inicjalizacji oraz na żywo po Darwin Notification (`otclientRegisterMacOptionsReloadLuaHook`), bez pollingu w `drawSelf()`.

### `03-client-titlebar-hooks.patch` *(`game.cpp`, `localplayer.cpp`, `player.cpp`)*
- Łatka pod `#ifdef __APPLE__` spięta z łatką `01`:
  - W `Game::processGameStart()`: ustawia stan online (`otclientSetGameOnline(true)`), natychmiast odświeża tytuł okna (`otclientRefreshDynamicWindowTitle()`), planuje dwa opóźnione odświeżenia (`200 ms` i `700 ms`) na wypadek późniejszego pakietu profesji/świata oraz ponawia synchronizację po `onGameStart`.
  - W `Game::processGameEnd()` i `Game::resetGameStates()`: anuluje zaplanowane timery i przywraca bazowy tytuł okna (`otclientSetGameOnline(false)`).
  - W `LocalPlayer::setLevel(...)` (przy zmianie całkowitego poziomu) oraz `Player::setVocation(...)` (dla `isLocalPlayer()`): aktualizuje tytuł okna na żywo.

### `04-xxxots-server-compat.patch` *(11 plików w `src/client/` i `src/framework/`)*
- **Protokół Task Hunting i Reward Chest:**
  - `Game::taskHuntingAction` + `ProtocolGame::sendTaskHuntingAction` (z obsługą parametru `upgrade` przekazanego z Lua jako `bool` lub `uint8_t`), poprawione parsowanie `parseTaskHuntingBasicData` i `parseTaskHuntingData`.
  - `Game::rewardChestCollect` + `ProtocolGame::sendRewardChestCollect` oraz rejestracja w `client/luafunctions.cpp`.
- **HTTP Status (`httplogin.h/.cpp`):** metoda `LoginHttp::statusRequest(host, path, port, requestType)` wysyłająca zapytanie przez `g_asyncDispatcher` z serializacją JSON (`nlohmann::json`), pełną weryfikacją certyfikatu TLS (`./cacert.pem` lub systemowy `/etc/ssl/cert.pem` na macOS) i kontrolą zamykania procesu (`g_app.isTerminated() || g_app.isStopping()`), przekazująca wynik do `EnterGame.onStatusResponse` przez `g_dispatcher` (zarejestrowana w `framework/luafunctions.cpp`).
- **Geometria z Lua (`platformwindow.h` + `framework/luafunctions.cpp`):** udostępnienie `g_window.setGeometry(x, y, w, h)` i `g_window.setRect(rect)`.
- **Polskie znaki w fontach TTF (`ttfloader.cpp`):** dodana funkcja `cp1250ToUnicode(uint32_t c)` dla prawidłowego renderowania znaków kodowania CP1250.

### `05-macos-native-perf.patch` *(`spriteappearances.h/.cpp`, `thingtypemanager.cpp`)*
- **Równoległy preload arkuszy `.bmp.lzma` na Apple Silicon (P-cores):**
  - Czyta 4 własne klucze z `mac_options.cfg`: `preload_map_sprites` (`auto` / `on` / `off`), `preload_ram_limit_gb` (domyślnie `6 GB`, silnik akceptuje `2..32 GB`; presety UI launchera: `2..12 GB`), `preload_mc_reduce_ram` (domyślnie włączone), `preload_mc_ram_limit_gb` (domyślnie `3 GB`, silnik akceptuje `0..32 GB` z ograniczeniem do limitu głównego okna; presety UI launchera: `0..6 GB`).
  - Tryb `auto` wczytuje tylko arkusze priorytetowe (ok. 0,7 GB), `on` — wszystkie (ok. 3,5 GB na okno).
  - W trybie `auto` automatycznie pomija preload na maszynach z `< 16 GB RAM` (`kAutoMinSystemRamBytes`) lub przy nieznanym rozmiarze pamięci (`ramBytes == 0`).
  - Wykrywa liczbę rdzeni wydajnościowych (`getPerformanceCoreCount()`), uruchamia wątki robocze w kolejce GCD `QOS_CLASS_USER_INITIATED` i priorytetyzuje arkusze powiązane z **Items / Effects / Missiles** (przekazane z `thingtypemanager.cpp` do `startBackgroundPreload`).
  - Kontroluje zużycie pamięci przez `vmInfo.phys_footprint` / `peak_footprint` z marginesem bezpieczeństwa `64 MiB` (`kSoftStopHeadroomBytes`), a dla kolejnych okien MC (`mc_window=#2+`, wykrywanych po nazwie binarki i pakietu `.app` z wykluczeniem launchera) potrafi obniżyć limit lub wyłączyć preload (`mc_limit=0GB`).
- **Bezpieczeństwo wątkowe i zamykania:**
  - Bezpośredni odczyt arkuszy z dysku w wątkach tła (`std::ifstream`), per-wątkowy bufor dekompresji `scratch` przekazywany do dekodera (z `thread_local` `threadScratch` jako fallbackiem przy wywołaniach bez zewnętrznego bufora), bariera wyjątków `try/catch` + RAII `WorkerFinishGuard` na granicy `extern "C"` dla GCD oraz bezpieczne logowanie przez `g_dispatcher` (`logFromBackgroundSafe`).
  - Współdzielony stan sesji i synchronizacji w `std::shared_ptr<SyncState>` / `std::shared_ptr<PreloadSession>`, timeout `waitForInFlight` **2000 ms** (`OT_MAC_PRELOAD_WAIT_TIMEOUT`) oraz pełne zatrzymanie wątków roboczych przy `unload()` i `~SpriteAppearances()` (`stopBackgroundPreload(wait)`, `DISPATCH_TIME_FOREVER`).
  - Logi diagnostyczne: `OT_MAC_PRELOAD_START`, `OT_MAC_PRELOAD_DONE`, `OT_MAC_PRELOAD_SKIP`, `OT_MAC_PRELOAD_WAIT_TIMEOUT`.

---

## 4. Kontrakt `mac_options.cfg` (20 kluczy)

Plik `mac_options.cfg` jest zapisywany atomowo przez launcher do katalogu klienta (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`) i chroniony regułą `do_not_modify`.

| Grupa | Klucze | Odbiorca w silniku | Live-Reload |
| :--- | :--- | :--- | :--- |
| **Mysz, MC i tytuł** | `fix_mouse_scaling`, `custom_mc_force_exit`, `dynamic_window_title` | Łatki `01`, `03` | Tak (`macOptionsChanged`) |
| **Klawiatura** | `swap_ctrl_cmd`, `rotate_ctrl_only`, `separate_hotkey_mods`, `keep_cmd_text_shortcuts`, `allow_ctrl_text_shortcuts`, `block_ctrl_arrows` | Łatki `01`, `02`, `03` | Tak (`macOptionsChanged`) |
| **Okno gry** | `window_resolution`, `window_monitor_mode`, `window_monitor_id`, `window_monitor_name`, `window_position`, `window_position_multi_monitor` *(przestarzały, no-op)* | Łatka `01` | Tak — przycisk **„Wymuś na otwartych oknach”** (`macWindowGeometryApply`) |
| **Wydajność** | `background_fps_limit` | Łatka `01` | Tak (`macOptionsChanged`) |
| **Preload mapy** | `preload_map_sprites`, `preload_ram_limit_gb`, `preload_mc_reduce_ram`, `preload_mc_ram_limit_gb` | Łatka `05` | Od następnego uruchomienia okna gry |

---

## 5. Budowanie, podpis i kanał publikacji (`game-release`)

### Skrypt `build_macos_template.sh` (6 kroków)
1. Klonuje/aktualizuje przypięty commit `opentibiabr/otclient` (`upstream.conf`).
2. Weryfikuje (`--check`) i nakłada wszystkie łatki `patches/[0-9][0-9]-*.patch` (tryb `--verify-patches-only` działa również na Linuxie).
3. Wykrywa lub klonuje `vcpkg` (`VCPKG_BASELINE`) z obsługą binarnego cache (`VCPKG_DEFAULT_BINARY_CACHE`).
4. Konfiguruje CMake + Ninja (`Release`, `arm64`, C++23, `MACOSX_DEPLOYMENT_TARGET=14.0`, `BUILD_STATIC_LIBRARY=ON`, `SPEED_UP_BUILD_UNITY=ON`, `TOGGLE_BOT_PROTECTION=OFF`, `ccache` gdy dostępny).
5. Kompiluje cel `otclient`.
6. Weryfikuje binarkę (`lipo -archs`, `otool -L` — brak niesystemowych zależności spoza `/System/Library/`, `/usr/lib/`, `@rpath`, `@executable_path`, `@loader_path` oraz `otool -l` — brak `LC_RPATH` wskazujących na `/opt/homebrew` lub `/usr/local`), uzupełnia `Info.plist` (m.in. `XXXOTSBuildDate`, `LSSupportsGameMode = true`, `GCSupportsGameMode = true`, `LSMultipleInstancesProhibited = false`), zapisuje kopię z symbolami (`dist/OTClient-symbols.zip`) i odchudza binarkę (`strip -x`), czyści kwarantannę (`xattr -cr`), podpisuje ad-hoc (`codesign --force --deep --sign -` + `--verify --deep --strict`), pakuje `OTClientTemplate.app.zip` (`ditto`) oraz generuje `mac_client.json` z `templateSha256`, `templateSize` i `patchesSha256`.

### Workflow CI `.github/workflows/build-macos-game-engine.yml`
- **Wyzwalanie i runner:** `push` na `main` przy zmianach w `MACOS-Launcher/xxxots-app/**` (z wyłączeniem plików dokumentacji `!MACOS-Launcher/xxxots-app/*.md`) lub w pliku workflowa, oraz ręcznie przez `workflow_dispatch` (`publish_release`, `force_clean_cache`, `verify_swift_launcher`). Job kompilacji działa na przypiętym obrazie `macos-15`.
- **Dynamiczna wersja i opis zmian:** workflow pobiera wersję (`resolve-game-app`) oraz opis zmian (`extract-game-app`) bezpośrednio z głównego `CHANGELOG.md` — identycznie jak wydania launcherów macOS i Windows (możliwe nadpisanie lokalne przez `--version` lub zmienną `MAC_CLIENT_VERSION` w `build_macos_template.sh`).
- **Etap Fail-Fast (~15 s):** pełna kompilacja wszystkich plików `.swift` launchera (`arm64-apple-macos14.0`) przed startem kompilacji C++.
- **Cache (`restore` + `save`):** binarny cache `vcpkg` (kluczowany wyłącznie z czystych plików zależności OTC) oraz `ccache` (twardy limit **2 GB**, kluczowany dodatkowo hashem łatek `patches_hash` dla przyrostowych trafień). Parametr `force_clean_cache` pomija odtwarzanie i zapisuje świeży wpis z nowym `github.run_id`, nadpisując stary cache dla kolejnych uruchomień.
- **Atomowa, nieprzerywalna publikacja:** osobny job `publish-game-release` (`ubuntu-latest`, `concurrency.cancel-in-progress: false`) pobiera gotowe artefakty z joba budowania, przesuwa tag git `game-release` na aktualny `GITHUB_SHA`, a następnie wysyła najpierw `OTClientTemplate.app.zip` i dopiero po sukcesie `mac_client.json` pod stały Pre-release **`game-release`** (`--prerelease --latest=false` — nigdy nie narusza `releases/latest` launchera ani Windowsa).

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
