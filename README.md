<div align="center">

# XXXOTS Launcher — `v1.1.0`

**Nieoficjalny, natywny i przenośny (portable) launcher dla serwerów XXXOTS Long & XXXOTS ULTRA**  
macOS (Apple Silicon · SwiftUI/AppKit) &nbsp;·&nbsp; Windows (Tauri v2 · Rust + React)

<br>

[![macOS Wersja](https://img.shields.io/badge/macOS-v1.1.0-334155?style=for-the-badge&labelColor=0f172a&logo=apple&logoColor=white)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)
[![macOS Release](https://img.shields.io/badge/macOS%20Release-Pobierz-f59e0b?style=for-the-badge&labelColor=1f2937)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)
[![macOS Changelog](https://img.shields.io/badge/macOS%20Changelog-v1.1.0-10b981?style=for-the-badge&labelColor=1f2937)](CHANGELOGv110.md)

[![Windows Wersja](https://img.shields.io/badge/Windows-v1.1.0-0284c7?style=for-the-badge&labelColor=0f172a)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)
[![Windows Release](https://img.shields.io/badge/Windows%20Release-Pobierz-f59e0b?style=for-the-badge&labelColor=1f2937)](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)
[![Windows Changelog](https://img.shields.io/badge/Windows%20Changelog-v1.1.0-10b981?style=for-the-badge&labelColor=1f2937)](CHANGELOGv110.md)

---
[![Client](https://img.shields.io/badge/Client-xxxOTS--Client--unofficial-0284c7?style=for-the-badge&labelColor=0f172a&logo=github&logoColor=white)](https://github.com/barbeldsgn/xxxOTS-Client-unofficial)

<br>

[📥 Pobierz najnowszą wersję](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest) &nbsp;·&nbsp; [📋 Pełny Changelog](CHANGELOGv110.md) &nbsp;·&nbsp; [🍎 Architektura macOS](MACOS-Launcher/ARCHITEKTURA_macos.md) &nbsp;·&nbsp; [🪟 Architektura Windows](WINDOWS-Launcher/ARCHITEKTURA_windows.md)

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

## 💻 Obsługiwane platformy

Pełny parytet **1:1** funkcji, wyglądu i animacji pomiędzy natywną aplikacją na macOS a lekkim buildem Tauri v2 na Windows.

| Platforma | Wersja | Paczka / Format | Wymagania | Auto-aktualizacja launchera |
| :--- | :---: | :--- | :--- | :--- |
| **macOS** | `v1.1.0` | `XXXOTS-Launcher-macOS.zip` *(Portable `.app`)* | Apple Silicon (`arm64`), macOS 14.0+ | Delta HTTP Range + APFS CoW (`launcher-macos.files.gz`) + fallback `.zip` |
| **Windows** | `v1.1.0` | `XXXOTS-Launcher.exe` *(Portable)* / NSIS Setup | Windows 10/11 (`x64`, WebView2) | Delta Zstd (`.zstpatch`) + fallback pełnego `.exe` |

---

## 🔄 Delta Self-Updater — Automatyczne aktualizacje

Wbudowany system różnicowych (delta) aktualizacji dba o najnowszą wersję aplikacji bez zbędnego pobierania całych paczek:

- **Ekran startowy i tryb offline** — przy uruchomieniu launcher sprawdza sieć i `launcher-manifest.json` z GitHub Releases. Przy braku połączenia wyświetla ekran offline z przyciskiem **`Sprawdź teraz`** i automatycznym ponawianiem co 4 sekundy.
- **Minimalny transfer + SHA-256** — pobiera wyłącznie zmienione bajty (HTTP Range + APFS Copy-on-Write na macOS, łatki Zstd `.zstpatch` na Windows), weryfikuje sumy kontrolne **SHA-256** (z bezpiecznym fallbackiem do pełnej paczki) i restartuje się z ekranem potwierdzenia.
- **100% bezpieczeństwa danych gracza** — podmienia **wyłącznie plik launchera** (`XXXOTS Launcher for MacOS.app` / `XXXOTS-Launcher.exe`). Nigdy nie rusza folderów klientów (`XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`), minimapy, hotkeyów, ustawień ani `protection_rules.local.json`.
- **Pełna kontrola** — aktualizację można pominąć lub anulować (w dolnym pasku pojawi się wtedy pulsująca pigułka **`Aktualizacja`**) lub wyłączyć automatyczne sprawdzanie w `Ustawienia → Ogólne → Automatyczne aktualizacje launchera`.

---

## ✨ Najważniejsze funkcje (`v1.1.0`)

### 🎮 Obsługa serwerów i interfejs
- **Tryb 2 serwerów lub widok pojedynczego serwera („Ukryj drugi serwer”)** — pełne wsparcie dla **XXXOTS Long** (motyw bursztynowy) oraz **XXXOTS ULTRA** (motyw zielony) z dynamiczną kolorystyką i płynnymi przejściami `Long ↔ ULTRA`.
- **Licznik `Online:` na żywo** — asynchroniczny odczyt przy starcie oraz po kliknięciu **`Odśwież`**, widoczny na kafelkach i w kapsule Hero.
- **Szybki patcher klienta (HTTP Range Delta + SHA-256)** — aktualizuje wyłącznie zmienione fragmenty na bazie publicznych manifestów `.files.gz` z automatycznym fallbackiem do pełnego `.zip`.
- **Multi-Client (MC) z podziałem na tryby** — równoległe uruchamianie instancji z osobnym licznikiem otwartych klientów **z modami** oraz **czystych**.

### 🖱️ Tryb Normalny (LPM) vs Czysty Klient (PPM)

| Akcja na przycisku „Graj” | Tryb uruchomienia | Zmienna | Efekt wizualny |
| :--- | :--- | :---: | :--- |
| **LPM** *(Lewy przycisk)* | Klient z modami **BarbelMods** | `XXXOTS_CLEAN=0` | Kolorowa fala uderzeniowa w motywie serwera |
| **PPM** *(Prawy przycisk)* | **Czysty klient** (bez modów, zero zmian na dysku) | `XXXOTS_CLEAN=1` | Odbarwiona, biało-srebrna animacja z podpisem **`Czysty klient`** |

### 🛡️ Ochrona plików, BarbelMods i Ustawienia
- **Automatyczny szkielet BarbelMods** — tworzy brakującą bazę (`mods/game_barbel/`, `mods/xxxotsrc.lua`, `mods/game_barbel/loader.lua`) bez nadpisywania istniejących plików gracza.
- **System ochrony plików (`protection_rules.local.json`)** — chroni minimapę, hotkeye, ustawienia, `mods/xxxotsrc.lua`, `mods/game_barbel/**` oraz własne reguły użytkownika (z automatyczną migracją starszych konfiguracji). W zakładce **`Zaawansowane → LISTA OCHRONY`** dostępna jest wyróżniona ochrona `.app` (macOS) oraz opcjonalna ochrona `*.exe` (Windows).
- **Wbudowane Ustawienia (`Ogólne` · `Zaawansowane` · `Log`):**
  - **macOS:** edycja `mac_options.cfg` (skalowanie myszy, skróty `⌘/⌃`, blokada `Control + Strzałki` w trybie MC-safe), zdalny manifest szablonu `mac_client.json` z lokalnym fallbackiem oraz **`Napraw .app`** (self-heal paczek).
  - **Windows:** pełnoszerokościowa sekcja zachowania launchera, pobieranie w 100% oryginalnego `.exe` z weryfikacją SHA-256 oraz **`Napraw .exe`**. Dynamiczny tytuł okna obsługiwany jest wyłącznie po stronie klienta gry.
- **Pełne odinstalowanie i tryb portable** — cały folder gry można dowolnie przenosić bez psucia konfiguracji.

---

## 📥 Pobieranie i instalacja

Gotowe paczki budowane automatycznie przez GitHub Actions pobierzesz z zakładki **[GitHub Releases](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest)**.

### 🪟 Windows (`XXXOTS-Launcher.exe`)
1. Pobierz z najnowszego Release plik **`XXXOTS-Launcher.exe`** *(wersja portable)* lub instalator NSIS (`*_x64-setup.exe`).
2. W trybie portable wrzuć `XXXOTS-Launcher.exe` do czystego folderu (np. `C:\Games\XXXOTS\`, **poza OneDrive**) i uruchom.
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
Workflow `.github/workflows/release.yml` działa automatycznie:
- **Push / Pull Request na `main`** — buduje testowe artefakty do pobrania w zakładce **Actions**.
- **Ręcznie (`Run workflow`)** — pozwala uruchomić build na żądanie z opcjonalnym nadpisaniem numeru wersji.
- **Branch `release/v*` lub tag `v*`** *(np. `release/v1.1.0`)* — automatycznie buduje Windows `.exe` (+ łatkę `.zstpatch`), macOS `.app` (+ `launcher-macos.files.gz`), generuje `launcher-manifest.json`, merguje do `main` i publikuje gotowy **GitHub Release** z opisem z changeloga.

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
| 📋 **[`CHANGELOGv110.md`](CHANGELOGv110.md)** | Pełna lista zmian w wersji **`v1.1.0`** (macOS & Windows) |
| 🍎 **[`MACOS-Launcher/ARCHITEKTURA_macos.md`](MACOS-Launcher/ARCHITEKTURA_macos.md)** | Dokumentacja techniczna i architektura launchera macOS (SwiftUI/AppKit) |
| 🪟 **[`WINDOWS-Launcher/ARCHITEKTURA_windows.md`](WINDOWS-Launcher/ARCHITEKTURA_windows.md)** | Dokumentacja techniczna i architektura launchera Windows (Tauri v2 / Rust + React) |
