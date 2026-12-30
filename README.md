<div align="center">

# XXXOTS Launcher unofficial

**Nieoficjalny, natywny i przenośny (portable) launcher dla serwerów XXXOTS Long & XXXOTS ULTRA**  
macOS (Apple Silicon · SwiftUI/AppKit) &nbsp;·&nbsp; Windows (Tauri v2 · Rust + React)

<br>

[![Release](https://img.shields.io/badge/Release%20v1.2.9-Pobierz-f59e0b?style=for-the-badge&labelColor=1f2937)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/v1.2.9)
[![Changelog](https://img.shields.io/badge/📋%20Changelog-Zobacz%20historię%20zmian-10b981?style=for-the-badge&labelColor=1f2937)](CHANGELOG.md)

<br>

<img src="docs/media/hero-dual.webp" alt="XXXOTS Launcher — tryb 2 serwerów (XXXOTS Long & XXXOTS ULTRA)" width="820" />

<sub><i>Zrzuty ekranu i animacje pochodzą z wersji Windows (Tauri v2 · <code>.exe</code>) — natywna aplikacja macOS (SwiftUI) zachowuje parytet 1:1 interfejsu i animacji.</i></sub>

<br><br>

### ⬇️ Pobierz najnowszą wersję

| 🪟 Windows (`x64`) | 🍎 macOS (`Apple Silicon · arm64`) |
| :---: | :---: |
| **[Pobierz `XXXOTS-Launcher-PORTABLE.exe` / Setup](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)**<br><sub>Windows 10/11 · tryb portable lub instalator NSIS · [Instrukcja](#-windows-xxxots-launcher-portableexe--xxxots-launcherexe)</sub> | **[Pobierz `XXXOTS-Launcher-macOS.zip`](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)**<br><sub>macOS 14.0+ · natywny klient `game.app` bez Wine · [Instrukcja](#-macos-xxxots-launcher-macoszip--apple-silicon-macos-140)</sub> |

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

## ✨ Najważniejsze funkcje i podgląd działania

### 🎮 Tryb 2 serwerów, tryb 1 serwera i przejścia `Long ↔ ULTRA`

Launcher obsługuje jednocześnie **XXXOTS Long** (motyw bursztynowy) oraz **XXXOTS ULTRA** (motyw zielony). W ustawieniach jednym przełącznikiem (**`Ukryj drugi serwer`**) możesz przejść na kompaktowy widok jednego serwera z dwupoziomowym dolnym dockiem, licznikiem `Online:` na żywo oraz płynnymi animacjami przejścia między układami i serwerami:

<div align="center">
  <img src="docs/media/anim-modes-transitions.webp" alt="Przełączanie trybu 2 serwerów na 1 serwer oraz zmiana XXXOTS Long na XXXOTS ULTRA" width="800" />
  <br>
  <sub><i>Przejście z widoku 2 serwerów do trybu pojedynczego serwera (<code>Long</code>) oraz zmiana na <code>XXXOTS ULTRA</code>.</i></sub>
</div>

<br>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/media/single-long.webp" alt="Tryb 1 serwera — XXXOTS Long z paskiem BarbelMods" width="100%" />
      <br>
      <sub><b>Tryb 1 serwera — XXXOTS Long</b><br>Motyw bursztynowy + dwupoziomowy dock z sekcją <code>BarbelMods</code></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/media/single-ultra.webp" alt="Tryb 1 serwera — XXXOTS ULTRA z kompaktowym dockiem" width="100%" />
      <br>
      <sub><b>Tryb 1 serwera — XXXOTS ULTRA</b><br>Motyw zielony + inteligentne ukrywanie sekcji <code>BarbelMods</code></sub>
    </td>
  </tr>
</table>

---

### ⚡ Szybki patcher klienta gry (HTTP Range Delta + SHA-256)

Aktualizacja klienta pobiera wyłącznie zmienione fragmenty na bazie publicznych manifestów `.files.gz` (na Windows z zapasowym pobraniem pełnego `.zip`) i weryfikuje sumy kontrolne **SHA-256** bez nadpisywania chronionych ustawień gracza. Uszkodzone pliki naprawisz przyciskiem **`Sprawdź pliki`** (macOS) lub **`Napraw .exe`** (Windows):

<div align="center">
  <img src="docs/media/anim-client-update.webp" alt="Aktualizacja klienta gry — pasek postępu, prędkość MB/s i status Zaktualizowano" width="800" />
  <br>
  <sub><i>Pobieranie różnicowe klienta gry, szmaragdowe potwierdzenie <code>Zaktualizowano!</code> i płynny powrót do przycisku <code>Graj</code>.</i></sub>
</div>

---

### 🖱️ Tryb Normalny (LPM) vs Czysty Klient (PPM) oraz Multi-Client

Przycisk **`Graj`** obsługuje równoległe uruchamianie wielu okien (**Multi-Client**) z osobnym zliczaniem instancji z modami i czystych — bez modyfikowania ani usuwania plików na dysku. Po zamknięciu ostatniego okna gry launcher może sam wrócić na wierzch (opcja w `Ustawienia → Ogólne`).

| Akcja na przycisku „Graj” | Tryb uruchomienia | Zmienna | Efekt wizualny |
| :--- | :--- | :---: | :--- |
| **LPM** *(Lewy przycisk)* | Klient z modami **BarbelMods** | `XXXOTS_CLEAN=0` | Kolorowa fala uderzeniowa w motywie serwera |
| **PPM** *(Prawy przycisk)* | **Czysty klient** (bez modów, zero zmian na dysku) | `XXXOTS_CLEAN=1` | Odbarwiona, biało-srebrna animacja z podpisem **`Czysty klient`** |

<div align="center">
  <img src="docs/media/anim-lpm-vs-ppm.webp" alt="Porównanie kliknięcia LPM (z modami BarbelMods) vs PPM (Czysty klient)" width="800" />
  <br>
  <sub><i>Kliknięcie <b>LPM</b> uruchamia klienta z nakładką <b>BarbelMods</b>, a <b>PPM</b> startuje <b>Czysty klient</b> (biało-srebrny błysk + licznik <code>2 MC</code>).</i></sub>
</div>

---

### 🔄 Delta Self-Updater — Automatyczne aktualizacje launchera

Wbudowany system różnicowych (delta) aktualizacji dba o najnowszą wersję aplikacji bez zbędnego pobierania całych paczek:

- **Ekran startowy i tryb offline** — przy uruchomieniu launcher sprawdza sieć i `launcher-manifest.json` z GitHub Releases. Przy braku połączenia wyświetla ekran offline z przyciskiem **`Sprawdź teraz`** i automatycznym ponawianiem co 4 sekundy. Możesz też wejść bez sprawdzania aktualizacji i zagrać w zainstalowaną grę.
- **Minimalny transfer + SHA-256** — pobiera wyłącznie zmienione bajty (HTTP Range + APFS Copy-on-Write na macOS, łatki Zstd `.zstpatch` na Windows), weryfikuje sumy kontrolne **SHA-256** (z bezpiecznym fallbackiem do pełnej paczki), wyświetla zielony stan **`ZAKTUALIZOWANO`** z odliczaniem **`3... 2... 1...`** i restartuje się z ekranem potwierdzenia.
- **100% bezpieczeństwa danych gracza** — podmienia **wyłącznie plik launchera** (`XXXOTS Launcher for MacOS.app` / `XXXOTS-Launcher.exe`). Nigdy nie rusza folderów klientów (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`), minimapy, hotkeyów, ustawień ani `protection_rules.local.json`.
- **Pełna kontrola** — aktualizację można pominąć lub anulować (w dolnym pasku pojawi się wtedy pulsująca pigułka **`Aktualizacja`**), włączyć automatyczne pobieranie i instalację bez klikania (**`Aktualizuj automatycznie`**, domyślnie wyłączone) albo wyłączyć automatyczne sprawdzanie w `Ustawienia → Aktualizacje → Automatyczne aktualizacje launchera`.

<div align="center">
  <img src="docs/media/anim-self-update.webp" alt="Auto-aktualizacja launchera — Delta Self-Updater, pasek postępu i ekran ZAKTUALIZOWANO" width="800" />
  <br>
  <sub><i>Przebieg różnicowej aktualizacji launchera: wykrycie nowej wersji → pobieranie zmian → <code>ZAKTUALIZOWANO</code> z odliczaniem restartu.</i></sub>
</div>

---

### 🛡️ Ustawienia, BarbelMods, Ochrona plików i Statusy

- **Automatyczny aktualizator BarbelMods (SHA-256)** — niezależnie od aktualizacji klienta admina pobiera i synchronizuje nakładkę (`mods/xxxotsrc.lua`, `mods/barbel_mods/**`) z repozytorium `barbeldsgn/xxxOTS-Client-unofficial`, z pełną walidacją URL i SHA-256 oraz opcjonalnym czyszczeniem i przywróceniem plików bazowych po wyłączeniu. Twoje zmiany w `barbel_wiki/custom/` nie są nadpisywane przy aktualizacji.
- **System ochrony plików (`protection_rules.local.json`)** — chroni minimapę, hotkeye, ustawienia, `mods/xxxotsrc.lua`, `mods/barbel_mods/**` oraz własne reguły użytkownika (z automatyczną migracją starszych konfiguracji). Uszkodzony plik reguł nie jest nadpisywany — launcher pokazuje błąd i wstrzymuje aktualizacje. W zakładce **`Zaawansowane → LISTA OCHRONY`** dostępna jest wyróżniona ochrona `.app` (macOS) oraz opcjonalna ochrona `*.exe` (Windows).
- **Wbudowane Ustawienia (`Ogólne` · `Aktualizacje` · `Zaawansowane` · `Log`):**
  - **Aktualizacje:** automatyczne aktualizacje launchera (wraz z opcjonalną podopcją **`Aktualizuj automatycznie`**, domyślnie wyłączoną), wbudowany podgląd zmian (**`Zmiany`** / **`Pełny changelog`** dla launchera, BarbelMods i silnika `game.app` w kolorystyce wybranego serwera), przełącznik **`Automatyczne aktualizacje klienta (.app)`** (macOS, kanał `game-release`), niezależne przełączniki nakładki **BarbelMods** dla Long i ULTRA (z uwagą o zgodności) oraz przycisk naprawy **`Napraw .app (Long/ULTRA)`** (macOS) / **`Napraw .exe (Long/ULTRA)`** (Windows).
  - **Przejrzyste statusy na ekranie głównym:** dolny pasek pokazuje status launchera (`Aktualny`, `Pominięto`, `Zatrzymano`, `Pominięto i zatrzymano`), kafelki prezentują otwarte instancje MC z podziałem na tryby, wersję i status **BarbelMods** (w tym `Pominięty · wyłączony`), a na macOS także stan każdej zainstalowanej paczki **`XXXOTS Long.app` / `XXXOTS ULTRA.app`**.
  - **Windows:** pełnoszerokościowa sekcja zachowania launchera i pobieranie w 100% oryginalnego `.exe` z weryfikacją SHA-256. Dynamiczny tytuł okna obsługiwany jest wyłącznie po stronie klienta gry.
  - **Pełne odinstalowanie i tryb portable** — cały folder gry można dowolnie przenosić bez psucia konfiguracji. Na macOS odinstalowywane foldery gry trafiają do Kosza.

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/media/settings-updates.webp" alt="Ustawienia — zakładka Aktualizacje i konfiguracja BarbelMods" width="100%" />
      <br>
      <sub><b>Ustawienia → Aktualizacje</b><br>Auto-aktualizacja launchera, przełączniki <code>BarbelMods</code> (Long/ULTRA) i <code>Napraw .exe</code></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/media/changelog-modal.webp" alt="Wbudowany modal historii zmian ChangelogModal" width="100%" />
      <br>
      <sub><b>Wbudowany podgląd zmian (<code>ChangelogModal</code>)</b><br>Czytelna lista zmian launchera, <code>BarbelMods</code> i silnika <code>game.app</code> wprost w aplikacji</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/media/settings-protection.webp" alt="Ustawienia — Zaawansowane i Lista Ochrony plików" width="100%" />
      <br>
      <sub><b>Zaawansowane → <code>LISTA OCHRONY</code></b><br>Reguły <code>Nie zmieniaj</code> / <code>Nie usuwaj</code>, ochrona <code>*.exe</code> i własne ścieżki</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/media/status-mc-barbel.webp" alt="Statusy Otwarte MC, BarbelMods Pominięty i pominięta aktualizacja launchera" width="100%" />
      <br>
      <sub><b>Statusy na żywo i ochrona podczas gry</b><br>Podział <code>Otwarte MC</code>, status <code>BarbelMods</code> oraz pigułka <code>Aktualizacja</code> po pominięciu</sub>
    </td>
  </tr>
</table>

---

## 🍎 Natywna gra na macOS (Apple Silicon) — własny klient `game.app` z poprawkami

> [!TIP]
> **Graj w XXXOTS natywnie na Macu — bez Wine, CrossOvera, Parallels ani emulacji!**  
> Launcher automatycznie pobiera i konfiguruje natywną aplikację klienta macOS (**`XXXOTS Long.app` / `XXXOTS ULTRA.app`**, `arm64`, macOS 14.0+), skompilowaną specjalnie pod serwery XXXOTS, która **naprawia liczne błędy klienta na macOS** — a **wszystkie opcje (20 kluczy `mac_options.cfg`) możesz dowolnie konfigurować** w `Ustawienia → Ogólne`, w tym **na żywo bez restartowania otwartej gry (Live-Reload / Darwin Notifications)**.

- 🏷️ **Dynamiczny tytuł okna gry** — wyświetla na pasku okna aktualną postać w formacie `<Świat> • <Nick> <Level> <Profesja>` (np. `XXXOTS Long • Barbel 450 EK`) z odświeżaniem przy zmianie poziomu/profesji, ochroną przed nadpisaniem przez Lua i powrotem do tytułu bazowego offline (`dynamic_window_title`).
- 🖱️ **Naprawione skalowanie myszy na ekranach Retina / HiDPI** — precyzyjne klikanie i kursor bez przesunięcia (`fix_mouse_scaling`).
- 🖥️ **Geometria okna i wiele monitorów** — presety rozdzielczości (`Auto`–`4K`), wybór ekranu, wyrównanie (`Auto`/`Lewa`/`Środek`/`Prawa`), zapamiętywanie ramki na 2+ monitorach oraz przycisk **`Wymuś na otwartych oknach`** (`macWindowGeometryApply`).
- ⚡ **Natywny preload mapy (Apple Silicon)** — równoległe rozpakowywanie `.bmp.lzma` na rdzeniach P-cores (`auto` — tylko najważniejsze grafiki / `on` — wszystkie / `off`) z limitami RAM (`2–32 GB`) i redukcją dla 2.+ okien MC.
- 🔋 **Mniejsze zużycie procesora i baterii** — gra nie rysuje, gdy okna nie widać, a dla okna w tle można ustawić limit FPS (`background_fps_limit`).
- ⌨️ **Wygodne sterowanie `Ctrl` ↔ `Cmd` i natywne skróty tekstowe** — hotkeye jak na Windowsie (w tym Live-Reload etykiet `Control` ↔ `Ctrl`) przy zachowaniu normalnego kopiowania, wklejania i zaznaczania (`⌘C`/`⌘V`/`⌘X`/`⌘A`), także na ekranie logowania (`swap_ctrl_cmd`, `keep_cmd_text_shortcuts`).
- 🧭 **Blokada systemowych skrótów `Control + Strzałki` (tryb MC-safe)** — obracanie postaci w grze nie przełącza już biurek Mission Control w macOS (`block_ctrl_arrows`).
- 🪟 **Kontrola Multi-Client i blokada `⌘Q`** — menu MC, szybki X-Log oraz ochrona przed przypadkowym zamknięciem gry po zalogowaniu (`custom_mc_force_exit`).
- 🔄 **Opcjonalne auto-aktualizacje silnika `.app`** — nowe poprawki klienta pobierają się automatycznie z kanału Pre-release **[`game-release`](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/tag/game-release)** z weryfikacją SHA-256 (przełącznik ON/OFF w `Ustawienia → Aktualizacje`, bezpieczne odroczenie przy uruchomionej grze).

<!--
  Opcjonalna galeria natywnego widoku macOS (SwiftUI) — wystarczy wrzucić zrzuty do docs/media/ i odkomentować:
  <table>
    <tr>
      <td align="center" width="50%">
        <img src="docs/media/macos-general.webp" alt="macOS — Ustawienia Ogólne (20 kluczy mac_options.cfg)" width="100%" />
        <br>
        <sub><b>macOS (SwiftUI) → Ustawienia Ogólne</b><br>20 opcji <code>mac_options.cfg</code> z Live-Reload</sub>
      </td>
      <td align="center" width="50%">
        <img src="docs/media/macos-dual.webp" alt="macOS — Ekran główny z sekcjami .app" width="100%" />
        <br>
        <sub><b>macOS (SwiftUI) → Ekran główny</b><br>Statusy paczek <code>XXXOTS Long.app</code> / <code>ULTRA.app</code></sub>
      </td>
    </tr>
  </table>
-->

Szczegóły techniczne silnika znajdziesz w [`MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md`](MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md).

---

## 💻 Obsługiwane platformy

Pełny parytet **1:1** funkcji, wyglądu i animacji pomiędzy natywną aplikacją na macOS a lekkim buildem Tauri v2 na Windows.

| Platforma | Wersja | Paczka / Format | Wymagania | Auto-aktualizacja launchera |
| :--- | :---: | :--- | :--- | :--- |
| **macOS** | `v1.2.9` | `XXXOTS-Launcher-macOS.zip` *(Portable `.app`)* | Apple Silicon (`arm64`), macOS 14.0+ | Delta HTTP Range + APFS CoW (`launcher-macos.files.gz`) + fallback `.zip` |
| **Windows** | `v1.2.9` | `XXXOTS-Launcher-PORTABLE.exe` *(Portable)* / `XXXOTS-Launcher.exe` *(Setup)* | Windows 10/11 (`x64`, WebView2) | Delta Zstd (`.zstpatch`) + fallback pełnego `.exe` |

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
- Bierze najnowszą wersję z `CHANGELOG.md` (jeden wspólny numer dla macOS i Windows) i porównuje ją z istniejącymi tagami Git.
- Dla nowego numeru buduje oba systemy (Windows `.exe` + łatkę `.zstpatch` oraz macOS `.app` + `launcher-macos.files.gz`), aktualizuje `launcher-manifest.json`, publikuje jeden **GitHub Release** (`xxxOTS-Launcher-unofficial-vX.Y.Z` → `releases/latest`) i odświeża numery w `README.md`.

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
| 📋 **[`CHANGELOG.md`](CHANGELOG.md)** | Pełna historia zmian — aktualna wersja **`v1.2.9`** |
| 🍎 **[`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md)** | Dokumentacja techniczna i architektura launchera macOS (SwiftUI/AppKit) |
| 🧩 **[`MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md`](MACOS-Launcher/xxxots-app/ARCHITEKTURA_game_app.md)** | Dokumentacja techniczna natywnego silnika klienta macOS `game.app` (OTClient 4.2, łatki `01..05`, `mac_options.cfg`, `game-release`) |
| 🪟 **[`WINDOWS-Launcher/ARCHITEKTURA_windows.md`](WINDOWS-Launcher/ARCHITEKTURA_windows.md)** | Dokumentacja techniczna i architektura launchera Windows (Tauri v2 / Rust + React) |
