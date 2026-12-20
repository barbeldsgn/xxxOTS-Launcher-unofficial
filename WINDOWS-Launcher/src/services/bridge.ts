import {
  DEFAULT_LAUNCHER_SETTINGS,
  InitialLauncherPayload,
  LauncherSettings,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  UpdateProgressPayload,
  formatBytes,
} from '../types/launcher';

declare global {
  interface Window {
    __TAURI_INTERNALS__?: unknown;
  }
}

export function isTauriRuntime(): boolean {
  return typeof window !== 'undefined' && Boolean(window.__TAURI_INTERNALS__);
}

export interface LauncherEventHandlers {
  onStateUpdate: (serverId: ServerId, state: ServerRuntimeState) => void;
  onProgress: (payload: UpdateProgressPayload) => void;
  onRunningCounts: (counts: RunningCounts) => void;
  onLog: (line: LogLine) => void;
  onCompleted: (serverId: ServerId) => void;
}

const DEFAULT_PROTECTION_RULES: ProtectionRuleSet = {
  doNotModify: [
    'config.otml',
    'config.ini',
    'hotkeys/**',
    'characterdata/**',
    '**/*.otmm',
    '**/*.otcm',
    'minimap/**',
    '**/*lootlist*',
    'mods/xxxotsrc.lua',
    'mods/xxx_window_title/**',
    'data/images/clienticon.png',
  ],
  doNotDelete: [
    'mods/**',
    'mods/xxx_window_title/**',
    'screenshots/**',
    'characterdata/**',
    'minimap/**',
    'hotkeys/**',
    '**/*.otmm',
    '**/*.otcm',
    '**/*lootlist*',
    'config.otml',
    'config.ini',
    'protection_rules.json',
    'protection_rules.local.json',
    'launcher_settings.json',
  ],
};

const STORAGE_SETTINGS_KEY = 'xxxots_win_launcher_settings_v1';
const STORAGE_PROTECTION_KEY = 'xxxots_win_launcher_protection_local_v1';
const STORAGE_PREVIEW_CLIENTS_KEY = 'xxxots_win_launcher_preview_clients_v1';

interface PreviewClientRecord {
  installed: boolean;
  version: string;
  updatedAt: string;
}

