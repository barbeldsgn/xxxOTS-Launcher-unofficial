import React from 'react';
import { ServerId } from '../types/launcher';

interface LayoutTransitionFXProps {
  hiddenServerId: ServerId;
  mode: 'dissolve' | 'gather';
  active: boolean;
}

interface ShardSpec {
  id: number;
  xPct: number;
  yPct: number;
  size: number;
  tx: number;
  ty: number;
  rot: number;
  delayMs: number;
  durationMs: number;
  isSpark: boolean;
}

// 38 lightweight GPU-composited shards & floating embers emitted from / converging onto the server card bounds
const SHARDS: ShardSpec[] = [
  { id: 0, xPct: 10, yPct: 8, size: 7, tx: -58, ty: -48, rot: -55, delayMs: 0, durationMs: 1080, isSpark: false },
  { id: 1, xPct: 26, yPct: 12, size: 5, tx: -32, ty: -68, rot: 42, delayMs: 35, durationMs: 1120, isSpark: true },
  { id: 2, xPct: 48, yPct: 9, size: 8, tx: -4, ty: -72, rot: 68, delayMs: 70, durationMs: 1150, isSpark: false },
  { id: 3, xPct: 72, yPct: 11, size: 6, tx: 38, ty: -60, rot: 85, delayMs: 25, durationMs: 1060, isSpark: false },
  { id: 4, xPct: 89, yPct: 16, size: 5, tx: 66, ty: -42, rot: -74, delayMs: 90, durationMs: 1180, isSpark: true },
  { id: 5, xPct: 15, yPct: 22, size: 9, tx: -72, ty: -24, rot: -62, delayMs: 50, durationMs: 1140, isSpark: false },
  { id: 6, xPct: 37, yPct: 24, size: 6, tx: -24, ty: -44, rot: 30, delayMs: 120, durationMs: 1200, isSpark: true },
  { id: 7, xPct: 61, yPct: 21, size: 7, tx: 26, ty: -48, rot: 54, delayMs: 45, durationMs: 1100, isSpark: false },
  { id: 8, xPct: 83, yPct: 27, size: 8, tx: 64, ty: -22, rot: 78, delayMs: 110, durationMs: 1160, isSpark: false },
  { id: 9, xPct: 8, yPct: 36, size: 6, tx: -78, ty: -6, rot: -90, delayMs: 80, durationMs: 1120, isSpark: true },
  { id: 10, xPct: 29, yPct: 35, size: 8, tx: -42, ty: -18, rot: -45, delayMs: 15, durationMs: 1080, isSpark: false },
  { id: 11, xPct: 52, yPct: 34, size: 10, tx: 4, ty: -38, rot: 45, delayMs: 60, durationMs: 1180, isSpark: false },
  { id: 12, xPct: 74, yPct: 37, size: 5, tx: 48, ty: -14, rot: 60, delayMs: 145, durationMs: 1220, isSpark: true },
  { id: 13, xPct: 92, yPct: 41, size: 7, tx: 78, ty: -4, rot: 82, delayMs: 40, durationMs: 1090, isSpark: false },
  { id: 14, xPct: 18, yPct: 48, size: 7, tx: -64, ty: 8, rot: -68, delayMs: 130, durationMs: 1210, isSpark: false },
  { id: 15, xPct: 40, yPct: 47, size: 5, tx: -18, ty: -16, rot: 36, delayMs: 190, durationMs: 1240, isSpark: true },
  { id: 16, xPct: 63, yPct: 49, size: 8, tx: 34, ty: 10, rot: 58, delayMs: 85, durationMs: 1150, isSpark: false },
  { id: 17, xPct: 85, yPct: 52, size: 6, tx: 72, ty: 14, rot: 92, delayMs: 165, durationMs: 1200, isSpark: true },
  { id: 18, xPct: 11, yPct: 60, size: 8, tx: -74, ty: 24, rot: -76, delayMs: 55, durationMs: 1130, isSpark: false },
  { id: 19, xPct: 32, yPct: 58, size: 6, tx: -36, ty: 22, rot: -42, delayMs: 175, durationMs: 1230, isSpark: true },
  { id: 20, xPct: 54, yPct: 61, size: 9, tx: 8, ty: 32, rot: 28, delayMs: 100, durationMs: 1170, isSpark: false },
  { id: 21, xPct: 77, yPct: 63, size: 7, tx: 56, ty: 26, rot: 72, delayMs: 30, durationMs: 1090, isSpark: false },
  { id: 22, xPct: 22, yPct: 71, size: 5, tx: -62, ty: 44, rot: -84, delayMs: 155, durationMs: 1220, isSpark: true },
  { id: 23, xPct: 44, yPct: 72, size: 8, tx: -18, ty: 52, rot: -38, delayMs: 75, durationMs: 1140, isSpark: false },
  { id: 24, xPct: 68, yPct: 74, size: 6, tx: 36, ty: 48, rot: 49, delayMs: 205, durationMs: 1250, isSpark: true },
  { id: 25, xPct: 88, yPct: 76, size: 7, tx: 68, ty: 42, rot: 88, delayMs: 95, durationMs: 1160, isSpark: false },
  { id: 26, xPct: 14, yPct: 84, size: 6, tx: -54, ty: 60, rot: -60, delayMs: 140, durationMs: 1190, isSpark: false },
  { id: 27, xPct: 36, yPct: 86, size: 5, tx: -26, ty: 66, rot: -32, delayMs: 225, durationMs: 1240, isSpark: true },
  { id: 28, xPct: 58, yPct: 85, size: 7, tx: 20, ty: 64, rot: 40, delayMs: 115, durationMs: 1170, isSpark: false },
  { id: 29, xPct: 80, yPct: 88, size: 5, tx: 54, ty: 58, rot: 65, delayMs: 185, durationMs: 1220, isSpark: true },
  { id: 30, xPct: 49, yPct: 18, size: 4, tx: 10, ty: -82, rot: 22, delayMs: 210, durationMs: 1240, isSpark: true },
  { id: 31, xPct: 24, yPct: 42, size: 4, tx: -52, ty: -36, rot: -52, delayMs: 240, durationMs: 1250, isSpark: true },
  { id: 32, xPct: 72, yPct: 44, size: 4, tx: 54, ty: -30, rot: 52, delayMs: 220, durationMs: 1230, isSpark: true },
  { id: 33, xPct: 46, yPct: 54, size: 5, tx: -6, ty: -26, rot: 18, delayMs: 255, durationMs: 1260, isSpark: true },
  { id: 34, xPct: 30, yPct: 78, size: 4, tx: -46, ty: 34, rot: -44, delayMs: 200, durationMs: 1210, isSpark: true },
  { id: 35, xPct: 66, yPct: 81, size: 4, tx: 46, ty: 38, rot: 44, delayMs: 235, durationMs: 1240, isSpark: true },
  { id: 36, xPct: 19, yPct: 92, size: 5, tx: -40, ty: 72, rot: -58, delayMs: 160, durationMs: 1180, isSpark: false },
  { id: 37, xPct: 75, yPct: 93, size: 5, tx: 44, ty: 70, rot: 62, delayMs: 170, durationMs: 1190, isSpark: false },
];

