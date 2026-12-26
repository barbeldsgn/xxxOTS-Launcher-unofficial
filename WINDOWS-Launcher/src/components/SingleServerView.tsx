import React from 'react';
import { FolderOpen, Package, RefreshCw, ShieldCheck, Trash2 } from 'lucide-react';
import {
  RunningClientBreakdown,
  ServerProfile,
  ServerRuntimeState,
  formatBytes,
  formatWindowsCount,
} from '../types/launcher';
import { BarbelModsDisplayTone, resolveBarbelModsDisplay } from '../utils/barbelMods';
import { MainActionButton } from './MainActionButton';
import { OnlineBadge } from './OnlineBadge';
import { RadarDot } from './RadarDot';

const BARBEL_TONE_COLORS: Record<BarbelModsDisplayTone, string> = {
  neutral: 'rgba(255, 255, 255, 0.75)',
  info: '#61AFFF',
  warning: '#F59E0B',
  danger: '#F87171',
  muted: 'rgba(251, 191, 36, 0.8)',
};

function splitDateTimeParts(raw: string): { date: string; time: string } | null {
  const trimmed = raw.trim();
  const match = trimmed.match(/^(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}(?::\d{2})?)$/);
  if (!match) return null;
  return { date: match[1], time: match[2] };
}

const DateTimeValue: React.FC<{ value: string; className?: string }> = ({
  value,
  className = '',
}) => {
  const parts = splitDateTimeParts(value);
  if (!parts) {
    return <span className={className}>{value}</span>;
  }
  return (
    <span className={`inline-flex items-center whitespace-nowrap ${className}`}>
      <span>{parts.date}</span>
      <span className="mx-[4px] text-white/40 font-normal select-none">·</span>
      <span>{parts.time}</span>
    </span>
  );
};

interface SingleServerViewProps {
  profile: ServerProfile;
  state: ServerRuntimeState;
  enableBarbelMods: boolean;
  running: RunningClientBreakdown;
  isBusy: boolean;
  isRecentlyCompleted: boolean;
  progressValue: number;
  downloadedBytes: number;
  totalBytes: number;
  speedMBps: number;
  statusText: string;
  anyOperationBusy: boolean;
  isAnyChecking: boolean;
  isInstalled: boolean;
  canUninstall: boolean;
  animOn: boolean;
  enterAnimClass?: string;
  centerAnimClass?: string;
  utilsAnimClass?: string;
  dockAnimClass?: string;
  onTapMain: () => void;
  onRightTapMain: () => void;
  onCancelUpdate: () => void;
  onRefresh: () => void;
  onOpenFolder: () => void;
  onRequestUninstall: () => void;
  onOpenUpdateChangelog: () => void;
}

