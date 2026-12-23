import React, { useState } from 'react';
import { ShieldCheck } from 'lucide-react';
import {
  RunningClientBreakdown,
  ServerProfile,
  ServerRuntimeState,
  formatBytes,
  formatWindowsCount,
} from '../types/launcher';
import { RadarDot } from './RadarDot';
import { OnlineBadge } from './OnlineBadge';

interface ServerTileProps {
  profile: ServerProfile;
  state: ServerRuntimeState;
  running: RunningClientBreakdown;
  isSelected: boolean;
  animOn: boolean;
  onSelect: () => void;
}

interface TileInfoRowProps {
  label: string;
  value: string;
  valueColor?: string;
  dotColor?: string;
  pulseGlow?: boolean;
  animOn: boolean;
}

const TileInfoRow: React.FC<TileInfoRowProps> = ({
  label,
  value,
  valueColor = 'rgba(255, 255, 255, 0.92)',
  dotColor,
  pulseGlow = false,
  animOn,
}) => {
  const shouldPulse = pulseGlow && animOn;

  return (
    <div className="flex items-center justify-between gap-1.5 w-full">
      <span className="text-[11px] text-white/55 whitespace-nowrap">{label}</span>
      <div className="flex items-center gap-1.5 shrink-0">
        {dotColor && <RadarDot color={dotColor} pulse={pulseGlow} animOn={animOn} size={10} />}
        <span
          className={`text-[11.5px] font-semibold text-right whitespace-nowrap tabular-nums ${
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
      </div>
    </div>
  );
};

export const ServerTile: React.FC<ServerTileProps> = ({
  profile,
  state,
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
      className="spring-tile relative flex flex-col items-center w-[256px] h-full shrink-0 rounded-[10px] p-[14px] text-left cursor-pointer focus:outline-none z-[2]"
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
      <div className="flex flex-col items-center gap-[6px] pt-[6px] w-full pointer-events-none">
        <div className="w-[96px] h-[96px] flex items-center justify-center">
          <img
            src={tileLogo}
            alt={profile.title}
            draggable={false}
            className="w-[96px] h-[96px] object-contain"
            style={{
              transform: profile.isUltra ? 'scale(1.16)' : 'scale(1)',
              filter: 'drop-shadow(0 3px 5px rgba(0,0,0,0.65))',
            }}
          />
        </div>

        <span
          className="text-[17px] font-extrabold leading-tight tracking-tight text-center"
          style={{ color: accentColor }}
        >
          {profile.title}
        </span>

        <div className="flex flex-col items-center gap-[2px] text-center">
          <span className="text-[11.5px] font-medium text-white/85 leading-snug">
            {profile.subtitleLine1}
          </span>
          <OnlineBadge count={state.onlinePlayers} animOn={animOn} variant="inline" />
        </div>
      </div>

      {/* Hairline divider */}
      <div className="w-full h-[1px] bg-white/14 my-[10px]" />

      {/* Info rows */}
      <div className="flex flex-col gap-[8px] w-full">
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
          label="Rozmiar klienta"
          value={clientSizeText}
          animOn={animOn}
        />

        {state.deltaFilesCount > 0 && state.hasClientFiles && (
          <TileInfoRow
            label="Do pobrania"
            value={formatBytes(state.deltaDownloadBytes)}
            valueColor="#FACC15"
            animOn={animOn}
          />
        )}

        <TileInfoRow
          label="Ostatni update"
          value={state.lastUpdatedText}
          valueColor="rgba(255, 255, 255, 0.78)"
          animOn={animOn}
        />

        {totalRunning > 0 && (
          <div className="flex flex-col gap-[4px] w-full">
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
                  className="inline-flex items-center gap-[4px] px-[6px] py-[1.5px] rounded-[4px] font-mono-tabular text-[9.5px] font-semibold leading-tight whitespace-nowrap"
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
                  className="inline-flex items-center gap-[4px] px-[6px] py-[1.5px] rounded-[4px] font-mono-tabular text-[9.5px] font-semibold leading-tight whitespace-nowrap"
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

      <div className="flex-1 min-h-[6px]" />

      {/* Bottom Windows client executable indicator */}
      <div className="flex items-center justify-center gap-[5px] w-full px-[8px] py-[5px] rounded-[6px] bg-black/38">
        <ShieldCheck
          className="w-[11px] h-[11px] shrink-0"
          style={{ color: state.hasExecutable ? '#4ADE80' : '#FB923C' }}
        />
        <span className="font-mono-tabular text-[10px] text-white/65 truncate">
          {state.executableName}
        </span>
      </div>
    </button>
  );
};