export const LayoutTransitionFX: React.FC<LayoutTransitionFXProps> = ({
  hiddenServerId,
  mode,
  active,
}) => {
  if (!active) return null;

  const isUltra = hiddenServerId === 'ultra';
  const color = isUltra ? '#7DF040' : '#F0B847';
  const coreColor = isUltra ? '#D9FFBD' : '#FFF1C2';
  // Left card sits at left: 22px (w: 256px); right card sits at right: 22px (w: 256px)
  const sidePosition: React.CSSProperties = isUltra
    ? { right: 22, top: 16, bottom: 14, width: 256 }
    : { left: 22, top: 16, bottom: 14, width: 256 };

  const isGather = mode === 'gather';

  return (
    <div
      className="absolute pointer-events-none z-30 overflow-visible"
      style={sidePosition}
      aria-hidden="true"
    >
      {/* Energy silhouette glow over the dissolving or materializing card */}
      <div
        className={`${isGather ? 'anim-gather-flash' : 'anim-dissolve-flash'} absolute inset-0 rounded-[10px]`}
        style={{
          background: `radial-gradient(ellipse at center, ${color}3d 0%, ${color}12 56%, transparent 82%)`,
          border: `1.5px solid ${color}99`,
          boxShadow: `0 0 24px ${color}40`,
        }}
      />

      {/* Glowing shards & embers */}
      {SHARDS.map((s) => {
        const delay = Math.round(s.delayMs * 0.55);
        const dur = isGather ? Math.round(s.durationMs * 0.62) : Math.round(s.durationMs * 0.64);
        return (
          <span
            key={s.id}
            className={`${isGather ? 'anim-shard-gather' : 'anim-shard-burst'} absolute block`}
            style={
              {
                left: `${s.xPct}%`,
                top: `${s.yPct}%`,
                width: s.isSpark ? s.size * 0.85 : s.size,
                height: s.isSpark ? s.size * 0.85 : s.size * 1.15,
                borderRadius: s.isSpark ? '999px' : '2px',
                background: s.isSpark
                  ? coreColor
                  : `linear-gradient(135deg, ${coreColor} 0%, ${color} 68%, ${color}44 100%)`,
                boxShadow: `0 0 ${s.isSpark ? 10 : 8}px ${color}, 0 0 3px ${coreColor}`,
                animationDelay: `${delay}ms`,
                animationDuration: `${dur}ms`,
                '--shard-tx': `${s.tx}px`,
                '--shard-ty': `${s.ty}px`,
                '--shard-rot': `${s.rot}deg`,
              } as React.CSSProperties
            }
          />
        );
      })}
    </div>
  );
};

