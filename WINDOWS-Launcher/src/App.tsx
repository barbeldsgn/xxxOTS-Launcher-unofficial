import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowDownCircle,
  ChevronLeft,
  FolderOpen,
  Minus,
  Package,
  RefreshCw,
  RotateCcw,
  Settings,
  Trash2,
  X,
} from 'lucide-react';
import {
  BARBEL_MODS_CHANGELOG_WEB_URL,
  ChangelogSource,
  DEFAULT_LAUNCHER_SETTINGS,
  EMPTY_RUNNING_COUNTS,
  LAUNCHER_CHANGELOG_WEB_URL,
  LAUNCHER_RELEASES_URL,
  LauncherSelfUpdateProgressPayload,
  LauncherSettings,
  LauncherUpdateInfo,
  LayoutTransitionDirection,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RemovalConfirmationRequest,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  StartupPhase,
  UpdateProgressPayload,
  getRunningBreakdown,
  isBarbelModsEnabledForServer,
  normalizeProtectionPattern,
  protectionEqual,
  settingsEqual,
} from './types/launcher';
import { isTauriRuntime, launcherApi, subscribeLauncherEvents } from './services/bridge';
import {
  CURRENT_PROTECTION_RULES_VERSION,
  canStartUpdateForServer,
  formatBarbelModsServerList,
  getBarbelModsToggleChanges,
  mergeMonotonicProgress,
  mergeProtectionRules,
  resolveLauncherStatusDisplay,
  shouldRemoveSharedBarbelModsProtection,
} from './utils/barbelMods';
import {
  ChangelogModalRequest,
  getCachedChangelogRaw,
  invalidateChangelogCache,
  parseChangelogSection,
  setCachedChangelogRaw,
} from './utils/changelogParser';
import { ServerTile } from './components/ServerTile';
import { MainActionButton } from './components/MainActionButton';
import { SingleServerView } from './components/SingleServerView';
import { LayoutTransitionFX, SingleSwitchFX } from './components/LayoutTransitionFX';
import { InlineSettingsView } from './components/InlineSettingsView';
import { SelfUpdateOverlay } from './components/SelfUpdateOverlay';
import { ChangelogLoadState, ChangelogModal } from './components/ChangelogModal';
import { ConfirmModal } from './components/ConfirmModal';

const EMPTY_SERVER_STATE = (id: ServerId): ServerRuntimeState => {
  const prof = SERVER_PROFILES.find((p) => p.id === id)!;
  return {
    localVersion: 'brak',
    lastUpdatedText: '—',
    remoteVersion: null,
    remoteSizeMb: null,
    executableName: prof.defaultExecutable,
    folderName: prof.defaultFolderName,
    hasClientFiles: false,
    hasExecutable: false,
    deltaFilesCount: 0,
    deltaDownloadBytes: 0,
    officialDeltaFilesCount: 0,
    officialDeltaDownloadBytes: 0,
    barbelModsDeltaFilesCount: 0,
    barbelModsDeltaDownloadBytes: 0,
    barbelModsStaleCount: 0,
    barbelModsInstalledVersion: null,
    barbelModsLastUpdatedText: '—',
    barbelModsHasFiles: false,
    barbelModsRemoteVersion: null,
    barbelModsWikiDate: null,
    barbelModsError: null,
    isChecking: true,
    errorText: null,
    needsUpdate: true,
    onlinePlayers: null,
  };
};

const EMPTY_PROTECTION_STATE: ProtectionState = {
  defaults: { doNotDelete: [], doNotModify: [] },
  local: { doNotDelete: [], doNotModify: [] },
  localFilePath: 'protection_rules.local.json',
  portableRoot: '',
};

