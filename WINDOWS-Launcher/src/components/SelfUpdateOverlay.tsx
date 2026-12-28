import React, { useEffect, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowDownCircle,
  CheckCircle2,
  ExternalLink,
  FileText,
  RefreshCw,
  WifiOff,
  X,
} from 'lucide-react';
import {
  LauncherSelfUpdateProgressPayload,
  LauncherUpdateInfo,
  StartupPhase,
  formatBytes,
} from '../types/launcher';

interface SelfUpdateOverlayProps {
  phase: Exclude<StartupPhase, 'ready'>;
  isUltraTheme: boolean;
  launcherVersion: string;
  celebrationVersion: string;
  updateInfo: LauncherUpdateInfo | null;
  progress: LauncherSelfUpdateProgressPayload;
  canWrite: boolean;
  isRetryingOffline: boolean;
  animOn: boolean;
  onRetryOffline: () => void;
  onContinueOffline: () => void;
  onStartUpdate: () => void;
  onCancelUpdate: () => void;
  onSkipUpdate: () => void;
  onOpenManualRelease: () => void;
  onOpenChangelog: () => void;
}

interface SelfUpdateProgressBarProps {
  progress: number;
  totalBytes: number;
  speedMBps: number;
  isDownloadingStage: boolean;
  isUltra: boolean;
  animOn: boolean;
}

const SelfUpdateProgressBar: React.FC<SelfUpdateProgressBarProps> = ({
  progress,
  totalBytes,
  speedMBps,
  isDownloadingStage,
  isUltra,
  animOn,
}) => {
  const clamped = Math.min(Math.max(progress, 0), 1);
  const percent = Math.round(clamped * 100);
  const isDeterminate = totalBytes > 0 || !isDownloadingStage;

  const accentBright = isUltra ? '#B8FF75' : '#F6CF7A';
  const accentMain = isUltra ? '#8BE33A' : '#DD9323';
  const accentDeep = isUltra ? '#427A1F' : '#6B4711';

  return (
    <div
      className="relative w-[312px] h-[60px] rounded-[6px] overflow-hidden"
      style={{
        background: 'linear-gradient(to bottom, rgb(14, 15, 17), rgb(28, 29, 33))',
        border: `1.3px solid ${isUltra ? 'rgba(139, 227, 58, 0.68)' : 'rgba(221, 147, 35, 0.58)'}`,
        boxShadow: `0 3px 16px ${accentMain}47, 0 4px 10px rgba(0, 0, 0, 0.55)`,
      }}
    >
      {/* Determinate bar */}
      <div
        className="absolute inset-[1px] rounded-[5px] overflow-hidden"
        style={{
          opacity: isDeterminate ? 1 : 0,
          transition: animOn ? 'opacity 0.14s ease-out' : 'none',
        }}
      >
        <div
          className="relative h-full overflow-hidden rounded-[5px]"
          style={{
            width: `${clamped * 100}%`,
            background: `linear-gradient(to bottom, ${accentBright} 0%, ${accentMain} 42%, ${accentDeep} 88%)`,
            transition: animOn ? 'width 0.18s ease-out' : 'none',
          }}
        >
          <div className="w-full h-[42%] bg-white/22" />
          {animOn && (
            <div
              className="absolute top-0 bottom-0 w-[88px] anim-progress-sweep-wide pointer-events-none"
              style={{
                background:
                  'linear-gradient(to right, transparent, rgba(255,255,255,0.36), transparent)',
              }}
            />
          )}
        </div>
      </div>

      {/* Indeterminate shimmer while preparing */}
      <div
        className="absolute inset-[1px] rounded-[5px] overflow-hidden"
        style={{
          opacity: isDeterminate ? 0 : 1,
          background: `linear-gradient(to bottom, ${accentMain}24, ${accentMain}42, ${accentMain}24)`,
          transition: animOn ? 'opacity 0.14s ease-out' : 'none',
        }}
      >
        {animOn && (
          <div
            className="absolute top-0 bottom-0 w-[176px] anim-progress-indeterminate-wide pointer-events-none"
            style={{
              background: `linear-gradient(to right, transparent, ${accentMain}6b, ${accentBright}eb, ${accentMain}6b, transparent)`,
            }}
          />
        )}
        <div className="w-full h-[42%] bg-white/12" />
      </div>

      {/* Centered readout */}
      <div
        className="absolute inset-0 flex items-center justify-center"
        style={{ textShadow: '0 1px 2.5px rgba(0, 0, 0, 0.95)' }}
      >
        {isDeterminate ? (
          <div className="flex flex-col items-center leading-tight">
            <span className="text-[19px] font-extrabold text-white tabular-nums">{percent}%</span>
            {isDownloadingStage && speedMBps > 0.05 && (
              <span className="font-mono-tabular text-[10.5px] font-semibold text-white/92">
                {speedMBps.toFixed(1)} MB/s
              </span>
            )}
          </div>
        ) : (
          <div className="flex items-center gap-[7px]">
            <RefreshCw
              className={`w-[14px] h-[14px] ${animOn ? 'anim-spin-fast' : ''}`}
              style={{ color: accentBright }}
            />
            <span className="text-[13px] font-bold text-white">Przygotowanie...</span>
          </div>
        )}
      </div>
    </div>
  );
};

