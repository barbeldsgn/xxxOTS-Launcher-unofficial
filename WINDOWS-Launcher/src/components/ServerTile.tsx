import React, { useState } from 'react';
import { ShieldCheck } from 'lucide-react';
import {
  RunningClientBreakdown,
  ServerProfile,
  ServerRuntimeState,
  formatBytes,
  formatWindowsCount,
} from '../types/launcher';
import { BarbelModsDisplayTone, resolveBarbelModsDisplay } from '../utils/barbelMods';
import { RadarDot } from './RadarDot';
import { OnlineBadge } from './OnlineBadge';

interface ServerTileProps {
  profile: ServerProfile;
  state: ServerRuntimeState;
  enableBarbelMods: boolean;
  running: RunningClientBreakdown;
  isSelected: boolean;
  animOn: boolean;
  onSelect: () => void;
}

const BARBEL_TONE_COLORS: Record<BarbelModsDisplayTone, string> = {
  neutral: 'rgba(255, 255, 255, 0.72)',
  info: '#61AFFF',
  warning: '#F59E0B',
  danger: '#F87171',
  muted: 'rgba(251, 191, 36, 0.78)',
};

function splitDateTimeParts(raw: string): { date: string; time: string } | null {
  const trimmed = raw.trim();
  const match = trimmed.match(/^(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}(?::\d{2})?)$/);
  if (!match) return null;
  return { date: match[1], time: match[2] };
}

const DateTimeValue: React.FC<{ value: string; className?: string; color?: string }> = ({
  value,
  className = '',
  color,
}) => {
  const parts = splitDateTimeParts(value);
  if (!parts) {
    return (
      <span className={className} style={color ? { color } : undefined}>
        {value}
      </span>
    );
  }
  return (
    <span
      className={`inline-flex items-center whitespace-nowrap ${className}`}
      style={color ? { color } : undefined}
    >
      <span>{parts.date}</span>
      <span className="mx-[4px] text-white/40 font-normal select-none">·</span>
      <span>{parts.time}</span>
    </span>
  );
};

interface TileInfoRowProps {
  label: string;
  value: string;
  valueColor?: string;
  dotColor?: string;
  pulseGlow?: boolean;
  badgeText?: string;
  badgeTitle?: string;
  isDateTime?: boolean;
  animOn: boolean;
}

const TileInfoRow: React.FC<TileInfoRowProps> = ({
  label,
  value,
  valueColor = '#FFFFFF',
  dotColor,
  pulseGlow = false,
  badgeText,
  badgeTitle,
  isDateTime = false,
  animOn,
}) => {
  const shouldPulse = pulseGlow && animOn;

  return (
    <div className="flex items-center justify-between gap-1.5 w-full">
      <span className="text-[12px] font-semibold text-white/62 whitespace-nowrap">{label}</span>
      <div className="flex items-center gap-1.5 shrink-0">
        {dotColor && <RadarDot color={dotColor} pulse={pulseGlow} animOn={animOn} size={10} />}
        {isDateTime ? (
          <DateTimeValue
            value={value}
            className="text-[12.5px] font-bold text-right tabular-nums"
            color={valueColor}
          />
        ) : (
          <span
            className={`text-[12.5px] font-bold text-right whitespace-nowrap tabular-nums ${
              shouldPulse ? 'anim-radar-text' : ''
            }`}
            style={
              {
                color: valueColor,
                '--radar-glow-soft': `${valueColor}33`,
                '--radar-glow-strong': `${valueColor}cc`,
              } as React.CSSProperties
            }
          >
            {value}
          </span>
        )}
        {badgeText && (
          <span
            title={badgeTitle}
            className="font-mono-tabular text-[10px] font-bold px-[4.5px] py-[0.5px] rounded-[3px] whitespace-nowrap"
            style={{
              color: '#FACC15',
              backgroundColor: 'rgba(250, 204, 21, 0.14)',
              border: '1px solid rgba(250, 204, 21, 0.4)',
            }}
          >
            {badgeText}
          </span>
        )}
      </div>
    </div>
  );
};

