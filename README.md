<div align="center">

# XXXOTS Launcher unofficial

**Nieoficjalny, natywny i przenośny (portable) launcher dla serwerów XXXOTS Long & XXXOTS ULTRA**  
macOS (Apple Silicon · SwiftUI/AppKit) &nbsp;·&nbsp; Windows (Tauri v2 · Rust + React)

<br>

[![macOS Wersja](https://img.shields.io/badge/macOS-v1.2.4-334155?style=for-the-badge&labelColor=0f172a&logo=apple&logoColor=white)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/v1.2.4)
[![Windows Wersja](https://img.shields.io/badge/Windows-v1.2.4-0284c7?style=for-the-badge&labelColor=0f172a)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/v1.2.4)

[![Release](https://img.shields.io/badge/Release%20v1.2.4-Pobierz-f59e0b?style=for-the-badge&labelColor=1f2937)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/v1.2.4)

[![Changelog](https://img.shields.io/badge/📋%20Changelog-Zobacz%20historię%20zmian-10b981?style=for-the-badge&labelColor=1f2937)](CHANGELOG.md)

</div>

---

> [!WARNING]
> **Ważna informacja / Zastrzeżenie**
>
> To jest **nieoficjalny launcher** dla serwerów **XXXOTS Long** oraz **XXXOTS ULTRA**.
> - **Nie jestem twórcą ani członkiem administracji serwera XXXOTS.**
> - **Nie mam żadnego dostępu do plików serwerowych**, silnika serwera, bazy danych ani zaplecza administracyjnego.
> - Cały projekt działa wyłącznie **po stronie klienta** i został **zvibecodowany** na podstawie analizy działania oficjalnego launchera oraz publicznie udostępnianych manifestów i plików klienta.
> - Używasz go na własną odpowiedzialność.
>
> **Oficjalne repozytoria projektu XXXOTS (Naroxx):**  
> [![Oficjalne repo XXXOTS Long](https://img.shields.io/badge/Naroxx-XXXOTS%20Long-d97706?style=flat-square&logo=github&logoColor=white)](https://github.com/Naroxx/xxxots)
> [![Oficjalne repo XXXOTS ULTRA](https://img.shields.io/badge/Naroxx-XXXOTS%20ULTRA-16a34a?style=flat-square&logo=github&logoColor=white)](https://github.com/Naroxx/xxxotsultra)

---

## 🍎 Natywna gra na macOS (Apple Silicon) — własny klient `game.app` z poprawkami

> [!TIP]
> **Graj w XXXOTS natywnie na Macu — bez Wine, CrossOvera, Parallels ani emulacji!**  
> Launcher automatycznie pobiera i konfiguruje natywną aplikację klienta macOS (**`XXXOTS Long.app` / `XXXOTS ULTRA.app`**, `arm64`, macOS 14.0+), skompilowaną specjalnie pod serwery XXXOTS, która **naprawia liczne błędy klienta na macOS** — a **wszystkie opcje (18 kluczy `mac_options.cfg`) możesz dowolnie konfigurować** w `Ustawienia → Ogólne`, w tym **na żywo bez restartowania otwartej gry (Live-Reload / Darwin Notifications)**.

- 🖱️ **Naprawione skalowanie myszy na ekranach Retina / HiDPI** — precyzyjne klikanie i kursor bez przesunięcia (`fix_mouse_scaling`).
- 🖥️ **Geometria okna i wiele monitorów** — presety rozdzielczości (`Auto`–`4K`), wybór ekranu, wyrównanie (`Auto`/`Lewa`/`Środek`/`Prawa`), zapamiętywanie ramki na 2+ monitorach oraz przycisk **`Wymuś na otwartych oknach`** (`macWindowGeometryApply`).
- ⚡ **Natywny preload mapy (Apple Silicon)** — równoległe rozpakowywanie `.bmp.lzma` na rdzeniach P-cores (`auto`/`on`/`off`) z limitami RAM (`2–12 GB`) oraz opcjonalną redukcją dla 2.+ okien MC.
- ⌨️ **Wygodne sterowanie `Ctrl` ↔ `Cmd` i natywne skróty tekstowe** — hotkeye jak na Windowsie przy zachowaniu normalnego kopiowania, wklejania i zaznaczania (`⌘C`/`⌘V`/`⌘X`/`⌘A`), także na ekranie logowania (`swap_ctrl_cmd`, `keep_cmd_text_shortcuts`).
- 🧭 **Blokada systemowych skrótów `Control + Strzałki` (tryb MC-safe)** — obracanie postaci w grze nie przełącza już biurek Mission Control w macOS (`block_ctrl_arrows`).
- 🪟 **Kontrola Multi-Client i blokada `⌘Q`** — menu MC, szybki X-Log oraz ochrona przed przypadkowym zamknięciem gry po zalogowaniu (`custom_mc_force_exit`).
- 🔄 **Opcjonalne auto-aktualizacje silnika `.app`** — nowe poprawki klienta pobierają się automatycznie z kanału Pre-release **[`game-release`](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/game-release)** z weryfikacją SHA-256 (przełącznik ON/OFF w `Ustawienia → Aktualizacje`, bezpieczne odroczenie przy uruchomionej grze).

Szczegóły techniczne silnika znajdziesz w [`MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md`](MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md).

---

## 💻 Obsługiwane platformy

Pełny parytet **1:1** funkcji, wyglądu i animacji pomiędzy natywną aplikacją na macOS a lekkim buildem Tauri v2 na Windows.

| Platforma | Wersja | Paczka / Format | Wymagania | Auto-aktualizacja launchera |
| :--- | :---: | :--- | :--- | :--- |
| **macOS** | `v1.2.4` | `XXXOTS-Launcher-macOS.zip` *(Portable `.app`)* | Apple Silicon (`arm64`), macOS 14.0+ | Delta HTTP Range + APFS CoW (`launcher-macos.files.gz`) + fallback `.zip` |
| **Windows** | `v1.2.4` | `XXXOTS-Launcher-PORTABLE.exe` *(Portable)* / `XXXOTS-Launcher.exe` *(Setup)* | Windows 10/11 (`x64`, WebView2) | Delta Zstd (`.zstpatch`) + fallback pełnego `.exe` |

---

## 🔄 Delta Self-Updater — Automatyczne aktualizacje

Wbudowany system różnicowych (delta) aktualizacji dba o najnowszą wersję aplikacji bez zbędnego pobierania całych paczek:

- **Ekran startowy i tryb offline** — przy uruchomieniu launcher sprawdza sieć i `launcher-manifest.json` z GitHub Releases. Przy braku połączenia wyświetla ekran offline z przyciskiem **`Sprawdź teraz`** i automatycznym ponawianiem co 4 sekundy.
- **Minimalny transfer + SHA-256** — pobiera wyłącznie zmienione bajty (HTTP Range + APFS Copy-on-Write na macOS, łatki Zstd `.zstpatch` na Windows), weryfikuje sumy kontrolne **SHA-256** (z bezpiecznym fallbackiem do pełnej paczki), wyświetla zielony stan **`ZAKTUALIZOWANO`** z odliczaniem **`3... 2... 1...`** i restartuje się z ekranem potwierdzenia.
- **100% bezpieczeństwa danych gracza** — podmienia **wyłącznie plik launchera** (`XXXOTS Launcher for MacOS.app` / `XXXOTS-Launcher.exe`). Nigdy nie rusza folderów klientów (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`), minimapy, hotkeyów, ustawień ani `protection_rules.local.json`.
- **Pełna kontrola** — aktualizację można pominąć lub anulować (w dolnym pasku pojawi się wtedy pulsująca pigułka **`Aktualizacja`**), włączyć automatyczne pobieranie i instalację bez klikania (**`Aktualizuj automatycznie`**, domyślnie wyłączone) albo wyłączyć automatyczne sprawdzanie w `Ustawienia → Aktualizacje → Automatyczne aktualizacje launchera`.

---

## ✨ Najważniejsze funkcje

### 🎮 Obsługa serwerów i interfejs
- **Tryb 2 serwerów lub widok pojedynczego serwera („Ukryj drugi serwer”)** — pełne wsparcie dla **XXXOTS Long** (motyw bursztynowy) oraz **XXXOTS ULTRA** (motyw zielony) z dynamiczną kolorystyką, płynnymi przejściami `Long ↔ ULTRA`, kompaktowymi sekcjami **BarbelMods** i **macOS `.app`** w kafelkach oraz dwupoziomowym dolnym dockiem w trybie 1 serwera.
- **Przejrzyste statusy aktualizacji na ekranie głównym** — dolny pasek pokazuje status launchera (`Aktualny`, `Pominięto`, `Zatrzymano`, `Pominięto i zatrzymano`), kafelki i dock prezentują wersję, lokalną datę aktualizacji i status **BarbelMods** (ukrywane gdy wyłączone i brak plików na dysku), a na macOS także stan każdej zainstalowanej paczki **`XXXOTS Long.app` / `XXXOTS ULTRA.app`**.
- **Licznik `Online:` na żywo** — asynchroniczny odczyt przy starcie oraz po kliknięciu **`Odśwież`**, widoczny na kafelkach i w kapsule Hero.
- **Szybki patcher klienta (HTTP Range Delta + SHA-256)** — aktualizuje wyłącznie zmienione fragmenty na bazie publicznych manifestów `.files.gz` z automatycznym fallbackiem do pełnego `.zip`.
- **Multi-Client (MC) z podziałem na tryby** — równoległe uruchamianie instancji z osobnym licznikiem otwartych klientów **z modami** oraz **czystych**.

### 🖱️ Tryb Normalny (LPM) vs Czysty Klient (PPM)

| Akcja na przycisku „Graj” | Tryb uruchomienia | Zmienna | Efekt wizualny |
| :--- | :--- | :---: | :--- |
| **LPM** *(Lewy przycisk)* | Klient z modami **BarbelMods** | `XXXOTS_CLEAN=0` | Kolorowa fala uderzeniowa w motywie serwera |
| **PPM** *(Prawy przycisk)* | **Czysty klient** (bez modów, zero zmian na dysku) | `XXXOTS_CLEAN=1` | Odbarwiona, biało-srebrna animacja z podpisem **`Czysty klient`** |

### 🛡️ Ochrona plików, BarbelMods i Ustawienia
- **Automatyczny aktualizator BarbelMods (SHA-256)** — niezależnie od aktualizacji klienta admina pobiera i synchronizuje nakładkę (`mods/xxxotsrc.lua`, `mods/barbel_mods/**`) z repozytorium `barbeldsgn/xxxOTS-Client-unofficial`, z pełną walidacją URL i SHA-256 oraz opcjonalnym czyszczeniem i przywróceniem plików bazowych po wyłączeniu.
- **System ochrony plików (`protection_rules.local.json`)** — chroni minimapę, hotkeye, ustawienia, `mods/xxxotsrc.lua`, `mods/barbel_mods/**` oraz własne reguły użytkownika (z automatyczną migracją starszych konfiguracji). W zakładce **`Zaawansowane → LISTA OCHRONY`** dostępna jest wyróżniona ochrona `.app` (macOS) oraz opcjonalna ochrona `*.exe` (Windows).
- **Wbudowane Ustawienia (`Ogólne` · `Aktualizacje` · `Zaawansowane` · `Log`):**
  - **Aktualizacje:** automatyczne aktualizacje launchera (wraz z opcjonalną podopcją **`Aktualizuj automatycznie`**, domyślnie wyłączoną), wbudowany podgląd zmian (**`Zmiany`** / **`Pełny changelog`** dla launchera, BarbelMods i silnika `game.app` w kolorystyce wybranego serwera), przełącznik **`Automatyczne aktualizacje klienta (.app)`** (macOS, kanał `game-release`), niezależne przełączniki nakładki **BarbelMods** dla Long i ULTRA (z uwagą o zgodności) oraz przycisk naprawy **`Napraw .app (Long/ULTRA)`** (macOS) / **`Napraw .exe (Long/ULTRA)`** (Windows).
  - **macOS:** pełna konfiguracja `mac_options.cfg` (18 kluczy: geometria okna i wiele monitorów z **`Wymuś na otwartych oknach`**, preload mapy Apple Silicon na P-cores z limitami RAM, skalowanie myszy, skróty `⌘/⌃`, blokada `Control + Strzałki` MC-safe, menu MC/blokada `⌘Q`) oraz zdalny manifest silnika `mac_client.json` (`game-release`) z lokalnym fallbackiem.
  - **Windows:** pełnoszerokościowa sekcja zachowania launchera i pobieranie w 100% oryginalnego `.exe` z weryfikacją SHA-256. Dynamiczny tytuł okna obsługiwany jest wyłącznie po stronie klienta gry.
- **Pełne odinstalowanie i tryb portable** — cały folder gry można dowolnie przenosić bez psucia konfiguracji.

---

## 📥 Pobieranie i instalacja

Gotowe paczki budowane automatycznie przez GitHub Actions pobierzesz z zakładki **[GitHub Releases](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)**.

### 🪟 Windows (`XXXOTS-Launcher-PORTABLE.exe` / `XXXOTS-Launcher.exe`)
1. Pobierz z najnowszego Release plik **`XXXOTS-Launcher-PORTABLE.exe`** *(wersja portable)* lub instalator NSIS (**`XXXOTS-Launcher.exe`**).
2. W trybie portable wrzuć `XXXOTS-Launcher-PORTABLE.exe` do czystego folderu (np. `C:\Games\XXXOTS\`, **poza OneDrive**) i uruchom.
3. Kolejne aktualizacje launchera pobiorą się automatycznie przez **Delta Self-Updater**.

### 🍎 macOS (`XXXOTS-Launcher-macOS.zip` · Apple Silicon, macOS 14.0+)
1. Pobierz **`XXXOTS-Launcher-macOS.zip`** i rozpakuj do zwykłego folderu (np. `~/Games/XXXOTS/`).
2. Przy pierwszym uruchomieniu usuń kwarantannę systemu w Terminalu *(aplikacja podpisana jest lokalnie ad-hoc, bez płatnego certyfikatu Apple Developer)*:
   ```bash
   xattr -cr "XXXOTS Launcher for MacOS.app"
   ```
3. Uruchom `XXXOTS Launcher for MacOS.app` — kolejne wersje pobiorą się już automatycznie przez **Delta Self-Updater**.

---

## 🛠️ Budowanie ze źródeł

### 🤖 GitHub Actions *(zalecane — bez potrzeby posiadania obu systemów)*
Workflow `.github/workflows/release.yml` uruchamia się automatycznie po zmianie pliku `CHANGELOG.md` na gałęzi `main`:
- Wykrywa niezależnie najnowsze wersje dla **macOS** i **Windows** w `CHANGELOG.md` oraz porównuje je z istniejącymi tagami Git (`v*`).
- Buduje wyłącznie system(y) z wyższym numerem wersji (Windows `.exe` + łatkę `.zstpatch` oraz/lub macOS `.app` + `launcher-macos.files.gz`), przenosi niezmienione paczki drugiej platformy, aktualizuje zbiorczy `launcher-manifest.json`, publikuje jeden wspólny **GitHub Release** (`xxxOTS-Launcher-unofficial-vX.Y.Z` → `releases/latest`) i odświeża linki w `README.md`.

Niezależny workflow `.github/workflows/build-macos-game-engine.yml` buduje natywny silnik klienta macOS (`MACOS-Launcher/xxxots-app/`) i publikuje `OTClientTemplate.app.zip` + `mac_client.json` wyłącznie pod stałym tagiem Pre-release **`game-release`** (bez ruszania `releases/latest` ani buildów Windowsa).

Dodatkowo workflow `.github/workflows/watch-admin-exe.yml` (**Admin EXE Radar**) co 12 godzin sprawdza sumy SHA-256 oficjalnych binarek `.exe` serwerów **Naroxx Long** i **Naroxx ULTRA**, analizuje zmiany symboli C++/Lua/protokołu i otwiera alerty w GitHub Issues (`exe-radar`, `game-app`), ułatwiając utrzymanie kompatybilności silnika `game.app`.

<details>
<summary><strong>🪟 Budowanie lokalne na Windows</strong></summary>

<br>

**Wymagania:** Node.js 22+, Rust (`stable`, `x86_64-pc-windows-msvc`), Visual Studio Build Tools (C++).

```powershell
powershell -ExecutionPolicy Bypass -File .\WINDOWS-Launcher\scripts\build-windows.ps1
```

Gotowy plik portable pojawi się w `WINDOWS-Launcher\dist-windows\XXXOTS-Launcher.exe`.

</details>

<details>
<summary><strong>🍎 Budowanie lokalne na macOS</strong></summary>

<br>

**Wymagania:** macOS 14.0+ (Apple Silicon), Xcode Command Line Tools (`xcrun swiftc`, `plutil`, `codesign`, `ditto`).  
Pełna instrukcja znajduje się w [`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md).

</details>

---

## 📚 Dokumentacja projektu

| Dokument | Opis |
| :--- | :--- |
| 📋 **[`CHANGELOG.md`](CHANGELOG.md)** | Pełna historia zmian — macOS (**`v1.2.4`**), Windows (**`v1.2.4`**) |
| 🍎 **[`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md)** | Dokumentacja techniczna i architektura launchera macOS (SwiftUI/AppKit) |
| 🧩 **[`MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md`](MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md)** | Dokumentacja techniczna natywnego silnika klienta macOS `game.app` (OTClient 4.2, łatki `01..05`, `mac_options.cfg`, `game-release`) |
| 🪟 **[`WINDOWS-Launcher/ARCHITEKTURA_windows.md`](WINDOWS-Launcher/ARCHITEKTURA_windows.md)** | Dokumentacja techniczna i architektura launchera Windows (Tauri v2 / Rust + React) |

