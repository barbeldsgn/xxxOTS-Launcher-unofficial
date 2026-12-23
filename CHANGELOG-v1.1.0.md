# Changelog — `v1.1.0` [2026-12-21]

**Wszystkie istotne zmiany w nieoficjalnym launcherze XXXOTS Launcher (macOS & Windows) względem poprzedniej wersji** (2026-12-21)

---

## 🌐 Wspólne zmiany (macOS & Windows)

### ✨ Dodano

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

### 🔧 Zmieniono i uporządkowano

* **Ujednolicenie wersji do `v1.1.0`** w obu launcherach (`Info.plist`, `main.swift`, `package.json`, `Cargo.toml`, `tauri.conf.json`, nagłówki User-Agent i stopki UI).

* **Dolny pasek okna głównego:**
  * Przycisk **`Napraw .app`** / **`Napraw .exe`** wyświetla się wyłącznie wtedy, gdy wybrany serwer jest zainstalowany (w przeciwnym razie jest całkowicie ukryty).
  * Przycisk **`Ustawienia` / `Wróć`** został zakotwiczony na stałe najbardziej po prawej stronie, dzięki czemu nie przesuwa się przy przełączaniu serwerów.

* **Przebudowa zakładki `Ustawienia → Zaawansowane` i przeniesienie `Napraw .app` / `Napraw .exe`:**
  * Przycisk **`Napraw .app`** (macOS) / **`Napraw .exe`** (Windows) przeniesiono z dolnej stopki okna głównego do lewej kolumny zakładki **`Ustawienia → Zaawansowane`** obok **`Otwórz reguły`** (`protection_rules.json`) w jednym wyższym, dwukolumnowym rzędzie — cała lewa kolumna mieści się bez przewijania.
  * Nagłówek prawej kolumny zmieniono na **`LISTA OCHRONY`** i przeniesiono obok niego pigułkę z podsumowaniem liczby reguł (`X reguł · Y nie zmieniaj · Z nie usuwaj`).

---

## 🍎 Tylko macOS

* Rozszerzono `NonDraggableClickNSView` oraz `NativeClickOverlay` o pełną obsługę `rightMouseDown` / `rightMouseDragged` / `rightMouseUp` (`onRightClick` i `onRightPressChange`) z blokadą systemowego menu kontekstowego.
* Usunięto starszy wskaźnik **`Chroń .app`** z dolnego paska okna — ochrona paczek `*.app` / `*.app/**` jest teraz czytelnie przypięta i opisana na górze aktywnej listy w zakładce **Zaawansowane**.
* Zaktualizowano wywołania `.onChange(of:)` w `main.swift` do składni macOS 14+ (eliminacja wszystkich ostrzeżeń kompilatora Swift).
* Rozdzielono dokumentację architektury na wersję publiczną bez ścieżek dyskowych (`MACOS/ARCHITEKTURA_macos.md`) oraz ignorowaną przez Git notatkę lokalną (`MACOS/ARCHITEKTURA_macos.local.md`).
* Dodano natywne widoki SwiftUI: `LauncherSelfUpdateOverlayView`, `SingleServerMainView`, `SingleServerTelemetryDockView`, `OnlinePlayersBadgeView` oraz `LayoutDissolveParticlesView` (38 iskier rozpadu i składania w `Canvas` 60 FPS) oraz wstecznie kompatybilne pola w `launcher_mac_options.json` i `launcher_mac_meta.json` (`decodeIfPresent`).

---

## 🪟 Tylko Windows

* Wprowadzono pełny **1:1 parytet UI, animacji i funkcji** względem wersji macOS w Tauri v2 (Rust + React): tryb LPM/PPM (`XXXOTS_CLEAN`), wyblakła animacja PPM, automatyczny szkielet BarbelMods, migracja ochrony `v3`, rozbicie MC (`Mody` / `Czysty`), zakładka `Log` w Ustawieniach oraz uporządkowany dolny pasek.
* Okno launchera ma teraz stały wymiar `880 × 552` (usunięto rozszerzanie okna dla dolnej szuflady logów).
* Na górze listy **`AKTYWNA LISTA OCHRONY`** w zakładce **Zaawansowane** dodano przypięty wiersz statusu `*.exe` z możliwością włączenia ochrony jednym kliknięciem (**`Chroń *.exe`**) lub pozostawienia trybu automatycznej aktualizacji pliku `.exe` z serwera.
* Dodano komponenty `SelfUpdateOverlay.tsx`, `SingleServerView.tsx`, `OnlineBadge.tsx`, `LayoutTransitionFX.tsx` oraz moduły backendu Rust `self_update.rs` i `online.rs` (z pełną kompatybilnością wsteczną `#[serde(default)]`); w podglądzie przeglądarkowym dodano lokalny dev-proxy `/api/online-status` w `vite.config.ts` pobierający realne dane graczy online bez błędów CORS.
