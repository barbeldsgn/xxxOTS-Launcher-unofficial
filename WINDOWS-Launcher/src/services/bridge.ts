import {
  BARBEL_MODS_CHANGELOG_RAW_URL,
  ChangelogSource,
  DisableBarbelModsResult,
  InitialLauncherPayload,
  LAUNCHER_CHANGELOG_RAW_URL,
  LauncherSelfUpdateProgressPayload,
  LauncherSettings,
  LauncherUpdateInfo,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RemovalConfirmationRequest,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  StartupCheckResult,
  UpdateProgressPayload,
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
  onSelfUpdateProgress?: (payload: LauncherSelfUpdateProgressPayload) => void;
  onRunningCounts: (counts: RunningCounts) => void;
  onLog: (line: LogLine) => void;
  onCompleted: (serverId: ServerId) => void;
  onConfirmRemovals?: (request: RemovalConfirmationRequest) => void;
}

type PreviewState = typeof import('./previewBridge').previewState;
let previewPromise: Promise<PreviewState> | null = null;

function loadPreview(): Promise<PreviewState> {
  if (!import.meta.env.DEV) {
    return Promise.reject(
      new Error('Podgląd interfejsu działa tylko w trybie deweloperskim (npm run dev).')
    );
  }
  // Jedna wspólna obietnica zachowuje kolejność wywołań (ważne dla subskrypcji zdarzeń).
  previewPromise ??= import('./previewBridge').then((m) => m.previewState);
  return previewPromise;
}

