<div align="center">

# ⚡ XXXOTS Native Launcher `v1.0.0`

**Natywny, przenośny launcher (macOS & Windows) dla serwerów `XXXOTS Long` oraz `XXXOTS ULTRA`**

[![Version](https://img.shields.io/badge/version-v1.0.0-f59e0b?style=for-the-badge)](https://github.com/barbeldsgn/xxxOTS-launcher) 
[![macOS](https://img.shields.io/badge/macOS-SwiftUI%20%7C%20arm64-000000?style=for-the-badge&logo=apple&logoColor=white)](#macos--macos-launcher)

[![Version](https://img.shields.io/badge/version-v1.0.0-f59e0b?style=for-the-badge)](https://github.com/barbeldsgn/xxxOTS-launcher) [![Windows](https://img.shields.io/badge/Windows-Tauri%20v2%20%7C%20Rust-0078D6?style=for-the-badge&logo=windows&logoColor=white)](#windows--windows-launcher)
[![Frontend](https://img.shields.io/badge/UI-React%2019%20%2B%20Tailwind-38bdf8?style=for-the-badge&logo=react&logoColor=white)](#windows--windows-launcher)

[![Client Repo](https://img.shields.io/badge/Klient%20Gry-xxxOTS--client-22c55e?style=for-the-badge&logo=github)](https://github.com/barbeldsgn/xxxOTS-client)

*Dedykowany launcher i aktualizator delta dla zasobów klienta z repozytorium [**`barbeldsgn/xxxOTS-client`**](https://github.com/barbeldsgn/xxxOTS-client).*

<!-- Odkomentuj poniższą linię po wrzuceniu screena launchera do repozytorium:
<br />
<img src="docs/launcher-preview.png" alt="XXXOTS Launcher Preview" width="760" />
-->

</div>

---

> [!IMPORTANT]
> **Powiązane repozytorium:** Ten projekt odpowiada wyłącznie za **natywne aplikacje launchera** (macOS & Windows). Zasoby gry (`data/`, `mods/`, `modules/`, `init.lua`, `otclientrc.lua`) oraz rozwój klienta OTClient znajdują się w osobnym repozytorium: **[`barbeldsgn/xxxOTS-client`](https://github.com/barbeldsgn/xxxOTS-client)**.

---

## 🎯 Najważniejsze możliwości

| Funkcja | Jak to działa w v3.0 |
| :--- | :--- |
| **⚡ HTTP Range Delta Update** | Pobiera wyłącznie zmienione bloki z `.files.gz` z weryfikacją **SHA-256** i automatycznym fallbackiem do pełnego `.zip`. |
| **🎨 Dwa profile z motywami** | **XXXOTS Long** (złoto-pomarańczowy) oraz **XXXOTS ULTRA** (zielony) z pełną synchronizacją kolorystyki całego UI i ustawień. |
| **🛡️ Ochrona plików gracza** | Wbudowane reguły domyślne + wspólny między systemami plik `protection_rules.local.json` edytowalny z poziomu zakładki **Zaawansowane**. |
| **🧩 Multi-Client (MC)** | Bezpieczne uruchamianie wielu instancji, licznik otwartych okien oraz opcje `autoCloseOnPlay`, `relaunchOnClientsClosed` i `reactivateOnClientsClosed`. |
| **🔧 Autonaprawa i deinstalacja** | Przyciski **`Napraw .app`** / **`Napraw .exe`** weryfikujące integralność plików oraz **`Pełne odinstalowanie`** czyszczące oba profile i konfiguracje. |
| **🏷️ Dynamiczny tytuł okna** | Automatyczny format `<Nick> • <Poziom><Profesja> • <Serwer>` na pasku tytułu i w przełączniku okien (`Cmd+Tab` / `Alt+Tab`). |

---

## 🏗️ Architektura (3 warstwy)

```text
┌──────────────────────────────────────────────────────────────────────┐
│  1. LAUNCHER (v3.0 — 1:1 parytet UI, animacji i reguł ochrony)       │
│     • macOS:   SwiftUI / AppKit (arm64)                              │
│     • Windows: Tauri v2 (Rust + WebView2) + React 19 / TypeScript    │
├──────────────────────────────────────────────────────────────────────┤
│  2. SILNIK KLIENTA                                                   │
│     • macOS:   Kompilowany OTClient 4.2 (C++ / Obj-C++, .app)        │
│     • Windows: Oficjalny otclient.exe (bez patchowania binarnego)    │
├──────────────────────────────────────────────────────────────────────┤
│  3. ZASOBY GRY (barbeldsgn/xxxOTS-client)                            │
│     • data/, modules/, mods/, init.lua — weryfikowane po SHA-256     │
└──────────────────────────────────────────────────────────────────────┘