interface SingleSwitchFXProps {
  fromServerId: ServerId;
  toServerId: ServerId;
  active: boolean;
}

interface SwitchSparkSpec {
  id: number;
  xPct: number;
  yPct: number;
  size: number;
  driftX: number;
  driftY: number;
  rot: number;
  delayMs: number;
  isSpark: boolean;
}

const SWITCH_SPARKS: SwitchSparkSpec[] = [
  { id: 0, xPct: 42, yPct: 14, size: 6, driftX: 84, driftY: -26, rot: 48, delayMs: 0, isSpark: true },
  { id: 1, xPct: 56, yPct: 16, size: 7, driftX: 98, driftY: -18, rot: -54, delayMs: 30, isSpark: false },
  { id: 2, xPct: 48, yPct: 22, size: 5, driftX: 76, driftY: -12, rot: 36, delayMs: 60, isSpark: true },
  { id: 3, xPct: 36, yPct: 28, size: 8, driftX: 112, driftY: -8, rot: -62, delayMs: 20, isSpark: false },
  { id: 4, xPct: 62, yPct: 30, size: 5, driftX: 92, driftY: 6, rot: 44, delayMs: 80, isSpark: true },
  { id: 5, xPct: 45, yPct: 38, size: 7, driftX: 108, driftY: 14, rot: 58, delayMs: 40, isSpark: false },
  { id: 6, xPct: 54, yPct: 42, size: 5, driftX: 88, driftY: -10, rot: -42, delayMs: 100, isSpark: true },
  { id: 7, xPct: 38, yPct: 48, size: 6, driftX: 118, driftY: 18, rot: 66, delayMs: 50, isSpark: false },
  { id: 8, xPct: 60, yPct: 52, size: 7, driftX: 102, driftY: -6, rot: -50, delayMs: 70, isSpark: false },
  { id: 9, xPct: 49, yPct: 56, size: 5, driftX: 82, driftY: 22, rot: 38, delayMs: 120, isSpark: true },
  { id: 10, xPct: 34, yPct: 62, size: 6, driftX: 106, driftY: 12, rot: -64, delayMs: 30, isSpark: true },
  { id: 11, xPct: 65, yPct: 64, size: 6, driftX: 96, driftY: 24, rot: 52, delayMs: 90, isSpark: false },
  { id: 12, xPct: 44, yPct: 70, size: 5, driftX: 86, driftY: 16, rot: -34, delayMs: 110, isSpark: true },
  { id: 13, xPct: 56, yPct: 74, size: 7, driftX: 100, driftY: -14, rot: 46, delayMs: 40, isSpark: false },
  { id: 14, xPct: 30, yPct: 84, size: 5, driftX: 124, driftY: 10, rot: -48, delayMs: 60, isSpark: true },
  { id: 15, xPct: 50, yPct: 86, size: 6, driftX: 94, driftY: 14, rot: 40, delayMs: 80, isSpark: false },
  { id: 16, xPct: 70, yPct: 85, size: 5, driftX: 118, driftY: 8, rot: 56, delayMs: 50, isSpark: true },
  { id: 17, xPct: 51, yPct: 25, size: 4, driftX: 74, driftY: -22, rot: 28, delayMs: 140, isSpark: true },
];

