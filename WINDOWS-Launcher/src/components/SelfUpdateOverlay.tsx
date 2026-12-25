import React, { useEffect, useState } from 'react';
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
  onStartUpdate: () => void;
  onCancelUpdate: () => void;
  onSkipUpdate: () => void;
  onOpenManualRelease: () => void;
  onOpenChangelog: () => void;
}

interface SelfUpdateProgressBarProps {
  progress: number;
  downloadedBytes: number;
  totalBytes: number;
  speedMBps: number;
  stage: string;
  isUltra: boolean;
  animOn: boolean;
}

const SelfUpdateProgressBar: React.FC<SelfUpdateProgressBarProps> = ({
  progress,
  totalBytes,
  speedMBps,
  stage,
  isUltra,
  animOn,
}) => {
  const clamped = Math.min(Math.max(progress, 0), 1);
  const percent = Math.round(clamped * 100);
  const isDownloadingBytes = stage === 'downloading' && totalBytes > 0;

  const accentBright = isUltra ? '#B8FF75' : '#F6CF7A';
  const accentMain = isUltra ? '#8BE33A' : '#DD9323';
  const accentDeep = isUltra ? '#427A1F' : '#6B4711';

  const stageShortText = (() => {
    switch (stage) {
      case 'verifying':
        return 'SHA-256...';
      case 'installing':
        return 'Instalowanie...';
      case 'restarting':
        return 'Restart...';
      default:
        return 'Pobieranie...';
    }
  })();

  return (
    <div
      className="relative w-[184px] h-[54px] rounded-[4px] overflow-hidden"
      style={{
        background: 'linear-gradient(to bottom, rgb(15, 16, 17), rgb(28, 29, 32))',
        border: `1.2px solid ${isUltra ? 'rgba(139, 227, 58, 0.55)' : 'rgb(64, 67, 72)'}`,
      }}
    >
      {/* Determinate bar */}
      <div
        className="absolute inset-[1px] rounded-[3px] overflow-hidden"
        style={{
          opacity: isDownloadingBytes || stage === 'installing' || stage === 'restarting' ? 1 : 0,
          transition: animOn ? 'opacity 0.14s ease-out' : 'none',
        }}
      >
        <div
          className="relative h-full overflow-hidden rounded-[3px]"
          style={{
            width: `${clamped * 100}%`,
            background: `linear-gradient(to bottom, ${accentBright} 0%, ${accentMain} 42%, ${accentDeep} 88%)`,
            transition: animOn ? 'width 0.16s ease-out' : 'none',
          }}
        >
          <div className="w-full h-[42%] bg-white/22" />
          {animOn && (
            <div
              className="absolute top-0 bottom-0 w-[64px] anim-progress-sweep pointer-events-none"
              style={{
                background:
                  'linear-gradient(to right, transparent, rgba(255,255,255,0.34), transparent)',
              }}
            />
          )}
        </div>
      </div>

      {/* Indeterminate shimmer for verifying / preparing */}
      <div
        className="absolute inset-[1px] rounded-[3px] overflow-hidden"
        style={{
          opacity: isDownloadingBytes || stage === 'installing' || stage === 'restarting' ? 0 : 1,
          background: `linear-gradient(to bottom, ${accentMain}24, ${accentMain}42, ${accentMain}24)`,
          transition: animOn ? 'opacity 0.14s ease-out' : 'none',
        }}
      >
        {animOn && (
          <div
            className="absolute top-0 bottom-0 w-[118px] anim-progress-indeterminate pointer-events-none"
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
        style={{ textShadow: '0 1px 2px rgba(0, 0, 0, 0.95)' }}
      >
        {isDownloadingBytes ? (
          <div className="flex flex-col items-center leading-tight">
            <span className="text-[16px] font-extrabold text-white tabular-nums">{percent}%</span>
            {speedMBps > 0.05 && (
              <span className="font-mono-tabular text-[9.5px] font-semibold text-white/90">
                {speedMBps.toFixed(1)} MB/s
              </span>
            )}
          </div>
        ) : (
          <div className="flex items-center gap-[6px]">
            <RefreshCw
              className={`w-[13px] h-[13px] ${animOn ? 'anim-spin-fast' : ''}`}
              style={{ color: accentBright }}
            />
            <span className="text-[12px] font-bold text-white">{stageShortText}</span>
          </div>
        )}
      </div>
    </div>
  );
};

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
  onStartUpdate,
  onCancelUpdate,
  onSkipUpdate,
  onOpenManualRelease,
  onOpenChangelog,
}) => {
  const [isHovered, setIsHovered] = useState(false);
  const [isPressed, setIsPressed] = useState(false);
  const [isCancelHovered, setIsCancelHovered] = useState(false);
  const [bounceKick, setBounceKick] = useState(false);
  const [shineTick, setShineTick] = useState(0);
  const [hoverSweepTick, setHoverSweepTick] = useState(0);
  const [shockwaveId, setShockwaveId] = useState<number | null>(null);

  const accentColor = isUltraTheme ? '#8BE33A' : '#FACC15';
  const accentWarm = isUltraTheme ? '#7DF040' : '#F0B847';
  const accentBright = isUltraTheme ? '#BDFF75' : '#FDE047';

  useEffect(() => {
    if (!animOn || phase !== 'updateAvailable') return;
    const initTimer = window.setTimeout(() => setShineTick((t) => t + 1), 1600);
    const interval = window.setInterval(() => setShineTick((t) => t + 1), 5000);
    return () => {
      window.clearTimeout(initTimer);
      window.clearInterval(interval);
    };
  }, [animOn, phase]);

  const isUpdating = phase === 'updating';
  const isRestarting = isUpdating && progress.stage === 'restarting';
  const isInteractive = phase === 'updateAvailable' && canWrite;
  const hasErrorBanner =
    phase === 'updateAvailable' && (!canWrite || Boolean(progress.errorText));

  const effectiveErrorMessage = !canWrite
    ? 'Brak praw zapisu w katalogu launchera — pobierz nową wersję ręcznie ze strony GitHub Releases.'
    : progress.errorText;

  const handlePrimaryUpdateClick = () => {
    if (!isInteractive) return;
    if (animOn) {
      setShockwaveId(Date.now());
      setBounceKick(true);
      window.setTimeout(() => setBounceKick(false), 115);
    }
    onStartUpdate();
  };

  const plateScale = (() => {
    if (!animOn) return 1;
    if (isPressed && isInteractive) return 0.925;
    if (bounceKick) return 1.075;
    if (isHovered && isInteractive) return 1.045;
    return 1;
  })();

  const plateY = (() => {
    if (!animOn) return 0;
    if (isPressed && isInteractive) return 2;
    if (isHovered && isInteractive) return -1.5;
    return 0;
  })();

  const updatingCaption = (() => {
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
  const bgBlur =
    !animOn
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
            'radial-gradient(circle at 50% 44%, rgba(8,10,14,0.44) 0%, rgba(4,5,8,0.86) 76%, rgba(0,0,0,0.95) 100%)',
        }}
      />

      {/* PHASE 1: CELEBRATION */}
      {phase === 'celebration' && (
        <div className="relative z-10 flex flex-col items-center gap-[14px] px-[24px] text-center">
          <div className="relative flex items-center justify-center w-[132px] h-[132px]">
            <div
              className="absolute inset-[-18px] rounded-full pointer-events-none"
              style={{
                background: `radial-gradient(circle, ${accentWarm}55 0%, ${accentWarm}14 48%, transparent 72%)`,
              }}
            />
            {animOn && (
              <>
                <div
                  className="absolute inset-[12px] rounded-full pointer-events-none anim-celebration-wave-1"
                  style={{
                    border: `2.5px solid ${accentWarm}`,
                    boxShadow: `0 0 18px ${accentWarm}99`,
                  }}
                />
                <div
                  className="absolute inset-[12px] rounded-full pointer-events-none anim-celebration-wave-2"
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
              className="relative z-10 w-[92px] h-[92px] rounded-[20px] object-contain"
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
            <p className="text-[12px] font-medium text-white/68">
              Uruchamianie launchera...
            </p>
          </div>
        </div>
      )}

      {/* PHASE 2: CHECKING */}
      {phase === 'checking' && (
        <div className="relative z-10 flex flex-col items-center gap-[16px] px-[24px] text-center">
          <div className="relative flex items-center justify-center w-[124px] h-[124px]">
            <div
              className="absolute inset-[-12px] rounded-full pointer-events-none"
              style={{
                background: `radial-gradient(circle, ${accentWarm}38 0%, transparent 70%)`,
              }}
            />
            {/* Spinning subtle accent ring */}
            <div
              className={`absolute inset-[4px] rounded-full pointer-events-none ${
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
              className="relative z-10 w-[82px] h-[82px] rounded-[18px] object-contain"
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
          <div className="relative flex items-center justify-center w-[104px] h-[104px]">
            <img
              src="/assets/icon_launcher.png"
              alt="XXXOTS Launcher"
              draggable={false}
              className="w-[84px] h-[84px] rounded-[18px] object-contain"
              style={{
                filter: 'grayscale(0.75) brightness(0.68) drop-shadow(0 8px 20px rgba(0,0,0,0.9))',
              }}
            />
            <div
              className="absolute right-[4px] bottom-[4px] flex items-center justify-center w-[32px] h-[32px] rounded-full bg-red-600/95 border-[2px] border-[#0B0C10]"
              style={{ boxShadow: '0 4px 12px rgba(220, 38, 38, 0.55)' }}
            >
              <WifiOff className="w-[15px] h-[15px] text-white" />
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
        </div>
      )}

      {/* PHASE 4 & 5: UPDATE AVAILABLE & UPDATING */}
      {(phase === 'updateAvailable' || phase === 'updating') && updateInfo && (
        <div className="relative z-10 flex flex-col items-center gap-[12px] px-[24px] w-full max-w-[520px]">
          {/* Launcher icon with warm radial glow */}
          <div className="relative flex items-center justify-center w-[76px] h-[76px]">
            <div
              className="absolute inset-[-18px] rounded-full pointer-events-none"
              style={{
                background: `radial-gradient(circle, ${accentWarm}44 0%, transparent 72%)`,
              }}
            />
            <img
              src="/assets/icon_launcher.png"
              alt="XXXOTS Launcher"
              draggable={false}
              className="relative z-10 w-[64px] h-[64px] rounded-[14px] object-contain"
              style={{
                filter: `drop-shadow(0 6px 18px rgba(0,0,0,0.88)) drop-shadow(0 0 12px ${accentWarm}44)`,
              }}
            />
          </div>

          {/* Stone-framed MainActionButton-style card */}
          <div
            className="relative flex flex-col items-center px-[20px] py-[14px] rounded-[8px]"
            style={{
              border: `1.6px solid ${accentColor}`,
              boxShadow: `0 0 18px ${accentColor}66`,
              transition: animOn ? 'border-color 0.22s ease, box-shadow 0.22s ease' : 'none',
            }}
          >
            {/* Ambient breathing glow */}
            {animOn && (
              <div
                className="absolute inset-[-2px] rounded-[8px] pointer-events-none anim-plate-pulse"
                style={{ border: `3px solid ${accentColor}` }}
              />
            )}

            {/* Stone background texture */}
            <img
              src={
                isUltraTheme
                  ? '/assets/bg_button_update_ultra.png'
                  : '/assets/bg_button_update.png'
              }
              alt=""
              draggable={false}
              className="absolute inset-0 w-full h-full object-fill rounded-[8px] opacity-95 pointer-events-none"
            />

            {/* Double shockwave rings on click */}
            {shockwaveId && animOn && (
              <React.Fragment key={shockwaveId}>
                <div
                  className="absolute pointer-events-none anim-shockwave-1"
                  style={{
                    border: `2px solid ${accentColor}`,
                    boxShadow: `0 0 12px ${accentColor}88`,
                    filter: 'blur(1.2px)',
                  }}
                />
                <div
                  className="absolute pointer-events-none anim-shockwave-2"
                  style={{
                    border: `1.5px solid ${accentColor}`,
                    filter: 'blur(0.7px)',
                  }}
                />
              </React.Fragment>
            )}

            {/* 184x54 textured plate OR Tibia progress bar */}
            <div className="relative z-10 w-[184px] h-[54px]">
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
                className="relative w-[184px] h-[54px] rounded-[4px] overflow-hidden focus:outline-none cursor-pointer disabled:cursor-not-allowed"
                style={{
                  opacity: isUpdating ? 0 : canWrite ? 1 : 0.52,
                  pointerEvents: isUpdating ? 'none' : 'auto',
                  transform: `scale(${plateScale}) translateY(${plateY}px)`,
                  filter:
                    isPressed && isInteractive
                      ? 'brightness(0.95)'
                      : isHovered && isInteractive
                        ? 'brightness(1.07)'
                        : 'none',
                  border: `1.5px solid ${
                    isHovered && isInteractive ? accentColor : 'transparent'
                  }`,
                  boxShadow:
                    isHovered && isInteractive && animOn
                      ? `0 2px 10px ${accentColor}8c`
                      : 'none',
                  transition: animOn
                    ? 'transform 0.24s cubic-bezier(0.22, 1.25, 0.36, 1), opacity 0.2s ease, filter 0.14s ease, box-shadow 0.2s ease, border-color 0.2s ease'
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
                  className="absolute inset-0 w-full h-full object-fill"
                />

                {animOn && shineTick > 0 && isInteractive && (
                  <div
                    key={`upd-shine-${shineTick}`}
                    className="absolute -top-[33px] left-0 w-[64px] h-[120px] pointer-events-none anim-shine-run"
                    style={{
                      background:
                        'linear-gradient(to right, transparent, rgba(255,255,255,0.06), rgba(255,255,255,0.28), rgba(255,255,255,0.06), transparent)',
                    }}
                  />
                )}

                {animOn && hoverSweepTick > 0 && isInteractive && (
                  <div
                    key={`upd-hover-${hoverSweepTick}`}
                    className="absolute -top-[33px] left-0 w-[48px] h-[120px] pointer-events-none anim-hover-sweep-run"
                    style={{
                      background:
                        'linear-gradient(to right, transparent, rgba(255,255,255,0.08), rgba(255,255,255,0.34), rgba(255,255,255,0.08), transparent)',
                    }}
                  />
                )}

                <div className="relative z-10 flex items-center justify-center w-full h-full">
                  <img
                    src="/assets/icon_update.png"
                    alt="Aktualizuj launcher"
                    draggable={false}
                    className="w-[28px] h-[28px] object-contain"
                    style={{
                      transform: isHovered && isInteractive && animOn ? 'scale(1.12)' : 'scale(1)',
                      filter:
                        isHovered && isInteractive && animOn
                          ? `drop-shadow(0 0 6px ${accentColor})`
                          : 'drop-shadow(0 0 2px rgba(0,0,0,0.45))',
                      transition: animOn ? 'transform 0.2s ease, filter 0.2s ease' : 'none',
                    }}
                  />
                </div>
              </button>

              {isUpdating && (
                <div className="absolute inset-0">
                  <SelfUpdateProgressBar
                    progress={progress.progressValue}
                    downloadedBytes={progress.downloadedBytes}
                    totalBytes={progress.totalBytes}
                    speedMBps={progress.speedMBps}
                    stage={progress.stage}
                    isUltra={isUltraTheme}
                    animOn={animOn}
                  />
                </div>
              )}
            </div>

            {/* Caption underneath plate */}
            <div
              className="relative z-10 flex items-center justify-center w-[204px] h-[20px] mt-[8px] font-bold whitespace-nowrap truncate"
              style={{
                fontSize: isUpdating ? '12.2px' : '13.5px',
                color: isUpdating ? 'rgba(255,255,255,0.92)' : '#FFFFFF',
                textShadow: '0 0 3px #000000',
              }}
            >
              {isUpdating ? updatingCaption : 'Aktualizuj launcher'}
            </div>

            {/* Divider */}
            <div
              className="relative z-10 w-[184px] h-[1px] my-[7px]"
              style={{
                background: `linear-gradient(to right, transparent, ${accentColor}78, transparent)`,
              }}
            />

            {/* Drawer content: version + size OR live bytes + red Anuluj */}
            {isUpdating ? (
              <div className="relative z-10 flex flex-col items-center gap-[8px] w-[208px]">
                <div className="flex items-center justify-center gap-[5px]">
                  <span
                    className="w-[6px] h-[6px] rounded-full shrink-0"
                    style={{
                      backgroundColor: accentColor,
                      boxShadow: `0 0 4px ${accentColor}`,
                    }}
                  />
                  {progress.stage === 'downloading' && progress.totalBytes > 0 ? (
                    <div
                      className="flex items-center gap-[3px] text-[11.5px] font-bold tabular-nums whitespace-nowrap"
                      style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
                    >
                      <span className="text-white">{formatBytes(progress.downloadedBytes)}</span>
                      <span className="text-white/45">/</span>
                      <span className="text-white/76">{formatBytes(progress.totalBytes)}</span>
                    </div>
                  ) : (
                    <span
                      className="text-[11px] font-semibold text-white/82 whitespace-nowrap"
                      style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
                    >
                      {isRestarting
                        ? 'Uruchamianie nowej wersji...'
                        : 'Proszę nie zamykać okna...'}
                    </span>
                  )}
                </div>

                <button
                  type="button"
                  disabled={isRestarting}
                  onClick={onCancelUpdate}
                  onMouseEnter={() => setIsCancelHovered(true)}
                  onMouseLeave={() => setIsCancelHovered(false)}
                  className="flex items-center gap-[4px] px-[14px] py-[4px] rounded-[5px] text-white cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed focus:outline-none"
                  style={{
                    background:
                      isCancelHovered && !isRestarting
                        ? 'linear-gradient(to bottom, rgb(245, 61, 61), rgb(194, 31, 36))'
                        : 'linear-gradient(to bottom, rgb(209, 46, 46), rgb(158, 26, 31))',
                    border: `0.9px solid rgba(255, 122, 122, ${
                      isCancelHovered && !isRestarting ? 0.88 : 0.44
                    })`,
                    transform:
                      isCancelHovered && !isRestarting && animOn ? 'scale(1.055)' : 'scale(1)',
                    boxShadow: `0 0 ${isCancelHovered && !isRestarting ? 7 : 3}px rgba(239, 68, 68, ${
                      isCancelHovered && !isRestarting ? (animOn ? 0.58 : 0.28) : 0.2
                    })`,
                    transition: animOn
                      ? 'transform 0.22s cubic-bezier(0.22, 1.2, 0.36, 1), box-shadow 0.2s ease'
                      : 'none',
                  }}
                >
                  <X className="w-[10px] h-[10px] stroke-[3]" />
                  <span className="text-[10.5px] font-bold">Anuluj</span>
                </button>
              </div>
            ) : (
              <div className="relative z-10 flex flex-col items-center gap-[5px] w-[208px]">
                <div
                  className="flex items-center gap-[4px] px-[9px] py-[3.5px] rounded-[4px] text-black"
                  style={{ backgroundColor: accentColor }}
                >
                  <ArrowDownCircle className="w-[10px] h-[10px] stroke-[2.5]" />
                  <span className="text-[9.2px] font-extrabold tracking-tight whitespace-nowrap">
                    WYKRYTO AKTUALIZACJĘ
                  </span>
                </div>

                <span
                  className="font-mono-tabular text-[12px] font-bold text-white/95 whitespace-nowrap"
                  style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
                >
                  v{updateInfo.currentVersion} → v{updateInfo.version}
                </span>

                {updateInfo.downloadBytes > 0 && (
                  <span
                    className="font-mono-tabular text-[10.5px] font-semibold whitespace-nowrap"
                    style={{
                      color: accentColor,
                      textShadow: '0 0 2px #000000',
                    }}
                  >
                    Do pobrania: {formatBytes(updateInfo.downloadBytes)}
                  </span>
                )}
              </div>
            )}
          </div>

          {/* Below stone frame: Error box OR Skip button + info note */}
          {hasErrorBanner && effectiveErrorMessage ? (
            <div className="flex flex-col items-center gap-[9px] w-full max-w-[440px] px-[14px] py-[10px] rounded-[9px] bg-red-950/70 border border-red-400/40 backdrop-blur-sm">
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
                    onClick={onStartUpdate}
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
          ) : phase === 'updateAvailable' ? (
            <div className="flex flex-col items-center gap-[7px] max-w-[410px] text-center">
              <div className="flex items-center justify-center gap-[8px]">
                <button
                  type="button"
                  onClick={onOpenChangelog}
                  title="Zobacz listę zmian nowej wersji launchera"
                  className="spring-btn flex items-center gap-[5px] h-[27px] px-[14px] rounded-[6px] bg-white/[0.11] hover:bg-white/[0.20] text-[11.2px] font-bold text-white/95 cursor-pointer whitespace-nowrap"
                  style={{ border: `1px solid ${accentColor}7a` }}
                >
                  <FileText className="w-[11px] h-[11px]" style={{ color: accentColor }} />
                  <span>Co nowego?</span>
                </button>

                <button
                  type="button"
                  onClick={onSkipUpdate}
                  className="spring-btn flex items-center justify-center h-[27px] px-[18px] rounded-[6px] bg-white/[0.10] hover:bg-white/[0.18] border border-white/15 text-[11.5px] font-semibold text-white/88 cursor-pointer whitespace-nowrap"
                >
                  Pomiń
                </button>
              </div>
              <p className="text-[10px] font-medium text-white/52 leading-[1.35]">
                Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe
                możesz je wyłączyć w Ustawieniach.
              </p>
            </div>
          ) : null}
        </div>
      )}
    </div>
  );
};