export default function App() {
  const inTauri = isTauriRuntime();

  const [selectedId, setSelectedId] = useState<ServerId>('long');
  const [settingsThemeId, setSettingsThemeId] = useState<ServerId>('long');
  const [settings, setSettings] = useState<LauncherSettings>(DEFAULT_LAUNCHER_SETTINGS);
  const [settingsDraft, setSettingsDraft] = useState<LauncherSettings>(DEFAULT_LAUNCHER_SETTINGS);

  const [protectionMeta, setProtectionMeta] = useState<ProtectionState>(EMPTY_PROTECTION_STATE);
  const [protectionDraft, setProtectionDraft] = useState<ProtectionRuleSet>({
    doNotDelete: [],
    doNotModify: [],
  });

  const [states, setStates] = useState<Record<ServerId, ServerRuntimeState>>({
    long: EMPTY_SERVER_STATE('long'),
    ultra: EMPTY_SERVER_STATE('ultra'),
  });
  const [runningCounts, setRunningCounts] = useState<RunningCounts>(EMPTY_RUNNING_COUNTS);
  const [progress, setProgress] = useState<UpdateProgressPayload>({
    serverId: 'long',
    isBusy: false,
    progressValue: 0,
    downloadedBytes: 0,
    totalBytes: 0,
    speedMBps: 0,
    label: '',
  });
  const [recentlyCompletedId, setRecentlyCompletedId] = useState<ServerId | null>(null);
  const [showSettings, setShowSettings] = useState(false);
  const [logs, setLogs] = useState<LogLine[]>([]);

  const [launcherVersion, setLauncherVersion] = useState<string>(__APP_VERSION__);
  const [isWritable, setIsWritable] = useState<boolean>(true);
  const [startupPhase, setStartupPhase] = useState<StartupPhase>('checking');
  const [celebrationVersion, setCelebrationVersion] = useState<string>('');
  const [isRetryingOffline, setIsRetryingOffline] = useState<boolean>(false);
  const [launcherUpdate, setLauncherUpdate] = useState<LauncherUpdateInfo | null>(null);
  const [skippedLauncherVersion, setSkippedLauncherVersion] = useState<string | null>(null);
  const [selfUpdateProgress, setSelfUpdateProgress] = useState<LauncherSelfUpdateProgressPayload>({
    isApplying: false,
    progressValue: 0,
    downloadedBytes: 0,
    totalBytes: 0,
    speedMBps: 0,
    stage: 'idle',
    label: '',
    errorText: null,
  });

  const [showUninstallModal, setShowUninstallModal] = useState(false);
  const [showFullUninstallModal, setShowFullUninstallModal] = useState(false);
  const [removalRequest, setRemovalRequest] = useState<RemovalConfirmationRequest | null>(null);
  const [actionNotice, setActionNotice] = useState<string | null>(null);
  const [showDiscardModal, setShowDiscardModal] = useState(false);
  const [showRestoreProtectionModal, setShowRestoreProtectionModal] = useState(false);
  const [changelogRequest, setChangelogRequest] = useState<ChangelogModalRequest | null>(null);
  const [changelogLoadState, setChangelogLoadState] = useState<ChangelogLoadState>({
    status: 'loading',
  });
  const [pendingBarbelModsDisableServers, setPendingBarbelModsDisableServers] = useState<
    ServerId[]
  >([]);
  const [isApplyingBarbelModsCleanup, setIsApplyingBarbelModsCleanup] = useState(false);
  const [saveAckToken, setSaveAckToken] = useState(0);
  const [actionError, setActionError] = useState<string | null>(null);
  const showBarbelModsCleanupModal = pendingBarbelModsDisableServers.length > 0;

  const [renderedSingleMode, setRenderedSingleMode] = useState<boolean>(false);
  const [renderedSingleServerId, setRenderedSingleServerId] = useState<ServerId>('long');
  const [layoutTransition, setLayoutTransition] = useState<{
    direction: LayoutTransitionDirection;
    hiddenServerId: ServerId;
    phase: 'dissolving' | 'entering';
  } | null>(null);

  const mountedRef = useRef(true);
  const protectionMetaRef = useRef<ProtectionState>(EMPTY_PROTECTION_STATE);
  const protectionSyncGenRef = useRef(0);
  const continueOfflineRef = useRef(false);
  const anyOperationBusyRef = useRef(false);
  const settingsRef = useRef<LauncherSettings>(DEFAULT_LAUNCHER_SETTINGS);
  const hasStartedInitialRefreshRef = useRef(false);
  const celebrationTimerRef = useRef<number | null>(null);
  const actionErrorTimerRef = useRef<number | null>(null);
  const startupCheckInFlightRef = useRef(false);
  const changelogGenRef = useRef(0);
  const pendingInSessionTransitionRef = useRef<LayoutTransitionDirection | null>(null);
  const startupPendingTransitionRef = useRef<{
    direction: LayoutTransitionDirection;
    targetServerId: ServerId;
    enableAnim: boolean;
  } | null>(null);
  const layoutTimersRef = useRef<number[]>([]);

  const clearLayoutTimers = useCallback(() => {
    for (const id of layoutTimersRef.current) {
      window.clearTimeout(id);
    }
    layoutTimersRef.current = [];
  }, []);

  const triggerLayoutTransition = useCallback(
    (direction: LayoutTransitionDirection, targetServerId: ServerId, enableAnim: boolean) => {
      clearLayoutTimers();
      pendingInSessionTransitionRef.current = null;
      launcherApi.clearPendingLayoutTransition().catch(() => {});

      const hiddenServerId: ServerId = targetServerId === 'long' ? 'ultra' : 'long';

      if (!enableAnim) {
        setLayoutTransition(null);
        setRenderedSingleServerId(targetServerId);
        setRenderedSingleMode(
          direction === 'toSingle' ||
            direction === 'switchToUltra' ||
            direction === 'switchToLong'
        );
        return;
      }

      if (direction === 'toSingle') {
        setRenderedSingleMode(false);
        setLayoutTransition({ direction: 'toSingle', hiddenServerId, phase: 'dissolving' });

        const t1 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setRenderedSingleServerId(targetServerId);
          setRenderedSingleMode(true);
          setLayoutTransition({ direction: 'toSingle', hiddenServerId, phase: 'entering' });
        }, 360);

        const t2 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setLayoutTransition(null);
        }, 1160);

        layoutTimersRef.current.push(t1, t2);
      } else if (direction === 'switchToUltra' || direction === 'switchToLong') {
        const nextServerId: ServerId = direction === 'switchToUltra' ? 'ultra' : 'long';
        const prevServerId: ServerId = nextServerId === 'ultra' ? 'long' : 'ultra';
        setRenderedSingleMode(true);
        setRenderedSingleServerId(prevServerId);
        setLayoutTransition({
          direction,
          hiddenServerId: prevServerId,
          phase: 'dissolving',
        });

        const t1 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setRenderedSingleServerId(nextServerId);
          setLayoutTransition({
            direction,
            hiddenServerId: prevServerId,
            phase: 'entering',
          });
        }, 330);

        const t2 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setLayoutTransition(null);
        }, 1020);

        layoutTimersRef.current.push(t1, t2);
      } else {
        setRenderedSingleMode(true);
        setLayoutTransition({ direction: 'toDual', hiddenServerId, phase: 'dissolving' });

        const t1 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setRenderedSingleMode(false);
          setLayoutTransition({ direction: 'toDual', hiddenServerId, phase: 'entering' });
        }, 340);

        const t2 = window.setTimeout(() => {
          if (!mountedRef.current) return;
          setLayoutTransition(null);
        }, 1140);

        layoutTimersRef.current.push(t1, t2);
      }
    },
    [clearLayoutTimers]
  );

  const clearActionError = useCallback(() => {
    if (actionErrorTimerRef.current !== null) {
      window.clearTimeout(actionErrorTimerRef.current);
      actionErrorTimerRef.current = null;
    }
    setActionError(null);
  }, []);

  const reportActionError = useCallback((err: unknown, fallback: string) => {
    if (!mountedRef.current) return;
    const raw =
      typeof err === 'string'
        ? err
        : err instanceof Error
          ? err.message
          : typeof err === 'object' && err !== null && 'message' in err
            ? String((err as { message?: unknown }).message ?? '')
            : '';
    const msg = raw.trim() || fallback;
    setActionError(msg);
    if (actionErrorTimerRef.current !== null) {
      window.clearTimeout(actionErrorTimerRef.current);
    }
    actionErrorTimerRef.current = window.setTimeout(() => {
      actionErrorTimerRef.current = null;
      if (mountedRef.current) {
        setActionError(null);
      }
    }, 6500);
  }, []);

  const runSafeAction = useCallback(
    (action: Promise<unknown>, fallback: string) => {
      action.catch((err) => reportActionError(err, fallback));
    },
    [reportActionError]
  );

  const triggerInitialServerRefresh = useCallback(() => {
    if (hasStartedInitialRefreshRef.current) return;
    hasStartedInitialRefreshRef.current = true;
    launcherApi.refreshAll().catch((err) => {
      reportActionError(err, 'Nie udało się odświeżyć statusu serwerów.');
    });
  }, [reportActionError]);

  const startLauncherSelfUpdate = useCallback(async (updateInfo?: LauncherUpdateInfo | null) => {
    setStartupPhase('updating');
    setSelfUpdateProgress({
      isApplying: true,
      progressValue: 0.02,
      downloadedBytes: 0,
      totalBytes: updateInfo?.downloadBytes ?? 0,
      speedMBps: 0,
      stage: 'downloading',
      label: 'Pobieranie zmian...',
      errorText: null,
    });
    try {
      await launcherApi.applyLauncherUpdate();
    } catch (err) {
      if (!mountedRef.current) return;
      const msg =
        typeof err === 'string'
          ? err
          : (err as Error)?.message || 'Nie udało się rozpocząć aktualizacji launchera.';
      setSelfUpdateProgress({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'error',
        label: '',
        errorText: msg,
      });
      setStartupPhase('updateAvailable');
    }
  }, []);

  const runLauncherUpdateCheck = useCallback(
    async (enabled: boolean, showOverlayIfAvailable = false) => {
      if (!enabled) {
        setLauncherUpdate(null);
        return;
      }
      try {
        const info = await launcherApi.checkLauncherUpdate();
        if (mountedRef.current) {
          setLauncherUpdate(info);
          if (showOverlayIfAvailable && info && !anyOperationBusyRef.current) {
            setShowSettings(false);
            setSelfUpdateProgress((prev) => ({ ...prev, errorText: null }));
            if (
              settingsRef.current.autoInstallLauncherUpdates &&
              info.canWrite &&
              !info.installFailedBefore
            ) {
              void startLauncherSelfUpdate(info);
            } else {
              setStartupPhase('updateAvailable');
            }
          }
        }
      } catch {
        // Errors are logged by backend; keep main UI uninterrupted
      }
    },
    [startLauncherSelfUpdate]
  );

  const runStartupCheck = useCallback(
    async (isRetry: boolean) => {
      if (startupCheckInFlightRef.current) return;
      startupCheckInFlightRef.current = true;
      if (isRetry) {
        setIsRetryingOffline(true);
      } else {
        setStartupPhase('checking');
      }
      try {
        const res = await launcherApi.startupCheckLauncherUpdate();
        if (!mountedRef.current || continueOfflineRef.current) return;
        if (res.status === 'offline') {
          setStartupPhase('offline');
        } else if (res.status === 'update_available' && res.update) {
          setLauncherUpdate(res.update);
          if (res.showFullscreen) {
            const previewPhase =
              typeof window !== 'undefined'
                ? new URLSearchParams(window.location.search).get('previewPhase')
                : null;
            const shouldAutoInstall =
              res.update.canWrite &&
              !res.update.installFailedBefore &&
              (previewPhase === 'updating' ||
                (settingsRef.current.autoCheckLauncherUpdates &&
                  settingsRef.current.autoInstallLauncherUpdates));
            if (shouldAutoInstall) {
              void startLauncherSelfUpdate(res.update);
            } else {
              if (res.update.installFailedBefore) {
                setSelfUpdateProgress((prev) => ({
                  ...prev,
                  isApplying: false,
                  stage: 'error',
                  errorText: `Poprzednia instalacja v${res.update?.version} się nie powiodła (plik mógł zablokować np. antywirus). Spróbuj ponownie lub pobierz launcher ręcznie.`,
                }));
              }
              setStartupPhase('updateAvailable');
            }
          } else {
            setStartupPhase('ready');
            triggerInitialServerRefresh();
          }
        } else {
          setLauncherUpdate(null);
          if (settingsRef.current.autoCheckLauncherUpdates) {
            setSkippedLauncherVersion(null);
          }
          setStartupPhase('ready');
          triggerInitialServerRefresh();
        }
      } catch {
        if (!mountedRef.current || continueOfflineRef.current) return;
        setStartupPhase('offline');
      } finally {
        startupCheckInFlightRef.current = false;
        if (mountedRef.current) {
          setIsRetryingOffline(false);
        }
      }
    },
    [startLauncherSelfUpdate, triggerInitialServerRefresh]
  );

  const handleContinueOffline = useCallback(() => {
    continueOfflineRef.current = true;
    setStartupPhase('ready');
    triggerInitialServerRefresh();
  }, [triggerInitialServerRefresh]);

  useEffect(() => {
    mountedRef.current = true;
    let cancelled = false;
    let unlisten: (() => void) | null = null;

    (async () => {
      const dispose = await subscribeLauncherEvents({
        onStateUpdate: (serverId, nextState) => {
          if (cancelled || !mountedRef.current) return;
          setStates((prev) => ({ ...prev, [serverId]: nextState }));
        },
        onProgress: (payload) => {
          if (cancelled || !mountedRef.current) return;
          setProgress((prev) => mergeMonotonicProgress(prev, payload));
        },
        onSelfUpdateProgress: (payload) => {
          if (cancelled || !mountedRef.current) return;
          setSelfUpdateProgress(payload);
          if (payload.stage === 'cancelled') {
            setLauncherUpdate((cur) => {
              if (cur) setSkippedLauncherVersion(cur.version);
              return cur;
            });
            setStartupPhase('ready');
            triggerInitialServerRefresh();
          } else if (payload.stage === 'done') {
            setLauncherUpdate(null);
            setSkippedLauncherVersion(null);
            setStartupPhase('ready');
            triggerInitialServerRefresh();
          } else if (payload.stage === 'error') {
            setStartupPhase('updateAvailable');
          } else if (payload.isApplying) {
            setStartupPhase('updating');
          }
        },
        onRunningCounts: (counts) => {
          if (cancelled || !mountedRef.current) return;
          setRunningCounts(counts);
        },
        onLog: (line) => {
          if (cancelled || !mountedRef.current) return;
          setLogs((prev) => [...prev.slice(-249), line]);
        },
        onCompleted: (serverId) => {
          if (cancelled || !mountedRef.current) return;
          setRecentlyCompletedId(serverId);
          window.setTimeout(() => {
            if (cancelled || !mountedRef.current) return;
            setRecentlyCompletedId((cur) => (cur === serverId ? null : cur));
          }, 2150);
        },
        onConfirmRemovals: (request) => {
          if (cancelled || !mountedRef.current) return;
          setRemovalRequest(request);
        },
      });
      if (cancelled) {
        dispose();
        return;
      }
      unlisten = dispose;

      const initial = await launcherApi.getInitialState();
      if (cancelled || !mountedRef.current) return;
      if (initial.launcherVersion) {
        setLauncherVersion(initial.launcherVersion);
      }
      const initialServer: ServerId =
        initial.settings.defaultServerId === 'ultra' ? 'ultra' : 'long';
      setIsWritable(initial.isWritable);
      settingsRef.current = initial.settings;
      setSettings(initial.settings);
      setSettingsDraft(initial.settings);
      setSelectedId(initialServer);
      setStates(initial.states);
      setRunningCounts(initial.runningCounts);
      setProtectionMeta(initial.protection);
      setProtectionDraft(initial.protection.local);
      setSkippedLauncherVersion(initial.skippedLauncherVersion ?? null);
      setLogs(initial.logs);

      const pendingDir = initial.pendingLayoutTransition;
      const pendingValid =
        (pendingDir === 'toSingle' && initial.settings.singleServerMode) ||
        (pendingDir === 'toDual' && !initial.settings.singleServerMode) ||
        (pendingDir === 'switchToUltra' &&
          initial.settings.singleServerMode &&
          initialServer === 'ultra') ||
        (pendingDir === 'switchToLong' &&
          initial.settings.singleServerMode &&
          initialServer === 'long');

      if (pendingDir && pendingValid && initial.settings.enableAnimations) {
        // Start briefly in previous layout/server so one-shot post-restart transition plays once ready
        if (pendingDir === 'switchToUltra' || pendingDir === 'switchToLong') {
          setRenderedSingleMode(true);
          setRenderedSingleServerId(pendingDir === 'switchToUltra' ? 'long' : 'ultra');
        } else {
          setRenderedSingleMode(pendingDir === 'toSingle' ? false : true);
          setRenderedSingleServerId(initialServer);
        }
        startupPendingTransitionRef.current = {
          direction: pendingDir,
          targetServerId: initialServer,
          enableAnim: true,
        };
      } else {
        setRenderedSingleMode(initial.settings.singleServerMode);
        setRenderedSingleServerId(initialServer);
        if (pendingDir) {
          launcherApi.clearPendingLayoutTransition().catch(() => {});
        }
      }

      if (initial.pendingCelebration) {
        setCelebrationVersion(initial.pendingCelebration.toVersion);
        setStartupPhase('celebration');
        triggerInitialServerRefresh();
        celebrationTimerRef.current = window.setTimeout(() => {
          celebrationTimerRef.current = null;
          if (!mountedRef.current) return;
          setStartupPhase('ready');
        }, 1650);
      } else {
        await runStartupCheck(false);
      }
    })();

    return () => {
      cancelled = true;
      mountedRef.current = false;
      clearLayoutTimers();
      if (celebrationTimerRef.current !== null) {
        window.clearTimeout(celebrationTimerRef.current);
        celebrationTimerRef.current = null;
      }
      if (actionErrorTimerRef.current !== null) {
        window.clearTimeout(actionErrorTimerRef.current);
        actionErrorTimerRef.current = null;
      }
      unlisten?.();
    };
  }, [runStartupCheck, triggerInitialServerRefresh, clearLayoutTimers]);

  // Play one-shot post-restart layout transition once main screen becomes ready
  useEffect(() => {
    if (startupPhase !== 'ready') return;
    const pending = startupPendingTransitionRef.current;
    if (!pending) return;
    startupPendingTransitionRef.current = null;
    const t = window.setTimeout(() => {
      if (!mountedRef.current) return;
      triggerLayoutTransition(pending.direction, pending.targetServerId, pending.enableAnim);
    }, 120);
    layoutTimersRef.current.push(t);
  }, [startupPhase, triggerLayoutTransition]);

  // Automatic 4-second background connectivity retry while offline
  useEffect(() => {
    if (startupPhase !== 'offline') return;
    const interval = window.setInterval(() => {
      runStartupCheck(true);
    }, 4000);
    return () => window.clearInterval(interval);
  }, [startupPhase, runStartupCheck]);

  const hasUnsavedOptions =
    !settingsEqual(settingsDraft, settings) ||
    !protectionEqual(protectionDraft, protectionMeta.local);

  protectionMetaRef.current = protectionMeta;

  /** Pobiera reguły z dysku, zachowując zmiany zrobione w oknie i jeszcze niezapisane. */
  const syncProtectionFromDisk = useCallback(async () => {
    const gen = ++protectionSyncGenRef.current;
    try {
      const fresh = await launcherApi.getProtectionState();
      if (!mountedRef.current || protectionSyncGenRef.current !== gen) return;
      const base = protectionMetaRef.current.local;
      // Przy błędnym pliku `fresh.local` to reguły domyślne — nie podmieniamy nimi listy.
      const disk = fresh.loadError ? base : fresh.local;
      setProtectionDraft((draft) => mergeProtectionRules(base, draft, disk));
      setProtectionMeta({ ...fresh, local: disk });
    } catch {
      // Zostają reguły wczytane wcześniej
    }
  }, []);

  const openSettings = useCallback(() => {
    setSettingsDraft(settings);
    setProtectionDraft(protectionMeta.local);
    setSettingsThemeId(selectedId);
    setShowSettings(true);
    void syncProtectionFromDisk();
  }, [settings, protectionMeta.local, selectedId, syncProtectionFromDisk]);

  // Powrót do launchera np. z Notatnika — plik reguł mógł zostać zmieniony ręcznie
  useEffect(() => {
    if (!showSettings) return;
    const onFocus = () => void syncProtectionFromDisk();
    window.addEventListener('focus', onFocus);
    return () => window.removeEventListener('focus', onFocus);
  }, [showSettings, syncProtectionFromDisk]);

  /**
   * Zapisuje reguły tylko wtedy, gdy zmieniono je w oknie, i nakłada te zmiany na aktualny
   * plik z dysku.
   */
  const saveChangedProtection = async () => {
    protectionSyncGenRef.current += 1;
    const base = protectionMeta.local;
    if (protectionEqual(protectionDraft, base)) return;
    const fresh = await launcherApi.getProtectionState();
    await launcherApi.saveLocalProtection(
      mergeProtectionRules(base, protectionDraft, fresh.loadError ? base : fresh.local)
    );
  };

  const reloadSavedProtection = async () => {
    const saved = await launcherApi.getProtectionState();
    setProtectionMeta(saved);
    setProtectionDraft(saved.local);
  };

  const finishCloseSettings = useCallback(() => {
    setShowRestoreProtectionModal(false);
    setShowSettings(false);
    const targetServer = settings.defaultServerId;
    const enableAnim = settings.enableAnimations;

    // Resolve final effective transition against what is currently rendered
    let effectiveDir: LayoutTransitionDirection | null = pendingInSessionTransitionRef.current;
    pendingInSessionTransitionRef.current = null;
    if (renderedSingleMode !== settings.singleServerMode) {
      effectiveDir = settings.singleServerMode ? 'toSingle' : 'toDual';
    } else if (renderedSingleMode && renderedSingleServerId !== targetServer) {
      effectiveDir = targetServer === 'ultra' ? 'switchToUltra' : 'switchToLong';
    } else if (effectiveDir) {
      launcherApi.clearPendingLayoutTransition().catch(() => {});
      effectiveDir = null;
    }

    if (effectiveDir) {
      const dirToRun = effectiveDir;
      if (!enableAnim) {
        triggerLayoutTransition(dirToRun, targetServer, false);
      } else {
        const t = window.setTimeout(() => {
          if (!mountedRef.current) return;
          triggerLayoutTransition(dirToRun, targetServer, true);
        }, 310);
        layoutTimersRef.current.push(t);
      }
    }
  }, [
    renderedSingleMode,
    renderedSingleServerId,
    settings.singleServerMode,
    settings.defaultServerId,
    settings.enableAnimations,
    triggerLayoutTransition,
  ]);

  const attemptCloseSettings = useCallback(() => {
    if (hasUnsavedOptions) {
      setShowDiscardModal(true);
    } else {
      finishCloseSettings();
    }
  }, [hasUnsavedOptions, finishCloseSettings]);

  const loadChangelog = useCallback(
    async (source: ChangelogSource, targetVersion: string | null, forceRefresh = false) => {
      const gen = ++changelogGenRef.current;

      if (!forceRefresh) {
        const cached = getCachedChangelogRaw(source);
        if (cached) {
          const parsed = parseChangelogSection(cached, source, targetVersion);
          if (parsed) {
            setChangelogLoadState({ status: 'loaded', section: parsed });
            return;
          }
        }
      }

      setChangelogLoadState({ status: 'loading' });

      try {
        const raw = await launcherApi.fetchChangelog(source);
        if (!mountedRef.current || changelogGenRef.current !== gen) return;
        const parsed = parseChangelogSection(raw, source, targetVersion);
        if (parsed) {
          setCachedChangelogRaw(source, raw);
          setChangelogLoadState({ status: 'loaded', section: parsed });
        } else {
          setChangelogLoadState({
            status: 'error',
            message:
              'Nie udało się odczytać sekcji wersji z pliku CHANGELOG.md — otwórz pełną historię na GitHubie.',
          });
        }
      } catch (err) {
        if (!mountedRef.current || changelogGenRef.current !== gen) return;
        const msg =
          typeof err === 'string'
            ? err
            : err instanceof Error
              ? err.message
              : 'Nie udało się pobrać listy zmian z GitHuba.';
        setChangelogLoadState({
          status: 'error',
          message: `${msg} Możesz otworzyć pełny changelog w przeglądarce.`,
        });
      }
    },
    []
  );

  const openChangelog = useCallback(
    (source: ChangelogSource, targetVersion: string | null = null, isUltraAccent = false) => {
      setChangelogRequest({ source, targetVersion, isUltraAccent });
      void loadChangelog(source, targetVersion, false);
    },
    [loadChangelog]
  );

  const closeChangelogModal = useCallback(() => {
    changelogGenRef.current += 1;
    setChangelogRequest(null);
  }, []);

  const openFullChangelogGitHub = useCallback(
    (source: ChangelogSource) => {
      const url =
        source === 'barbelMods' ? BARBEL_MODS_CHANGELOG_WEB_URL : LAUNCHER_CHANGELOG_WEB_URL;
      runSafeAction(
        launcherApi.openExternalUrl(url),
        'Nie udało się otworzyć strony CHANGELOG.md na GitHubie.'
      );
    },
    [runSafeAction]
  );

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        if (changelogRequest) {
          closeChangelogModal();
          return;
        }
        if (startupPhase !== 'ready') return;
        if (removalRequest) {
          setRemovalRequest(null);
        } else if (actionNotice) {
          setActionNotice(null);
        } else if (showBarbelModsCleanupModal && !isApplyingBarbelModsCleanup) {
          setPendingBarbelModsDisableServers([]);
        } else if (showRestoreProtectionModal) {
          setShowRestoreProtectionModal(false);
        } else if (showFullUninstallModal) {
          setShowFullUninstallModal(false);
        } else if (showUninstallModal) {
          setShowUninstallModal(false);
        } else if (showDiscardModal) {
          setShowDiscardModal(false);
        } else if (showSettings) {
          attemptCloseSettings();
        }
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [
    changelogRequest,
    closeChangelogModal,
    removalRequest,
    actionNotice,
    startupPhase,
    showSettings,
    showDiscardModal,
    showUninstallModal,
    showFullUninstallModal,
    showRestoreProtectionModal,
    showBarbelModsCleanupModal,
    isApplyingBarbelModsCleanup,
    attemptCloseSettings,
  ]);

  const handleClearLogs = async () => {
    setLogs([]);
    try {
      await launcherApi.clearLogs();
    } catch (err) {
      reportActionError(err, 'Nie udało się wyczyścić logów.');
    }
  };

  const restoreProtectionKeepCustom = () => {
    const seenMod = new Set<string>();
    const nextMod: string[] = [];
    for (const raw of [...protectionDraft.doNotModify, ...protectionMeta.defaults.doNotModify]) {
      const clean = normalizeProtectionPattern(raw);
      const key = clean.toLowerCase();
      if (clean && !seenMod.has(key)) {
        seenMod.add(key);
        nextMod.push(clean);
      }
    }
    const seenDel = new Set<string>();
    const nextDel: string[] = [];
    for (const raw of [...protectionDraft.doNotDelete, ...protectionMeta.defaults.doNotDelete]) {
      const clean = normalizeProtectionPattern(raw);
      const key = clean.toLowerCase();
      if (clean && !seenMod.has(key) && !seenDel.has(key)) {
        seenDel.add(key);
        nextDel.push(clean);
      }
    }
    setProtectionDraft({
      version: CURRENT_PROTECTION_RULES_VERSION,
      doNotModify: nextMod,
      doNotDelete: nextDel,
    });
    setShowRestoreProtectionModal(false);
  };

  const restoreProtectionClearCustom = () => {
    setProtectionDraft({
      version: CURRENT_PROTECTION_RULES_VERSION,
      doNotModify: [...protectionMeta.defaults.doNotModify],
      doNotDelete: [...protectionMeta.defaults.doNotDelete],
    });
    setShowRestoreProtectionModal(false);
  };

  const applyPostSaveEffects = (prevSettings: LauncherSettings, nextSettings: LauncherSettings) => {
    if (nextSettings.singleServerMode) {
      setSelectedId(nextSettings.defaultServerId);
    }
    settingsRef.current = nextSettings;
    if (prevSettings.singleServerMode !== nextSettings.singleServerMode) {
      pendingInSessionTransitionRef.current = nextSettings.singleServerMode
        ? 'toSingle'
        : 'toDual';
    } else if (
      nextSettings.singleServerMode &&
      prevSettings.defaultServerId !== nextSettings.defaultServerId
    ) {
      pendingInSessionTransitionRef.current =
        nextSettings.defaultServerId === 'ultra' ? 'switchToUltra' : 'switchToLong';
    }
    if (!nextSettings.autoCheckLauncherUpdates) {
      setLauncherUpdate(null);
      setSelfUpdateProgress({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'idle',
        label: '',
        errorText: null,
      });
    }
  };

  const handleSaveSettings = async (): Promise<boolean> => {
    try {
      const prevSettings = settings;
      const toggleChanges = getBarbelModsToggleChanges(prevSettings, settingsDraft);

      if (toggleChanges.disabledServers.length > 0) {
        const checkSharedRules = shouldRemoveSharedBarbelModsProtection(settingsDraft);
        const hasLeftovers = await launcherApi.hasBarbelModsLeftovers(
          toggleChanges.disabledServers,
          checkSharedRules
        );
        if (hasLeftovers) {
          setPendingBarbelModsDisableServers(toggleChanges.disabledServers);
          return false;
        }
      }

      // Reguły BarbelMods przy włączaniu dopisuje backend w saveSettings.
      await saveChangedProtection();
      await launcherApi.saveSettings(settingsDraft);
      await reloadSavedProtection();
      setSettings(settingsDraft);
      applyPostSaveEffects(prevSettings, settingsDraft);

      if (toggleChanges.enabledServers.length > 0 || toggleChanges.disabledServers.length > 0) {
        runSafeAction(
          launcherApi.refreshAll(),
          'Nie udało się odświeżyć stanu po zapisaniu ustawień.'
        );
      }
      return true;
    } catch (err) {
      reportActionError(err, 'Nie udało się zapisać ustawień launchera.');
      return false;
    }
  };

  const handleConfirmBarbelModsDisable = async (removeFiles: boolean) => {
    if (isApplyingBarbelModsCleanup || pendingBarbelModsDisableServers.length === 0) return;
    setIsApplyingBarbelModsCleanup(true);
    try {
      const prevSettings = settings;
      const targetServers = [...pendingBarbelModsDisableServers];
      const toggleChanges = getBarbelModsToggleChanges(prevSettings, settingsDraft);
      const nextDraft: LauncherSettings = { ...settingsDraft };

      // Run disable + file cleanup FIRST so a running client or locked file never leaves
      // partially persisted settings/protection rules on disk out of sync with UI state.
      const res = await launcherApi.disableBarbelModsAndCleanup(targetServers, removeFiles);

      // Reguły BarbelMods usuwa i dopisuje backend; tu zapisujemy tylko zmiany z okna.
      await saveChangedProtection();
      await launcherApi.saveSettings(nextDraft);
      await reloadSavedProtection();

      setSettings(nextDraft);
      setSettingsDraft(nextDraft);
      applyPostSaveEffects(prevSettings, nextDraft);
      setPendingBarbelModsDisableServers([]);
      setSaveAckToken((t) => t + 1);
      if (res.warnings && res.warnings.length > 0) {
        reportActionError(res.warnings.join(' '), res.warnings[0]);
      }
      if (res.notices && res.notices.length > 0) {
        setActionNotice(res.notices.join(' '));
      }
      runSafeAction(
        launcherApi.refreshAll(),
        'Nie udało się odświeżyć stanu po wyłączeniu BarbelMods.'
      );
    } catch (err) {
      try {
        const fresh = await launcherApi.getInitialState();
        if (mountedRef.current) {
          setSettings(fresh.settings);
          setProtectionMeta(fresh.protection);
        }
      } catch {
        // Keep existing state if reload fails
      }
      reportActionError(err, 'Nie udało się wyłączyć i wyczyścić BarbelMods.');
    } finally {
      setIsApplyingBarbelModsCleanup(false);
    }
  };

  const handleApplyLauncherUpdate = async () => {
    if (progress.isBusy || selfUpdateProgress.isApplying) return;
    if (!canSelfUpdateWrite) {
      setSelfUpdateProgress({
        isApplying: false,
        progressValue: 0,
        downloadedBytes: 0,
        totalBytes: 0,
        speedMBps: 0,
        stage: 'error',
        label: '',
        errorText:
          'Brak praw zapisu w katalogu launchera — pobierz nową wersję ręcznie ze strony GitHub Releases.',
      });
      setStartupPhase('updateAvailable');
      return;
    }

    await startLauncherSelfUpdate(launcherUpdate);
  };

  const handleSkipLauncherUpdate = async () => {
    if (launcherUpdate) {
      setSkippedLauncherVersion(launcherUpdate.version);
      try {
        await launcherApi.skipLauncherUpdate(launcherUpdate.version);
      } catch (err) {
        reportActionError(err, 'Nie udało się zapisać pominięcia aktualizacji.');
      }
    }
    setSelfUpdateProgress({
      isApplying: false,
      progressValue: 0,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      stage: 'idle',
      label: '',
      errorText: null,
    });
    setStartupPhase('ready');
    triggerInitialServerRefresh();
  };

  const handleCancelLauncherUpdate = async () => {
    try {
      await launcherApi.cancelLauncherUpdate();
    } catch (err) {
      reportActionError(err, 'Nie udało się anulować aktualizacji launchera.');
    }
  };

  const handleReopenLauncherUpdate = () => {
    if (!launcherUpdate || anyOperationBusy) return;
    setShowSettings(false);
    setSelfUpdateProgress((prev) => ({ ...prev, errorText: null }));
    setStartupPhase('updateAvailable');
  };

  const selectedProfile =
    SERVER_PROFILES.find((p) => p.id === selectedId) ?? SERVER_PROFILES[0];
  const selectedState = states[selectedId];
  const singleProfile =
    SERVER_PROFILES.find((p) => p.id === renderedSingleServerId) ?? selectedProfile;
  const singleState = states[singleProfile.id];
  const singleRunCnt = runningCounts[singleProfile.id];
  const singleIsInstalled = singleState.hasClientFiles || singleState.hasExecutable;
  const runCnt = runningCounts[selectedId];
  const totalRunning = runningCounts.long + runningCounts.ultra;
  const isUltra = selectedProfile.isUltra;
  const displayIsUltra = showSettings
    ? settingsThemeId === 'ultra'
    : renderedSingleMode
      ? singleProfile.isUltra
      : isUltra;
  const animOn = settings.enableAnimations;
  const isAnyChecking = states.long.isChecking || states.ultra.isChecking;
  const isInstalled = selectedState.hasClientFiles || selectedState.hasExecutable;
  const anyOperationBusy = progress.isBusy || selfUpdateProgress.isApplying;
  anyOperationBusyRef.current = anyOperationBusy;
  const uninstallProfile = renderedSingleMode ? singleProfile : selectedProfile;
  const uninstallState = renderedSingleMode ? singleState : selectedState;
  const canUninstall = isInstalled && !anyOperationBusy && runCnt === 0;
  const singleCanUninstall = singleIsInstalled && !anyOperationBusy && singleRunCnt === 0;
  const themeAccent = displayIsUltra ? '#7DF040' : '#F0B847';
  const refreshBg = isUltra ? '#22A83B' : '#EA7C14';
  const canSelfUpdateWrite = isWritable && (launcherUpdate?.canWrite ?? true);
  const isReady = startupPhase === 'ready';
  const launcherStatus = resolveLauncherStatusDisplay({
    autoCheckLauncherUpdates: settings.autoCheckLauncherUpdates,
    currentVersion: launcherVersion,
    availableUpdateVersion: launcherUpdate?.version ?? null,
    skippedLauncherVersion,
  });
  const showBottomUpdatePill = isReady && launcherUpdate !== null && launcherStatus.showUpdateButton;

  const launcherShell = (
    <div
      className={`relative flex flex-col bg-black overflow-hidden ${
        !animOn ? 'anim-disabled' : ''
      } ${!inTauri ? 'rounded-[10px] shadow-[0_24px_70px_rgba(0,0,0,0.85)] border border-white/12' : ''}`}
      style={{
        width: 880,
        height: 552,
      }}
    >
      {/* Frameless Windows Dark Titlebar (32px) */}
      <div
        data-tauri-drag-region
        className="relative flex items-center justify-between h-[32px] px-[10px] bg-[#0B0C10] border-b border-white/[0.08] shrink-0 select-none"
      >
        <div
          data-tauri-drag-region
          className="flex items-center gap-[7px] pointer-events-none"
        >
          <img
            src="/assets/icon_launcher.png"
            alt="XXXOTS"
            draggable={false}
            className="w-[16px] h-[16px] rounded-[3px] object-contain"
          />
        </div>

        <span
          data-tauri-drag-region
          className="absolute left-1/2 -translate-x-1/2 text-[12.5px] font-semibold text-white/88 tracking-tight pointer-events-none whitespace-nowrap"
        >
          XXXOTS Launcher for Windows
        </span>

        <div className="flex items-center gap-[2px] z-10">
          <button
            type="button"
            onClick={() => launcherApi.minimizeWindow().catch(() => {})}
            title="Minimalizuj"
            className="flex items-center justify-center w-[32px] h-[24px] rounded-[4px] text-white/65 hover:text-white hover:bg-white/10 cursor-pointer transition-colors"
          >
            <Minus className="w-[13px] h-[13px]" />
          </button>
          <button
            type="button"
            onClick={() => launcherApi.closeWindow().catch(() => {})}
            title="Zamknij"
            className="flex items-center justify-center w-[32px] h-[24px] rounded-[4px] text-white/65 hover:text-white hover:bg-red-600/85 cursor-pointer transition-colors"
          >
            <X className="w-[13px] h-[13px]" />
          </button>
        </div>
      </div>

      {/* Main 880 x 520 Launcher Canvas */}
      <div className="relative w-[880px] h-[520px] overflow-hidden bg-black shrink-0">
        {/* Cross-fading Long / ULTRA Backgrounds */}
        <img
          src="/assets/background.jpg"
          alt=""
          draggable={false}
          className="absolute inset-0 w-[880px] h-[520px] object-cover pointer-events-none"
          style={{
            opacity: displayIsUltra ? 0 : 1,
            transition: animOn ? 'opacity 0.26s ease-in-out' : 'none',
          }}
        />
        <img
          src="/assets/background_ultra.jpg"
          alt=""
          draggable={false}
          className="absolute inset-0 w-[880px] h-[520px] object-cover pointer-events-none"
          style={{
            opacity: displayIsUltra ? 1 : 0,
            transition: animOn ? 'opacity 0.26s ease-in-out' : 'none',
          }}
        />

        {/* Atmospheric vertical scrim matching main.swift */}
        <div
          className="absolute inset-0 pointer-events-none"
          style={{
            background:
              'linear-gradient(to bottom, rgba(0,0,0,0.32) 0%, rgba(0,0,0,0.20) 50%, rgba(0,0,0,0.78) 100%)',
          }}
        />

        {/* Settings Dim Overlay */}
        <div
          className="absolute inset-0 bg-black pointer-events-none"
          style={{
            opacity: showSettings ? 0.56 : 0,
            transition: animOn ? 'opacity 0.26s ease-in-out' : 'none',
          }}
        />

        {/* Main Content + Bottom Bar Stack (hidden on all non-ready startup screens) */}
        <div
          className="relative z-10 flex flex-col w-full h-full"
          aria-hidden={!isReady}
          style={{
            opacity: isReady ? 1 : 0,
            transform: isReady || !animOn ? 'scale(1)' : 'scale(0.985)',
            pointerEvents: isReady ? 'auto' : 'none',
            transition: animOn ? 'opacity 0.28s ease-out, transform 0.30s ease-out' : 'none',
          }}
        >
          {/* Upper Stage (Main View <-> Inline Settings View) */}
          <div className="relative flex-1 min-h-0">
            {/* Main Launcher View (2-Server 3-Column OR 1-Server Centered Hero + Glass Telemetry Dock) */}
            <div
              className="spring-view absolute inset-0"
              style={{
                opacity: showSettings ? 0 : 1,
                transform: showSettings && animOn ? 'scale(0.955)' : 'scale(1)',
                filter: showSettings && animOn ? 'blur(6px)' : 'none',
                pointerEvents: showSettings ? 'none' : 'auto',
              }}
            >
              {renderedSingleMode ? (
                <SingleServerView
                  profile={singleProfile}
                  state={singleState}
                  enableBarbelMods={isBarbelModsEnabledForServer(settings, singleProfile.id)}
                  running={getRunningBreakdown(runningCounts, singleProfile.id)}
                  isBusy={progress.isBusy && progress.serverId === singleProfile.id}
                  isRecentlyCompleted={recentlyCompletedId === singleProfile.id}
                  progressValue={progress.progressValue}
                  downloadedBytes={progress.downloadedBytes}
                  totalBytes={progress.totalBytes}
                  speedMBps={progress.speedMBps}
                  statusText={progress.label}
                  anyOperationBusy={anyOperationBusy}
                  isAnyChecking={isAnyChecking}
                  isInstalled={singleIsInstalled}
                  canUninstall={singleCanUninstall}
                  animOn={animOn && !showSettings}
                  enterAnimClass={
                    layoutTransition?.direction === 'toSingle' &&
                    layoutTransition.phase === 'entering'
                      ? 'anim-hero-enter'
                      : layoutTransition?.direction === 'toDual' &&
                          layoutTransition.phase === 'dissolving'
                        ? 'anim-hero-exit'
                        : layoutTransition?.direction === 'switchToUltra' &&
                            layoutTransition.phase === 'dissolving'
                          ? 'anim-sw-out-left-hero'
                          : layoutTransition?.direction === 'switchToUltra' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-sw-in-right-hero'
                            : layoutTransition?.direction === 'switchToLong' &&
                                layoutTransition.phase === 'dissolving'
                              ? 'anim-sw-out-right-hero'
                              : layoutTransition?.direction === 'switchToLong' &&
                                  layoutTransition.phase === 'entering'
                                ? 'anim-sw-in-left-hero'
                                : ''
                  }
                  centerAnimClass={
                    layoutTransition?.direction === 'toSingle' &&
                    layoutTransition.phase === 'entering'
                      ? 'anim-main-cta-enter'
                      : layoutTransition?.direction === 'toDual' &&
                          layoutTransition.phase === 'dissolving'
                        ? 'anim-main-cta-exit'
                        : layoutTransition?.direction === 'switchToUltra' &&
                            layoutTransition.phase === 'dissolving'
                          ? 'anim-sw-out-left-cta'
                          : layoutTransition?.direction === 'switchToUltra' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-sw-in-right-cta'
                            : layoutTransition?.direction === 'switchToLong' &&
                                layoutTransition.phase === 'dissolving'
                              ? 'anim-sw-out-right-cta'
                              : layoutTransition?.direction === 'switchToLong' &&
                                  layoutTransition.phase === 'entering'
                                ? 'anim-sw-in-left-cta'
                                : ''
                  }
                  utilsAnimClass={
                    layoutTransition?.direction === 'toSingle' &&
                    layoutTransition.phase === 'entering'
                      ? 'anim-utils-enter'
                      : layoutTransition?.direction === 'toDual' &&
                          layoutTransition.phase === 'dissolving'
                        ? 'anim-utils-exit'
                        : layoutTransition?.direction === 'switchToUltra' &&
                            layoutTransition.phase === 'dissolving'
                          ? 'anim-sw-out-left-utils'
                          : layoutTransition?.direction === 'switchToUltra' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-sw-in-right-utils'
                            : layoutTransition?.direction === 'switchToLong' &&
                                layoutTransition.phase === 'dissolving'
                              ? 'anim-sw-out-right-utils'
                              : layoutTransition?.direction === 'switchToLong' &&
                                  layoutTransition.phase === 'entering'
                                ? 'anim-sw-in-left-utils'
                                : ''
                  }
                  dockAnimClass={
                    layoutTransition?.direction === 'toSingle' &&
                    layoutTransition.phase === 'entering'
                      ? 'anim-dock-emerge'
                      : layoutTransition?.direction === 'toDual' &&
                          layoutTransition.phase === 'dissolving'
                        ? 'anim-dock-collapse'
                        : layoutTransition?.direction === 'switchToUltra' &&
                            layoutTransition.phase === 'dissolving'
                          ? 'anim-sw-out-left-dock'
                          : layoutTransition?.direction === 'switchToUltra' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-sw-in-right-dock'
                            : layoutTransition?.direction === 'switchToLong' &&
                                layoutTransition.phase === 'dissolving'
                              ? 'anim-sw-out-right-dock'
                              : layoutTransition?.direction === 'switchToLong' &&
                                  layoutTransition.phase === 'entering'
                                ? 'anim-sw-in-left-dock'
                                : ''
                  }
                  onCancelUpdate={() =>
                    runSafeAction(
                      launcherApi.cancelUpdate(),
                      'Nie udało się anulować aktualizacji.'
                    )
                  }
                  onTapMain={() => {
                    if (singleState.needsUpdate) {
                      if (canStartUpdateForServer(singleRunCnt, progress.isBusy).allowed) {
                        runSafeAction(
                          launcherApi.startUpdate(singleProfile.id),
                          `Nie udało się rozpocząć aktualizacji ${singleProfile.title}.`
                        );
                      }
                    } else {
                      runSafeAction(
                        launcherApi.launchClient(singleProfile.id, false),
                        `Nie udało się uruchomić klienta ${singleProfile.title}.`
                      );
                    }
                  }}
                  onRightTapMain={() => {
                    if (
                      !singleState.needsUpdate &&
                      !progress.isBusy &&
                      !singleState.isChecking
                    ) {
                      runSafeAction(
                        launcherApi.launchClient(singleProfile.id, true),
                        `Nie udało się uruchomić czystego klienta ${singleProfile.title}.`
                      );
                    }
                  }}
                  onOpenUpdateChangelog={() =>
                    openChangelog(
                      'barbelMods',
                      singleState.barbelModsRemoteVersion ?? singleState.barbelModsInstalledVersion,
                      singleProfile.isUltra
                    )
                  }
                  onRefresh={() => {
                    invalidateChangelogCache();
                    runSafeAction(
                      launcherApi.refreshAll(),
                      'Nie udało się odświeżyć statusu serwerów.'
                    );
                    if (settings.autoCheckLauncherUpdates) {
                      runLauncherUpdateCheck(true, true);
                    }
                  }}
                  onOpenFolder={() =>
                    runSafeAction(
                      launcherApi.openServerFolder(singleProfile.id),
                      `Nie udało się otworzyć folderu ${singleProfile.title}.`
                    )
                  }
                  onRequestUninstall={() => setShowUninstallModal(true)}
                />
              ) : (
                <div className="flex items-center gap-[18px] w-full h-full px-[22px] pt-[16px] pb-[14px]">
                  {/* Left Server Tile (XXXOTS Long) */}
                  <div
                    className={`h-full shrink-0 ${
                      layoutTransition?.direction === 'toSingle' &&
                      layoutTransition.phase === 'dissolving'
                        ? 'anim-dual-exit-left pointer-events-none'
                        : layoutTransition?.direction === 'toDual' &&
                            layoutTransition.phase === 'entering'
                          ? 'anim-dual-enter-left'
                          : ''
                    }`}
                  >
                    <ServerTile
                      profile={SERVER_PROFILES[0]}
                      state={states.long}
                      enableBarbelMods={isBarbelModsEnabledForServer(settings, 'long')}
                      running={getRunningBreakdown(runningCounts, 'long')}
                      isSelected={selectedId === 'long'}
                      animOn={animOn && !showSettings}
                      onSelect={() => setSelectedId('long')}
                    />
                  </div>

                  {/* Center Column (each element animates independently with staggered slide+scale+opacity) */}
                  <div
                    className={`flex flex-col items-center flex-1 h-full min-w-0 ${
                      layoutTransition?.direction === 'toSingle' &&
                      layoutTransition.phase === 'dissolving'
                        ? 'pointer-events-none'
                        : ''
                    }`}
                  >
                    {/* Sliding / Blurring Central Logo */}
                    <div
                      className={`relative w-[280px] h-[162px] mt-[6px] overflow-visible flex items-center justify-center pointer-events-none ${
                        layoutTransition?.direction === 'toSingle' &&
                        layoutTransition.phase === 'dissolving'
                          ? 'anim-dual-logo-exit'
                          : layoutTransition?.direction === 'toDual' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-dual-logo-enter'
                            : ''
                      }`}
                    >
                      <div className="relative w-[292px] h-[190px] overflow-hidden flex items-center justify-center pointer-events-none">
                        <img
                          src="/assets/logo_long.png"
                          alt="XXXOTS"
                          draggable={false}
                          className="spring-logo absolute h-[162px] w-auto object-contain pointer-events-none"
                          style={{
                            opacity: isUltra ? 0 : 1,
                            filter:
                              isUltra && animOn
                                ? 'blur(9px) drop-shadow(0 4px 8px rgba(0,0,0,0.65))'
                                : 'drop-shadow(0 4px 8px rgba(0,0,0,0.65))',
                            transform:
                              isUltra && animOn
                                ? 'translateX(-155px) scale(0.78)'
                                : 'translateX(0px) scale(1)',
                          }}
                        />
                        <img
                          src="/assets/icon_ultra.png"
                          alt="XXXOTS ULTRA"
                          draggable={false}
                          className="spring-logo absolute h-[162px] w-auto object-contain pointer-events-none"
                          style={{
                            opacity: isUltra ? 1 : 0,
                            filter:
                              !isUltra && animOn
                                ? 'blur(9px) drop-shadow(0 4px 8px rgba(0,0,0,0.65))'
                                : 'drop-shadow(0 4px 8px rgba(0,0,0,0.65))',
                            transform: isUltra
                              ? 'translateX(0px) scale(1.14)'
                              : animOn
                                ? 'translateX(155px) scale(0.89)'
                                : 'translateX(0px) scale(1.14)',
                          }}
                        />
                      </div>
                    </div>

                    {/* Main Action Plate */}
                    <div
                      className={`mt-[8px] ${
                        layoutTransition?.direction === 'toSingle' &&
                        layoutTransition.phase === 'dissolving'
                          ? 'anim-main-cta-exit'
                          : layoutTransition?.direction === 'toDual' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-main-cta-enter'
                            : ''
                      }`}
                    >
                      <MainActionButton
                        profile={selectedProfile}
                        state={selectedState}
                        enableBarbelMods={isBarbelModsEnabledForServer(settings, selectedProfile.id)}
                        isBusy={progress.isBusy && progress.serverId === selectedProfile.id}
                        isRecentlyCompleted={recentlyCompletedId === selectedProfile.id}
                        progressValue={progress.progressValue}
                        downloadedBytes={progress.downloadedBytes}
                        totalBytes={progress.totalBytes}
                        speedMBps={progress.speedMBps}
                        statusText={progress.label}
                        runningCount={runCnt}
                        animOn={animOn && !showSettings}
                        onCancel={() =>
                          runSafeAction(
                            launcherApi.cancelUpdate(),
                            'Nie udało się anulować aktualizacji.'
                          )
                        }
                        onTap={() => {
                          if (selectedState.needsUpdate) {
                            if (canStartUpdateForServer(runCnt, progress.isBusy).allowed) {
                              runSafeAction(
                                launcherApi.startUpdate(selectedProfile.id),
                                `Nie udało się rozpocząć aktualizacji ${selectedProfile.title}.`
                              );
                            }
                          } else {
                            runSafeAction(
                              launcherApi.launchClient(selectedProfile.id, false),
                              `Nie udało się uruchomić klienta ${selectedProfile.title}.`
                            );
                          }
                        }}
                        onRightTap={() => {
                          if (
                            !selectedState.needsUpdate &&
                            !progress.isBusy &&
                            !selectedState.isChecking
                          ) {
                            runSafeAction(
                              launcherApi.launchClient(selectedProfile.id, true),
                              `Nie udało się uruchomić czystego klienta ${selectedProfile.title}.`
                            );
                          }
                        }}
                        onOpenUpdateChangelog={() =>
                          openChangelog(
                            'barbelMods',
                            selectedState.barbelModsRemoteVersion ??
                              selectedState.barbelModsInstalledVersion,
                            selectedProfile.isUltra
                          )
                        }
                      />
                    </div>

                    <div className="flex-1 min-h-[8px]" />

                    {/* Center Bottom Utility Controls: Odśwież + Folder / Odinstaluj */}
                    <div
                      className={`flex flex-col items-center gap-[7px] pb-[10px] ${
                        layoutTransition?.direction === 'toSingle' &&
                        layoutTransition.phase === 'dissolving'
                          ? 'anim-utils-exit'
                          : layoutTransition?.direction === 'toDual' &&
                              layoutTransition.phase === 'entering'
                            ? 'anim-utils-enter'
                            : ''
                      }`}
                    >
                      <button
                        type="button"
                        disabled={anyOperationBusy || isAnyChecking}
                        onClick={() => {
                          invalidateChangelogCache();
                          runSafeAction(
                            launcherApi.refreshAll(),
                            'Nie udało się odświeżyć statusu serwerów.'
                          );
                          if (settings.autoCheckLauncherUpdates) {
                            runLauncherUpdateCheck(true, true);
                          }
                        }}
                        className="spring-btn flex items-center justify-center gap-[5px] min-w-[108px] h-[28px] px-[12px] rounded-[6px] text-white text-[12px] font-semibold cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed whitespace-nowrap"
                        style={{
                          backgroundColor: refreshBg,
                          boxShadow: `0 1px 6px ${refreshBg}66`,
                        }}
                      >
                        <RefreshCw
                          className={`w-[12px] h-[12px] ${
                            isAnyChecking && animOn ? 'anim-spin-fast' : ''
                          }`}
                        />
                        <span>Odśwież</span>
                      </button>

                      <div className="flex items-center gap-[6px]">
                        <button
                          type="button"
                          onClick={() =>
                            runSafeAction(
                              launcherApi.openServerFolder(selectedProfile.id),
                              `Nie udało się otworzyć folderu ${selectedProfile.title}.`
                            )
                          }
                          className="spring-btn flex items-center justify-center gap-[5px] h-[24px] px-[10px] rounded-[5px] bg-white/[0.11] hover:bg-white/[0.18] border border-white/15 text-[11.5px] font-medium text-white cursor-pointer whitespace-nowrap"
                          style={{ minWidth: isInstalled ? 76 : 108 }}
                        >
                          <FolderOpen className="w-[11.5px] h-[11.5px]" />
                          <span>Folder</span>
                        </button>

                        {isInstalled && (
                          <button
                            type="button"
                            disabled={!canUninstall}
                            onClick={() => setShowUninstallModal(true)}
                            title={
                              runCnt > 0
                                ? `Zamknij uruchomione okna ${selectedProfile.title}, aby odinstalować klienta`
                                : `Odinstaluj ${selectedProfile.title} (usuwa folder ${selectedState.folderName})`
                            }
                            className="spring-btn flex items-center justify-center gap-[5px] min-w-[88px] h-[24px] px-[10px] rounded-[5px] bg-white/[0.11] hover:bg-red-500/20 border border-white/15 text-[11.5px] font-medium cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed whitespace-nowrap"
                            style={{
                              color: canUninstall ? '#FF7A7A' : 'rgba(255,255,255,0.45)',
                            }}
                          >
                            <Trash2 className="w-[11.5px] h-[11.5px]" />
                            <span>Odinstaluj</span>
                          </button>
                        )}
                      </div>
                    </div>
                  </div>

                  {/* Right Server Tile (XXXOTS ULTRA) */}
                  <div
                    className={`h-full shrink-0 ${
                      layoutTransition?.direction === 'toSingle' &&
                      layoutTransition.phase === 'dissolving'
                        ? 'anim-dual-exit-right pointer-events-none'
                        : layoutTransition?.direction === 'toDual' &&
                            layoutTransition.phase === 'entering'
                          ? 'anim-dual-enter-right'
                          : ''
                    }`}
                  >
                    <ServerTile
                      profile={SERVER_PROFILES[1]}
                      state={states.ultra}
                      enableBarbelMods={isBarbelModsEnabledForServer(settings, 'ultra')}
                      running={getRunningBreakdown(runningCounts, 'ultra')}
                      isSelected={selectedId === 'ultra'}
                      animOn={animOn && !showSettings}
                      onSelect={() => setSelectedId('ultra')}
                    />
                  </div>
                </div>
              )}

              {/* Particle dissolve (2 -> 1) and reverse gather (1 -> 2) FX overlay */}
              {animOn &&
                ((layoutTransition?.direction === 'toSingle' &&
                  (layoutTransition.phase === 'dissolving' ||
                    layoutTransition.phase === 'entering')) ||
                  (layoutTransition?.direction === 'toDual' &&
                    layoutTransition.phase === 'entering')) && (
                  <LayoutTransitionFX
                    key={`${layoutTransition.direction}-${layoutTransition.hiddenServerId}`}
                    hiddenServerId={layoutTransition.hiddenServerId}
                    mode={layoutTransition.direction === 'toSingle' ? 'dissolve' : 'gather'}
                    active
                  />
                )}

              {/* Directional 1 Long <-> 1 Ultra switch FX overlay */}
              {animOn &&
                (layoutTransition?.direction === 'switchToUltra' ||
                  layoutTransition?.direction === 'switchToLong') && (
                  <SingleSwitchFX
                    key={layoutTransition.direction}
                    fromServerId={
                      layoutTransition.direction === 'switchToUltra' ? 'long' : 'ultra'
                    }
                    toServerId={
                      layoutTransition.direction === 'switchToUltra' ? 'ultra' : 'long'
                    }
                    active
                  />
                )}
            </div>

            {/* Inline Animated Settings Screen */}
            <div
              className="spring-view absolute inset-0 z-20"
              aria-hidden={!showSettings}
              style={{
                opacity: showSettings ? 1 : 0,
                transform: showSettings ? 'scale(1)' : animOn ? 'scale(1.03)' : 'scale(1)',
                pointerEvents: showSettings ? 'auto' : 'none',
                visibility: showSettings ? 'visible' : 'hidden',
                transition: animOn
                  ? `transform 0.34s var(--spring-ease), opacity 0.24s ease-out, visibility 0s linear ${showSettings ? '0s' : '0.26s'}`
                  : 'none',
              }}
            >
              <InlineSettingsView
                isOpen={showSettings}
                isUltraTheme={displayIsUltra}
                launcherVersion={launcherVersion}
                availableLauncherVersion={launcherUpdate?.version ?? null}
                draft={settingsDraft}
                savedSettings={settings}
                protectionDraft={protectionDraft}
                savedProtection={protectionMeta.local}
                protectionMeta={protectionMeta}
                logs={logs}
                anyClientRunning={totalRunning > 0 || progress.isBusy}
                animOn={animOn}
                saveAckToken={saveAckToken}
                barbelModsLongInstalledVersion={states.long.barbelModsInstalledVersion}
                barbelModsUltraInstalledVersion={states.ultra.barbelModsInstalledVersion}
                barbelModsRemoteVersion={
                  states.long.barbelModsRemoteVersion ?? states.ultra.barbelModsRemoteVersion
                }
                barbelModsWikiDate={
                  states.long.barbelModsWikiDate ?? states.ultra.barbelModsWikiDate
                }
                barbelModsError={
                  states.long.barbelModsError ?? states.ultra.barbelModsError ?? null
                }
                onChangeDraft={(next) => {
                  if (next.defaultServerId !== settingsDraft.defaultServerId) {
                    setSettingsThemeId(next.defaultServerId);
                  }
                  setSettingsDraft(next);
                }}
                onSelectServerTheme={setSettingsThemeId}
                onChangeProtection={setProtectionDraft}
                onSave={handleSaveSettings}
                onClearLogs={handleClearLogs}
                onOpenProtectionFile={() =>
                  runSafeAction(
                    launcherApi.openProtectionFile(),
                    'Nie udało się otworzyć pliku reguł ochrony.'
                  )
                }
                onOpenExternalUrl={(url) =>
                  runSafeAction(
                    launcherApi.openExternalUrl(url),
                    'Nie udało się otworzyć linku w przeglądarce.'
                  )
                }
                onOpenChangelog={(source, targetVersion) =>
                  openChangelog(source, targetVersion ?? null, displayIsUltra)
                }
                onBrowseProtectionPath={(pickFolder) =>
                  launcherApi.pickProtectionPath(settingsThemeId, pickFolder)
                }
                onRequestFullUninstall={() => setShowFullUninstallModal(true)}
                onRequestRestoreProtectionDefaults={() => setShowRestoreProtectionModal(true)}
                serverStates={states}
                runningCounts={runningCounts}
                anyOperationBusy={anyOperationBusy}
                onRepairExe={(targetServerId) => {
                  const targetProfile =
                    SERVER_PROFILES.find((p) => p.id === targetServerId) ?? selectedProfile;
                  setShowSettings(false);
                  runSafeAction(
                    launcherApi.repairExecutable(targetServerId),
                    `Nie udało się rozpocząć naprawy ${targetProfile.displayName}.`
                  );
                }}
              />
            </div>
          </div>

          {/* Bottom Bar (Windows-clean: pulsing Aktualizacja pill on left, only Ustawienia / Wróć on right) */}
          <div className="relative flex items-center justify-between px-[22px] py-[10px] bg-black/62 shrink-0">
            <div className="flex items-center gap-[9px] min-w-0">
              <div className="flex flex-col leading-tight min-w-0">
                <div className="flex items-center gap-[5px] text-[10.5px] font-semibold whitespace-nowrap">
                  <span className="text-white/76">
                    Windows Native Launcher • v{launcherVersion}
                  </span>
                  <span className="text-white/30">•</span>
                  <span className={launcherStatus.colorClass} title={launcherStatus.tooltip}>
                    {launcherStatus.label}
                  </span>
                </div>
                <span className="text-[9.5px] font-medium text-white/45 whitespace-nowrap">
                  made by @barbeldesign
                </span>
              </div>

              {showBottomUpdatePill && launcherUpdate && (
                <button
                  type="button"
                  disabled={anyOperationBusy}
                  onClick={handleReopenLauncherUpdate}
                  title={`Dostępna nowa wersja launchera v${launcherUpdate.version} — kliknij, aby zaktualizować`}
                  className={`spring-btn flex items-center gap-[4px] h-[22px] px-[8px] rounded-full text-[10px] font-extrabold cursor-pointer disabled:opacity-45 disabled:pointer-events-none whitespace-nowrap ${
                    animOn ? 'anim-update-pill-pulse' : ''
                  }`}
                  style={
                    {
                      backgroundColor: `${themeAccent}26`,
                      border: `1px solid ${themeAccent}cc`,
                      color: themeAccent,
                      '--pill-glow-soft': `${themeAccent}38`,
                      '--pill-glow-strong': `${themeAccent}88`,
                    } as React.CSSProperties
                  }
                >
                  <ArrowDownCircle className="w-[10.5px] h-[10.5px] stroke-[2.4] shrink-0" />
                  <span>Aktualizacja</span>
                </button>
              )}
            </div>

            {/* Center clickable company logo */}
            <button
              type="button"
              onClick={() =>
                runSafeAction(
                  launcherApi.openExternalUrl('https://xxxots.pl'),
                  'Nie udało się otworzyć strony https://xxxots.pl.'
                )
              }
              title="Otwórz stronę https://xxxots.pl"
              className="spring-btn absolute left-1/2 -translate-x-1/2 cursor-pointer focus:outline-none"
            >
              <img
                src="/assets/logo_company.png"
                alt="XXXOTS"
                draggable={false}
                className="h-[28px] w-auto object-contain opacity-95"
              />
            </button>

            {/* Right controls: Ustawienia / Wróć (Napraw .exe moved to Ustawienia -> Aktualizacje) */}
            <div className="flex items-center gap-[6px]">
              <button
                type="button"
                onClick={() => {
                  if (showSettings) {
                    attemptCloseSettings();
                  } else {
                    openSettings();
                  }
                }}
                className="spring-btn flex items-center gap-[5px] h-[25px] px-[10px] rounded-[5px] bg-white/[0.11] hover:bg-white/[0.17] text-[11px] cursor-pointer whitespace-nowrap"
                style={{
                  fontWeight: showSettings ? 700 : 500,
                  color: showSettings ? themeAccent : '#FFFFFF',
                  border: `1px solid ${showSettings ? `${themeAccent}c7` : 'rgba(255,255,255,0.14)'}`,
                }}
              >
                {showSettings ? (
                  <ChevronLeft className="w-[12px] h-[12px]" />
                ) : (
                  <Settings className="w-[11.5px] h-[11.5px]" />
                )}
                <span>{showSettings ? 'Wróć' : 'Ustawienia'}</span>
              </button>
            </div>
          </div>
        </div>

        {/* Full-screen Startup & Self-Updater Overlay (covers entire 880x520 canvas) */}
        {!isReady && (
          <SelfUpdateOverlay
            phase={startupPhase}
            isUltraTheme={settings.defaultServerId === 'ultra'}
            launcherVersion={launcherVersion}
            celebrationVersion={celebrationVersion}
            updateInfo={launcherUpdate}
            progress={selfUpdateProgress}
            canWrite={canSelfUpdateWrite}
            isRetryingOffline={isRetryingOffline}
            animOn={animOn}
            onRetryOffline={() => runStartupCheck(true)}
            onContinueOffline={handleContinueOffline}
            onStartUpdate={handleApplyLauncherUpdate}
            onCancelUpdate={handleCancelLauncherUpdate}
            onSkipUpdate={handleSkipLauncherUpdate}
            onOpenManualRelease={() =>
              runSafeAction(
                launcherApi.openExternalUrl(LAUNCHER_RELEASES_URL),
                'Nie udało się otworzyć strony GitHub Releases.'
              )
            }
            onOpenChangelog={() =>
              openChangelog(
                'launcher',
                launcherUpdate?.version ?? launcherVersion,
                settings.defaultServerId === 'ultra'
              )
            }
          />
        )}

        {/* Dismissible Action Error Banner inside 880x520 canvas */}
        {actionError && (
          <div
            role="alert"
            className="absolute top-[10px] left-1/2 -translate-x-1/2 z-[60] flex items-center gap-[8px] max-w-[640px] px-[12px] py-[7px] rounded-[8px] bg-[#241114]/95 border border-red-400/50 shadow-[0_12px_30px_rgba(0,0,0,0.75)] backdrop-blur-[6px]"
          >
            <AlertTriangle className="w-[14px] h-[14px] text-red-400 shrink-0" />
            <span className="text-[11px] font-medium text-red-100 leading-snug break-words">
              {actionError}
            </span>
            <button
              type="button"
              onClick={clearActionError}
              title="Zamknij komunikat"
              className="flex items-center justify-center w-[20px] h-[20px] rounded-[4px] text-red-200/75 hover:text-white hover:bg-white/10 cursor-pointer shrink-0 transition-colors"
            >
              <X className="w-[12px] h-[12px]" />
            </button>
          </div>
        )}

        {/* Modals inside the 880x520 launcher frame */}
        <ConfirmModal
          open={showUninstallModal}
          title={`Odinstalować ${uninstallProfile.title}?`}
          message={`Usunie folder ${uninstallState.folderName} (pliki gry i ${uninstallState.executableName}) oraz zapisany stan wersji. Tej operacji nie można cofnąć.`}
          confirmLabel="Odinstaluj"
          destructive
          onCancel={() => setShowUninstallModal(false)}
          onConfirm={() => {
            setShowUninstallModal(false);
            runSafeAction(
              launcherApi.uninstallServer(uninstallProfile.id),
              `Nie udało się odinstalować ${uninstallProfile.title}.`
            );
          }}
        />

        <ConfirmModal
          open={removalRequest !== null}
          title={`Usunąć ${removalRequest?.count ?? 0} plików z folderu gry?`}
          message="Tych plików nie ma na liście serwera. To może być normalna duża aktualizacja albo błąd po stronie serwera. Jeśli masz tam własne pliki, anuluj i dodaj je do ochrony w ustawieniach. Nic jeszcze nie zostało usunięte. Przykłady:"
          warningList={removalRequest?.sample}
          confirmLabel="Usuń i kontynuuj"
          destructive
          onCancel={() => setRemovalRequest(null)}
          onConfirm={() => {
            if (!removalRequest) return;
            const { serverId, repair, count } = removalRequest;
            setRemovalRequest(null);
            runSafeAction(
              repair
                ? launcherApi.repairExecutable(serverId, count)
                : launcherApi.startUpdate(serverId, count),
              'Nie udało się wznowić aktualizacji.'
            );
          }}
        />

        <ConfirmModal
          open={actionNotice !== null}
          title="Zachowano Twoje pliki"
          message={actionNotice ?? ''}
          confirmLabel="OK"
          cancelLabel="Zamknij"
          onCancel={() => setActionNotice(null)}
          onConfirm={() => setActionNotice(null)}
        />

        <ConfirmModal
          open={showDiscardModal}
          title="Niezapisane zmiany"
          message="Czy na pewno chcesz wyjść z ustawień bez zapisywania zmian?"
          confirmLabel="Tak, wyjdź"
          cancelLabel="Nie"
          destructive
          onCancel={() => setShowDiscardModal(false)}
          onConfirm={() => {
            setShowDiscardModal(false);
            finishCloseSettings();
          }}
        />

        <ConfirmModal
          open={showFullUninstallModal}
          title="Pełne odinstalowanie XXXOTS Launcher"
          message="Ta operacja trwale i bezpowrotnie usunie wszystko z Twojego komputera:"
          warningList={[
            'Oba zainstalowane serwery (XXXOTS-OTClient oraz XXXOTSULTRA-OTClient)',
            'Zapisane dane XXXOTS w %APPDATA% / %LOCALAPPDATA% (wyłącznie katalogi XXXOTS — bez innych serwerów OTClient)',
            'Konfiguracje, reguły ochrony oraz sam plik launchera .exe (pusty folder XXXOTS także zostanie usunięty)',
          ]}
          confirmLabel="Usuń wszystko na stałe"
          cancelLabel="Anuluj"
          destructive
          onCancel={() => setShowFullUninstallModal(false)}
          onConfirm={() => {
            setShowFullUninstallModal(false);
            runSafeAction(
              launcherApi.fullUninstall(),
              'Nie udało się wykonać pełnego odinstalowania.'
            );
          }}
        />

        {/* BarbelMods Disable Cleanup 3-Choice Modal (Per-Server Aware) */}
        {showBarbelModsCleanupModal && (() => {
          const targetLabel = formatBarbelModsServerList(pendingBarbelModsDisableServers);
          const willRemoveSharedRules = shouldRemoveSharedBarbelModsProtection(settingsDraft);
          const targetRunning = pendingBarbelModsDisableServers.reduce(
            (acc, sid) => acc + runningCounts[sid],
            0
          );

          return (
            <div
              className="absolute inset-0 z-50 flex items-center justify-center bg-black/72 backdrop-blur-[3px] p-4"
              onClick={() => {
                if (!isApplyingBarbelModsCleanup) setPendingBarbelModsDisableServers([]);
              }}
            >
              <div
                className="w-full max-w-[468px] rounded-[12px] bg-[#121318] border border-white/15 shadow-[0_24px_60px_rgba(0,0,0,0.85)] overflow-hidden"
                onClick={(e) => e.stopPropagation()}
              >
                <div className="flex items-start gap-3 px-5 pt-4 pb-3 border-b border-white/10">
                  <div
                    className="flex items-center justify-center w-9 h-9 rounded-[8px] shrink-0"
                    style={{
                      backgroundColor: 'rgba(245, 158, 11, 0.18)',
                      border: '1px solid rgba(251, 191, 36, 0.5)',
                      color: '#FCD34D',
                    }}
                  >
                    <Package className="w-4 h-4" />
                  </div>
                  <div className="flex-1 min-w-0">
                    <h3 className="text-[13.5px] font-extrabold text-white tracking-tight">
                      Usunąć pozostałości BarbelMods ({targetLabel})?
                    </h3>
                    <p className="mt-1 text-[11px] text-white/68 leading-relaxed">
                      Wyłączasz aktualizacje BarbelMods dla{' '}
                      <span className="font-semibold text-white">{targetLabel}</span>. Wybierz, czy
                      chcesz usunąć pliki nakładki
                      {willRemoveSharedRules ? ' oraz jej reguły ochrony' : ''} i przywrócić
                      oryginalny klient admina, czy pozostawić obecne pliki na dysku.
                    </p>
                  </div>
                </div>

                <div className="flex flex-col gap-[7px] px-5 py-3.5 bg-black/30">
                  <button
                    type="button"
                    disabled={targetRunning > 0 || isApplyingBarbelModsCleanup}
                    onClick={() => handleConfirmBarbelModsDisable(true)}
                    className="spring-btn flex items-center justify-between w-full px-3.5 py-2.5 rounded-[7px] text-left cursor-pointer bg-red-500/15 hover:bg-red-500/24 border border-red-400/45 disabled:opacity-40 disabled:cursor-not-allowed"
                  >
                    <div className="flex flex-col gap-[2px]">
                      <span className="text-[11.5px] font-bold text-red-200">
                        Tak, usuń i przywróć
                      </span>
                      <span className="text-[9.8px] text-red-100/72 leading-snug">
                        {targetRunning > 0
                          ? `Zamknij otwarte okna ${targetLabel}, aby bezpiecznie usunąć pliki BarbelMods.`
                          : willRemoveSharedRules
                            ? `Usuwa mods/barbel_mods, mods/xxxotsrc.lua (${targetLabel}) oraz reguły ochrony BarbelMods i przywraca oryginalny plik serwera.`
                            : `Usuwa mods/barbel_mods i mods/xxxotsrc.lua tylko dla ${targetLabel} (reguły ochrony zostają dla drugiego serwera).`}
                        {targetRunning === 0 &&
                          ' Twoje własne i zmienione pliki trafią do kopii obok launchera.'}
                      </span>
                    </div>
                  </button>

                  <button
                    type="button"
                    disabled={isApplyingBarbelModsCleanup}
                    onClick={() => handleConfirmBarbelModsDisable(false)}
                    className="spring-btn flex items-center justify-between w-full px-3.5 py-2.5 rounded-[7px] text-left cursor-pointer disabled:opacity-45"
                    style={{
                      backgroundColor: `${themeAccent}20`,
                      border: `1px solid ${themeAccent}68`,
                    }}
                  >
                    <div className="flex flex-col gap-[2px]">
                      <span className="text-[11.5px] font-bold text-white">
                        Nie, zostaw pliki
                      </span>
                      <span className="text-[9.8px] text-white/65 leading-snug">
                        Wyłącza tylko automatyczne pobieranie aktualizacji BarbelMods dla{' '}
                        {targetLabel}. Pliki na dysku zostają bez zmian.
                      </span>
                    </div>
                  </button>

                  <div className="flex justify-end pt-1">
                    <button
                      type="button"
                      disabled={isApplyingBarbelModsCleanup}
                      onClick={() => setPendingBarbelModsDisableServers([])}
                      className="px-3.5 py-1.5 rounded-[6px] text-[11px] font-semibold bg-white/10 hover:bg-white/16 text-white/88 border border-white/14 cursor-pointer whitespace-nowrap disabled:opacity-45"
                    >
                      Anuluj
                    </button>
                  </div>
                </div>
              </div>
            </div>
          );
        })()}

        {/* Contextual 3-Choice Modal for Restoring Default Protection Rules (lifted out of transformed Settings layer) */}
        {showRestoreProtectionModal && (
          <div
            className="absolute inset-0 z-50 flex items-center justify-center bg-black/72 backdrop-blur-[3px] p-4"
            onClick={() => setShowRestoreProtectionModal(false)}
          >
            <div
              className="w-full max-w-[440px] rounded-[12px] bg-[#121318] border border-white/15 shadow-[0_24px_60px_rgba(0,0,0,0.85)] overflow-hidden"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="flex items-start gap-3 px-5 pt-4 pb-3 border-b border-white/10">
                <div
                  className="flex items-center justify-center w-9 h-9 rounded-[8px] shrink-0"
                  style={{
                    backgroundColor: `${themeAccent}24`,
                    border: `1px solid ${themeAccent}75`,
                    color: themeAccent,
                  }}
                >
                  <RotateCcw className="w-4 h-4" />
                </div>
                <div className="flex-1 min-w-0">
                  <h3 className="text-[13.5px] font-extrabold text-white tracking-tight">
                    Przywrócić domyślne wyjątki ochrony?
                  </h3>
                  <p className="mt-1 text-[11px] text-white/68 leading-relaxed">
                    Wybierz, czy chcesz zachować swoje własne dopisane ścieżki, czy wyczyścić całą
                    listę i wstawić czyste reguły podstawowe launchera.
                  </p>
                </div>
              </div>

              <div className="flex flex-col gap-[7px] px-5 py-3.5 bg-black/30">
                <button
                  type="button"
                  onClick={restoreProtectionKeepCustom}
                  className="spring-btn flex items-center justify-between w-full px-3.5 py-2.5 rounded-[7px] text-left cursor-pointer"
                  style={{
                    backgroundColor: `${themeAccent}22`,
                    border: `1px solid ${themeAccent}70`,
                  }}
                >
                  <div className="flex flex-col">
                    <span className="text-[11.5px] font-bold text-white">
                      Przywróć domyślne i zostaw własne
                    </span>
                    <span className="text-[9.8px] text-white/62">
                      Dopisze brakujące reguły podstawowe, zachowując Twoje własne wpisy.
                    </span>
                  </div>
                </button>

                <button
                  type="button"
                  onClick={restoreProtectionClearCustom}
                  className="spring-btn flex items-center justify-between w-full px-3.5 py-2.5 rounded-[7px] text-left cursor-pointer bg-red-500/14 hover:bg-red-500/22 border border-red-400/40"
                >
                  <div className="flex flex-col">
                    <span className="text-[11.5px] font-bold text-red-200">
                      Przywróć domyślne i usuń własne
                    </span>
                    <span className="text-[9.8px] text-red-200/70">
                      Wyczyści wszystkie własne reguły i przywróci fabryczną listę launchera.
                    </span>
                  </div>
                </button>

                <div className="flex justify-end pt-1">
                  <button
                    type="button"
                    onClick={() => setShowRestoreProtectionModal(false)}
                    className="px-3.5 py-1.5 rounded-[6px] text-[11px] font-semibold bg-white/10 hover:bg-white/16 text-white/88 border border-white/14 cursor-pointer whitespace-nowrap"
                  >
                    Anuluj
                  </button>
                </div>
              </div>
            </div>
          </div>
        )}

        {/* Embedded Changelog Modal (highest z-index inside 880x520 frame, works over SelfUpdateOverlay & Settings) */}
        <ChangelogModal
          request={changelogRequest}
          loadState={changelogLoadState}
          animOn={animOn}
          onRetry={() => {
            if (changelogRequest) {
              void loadChangelog(changelogRequest.source, changelogRequest.targetVersion, true);
            }
          }}
          onOpenGitHub={openFullChangelogGitHub}
          onClose={closeChangelogModal}
        />
      </div>
    </div>
  );

  if (inTauri) {
    return launcherShell;
  }

  return (
    <div className="min-h-screen w-screen bg-[#07080B] flex items-center justify-center p-4 overflow-auto">
      {launcherShell}
    </div>
  );
}
