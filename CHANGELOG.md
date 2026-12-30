# 📋 Changelog — XXXOTS Launcher

| System | Najnowsza wersja | Data | Link |
| :--- | :---: | :---: | :--- |
| 🍎🪟 **Launcher (macOS i Windows)** | `v1.2.9` | 2026-12-30 | [Przejdź do zmian](#v1-2-9) |
| 🧩 **macOS `game.app`** *(custom OTClient)* | `v1.2.7` *(kanał `game-release`, dynamicznie z `CHANGELOG.md`)* | 2026-12-28 | [Ostatnie zmiany silnika](#v1-2-7-game-app) |

---

<a id="v1-2-9"></a>
## 🌐 macOS & Windows — `v1.2.9` [2026-12-30]

**Poprawka na macOS: launcher w tle nie wyskakuje już sam na wierzch**

### 🍎 Tylko macOS

#### 🐛 Naprawiono
* **Launcher wyskakujący na wierzch bez powodu:** opcja „Aktywuj launcher po zamknięciu ostatniego klienta” reagowała też na kopie gry uruchomione spoza folderu launchera. Teraz okno wraca na wierzch tylko po zamknięciu gry z folderu klienta tego launchera.

---

<a id="v1-2-8"></a>
## 🌐 macOS & Windows — `v1.2.8` [2026-12-28]

**Poprawka na macOS: przycisk „Graj” nie ma już stałej ramki zaznaczenia**

### 🍎 Tylko macOS

#### 🐛 Naprawiono
* **Ramka wokół przycisku „Graj”:** przy włączonej w macOS nawigacji klawiaturą system sam zaznaczał przycisk i rysował wokół niego kolorową obwódkę. Launcher nie pokazuje już takich ramek.

#### 🔧 Zmieniono
* **Przyciski launchera nie przyjmują fokusu klawiatury:** nie można już przejść na nie klawiszem `Tab` ani uruchomić ich spacją lub Enterem. Obsługa myszą i VoiceOver działa jak wcześniej.

---

<a id="v1-2-7"></a>
## 🌐 macOS & Windows — `v1.2.7` [2026-12-28]

**Lepsza ochrona Twoich plików i reguł, bezpieczniejsze aktualizacje oraz mniejsze zużycie procesora i pamięci przez natywną grę na macOS**

### 🌐 Wspólne zmiany (macOS & Windows)

#### 🔒 Bezpieczeństwo i stabilność
* **Uszkodzony plik reguł ochrony nie jest już nadpisywany:** literówka w `protection_rules.local.json` nie kasuje Twoich reguł. Launcher pokazuje miejsce błędu i wstrzymuje aktualizacje do czasu poprawienia pliku.
* **Ręczne zmiany w regułach nie giną:** zapis ustawień nie cofa już tego, co dopiszesz w edytorze tekstu.
* **Własne pliki w `barbel_wiki/custom/`:** aktualizacja BarbelMods nie nadpisuje plików, które zmienisz.
* **Kopia przed nadpisaniem:** pozostałe zmienione przez Ciebie pliki BarbelMods są przed podmianą kopiowane.
* **Jeden numer wersji:** od tego wydania macOS i Windows zawsze mają ten sam numer.
* **Nieudana aktualizacja launchera:** zobaczysz komunikat, a ta sama wersja nie będzie instalować się automatycznie w kółko.

#### 🐛 Naprawiono
* **Gdy serwer aktualizacji nie odpowiada**, możesz wejść do launchera bez sprawdzania aktualizacji i uruchomić zainstalowaną grę.

### 🍎 Tylko macOS

#### ✨ Dodano
* **`Sprawdź pliki`** w `Ustawienia → Aktualizacje`: porównuje pliki klienta z serwerem i pobiera uszkodzone lub brakujące.
* **`Limit FPS okna w tle`** w `Ustawienia → Ogólne` (nowy, 20. klucz `mac_options.cfg`): widoczne, ale nieaktywne okno gry może rysować rzadziej.

#### 🔧 Zmieniono
* **Usuwanie przenosi pliki do Kosza:** dotyczy odinstalowania gry, pełnego odinstalowania i usuwania BarbelMods. Okna z pytaniem mówią wprost, że obejmuje to także Twoje mody.
* **Stare moduły gry:** po aktualizacji pliki z `modules/`, których serwer już nie używa, trafiają do Kosza (chronione zostają).
* **Aktualizacja BarbelMods „wszystko albo nic”:** błąd w połowie nie zostawia mieszanki wersji.
* **Zamykanie w trakcie operacji:** launcher pyta o potwierdzenie i czeka na bezpieczne zakończenie.
* **Dostępność:** przyciski można obsłużyć klawiaturą i mają nazwy dla VoiceOver.

#### 🐛 Naprawiono
* Status „Sprawdzanie” nie zawiesza się po przerwanym sprawdzeniu silnika gry.
* Kolejne okno gry (MC) uruchamia się także wtedy, gdy czeka aktualizacja silnika.
* Wybranie pliku spoza klienta nie tworzy już mylącej reguły ochrony.
* Uszkodzony plik ustawień launchera jest kopiowany, a launcher informuje o przywróceniu ustawień domyślnych.

### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-7-game-app"></a>

#### ⚡ Wydajność
* **Gra nie rysuje, gdy okna nie widać** (minimalizacja, pełne zasłonięcie, inny pulpit). Połączenie i skrypty działają dalej.
* **Mniej pamięci:** wczytywanie grafik w trybie `auto` obejmuje tylko przedmioty, efekty i pociski (ok. 0,7 GB). Tryb `on` wczytuje wszystko (ok. 3,5 GB na okno). Redukcja dla kolejnych okien MC jest domyślnie włączona przy nowych ustawieniach.
* Obsługa limitu FPS okna w tle, mniejsza binarka i krótsze limity czasu zapytania o status serwera.
* Przechwytywanie klawiatury (tryb PRO `Control + Strzałki`) nie działa poza grą i nie wybudza cyklicznie procesora.

#### 🐛 Naprawiono
* Usunięto błąd pamięci w mechanizmie chroniącym grę przed usypianiem przez macOS (ryzyko zamknięcia z błędem). Ochrona działa teraz tylko, gdy postać jest online, i nie blokuje usypiania Maca.
* Skróty kopiuj/wklej nie czytają już interfejsu gry z niewłaściwego wątku (ryzyko losowych awarii).
* Zmiany rozmiaru okna ze skryptów wykonują się na właściwym wątku.
* Naprawiono drobne wycieki pamięci.

### 🪟 Tylko Windows

#### ✨ Dodano i zmieniono
* **Potwierdzenie przy dużym sprzątaniu:** gdy aktualizacja chce usunąć ponad 100 plików, launcher pyta o zgodę. Usunięte pliki są wypisywane w logu.
* **Wyłączanie BarbelMods:** Twoje własne i zmienione pliki trafiają do `barbel_mods_backup/`.
* **Jedna instancja:** druga kopia launchera z tego samego folderu się nie uruchomi, a gry nie da się włączyć w trakcie operacji na jej plikach.

#### 🐛 Naprawiono
* Pusta lub niekompletna lista plików z serwera nie czyści już folderu gry.
* Aktualizacja zawsze pobiera świeże dane o wersji, także gdy launcher stał otwarty wiele godzin.
* Reguły z nawiasami `[ ]` i `{ }` naprawdę chronią pliki, a błędny wzorzec jest zgłaszany.
* `Napraw .exe` przywraca `mods/xxxotsrc.lua`, jeśli nie udało się to przy wyłączaniu BarbelMods.
* Skrypt podmiany launchera nie usuwa starej wersji, zanim nowa nie jest na miejscu.

#### 🔒 Wydania
* Przypięte wersje bibliotek (`Cargo.lock`, `package-lock.json`), atrapa podglądu nie trafia już do programu, nieudaną publikację wydania można powtórzyć, a każdy nieudany test zatrzymuje wydanie.

---

<a id="v1-2-6"></a>
## 🌐 macOS & Windows — `v1.2.6` [2026-12-27]

**Dynamiczny tytuł okna gry na macOS (`<Świat> • <Nick> <Level> <Profesja>`), płynny pasek postępu pobierania na Windows, ukrywanie dodatków przed instalacją podstawki z dopasowanymi nazwami przycisków oraz duży pakiet poprawek stabilności i bezpieczeństwa (`game.app` + Launcher)**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano i poprawiono

* **Czystszy ekran przed instalacją gry i dopasowane podpisy głównego przycisku:**
  * Przed zainstalowaniem podstawowej gry przycisk wyświetla wyłącznie **`Pobierz grę`** — bez pokazywania aktualizacji, zakresu ani statusu dodatków (**BarbelMods** / silnik macOS).
  * Po zainstalowaniu podstawki etykieta przycisku dopasowuje się bezpośrednio do wykrytego wariantu: **`Pobierz BarbelMods`** (pierwsza instalacja) lub **`Aktualizuj BarbelMods`** (aktualizacja nakładki) oraz **`Aktualizuj grę`** dla plików gry.
* **Utwardzenie bezpieczeństwa i stabilności launchera (audyt kodu):**
  * Twarde limity rozmiaru pobieranych plików i strumieniowej dekompresji, ścisła walidacja adresów URL oraz ścieżek manifestów, atomowe zapisy z bezpiecznym rollbackiem oraz dodatkowe zabezpieczenia przy pełnym odinstalowaniu (ochrona katalogu nadrzędnego).
* **Dokumentacja i media:**
  * Zwolniono i poprawiono czytelność animacji przejść trybów w `docs/media/anim-modes-transitions.webp`.

### 🍎 Tylko macOS

#### ✨ Dodano i zmieniono

* **Przełącznik `Dynamiczny tytuł okna` w `Ustawienia → Ogólne`:**
  * Dodano opcję `dynamic_window_title` (domyślnie włączoną) w sekcji **`KLIENT GRY (.app)`** (`mac_options.cfg` rozszerzone do **19 kluczy**) z natychmiastową obsługą **Live-Reload** przez Darwin Notification (`com.xxxots.launcher.macOptionsChanged`) bez restartowania gry.
* **Czytelniejsze etykiety aktualizacji silnika macOS:**
  * Zastąpiono mylącą nazwę „klient gry” konkretnymi podpisami na głównym przycisku: **`Pobierz silnik macOS`** / **`Aktualizuj silnik macOS`** (gdy do aktualizacji jest sam silnik `.app`) oraz **`Aktualizuj pakiet`** (gdy aktualizowany jest razem z **BarbelMods**).
* Zaktualizowano `Core/Models.swift`, `Core/Utilities.swift`, `Core/Protection.swift`, `Core/Tuning.swift`, `Core/CryptoAndCompression.swift`, `Networking/RangeHTTPClient.swift`, `Model/LauncherModel*.swift`, `UI/MainActionButtonView.swift`, `UI/Settings/SettingsGeneralTab.swift`, `UI/ServerViews.swift`, `UI/ContentView.swift` oraz `MACOS-Launcher/ARCHITEKTURA_macos.md`.

### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-6-game-app"></a>

#### ✨ Dodano (`01-cocoa-window-and-options.patch`, `03-client-titlebar-hooks.patch`)

* **Natywny dynamiczny tytuł okna gry (`<Świat> • <Nick> <Level> <Profesja>`):**
  * Po zalogowaniu pasek okna automatycznie ustawia tytuł w formacie UTF-8, np. `XXXOTS Long • Barbel 450 EK` (skróty profesji: `EK`/`K`, `RP`/`P`, `ED`/`D`, `MS`/`S`, `EM`/`M`, z obsługą braku profesji / Rookgaardu bez wiszącej spacji i fallbackiem nazwy świata).
  * Ochrona przed nadpisywaniem przez wbudowane skrypty Lua klienta (`OTClient - Nick`), automatyczne odświeżanie przy starcie gry (natychmiast + opóźnione 200 ms i 700 ms na wypadek późniejszego pakietu profesji/świata), przy zmianie poziomu (`LocalPlayer::setLevel`) i profesji (`Player::setVocation`) oraz czysty powrót do bazowego tytułu okna po wylogowaniu (`processGameEnd` / `resetGameStates`).
  * Sterowanie w locie przez `dynamic_window_title=1` w `mac_options.cfg` (Live-Reload bez restartu gry).

#### 🔧 Poprawiono i utwardzono (`patches/01..05`, `build_macos_template.sh`, `build-macos-game-engine.yml`)

* **Łatka `01` (`cocoawindow.mm`):** atomowe (`std::atomic<bool>`) przełączniki współdzielone między wątkami, standardowe `Quit (⌘Q)` w menu aplikacji (blokowane wyłącznie online przy `custom_mc_force_exit=ON`), izolowana per-użytkownikowa maska SkyLight w `NSTemporaryDirectory()` (`xxxots_hk_mask_<uid>.bin`), czystsze zamykanie wątku `CGEventTap` i zwalnianie zasobów w `terminate()`, hook wątku Lua dla Live-Reloadu etykiet klawiszy oraz ochrona ikony `.icns` w Docku.
* **Łatka `02` (`uitextedit.h/.cpp`):** dwukierunkowa synchronizacja etykiet **`Control` ↔ `Ctrl`** na żywo przez Darwin Notification (bez narzutu w `drawSelf()`), bezpieczne czyszczenie wskaźników w `~UITextEdit()` i poprawa zaznaczania pola logowania bez kradzieży fokusu z pola hasła.
* **Łatka `04` (`httplogin.cpp`):** `LoginHttp::statusRequest` przez `g_asyncDispatcher` z serializacją `nlohmann::json`, pełną weryfikacją TLS (`./cacert.pem` / `/etc/ssl/cert.pem`) i ochroną przed wyścigiem przy zamykaniu klienta.
* **Łatka `05` (`spriteappearances.cpp`):** per-wątkowy bufor `scratch`, bariera wyjątków `try/catch` + `WorkerFinishGuard` na granicy GCD, rozszerzony zakres limitów RAM preloadu (`2–32 GB`) i dokładniejsze zliczanie otwartych okien MC.
* **Pipeline budowania i CI:** kontrola `otool -l` (brak `LC_RPATH` wskazujących na `/opt/homebrew` lub `/usr/local`), przypięty runner `macos-15`, odizolowany nieprzerywalny job publikacji `publish-game-release` na `ubuntu-latest` oraz ulepszony cache `vcpkg` + `ccache` kluczowany hashem łatek.

### 🪟 Tylko Windows

#### 🐛 Naprawiono i ulepszono

* **Naprawiony, płynny pasek postępu pobierania (0 → 100%):**
  * Wyeliminowano cofanie się i skakanie procentów podczas wielowątkowego pobierania plików gry — postęp jest teraz agregowany monotonicznie zarówno po stronie backendu Rust (`updater.rs`), jak i po stronie frontendu (`mergeMonotonicProgress` w `src/utils/barbelMods.ts`).
* **Wyrównanie numeracji wydania i utwardzenie backendu:**
  * Wyrównano numerację Windows z `v1.2.4` do wspólnego tagu wydania **`v1.2.6`** (wersja `v1.2.5` była wyłącznie dla macOS), zaktualizowano `src-tauri/src/{updater,lib,barbel_mods,self_update,online,windows_ops,models}.rs`, `src/utils/barbelMods.ts` (oraz testy jednostkowe `barbelMods.test.ts`), `src/components/{ServerTile,SingleServerView,InlineSettingsView}.tsx` i `src/App.tsx`.

---

<a id="v1-2-5"></a>
## 🍎 macOS — `v1.2.5` [2026-12-26]

**Naprawa ustawień rozmiaru, monitora i położenia okna gry na macOS (`game.app` + uproszczona sekcja `OKNO GRY` w launcherze)**

### 🍎 Tylko macOS

#### 🔧 Zmieniono i poprawiono

* **Uproszczona i czytelna sekcja `OKNO GRY` w `Ustawienia → Ogólne`:**
  * Dodano jawny tryb **`Auto (ostatni ekran)`** (`window_monitor_mode=auto`) na górze listy **Monitor** obok opcji **`Główny monitor`**, **`Monitor z kursorem myszy`** oraz listy wykrytych ekranów (wybór **`Główny monitor`** zawsze oznacza teraz główny ekran).
  * Usunięto mylący osobny przełącznik **`Kontroluj pozycję okna na wybranym monitorze`** — wybór położenia **`Auto | Lewa | Środek | Prawa`** jest teraz zawsze aktywny zarówno przy jednym, jak i przy wielu monitorach (zachowano pełną kompatybilność wsteczną przy odczycie starszych plików `launcher_mac_options.json` i zapisie `mac_options.cfg`).
  * Dodano krótki podpis pod listą **Rozdzielczość** wyjaśniający, że presety podane są w **punktach logicznych macOS (`pt`)**, dzięki czemu na skalowanych ekranach Retina / 4K duże presety automatycznie mieszczą się w obszarze roboczym monitora (`visibleFrame`).
* Zaktualizowano `Core/Models.swift` (`windowMonitorMode = "auto"`, kompatybilny dekoder `AppPatchOptions`), `UI/Settings/SettingsGeneralTab.swift`, `UI/SettingsViews.swift` oraz `Model/LauncherModel.swift`.

### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-5-game-app"></a>

#### 🐛 Naprawiono (`01-cocoa-window-and-options.patch`)

* **Blokada nadpisywania rozmiaru i pozycji okna przez startowe Lua z `config.otml`:**
  * Dodano strażnika geometrii startowej w `CocoaWindow` (`move()`, `resize()`, `maximize()`), aktywnego od `init()` przez pierwsze ~2 s po `show()` (lub do pierwszego ręcznego przeciągnięcia/zmiany rozmiaru okna przez gracza), dzięki czemu odczyt `window-size` / `window-pos` / `window-maximized` z `config.otml` nie cofa ustawień z launchera.
  * Podczas blokowania startowych wywołań Lua oraz po każdym ustawieniu ramki wywoływany jest wspólny synchronizator `syncWindowMetricsAndGL()`, gwarantujący spójność `m_size`, `m_position`, `m_maximized` oraz viewportu OpenGL z rzeczywistą ramką `NSWindow`.
* **Niezawodne wczytywanie `mac_options.cfg` niezależnie od kolejności inicjalizacji statycznej:**
  * Dodano leniwe wyznaczanie ścieżki `otclientEnsureMacOptionsPath()`, podniesiono priorytet konstruktora katalogu roboczego (`__attribute__((constructor(101)))`) oraz wymuszono ponowny odczyt `otclientLoadMacOptions()` w `CocoaWindow::init()` i na początku `applyConfiguredWindowGeometry(...)`.
* **Dwuetapowe przenoszenie okna między monitorami + re-entrancy guard + weryfikacja po 250 ms:**
  * Wyłączono przywracanie stanu okna przez macOS (`[m_window setRestorable:NO]`), a każde programowe `setFrameOrigin:` / `setFrame:` (w tym weryfikacja bezpośrednio po `show()` oraz po 250 ms przeciwko przyciąganiu przez macOS Spaces) przechodzi przez wspólną metodę `applyWindowFrameGuarded(...)` z ochroną re-entrancy (`m_isApplyingConfiguredGeometry` + licznik generacji), dzięki czemu delegaty `windowDidMove:` / `windowDidResize:` nie rozbrajają przedwcześnie strażnika i nie nadpisują `NSUserDefaults`.
  * Tryb `window_monitor_mode=primary` zawsze kieruje okno na monitor główny, a zapamiętywanie ostatniego ekranu obsługuje jawny tryb `window_monitor_mode=auto`.
* **Zapamiętywanie stanu zmaksymalizowanego (`OTLastWindowMaximized`) w trybie `Auto`:**
  * `NSUserDefaults` zapisuje teraz również stan zmaksymalizowania okna (`OTLastWindowMaximized`), dzięki czemu pełny tryb `Auto` wiernie odtwarza zmaksymalizowane okno na obszarze roboczym (`visibleFrame`), natomiast sztywne presety rozdzielczości i wyrównania (`Lewa / Środek / Prawa`) otwierają okno dokładnie w zadanym rozmiarze i miejscu.

---

<a id="v1-2-4"></a>
## 🌐 macOS & Windows — `v1.2.4` [2026-12-26]

**Sekcje statusu BarbelMods, Launchera oraz (na macOS) zainstalowanych paczek `.app` na ekranie głównym (tryb 2 i 1 serwera) oraz ujednolicona globalna typografia**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano

* **Sekcja BarbelMods na ekranie głównym (tryb 2 i 1 serwera):**
  * **Tryb 2 serwerów:** kompaktowy blok wierszowy w kafelkach serwerów prezentujący `BarbelMods` + wersję (`v0.0.x`), `Ostatni update` + lokalną datę aktualizacji oraz opcjonalny wiersz `Status` wyłącznie wtedy, gdy wymaga uwagi (`Do pobrania`, `Aktualizacja`, `Błąd sieci`, `Pominięty · wyłączony` lub `Pominięty (wył.)` przy wykrytej nowszej wersji mimo wyłączonej opcji i pozostawionych plików na dysku).
  * **Tryb 1 serwera:** dwupoziomowy dolny dock z czytelnie sformatowanym dolnym pasem (`BarbelMods: v0.0.x | Ostatni update: YYYY-MM-DD · HH:MM` + opcjonalny status oddzielony pionową kreską `|`).
  * **Inteligentne ukrywanie:** gdy nakładka BarbelMods jest wyłączona w Ustawieniach **i** brak jej plików na dysku (np. domyślnie na **XXXOTS ULTRA**), sekcja jest całkowicie ukrywana, a dock w trybie 1 serwera wraca do kompaktowej wysokości.
* **Status aktualizacji Launchera w dolnym pasku (przy nazwie i wersji):**
  * Obok wersji launchera wyświetlany jest deterministyczny status oparty o istniejące ustawienia (`autoCheckLauncherUpdates`) oraz przycisk `Pomiń`: **`Aktualny`** (zielony), **`Pominięto`** (obok przycisku **`Aktualizacja`**), **`Zatrzymano`** (auto-sprawdzanie wyłączone) oraz **`Pominięto i zatrzymano`** (wcześniej pominięta nowsza wersja przy wyłączonym sprawdzaniu).
  * Zapisana wersja `skippedLauncherVersion` jest teraz zachowywana po wyłączeniu auto-sprawdzania aż do faktycznej aktualizacji launchera do wersji równej lub wyższej od pominiętej.

#### 🔧 Zmieniono i poprawiono

* **Ujednolicona, spójna typografia na obu platformach:**
  * Ujednolicono rodzinę fontów w całym interfejsie (**`Plus Jakarta Sans`** z cyframi tabelarycznymi na Windows oraz natywny systemowy font **SF Pro** z `.monospacedDigit()` na macOS — usunięto mieszane nadpisania `.monospaced` / `.rounded`).
  * Podniesiono czytelność i kontrast na kafelkach oraz w dolnym docku: wartości po prawej wyświetlane są czystą białą pogrubioną czcionką, etykiety po lewej szarym pogrubieniem, podtytuły serwerów zostały pogrubione, a datę od godziny rozdziela subtelny separator `·` (`YYYY-MM-DD · HH:MM`).
  * W kafelkach trybu 2 serwerów skompaktowano emblemat i umieszczono rozmiar łatki w wierszu z rozmiarem klienta (`Rozmiar / Patch`), zwalniając miejsce na nowe sekcje bez powiększania okna `880 × 520`.

### 🍎 Tylko macOS

* **Status natywnej paczki silnika `.app` (`XXXOTS Long.app` / `XXXOTS ULTRA.app`) na ekranie głównym:**
  * Wyświetlany osobno dla każdego zainstalowanego klienta (zarówno w stopce kafelka w trybie 2 serwerów, jak i w dolnym pasie docka w trybie 1 serwera) — obejmuje wersję silnika, lokalną datę aktualizacji paczki na Macu (`installedTemplateUpdatedAt` w `launcher_mac_meta.json` z fallbackiem do daty modyfikacji `.app`) oraz stan (`Aktualny`, `Aktualizacja`, `Wstrzymana`, `Zatrzymana`, `Pominięto i zatrzymano`). Gdy paczka `.app` nie jest zainstalowana, wyświetlana jest wyłącznie prosta stopka z nazwą aplikacji.
  * Pasywne wykrywanie nowszej wersji z `mac_client.json` (`gameAppHasRemoteUpdate`) odróżnia `Zatrzymana` od `Pominięto i zatrzymano` bez wymuszania pobierania.
* Zaktualizowano `Core/Models.swift` (`installedTemplateUpdatedAt`, `barbelModsLastUpdatedText`, `barbelModsHasFiles`, `gameAppInstalledVersion`, `gameAppLastUpdatedText`, `gameAppHasRemoteUpdate`), `Core/Utilities.swift` (`resolveBarbelModsDisplay`, `resolveLauncherStatusDisplay`, `resolveMacAppStatusDisplay`), `Model/LauncherModel.swift`, `Model/LauncherModel+Networking.swift`, `Model/LauncherModel+ClientUpdate.swift`, `Model/LauncherModel+AppBundle.swift`, `Model/LauncherModel+SelfUpdate.swift`, `Model/LauncherModel+ProcessAndUninstall.swift`, `UI/ServerViews.swift` (`DateTimeValueText`, dwuwierszowy blok BarbelMods i status `.app`), `UI/ContentView.swift` oraz usunięto mieszane nadpisania `design: .monospaced` / `.rounded` we wszystkich 10 plikach `UI/*.swift`. Brak nowych zmian w kodzie silnika `game.app` względem wydania [`v1.2.1`](#v1-2-1-game-app).

### 🪟 Tylko Windows

* Zaktualizowano `src-tauri/src/models.rs` (`barbel_mods_last_updated_text`, `barbel_mods_has_files`, `skipped_launcher_version` w `InitialLauncherPayload`), `src-tauri/src/lib.rs` (odczyt lokalnych plików/dat BarbelMods także przy wyłączonym przełączniku oraz zachowanie `skipped_launcher_version` do czasu aktualizacji), `src/types/launcher.ts`, `src/utils/barbelMods.ts` (`resolveBarbelModsDisplay`, `resolveLauncherStatusDisplay` + 5 nowych testów jednostkowych w `src/utils/barbelMods.test.ts` — łącznie 26 testów), `src/components/ServerTile.tsx`, `src/components/SingleServerView.tsx`, `src/App.tsx`, `src/services/bridge.ts`, `src/index.css` oraz `index.html` (jednolity font `Plus Jakarta Sans`).

---

<a id="v1-2-3"></a>
## 🌐 macOS & Windows — `v1.2.3` [2026-12-26]

**Przebudowany ekran i animacje auto-aktualizacji launchera (`180px` logo, szeroki bezramkowy pasek postępu, zielony stan `ZAKTUALIZOWANO` + odliczanie `3... 2... 1...`), przełącznik `Aktualizuj automatycznie` oraz kolorystyka modala zmian dopasowana do wybranego serwera (`Long` / `ULTRA`)**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano

* **Przełącznik `Aktualizuj automatycznie` w `Ustawienia → Aktualizacje`:**
  * Nowa wcięta podopcja pod **`Automatyczne aktualizacje launchera`** (domyślnie **wyłączona** `false`, wyszarzona i nieaktywna gdy sprawdzanie aktualizacji jest wyłączone).
  * Gdy obie opcje są włączone i katalog launchera ma prawa zapisu, wykrycie nowej wersji (przy uruchomieniu lub po kliknięciu **`Odśwież`**) od razu uruchamia pobieranie i instalację bez ręcznego klikania przycisku.
  * Pełna kompatybilność wsteczna zapisanych plików konfiguracji (`#[serde(default)]` po stronie Rust oraz `decodeIfPresent` po stronie Swift).
* **Stan zakończenia `ZAKTUALIZOWANO` z odliczaniem przed restartem:**
  * Po pobraniu i zainstalowaniu aktualizacji pasek postępu nie zamyka już launchera natychmiast — płynnie przechodzi w zieloną, szmaragdową płytę **`ZAKTUALIZOWANO`** z ikoną ptaszka i połyskiem oraz komunikatem **`Restart launchera za 3... 2... 1...`**.

#### 🔧 Zmieniono i poprawiono

* **Przebudowa układu i animacji ekranu aktualizacji launchera (1:1 bez przeskoku):**
  * **Większe logo launchera (`180×180`):** powiększone ku górze (jak logo serwera na ekranie głównym), przy zachowaniu stałej dolnej krawędzi `16 px` nad przyciskiem.
  * **Zablokowana geometria między fazami:** przycisk **`Aktualizuj launcher`**, szeroki bezramkowy pasek postępu i potwierdzenie **`ZAKTUALIZOWANO`** współdzielą dokładnie ten sam slot **`312×60`**, stałą strefę podpisów **`72 px`**, jeden rząd akcji **`28 px`** oraz stopkę **`32 px`** — przejścia między fazami przebiegają w tym samym miejscu **1:1**, bez przesuwania logo, paska ani przycisków.
  * **Lepsza animacja przycisku i paska postępu:** poprawiona responsywność kliknięcia przycisku **`Aktualizuj launcher`** i płynne przejście do szerokiego paska postępu (bez ramki i kafelka w tle) z procentem na pasku oraz rozmiarem paczki pod spodem.
  * **Przycisk `Anuluj` w stylu aktualizacji klienta:** umieszczony dokładnie na tej samej wysokości co **`Co nowego?`** i **`Pomiń`**, z błyszczącą czerwoną stylistyką, efektem hover/press i miękkim cieniem.
* **Motyw kolorystyczny okna zmian (`ChangelogModal` / `ChangelogModalView`) dopasowany do serwera:**
  * Kolor akcentu oraz delikatny odcień ciemnego tła okna zmian zależą teraz od wybranego serwera w ustawieniach dla **wszystkich** źródeł i zakładek (**zielony `#7DF040`** z subtelnie zielonym tłem dla **XXXOTS ULTRA**, dotychczasowa kolorystyka bursztynowa/cyjan dla **XXXOTS Long**).

### 🍎 Tylko macOS

* Zaktualizowano `Core/Models.swift` (`autoInstallLauncherUpdates: Bool = false`), `Model/LauncherModel.swift` (logowanie `autoInstallUpd`), `Model/LauncherModel+SelfUpdate.swift` (auto-start instalacji i stan `ZAKTUALIZOWANO`), `UI/Settings/SettingsUpdatesTab.swift` i `UI/SettingsViews.swift` (podopcja + reset kontekstowy), `UI/SelfUpdateOverlayView.swift` (`180 pt` logo, sztywna geometria `312×60` / `72 pt` / `28 pt` i animacje) oraz `UI/ChangelogModalView.swift` (zielony akcent i tło `isUltraAccent` dla zakładek `Launcher`, `BarbelMods` i `Silnik game.app`). Brak nowych zmian w kodzie silnika `game.app` względem wydania [`v1.2.1`](#v1-2-1-game-app).

### 🪟 Tylko Windows

* Zaktualizowano `src/types/launcher.ts`, `src-tauri/src/models.rs` (`auto_install_launcher_updates`), `src-tauri/src/lib.rs` (odliczanie `Restart launchera za 3..1...` i logowanie `autoInstallUpd`), `src/services/bridge.ts`, `src/App.tsx` (auto-start aktualizacji przez `settingsRef`), `src/components/InlineSettingsView.tsx` (podopcja `Aktualizuj automatycznie`), `src/components/SelfUpdateOverlay.tsx` (`180×180` logo, sztywna geometria `312×60` / `72 px` / `28 px`, płynne przejście do paska postępu i `ZAKTUALIZOWANO`) oraz `src/components/ChangelogModal.tsx` (zielony akcent `#7DF040` i zielonkawy odcień tła dla **ULTRA** we wszystkich źródłach).

---

<a id="v1-2-2"></a>
## 🌐 macOS & Windows — `v1.2.2` [2026-12-26]

**Wbudowany podgląd zmian (Changelog Modal), kierunkowa animacja przełączania serwerów `Long ↔ ULTRA`, Admin EXE Radar (CI), nowe ustawienia okna i preloadu mapy na macOS oraz scalenie historii `game.app` do głównego `CHANGELOG.md`**

### 🌐 Wspólne zmiany (macOS & Windows)

#### ✨ Dodano

* **Wbudowany podgląd zmian (Changelog Modal) w `Ustawienia → Aktualizacje`:**
  * Przy kartach launchera i nakładki **BarbelMods** pojawiły się przyciski **`Zmiany`** (otwiera czytelny modal z najnowszymi zmianami bez opuszczania launchera) oraz **`Pełny changelog`** (otwiera `CHANGELOG.md` na GitHubie).
  * Bezpieczne pobieranie z GitHuba ze ścisłą białą listą adresów URL, limitem rozmiaru **512 KB**, timeoutem **8 s**, sesyjnym cache (odświeżanym po kliknięciu **`Odśwież`**) oraz zamykaniem przez `ESC` lub kliknięcie tła.
  * Własny parser Markdown poprawnie renderuje pogrubienia, kod inline (w tym wzorce glob typu `mods/barbel_mods/**` i `*.exe`), listy zagnieżdżone, usuwa kotwice HTML/linki oraz automatycznie ukrywa sekcje przeznaczone wyłącznie dla drugiej platformy.
* **Kierunkowa animacja przełączania serwerów (`Long ↔ ULTRA`) w trybie jednego serwera:**
  * Zmiana domyślnego serwera przy włączonym trybie **`Ukryj drugi serwer`** (`singleServerMode`) zapisuje jednorazową flagę `pendingLayoutTransition` (`"switchToUltra"` / `"switchToLong"`) i odtwarza płynne kierunkowe przejście z iskrami po zamknięciu Ustawień lub jednorazowo po restarcie launchera (z pełnym poszanowaniem ustawienia `enableAnimations`).
* **Automatyczny Admin EXE Radar (`.github/workflows/watch-admin-exe.yml`):**
  * Nowy workflow GitHub Actions co 12 godzin (lub ręcznie przez `workflow_dispatch` z opcjami `force_report` i `reset_baseline`) monitoruje binarki `.exe` oficjalnych serwerów **Naroxx Long** i **Naroxx ULTRA**.
  * Skrypt `.github/scripts/exe_radar.py` (z 10 testami jednostkowymi w `test_exe_radar.py`) pobiera sam plik `.exe` przez HTTP Range wyłącznie po zmianie SHA-256, wydobywa identyfikatory C++/Lua/protokołu (z filtrem szumu bibliotek zewnętrznych), kategoryzuje je pod analizę w Ghidra, tworzy lub aktualizuje alerty w GitHub Issues (`exe-radar`, `game-app`, bez obniżania priorytetu `🔴 → 🟡`), przechowuje stan w zamkniętym Issue `exe-radar-state` i GHA Cache oraz zapisuje artefakty (`report.md`, `report.json`, `ghidra_targets.txt` — bez przechowywania samego pliku `.exe`).

#### 🔧 Zmieniono i uporządkowano

* **Scalenie changeloga `game.app` do głównego `CHANGELOG.md`:**
  * Całą historię natywnego silnika klienta macOS `game.app` przeniesiono z `MACOS-Launcher/xxxots-app/CHANGELOG.md` (zarchiwizowanego poza GitHubem jako `changelog-app.md`) do głównego `CHANGELOG.md` jako oddzielną sekcję **`🧩 Tylko macOS — game.app (custom OTClient)`** — zmiany `game.app v1.0.0` trafiły do **`v1.2.0`**, a `game.app v1.1.0` do **`v1.2.1`**.
* **Dokumentacja architektury i struktury projektu:**
  * Dodano dedykowaną dokumentację silnika [`MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md`](MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md) oraz zaktualizowano `README.md`, `ARCHITEKTURA_macos.md`, `ARCHITEKTURA_windows.md` i `STRUKTURA_PROJEKTU.md`.

### 🍎 Tylko macOS

* **Nowa sekcja `OKNO GRY` w `Ustawienia → Ogólne` (rozdzielczość, monitor, pozycja):**
  * Dodano wybór presetu rozdzielczości (`Auto`, `1280×720`, `1600×900`, `1920×1080`, `2560×1440`, `3840×2160`), wybór monitora przy 2+ ekranach (`Główny monitor`, `Monitor z kursorem myszy` lub konkretny ekran po ID/nazwie), tryb położenia (`Auto`, `Lewa`, `Środek`, `Prawa`) oraz opcję **`Kontroluj pozycję okna na wybranym monitorze`** (`window_position_multi_monitor`).
  * Dodano pasek **`Wymuś na otwartych oknach`** wysyłający natywną notyfikację Darwin **`com.xxxots.launcher.macWindowGeometryApply`** do otwartych instancji `game.app`.
* **Nowa sekcja `PRELOAD MAPY (APPLE SILICON)` w `Ustawienia → Ogólne`:**
  * Dodano sterowanie trybem preloadu (`Auto` / `Włączony` / `Wyłączony`), limitem RAM głównego okna (`2..12 GB`, domyślnie `6 GB`), redukcją RAM dla 2.+ okien MC (`preload_mc_reduce_ram`, `0..6 GB`, domyślnie `3 GB`) oraz ostrzeżeniami przy `< 16 GB RAM` lub limicie przekraczającym 75% pamięci Mac.
  * Łączna liczba kluczy zapisywanych do `mac_options.cfg` wzrosła z 8 do **18** (`WindowGeometryPresets`, `MapPreloadPresets`, `ConnectedDisplayInfo` w `Core/Models.swift`).
* **3-zakładkowy modal changeloga i modularna rozbudowa do 30 plików `.swift`:**
  * Dodano `Core/ChangelogParser.swift`, `Model/LauncherModel+Changelog.swift` i `UI/ChangelogModalView.swift` z trzema zakładkami (**`Launcher`**, **`BarbelMods`**, **`Silnik game.app`**) oraz fallbackiem metadanych (`fallbackGameEngineSection`) z manifestu `mac_client.json`.
  * Dodano `SingleSwitchParticlesView` w `UI/ParticlesFX.swift` oraz obsługę `invalidateRefreshGeneration(for:)` w `Model/LauncherModel+Networking.swift` i kartę statusu silnika (`gameAppEngineStatusCard`) oraz przypomnienie o *Dostępności* (`accessibilityReminderCard`) w `UI/Settings/SettingsUpdatesTab.swift`.
* **Dynamiczne wersjonowanie `game.app` i przepięcie pod główny `CHANGELOG.md`:**
  * Usunięto wpisaną na sztywno zmienną `MAC_CLIENT_VERSION="1.1.0"` z `MACOS-Launcher/xxxots-app/upstream.conf` — wersja silnika jest teraz wyznaczana dynamicznie z głównego `CHANGELOG.md` (najnowsza sekcja zawierająca podsekcję **`game.app`**, obecnie **`v1.2.1`**) przez nowe komendy `resolve-game-app` i `extract-game-app` w `.github/scripts/changelog_tool.py` (używane przez `build_macos_template.sh` i `.github/workflows/build-macos-game-engine.yml`, w tym wykluczenie `!MACOS-Launcher/xxxots-app/*.md` w triggerze CI).
  * Przepięto `Tuning.swift`, `ChangelogParser.swift` i `LauncherModel+Changelog.swift` na główny `CHANGELOG.md` (ze współdzieleniem cache między zakładkami **`Launcher`** i **`Silnik game.app`**), dzięki czemu modal odczytuje bezpośrednio podsekcję `game.app`.
  * Utworzono kompletną dokumentację techniczną silnika `MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md` (szczegółowy opis `upstream.conf`, `build_macos_template.sh`, 5 łatek `01..05`, 18 kluczy `mac_options.cfg`, Darwin Notifications i CI `game-release`). Brak nowych zmian w kodzie silnika względem wydania [`v1.2.1`](#v1-2-1-game-app).

### 🪟 Tylko Windows

* **Wbudowany podgląd changeloga (1:1 z macOS):**
  * Dodano moduł `src/utils/changelogParser.ts` wraz z 9 testami jednostkowymi w `src/utils/changelogParser.test.ts` (uruchamianymi w `npm test` oraz w CI), komponent `src/components/ChangelogModal.tsx` oraz przyciski **`Zmiany`** / **`Pełny changelog`** w `InlineSettingsView.tsx`.
  * Dodano komendę Tauri `fetch_changelog` z białą listą źródeł `resolve_changelog_url` (limit 512 KB + 2 testy jednostkowe w `src-tauri/src/lib.rs`) oraz lokalne dev-proxy `/api/changelog` w `vite.config.ts` (z fallbackiem do lokalnego `CHANGELOG.md`).
* **Animacja `SingleSwitchFX` w trybie jednego serwera:**
  * Dodano komponent `SingleSwitchFX` w `src/components/LayoutTransitionFX.tsx` oraz obsługę `switchToUltra` / `switchToLong` w `App.tsx`, `types/launcher.ts` i `services/bridge.ts` (w tym parametr podglądu `?previewTransition=switchToUltra|switchToLong`).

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

### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-1-game-app"></a>

*(Przeniesione z wcześniejszego wydania silnika **`game.app v1.1.0`** [2026-12-25])*

#### ✨ Dodano

* **Geometria okna i obsługa wielu monitorów (`01-cocoa-window-and-options.patch`):**
  * Konfigurowalne presety rozdzielczości (`Auto`, `1280x720`, `1600x900`, `1920x1080`, `2560x1440`, `3840x2160`), wybór monitora (`Główny`, `Z kursorem myszy` lub konkretny ekran po ID/nazwie) oraz tryby położenia (`Auto`, `Lewa`, `Środek`, `Prawa`).
  * Natychmiastowe wymuszenie geometrii na otwartych oknach przez Darwin Notification (`com.xxxots.launcher.macWindowGeometryApply`) z odświeżeniem kontekstu OpenGL przy przejściu między ekranami Retina/non-Retina.
  * Zapamiętywanie ostatniej pozycji i rozmiaru okna także na 2+ monitorach przy wyłączonym sztywnym wyrównaniu (`window_position_multi_monitor=0`) bez nadpisywania zapisanej ramki przez presety lub przycisk „Wymuś”.
* **Natywny preload arkuszy mapy na Apple Silicon (`05-macos-native-perf.patch`):**
  * Równoległe rozpakowywanie arkuszy `.bmp.lzma` na rdzeniach P-cores (priorytetowo przedmioty, efekty i pociski) w trybach `auto` / `on` / `off` z kontrolą limitu pamięci (`phys_footprint` i `peak_footprint`) oraz opcjonalną redukcją RAM dla 2.+ okien MC.

#### 🔧 Naprawiono

* **Brak mignięcia okna przy starcie:** ustawianie skonfigurowanej geometrii okna odbywa się przed jego pokazaniem (`setIsVisible:YES`).
* **Bezpieczeństwo wątkowe preloadu:** pełne zatrzymanie wątków roboczych przy `unload()` i zamykaniu aplikacji (`~SpriteAppearances()`, `DISPATCH_TIME_FOREVER`, współdzielony stan synchronizacji przez `std::shared_ptr`), bezpośredni odczyt plików z dysku w wątkach tła (`std::ifstream`), bezpieczne logowanie błędów przez `g_dispatcher`, `thread_local` bufor dekompresji, **2000 ms** limit oczekiwania `waitForInFlight`, deterministyczna kolejność instancji MC oraz bezpieczne pominięcie preloadu w trybie `auto` przy nieznanym rozmiarze RAM.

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

### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-0-game-app"></a>

*(Przeniesione z wcześniejszego wydania silnika **`game.app v1.0.0`** [2026-12-25])*

#### ✨ Dodano

* **Silnik OTClient 4.2 (C++23 / protokół 15.23):** pierwsze wydanie natywnego szablonu `OTClientTemplate.app` budowanego pod Apple Silicon (`arm64`, macOS 14.0+) bezpośrednio z przypiętego commita `opentibiabr/otclient`.
* **Event-driven Live-Reload opcji macOS:** otwarte okna gry (w tym MC) odbierają natywne powiadomienia systemowe **Darwin Notification** (`com.xxxots.launcher.macOptionsChanged`) i przeładowują `mac_options.cfg`, mapę klawiszy (`internalInitKeyMap`) oraz strażnika `Control + Strzałki` na żywo — bez restartu i z 0% narzutu CPU/GPU.
* **Poprawki okna Cocoa i wejścia macOS (`01..03`):**
  * Prawidłowe skalowanie kursora myszki na ekranach Retina/HiDPI oraz obsługa geometrii okien 4K.
  * Poprawka fokusu i skrótów tekstowych (`⌘`/`⌃`) w polach `UITextEdit` (także na ekranie logowania).
  * Bezpieczna blokada skrótów systemowych `Control + Strzałki` (tryb SkyLight oraz opcjonalny tryb PRO `CGEventTap`).
  * Hooki stanu online (`Game::processGameStart` / `Game::processGameEnd`) dla blokady `⌘Q` po zalogowaniu oraz skrótów tekstowych na ekranie logowania.
* **Kompatybilność protokołu XXXOTS i weryfikacja SHA-256 (`04-xxxots-server-compat.patch`, kanał `game-release`):** obsługa `rewardChestCollect`, `taskHuntingAction`, `httplogin` (`statusRequest`), konwersji `cp1250ToUnicode` w fontach TTF, `g_window.setGeometry` / `setRect` oraz automatyczna publikacja `OTClientTemplate.app.zip` i manifestu `mac_client.json` całkowicie niezależna od wydań launchera.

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