function parseRestartCountdown(stage: string, label: string): number {
  if (stage !== 'completed' && stage !== 'restarting') return 0;
  const match = label.match(/(\d+)/);
  if (match) {
    const n = Number.parseInt(match[1], 10);
    if (Number.isFinite(n) && n > 0) return n;
  }
  return stage === 'completed' ? 3 : 0;
}

export const SelfUpdateOverlay: React.FC<SelfUpdateOverlayProps> = ({
  phase,
  isUltraTheme,
  launcherVersion,
  celebrationVersion,
  updateInfo,
  progress,
  canWrite,
  isRetryingOffline,
  animOn,
  onRetryOffline,
  onContinueOffline,
  onStartUpdate,
  onCancelUpdate,
  onSkipUpdate,
  onOpenManualRelease,
  onOpenChangelog,
}) => {
  const [isHovered, setIsHovered] = useState(false);
  const [isPressed, setIsPressed] = useState(false);
  const [isCancelHovered, setIsCancelHovered] = useState(false);
  const [isCancelPressed, setIsCancelPressed] = useState(false);
  const [bounceKick, setBounceKick] = useState(false);
  const [isStartingTransition, setIsStartingTransition] = useState(false);
  const [impactFlashTick, setImpactFlashTick] = useState(0);
  const [shineTick, setShineTick] = useState(0);
  const [hoverSweepTick, setHoverSweepTick] = useState(0);
  const [completedShineTick, setCompletedShineTick] = useState(0);
  const [dotStep, setDotStep] = useState(1);
  const [shockwave, setShockwave] = useState<{ id: number; success?: boolean } | null>(null);

  const startDelayTimerRef = useRef<number | null>(null);
  const bounceTimerRef = useRef<number | null>(null);
  const prevCompletedRef = useRef(false);

  const accentColor = isUltraTheme ? '#8BE33A' : '#FACC15';
  const accentWarm = isUltraTheme ? '#7DF040' : '#F0B847';
  const accentBright = isUltraTheme ? '#BDFF75' : '#FDE047';
  const completedEmerald = '#22C55E';
  const completedEmeraldLight = '#86EFAC';

  const isUpdating = phase === 'updating';
  const restartCountdown = isUpdating
    ? parseRestartCountdown(progress.stage, progress.label)
    : 0;
  const isCompleted = isUpdating && (progress.stage === 'completed' || restartCountdown > 0);
  const isVerifyingOrInstalling =
    isUpdating &&
    !isCompleted &&
    (progress.stage === 'verifying' ||
      progress.stage === 'installing' ||
      progress.stage === 'restarting');
  const isDownloadingStage = isUpdating && !isCompleted && !isVerifyingOrInstalling;
  const isInteractive = phase === 'updateAvailable' && canWrite && !isStartingTransition;
  const hasErrorBanner =
    phase === 'updateAvailable' && (!canWrite || Boolean(progress.errorText));

  const effectiveErrorMessage = !canWrite
    ? 'Brak praw zapisu w katalogu launchera — pobierz nową wersję ręcznie ze strony GitHub Releases.'
    : progress.errorText;

  // Periodic shine sweep across CTA
  useEffect(() => {
    if (!animOn || phase !== 'updateAvailable' || isStartingTransition) return;
    const initTimer = window.setTimeout(() => setShineTick((t) => t + 1), 1600);
    const interval = window.setInterval(() => setShineTick((t) => t + 1), 4800);
    return () => {
      window.clearTimeout(initTimer);
      window.clearInterval(interval);
    };
  }, [animOn, phase, isStartingTransition]);

  // Animated dots for "Pobieranie zmian..."
  useEffect(() => {
    if (!animOn || !isDownloadingStage) return;
    const interval = window.setInterval(() => {
      setDotStep((s) => (s % 3) + 1);
    }, 360);
    return () => window.clearInterval(interval);
  }, [animOn, isDownloadingStage]);

  // Trigger emerald shockwave & shine once entering completed state
  useEffect(() => {
    const wasCompleted = prevCompletedRef.current;
    prevCompletedRef.current = isCompleted;
    if (isCompleted && !wasCompleted && animOn) {
      setCompletedShineTick((t) => t + 1);
      setShockwave({ id: Date.now(), success: true });
    }
  }, [isCompleted, animOn]);

  // Reset transition lock if phase leaves updateAvailable
  useEffect(() => {
    if (phase !== 'updateAvailable') {
      setIsStartingTransition(false);
      setIsPressed(false);
    }
  }, [phase]);

  // Cleanup timers on unmount
  useEffect(() => {
    return () => {
      if (startDelayTimerRef.current !== null) {
        window.clearTimeout(startDelayTimerRef.current);
      }
      if (bounceTimerRef.current !== null) {
        window.clearTimeout(bounceTimerRef.current);
      }
    };
  }, []);

  const handlePrimaryUpdateClick = () => {
    if (!isInteractive) return;
    setIsStartingTransition(true);
    setIsPressed(false);
    if (animOn) {
      setShockwave({ id: Date.now(), success: false });
      setImpactFlashTick((t) => t + 1);
      setBounceKick(true);
      bounceTimerRef.current = window.setTimeout(() => {
        bounceTimerRef.current = null;
        setBounceKick(false);
      }, 120);
      startDelayTimerRef.current = window.setTimeout(() => {
        startDelayTimerRef.current = null;
        setIsStartingTransition(false);
        onStartUpdate();
      }, 240);
    } else {
      setIsStartingTransition(false);
      onStartUpdate();
    }
  };

  const plateScale = (() => {
    if (!animOn) return 1;
    if (isPressed && isInteractive) return 0.93;
    if (bounceKick) return 1.065;
    if (isHovered && isInteractive) return 1.035;
    return 1;
  })();

  const plateY = (() => {
    if (!animOn) return 0;
    if (isPressed && isInteractive) return 2.5;
    if (isHovered && isInteractive) return -1.5;
    return 0;
  })();

  const activeDividerColor = isCompleted ? completedEmerald : accentColor;
  const updatingStageCaption = (() => {
    if (progress.label) return progress.label;
    switch (progress.stage) {
      case 'verifying':
        return 'Weryfikacja SHA-256...';
      case 'installing':
        return 'Instalowanie...';
      case 'restarting':
        return 'Restartowanie...';
      default:
        return 'Pobieranie zmian...';
    }
  })();

  const bgSrc = isUltraTheme ? '/assets/background_ultra.jpg' : '/assets/background.jpg';
  const bgBlur = !animOn
    ? 'none'
    : phase === 'checking' || phase === 'offline'
      ? 'blur(6px) scale(1.04)'
      : 'blur(3.5px) scale(1.03)';

  return (
    <div className="absolute inset-0 z-40 flex flex-col items-center justify-center overflow-hidden bg-black select-none">
      {/* Default server blurred/dimmed backdrop */}
      <img
        src={bgSrc}
        alt=""
        draggable={false}
        className="absolute inset-0 w-full h-full object-cover pointer-events-none"
        style={{
          filter: bgBlur,
          opacity: phase === 'offline' ? 0.38 : 0.62,
          transition: animOn ? 'opacity 0.28s ease, filter 0.28s ease' : 'none',
        }}
      />

      {/* Deep atmospheric radial + vertical scrim */}
      <div
        className="absolute inset-0 pointer-events-none"
        style={{
          background:
            'radial-gradient(circle at 50% 44%, rgba(8,10,14,0.42) 0%, rgba(4,5,8,0.84) 76%, rgba(0,0,0,0.94) 100%)',
        }}
      />

      {/* PHASE 1: CELEBRATION */}
      {phase === 'celebration' && (
        <div className="relative z-10 flex flex-col items-center gap-[14px] px-[24px] text-center">
          <div className="relative flex items-center justify-center w-[156px] h-[156px]">
            <div
              className="absolute inset-[-22px] rounded-full pointer-events-none"
              style={{
                background: `radial-gradient(circle, ${accentWarm}55 0%, ${accentWarm}14 48%, transparent 72%)`,
              }}
            />
            {animOn && (
              <>
                <div
                  className="absolute inset-[14px] rounded-full pointer-events-none anim-celebration-wave-1"
                  style={{
                    border: `2.5px solid ${accentWarm}`,
                    boxShadow: `0 0 18px ${accentWarm}99`,
                  }}
                />
                <div
                  className="absolute inset-[14px] rounded-full pointer-events-none anim-celebration-wave-2"
                  style={{
                    border: `1.5px solid ${accentBright}`,
                  }}
                />
              </>
            )}
            <img
              src="/assets/icon_launcher.png"
              alt="XXXOTS Launcher"
              draggable={false}
              className="relative z-10 w-[132px] h-[132px] rounded-[28px] object-contain"
              style={{
                filter: `drop-shadow(0 8px 24px rgba(0,0,0,0.85)) drop-shadow(0 0 18px ${accentWarm}66)`,
              }}
            />
          </div>

          <div
            className="flex items-center gap-[6px] px-[11px] py-[4px] rounded-[6px] text-black font-extrabold text-[10px] tracking-[0.6px] uppercase"
            style={{
              backgroundColor: accentWarm,
              boxShadow: `0 0 16px ${accentWarm}77`,
            }}
          >
            <CheckCircle2 className="w-[12px] h-[12px] stroke-[2.6]" />
            <span>Aktualizacja zakończona</span>
          </div>

          <div className="flex flex-col items-center gap-[4px]">
            <h1
              className="text-[22px] font-extrabold tracking-tight text-white"
              style={{ textShadow: `0 2px 12px rgba(0,0,0,0.9), 0 0 18px ${accentWarm}44` }}
            >
              Zaktualizowano do v{celebrationVersion || launcherVersion}!
            </h1>
            <p className="text-[12px] font-medium text-white/68">Uruchamianie launchera...</p>
          </div>
        </div>
      )}

      {/* PHASE 2: CHECKING */}
      {phase === 'checking' && (
        <div className="relative z-10 flex flex-col items-center gap-[16px] px-[24px] text-center">
          <div className="relative flex items-center justify-center w-[148px] h-[148px]">
            <div
              className="absolute inset-[-14px] rounded-full pointer-events-none"
              style={{
                background: `radial-gradient(circle, ${accentWarm}38 0%, transparent 70%)`,
              }}
            />
            <div
              className={`absolute inset-[2px] rounded-full pointer-events-none ${
                animOn ? 'anim-checking-ring' : ''
              }`}
              style={{
                border: '2.5px solid rgba(255, 255, 255, 0.08)',
                borderTopColor: accentWarm,
                borderRightColor: `${accentWarm}66`,
                boxShadow: `0 0 14px ${accentWarm}33`,
              }}
            />
            <img
              src="/assets/icon_launcher.png"
              alt="XXXOTS Launcher"
              draggable={false}
              className="relative z-10 w-[112px] h-[112px] rounded-[24px] object-contain"
              style={{
                filter: 'drop-shadow(0 8px 20px rgba(0,0,0,0.85))',
              }}
            />
          </div>

          <div className="flex flex-col items-center gap-[5px]">
            <h1
              className="text-[16px] font-bold text-white tracking-tight"
              style={{ textShadow: '0 2px 10px rgba(0,0,0,0.9)' }}
            >
              Sprawdzanie połączenia i aktualizacji...
            </h1>
            <span className="font-mono-tabular text-[10.5px] font-medium text-white/50">
              XXXOTS Launcher • v{launcherVersion}
            </span>
          </div>
        </div>
      )}

      {/* PHASE 3: OFFLINE */}
      {phase === 'offline' && (
        <div className="relative z-10 flex flex-col items-center gap-[15px] px-[28px] text-center max-w-[420px]">
          <div className="relative flex items-center justify-center w-[124px] h-[124px]">
            <img
              src="/assets/icon_launcher.png"
              alt="XXXOTS Launcher"
              draggable={false}
              className="w-[108px] h-[108px] rounded-[24px] object-contain"
              style={{
                filter: 'grayscale(0.75) brightness(0.68) drop-shadow(0 8px 20px rgba(0,0,0,0.9))',
              }}
            />
            <div
              className="absolute right-[2px] bottom-[2px] flex items-center justify-center w-[34px] h-[34px] rounded-full bg-red-600/95 border-[2px] border-[#0B0C10]"
              style={{ boxShadow: '0 4px 12px rgba(220, 38, 38, 0.55)' }}
            >
              <WifiOff className="w-[16px] h-[16px] text-white" />
            </div>
          </div>

          <div className="flex flex-col items-center gap-[5px]">
            <h1
              className="text-[18px] font-extrabold text-white tracking-tight"
              style={{ textShadow: '0 2px 10px rgba(0,0,0,0.9)' }}
            >
              Brak połączenia z internetem
            </h1>
            <div className="flex items-center gap-[7px] text-[12px] font-medium text-white/66">
              <span
                className={`w-[7px] h-[7px] rounded-full bg-red-400 shrink-0 ${
                  animOn ? 'anim-radar-breath' : ''
                }`}
              />
              <span>Oczekiwanie na powrót połączenia...</span>
            </div>
          </div>

          <button
            type="button"
            disabled={isRetryingOffline}
            onClick={onRetryOffline}
            className="spring-btn flex items-center justify-center gap-[7px] h-[34px] px-[18px] mt-[2px] rounded-[7px] text-black text-[12px] font-extrabold cursor-pointer disabled:opacity-65 disabled:cursor-wait whitespace-nowrap"
            style={{
              backgroundColor: accentWarm,
              boxShadow: `0 2px 14px ${accentWarm}55`,
            }}
          >
            <RefreshCw
              className={`w-[13px] h-[13px] stroke-[2.5] ${
                isRetryingOffline && animOn ? 'anim-spin-fast' : ''
              }`}
            />
            <span>{isRetryingOffline ? 'Sprawdzanie...' : 'Sprawdź teraz'}</span>
          </button>
          <button
            type="button"
            onClick={onContinueOffline}
            className="spring-btn h-[28px] px-[14px] rounded-[7px] bg-white/10 hover:bg-white/16 border border-white/14 text-[11px] font-semibold text-white/88 cursor-pointer whitespace-nowrap"
          >
            Kontynuuj bez sprawdzania
          </button>
        </div>
      )}

      {/* PHASE 4 & 5: UPDATE AVAILABLE & UPDATING (top-anchored locked vertical slots — 0px shift between phases) */}
      {(phase === 'updateAvailable' || phase === 'updating') && updateInfo && (
        <div className="relative z-10 w-full h-full flex flex-col items-center justify-start pt-[46px] px-[24px]">
          <div className="flex flex-col items-center w-full max-w-[540px]">
            {/* Enlarged 180x180 launcher logo (grows upward; bottom edge stays 16px above hero slot) */}
            <div className="relative flex items-center justify-center w-[180px] h-[180px] mb-[16px] shrink-0">
              <div
                className={`absolute inset-[-42px] rounded-full pointer-events-none ${
                  animOn ? 'anim-hero-aura' : ''
                }`}
                style={{
                  background: `radial-gradient(circle, ${
                    isCompleted ? completedEmerald : accentWarm
                  }58 0%, ${isCompleted ? completedEmerald : accentWarm}16 52%, transparent 74%)`,
                  transition: animOn ? 'background 0.4s ease' : 'none',
                }}
              />
              <img
                src="/assets/icon_launcher.png"
                alt="XXXOTS Launcher"
                draggable={false}
                className="relative z-10 w-[180px] h-[180px] rounded-[38px] object-contain"
                style={{
                  filter: `drop-shadow(0 8px 22px rgba(0,0,0,0.84)) drop-shadow(0 0 18px ${
                    isCompleted ? completedEmerald : accentWarm
                  }48)`,
                  transition: animOn ? 'filter 0.4s ease' : 'none',
                }}
              />
            </div>

            {/* Shared 312x60 hero slot (locked Y across button -> progress bar -> ZAKTUALIZOWANO) */}
            <div className="relative w-[312px] h-[60px] shrink-0">
              {/* Double shockwave rings on click / completion */}
              {shockwave && animOn && (
                <React.Fragment key={shockwave.id}>
                  <div
                    className={`absolute pointer-events-none ${
                      shockwave.success ? 'anim-shockwave-clean-1' : 'anim-shockwave-1'
                    }`}
                    style={{
                      border: `${shockwave.success ? '2.6px' : '2.2px'} solid ${
                        shockwave.success ? completedEmeraldLight : accentWarm
                      }`,
                      boxShadow: `0 0 16px ${
                        shockwave.success ? completedEmerald : accentColor
                      }99`,
                      filter: 'blur(0.9px)',
                    }}
                  />
                  <div
                    className={`absolute pointer-events-none ${
                      shockwave.success ? 'anim-shockwave-clean-2' : 'anim-shockwave-2'
                    }`}
                    style={{
                      border: `1.6px solid ${shockwave.success ? completedEmerald : accentColor}`,
                      filter: 'blur(0.6px)',
                    }}
                  />
                </React.Fragment>
              )}

              {/* 1) Hero "Aktualizuj launcher" button */}
              <button
                type="button"
                disabled={!isInteractive}
                onClick={handlePrimaryUpdateClick}
                onMouseEnter={() => {
                  setIsHovered(true);
                  if (animOn && isInteractive) setHoverSweepTick((t) => t + 1);
                }}
                onMouseLeave={() => {
                  setIsHovered(false);
                  setIsPressed(false);
                }}
                onMouseDown={() => {
                  if (isInteractive) setIsPressed(true);
                }}
                onMouseUp={() => setIsPressed(false)}
                className="absolute inset-0 w-[312px] h-[60px] rounded-[6px] overflow-hidden focus:outline-none cursor-pointer disabled:cursor-default flex items-center justify-center"
                style={{
                  opacity: isUpdating ? 0 : canWrite ? 1 : 0.56,
                  pointerEvents: isUpdating ? 'none' : 'auto',
                  transform: isUpdating
                    ? 'scale(0.96)'
                    : `scale(${plateScale}) translateY(${plateY}px)`,
                  filter:
                    isPressed && isInteractive
                      ? 'brightness(0.94)'
                      : isHovered && isInteractive
                        ? 'brightness(1.06)'
                        : 'none',
                  border: `${isHovered && isInteractive ? '1.9px' : '1.3px'} solid ${
                    isHovered && isInteractive ? accentColor : `${accentColor}a8`
                  }`,
                  boxShadow:
                    isHovered && isInteractive
                      ? `0 3px 20px ${accentWarm}9e, 0 4px 10px rgba(0,0,0,0.55)`
                      : `0 2px 14px ${accentWarm}5c, 0 4px 10px rgba(0,0,0,0.55)`,
                  transition: animOn
                    ? 'transform 0.24s cubic-bezier(0.22, 1.28, 0.36, 1), opacity 0.26s ease, filter 0.14s ease, box-shadow 0.22s ease, border-color 0.20s ease'
                    : 'none',
                }}
              >
                <img
                  src={
                    isUltraTheme
                      ? isHovered && isInteractive
                        ? '/assets/button_hover_update_ultra.png'
                        : '/assets/button_update_ultra.png'
                      : isHovered && isInteractive
                        ? '/assets/button_hover_update.png'
                        : '/assets/button_update.png'
                  }
                  alt=""
                  draggable={false}
                  className="absolute inset-0 w-full h-full object-fill pointer-events-none"
                />

                {animOn && shineTick > 0 && isInteractive && (
                  <div
                    key={`upd-shine-${shineTick}`}
                    className="absolute -top-[34px] left-0 w-[72px] h-[128px] pointer-events-none anim-shine-run-wide"
                    style={{
                      background:
                        'linear-gradient(to right, transparent, rgba(255,255,255,0.06), rgba(255,255,255,0.28), rgba(255,255,255,0.06), transparent)',
                    }}
                  />
                )}

                {animOn && hoverSweepTick > 0 && isInteractive && (
                  <div
                    key={`upd-hover-${hoverSweepTick}`}
                    className="absolute -top-[34px] left-0 w-[56px] h-[128px] pointer-events-none anim-hover-sweep-run-wide"
                    style={{
                      background:
                        'linear-gradient(to right, transparent, rgba(255,255,255,0.08), rgba(255,255,255,0.34), rgba(255,255,255,0.08), transparent)',
                    }}
                  />
                )}

                {animOn && impactFlashTick > 0 && (
                  <div
                    key={`upd-flash-${impactFlashTick}`}
                    className="absolute inset-0 bg-white pointer-events-none anim-click-flash"
                  />
                )}

                <div className="relative z-10 flex items-center justify-center gap-[9px]">
                  <ArrowDownCircle
                    className="w-[19px] h-[19px] stroke-[2.5]"
                    style={{
                      color: accentColor,
                      transform: isHovered && isInteractive && animOn ? 'scale(1.12)' : 'scale(1)',
                      filter:
                        isHovered && isInteractive && animOn
                          ? `drop-shadow(0 0 6px ${accentWarm})`
                          : 'drop-shadow(0 1px 2px rgba(0,0,0,0.65))',
                      transition: animOn ? 'transform 0.2s ease, filter 0.2s ease' : 'none',
                    }}
                  />
                  <span
                    className="text-[16.5px] font-black text-white tracking-tight"
                    style={{ textShadow: '0 1px 3px rgba(0,0,0,0.9)' }}
                  >
                    Aktualizuj launcher
                  </span>
                </div>
              </button>

              {/* 2) Wide frameless progress bar (same 312x60 footprint) */}
              <div
                className="absolute inset-0 pointer-events-none"
                style={{
                  opacity: isUpdating && !isCompleted ? 1 : 0,
                  transform: isUpdating && !isCompleted ? 'scale(1)' : 'scale(0.96)',
                  transition: animOn
                    ? 'opacity 0.28s ease, transform 0.30s cubic-bezier(0.22, 1.2, 0.36, 1)'
                    : 'none',
                }}
              >
                <SelfUpdateProgressBar
                  progress={progress.progressValue}
                  totalBytes={progress.totalBytes}
                  speedMBps={progress.speedMBps}
                  isDownloadingStage={isDownloadingStage}
                  isUltra={isUltraTheme}
                  animOn={animOn}
                />
              </div>

              {/* 3) Green emerald "ZAKTUALIZOWANO" confirmation plate */}
              <div
                className={`absolute inset-0 w-[312px] h-[60px] rounded-[6px] overflow-hidden flex items-center justify-center pointer-events-none ${
                  isCompleted && animOn ? 'anim-saved-flash' : ''
                }`}
                style={{
                  opacity: isCompleted ? 1 : 0,
                  transform: isCompleted ? 'scale(1)' : 'scale(0.94)',
                  background: 'linear-gradient(to bottom, rgb(34, 197, 94), rgb(21, 128, 61))',
                  border: `1.9px solid ${completedEmeraldLight}`,
                  boxShadow:
                    '0 0 22px rgba(34, 197, 94, 0.72), inset 0 1px 0 rgba(255,255,255,0.34)',
                  transition: animOn
                    ? 'opacity 0.32s ease, transform 0.34s cubic-bezier(0.22, 1.24, 0.36, 1)'
                    : 'none',
                }}
              >
                <div className="absolute top-0 left-0 right-0 h-[42%] bg-white/22" />

                {animOn && completedShineTick > 0 && isCompleted && (
                  <div
                    key={`upd-completed-shine-${completedShineTick}`}
                    className="absolute -top-[34px] left-0 w-[72px] h-[128px] pointer-events-none anim-save-shine-run-wide"
                    style={{
                      background:
                        'linear-gradient(to right, transparent, rgba(255,255,255,0.18), rgba(255,255,255,0.60), rgba(255,255,255,0.18), transparent)',
                    }}
                  />
                )}

                <div className="relative z-10 flex items-center justify-center gap-[9px]">
                  <CheckCircle2
                    className={`w-[22px] h-[22px] text-white shrink-0 ${
                      isCompleted && animOn ? 'anim-saved-check' : ''
                    }`}
                    style={{ filter: 'drop-shadow(0 1px 3px rgba(0,0,0,0.55))' }}
                  />
                  <span
                    className="text-[16.5px] font-black text-white tracking-[0.8px] whitespace-nowrap"
                    style={{ textShadow: '0 1px 3px rgba(0,0,0,0.55)' }}
                  >
                    ZAKTUALIZOWANO
                  </span>
                </div>
              </div>
            </div>

            {/* Locked 72px caption band underneath (prevents any vertical jump across phases) */}
            <div className="mt-[12px] h-[72px] w-[340px] shrink-0 flex flex-col items-center justify-center gap-[5px]">
              {isCompleted ? (
                <>
                  <div
                    className="flex items-center justify-center gap-[6px]"
                    style={{
                      textShadow: `0 1px 3px rgba(0,0,0,0.92), 0 0 10px ${completedEmerald}66`,
                    }}
                  >
                    <span
                      className="text-[13.5px] font-bold"
                      style={{ color: completedEmeraldLight }}
                    >
                      Restart launchera za
                    </span>
                    <span
                      key={`cd-${restartCountdown}`}
                      className={`text-[16px] font-black text-white tabular-nums ${
                        animOn ? 'anim-countdown-pop' : ''
                      }`}
                    >
                      {restartCountdown || 1}...
                    </span>
                  </div>

                  <div
                    className="w-[248px] h-[1px]"
                    style={{
                      background: `linear-gradient(to right, transparent, ${activeDividerColor}8c, transparent)`,
                    }}
                  />

                  <span
                    className="text-[11.5px] font-semibold text-white/76"
                    style={{ textShadow: '0 1px 2px rgba(0,0,0,0.92)' }}
                  >
                    Za chwilę uruchomi się nowa wersja launchera
                  </span>
                </>
              ) : isUpdating ? (
                <>
                  <div
                    className="text-[13.5px] font-bold text-white/92 whitespace-nowrap"
                    style={{ textShadow: '0 1px 3px rgba(0,0,0,0.95)' }}
                  >
                    {isDownloadingStage ? (
                      animOn ? (
                        <span className="pl-[4px]">
                          Pobieranie zmian
                          <span style={{ opacity: dotStep >= 1 ? 1 : 0 }}>.</span>
                          <span style={{ opacity: dotStep >= 2 ? 1 : 0 }}>.</span>
                          <span style={{ opacity: dotStep >= 3 ? 1 : 0 }}>.</span>
                        </span>
                      ) : (
                        <span>Pobieranie zmian...</span>
                      )
                    ) : (
                      <span>{updatingStageCaption}</span>
                    )}
                  </div>

                  <div
                    className="w-[248px] h-[1px]"
                    style={{
                      background: `linear-gradient(to right, transparent, ${activeDividerColor}80, transparent)`,
                    }}
                  />

                  <div className="flex items-center justify-center gap-[6px]">
                    <span
                      className="w-[6.5px] h-[6.5px] rounded-full shrink-0"
                      style={{
                        backgroundColor: accentColor,
                        boxShadow: `0 0 4.5px ${accentColor}`,
                      }}
                    />
                    {progress.totalBytes > 0 ? (
                      <div
                        className="flex items-center gap-[3.5px] text-[12px] font-bold tabular-nums whitespace-nowrap"
                        style={{ textShadow: '0 1px 2px rgba(0,0,0,0.95)' }}
                      >
                        <span className="text-white/98">{formatBytes(progress.downloadedBytes)}</span>
                        <span className="text-white/45">/</span>
                        <span className="text-white/76">{formatBytes(progress.totalBytes)}</span>
                      </div>
                    ) : (
                      <span
                        className="text-[11.5px] font-semibold text-white/80 whitespace-nowrap"
                        style={{ textShadow: '0 1px 2px rgba(0,0,0,0.95)' }}
                      >
                        Proszę nie zamykać okna...
                      </span>
                    )}
                  </div>
                </>
              ) : (
                <>
                  <div
                    className="flex items-center gap-[4px] px-[9px] py-[2.5px] rounded-[4px]"
                    style={{
                      color: accentColor,
                      backgroundColor: `${accentColor}24`,
                      border: `1px solid ${accentColor}73`,
                    }}
                  >
                    <ArrowDownCircle className="w-[10px] h-[10px] stroke-[2.5]" />
                    <span className="text-[9.5px] font-black tracking-[1.2px] whitespace-nowrap">
                      WYKRYTO AKTUALIZACJĘ
                    </span>
                  </div>

                  <span
                    className="font-mono-tabular text-[14px] font-bold text-white whitespace-nowrap"
                    style={{ textShadow: '0 1px 3px rgba(0,0,0,0.92)' }}
                  >
                    v{updateInfo.currentVersion} → v{updateInfo.version}
                  </span>

                  {updateInfo.downloadBytes > 0 && (
                    <span
                      className="text-[11.5px] font-semibold text-white/76 whitespace-nowrap"
                      style={{ textShadow: '0 1px 2px rgba(0,0,0,0.92)' }}
                    >
                      Do pobrania: {formatBytes(updateInfo.downloadBytes)}
                    </span>
                  )}
                </>
              )}
            </div>

            {/* Locked bottom action slot: Error box OR [Co nowego? | Pomiń / Anuluj] at identical height */}
            {hasErrorBanner && effectiveErrorMessage ? (
              <div className="mt-[12px] flex flex-col items-center gap-[9px] w-full max-w-[440px] px-[14px] py-[10px] rounded-[9px] bg-red-950/70 border border-red-400/40 backdrop-blur-sm shrink-0">
                <div className="flex items-start gap-[7px] text-left">
                  <AlertTriangle className="w-[14px] h-[14px] text-red-300 mt-[1px] shrink-0" />
                  <span className="text-[11px] font-medium text-red-100 leading-snug">
                    {effectiveErrorMessage}
                  </span>
                </div>

                <div className="flex flex-wrap items-center justify-center gap-[7px]">
                  {canWrite && (
                    <button
                      type="button"
                      onClick={handlePrimaryUpdateClick}
                      className="spring-btn flex items-center gap-[5px] h-[27px] px-[12px] rounded-[6px] text-black text-[11px] font-bold cursor-pointer whitespace-nowrap"
                      style={{ backgroundColor: accentWarm }}
                    >
                      <RefreshCw className="w-[11px] h-[11px]" />
                      <span>Spróbuj ponownie</span>
                    </button>
                  )}

                  <button
                    type="button"
                    onClick={onOpenManualRelease}
                    className="spring-btn flex items-center gap-[5px] h-[27px] px-[12px] rounded-[6px] bg-white/[0.14] hover:bg-white/[0.22] border border-white/18 text-[11px] font-semibold text-white cursor-pointer whitespace-nowrap"
                  >
                    <ExternalLink className="w-[11px] h-[11px]" />
                    <span>Pobierz ręcznie (GitHub)</span>
                  </button>

                  <button
                    type="button"
                    onClick={onOpenChangelog}
                    title="Zobacz listę zmian nowej wersji launchera"
                    className="spring-btn flex items-center gap-[5px] h-[27px] px-[12px] rounded-[6px] bg-white/[0.11] hover:bg-white/[0.20] text-[11px] font-bold text-white/94 cursor-pointer whitespace-nowrap"
                    style={{ border: `1px solid ${accentColor}73` }}
                  >
                    <FileText className="w-[11px] h-[11px]" style={{ color: accentColor }} />
                    <span>Co nowego?</span>
                  </button>

                  <button
                    type="button"
                    onClick={onSkipUpdate}
                    className="spring-btn flex items-center justify-center h-[27px] px-[12px] rounded-[6px] bg-white/[0.08] hover:bg-white/[0.15] border border-white/12 text-[11px] font-medium text-white/82 cursor-pointer whitespace-nowrap"
                  >
                    Pomiń
                  </button>
                </div>
              </div>
            ) : (
              <div className="mt-[12px] flex flex-col items-center gap-[10px] max-w-[420px] text-center shrink-0">
                <div
                  className="h-[28px] flex items-center justify-center gap-[8px]"
                  style={{
                    opacity: isCompleted ? 0 : 1,
                    pointerEvents: isCompleted ? 'none' : 'auto',
                    transition: animOn ? 'opacity 0.22s ease' : 'none',
                  }}
                >
                  <button
                    type="button"
                    onClick={onOpenChangelog}
                    title="Zobacz listę zmian nowej wersji launchera"
                    className="spring-btn flex items-center gap-[5px] h-[28px] px-[14px] rounded-[6px] bg-white/[0.11] hover:bg-white/[0.20] text-[11.2px] font-bold text-white/95 cursor-pointer whitespace-nowrap"
                    style={{ border: `1px solid ${accentColor}7a` }}
                  >
                    <FileText className="w-[11px] h-[11px]" style={{ color: accentColor }} />
                    <span>Co nowego?</span>
                  </button>

                  {isUpdating ? (
                    <button
                      type="button"
                      disabled={isVerifyingOrInstalling || isCompleted}
                      onClick={onCancelUpdate}
                      onMouseEnter={() => setIsCancelHovered(true)}
                      onMouseLeave={() => {
                        setIsCancelHovered(false);
                        setIsCancelPressed(false);
                      }}
                      onMouseDown={() => {
                        if (!isVerifyingOrInstalling && !isCompleted) setIsCancelPressed(true);
                      }}
                      onMouseUp={() => setIsCancelPressed(false)}
                      className="flex items-center justify-center gap-[5px] h-[28px] min-w-[84px] px-[16px] rounded-[6px] text-white cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed focus:outline-none whitespace-nowrap"
                      style={{
                        background:
                          isCancelHovered && !isVerifyingOrInstalling
                            ? 'linear-gradient(to bottom, rgb(245, 61, 61), rgb(194, 31, 36))'
                            : 'linear-gradient(to bottom, rgb(209, 46, 46), rgb(158, 26, 31))',
                        border: `0.9px solid rgba(255, 122, 122, ${
                          isCancelHovered && !isVerifyingOrInstalling ? 0.88 : 0.44
                        })`,
                        transform:
                          isCancelPressed && !isVerifyingOrInstalling && animOn
                            ? 'scale(0.94)'
                            : isCancelHovered && !isVerifyingOrInstalling && animOn
                              ? 'scale(1.045)'
                              : 'scale(1)',
                        boxShadow: `0 0 ${
                          isCancelHovered && !isVerifyingOrInstalling ? 7 : 3
                        }px rgba(239, 68, 68, ${
                          isCancelHovered && !isVerifyingOrInstalling ? (animOn ? 0.58 : 0.28) : 0.2
                        })`,
                        transition: animOn
                          ? 'transform 0.22s cubic-bezier(0.22, 1.2, 0.36, 1), box-shadow 0.2s ease'
                          : 'none',
                      }}
                    >
                      <X className="w-[10.5px] h-[10.5px] stroke-[3]" />
                      <span className="text-[11.2px] font-bold">Anuluj</span>
                    </button>
                  ) : (
                    <button
                      type="button"
                      onClick={onSkipUpdate}
                      className="spring-btn flex items-center justify-center h-[28px] min-w-[84px] px-[18px] rounded-[6px] bg-white/[0.10] hover:bg-white/[0.18] border border-white/15 text-[11.5px] font-semibold text-white/88 cursor-pointer whitespace-nowrap"
                    >
                      Pomiń
                    </button>
                  )}
                </div>

                <p
                  className="h-[32px] text-[10px] font-medium text-white/50 leading-[1.35]"
                  style={{
                    opacity: phase === 'updateAvailable' ? 1 : 0,
                    transition: animOn ? 'opacity 0.22s ease' : 'none',
                  }}
                >
                  Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe
                  możesz je wyłączyć w Ustawieniach.
                </p>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
};