export const SingleSwitchFX: React.FC<SingleSwitchFXProps> = ({
  fromServerId,
  toServerId,
  active,
}) => {
  if (!active) return null;

  const toUltra = toServerId === 'ultra';
  const dirSign = toUltra ? -1 : 1;
  const fromColor = fromServerId === 'ultra' ? '#7DF040' : '#F0B847';
  const toColor = toUltra ? '#7DF040' : '#F0B847';
  const toCore = toUltra ? '#D9FFBD' : '#FFF1C2';

  return (
    <div
      className="absolute inset-0 pointer-events-none z-30 overflow-hidden"
      aria-hidden="true"
    >
      {/* Midpoint soft aura sweep */}
      <div
        className="anim-sw-aura-flash absolute left-1/2 top-[38%] -ml-[150px] -mt-[150px] w-[300px] h-[300px] rounded-full blur-[22px]"
        style={
          {
            background: `radial-gradient(circle, ${toColor}66 0%, ${toColor}1c 48%, transparent 74%)`,
            '--sw-aura-start': `${-dirSign * 34}px`,
          } as React.CSSProperties
        }
      />

      {/* Outgoing old-server directional embers */}
      {SWITCH_SPARKS.map((s) => (
        <span
          key={`out-${s.id}`}
          className="anim-sw-spark-out absolute block"
          style={
            {
              left: `${s.xPct}%`,
              top: `${s.yPct}%`,
              width: s.size,
              height: s.isSpark ? s.size : s.size * 1.2,
              borderRadius: s.isSpark ? '999px' : '2px',
              background: fromColor,
              boxShadow: `0 0 8px ${fromColor}`,
              animationDelay: `${Math.round(s.delayMs * 0.5)}ms`,
              '--sw-dx': `${dirSign * s.driftX}px`,
              '--sw-dy': `${s.driftY}px`,
              '--sw-rot': `${s.rot}deg`,
            } as React.CSSProperties
          }
        />
      ))}

      {/* Incoming new-server directional embers */}
      {SWITCH_SPARKS.map((s) => (
        <span
          key={`in-${s.id}`}
          className="anim-sw-spark-in absolute block"
          style={
            {
              left: `${s.xPct}%`,
              top: `${s.yPct}%`,
              width: s.size,
              height: s.isSpark ? s.size : s.size * 1.2,
              borderRadius: s.isSpark ? '999px' : '2px',
              background: s.isSpark
                ? toCore
                : `linear-gradient(135deg, ${toCore} 0%, ${toColor} 70%, ${toColor}44 100%)`,
              boxShadow: `0 0 ${s.isSpark ? 10 : 8}px ${toColor}, 0 0 3px ${toCore}`,
              animationDelay: `${280 + Math.round(s.delayMs * 0.65)}ms`,
              '--sw-dx': `${-dirSign * Math.round(s.driftX * 0.95)}px`,
              '--sw-dy': `${Math.round(s.driftY * 0.75)}px`,
              '--sw-rot': `${s.rot}deg`,
            } as React.CSSProperties
          }
        />
      ))}
    </div>
  );
};
