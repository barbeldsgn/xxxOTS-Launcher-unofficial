import React from 'react';
import { Users } from 'lucide-react';
import { RadarDot } from './RadarDot';

interface OnlineBadgeProps {
  count: number | null;
  animOn: boolean;
  variant: 'inline' | 'capsule';
}

export const OnlineBadge: React.FC<OnlineBadgeProps> = ({ count, animOn, variant }) => {
  const isUnknown = count === null;
  const isOnline = count !== null && count > 0;
  const isZero = count === 0;

  const color = isOnline ? '#59E66B' : isZero ? '#FF4D4D' : 'rgba(255, 255, 255, 0.50)';
  const shouldPulse = animOn && !isUnknown;
  const labelText = isUnknown ? 'Online: —' : `Online: ${count}`;

  if (variant === 'capsule') {
    const borderTint = isOnline
      ? 'rgba(89, 230, 107, 0.28)'
      : isZero
        ? 'rgba(255, 77, 77, 0.34)'
        : 'rgba(255, 255, 255, 0.14)';
    const capsuleGlow = isOnline
      ? '0 0 12px rgba(89, 230, 107, 0.18), 0 2px 10px rgba(0, 0, 0, 0.45)'
      : isZero
        ? '0 0 12px rgba(255, 77, 77, 0.22), 0 2px 10px rgba(0, 0, 0, 0.45)'
        : '0 2px 10px rgba(0, 0, 0, 0.42)';

    return (
      <div
        className="inline-flex items-center gap-[6px] px-[13px] py-[4px] rounded-full bg-black/56 backdrop-blur-[4px] select-none"
        style={{
          border: `1px solid ${borderTint}`,
          boxShadow: capsuleGlow,
        }}
        title={
          isUnknown
            ? 'Nie udało się pobrać liczby graczy online'
            : isZero
              ? 'Aktualnie 0 graczy online (lub serwer offline)'
              : `Aktualnie online: ${count} graczy`
        }
      >
        <RadarDot color={color} pulse={!isUnknown} animOn={animOn} size={10} />
        <Users
          className="w-[12px] h-[12px] shrink-0"
          style={{
            color,
            filter: !isUnknown ? `drop-shadow(0 0 4px ${color}88)` : 'none',
          }}
        />
        <span
          className={`text-[11.5px] font-bold tracking-[0.1px] tabular-nums whitespace-nowrap leading-none ${
            shouldPulse ? 'anim-radar-text' : ''
          }`}
          style={
            {
              color,
              '--radar-glow-soft': `${color}38`,
              '--radar-glow-strong': `${color}cc`,
            } as React.CSSProperties
          }
        >
          {labelText}
        </span>
      </div>
    );
  }

  // Inline variant for 2-server cards (replaces "Klient OTClient (...)")
  return (
    <div
      className="inline-flex items-center justify-center gap-[5px] mt-[1px]"
      title={
        isUnknown
          ? 'Nie udało się pobrać liczby graczy online'
          : isZero
            ? 'Aktualnie 0 graczy online (lub serwer offline)'
            : `Aktualnie online: ${count} graczy`
      }
    >
      <RadarDot color={color} pulse={!isUnknown} animOn={animOn} size={9} />
      <Users
        className="w-[11px] h-[11px] shrink-0"
        style={{
          color,
          filter: !isUnknown ? `drop-shadow(0 0 3px ${color}80)` : 'none',
        }}
      />
      <span
        className={`text-[10.8px] font-bold tabular-nums whitespace-nowrap leading-snug ${
          shouldPulse ? 'anim-radar-text' : ''
        }`}
        style={
          {
            color,
            '--radar-glow-soft': `${color}33`,
            '--radar-glow-strong': `${color}bb`,
          } as React.CSSProperties
        }
      >
        {labelText}
      </span>
    </div>
  );
};
