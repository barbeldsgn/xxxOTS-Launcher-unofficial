import React from 'react';

interface RadarDotProps {
  color: string;
  pulse?: boolean;
  animOn: boolean;
  size?: number;
}

export const RadarDot: React.FC<RadarDotProps> = ({
  color,
  pulse = true,
  animOn,
  size = 10,
}) => {
  const shouldPulse = pulse && animOn;

  return (
    <span
      className="relative inline-flex items-center justify-center shrink-0"
      style={{ width: size, height: size }}
      aria-hidden="true"
    >
      {shouldPulse && (
        <>
          <span
            className="absolute rounded-full pointer-events-none anim-radar-wave-1"
            style={{
              width: 7,
              height: 7,
              border: `1.5px solid ${color}`,
            }}
          />
          <span
            className="absolute rounded-full pointer-events-none anim-radar-wave-2"
            style={{
              width: 7,
              height: 7,
              border: `1.2px solid ${color}`,
              filter: 'blur(1.2px)',
              opacity: 0.72,
            }}
          />
          <span
            className="absolute rounded-full pointer-events-none anim-radar-breath"
            style={{
              width: 12,
              height: 12,
              backgroundColor: color,
              filter: 'blur(2.6px)',
            }}
          />
        </>
      )}
      <span
        className="relative rounded-full"
        style={{
          width: 6.5,
          height: 6.5,
          backgroundColor: color,
          boxShadow: shouldPulse ? `0 0 5.5px ${color}` : 'none',
        }}
      />
    </span>
  );
};