export const ServerTile: React.FC<ServerTileProps> = ({
  profile,
  state,
  enableBarbelMods,
  running,
  isSelected,
  animOn,
  onSelect,
}) => {
  const [isHovered, setIsHovered] = useState(false);
  const [isPressed, setIsPressed] = useState(false);

  const totalRunning = running.modded + running.clean;
  const cleanOnlyRunning = running.clean > 0 && running.modded === 0;
  const accentColor = profile.isUltra ? '#7DF040' : '#F0B847';
  const mcAccentColor = cleanOnlyRunning ? '#FFFFFF' : accentColor;
  const accentGlow = profile.isUltra ? 'rgba(125, 240, 64, 0.32)' : 'rgba(240, 184, 71, 0.32)';
  const accentHoverBorder = profile.isUltra
    ? 'rgba(125, 240, 64, 0.42)'
    : 'rgba(240, 184, 71, 0.42)';

  const statusInfo = (() => {
    if (state.isChecking) return { text: 'Sprawdzanie...', color: '#22D3EE' };
    if (state.errorText) return { text: state.errorText, color: '#EF4444' };
    if (!state.hasClientFiles) return { text: 'Do pobrania', color: '#FB923C' };
    if (state.needsUpdate) return { text: 'Aktualizacja', color: '#FACC15' };
    return { text: 'Aktualny', color: '#59E66B' };
  })();

  const clientSizeText = state.remoteSizeMb ? `~${state.remoteSizeMb} MB` : '—';
  const showPatchBadge = state.deltaFilesCount > 0 && state.hasClientFiles;
  const barbelDisplay = resolveBarbelModsDisplay(state, enableBarbelMods);
  const tileLogo = profile.isUltra ? '/assets/icon_ultra.png' : '/assets/logo_long.png';

  const scale = (() => {
    if (!animOn) return 1;
    if (isPressed) return isSelected ? 0.994 : 0.97;
    return isSelected ? 1.022 : isHovered ? 1.004 : 0.988;
  })();

  return (
    <button
      type="button"
      onClick={onSelect}
      onMouseEnter={() => setIsHovered(true)}
      onMouseLeave={() => {
        setIsHovered(false);
        setIsPressed(false);
      }}
      onMouseDown={() => setIsPressed(true)}
      onMouseUp={() => setIsPressed(false)}
      className="spring-tile relative flex flex-col items-center w-[256px] h-full shrink-0 rounded-[10px] px-[13px] py-[11px] text-left cursor-pointer focus:outline-none z-[2]"
      style={{
        backgroundColor: isSelected
          ? 'rgba(0, 0, 0, 0.72)'
          : isHovered
            ? 'rgba(0, 0, 0, 0.56)'
            : 'rgba(0, 0, 0, 0.48)',
        border: `${isSelected ? '2.2px' : '1px'} solid ${
          isSelected
            ? accentColor
            : isHovered
              ? accentHoverBorder
              : 'rgba(255, 255, 255, 0.18)'
        }`,
        boxShadow: isSelected ? `0 0 14px ${accentGlow}` : 'none',
        transform: `scale(${scale})`,
        filter: isPressed ? 'brightness(1.04)' : 'none',
      }}
    >
      {/* Top logo & title */}
      <div className="flex flex-col items-center gap-[4px] pt-[2px] w-full pointer-events-none">
        <div className="w-[70px] h-[70px] flex items-center justify-center">
          <img
            src={tileLogo}
            alt={profile.title}
            draggable={false}
            className="w-[70px] h-[70px] object-contain"
            style={{
              transform: profile.isUltra ? 'scale(1.16)' : 'scale(1)',
              filter: 'drop-shadow(0 3px 5px rgba(0,0,0,0.65))',
            }}
          />
        </div>

        <span
          className="text-[16.5px] font-extrabold leading-tight tracking-tight text-center"
          style={{ color: accentColor }}
        >
          {profile.title}
        </span>

        <div className="flex flex-col items-center gap-[2px] text-center">
          <span className="text-[11.5px] font-bold text-white/88 leading-snug">
            {profile.subtitleLine1}
          </span>
          <OnlineBadge count={state.onlinePlayers} animOn={animOn} variant="inline" />
        </div>
      </div>

      {/* Hairline divider */}
      <div className="w-full h-[1px] bg-white/14 my-[8px]" />

      {/* Info rows */}
      <div className="flex flex-col gap-[7px] w-full">
        <TileInfoRow
          label="Status"
          value={statusInfo.text}
          valueColor={statusInfo.color}
          dotColor={statusInfo.color}
          pulseGlow
          animOn={animOn}
        />

        <TileInfoRow
          label="Wersja"
          value={state.remoteVersion ?? '—'}
          animOn={animOn}
        />

        <TileInfoRow
          label={showPatchBadge ? 'Rozmiar / Patch' : 'Rozmiar klienta'}
          value={clientSizeText}
          badgeText={showPatchBadge ? formatBytes(state.deltaDownloadBytes) : undefined}
          badgeTitle={
            showPatchBadge
              ? `Do pobrania ${state.deltaFilesCount} plików (${formatBytes(state.deltaDownloadBytes)})`
              : undefined
          }
          animOn={animOn}
        />

        <TileInfoRow
          label="Ostatni update"
          value={state.lastUpdatedText}
          valueColor="#FFFFFF"
          isDateTime
          animOn={animOn}
        />

        {totalRunning > 0 && (
          <div className="flex flex-col gap-[3.5px] w-full">
            <TileInfoRow
              label="Otwarte MC"
              value={formatWindowsCount(totalRunning)}
              valueColor={mcAccentColor}
              dotColor={mcAccentColor}
              pulseGlow
              animOn={animOn}
            />
            <div className="flex items-center justify-end gap-[5px] w-full">
              {running.modded > 0 && (
                <span
                  className="inline-flex items-center gap-[4px] px-[6px] py-[1px] rounded-[4px] font-mono-tabular text-[9.5px] font-semibold leading-tight whitespace-nowrap"
                  style={{
                    color: accentColor,
                    backgroundColor: `${accentColor}1c`,
                    border: `1px solid ${accentColor}4d`,
                  }}
                >
                  <span
                    className="w-[4.5px] h-[4.5px] rounded-full shrink-0"
                    style={{ backgroundColor: accentColor }}
                  />
                  {running.clean > 0 ? `Mody: ${running.modded}` : `BarbelMods: ${running.modded}`}
                </span>
              )}
              {running.clean > 0 && (
                <span
                  className="inline-flex items-center gap-[4px] px-[6px] py-[1px] rounded-[4px] font-mono-tabular text-[9.5px] font-semibold leading-tight whitespace-nowrap"
                  style={{
                    color: '#FFFFFF',
                    backgroundColor: 'rgba(255, 255, 255, 0.11)',
                    border: '1px solid rgba(255, 255, 255, 0.34)',
                  }}
                >
                  <span className="w-[4.5px] h-[4.5px] rounded-full shrink-0 bg-white" />
                  {running.modded > 0 ? `Czysty: ${running.clean}` : `Czysty klient: ${running.clean}`}
                </span>
              )}
            </div>
          </div>
        )}
      </div>

      {/* Compact BarbelMods subsection (hidden when disabled and no files on disk) */}
      {barbelDisplay.visible && (
        <>
          <div className="w-full h-[1px] bg-white/12 my-[8px]" />
          <div
            className="flex flex-col gap-[6px] w-full"
            title={barbelDisplay.tooltip}
          >
            <div className="flex items-center justify-between gap-1.5 w-full">
              <span className="text-[12px] font-semibold text-white/62 whitespace-nowrap">
                BarbelMods
              </span>
              <span className="font-mono-tabular text-[12.5px] font-bold text-white whitespace-nowrap">
                {barbelDisplay.versionText}
              </span>
            </div>

            <div className="flex items-center justify-between gap-1.5 w-full">
              <span className="text-[12px] font-semibold text-white/62 whitespace-nowrap">
                Ostatni update
              </span>
              <DateTimeValue
                value={barbelDisplay.lastUpdatedText}
                className="font-mono-tabular text-[12.5px] font-bold text-white"
              />
            </div>

            {barbelDisplay.statusText && (
              <div className="flex items-center justify-between gap-1.5 w-full">
                <span className="text-[11.5px] font-semibold text-white/56 whitespace-nowrap">
                  Status
                </span>
                <span
                  className="text-[11.5px] font-bold text-right whitespace-nowrap truncate"
                  style={{ color: BARBEL_TONE_COLORS[barbelDisplay.tone] }}
                >
                  {barbelDisplay.statusText}
                </span>
              </div>
            )}
          </div>
        </>
      )}

      <div className="flex-1 min-h-[4px]" />

      {/* Bottom Windows client executable indicator */}
      <div className="flex items-center justify-center gap-[5px] w-full px-[8px] py-[4.5px] rounded-[6px] bg-black/38">
        <ShieldCheck
          className="w-[11.5px] h-[11.5px] shrink-0"
          style={{ color: state.hasExecutable ? '#4ADE80' : '#FB923C' }}
        />
        <span className="font-mono-tabular text-[10.5px] font-medium text-white/68 truncate">
          {state.executableName}
        </span>
      </div>
    </button>
  );
};