function nowTimeStr(): string {
  const d = new Date();
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function nowStateDateStr(): string {
  const d = new Date();
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

class PreviewBridgeState {
  nextLogId = 1;
  logs: LogLine[] = [];
  settings: LauncherSettings;
  localProtection: ProtectionRuleSet;
  clients: Record<ServerId, PreviewClientRecord>;
  states: Record<ServerId, ServerRuntimeState>;
  runningCounts: RunningCounts = { long: 0, ultra: 0 };
  activeCancel = false;
  handlers: LauncherEventHandlers | null = null;

  constructor() {
    this.settings = this.loadSettings();
    this.localProtection = this.loadLocalProtection();
    this.clients = this.loadPreviewClients();
    this.states = {
      long: this.buildBaseState('long'),
      ultra: this.buildBaseState('ultra'),
    };
    this.pushLog('XXXOTS Native Windows Launcher v3.0 (TRYB PORTABLE • Podgląd interfejsu)');
  }

  private loadSettings(): LauncherSettings {
    try {
      const raw = localStorage.getItem(STORAGE_SETTINGS_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        return { ...DEFAULT_LAUNCHER_SETTINGS, ...parsed };
      }
    } catch {
      // fallback to defaults
    }
    return { ...DEFAULT_LAUNCHER_SETTINGS };
  }

  private loadLocalProtection(): ProtectionRuleSet {
    try {
      const raw = localStorage.getItem(STORAGE_PROTECTION_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        return {
          doNotDelete: Array.isArray(parsed.doNotDelete) ? parsed.doNotDelete : [],
          doNotModify: Array.isArray(parsed.doNotModify) ? parsed.doNotModify : [],
        };
      }
    } catch {
      // fallback
    }
    return {
      doNotDelete: ['mods/xxx_qol/**'],
      doNotModify: ['mods/xxx_qol/core/config.lua'],
    };
  }

  private loadPreviewClients(): Record<ServerId, PreviewClientRecord> {
    try {
      const raw = localStorage.getItem(STORAGE_PREVIEW_CLIENTS_KEY);
      if (raw) return JSON.parse(raw);
    } catch {
      // fallback
    }
    return {
      long: { installed: true, version: '2026.12.18', updatedAt: '2026-12-18 19:40' },
      ultra: { installed: true, version: '2026.12.19', updatedAt: '2026-12-19 21:15' },
    };
  }

  private savePreviewClients() {
    try {
      localStorage.setItem(STORAGE_PREVIEW_CLIENTS_KEY, JSON.stringify(this.clients));
    } catch {
      // ignore
    }
  }

  private buildBaseState(id: ServerId): ServerRuntimeState {
    const prof = SERVER_PROFILES.find((p) => p.id === id)!;
    const rec = this.clients[id];
    const remoteVersion = id === 'long' ? '2026.12.19' : '2026.12.19';
    const remoteSizeMb = id === 'long' ? 279 : 284;
    const needsUpdate = !rec.installed || rec.version !== remoteVersion;
    const deltaFilesCount = !rec.installed ? 842 : needsUpdate ? 14 : 0;
    const deltaDownloadBytes = !rec.installed
      ? remoteSizeMb * 1024 * 1024
      : needsUpdate
        ? 18_420_000
        : 0;

    return {
      localVersion: rec.installed ? rec.version : 'brak',
      lastUpdatedText: rec.installed ? rec.updatedAt : '—',
      remoteVersion,
      remoteSizeMb,
      executableName: prof.defaultExecutable,
      folderName: prof.defaultFolderName,
      hasClientFiles: rec.installed,
      hasExecutable: rec.installed,
      deltaFilesCount,
      deltaDownloadBytes,
      isChecking: false,
      errorText: null,
      needsUpdate,
    };
  }

  pushLog(msg: string) {
    const line: LogLine = { id: this.nextLogId++, text: `[${nowTimeStr()}] ${msg}` };
    this.logs = [...this.logs.slice(-249), line];
    this.handlers?.onLog(line);
  }

  getProtectionState(): ProtectionState {
    return {
      defaults: DEFAULT_PROTECTION_RULES,
      local: this.localProtection,
      localFilePath: 'C:\\Games\\XXXOTS\\protection_rules.local.json',
      portableRoot: 'C:\\Games\\XXXOTS',
    };
  }

  getInitialPayload(): InitialLauncherPayload {
    return {
      portableRoot: 'C:\\Games\\XXXOTS',
      isWritable: true,
      settings: { ...this.settings },
      states: {
        long: { ...this.states.long },
        ultra: { ...this.states.ultra },
      },
      runningCounts: { ...this.runningCounts },
      protection: this.getProtectionState(),
      logs: [...this.logs],
    };
  }

  async refreshAll() {
    for (const prof of SERVER_PROFILES) {
      this.states[prof.id] = { ...this.states[prof.id], isChecking: true, errorText: null };
      this.handlers?.onStateUpdate(prof.id, { ...this.states[prof.id] });
    }

    await Promise.all(
      SERVER_PROFILES.map(async (prof) => {
        let remoteVersion = '2026.12.19';
        let remoteSizeMb = prof.isUltra ? 284 : 279;
        let executableName = prof.defaultExecutable;
        let folderName = prof.defaultFolderName;

        try {
          const ctrl = new AbortController();
          const timer = setTimeout(() => ctrl.abort(), 4000);
          const resp = await fetch(prof.launcherJsonUrl, {
            cache: 'no-store',
            signal: ctrl.signal,
          });
          clearTimeout(timer);
          if (resp.ok) {
            const json = await resp.json();
            if (json?.otclient) {
              remoteVersion = json.otclient.version || remoteVersion;
              remoteSizeMb = json.otclient.sizeMb || remoteSizeMb;
              executableName = json.otclient.executable || executableName;
              folderName = json.otclient.folder || folderName;
            }
          }
        } catch {
          // Offline/CORS/timeout preview fallback
        }

        await new Promise((r) => setTimeout(r, 550));
        const rec = this.clients[prof.id];
        const needsUpdate = !rec.installed || rec.version !== remoteVersion;
        const deltaFilesCount = !rec.installed ? 842 : needsUpdate ? 14 : 0;
        const deltaDownloadBytes = !rec.installed
          ? remoteSizeMb * 1024 * 1024
          : needsUpdate
            ? 18_420_000
            : 0;

        this.states[prof.id] = {
          localVersion: rec.installed ? rec.version : 'brak',
          lastUpdatedText: rec.installed ? rec.updatedAt : '—',
          remoteVersion,
          remoteSizeMb,
          executableName,
          folderName,
          hasClientFiles: rec.installed,
          hasExecutable: rec.installed,
          deltaFilesCount,
          deltaDownloadBytes,
          isChecking: false,
          errorText: null,
          needsUpdate,
        };
        this.handlers?.onStateUpdate(prof.id, { ...this.states[prof.id] });
        if (deltaFilesCount > 0) {
          this.pushLog(
            `${prof.title}: v${remoteVersion} • do pobrania ${deltaFilesCount} plików (${formatBytes(deltaDownloadBytes)})`
          );
        } else {
          this.pushLog(`${prof.title}: aktualny (v${remoteVersion}, całość ~${remoteSizeMb} MB)`);
        }
      })
    );
  }

  async startUpdate(serverId: ServerId) {
    const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
    const st = this.states[serverId];
    this.activeCancel = false;

    const totalBytes = Math.max(st.deltaDownloadBytes || 18_420_000, 1_500_000);
    const totalFiles = Math.max(st.deltaFilesCount || 14, 1);

    this.pushLog(`${prof.title}: Analiza różnic (.files.gz) oraz reguł ochrony plików...`);
    this.handlers?.onProgress({
      serverId,
      isBusy: true,
      progressValue: 0,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      label: 'Sprawdzanie sum SHA-256 na dysku...',
    });

    await new Promise((r) => setTimeout(r, 650));
    if (this.activeCancel) {
      this.finishUpdate(serverId, false);
      return;
    }

    const protectedTotal =
      this.localProtection.doNotModify.length + DEFAULT_PROTECTION_RULES.doNotModify.length;
    this.pushLog(
      `${prof.title}: Pobieranie delty — ${totalFiles} plików (${formatBytes(totalBytes)}), reguły ochrony aktywne (${protectedTotal})...`
    );

    const steps = 28;
    for (let i = 1; i <= steps; i++) {
      if (this.activeCancel) {
        this.pushLog(`Aktualizacja ${prof.title} została anulowana.`);
        this.finishUpdate(serverId, false);
        return;
      }
      await new Promise((r) => setTimeout(r, 85));
      const frac = i / steps;
      const done = Math.round(totalBytes * frac);
      const speed = 22.4 + Math.sin(i * 0.7) * 5.2;
      this.handlers?.onProgress({
        serverId,
        isBusy: true,
        progressValue: frac,
        downloadedBytes: done,
        totalBytes,
        speedMBps: speed,
        label: `Delta: ${formatBytes(done)} / ${formatBytes(totalBytes)} (${Math.max(1, Math.round(totalFiles * frac))}/${totalFiles})`,
      });
    }

    this.handlers?.onProgress({
      serverId,
      isBusy: true,
      progressValue: 0.96,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      label: `Weryfikacja SHA-256 i zapis ${st.executableName}...`,
    });
    await new Promise((r) => setTimeout(r, 420));

    const version = st.remoteVersion || '2026.12.19';
    const nowStr = nowStateDateStr();
    this.clients[serverId] = { installed: true, version, updatedAt: nowStr };
    this.savePreviewClients();
    this.states[serverId] = {
      ...st,
      localVersion: version,
      lastUpdatedText: nowStr,
      hasClientFiles: true,
      hasExecutable: true,
      deltaFilesCount: 0,
      deltaDownloadBytes: 0,
      needsUpdate: false,
      errorText: null,
    };
    this.pushLog(`SUKCES (${prof.title} v${version}): pobrano ${formatBytes(totalBytes)} (${totalFiles} plików).`);
    this.handlers?.onStateUpdate(serverId, { ...this.states[serverId] });
    this.finishUpdate(serverId, true);
  }

  private finishUpdate(serverId: ServerId, success: boolean) {
    this.handlers?.onProgress({
      serverId,
      isBusy: false,
      progressValue: 0,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      label: '',
    });
    if (success) {
      this.handlers?.onCompleted(serverId);
    }
  }

  cancelUpdate() {
    this.activeCancel = true;
  }

  launchClient(serverId: ServerId) {
    const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
    const exe = this.states[serverId].executableName;
    this.runningCounts = {
      ...this.runningCounts,
      [serverId]: this.runningCounts[serverId] + 1,
    };
    this.handlers?.onRunningCounts({ ...this.runningCounts });
    this.pushLog(
      `Uruchomiono ${prof.title} (${exe}) — aktywne okna MC: ${this.runningCounts[serverId]}.`
    );
    if (this.settings.autoCloseOnPlay) {
      this.pushLog(
        this.settings.relaunchOnClientsClosed
          ? 'Auto-zamykanie aktywne: w wersji .exe launcher zamknie się i wróci po zamknięciu ostatniego klienta.'
          : 'Auto-zamykanie aktywne: w wersji .exe launcher zamknie się po uruchomieniu gry.'
      );
    }

    // Auto-close simulated client after 18s in preview so user can test unlock & reactivate state
    setTimeout(() => {
      if (this.runningCounts[serverId] > 0) {
        this.runningCounts = {
          ...this.runningCounts,
          [serverId]: this.runningCounts[serverId] - 1,
        };
        this.handlers?.onRunningCounts({ ...this.runningCounts });
        this.pushLog(`Zamknięto okno klienta ${prof.title} (pozostało: ${this.runningCounts[serverId]}).`);
      }
    }, 18000);
  }

  async uninstallServer(serverId: ServerId) {
    const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
    if (this.runningCounts[serverId] > 0) {
      this.pushLog(`Nie można odinstalować ${prof.title} — najpierw zamknij wszystkie otwarte okna gry.`);
      return;
    }
    this.clients[serverId] = { installed: false, version: 'brak', updatedAt: '—' };
    this.savePreviewClients();
    const st = this.states[serverId];
    const sizeBytes = (st.remoteSizeMb || 279) * 1024 * 1024;
    this.states[serverId] = {
      ...st,
      localVersion: 'brak',
      lastUpdatedText: '—',
      hasClientFiles: false,
      hasExecutable: false,
      deltaFilesCount: 842,
      deltaDownloadBytes: sizeBytes,
      needsUpdate: true,
    };
    this.handlers?.onStateUpdate(serverId, { ...this.states[serverId] });
    this.pushLog(`Odinstalowano ${prof.title} (usunięto folder ${st.folderName}).`);
  }

  async fullUninstall() {
    this.clients = {
      long: { installed: false, version: 'brak', updatedAt: '—' },
      ultra: { installed: false, version: 'brak', updatedAt: '—' },
    };
    this.savePreviewClients();
    for (const prof of SERVER_PROFILES) {
      const st = this.states[prof.id];
      this.states[prof.id] = {
        ...st,
        localVersion: 'brak',
        lastUpdatedText: '—',
        hasClientFiles: false,
        hasExecutable: false,
        deltaFilesCount: 842,
        deltaDownloadBytes: (st.remoteSizeMb || 279) * 1024 * 1024,
        needsUpdate: true,
      };
      this.handlers?.onStateUpdate(prof.id, { ...this.states[prof.id] });
    }
    this.pushLog(
      'Pełne odinstalowanie: w skompilowanej wersji .exe usuwa %APPDATA%/%LOCALAPPDATA%, zamyka launcher i usuwa cały folder XXXOTS wraz z plikiem .exe.'
    );
  }

  saveSettings(next: LauncherSettings) {
    this.settings = { ...next };
    try {
      localStorage.setItem(STORAGE_SETTINGS_KEY, JSON.stringify(this.settings));
    } catch {
      // ignore
    }
    this.pushLog(
      `Zapisano ustawienia (def=${next.defaultServerId}, anim=${next.enableAnimations ? 'ON' : 'OFF'}, title=${next.customWindowTitle ? 'ON' : 'OFF'}, reactivate=${next.reactivateOnClientsClosed ? 'ON' : 'OFF'}, autoClose=${next.autoCloseOnPlay ? 'ON' : 'OFF'}, relaunch=${next.relaunchOnClientsClosed ? 'ON' : 'OFF'})`
    );
  }

  saveLocalProtection(rules: ProtectionRuleSet): ProtectionState {
    this.localProtection = {
      doNotDelete: [...rules.doNotDelete],
      doNotModify: [...rules.doNotModify],
    };
    try {
      localStorage.setItem(STORAGE_PROTECTION_KEY, JSON.stringify(this.localProtection));
    } catch {
      // ignore
    }
    this.pushLog(
      `Zapisano protection_rules.local.json (nie usuwaj: ${rules.doNotDelete.length}, nie zmieniaj: ${rules.doNotModify.length}).`
    );
    return this.getProtectionState();
  }
}

const previewState = new PreviewBridgeState();

export async function subscribeLauncherEvents(handlers: LauncherEventHandlers): Promise<() => void> {
  if (!isTauriRuntime()) {
    previewState.handlers = handlers;
    return () => {
      previewState.handlers = null;
    };
  }

  const { listen } = await import('@tauri-apps/api/event');
  const unlisteners = await Promise.all([
    listen<{ serverId: ServerId; state: ServerRuntimeState }>('launcher:state', (e) => {
      handlers.onStateUpdate(e.payload.serverId, e.payload.state);
    }),
    listen<UpdateProgressPayload>('launcher:progress', (e) => {
      handlers.onProgress(e.payload);
    }),
    listen<RunningCounts>('launcher:running', (e) => {
      handlers.onRunningCounts(e.payload);
    }),
    listen<LogLine>('launcher:log', (e) => {
      handlers.onLog(e.payload);
    }),
    listen<{ serverId: ServerId }>('launcher:completed', (e) => {
      handlers.onCompleted(e.payload.serverId);
    }),
  ]);

  return () => {
    for (const unlisten of unlisteners) {
      unlisten();
    }
  };
}

async function tauriInvoke<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  const { invoke } = await import('@tauri-apps/api/core');
  return invoke<T>(cmd, args);
}

export const launcherApi = {
  async getInitialState(): Promise<InitialLauncherPayload> {
    if (!isTauriRuntime()) return previewState.getInitialPayload();
    return tauriInvoke<InitialLauncherPayload>('get_initial_state');
  },

  async refreshAll(): Promise<void> {
    if (!isTauriRuntime()) return previewState.refreshAll();
    return tauriInvoke<void>('refresh_all');
  },

  async startUpdate(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) return previewState.startUpdate(serverId);
    return tauriInvoke<void>('start_update', { serverId });
  },

  async repairExecutable(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) {
      const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
      previewState.pushLog(`Napraw .exe: weryfikacja SHA-256 i naprawa plików dla ${prof.title}...`);
      return previewState.startUpdate(serverId);
    }
    return tauriInvoke<void>('repair_executable', { serverId });
  },

  async cancelUpdate(): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.cancelUpdate();
      return;
    }
    return tauriInvoke<void>('cancel_update');
  },

  async launchClient(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.launchClient(serverId);
      return;
    }
    return tauriInvoke<void>('launch_client', { serverId });
  },

  async openServerFolder(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) {
      const folder = previewState.states[serverId].folderName;
      previewState.pushLog(`Podgląd: w Windows otwiera Eksplorator dla ${previewState.getProtectionState().portableRoot}\\${folder}`);
      return;
    }
    return tauriInvoke<void>('open_server_folder', { serverId });
  },

  async openProtectionFile(): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.pushLog(`Podgląd: w Windows otwiera ${previewState.getProtectionState().localFilePath}`);
      return;
    }
    return tauriInvoke<void>('open_protection_file');
  },

  async openExternalUrl(url: string): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.pushLog(`Otwieranie strony: ${url}`);
      return;
    }
    return tauriInvoke<void>('open_external_url', { url });
  },

  async uninstallServer(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) return previewState.uninstallServer(serverId);
    return tauriInvoke<void>('uninstall_server', { serverId });
  },

  async fullUninstall(): Promise<void> {
    if (!isTauriRuntime()) return previewState.fullUninstall();
    return tauriInvoke<void>('full_uninstall');
  },

  async saveSettings(settings: LauncherSettings): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.saveSettings(settings);
      return;
    }
    return tauriInvoke<void>('save_settings', { settings });
  },

  async saveLocalProtection(rules: ProtectionRuleSet): Promise<ProtectionState> {
    if (!isTauriRuntime()) {
      return previewState.saveLocalProtection(rules);
    }
    return tauriInvoke<ProtectionState>('save_local_protection_rules', { rules });
  },

  async setLogDrawerOpen(open: boolean): Promise<void> {
    if (!isTauriRuntime()) return;
    return tauriInvoke<void>('set_log_drawer_open', { open });
  },

  async minimizeWindow(): Promise<void> {
    if (!isTauriRuntime()) return;
    const { getCurrentWindow } = await import('@tauri-apps/api/window');
    await getCurrentWindow().minimize();
  },

  async closeWindow(): Promise<void> {
    if (!isTauriRuntime()) return;
    const { getCurrentWindow } = await import('@tauri-apps/api/window');
    await getCurrentWindow().close();
  },
};
