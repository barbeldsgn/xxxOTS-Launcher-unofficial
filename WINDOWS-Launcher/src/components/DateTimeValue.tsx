import React from 'react';
import type { BarbelModsDisplayTone } from '../utils/barbelMods';

export const BARBEL_TONE_COLORS: Record<BarbelModsDisplayTone, string> = {
  neutral: 'rgba(255, 255, 255, 0.74)',
  info: '#61AFFF',
  warning: '#F59E0B',
  danger: '#F87171',
  muted: 'rgba(251, 191, 36, 0.78)',
};

export function splitDateTimeParts(raw: string): { date: string; time: string } | null {
  const trimmed = raw.trim();
  const match = trimmed.match(/^(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}(?::\d{2})?)$/);
  if (!match) return null;
  return { date: match[1], time: match[2] };
}

export const DateTimeValue: React.FC<{ value: string; className?: string; color?: string }> = ({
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