export const SingleServerView: React.FC<SingleServerViewProps> = ({
  profile,
  state,
  enableBarbelMods,
  running,
  isBusy,
  isRecentlyCompleted,
  progressValue,
  downloadedBytes,
  totalBytes,
  speedMBps,
  statusText,
  anyOperationBusy,
  isAnyChecking,
  isInstalled,
  canUninstall,
  animOn,
  enterAnimClass = '',
  centerAnimClass = '',
  utilsAnimClass = '',
  dockAnimClass = '',
  onTapMain,
  onRightTapMain,
  onCancelUpdate,
  onRefresh,
  onOpenFolder,
  onRequestUninstall,
  onOpenUpdateChangelog,
}) => {
  const isUltra = profile.isUltra;
  const accentColor = isUltra ? '#7DF040' : '#F0B847';
  const accentGlow = isUltra ? 'rgba(125, 240, 64, 0.28)' : 'rgba(240, 184, 71, 0.28)';
  const refreshBg = isUltra ? '#22A83B' : '#EA7C14';
  const totalRunning = running.modded + running.clean;
  const cleanOnlyRunning = running.clean > 0 && running.modded === 0;
  const mcAccentColor = cleanOnlyRunning ? '#FFFFFF' : accentColor;
  const logoSrc = isUltra ? '/assets/icon_ultra.png' : '/assets/logo_long.png';

  const statusInfo = (() => {
    if (state.isChecking) return { text: 'Sprawdzanie...', color: '#22D3EE' };
    if (state.errorText) return { text: state.errorText, color: '#EF4444' };
    if (!state.hasClientFiles) return { text: 'Do pobrania', color: '#FB923C' };
    if (state.needsUpdate) return { text: 'Aktualizacja', color: '#FACC15' };
    if (totalRunning > 0) {
      return {
        text: `W grze (${totalRunning} MC)`,
        color: mcAccentColor,
      };
    }
    return { text: 'Aktualny', color: '#59E66B' };
  })();

  const clientSizeText = state.remoteSizeMb ? `~${state.remoteSizeMb} MB` : '—';
  const showPatchDelta = state.deltaFilesCount > 0 && state.hasClientFiles;
  const barbelDisplay = resolveBarbelModsDisplay(state, enableBarbelMods);

  const mcBreakdownTitle =
    totalRunning > 0
      ? `Aktywne okna: ${formatWindowsCount(totalRunning)} (BarbelMods: ${running.modded}, Czysty klient: ${running.clean})`
      : undefined;

  return (
    <div className="relative flex flex-col items-center w-full h-full px-[22px] pt-[5px] pb-[9px]">
      {/* Subtle atmospheric center vignette so full artwork breathes on left & right */}
      <div
        className="absolute inset-0 pointer-events-none"
        style={{
          background:
            'radial-gradient(ellipse 68% 72% at 50% 42%, rgba(0, 0, 0, 0.34) 0%, rgba(0, 0, 0, 0.08) 60%, rgba(0, 0, 0, 0.28) 100%)',
        }}
      />

      {/* Top Centered Hero: Slightly Larger Logo + Server Title + Subtitle + Online Capsule */}
      <div
        className={`relative z-10 flex flex-col items-center text-center shrink-0 ${enterAnimClass}`}
      >
        <div className="relative flex items-center justify-center w-[118px] h-[94px] pointer-events-none">
          {/* Soft ambient aura behind owl emblem */}
          <div
            className={`absolute inset-[4px] rounded-full blur-[18px] pointer-events-none ${
              animOn ? 'anim-hero-aura' : ''
            }`}
            style={{
              background: `radial-gradient(circle, ${accentColor}52 0%, ${accentColor}16 58%, transparent 78%)`,
            }}
          />
          <img
            src={logoSrc}
            alt={profile.title}
            draggable={false}
            className="relative h-[94px] w-auto object-contain"
            style={{
              transform: isUltra ? 'scale(1.14)' : 'scale(1.03)',
              filter: `drop-shadow(0 5px 12px rgba(0, 0, 0, 0.72)) drop-shadow(0 0 12px ${accentColor}38)`,
            }}
          />
        </div>

        <h1
          className="mt-[1px] text-[20px] font-extrabold tracking-[0.4px] leading-tight select-none"
          style={{
            color: accentColor,
            textShadow: `0 2px 10px rgba(0, 0, 0, 0.75), 0 0 14px ${accentColor}44`,
          }}
        >
          {profile.title}
        </h1>

        <span className="mt-[1px] text-[12px] font-bold text-white/88 tracking-[0.15px] leading-snug select-none">
          {profile.subtitleLine1}
        </span>

        <div className="mt-[4px]">
          <OnlineBadge count={state.onlinePlayers} animOn={animOn} variant="capsule" />
        </div>
      </div>

      {/* Snug MainActionButton directly below Online badge (eliminates dead void above Graj) */}
      <div className={`relative z-20 mt-[10px] shrink-0 ${centerAnimClass}`}>
        <MainActionButton
          profile={profile}
          state={state}
          enableBarbelMods={enableBarbelMods}
          isBusy={isBusy}
          isRecentlyCompleted={isRecentlyCompleted}
          progressValue={progressValue}
          downloadedBytes={downloadedBytes}
          totalBytes={totalBytes}
          speedMBps={speedMBps}
          statusText={statusText}
          runningCount={totalRunning}
          animOn={animOn}
          onCancel={onCancelUpdate}
          onTap={onTapMain}
          onRightTap={onRightTapMain}
          onOpenUpdateChangelog={onOpenUpdateChangelog}
        />
      </div>

      {/* Dynamically centered utility controls: always equidistant between MainActionButton & Bottom Dock (even when drawer expands!) */}
      <div className="relative z-10 flex-1 w-full min-h-[36px] flex items-center justify-center">
        <div className={`flex items-center justify-center gap-[8px] ${utilsAnimClass}`}>
          <button
            type="button"
            disabled={anyOperationBusy || isAnyChecking}
            onClick={onRefresh}
            className="spring-btn flex items-center justify-center gap-[5px] min-w-[96px] h-[27px] px-[13px] rounded-[6px] text-white text-[11.5px] font-semibold cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed whitespace-nowrap"
            style={{
              backgroundColor: refreshBg,
              boxShadow: `0 1px 8px ${refreshBg}6e`,
            }}
          >
            <RefreshCw
              className={`w-[11.5px] h-[11.5px] ${
                isAnyChecking && animOn ? 'anim-spin-fast' : ''
              }`}
            />
            <span>Odśwież</span>
          </button>

          <button
            type="button"
            onClick={onOpenFolder}
            className="spring-btn flex items-center justify-center gap-[5px] min-w-[84px] h-[27px] px-[12px] rounded-[6px] bg-black/52 hover:bg-white/[0.16] border border-white/18 text-[11.5px] font-medium text-white cursor-pointer whitespace-nowrap backdrop-blur-[3px]"
          >
            <FolderOpen className="w-[11.5px] h-[11.5px]" />
            <span>Folder</span>
          </button>

          {isInstalled && (
            <button
              type="button"
              disabled={!canUninstall}
              onClick={onRequestUninstall}
              title={
                totalRunning > 0
                  ? `Zamknij uruchomione okna ${profile.title}, aby odinstalować klienta`
                  : `Odinstaluj ${profile.title} (usuwa folder ${state.folderName})`
              }
              className="spring-btn flex items-center justify-center gap-[5px] min-w-[92px] h-[27px] px-[12px] rounded-[6px] bg-black/52 hover:bg-red-500/22 border border-white/18 text-[11.5px] font-medium cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed whitespace-nowrap backdrop-blur-[3px]"
              style={{
                color: canUninstall ? '#FF7A7A' : 'rgba(255, 255, 255, 0.45)',
              }}
            >
              <Trash2 className="w-[11.5px] h-[11.5px]" />
              <span>Odinstaluj</span>
            </button>
          )}
        </div>
      </div>

      {/* Bottom Wide Glass Telemetry Dock (2-tier when BarbelMods visible) */}
      <div
        className={`relative z-10 flex flex-col w-[832px] max-w-full rounded-[10px] bg-black/62 backdrop-blur-[6px] shrink-0 overflow-hidden ${dockAnimClass}`}
        style={{
          border: `1.2px solid ${accentColor}9e`,
          boxShadow: `0 0 18px ${accentGlow}, inset 0 1px 0 rgba(255, 255, 255, 0.08)`,
        }}
      >
        {/* Tier 1: Core Client Telemetry (5 columns) */}
        <div
          className={`flex items-center w-full px-[8px] ${
            barbelDisplay.visible ? 'h-[50px]' : 'h-[56px]'
          }`}
        >
        {/* 1. Status */}
        <div
          className="flex flex-col items-center justify-center gap-[3px] flex-[0.95] min-w-0 px-[6px]"
          title={mcBreakdownTitle}
        >
          <span className="text-[11px] font-semibold text-white/60 leading-none whitespace-nowrap">
            Status
          </span>
          <div className="flex items-center justify-center gap-[6px] min-w-0">
            <RadarDot color={statusInfo.color} pulse animOn={animOn} size={9} />
            <span
              className={`text-[12.5px] font-bold whitespace-nowrap tabular-nums truncate ${
                animOn ? 'anim-radar-text' : ''
              }`}
              style={
                {
                  color: statusInfo.color,
                  '--radar-glow-soft': `${statusInfo.color}33`,
                  '--radar-glow-strong': `${statusInfo.color}cc`,
                } as React.CSSProperties
              }
            >
              {statusInfo.text}
            </span>
          </div>
        </div>

        <div className="w-[1px] h-[30px] bg-white/12 shrink-0" />

        {/* 2. Wersja */}
        <div className="flex flex-col items-center justify-center gap-[3px] flex-[0.8] min-w-0 px-[6px]">
          <span className="text-[11px] font-semibold text-white/60 leading-none whitespace-nowrap">
            Wersja
          </span>
          <span className="font-mono-tabular text-[12.5px] font-bold text-white whitespace-nowrap truncate">
            {state.remoteVersion ?? '—'}
          </span>
        </div>

        <div className="w-[1px] h-[30px] bg-white/12 shrink-0" />

        {/* 3. Rozmiar klienta (+ Patch size when update available) */}
        <div className="flex flex-col items-center justify-center gap-[2px] flex-[1.08] min-w-0 px-[6px]">
          <span className="text-[11px] font-semibold text-white/60 leading-none whitespace-nowrap">
            {showPatchDelta ? 'Rozmiar / Patch' : 'Rozmiar klienta'}
          </span>
          <div className="flex items-center justify-center gap-[5px] min-w-0">
            <span className="font-mono-tabular text-[12.5px] font-bold text-white whitespace-nowrap">
              {clientSizeText}
            </span>
            {showPatchDelta && (
              <span
                className="font-mono-tabular text-[10.5px] font-bold px-[5px] py-[1px] rounded-[4px] whitespace-nowrap"
                style={{
                  color: '#FACC15',
                  backgroundColor: 'rgba(250, 204, 21, 0.14)',
                  border: '1px solid rgba(250, 204, 21, 0.42)',
                }}
                title={`Do pobrania ${state.deltaFilesCount} plików (${formatBytes(state.deltaDownloadBytes)})`}
              >
                {formatBytes(state.deltaDownloadBytes)}
              </span>
            )}
          </div>
        </div>

        <div className="w-[1px] h-[30px] bg-white/12 shrink-0" />

        {/* 4. Ostatni update */}
        <div className="flex flex-col items-center justify-center gap-[3px] flex-[1.12] min-w-0 px-[6px]">
          <span className="text-[11px] font-semibold text-white/60 leading-none whitespace-nowrap">
            Ostatni update
          </span>
          <DateTimeValue
            value={state.lastUpdatedText}
            className="font-mono-tabular text-[12.5px] font-bold text-white truncate"
          />
        </div>

        <div className="w-[1px] h-[30px] bg-white/12 shrink-0" />

        {/* 5. Klient */}
        <div
          className="flex flex-col items-center justify-center gap-[3px] flex-[1.48] min-w-0 px-[6px]"
          title={mcBreakdownTitle ?? state.executableName}
        >
          <span className="text-[11px] font-semibold text-white/60 leading-none whitespace-nowrap">
            Klient
          </span>
          <div className="flex items-center justify-center gap-[5px] min-w-0 max-w-full">
            <ShieldCheck
              className="w-[12px] h-[12px] shrink-0"
              style={{ color: state.hasExecutable ? '#4ADE80' : '#FB923C' }}
            />
            <span className="font-mono-tabular text-[11.5px] font-semibold text-white truncate">
              {state.executableName}
            </span>
          </div>
        </div>
        </div>

        {/* Tier 2: Compact BarbelMods Strip (hidden when disabled and no files on disk) */}
        {barbelDisplay.visible && (
          <>
            <div className="w-full h-[1px] bg-white/10 shrink-0" />
            <div
              className="flex items-center justify-center gap-[10px] w-full h-[31px] px-[14px] bg-black/22"
              title={barbelDisplay.tooltip}
            >
              <div className="flex items-center gap-[5px] shrink-0 whitespace-nowrap">
                <Package className="w-[12px] h-[12px] text-white/60 shrink-0" />
                <span className="text-[11.5px] font-semibold text-white/62">BarbelMods:</span>
                <span className="font-mono-tabular text-[12px] font-bold text-white">
                  {barbelDisplay.versionText}
                </span>
              </div>

              <div className="w-[1px] h-[13px] bg-white/20 shrink-0" />

              <div className="flex items-center gap-[5px] whitespace-nowrap">
                <span className="text-[11.5px] font-semibold text-white/62">Ostatni update:</span>
                <DateTimeValue
                  value={barbelDisplay.lastUpdatedText}
                  className="font-mono-tabular text-[12px] font-bold text-white"
                />
              </div>

              {barbelDisplay.statusText && (
                <>
                  <div className="w-[1px] h-[13px] bg-white/20 shrink-0" />
                  <span
                    className="text-[11.5px] font-bold whitespace-nowrap"
                    style={{ color: BARBEL_TONE_COLORS[barbelDisplay.tone] }}
                  >
                    {barbelDisplay.statusText}
                  </span>
                </>
              )}
            </div>
          </>
        )}
      </div>
    </div>
  );
};
