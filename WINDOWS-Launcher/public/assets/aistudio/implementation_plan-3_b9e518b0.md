# XXXOTS OTClient Companion Launcher for Windows (Tauri v2 / Rust)

A standalone, **Windows-only** portable desktop launcher for **XXXOTS OTClient** built with **Tauri v2** (native **Rust** backend + **HTML/CSS/TypeScript** frontend) that compiles directly into a real Windows `.exe`. It delivers **1:1 visual and animation parity** with your existing native SwiftUI macOS launcher while removing all macOS-only `.app` controls and tailoring patching, Multi-Client process tracking, and self-cleaning uninstall strictly for Windows.

## User Review & Critical Decisions

> [!IMPORTANT]
> **`main.swift` and screenshots were not received in the last message payload.** Please paste `main.swift` (or attach `main.swift` + screenshots in the chat reply) when approving this plan so I can match every exact hex color, dimension, Polish/English label, `.files.gz` parser rule, CDN URL, and animation curve 1:1 on the first build pass.

- **Confirmed — Windows-Only Scope**: No macOS target, no macOS platform handlers, no macOS CI jobs, and no SwiftUI rewrite. Your native SwiftUI macOS launcher remains your primary macOS app; this repository builds strictly the **Windows companion `.exe`**.
- **Confirmed — 1:1 macOS Visual Parity Minus macOS-Only Features**: Exact layout, dual-server themes (**XXXOTS Long** = gold/orange, **XXXOTS ULTRA** = green), inline animated Settings screen, shine sweep CTA, pulsing radar status indicators, and spring transitions — with `Sync C++`, `Chroń .app`, and the entire `KLIENT GRY (.app)` / `mac_options.cfg` column completely removed.
- **Confirmed — Portable `XXXOTS/` Layout**: Launcher `.exe` treats its own containing folder as the portable root, storing `XXXOTS-OTClient/`, `XXXOTSULTRA-OTClient/`, and launcher/protection configs right beside the `.exe`.
- **Confirmed — Official `.exe` Updates + Player Protection**: `*.exe` is **not** blocked in `do_not_modify` so Windows players always receive official client `.exe` updates via `.files.gz` SHA-256 delta sync, while `protection_rules.json` + `protection_rules.local.json` safeguard `config.otml`, hotkeys, minimaps (`*.otmm`/`*.otcm`), lootlist, `mods/xxxotsrc.lua`, and custom mods.
- **Confirmed — Per-Server Uninstall & Full Self-Uninstall**: Main-screen per-server Uninstall (locked while that server's client runs) plus Settings **Full Uninstall** with confirmation warning that wipes `%APPDATA%`/`%LOCALAPPDATA%` user data, exits the launcher, and spawns a detached Windows cleanup command to delete the entire `XXXOTS` folder and the `.exe` itself.
- **Confirmed — Windows-Only Build & CI**: Tauri v2 configured strictly for Windows `.exe` output with a `windows-latest` GitHub Actions workflow.

> [!NOTE]
> **Web Preview vs. Compiled `.exe`**: Inside the compiled Windows `.exe`, all UI actions call the real Rust backend via Tauri IPC. When opened in a regular browser preview, a thin `isTauri()` adapter keeps the UI interactive so you can visually verify the exact 1:1 layout, dual-server themes, inline Settings transitions, and animations immediately.

---

## 1. Overview & Core Concept

- **What It Does**: Provides Windows players of **XXXOTS** with a fast, portable, native-feel desktop launcher that looks and feels identical to your flagship macOS SwiftUI launcher. Dropped directly into an `XXXOTS/` folder, it manages both **XXXOTS Long** (`XXXOTS-OTClient`) and **XXXOTS ULTRA** (`XXXOTSULTRA-OTClient`) via gzipped `.files.gz` SHA-256 delta updates, tracks running Windows client instances for Multi-Client and auto-relaunch workflows, protects player configs/mods, and supports clean per-server or full self-removal.
- **Target Audience**: Windows XXXOTS players and the server/client maintainer shipping unified visual quality across macOS and Windows.
- **Key Value**: Brings Windows visual polish and update ergonomics up to 1:1 parity with your macOS launcher without macOS-specific clutter, while giving players portable zero-installer operation, safe official `.exe` updates, and reliable protection for hotkeys, minimaps, lootlists, and custom mods.

---

## 2. User Experience & Visual Design

### Key User Flows

1. **Portable Startup & Live Server Check**: Launching the `.exe` from `XXXOTS/` resolves the current executable directory as the portable root, loads saved settings (`defaultServer`, animation preference, window lifecycle rules), checks live server reachability for the active profile (**XXXOTS Long** or **XXXOTS ULTRA**), and verifies existing local files in `XXXOTS-OTClient/` or `XXXOTSULTRA-OTClient/`.
2. **Dual-Server Theme Switching**: Switching between **XXXOTS Long** (gold/orange) and **XXXOTS ULTRA** (green) smoothly transitions the accent palette, ambient glow, active server status radar, and target folder.
3. **SHA-256 `.files.gz` Delta Sync & Multi-Client Play**:
   - Clicking the primary CTA fetches and decompresses `.files.gz`, hashes existing local files in parallel, downloads only missing or changed files (including official client `.exe` updates), verifies SHA-256, and atomically replaces `.tmp` files into place while honoring `protection_rules.json` + `protection_rules.local.json`.
   - Clicking **Play** launches the server's Windows client `.exe` directly (supporting multiple simultaneous Multi-Client windows). Depending on Settings, the launcher can automatically close/hide on Play and relaunch or reactivate itself once the last tracked client process exits.
4. **Per-Server Uninstall (Main Screen)**: Clicking **Uninstall** for the selected server prompts for confirmation and removes only that server's folder (`XXXOTS-OTClient` or `XXXOTSULTRA-OTClient`). The button is visibly disabled with a clear status cue whenever any client instance for that server is currently running.
5. **Inline Animated Settings Screen**: Opens smoothly in-place via spring transition with strictly Windows-relevant controls (no macOS `.app` column):
   - **Default Server** selector at the top (`XXXOTS Long` / `XXXOTS ULTRA`)
   - **Animations** toggle (controls shine sweep, radar pulse, and spring motion)
   - **Auto-close on Play & relaunch after last client closes** toggle
   - **Reactivate launcher after last client closes** toggle
   - **Manual File & Folder Protection** editor reading/writing `protection_rules.local.json` (`do_not_delete` and `do_not_modify` rules)
   - **Full Uninstall** destructive action with warning confirmation popup (explaining permanent deletion of the launcher, both servers, and all saved character settings/hotkeys/minimaps).

### Visual Identity & Theme

- **Aesthetic Direction**: Compact, frameless dark desktop launcher modeled **1:1** after your macOS SwiftUI reference (`main.swift` + screenshots), adapted cleanly to Windows window controls and stripped of `Sync C++`, `Chroń .app`, and macOS `.app` settings.
- **Dual-Server Color Palette & Tokens** (refined to exact hex values from `main.swift` upon attachment):
  - **Shared Structural Surfaces**: `--bg-canvas` (`#0B0D12`), `--bg-surface` (`#131722`), `--border-subtle` (`rgba(255,255,255,0.08)`), `--text-primary` (`#F8FAFC`), `--text-muted` (`#94A3B8`).
  - **XXXOTS Long**: `--accent-primary` (`#F59E0B` gold), `--accent-secondary` (`#EA580C` orange).
  - **XXXOTS ULTRA**: `--accent-primary` (`#10B981` emerald), `--accent-secondary` (`#22C55E` green).
- **Typography & Hierarchy**: Clean geometric sans (`Plus Jakarta Sans` matching SF Pro optical weight) for labels and headings, paired with `JetBrains Mono` (`tabular-nums`) for transfer speeds, byte counts, and file progress.
- **Interactive Feedback & Motion** (all gated by the Settings Animations toggle and `prefers-reduced-motion`):
  - **Shine Sweep**: Compositor-only `transform` sheen across the primary Play/Update button.
  - **Pulsing Radar Status Indicator**: Concentric live ring tied strictly to real server reachability, always paired with a clear text status label.
  - **Spring Transitions**: Smooth spring easing (`cubic-bezier(0.22, 1.2, 0.36, 1)`) for theme changes, inline Settings reveal, and confirmation overlays.

---

## 3. Key Product Decisions & Trade-Offs

- **Decision 1 — Portable Root Resolution (`current_exe().parent()`)**
  - *Chosen Approach*: Anchor all server directories (`XXXOTS-OTClient`, `XXXOTSULTRA-OTClient`) and config/protection JSON files directly to the directory containing the launcher `.exe`.
  - *Why*: Matches your manual `XXXOTS/` folder workflow with zero registry pollution, lets players move or back up the entire folder cleanly, and detects pre-existing client files immediately for delta patching.
  - *Alternatives Considered*: Storing clients in `%LOCALAPPDATA%` (breaks portable folder expectations and complicates manual mod management).
- **Decision 2 — Official `.exe` Updates Enabled + Dual-Mode Protection**
  - *Chosen Approach*: Remove `*.exe` from `do_not_modify` while enforcing `protection_rules.json` (defaults) + `protection_rules.local.json` (user manual overrides, hardcoded immune from updater deletion/overwrite) for `config.otml`, hotkeys, minimaps (`*.otmm`/`*.otcm`), lootlist, `mods/xxxotsrc.lua`, and custom mods.
  - *Why*: Windows players rely on official server-shipped `.exe` updates without losing their local configs, hotkeys, minimaps, lootlists, or custom QoL mods.
  - *Alternatives Considered*: Protecting all executables globally (would silently stall Windows players on outdated client binaries).
- **Decision 3 — Windows Process Lifecycle & Safe Detached Full Uninstall**
  - *Chosen Approach*: Track spawned Windows client PIDs in Rust to power Multi-Client counts, per-server Uninstall locking, and auto-relaunch/reactivate behavior (using a lightweight hidden watcher mode or tray/hidden window handoff so relaunch after last client exit works cleanly without lingering zombie tasks). For Full Uninstall, verify no clients are running, delete `%APPDATA%` / `%LOCALAPPDATA%` user data, launch a detached `cmd.exe` cleanup script targeting strictly the validated portable folder, and exit immediately.
  - *Why*: Windows cannot delete a running `.exe` directly; exiting first and running a guarded detached cleanup removes the entire `XXXOTS` folder and `.exe` reliably without leaving orphaned files.

---

## 4. Technical Architecture & Data Strategy *(Technical Reference)*

### Architecture & Component Diagram

```text
┌───────────────────────────────────────────────────────────────────────────┐
│                Portable Windows Desktop Launcher (.exe)                   │
│             Root: <Portable XXXOTS Folder>/XXXOTS-Launcher.exe            │
│  ┌─────────────────────────────────────────────────────────────────────┐  │
│  │                Frontend UI (HTML / CSS / TypeScript)                │  │
│  │  • Frameless Custom Titlebar (Drag, Minimize, Close)                │  │
│  │  • Dual-Server Switcher (XXXOTS Long [Gold] ⇄ XXXOTS ULTRA [Green]) │  │
│  │  • Live Radar Status + Patch Progress + Shine-Sweep Play/Update CTA │  │
│  │  • Main Bottom Bar (Per-Server Uninstall + Settings, no macOS UI)   │  │
│  │  • Inline Animated Settings View + Full Uninstall Warning Modal     │  │
│  └───────────────────────────────┬─────────────────────────────────────┘  │
│                                  │ Tauri v2 IPC (invoke + event stream)   │
│                                  ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐  │
│  │                Native Windows Rust Backend (src-tauri)              │  │
│  │  ┌─────────────────────────┐   ┌─────────────────────────────────┐  │  │
│  │  │  .files.gz Delta Engine │   │   Protection Policy Engine      │  │  │
│  │  │  • Fetch & gunzip       │◄──┤   • protection_rules.json       │  │  │
│  │  │  • Parallel SHA-256     │   │   • protection_rules.local.json │  │  │
│  │  │  • Official .exe update │   │   • do_not_delete /             │  │  │
│  │  │  • Lock-safe .tmp swap  │   │     do_not_modify glob matcher  │  │  │
│  │  └────────────┬────────────┘   └─────────────────────────────────┘  │  │
│  │               ▼                                                     │  │
│  │  ┌─────────────────────────┐   ┌─────────────────────────────────┐  │  │
│  │  │ Windows Process Manager │   │ Uninstall & Self-Cleanup Engine │  │  │
│  │  │ • Direct .exe spawn     │   │ • Per-server folder wipe        │  │  │
│  │  │ • Multi-Client PID map  │   │ • %APPDATA% / %LOCALAPPDATA%    │  │  │
│  │  │ • Auto-close/relaunch   │   │ • Detached cmd.exe self-delete  │  │  │
│  │  │ • Reactivate on exit    │   │   of XXXOTS folder + .exe       │  │  │
│  │  └─────────────────────────┘   └─────────────────────────────────┘  │  │
│  └─────────────────────────────────────────────────────────────────────┘  │
└────────────────────────────────────┬──────────────────────────────────────┘
                                     │ GitHub Actions (windows-latest only)
                                     ▼
                ┌─────────────────────────────────────────┐
                │   Automated Portable Windows .exe Build │
                └─────────────────────────────────────────┘
```

### Data Model & State

- **`ServerProfile`**: `{ id: 'long' | 'ultra', name, folderName: 'XXXOTS-OTClient' | 'XXXOTSULTRA-OTClient', theme: 'gold' | 'green', manifestUrl, baseFilesUrl, statusUrl, executableName }`.
- **`LauncherSettings`** (`<portable_root>/launcher_settings.json`): `{ defaultServer: 'long' | 'ultra', animationsEnabled: boolean, autoCloseAndRelaunch: boolean, reactivateAfterLastClient: boolean }`.
- **`ProtectionConfig`** (`protection_rules.json` + `protection_rules.local.json` in `<portable_root>/`):
  - `do_not_delete: string[]` — e.g. custom mods, screenshots, `protection_rules.local.json`, `launcher_settings.json`.
  - `do_not_modify: string[]` — `config.otml`, `hotkeys/**`, `characterdata/**`, `**/*.otmm`, `**/*.otcm`, `minimap/**`, `*lootlist*`, `mods/xxxotsrc.lua`, custom user mods (explicitly excluding `*.exe` so official Windows client binaries always update).
- **`RunningClientsState`** (Rust runtime state → frontend event): `{ longCount: number, ultraCount: number }` controlling per-server Uninstall lock state and post-exit launcher relaunch/reactivation.
- **`UpdateProgressEvent`** (Rust → Frontend stream): `{ serverId, phase: 'checking' | 'hashing' | 'downloading' | 'applying' | 'ready' | 'error', currentFile, completedFiles, totalFiles, downloadedBytes, totalBytes, speedBytesPerSec, protectedSkippedCount, errorMessage? }`.

### Interactive Component & State Mapping

- **Server Switcher (`XXXOTS Long` / `XXXOTS ULTRA`)**: Updates active profile and CSS theme variables with spring transition; invokes `check_server_state(serverId)` to refresh live radar status, installed state, and active client count.
- **Primary CTA (Install / Update / Play)**:
  - If files are missing or outdated: invokes `sync_server(serverId)` -> streams real-time progress events -> commits verified `.tmp` files atomically (retrying on Windows file locks) -> switches to ready state with shine sweep.
  - If ready: invokes `launch_client(serverId)` -> spawns official `.exe` directly (Multi-Client supported), increments tracked PID count, and applies `autoCloseAndRelaunch` or `reactivateAfterLastClient` window lifecycle behavior when the last client exits.
- **Per-Server Uninstall Button**: Disabled whenever `runningClients[activeServer] > 0`; opens a focused confirmation dialog -> calls `uninstall_server(serverId)` to remove only `<portable_root>/<folderName>`.
- **Inline Animated Settings View**: Saves settings immediately via `save_settings`, edits `protection_rules.local.json` via `get_protection_rules` / `save_local_protection_rules`, and triggers the **Full Uninstall** warning modal -> `full_uninstall()` (clears `%APPDATA%`/`%LOCALAPPDATA%`, spawns guarded detached `cmd.exe` removal of `<portable_root>`, and terminates the launcher).
- **Windows-Only CI Pipeline**: `.github/workflows/build.yml` runs solely on `windows-latest` to compile the Vite frontend + Rust Tauri v2 backend and publish the portable Windows `.exe` artifact.
