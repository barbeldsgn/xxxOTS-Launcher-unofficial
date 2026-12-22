import {
  DEFAULT_LAUNCHER_SETTINGS,
  InitialLauncherPayload,
  LauncherSelfUpdateProgressPayload,
  LauncherSettings,
  LauncherUpdateInfo,
  LayoutTransitionDirection,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  StartupCheckResult,
  UpdateProgressPayload,
  formatBytes,
  getRunningBreakdown,
  normalizeProtectionPattern,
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
}

const DEFAULT_PROTECTION_RULES: ProtectionRuleSet = {
  version: 3,
  doNotModify: [
    'config.otml',
    'config.ini',
    'hotkeys/**',
    'characterdata/**',
    'minimap/**',
    '**/*.otmm',
    '**/*.otcm',
    '**/*lootlist*',
    'mods/xxxotsrc.lua',
    'mods/game_barbel/**',
    'data/images/clienticon.png',
  ],
  doNotDelete: [
    'mods/**',
    'screenshots/**',
    'protection_rules.local.json',
    'launcher_settings.json',
  ],
};

const STORAGE_SETTINGS_KEY = 'xxxots_win_launcher_settings_v1';
const STORAGE_PROTECTION_KEY = 'xxxots_win_launcher_protection_local_v2';
const STORAGE_PREVIEW_CLIENTS_KEY = 'xxxots_win_launcher_preview_clients_v1';
const STORAGE_PENDING_TRANSITION_KEY = 'xxxots_win_launcher_pending_transition_v1';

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
  runningCounts: RunningCounts = {
    long: 0,
    ultra: 0,
    longBreakdown: { modded: 0, clean: 0 },
    ultraBreakdown: { modded: 0, clean: 0 },
  };
  activeCancel = false;
  selfUpdateCancel = false;
  skippedLauncherVersion: string | null = null;
  pendingLayoutTransition: LayoutTransitionDirection | null = null;
  handlers: LauncherEventHandlers | null = null;

  constructor() {
    this.settings = this.loadSettings();
    this.pendingLayoutTransition = this.loadPendingTransition();
    this.localProtection = this.loadLocalProtection();
    this.clients = this.loadPreviewClients();
    this.states = {
      long: this.buildBaseState('long'),
      ultra: this.buildBaseState('ultra'),
    };
    this.pushLog('XXXOTS Native Windows Launcher v1.1.0 (TRYB PORTABLE • Podgląd interfejsu)');
  }

  private loadSettings(): LauncherSettings {
    try {
      const raw = localStorage.getItem(STORAGE_SETTINGS_KEY);
      if (raw) {
        const parsed = JSON.parse(raw) as Partial<LauncherSettings>;
        return {
          defaultServerId:
            parsed.defaultServerId === 'ultra' ? 'ultra' : DEFAULT_LAUNCHER_SETTINGS.defaultServerId,
          enableAnimations:
            typeof parsed.enableAnimations === 'boolean'
              ? parsed.enableAnimations
              : DEFAULT_LAUNCHER_SETTINGS.enableAnimations,
          reactivateOnClientsClosed:
            typeof parsed.reactivateOnClientsClosed === 'boolean'
              ? parsed.reactivateOnClientsClosed
              : DEFAULT_LAUNCHER_SETTINGS.reactivateOnClientsClosed,
          autoCloseOnPlay:
            typeof parsed.autoCloseOnPlay === 'boolean'
              ? parsed.autoCloseOnPlay
              : DEFAULT_LAUNCHER_SETTINGS.autoCloseOnPlay,
          relaunchOnClientsClosed:
            typeof parsed.relaunchOnClientsClosed === 'boolean'
              ? parsed.relaunchOnClientsClosed
              : DEFAULT_LAUNCHER_SETTINGS.relaunchOnClientsClosed,
          autoCheckLauncherUpdates:
            typeof parsed.autoCheckLauncherUpdates === 'boolean'
              ? parsed.autoCheckLauncherUpdates
              : DEFAULT_LAUNCHER_SETTINGS.autoCheckLauncherUpdates,
          singleServerMode:
            typeof parsed.singleServerMode === 'boolean'
              ? parsed.singleServerMode
              : DEFAULT_LAUNCHER_SETTINGS.singleServerMode,
        };
      }
    } catch {
      // fallback to defaults
    }
    return { ...DEFAULT_LAUNCHER_SETTINGS };
  }

  private loadPendingTransition(): LayoutTransitionDirection | null {
    try {
      const raw = localStorage.getItem(STORAGE_PENDING_TRANSITION_KEY);
      if (
        raw === 'toSingle' ||
        raw === 'toDual' ||
        raw === 'switchToUltra' ||
        raw === 'switchToLong'
      ) {
        return raw;
      }
    } catch {
      // ignore
    }
    return null;
  }

  private savePendingTransition(dir: LayoutTransitionDirection | null) {
    this.pendingLayoutTransition = dir;
    try {
      if (dir) {
        localStorage.setItem(STORAGE_PENDING_TRANSITION_KEY, dir);
      } else {
        localStorage.removeItem(STORAGE_PENDING_TRANSITION_KEY);
      }
    } catch {
      // ignore
    }
  }

  private loadLocalProtection(): ProtectionRuleSet {
    try {
      const raw = localStorage.getItem(STORAGE_PROTECTION_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        const existingMod = Array.isArray(parsed.doNotModify) ? parsed.doNotModify : [];
        const existingDel = Array.isArray(parsed.doNotDelete) ? parsed.doNotDelete : [];
        if ((parsed.version ?? 0) >= 3) {
          return {
            version: 3,
            doNotDelete: existingDel,
            doNotModify: existingMod,
          };
        }
        // Migrate v0/v1/v2 -> v3 by appending missing defaults without removing user rules
        const seenMod = new Set<string>();
        const mergedMod: string[] = [];
        for (const p of [...existingMod, ...DEFAULT_PROTECTION_RULES.doNotModify]) {
          const clean = normalizeProtectionPattern(String(p));
          const key = clean.toLowerCase();
          if (clean && !seenMod.has(key)) {
            seenMod.add(key);
            mergedMod.push(clean);
          }
        }
        const seenDel = new Set<string>();
        const mergedDel: string[] = [];
        for (const p of [...existingDel, ...DEFAULT_PROTECTION_RULES.doNotDelete]) {
          const clean = normalizeProtectionPattern(String(p));
          const key = clean.toLowerCase();
          if (clean && !seenMod.has(key) && !seenDel.has(key)) {
            seenDel.add(key);
            mergedDel.push(clean);
          }
        }
        const migrated: ProtectionRuleSet = {
          version: 3,
          doNotModify: mergedMod,
          doNotDelete: mergedDel,
        };
        localStorage.setItem(STORAGE_PROTECTION_KEY, JSON.stringify(migrated));
        return migrated;
      }
    } catch {
      // fallback
    }
    return {
      version: 3,
      doNotModify: [...DEFAULT_PROTECTION_RULES.doNotModify],
      doNotDelete: [...DEFAULT_PROTECTION_RULES.doNotDelete],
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
      onlinePlayers: null,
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

  private getPreviewPhase(): string | null {
    if (typeof window === 'undefined') return null;
    const params = new URLSearchParams(window.location.search);
    const phase = params.get('previewPhase');
    if (phase) return phase;
    const legacy = params.get('previewUpdate');
    if (legacy === '1') return 'update';
    if (legacy === 'readonly') return 'readonly';
    return null;
  }

  private buildPreviewUpdateInfo(canWrite: boolean): LauncherUpdateInfo {
    return {
      version: '1.2.0',
      currentVersion: '1.1.0',
      exeUrl:
        'https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/XXXOTS-Launcher.exe',
      exeSha256: '0'.repeat(64),
      patchFromSha256: '1'.repeat(64),
      patchUrl:
        'https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest/download/XXXOTS-Launcher.exe.zstpatch',
      patchSha256: '2'.repeat(64),
      willUseDelta: true,
      canWrite,
      downloadBytes: 3_640_000,
    };
  }

  getInitialPayload(): InitialLauncherPayload {
    const phase = this.getPreviewPhase();
    const isCelebration = phase === 'celebration';
    const isReadOnly = phase === 'readonly';
    const params =
      typeof window !== 'undefined' ? new URLSearchParams(window.location.search) : null;
    const previewSingle = params?.get('previewSingle');
    const previewServer = params?.get('previewServer');
    const previewTransition = params?.get('previewTransition');

    const effectiveSettings: LauncherSettings = {
      ...this.settings,
      ...(previewSingle === '1' ? { singleServerMode: true } : {}),
      ...(previewSingle === '0' ? { singleServerMode: false } : {}),
      ...(previewServer === 'ultra' || previewServer === 'long'
        ? { defaultServerId: previewServer }
        : {}),
    };
    const effectivePending: LayoutTransitionDirection | null =
      previewTransition === 'toSingle' ||
      previewTransition === 'toDual' ||
      previewTransition === 'switchToUltra' ||
      previewTransition === 'switchToLong'
        ? previewTransition
        : this.pendingLayoutTransition;

    return {
      launcherVersion: isCelebration ? '1.2.0' : '1.1.0',
      portableRoot: 'C:\\Games\\XXXOTS',
      isWritable: !isReadOnly,
      settings: effectiveSettings,
      states: {
        long: { ...this.states.long },
        ultra: { ...this.states.ultra },
      },
      runningCounts: {
        long: this.runningCounts.long,
        ultra: this.runningCounts.ultra,
        longBreakdown: { ...getRunningBreakdown(this.runningCounts, 'long') },
        ultraBreakdown: { ...getRunningBreakdown(this.runningCounts, 'ultra') },
      },
      protection: this.getProtectionState(),
      logs: [...this.logs],
      launchedFromGameExit: false,
      pendingCelebration: isCelebration
        ? { fromVersion: '1.1.0', toVersion: '1.2.0' }
        : null,
      skippedLauncherVersion: this.skippedLauncherVersion,
      pendingLayoutTransition: effectivePending,
    };
  }

  clearPendingLayoutTransition() {
    this.savePendingTransition(null);
  }

  async startupCheckLauncherUpdate(): Promise<StartupCheckResult> {
    const phase = this.getPreviewPhase();
    if (phase === 'checking') {
      await new Promise((r) => setTimeout(r, 60_000));
      return { status: 'ready', update: null, showFullscreen: false };
    }
    if (phase === 'offline') {
      await new Promise((r) => setTimeout(r, 180));
      return { status: 'offline', update: null, showFullscreen: false };
    }
    if (phase === 'update' || phase === 'updating' || phase === 'readonly') {
      await new Promise((r) => setTimeout(r, 120));
      const canWrite = phase !== 'readonly';
      const info = this.buildPreviewUpdateInfo(canWrite);
      this.pushLog(
        `[SelfUpdate] Dostępna aktualizacja launchera v${info.version} (lokalna: v${info.currentVersion}, tryb: delta .zstpatch, rozmiar: ${formatBytes(info.downloadBytes)}).`
      );
      return {
        status: 'update_available',
        update: info,
        showFullscreen: this.skippedLauncherVersion !== info.version,
      };
    }
    await new Promise((r) => setTimeout(r, 140));
    return { status: 'ready', update: null, showFullscreen: false };
  }

  async checkLauncherUpdate(): Promise<LauncherUpdateInfo | null> {
    if (!this.settings.autoCheckLauncherUpdates) {
      return null;
    }
    const phase = this.getPreviewPhase();
    if (phase === 'update' || phase === 'updating' || phase === 'readonly') {
      const canWrite = phase !== 'readonly';
      const info = this.buildPreviewUpdateInfo(canWrite);
      this.pushLog(
        `[SelfUpdate] Dostępna aktualizacja launchera v${info.version} (lokalna: v${info.currentVersion}, tryb: delta .zstpatch).`
      );
      return info;
    }
    return null;
  }

  skipLauncherUpdate(version: string) {
    this.skippedLauncherVersion = version;
    this.pushLog(`[SelfUpdate] Pominięto aktualizację launchera v${version}.`);
  }

  cancelLauncherUpdate() {
    this.selfUpdateCancel = true;
  }

  async applyLauncherUpdate(): Promise<void> {
    const phase = this.getPreviewPhase();
    if (phase === 'readonly') {
      const msg =
        'Brak praw zapisu w katalogu launchera — pobierz nową wersję ręcznie ze strony GitHub Releases.';
      this.handlers?.onSelfUpdateProgress?.({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'error',
        label: '',
        errorText: msg,
      });
      return;
    }

    this.selfUpdateCancel = false;
    const totalBytes = 3_640_000;
    const steps = 16;

    for (let i = 1; i <= steps; i++) {
      if (this.selfUpdateCancel) {
        this.skippedLauncherVersion = '1.2.0';
        this.pushLog('[SelfUpdate] Anulowano pobieranie aktualizacji launchera.');
        this.handlers?.onSelfUpdateProgress?.({
          isApplying: false,
          progressValue: 0,
          downloadedBytes: 0,
          totalBytes: 0,
          speedMBps: 0,
          stage: 'cancelled',
          label: '',
          errorText: null,
        });
        return;
      }
      const frac = i / steps;
      const done = Math.round(totalBytes * frac);
      this.handlers?.onSelfUpdateProgress?.({
        isApplying: true,
        progressValue: 0.05 + frac * 0.67,
        downloadedBytes: done,
        totalBytes,
        speedMBps: 14.8 + Math.sin(i * 0.6) * 2.4,
        stage: 'downloading',
        label: 'Pobieranie zmian...',
        errorText: null,
      });
      await new Promise((r) => setTimeout(r, 110));
    }

    if (this.selfUpdateCancel) {
      this.skippedLauncherVersion = '1.2.0';
      this.handlers?.onSelfUpdateProgress?.({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'cancelled',
        label: '',
        errorText: null,
      });
      return;
    }

    this.handlers?.onSelfUpdateProgress?.({
      isApplying: true,
      progressValue: 0.8,
      downloadedBytes: totalBytes,
      totalBytes,
      speedMBps: 0,
      stage: 'verifying',
      label: 'Weryfikacja SHA-256...',
      errorText: null,
    });
    await new Promise((r) => setTimeout(r, 420));

    if (this.selfUpdateCancel) {
      this.skippedLauncherVersion = '1.2.0';
      this.handlers?.onSelfUpdateProgress?.({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'cancelled',
        label: '',
        errorText: null,
      });
      return;
    }

    this.handlers?.onSelfUpdateProgress?.({
      isApplying: true,
      progressValue: 0.92,
      downloadedBytes: totalBytes,
      totalBytes,
      speedMBps: 0,
      stage: 'installing',
      label: 'Instalowanie...',
      errorText: null,
    });
    await new Promise((r) => setTimeout(r, 420));

    this.handlers?.onSelfUpdateProgress?.({
      isApplying: true,
      progressValue: 1,
      downloadedBytes: totalBytes,
      totalBytes,
      speedMBps: 0,
      stage: 'restarting',
      label: 'Restartowanie...',
      errorText: null,
    });
    await new Promise((r) => setTimeout(r, 500));

    this.pushLog(
      'Podgląd [SelfUpdate]: w wersji .exe weryfikuje SHA-256, podmienia XXXOTS-Launcher.exe i restartuje aplikację.'
    );
    this.handlers?.onSelfUpdateProgress?.({
      isApplying: false,
      progressValue: 1,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      stage: 'done',
      label: '',
      errorText: null,
    });
  }

  clearLogs() {
    this.logs = [];
  }

  private async refreshPreviewOnlineCounts() {
    const params =
      typeof window !== 'undefined' ? new URLSearchParams(window.location.search) : null;
    const override = params?.get('previewOnline');

    let longCount: number | null = null;
    let ultraCount: number | null = null;

    if (override === '0') {
      longCount = 0;
      ultraCount = 0;
    } else if (override === 'null' || override === 'err') {
      longCount = null;
      ultraCount = null;
    } else {
      try {
        const ctrl = new AbortController();
        const timer = setTimeout(() => ctrl.abort(), 4500);
        const resp = await fetch(`/api/online-status?_t=${Date.now()}`, {
          cache: 'no-store',
          signal: ctrl.signal,
        });
        clearTimeout(timer);
        if (resp.ok) {
          const json = (await resp.json()) as { long?: number | null; ultra?: number | null };
          longCount = typeof json.long === 'number' && Number.isFinite(json.long) ? json.long : null;
          ultraCount =
            typeof json.ultra === 'number' && Number.isFinite(json.ultra) ? json.ultra : null;
        }
      } catch {
        longCount = null;
        ultraCount = null;
      }
    }

    const pairs: Array<[ServerId, number | null]> = [
      ['long', longCount],
      ['ultra', ultraCount],
    ];
    for (const [id, count] of pairs) {
      this.states[id] = { ...this.states[id], onlinePlayers: count };
      this.handlers?.onStateUpdate(id, { ...this.states[id] });
    }
  }

  async refreshAll() {
    for (const prof of SERVER_PROFILES) {
      this.states[prof.id] = { ...this.states[prof.id], isChecking: true, errorText: null };
      this.handlers?.onStateUpdate(prof.id, { ...this.states[prof.id] });
    }

    // Fetch live online players asynchronously in parallel
    void this.refreshPreviewOnlineCounts();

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

        await new Promise((r) => setTimeout(r, 420));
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
          onlinePlayers: this.states[prof.id].onlinePlayers,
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
      this.localProtection.doNotModify.length + this.localProtection.doNotDelete.length;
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

  launchClient(serverId: ServerId, cleanMode = false) {
    const prof = SERVER_PROFILES.find((p) => p.id === serverId)!;
    const exe = this.states[serverId].executableName;
    const modeLabel = cleanMode ? 'clean / PPM' : 'normal / LPM';
    const curLong = { ...getRunningBreakdown(this.runningCounts, 'long') };
    const curUltra = { ...getRunningBreakdown(this.runningCounts, 'ultra') };
    const target = serverId === 'ultra' ? curUltra : curLong;
    if (cleanMode) {
      target.clean += 1;
    } else {
      target.modded += 1;
    }
    this.runningCounts = {
      long: curLong.modded + curLong.clean,
      ultra: curUltra.modded + curUltra.clean,
      longBreakdown: curLong,
      ultraBreakdown: curUltra,
    };
    this.handlers?.onRunningCounts({
      long: this.runningCounts.long,
      ultra: this.runningCounts.ultra,
      longBreakdown: { ...curLong },
      ultraBreakdown: { ...curUltra },
    });
    this.pushLog(
      `Uruchomiono ${prof.title} (${exe}) [tryb: ${modeLabel}] — aktywne okna MC: ${this.runningCounts[serverId]}.`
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
      const nextLong = { ...getRunningBreakdown(this.runningCounts, 'long') };
      const nextUltra = { ...getRunningBreakdown(this.runningCounts, 'ultra') };
      const bucket = serverId === 'ultra' ? nextUltra : nextLong;
      if (cleanMode && bucket.clean > 0) {
        bucket.clean -= 1;
      } else if (!cleanMode && bucket.modded > 0) {
        bucket.modded -= 1;
      } else {
        return;
      }
      this.runningCounts = {
        long: nextLong.modded + nextLong.clean,
        ultra: nextUltra.modded + nextUltra.clean,
        longBreakdown: nextLong,
        ultraBreakdown: nextUltra,
      };
      this.handlers?.onRunningCounts({
        long: this.runningCounts.long,
        ultra: this.runningCounts.ultra,
        longBreakdown: { ...nextLong },
        ultraBreakdown: { ...nextUltra },
      });
      this.pushLog(
        `Zamknięto okno klienta ${prof.title} [${modeLabel}] (pozostało: ${this.runningCounts[serverId]}).`
      );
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
    const prevSingle = this.settings.singleServerMode;
    const prevDefault = this.settings.defaultServerId;
    this.settings = { ...next };
    try {
      localStorage.setItem(STORAGE_SETTINGS_KEY, JSON.stringify(this.settings));
    } catch {
      // ignore
    }
    if (prevSingle !== next.singleServerMode) {
      this.savePendingTransition(next.singleServerMode ? 'toSingle' : 'toDual');
    } else if (next.singleServerMode && prevDefault !== next.defaultServerId) {
      this.savePendingTransition(
        next.defaultServerId === 'ultra' ? 'switchToUltra' : 'switchToLong'
      );
    }
    this.pushLog(
      `Zapisano ustawienia (def=${next.defaultServerId}, single=${next.singleServerMode ? 'ON' : 'OFF'}, anim=${next.enableAnimations ? 'ON' : 'OFF'}, reactivate=${next.reactivateOnClientsClosed ? 'ON' : 'OFF'}, autoClose=${next.autoCloseOnPlay ? 'ON' : 'OFF'}, relaunch=${next.relaunchOnClientsClosed ? 'ON' : 'OFF'}, autoUpd=${next.autoCheckLauncherUpdates ? 'ON' : 'OFF'})`
    );
  }

  saveLocalProtection(rules: ProtectionRuleSet): ProtectionState {
    this.localProtection = {
      version: 3,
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

  async clearPendingLayoutTransition(): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.clearPendingLayoutTransition();
      return;
    }
    return tauriInvoke<void>('clear_pending_layout_transition');
  },

  async startupCheckLauncherUpdate(): Promise<StartupCheckResult> {
    if (!isTauriRuntime()) return previewState.startupCheckLauncherUpdate();
    return tauriInvoke<StartupCheckResult>('startup_check_launcher_update');
  },

  async checkLauncherUpdate(): Promise<LauncherUpdateInfo | null> {
    if (!isTauriRuntime()) return previewState.checkLauncherUpdate();
    return tauriInvoke<LauncherUpdateInfo | null>('check_launcher_update');
  },

  async skipLauncherUpdate(version: string): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.skipLauncherUpdate(version);
      return;
    }
    return tauriInvoke<void>('skip_launcher_update', { version });
  },

  async cancelLauncherUpdate(): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.cancelLauncherUpdate();
      return;
    }
    return tauriInvoke<void>('cancel_launcher_update');
  },

  async applyLauncherUpdate(): Promise<void> {
    if (!isTauriRuntime()) return previewState.applyLauncherUpdate();
    return tauriInvoke<void>('apply_launcher_update');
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

  async launchClient(serverId: ServerId, cleanMode = false): Promise<void> {
    if (!isTauriRuntime()) {
      previewState.launchClient(serverId, cleanMode);
      return;
    }
    return tauriInvoke<void>('launch_client', { serverId, cleanMode });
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

  async pickProtectionPath(serverId: ServerId, pickFolder: boolean): Promise<string | null> {
    if (!isTauriRuntime()) {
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