export async function subscribeLauncherEvents(handlers: LauncherEventHandlers): Promise<() => void> {
  if (!isTauriRuntime()) {
    const previewState = await loadPreview();
    previewState.handlers = handlers;
    return () => {
      if (previewState.handlers === handlers) previewState.handlers = null;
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
    listen<LauncherSelfUpdateProgressPayload>('launcher:self-update-progress', (e) => {
      handlers.onSelfUpdateProgress?.(e.payload);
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
    listen<RemovalConfirmationRequest>('launcher:confirm-removals', (e) => {
      handlers.onConfirmRemovals?.(e.payload);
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
    if (!isTauriRuntime()) return (await loadPreview()).getInitialPayload();
    return tauriInvoke<InitialLauncherPayload>('get_initial_state');
  },

  async clearPendingLayoutTransition(): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.clearPendingLayoutTransition();
      return;
    }
    return tauriInvoke<void>('clear_pending_layout_transition');
  },

  async startupCheckLauncherUpdate(): Promise<StartupCheckResult> {
    if (!isTauriRuntime()) return (await loadPreview()).startupCheckLauncherUpdate();
    return tauriInvoke<StartupCheckResult>('startup_check_launcher_update');
  },

  async checkLauncherUpdate(): Promise<LauncherUpdateInfo | null> {
    if (!isTauriRuntime()) return (await loadPreview()).checkLauncherUpdate();
    return tauriInvoke<LauncherUpdateInfo | null>('check_launcher_update');
  },

  async skipLauncherUpdate(version: string): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.skipLauncherUpdate(version);
      return;
    }
    return tauriInvoke<void>('skip_launcher_update', { version });
  },

  async cancelLauncherUpdate(): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.cancelLauncherUpdate();
      return;
    }
    return tauriInvoke<void>('cancel_launcher_update');
  },

  async applyLauncherUpdate(): Promise<void> {
    if (!isTauriRuntime()) return (await loadPreview()).applyLauncherUpdate();
    return tauriInvoke<void>('apply_launcher_update');
  },

  async refreshAll(): Promise<void> {
    if (!isTauriRuntime()) return (await loadPreview()).refreshAll();
    return tauriInvoke<void>('refresh_all');
  },

  async startUpdate(serverId: ServerId, confirmedRemovals = 0): Promise<void> {
    if (!isTauriRuntime()) return (await loadPreview()).startUpdate(serverId);
    return tauriInvoke<void>('start_update', { serverId, confirmedRemovals });
  },

  async repairExecutable(serverId: ServerId, confirmedRemovals = 0): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
      previewState.pushLog(`Napraw .exe: weryfikacja SHA-256 i naprawa plików dla ${prof.title}...`);
      return previewState.startUpdate(serverId);
    }
    return tauriInvoke<void>('repair_executable', { serverId, confirmedRemovals });
  },

  async cancelUpdate(): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.cancelUpdate();
      return;
    }
    return tauriInvoke<void>('cancel_update');
  },

  async launchClient(serverId: ServerId, cleanMode = false): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.launchClient(serverId, cleanMode);
      return;
    }
    return tauriInvoke<void>('launch_client', { serverId, cleanMode });
  },

  async openServerFolder(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      const folder = previewState.states[serverId].folderName;
      previewState.pushLog(`Podgląd: w Windows otwiera Eksplorator dla ${previewState.getProtectionState().portableRoot}\\${folder}`);
      return;
    }
    return tauriInvoke<void>('open_server_folder', { serverId });
  },

  async openProtectionFile(): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.pushLog(`Podgląd: w Windows otwiera ${previewState.getProtectionState().localFilePath}`);
      return;
    }
    return tauriInvoke<void>('open_protection_file');
  },

  async openExternalUrl(url: string): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.pushLog(`Otwieranie strony: ${url}`);
      return;
    }
    return tauriInvoke<void>('open_external_url', { url });
  },

  async fetchChangelog(source: ChangelogSource): Promise<string> {
    if (isTauriRuntime()) {
      return tauriInvoke<string>('fetch_changelog', { source });
    }
    const maxBytes = 512 * 1024;
    const directUrl =
      source === 'barbelMods' ? BARBEL_MODS_CHANGELOG_RAW_URL : LAUNCHER_CHANGELOG_RAW_URL;
    const candidates = [
      `/api/changelog?source=${encodeURIComponent(source)}&_t=${Date.now()}`,
      directUrl,
    ];
    let lastError: Error | null = null;
    for (const url of candidates) {
      const ctrl = new AbortController();
      const timer = window.setTimeout(() => ctrl.abort(), 8000);
      try {
        const resp = await fetch(url, { cache: 'no-store', signal: ctrl.signal });
        if (!resp.ok) {
          lastError = new Error(`Serwer zwrócił kod HTTP ${resp.status}.`);
          continue;
        }
        const contentType = (resp.headers.get('content-type') || '').toLowerCase();
        if (contentType.includes('text/html')) {
          lastError = new Error('Otrzymano odpowiedź HTML zamiast pliku Markdown.');
          continue;
        }
        const text = await resp.text();
        const trimmedStart = text.trimStart().toLowerCase();
        if (trimmedStart.startsWith('<!doctype html') || trimmedStart.startsWith('<html')) {
          lastError = new Error('Otrzymano stronę HTML zamiast pliku Markdown.');
          continue;
        }
        if (new TextEncoder().encode(text).length > maxBytes) {
          throw new Error('Plik listy zmian przekracza dozwolony limit rozmiaru.');
        }
        return text;
      } catch (err) {
        lastError = err instanceof Error ? err : new Error(String(err));
      } finally {
        window.clearTimeout(timer);
      }
    }
    throw lastError ?? new Error('Nie udało się pobrać listy zmian.');
  },

  async uninstallServer(serverId: ServerId): Promise<void> {
    if (!isTauriRuntime()) return (await loadPreview()).uninstallServer(serverId);
    return tauriInvoke<void>('uninstall_server', { serverId });
  },

  async fullUninstall(): Promise<void> {
    if (!isTauriRuntime()) return (await loadPreview()).fullUninstall();
    return tauriInvoke<void>('full_uninstall');
  },

  async saveSettings(settings: LauncherSettings): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.saveSettings(settings);
      return;
    }
    return tauriInvoke<void>('save_settings', { settings });
  },

  async hasBarbelModsLeftovers(
    serverIds: ServerId[],
    checkSharedRules: boolean
  ): Promise<boolean> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      return previewState.hasBarbelModsLeftovers(serverIds, checkSharedRules);
    }
    return tauriInvoke<boolean>('has_barbel_mods_leftovers', {
      serverIds,
      checkSharedRules,
    });
  },

  async disableBarbelModsAndCleanup(
    serverIds: ServerId[],
    removeFiles: boolean
  ): Promise<DisableBarbelModsResult> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      return previewState.disableBarbelModsAndCleanup(serverIds, removeFiles);
    }
    return tauriInvoke<DisableBarbelModsResult>('disable_barbel_mods_and_cleanup', {
      serverIds,
      removeFiles,
    });
  },

  /** Czyta reguły ochrony prosto z dysku (plik można edytować także poza launcherem). */
  async getProtectionState(): Promise<ProtectionState> {
    if (!isTauriRuntime()) return (await loadPreview()).getProtectionState();
    return tauriInvoke<ProtectionState>('get_protection_state');
  },

  async saveLocalProtection(rules: ProtectionRuleSet): Promise<ProtectionState> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      return previewState.saveLocalProtection(rules);
    }
    return tauriInvoke<ProtectionState>('save_local_protection_rules', { rules });
  },

  async pickProtectionPath(serverId: ServerId, pickFolder: boolean): Promise<string | null> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      const sample = pickFolder ? 'mods/moj_mod/**' : 'data/images/custom.png';
      previewState.pushLog(
        `Podgląd: w Windows otwiera okno wyboru ${pickFolder ? 'folderu' : 'pliku'} w folderze launchera (przykład: ${sample}).`
      );
      return sample;
    }
    return tauriInvoke<string | null>('pick_protection_path', { serverId, pickFolder });
  },

  async clearLogs(): Promise<void> {
    if (!isTauriRuntime()) {
      const previewState = await loadPreview();
      previewState.clearLogs();
      return;
    }
    return tauriInvoke<void>('clear_logs');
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
