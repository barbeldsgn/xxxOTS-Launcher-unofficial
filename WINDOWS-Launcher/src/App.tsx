import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  ChevronDown,
  ChevronLeft,
  ChevronUp,
  FolderOpen,
  Minus,
  RefreshCw,
  Settings,
  Terminal,
  Trash2,
  Wrench,
  X,
} from 'lucide-react';
import {
  DEFAULT_LAUNCHER_SETTINGS,
  LauncherSettings,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  UpdateProgressPayload,
  protectionEqual,
  settingsEqual,
} from './types/launcher';
import { isTauriRuntime, launcherApi, subscribeLauncherEvents } from './services/bridge';
import { ServerTile } from './components/ServerTile';
import { MainActionButton } from './components/MainActionButton';
import { InlineSettingsView } from './components/InlineSettingsView';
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
    isChecking: true,
    errorText: null,
    needsUpdate: true,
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
  const [runningCounts, setRunningCounts] = useState<RunningCounts>({ long: 0, ultra: 0 });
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
  const [showLogs, setShowLogs] = useState(false);
  const [logs, setLogs] = useState<LogLine[]>([]);

  const [showUninstallModal, setShowUninstallModal] = useState(false);
  const [showFullUninstallModal, setShowFullUninstallModal] = useState(false);
  const [showDiscardModal, setShowDiscardModal] = useState(false);

  const logEndRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    let unlisten: (() => void) | null = null;
    let mounted = true;

    (async () => {
      unlisten = await subscribeLauncherEvents({
        onStateUpdate: (serverId, nextState) => {
          if (!mounted) return;
          setStates((prev) => ({ ...prev, [serverId]: nextState }));
        },
        onProgress: (payload) => {
          if (!mounted) return;
          setProgress(payload);
        },
        onRunningCounts: (counts) => {
          if (!mounted) return;
          setRunningCounts(counts);
        },
        onLog: (line) => {
          if (!mounted) return;
          setLogs((prev) => [...prev.slice(-249), line]);
        },
        onCompleted: (serverId) => {
          if (!mounted) return;
          setRecentlyCompletedId(serverId);
          setTimeout(() => {
            setRecentlyCompletedId((cur) => (cur === serverId ? null : cur));
          }, 1400);
        },
      });

      const initial = await launcherApi.getInitialState();
      if (!mounted) return;
      setSettings(initial.settings);
      setSettingsDraft(initial.settings);
      setSelectedId(initial.settings.defaultServerId === 'ultra' ? 'ultra' : 'long');
      setStates(initial.states);
      setRunningCounts(initial.runningCounts);
      setProtectionMeta(initial.protection);
      setProtectionDraft(initial.protection.local);
      setLogs(initial.logs);

      launcherApi.refreshAll();
    })();

    return () => {
      mounted = false;
      unlisten?.();
    };
  }, []);

  useEffect(() => {
    if (showLogs) {
      logEndRef.current?.scrollIntoView({ behavior: 'auto' });
    }
  }, [logs, showLogs]);

  const hasUnsavedOptions =
    !settingsEqual(settingsDraft, settings) ||
    !protectionEqual(protectionDraft, protectionMeta.local);

  const openSettings = useCallback(() => {
    setSettingsDraft(settings);
    setProtectionDraft(protectionMeta.local);
    setSettingsThemeId(selectedId);
    setShowSettings(true);
  }, [settings, protectionMeta.local, selectedId]);

  const attemptCloseSettings = useCallback(() => {
    if (hasUnsavedOptions) {
      setShowDiscardModal(true);
    } else {
      setShowSettings(false);
    }
  }, [hasUnsavedOptions]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        if (showFullUninstallModal) {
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
    showSettings,
    showDiscardModal,
    showUninstallModal,
    showFullUninstallModal,
    attemptCloseSettings,
  ]);

  const handleToggleLogs = async () => {
    const next = !showLogs;
    setShowLogs(next);
    await launcherApi.setLogDrawerOpen(next);
  };

  const handleSaveSettings = async () => {
    await launcherApi.saveSettings(settingsDraft);
    const updatedProtection = await launcherApi.saveLocalProtection(protectionDraft);
    setSettings(settingsDraft);
    setProtectionMeta(updatedProtection);
    setProtectionDraft(updatedProtection.local);
    setShowSettings(false);
  };

  const selectedProfile =
    SERVER_PROFILES.find((p) => p.id === selectedId) ?? SERVER_PROFILES[0];
  const selectedState = states[selectedId];
  const runCnt = runningCounts[selectedId];
  const totalRunning = runningCounts.long + runningCounts.ultra;
  const isUltra = selectedProfile.isUltra;
  const displayIsUltra = showSettings ? settingsThemeId === 'ultra' : isUltra;
  const animOn = settings.enableAnimations;
  const isAnyChecking = states.long.isChecking || states.ultra.isChecking;
  const isInstalled = selectedState.hasClientFiles || selectedState.hasExecutable;
  const canUninstall = isInstalled && !progress.isBusy && runCnt === 0;
  const themeAccent = displayIsUltra ? '#7DF040' : '#F0B847';
  const refreshBg = isUltra ? '#22A83B' : '#EA7C14';

  const launcherShell = (
    <div
      className={`relative flex flex-col bg-black overflow-hidden ${
        !animOn ? 'anim-disabled' : ''
      } ${!inTauri ? 'rounded-[10px] shadow-[0_24px_70px_rgba(0,0,0,0.85)] border border-white/12' : ''}`}
      style={{
        width: 880,
        height: showLogs ? 708 : 552,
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
            onClick={() => launcherApi.minimizeWindow()}
            title="Minimalizuj"
            className="flex items-center justify-center w-[32px] h-[24px] rounded-[4px] text-white/65 hover:text-white hover:bg-white/10 cursor-pointer transition-colors"
          >
            <Minus className="w-[13px] h-[13px]" />
          </button>
          <button
            type="button"
            onClick={() => launcherApi.closeWindow()}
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

        {/* Main Content + Bottom Bar Stack */}
        <div className="relative z-10 flex flex-col w-full h-full">
          {/* Upper Stage (Main View <-> Inline Settings View) */}
          <div className="relative flex-1 min-h-0">
            {/* Main Launcher View */}
            <div
              className="spring-view absolute inset-0 flex items-center gap-[18px] px-[22px] pt-[16px] pb-[14px]"
              style={{
                opacity: showSettings ? 0 : 1,
                transform: showSettings && animOn ? 'scale(0.955)' : 'scale(1)',
                filter: showSettings && animOn ? 'blur(6px)' : 'none',
                pointerEvents: showSettings ? 'none' : 'auto',
              }}
            >
              {/* Left Server Tile (XXXOTS Long) */}
              <ServerTile
                profile={SERVER_PROFILES[0]}
                state={states.long}
                runningCount={runningCounts.long}
                isSelected={selectedId === 'long'}
                animOn={animOn && !showSettings}
                onSelect={() => setSelectedId('long')}
              />

              {/* Center Column */}
              <div className="flex flex-col items-center flex-1 h-full min-w-0">
                {/* Sliding / Blurring Central Logo */}
                <div className="relative w-[280px] h-[162px] mt-[6px] overflow-visible flex items-center justify-center pointer-events-none">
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
                <div className="mt-[8px]">
                  <MainActionButton
                    profile={selectedProfile}
                    state={selectedState}
                    isBusy={progress.isBusy && progress.serverId === selectedProfile.id}
                    isRecentlyCompleted={recentlyCompletedId === selectedProfile.id}
                    progressValue={progress.progressValue}
                    downloadedBytes={progress.downloadedBytes}
                    totalBytes={progress.totalBytes}
                    speedMBps={progress.speedMBps}
                    statusText={progress.label}
                    runningCount={runCnt}
                    animOn={animOn && !showSettings}
                    onCancel={() => launcherApi.cancelUpdate()}
                    onTap={() => {
                      if (selectedState.needsUpdate) {
                        launcherApi.startUpdate(selectedProfile.id);
                      } else {
                        launcherApi.launchClient(selectedProfile.id);
                      }
                    }}
                  />
                </div>

                <div className="flex-1 min-h-[8px]" />

                {/* Center Bottom Utility Controls: Odśwież + Folder / Odinstaluj */}
                <div className="flex flex-col items-center gap-[7px] pb-[10px]">
                  <button
                    type="button"
                    disabled={progress.isBusy || isAnyChecking}
                    onClick={() => launcherApi.refreshAll()}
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
                      onClick={() => launcherApi.openServerFolder(selectedProfile.id)}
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
              <ServerTile
                profile={SERVER_PROFILES[1]}
                state={states.ultra}
                runningCount={runningCounts.ultra}
                isSelected={selectedId === 'ultra'}
                animOn={animOn && !showSettings}
                onSelect={() => setSelectedId('ultra')}
              />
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
                draft={settingsDraft}
                savedSettings={settings}
                protectionDraft={protectionDraft}
                savedProtection={protectionMeta.local}
                protectionMeta={protectionMeta}
                anyClientRunning={totalRunning > 0 || progress.isBusy}
                animOn={animOn}
                onChangeDraft={(next) => {
                  if (next.defaultServerId !== settingsDraft.defaultServerId) {
                    setSettingsThemeId(next.defaultServerId);
                  }
                  setSettingsDraft(next);
                }}
                onSelectServerTheme={setSettingsThemeId}
                onChangeProtection={setProtectionDraft}
                onSave={handleSaveSettings}
                onOpenProtectionFile={() => launcherApi.openProtectionFile()}
                onRequestFullUninstall={() => setShowFullUninstallModal(true)}
              />
            </div>
          </div>

          {/* Bottom Bar (Windows-clean: NO Chroń .app, NO Sync C++) */}
          <div className="relative flex items-center justify-between px-[22px] py-[10px] bg-black/62 shrink-0">
            <div className="flex flex-col leading-tight">
              <span className="text-[10.5px] font-semibold text-white/76">
                Windows Native Launcher • v3.0
              </span>
              <span className="text-[9.5px] font-medium text-white/45">
                made by @barbeldesign
              </span>
            </div>

            {/* Center clickable company logo */}
            <button
              type="button"
              onClick={() => launcherApi.openExternalUrl('https://xxxots.pl')}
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

            {/* Right controls: Ustawienia / Wróć + Napraw .exe + Log */}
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

              <button
                type="button"
                disabled={progress.isBusy || runCnt > 0}
                onClick={() => launcherApi.repairExecutable(selectedProfile.id)}
                title={
                  runCnt > 0
                    ? `Zamknij uruchomione okna ${selectedProfile.title}, aby naprawić ${selectedState.executableName}`
                    : `Weryfikuje SHA-256 i naprawia ${selectedState.executableName} oraz brakujące pliki gry`
                }
                className="spring-btn flex items-center gap-[5px] h-[25px] px-[10px] rounded-[5px] bg-white/[0.11] hover:bg-cyan-400/20 border border-white/14 hover:border-cyan-400/50 text-[11px] font-medium text-white disabled:opacity-45 disabled:pointer-events-none cursor-pointer whitespace-nowrap"
              >
                <Wrench className="w-[11px] h-[11px]" />
                <span>Napraw .exe</span>
              </button>

              <button
                type="button"
                onClick={handleToggleLogs}
                className="spring-btn flex items-center gap-[4px] h-[25px] px-[10px] rounded-[5px] bg-white/[0.11] hover:bg-white/[0.17] border border-white/14 text-[11px] font-medium text-white cursor-pointer whitespace-nowrap"
              >
                <span>Log</span>
                {showLogs ? (
                  <ChevronUp className="w-[11px] h-[11px]" />
                ) : (
                  <ChevronDown className="w-[11px] h-[11px]" />
                )}
              </button>
            </div>
          </div>
        </div>

        {/* Modals inside the 880x520 launcher frame */}
        <ConfirmModal
          open={showUninstallModal}
          title={`Odinstalować ${selectedProfile.title}?`}
          message={`Usunie folder ${selectedState.folderName} (pliki gry i ${selectedState.executableName}) oraz zapisany stan wersji. Tej operacji nie można cofnąć.`}
          confirmLabel="Odinstaluj"
          destructive
          onCancel={() => setShowUninstallModal(false)}
          onConfirm={() => {
            setShowUninstallModal(false);
            launcherApi.uninstallServer(selectedProfile.id);
          }}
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
            setShowSettings(false);
          }}
        />

        <ConfirmModal
          open={showFullUninstallModal}
          title="Pełne odinstalowanie XXXOTS Launcher"
          message="Ta operacja trwale i bezpowrotnie usunie wszystko z Twojego komputera:"
          warningList={[
            'Oba zainstalowane serwery (XXXOTS-OTClient oraz XXXOTSULTRA-OTClient)',
            'Zapisane ustawienia postaci, hotkeys, minimapy i lootlisty (%APPDATA% / %LOCALAPPDATA%)',
            'Konfiguracje, reguły ochrony, cały folder XXXOTS oraz sam plik launchera .exe',
          ]}
          confirmLabel="Usuń wszystko na stałe"
          cancelLabel="Anuluj"
          destructive
          onCancel={() => setShowFullUninstallModal(false)}
          onConfirm={() => {
            setShowFullUninstallModal(false);
            launcherApi.fullUninstall();
          }}
        />
      </div>

      {/* Collapsible 156px Log Drawer matching main.swift */}
      {showLogs && (
        <div className="flex flex-col w-[880px] h-[156px] bg-[#0D0D0F] border-t border-white/14 shrink-0">
          <div className="flex items-center justify-between px-[18px] pt-[8px] pb-[4px] shrink-0">
            <div className="flex items-center gap-[5px] text-white/65">
              <Terminal className="w-[11px] h-[11px]" />
              <span className="text-[10.5px] font-semibold">Log launchera</span>
            </div>
            <span className="font-mono-tabular text-[10px] text-white/40">
              {logs.length} wpisów
            </span>
          </div>

          <div className="flex-1 overflow-y-auto px-[18px] py-[6px] flex flex-col gap-[2px]">
            {logs.map((line) => (
              <div
                key={line.id}
                className="selectable-text font-mono-tabular text-[10.5px] text-white/90 leading-snug break-all"
              >
                {line.text}
              </div>
            ))}
            <div ref={logEndRef} />
          </div>
        </div>
      )}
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
