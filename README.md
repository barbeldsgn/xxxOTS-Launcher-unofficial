[README-2.md](https://github.com/user-attachments/files/36748086/README-2.md)
# XXXOTS Launcher — v1.1.0 (macOS & Windows)

[![Wersja](https://img.shields.io/badge/Wersja-v1.1.0-f59e0b?style=flat-square)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)
[![Changelog](https://img.shields.io/badge/Changelog-Lista%20zmian%20v1.1.0-22c55e?style=flat-square)](CHANGELOGv110.md)
[![macOS](https://img.shields.io/badge/macOS-Apple%20Silicon%2014%2B-334155?style=flat-square&logo=apple&logoColor=white)](MACOS-Launcher/ARCHITEKTURA_macos.md)
[![Windows](https://img.shields.io/badge/Windows-Tauri%20v2%20Portable-0284c7?style=flat-square&logo=windows&logoColor=white)](WINDOWS-Launcher/ARCHITEKTURA_windows.md)

**Szybkie skróty:** [📋 Pełny Changelog (`CHANGELOGv110.md`)](CHANGELOGv110.md) · [📥 Pobierz najnowszą wersję (Releases)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest) · [🍎 Architektura macOS](MACOS-Launcher/ARCHITEKTURA_macos.md) · [🪟 Architektura Windows](WINDOWS-Launcher/ARCHITEKTURA_windows.md)

> **⚠️ Ważna informacja / Zastrzeżenie**
>
> To jest **nieoficjalny launcher** dla serwerów **XXXOTS Long** oraz **XXXOTS ULTRA**.
> - **Nie jestem twórcą ani członkiem administracji serwera XXXOTS.**
> - **Nie mam żadnego dostępu do plików serwerowych**, silnika serwera, bazy danych ani zaplecza administracyjnego.
> - Cały projekt działa wyłącznie **po stronie klienta** i został **zvibecodowany** na podstawie analizy działania oficjalnego launchera oraz publicznie udostępnianych manifestów i plików klienta.
> - Używasz go na własną odpowiedzialność.

---

Natywny, przenośny (portable) launcher dla **macOS (Apple Silicon, SwiftUI/AppKit)** oraz **Windows (Tauri v2: Rust + React)** z 1:1 parytetem funkcji, wyglądu i animacji.

| Platforma | Wersja | Format / Paczka | Wymagania | Auto-aktualizacja launchera |
| :--- | :---: | :--- | :--- | :--- |
| **macOS** | **v1.1.0** | `XXXOTS-Launcher-macOS.zip` (Portable `.app`) | Apple Silicon (`arm64`), macOS 14.0+ | Delta HTTP Range + APFS CoW (`launcher-macos.files.gz`) + fallback `.zip` |
| **Windows** | **v1.1.0** | `XXXOTS-Launcher.exe` (Portable) / NSIS Setup | Windows 10/11 (x64, WebView2) | Delta Zstd (`.zstpatch`) + fallback pełnego `.exe` |

---

## Automatyczna aktualizacja launchera (Delta Self-Updater)

Launcher posiada wbudowany, w pełni bezpieczny **system różnicowej (delta) auto-aktualizacji**:
- **Pełnoekranowy flow startowy:** przy uruchomieniu launcher sprawdza połączenie z siecią i dostępność nowej wersji (`launcher-manifest.json` z GitHub Releases) przed wyświetleniem głównego ekranu. Przy braku internetu pokazuje ekran offline z ręcznym przyciskiem **`Sprawdź teraz`** oraz automatycznym ponawianiem co 4 sekundy.
- **Minimalne pobieranie (Delta + SHA-256):** zamiast pobierać całą paczkę za każdym razem, launcher pobiera tylko zmienione fragmenty (HTTP Range + APFS Copy-on-Write na macOS, łatki Zstd `.zstpatch` na Windows), weryfikuje sumę kontrolną **SHA-256** (z automatycznym fallbackiem do pełnej paczki), instaluje nową wersję i restartuje się z ekranem potwierdzenia aktualizacji.
- **Pełne bezpieczeństwo danych gracza:** aktualizator podmienia **wyłącznie sam plik launchera** (`XXXOTS Launcher for MacOS.app` / `XXXOTS-Launcher.exe`) — **nigdy** nie modyfikuje ani nie usuwa folderów klientów (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`), ustawień, hotkeyów, minimapy ani `protection_rules.local.json`.
- **Pełna kontrola użytkownika:** aktualizację można pominąć lub anulować (w dolnym pasku pojawia się wtedy pulsująca pigułka **`Aktualizacja`**), a automatyczne sprawdzanie przy starcie można włączyć lub wyłączyć w **`Ustawienia → Ogólne → Automatyczne aktualizacje launchera`**.

---

## Główne funkcje (v1.1.0)

- **Dwa serwery lub tryb jednego serwera („Ukryj drugi serwer”):** obsługa **XXXOTS Long** (motyw bursztynowy) oraz **XXXOTS ULTRA** (motyw zielony) z dynamiczną kolorystyką i płynnymi animacjami przejścia między trybem 2 serwerów, widokiem 1 serwera oraz przełączaniem serwerów `Long ↔ ULTRA`.
- **Licznik graczy `Online:` na żywo:** pobierany asynchronicznie w tle przy starcie i kliknięciu **`Odśwież`**, wyświetlany na kafelkach w trybie 2 serwerów oraz w kapsule Hero w trybie 1 serwera.
- **Szybkie aktualizacje klientów HTTP Range Delta (SHA-256):** pobieranie wyłącznie zmienionych bajtów na podstawie publicznego manifestu `.files.gz` (z automatycznym fallbackiem do pełnego `.zip`).
- **Tryb normalny (LPM) vs Czysty klient (PPM):**
  - **LPM na „Graj”:** uruchamia klienta standardowo z modami **BarbelMods** (`XXXOTS_CLEAN=0`).
  - **PPM na „Graj”:** uruchamia **czystego klienta** bez ładowania BarbelMods (`XXXOTS_CLEAN=1`) — bez przenoszenia, usuwania ani zmieniania nazw żadnych plików na dysku.
  - Wyrazista różnica wizualna: serwerowa fala uderzeniowa dla LPM oraz w pełni odbarwiona, biało-srebrna animacja z podpisem **`Czysty klient`** dla PPM.
- **Multi-Client (MC) z podziałem na tryby:** oba tryby mogą działać równolegle, a kafelki serwerów pokazują osobno liczbę otwartych instancji **z modami** i **czystych**.
- **Automatyczny szkielet BarbelMods:** przy pierwszym starcie lub aktualizacji launcher tworzy brakującą bazę (`mods/game_barbel/`, `mods/xxxotsrc.lua`, `mods/game_barbel/loader.lua`), nigdy nie nadpisując istniejących plików gracza.
- **System ochrony plików (`protection_rules.local.json`):** wbudowana ochrona minimapy, hotkeyów, ustawień, `mods/xxxotsrc.lua`, `mods/game_barbel/**` oraz własne reguły użytkownika (z automatyczną migracją starszych konfiguracji) i wyróżnioną ochroną `.app` (macOS) / opcjonalną ochroną `*.exe` (Windows) w sekcji **`LISTA OCHRONY`** w zakładce **Zaawansowane**.
- **Wbudowane Ustawienia z 3 zakładkami (`Ogólne`, `Zaawansowane`, `Log`):**
  - macOS: konfiguracja `mac_options.cfg` (skalowanie myszy, skróty `⌘/⌃`, blokada `Control + Strzałki` w trybie MC-safe), zdalny manifest szablonu `mac_client.json` z lokalnym fallbackiem + naprawa i self-heal paczek `.app` (**`Napraw .app`** w `Ustawienia → Zaawansowane`).
  - Windows: pełnoszerokościowa sekcja ustawień zachowania launchera, pobieranie w 100% oryginalnego `.exe` z weryfikacją SHA-256 + weryfikacja/naprawa plików (**`Napraw .exe`** w `Ustawienia → Zaawansowane`). Dynamiczny tytuł okna obsługiwany jest wyłącznie po stronie klienta gry (bez ingerencji launcherów).
- **Pełne odinstalowanie** oraz obsługa trybu portable (cały folder gry można swobodnie przenosić).

---

## Pobieranie i instalacja (GitHub Releases)

Gotowe paczki budowane automatycznie przez GitHub Actions są dostępne w zakładce **[Releases](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)**:

### Windows (`XXXOTS-Launcher.exe`)
1. Pobierz z najnowszego Release plik **`XXXOTS-Launcher.exe`** (wersja portable) lub instalator NSIS (`*_x64-setup.exe`).
2. W trybie portable umieść `XXXOTS-Launcher.exe` w czystym folderze (np. `C:\Games\XXXOTS\`, **poza OneDrive**) i uruchom.
3. Kolejne wersje launchera pobiorą się już automatycznie przez wbudowany **Delta Self-Updater**.

### macOS (`XXXOTS-Launcher-macOS.zip`, Apple Silicon, macOS 14.0+)
1. Pobierz z najnowszego Release plik **`XXXOTS-Launcher-macOS.zip`** i rozpakuj go do zwykłego folderu (np. `~/Games/XXXOTS/`).
2. Ponieważ aplikacja podpisana jest lokalnym podpisem ad-hoc (bez płatnego certyfikatu Apple Developer), przy pierwszym uruchomieniu usuń kwarantannę macOS w Terminalu:
   ```bash
   xattr -cr "XXXOTS Launcher for MacOS.app"
   ```
3. Uruchom `XXXOTS Launcher for MacOS.app` — kolejne aktualizacje launchera będą pobierane automatycznie przez wbudowany **Delta Self-Updater**.

---

## Budowanie ze źródeł

### Automatycznie na GitHub Actions (zalecane — bez potrzeby posiadania Windowsa / macOS)
Workflow `.github/workflows/release.yml` uruchamia się automatycznie:
- przy każdym pushu / Pull Requeście na `main` (generuje artefakty do pobrania w zakładce **Actions**),
- ręcznie przyciskiem **Run workflow** w zakładce **Actions** (z opcjonalnym nadpisaniem numeru wersji),
- przy wypchnięciu taga `v*` (np. `v1.1.0`) — **automatycznie buduje Windows `.exe` (+ łatkę delta `.zstpatch`), macOS `.app` (+ indeks `launcher-macos.files.gz`), generuje `launcher-manifest.json` i publikuje gotowy GitHub Release** z opisem zmian pobranym z changeloga.

### Lokalnie na Windows
Wymagania: Node.js 22+, Rust (`stable`, `x86_64-pc-windows-msvc`), Visual Studio Build Tools (C++).
```powershell
powershell -ExecutionPolicy Bypass -File .\WINDOWS-Launcher\scripts\build-windows.ps1
```
Gotowy plik portable pojawi się w `WINDOWS-Launcher\dist-windows\XXXOTS-Launcher.exe`.

### Lokalnie na macOS
Wymagania: macOS 14.0+ (Apple Silicon), Xcode Command Line Tools (`xcrun swiftc`, `plutil`, `codesign`, `ditto`).
Szczegóły w [`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md).

---

## Dokumentacja projektu

- 📋 **[`CHANGELOGv110.md`](CHANGELOGv110.md)** — pełna lista zmian w wersji **v1.1.0** (macOS & Windows)
- 🍎 **[`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md)** — architektura launchera macOS (SwiftUI/AppKit)
- 🪟 **[`WINDOWS-Launcher/ARCHITEKTURA_windows.md`](WINDOWS-Launcher/ARCHITEKTURA_windows.md)** — architektura launchera Windows (Tauri v2 / Rust + React)
