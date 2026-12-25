import React, { useEffect, useRef, useState } from 'react';
import { ArrowDownCircle, CheckCircle2, FileText, Lock, RefreshCw, X } from 'lucide-react';
import { ServerProfile, ServerRuntimeState, formatBytes } from '../types/launcher';
import { canStartUpdateForServer, getUpdateScopeSummary } from '../utils/barbelMods';

interface MainActionButtonProps {
  profile: ServerProfile;
  state: ServerRuntimeState;
  enableBarbelMods?: boolean;
  isBusy: boolean;
  isRecentlyCompleted: boolean;
  progressValue: number;
  downloadedBytes: number;
  totalBytes: number;
  speedMBps: number;
  statusText: string;
  runningCount: number;
  animOn: boolean;
  onCancel: () => void;
  onTap: () => void;
  onRightTap: () => void;
  onOpenUpdateChangelog?: () => void;
}

type ActionMode = 'checking' | 'working' | 'completed' | 'download' | 'update' | 'play';

interface ExeProgressBarProps {
  progress: number;
  totalBytes: number;
  speedMBps: number;
  isUltra: boolean;
  animOn: boolean;
}

const ExeProgressBar: React.FC<ExeProgressBarProps> = ({
  progress,
  totalBytes,
  speedMBps,
  isUltra,
  animOn,
}) => {
  const clamped = Math.min(Math.max(progress, 0), 1);
  const percent = Math.round(clamped * 100);
  const isDeterminate = totalBytes > 0;

  const accentBright = isUltra ? '#B8FF75' : '#F6CF7A';
  const accentMain = isUltra ? '#8BE33A' : '#DD9323';
  const accentDeep = isUltra ? '#427A1F' : '#6B4711';

  return (
    <div
      className="relative w-[184px] h-[54px] rounded-[4px] overflow-hidden"
      style={{
        background: 'linear-gradient(to bottom, rgb(15, 16, 17), rgb(28, 29, 32))',
        border: `1.2px solid ${isUltra ? 'rgba(139, 227, 58, 0.55)' : 'rgb(64, 67, 72)'}`,
      }}
    >
      {/* Determinate mode */}
      <div
        className="absolute inset-[1px] rounded-[3px] overflow-hidden"
        style={{ opacity: isDeterminate ? 1 : 0, transition: animOn ? 'opacity 0.14s ease-out' : 'none' }}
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
                background: 'linear-gradient(to right, transparent, rgba(255,255,255,0.34), transparent)',
              }}
            />
          )}
        </div>
      </div>

      {/* Indeterminate checking/verifying mode */}
      <div
        className="absolute inset-[1px] rounded-[3px] overflow-hidden"
        style={{
          opacity: isDeterminate ? 0 : 1,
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

      {/* Text overlay */}
      <div
        className="absolute inset-0 flex items-center justify-center"
        style={{ textShadow: '0 1px 2px rgba(0, 0, 0, 0.95)' }}
      >
        {isDeterminate ? (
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
            <span className="text-[12px] font-bold text-white">
              {progress >= 0.9 ? 'Weryfikacja...' : 'Sprawdzanie...'}
            </span>
          </div>
        )}
      </div>
    </div>
  );
};

export const MainActionButton: React.FC<MainActionButtonProps> = ({
  profile,
  state,
  enableBarbelMods = true,
  isBusy,
  isRecentlyCompleted,
  progressValue,
  downloadedBytes,
  totalBytes,
  speedMBps,
  statusText,
  runningCount,
  animOn,
  onCancel,
  onTap,
  onRightTap,
  onOpenUpdateChangelog,
}) => {
  const [isHovered, setIsHovered] = useState(false);
  const [isPressed, setIsPressed] = useState(false);
  const [isRightPressed, setIsRightPressed] = useState(false);
  const [cleanBleachActive, setCleanBleachActive] = useState(false);
  const [cleanWashTick, setCleanWashTick] = useState(0);
  const [isCancelHovered, setIsCancelHovered] = useState(false);
  const [bounceKick, setBounceKick] = useState(false);
  const [shineTick, setShineTick] = useState(0);
  const [hoverSweepTick, setHoverSweepTick] = useState(0);
  const [completedShineTick, setCompletedShineTick] = useState(0);
  const [shockwave, setShockwave] = useState<{ id: number; color: string; clean?: boolean } | null>(
    null
  );
  const [dotStep, setDotStep] = useState(1);
  const pressedButtonRef = useRef<0 | 2 | null>(null);
  const cleanResetTimerRef = useRef<number | null>(null);

  const mode: ActionMode = (() => {
    if (isBusy) return 'working';
    if (isRecentlyCompleted) return 'completed';
    if (state.isChecking) return 'checking';
    if (!state.hasClientFiles) return 'download';
    if (state.needsUpdate) return 'update';
    return 'play';
  })();

  const prevModeRef = useRef<ActionMode>(mode);

  const ultraGreen = '#8BE33A';
  const longAmber = '#E8B04A';
  const launcherThemeColor = profile.isUltra ? ultraGreen : '#FA9E29';
  const completedEmerald = '#22C55E';
  const completedEmeraldLight = '#86EFAC';

  const updateGate = canStartUpdateForServer(runningCount, isBusy);
  const isUpdateBlockedByRunning =
    (mode === 'update' || mode === 'download') && !updateGate.allowed && runningCount > 0;
  const updateScope = getUpdateScopeSummary(state, enableBarbelMods);

  const accentForMode = (() => {
    switch (mode) {
      case 'completed':
        return completedEmerald;
      case 'update':
        return isUpdateBlockedByRunning ? '#F59E0B' : profile.isUltra ? ultraGreen : '#FACC15';
      case 'download':
        return profile.isUltra ? ultraGreen : longAmber;
      case 'working':
        return profile.isUltra ? ultraGreen : '#DD9323';
      case 'play':
        return launcherThemeColor;
      default:
        return 'rgba(255,255,255,0.18)';
    }
  })();

  const isPlayPlate = mode === 'play' || mode === 'completed';
  const showLongPlay = !profile.isUltra && isPlayPlate;
  const showLongUpd = !profile.isUltra && !isPlayPlate;
  const showUltraPlay = profile.isUltra && isPlayPlate;
  const showUltraUpd = profile.isUltra && !isPlayPlate;
  const isActiveAccentMode =
    mode === 'update' || mode === 'completed' || mode === 'download' || mode === 'working';
  const isInteractive =
    mode !== 'checking' &&
    mode !== 'working' &&
    mode !== 'completed' &&
    !isUpdateBlockedByRunning;
  const isCleanVisual = mode === 'play' && (isRightPressed || cleanBleachActive);
  const effectiveAccent = isCleanVisual ? '#FFFFFF' : accentForMode;

  const label = (() => {
    switch (mode) {
      case 'checking':
        return 'Sprawdzanie...';
      case 'working':
        if (totalBytes > 0) return 'Pobieranie plików...';
        return statusText || 'Przygotowanie...';
      case 'completed':
        return 'Gotowe do gry!';
      case 'download':
        return 'Pobierz grę';
      case 'update':
        return isUpdateBlockedByRunning ? 'Zamknij grę' : 'Aktualizuj grę';
      case 'play':
        return runningCount > 0 ? 'Graj (+ MC)' : 'Graj';
    }
  })();

  const showUpdateChangelogPill =
    mode === 'update' &&
    !isUpdateBlockedByRunning &&
    updateScope.hasBarbelModsUpdate &&
    Boolean(onOpenUpdateChangelog);

  const drawerBadgeText =
    mode === 'update' && isUpdateBlockedByRunning
      ? 'GRA JEST URUCHOMIONA'
      : mode === 'completed'
        ? 'KLIENT GOTOWY DO GRY'
        : null;

  const drawerScopeText = (() => {
    if (mode === 'update') {
      return isUpdateBlockedByRunning
        ? 'Zamknij okno gry, aby zaktualizować'
        : updateScope.scopeLabel;
    }
    if (mode === 'download') {
      return updateScope.scopeLabel;
    }
    return null;
  })();

  const drawerSubText = (() => {
    if (mode === 'update' && isUpdateBlockedByRunning) {
      return updateScope.scopeLabel;
    }
    if (mode === 'download') {
      if (state.deltaDownloadBytes > 0) return `Do pobrania: ${formatBytes(state.deltaDownloadBytes)}`;
      if (state.remoteSizeMb) return `Do pobrania: ~${state.remoteSizeMb} MB`;
    }
    return null;
  })();

  const drawerTargetHeight = (() => {
    if (mode === 'working') return 66;
    if (mode === 'update' && !isUpdateBlockedByRunning) return 58;
    if (drawerBadgeText && drawerScopeText && drawerSubText) return 72;
    if (drawerBadgeText && (drawerSubText || drawerScopeText)) return 58;
    if (drawerBadgeText) return 38;
    if (drawerScopeText && drawerSubText) return 46;
    if (drawerSubText || drawerScopeText) return 32;
    return 0;
  })();

  // Periodic shine every 5.2s (plus initial 2s)
  useEffect(() => {
    if (!animOn) return;
    const initTimer = setTimeout(() => setShineTick((t) => t + 1), 2000);
    const interval = setInterval(() => setShineTick((t) => t + 1), 5200);
    return () => {
      clearTimeout(initTimer);
      clearInterval(interval);
    };
  }, [animOn]);

  // Animated dots for "Pobieranie plików..."
  useEffect(() => {
    if (!animOn || mode !== 'working' || totalBytes <= 0) return;
    const interval = setInterval(() => {
      setDotStep((s) => (s % 3) + 1);
    }, 360);
    return () => clearInterval(interval);
  }, [animOn, mode, totalBytes]);

  // Completion / transition shockwave & green hero shine
  useEffect(() => {
    const prev = prevModeRef.current;
    prevModeRef.current = mode;
    if (!animOn) return;
    if (mode === 'completed') {
      setCompletedShineTick((t) => t + 1);
      setBounceKick(true);
      const t = window.setTimeout(() => setBounceKick(false), 180);
      setShockwave({ id: Date.now(), color: completedEmerald });
      return () => window.clearTimeout(t);
    } else if (prev === 'completed' && mode === 'play') {
      setShockwave({ id: Date.now(), color: profile.isUltra ? ultraGreen : longAmber });
    }
  }, [mode, animOn, completedEmerald, profile.isUltra, ultraGreen, longAmber]);

  // Cleanup clean-bleach timer on unmount or mode change out of play
  useEffect(() => {
    if (mode !== 'play') {
      if (cleanResetTimerRef.current !== null) {
        window.clearTimeout(cleanResetTimerRef.current);
        cleanResetTimerRef.current = null;
      }
      setIsRightPressed(false);
      setCleanBleachActive(false);
    }
  }, [mode]);

  useEffect(() => {
    return () => {
      if (cleanResetTimerRef.current !== null) {
        window.clearTimeout(cleanResetTimerRef.current);
      }
    };
  }, []);

  const triggerImpulse = (color: string, clean = false) => {
    if (!animOn) return;
    setShockwave({ id: Date.now() + Math.random(), color, clean });
    setBounceKick(true);
    setTimeout(() => setBounceKick(false), 110);
  };

  const handleMainClick = () => {
    if (!isInteractive) return;
    if (cleanResetTimerRef.current !== null) {
      window.clearTimeout(cleanResetTimerRef.current);
      cleanResetTimerRef.current = null;
    }
    setCleanBleachActive(false);
    if (mode === 'download' || mode === 'update') {
      triggerImpulse(profile.isUltra ? ultraGreen : '#FACC15', false);
    } else if (mode === 'play') {
      triggerImpulse(profile.isUltra ? ultraGreen : longAmber, false);
    }
    onTap();
  };

  const handleRightClick = () => {
    if (mode !== 'play') return;
    if (cleanResetTimerRef.current !== null) {
      window.clearTimeout(cleanResetTimerRef.current);
    }
    setCleanBleachActive(true);
    if (animOn) {
      setCleanWashTick((t) => t + 1);
    }
    cleanResetTimerRef.current = window.setTimeout(() => {
      cleanResetTimerRef.current = null;
      setCleanBleachActive(false);
    }, 920);
    triggerImpulse('#FFFFFF', true);
    onRightTap();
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

  return (
    <div
      className="relative flex flex-col items-center px-[18px] py-[13px] rounded-[8px]"
      style={{
        border: `${
          isCleanVisual
            ? '2px'
            : mode === 'update' || mode === 'completed' || mode === 'working'
              ? '1.6px'
              : mode === 'play'
                ? '1.5px'
                : '1px'
        } solid ${
          isCleanVisual
            ? 'rgba(255, 255, 255, 0.96)'
            : isActiveAccentMode
              ? accentForMode
              : mode === 'play'
                ? `${launcherThemeColor}cc`
                : 'rgba(255,255,255,0.18)'
        }`,
        boxShadow: isCleanVisual
          ? '0 0 22px rgba(255,255,255,0.68), 0 0 36px rgba(255,255,255,0.34)'
          : mode === 'completed'
            ? '0 0 22px rgba(34, 197, 94, 0.68), 0 0 38px rgba(34, 197, 94, 0.30)'
            : isActiveAccentMode
              ? `0 0 14px ${accentForMode}66`
              : mode === 'play' && animOn
                ? `0 0 14px ${launcherThemeColor}55`
                : 'none',
        filter: isCleanVisual ? 'grayscale(1) brightness(1.12)' : 'none',
        transition: animOn
          ? 'border-color 0.28s ease, box-shadow 0.28s ease, filter 0.24s ease'
          : 'none',
      }}
    >
      {/* Ambient outer breathing glow */}
      {(isCleanVisual || (animOn && (isActiveAccentMode || mode === 'play'))) && (
        <div
          className={`absolute inset-[-2px] rounded-[8px] pointer-events-none ${
            isCleanVisual ? '' : isActiveAccentMode ? 'anim-plate-pulse' : 'anim-plate-idle'
          }`}
          style={{
            border: `${isCleanVisual ? '3.5px' : '3px'} solid ${
              isCleanVisual
                ? '#FFFFFF'
                : mode === 'completed'
                  ? completedEmeraldLight
                  : isActiveAccentMode
                    ? accentForMode
                    : launcherThemeColor
            }`,
            filter: isCleanVisual ? 'blur(10px)' : undefined,
            opacity: isCleanVisual ? 0.9 : undefined,
          }}
        />
      )}

      {/* Background plate images (Long / ULTRA cross-fade) */}
      <img
        src="/assets/bg_button_update.png"
        alt=""
        draggable={false}
        className="absolute inset-0 w-full h-full object-fill rounded-[8px] pointer-events-none"
        style={{
          opacity: profile.isUltra ? 0 : 0.92,
          transition: animOn ? 'opacity 0.24s ease-in-out' : 'none',
        }}
      />
      <img
        src="/assets/bg_button_update_ultra.png"
        alt=""
        draggable={false}
        className="absolute inset-0 w-full h-full object-fill rounded-[8px] pointer-events-none"
        style={{
          opacity: profile.isUltra ? 0.92 : 0,
          transition: animOn ? 'opacity 0.24s ease-in-out' : 'none',
        }}
      />

      {/* Emerald subtle ambient veil over outer card during completed celebration */}
      <div
        className="absolute inset-0 rounded-[8px] pointer-events-none"
        style={{
          opacity: mode === 'completed' ? 1 : 0,
          background:
            'linear-gradient(to bottom, rgba(34, 197, 94, 0.26), rgba(21, 128, 61, 0.16))',
          transition: animOn ? 'opacity 0.32s ease' : 'none',
        }}
      />

      {/* Bleached silver-white veil over frame during PPM clean mode */}
      <div
        className="absolute inset-0 rounded-[8px] pointer-events-none"
        style={{
          opacity: isCleanVisual ? 1 : 0,
          background:
            'linear-gradient(to bottom, rgba(255,255,255,0.24), rgba(205,210,218,0.16))',
          transition: animOn ? 'opacity 0.22s ease' : 'none',
        }}
      />

      {/* Crisp white frost wash flash across card on PPM release */}
      {animOn && cleanWashTick > 0 && (
        <div
          key={`card-wash-${cleanWashTick}`}
          className="absolute inset-0 rounded-[8px] bg-white pointer-events-none anim-clean-wash"
          style={{ opacity: 0 }}
        />
      )}

      {/* Double shockwave rings on click/completion */}
      {shockwave && animOn && (
        <React.Fragment key={shockwave.id}>
          <div
            className={`absolute pointer-events-none ${
              shockwave.clean ? 'anim-shockwave-clean-1' : 'anim-shockwave-1'
            }`}
            style={{
              border: `${shockwave.clean ? '3.2px' : '2px'} solid ${shockwave.color}`,
              boxShadow: shockwave.clean
                ? '0 0 20px rgba(255,255,255,0.95), inset 0 0 10px rgba(255,255,255,0.5)'
                : `0 0 12px ${shockwave.color}88`,
              filter: shockwave.clean ? 'blur(1.8px)' : 'blur(1.2px)',
            }}
          />
          <div
            className={`absolute pointer-events-none ${
              shockwave.clean ? 'anim-shockwave-clean-2' : 'anim-shockwave-2'
            }`}
            style={{
              border: `${shockwave.clean ? '2px' : '1.5px'} solid ${
                shockwave.clean ? 'rgba(235, 240, 245, 0.94)' : shockwave.color
              }`,
              filter: shockwave.clean ? 'blur(1px)' : 'blur(0.7px)',
            }}
          />
        </React.Fragment>
      )}

      {/* Main 184x54 plate or progress bar */}
      <div
        className="relative z-10 w-[184px] h-[54px]"
        onContextMenu={(e) => e.preventDefault()}
      >
        <button
          type="button"
          disabled={!isInteractive}
          title={isUpdateBlockedByRunning ? updateGate.reason : undefined}
          onClick={handleMainClick}
          onContextMenu={(e) => e.preventDefault()}
          onMouseEnter={() => {
            setIsHovered(true);
            if (animOn && isInteractive && (mode === 'play' || mode === 'download' || mode === 'update')) {
              setHoverSweepTick((t) => t + 1);
            }
          }}
          onMouseLeave={() => {
            pressedButtonRef.current = null;
            setIsHovered(false);
            setIsPressed(false);
            setIsRightPressed(false);
          }}
          onMouseDown={(e) => {
            if (e.button === 0 && isInteractive) {
              pressedButtonRef.current = 0;
              setIsPressed(true);
              setIsRightPressed(false);
            } else if (e.button === 2 && mode === 'play') {
              e.preventDefault();
              pressedButtonRef.current = 2;
              setIsPressed(true);
              setIsRightPressed(true);
            }
          }}
          onMouseUp={(e) => {
            const wasRight = e.button === 2 && pressedButtonRef.current === 2;
            pressedButtonRef.current = null;
            setIsPressed(false);
            setIsRightPressed(false);
            if (wasRight && mode === 'play') {
              e.preventDefault();
              handleRightClick();
            }
          }}
          className={`relative w-[184px] h-[54px] rounded-[4px] overflow-hidden focus:outline-none cursor-pointer disabled:cursor-default ${
            mode === 'completed' && animOn ? 'anim-saved-flash' : ''
          }`}
          style={{
            opacity:
              mode === 'working'
                ? 0
                : mode === 'checking'
                  ? 0.92
                  : isUpdateBlockedByRunning
                    ? 0.72
                    : 1,
            pointerEvents: mode === 'working' ? 'none' : 'auto',
            transform: `scale(${plateScale}) translateY(${plateY}px)`,
            filter: isCleanVisual
              ? 'brightness(1.12)'
              : isUpdateBlockedByRunning
                ? 'saturate(0.45) brightness(0.88)'
                : isPressed && isInteractive
                  ? 'brightness(0.95)'
                  : isHovered && isInteractive
                    ? 'brightness(1.06)'
                    : 'none',
            border: `${isCleanVisual ? '2px' : '1.5px'} solid ${
              isCleanVisual
                ? '#FFFFFF'
                : mode === 'completed'
                  ? 'rgba(134, 239, 172, 0.96)'
                  : isHovered && isInteractive
                    ? effectiveAccent
                    : 'transparent'
            }`,
            boxShadow: isCleanVisual
              ? '0 0 14px rgba(255,255,255,0.82)'
              : mode === 'completed'
                ? '0 0 16px rgba(34, 197, 94, 0.72), inset 0 1px 0 rgba(255,255,255,0.34)'
                : isHovered && isInteractive && animOn
                  ? `0 2px 10px ${accentForMode}8c`
                  : 'none',
            transition: animOn
              ? 'transform 0.24s cubic-bezier(0.22, 1.25, 0.36, 1), opacity 0.24s ease, filter 0.18s ease, box-shadow 0.28s ease, border-color 0.28s ease'
              : 'none',
          }}
        >
          {/* 4 button plate assets */}
          <img
            src={
              isHovered && showLongPlay && isInteractive
                ? '/assets/button_hover_play.png'
                : '/assets/button_play.png'
            }
            alt=""
            draggable={false}
            className="absolute inset-0 w-full h-full object-fill"
            style={{ opacity: showLongPlay ? 1 : 0, transition: animOn ? 'opacity 0.32s ease' : 'none' }}
          />
          <img
            src={
              isHovered && showLongUpd && isInteractive
                ? '/assets/button_hover_update.png'
                : '/assets/button_update.png'
            }
            alt=""
            draggable={false}
            className="absolute inset-0 w-full h-full object-fill"
            style={{ opacity: showLongUpd ? 1 : 0, transition: animOn ? 'opacity 0.26s ease' : 'none' }}
          />
          <img
            src={
              isHovered && showUltraPlay && isInteractive
                ? '/assets/button_hover_play_ultra.png'
                : '/assets/button_play_ultra.png'
            }
            alt=""
            draggable={false}
            className="absolute inset-0 w-full h-full object-fill"
            style={{ opacity: showUltraPlay ? 1 : 0, transition: animOn ? 'opacity 0.32s ease' : 'none' }}
          />
          <img
            src={
              isHovered && showUltraUpd && isInteractive
                ? '/assets/button_hover_update_ultra.png'
                : '/assets/button_update_ultra.png'
            }
            alt=""
            draggable={false}
            className="absolute inset-0 w-full h-full object-fill"
            style={{ opacity: showUltraUpd ? 1 : 0, transition: animOn ? 'opacity 0.26s ease' : 'none' }}
          />

          {/* Periodic 24deg shine sweep */}
          {animOn &&
            shineTick > 0 &&
            isInteractive &&
            (mode === 'play' || mode === 'download' || mode === 'update') && (
              <div
                key={`shine-${shineTick}`}
                className="absolute -top-[33px] left-0 w-[64px] h-[120px] pointer-events-none anim-shine-run"
                style={{
                  background:
                    'linear-gradient(to right, transparent, rgba(255,255,255,0.05), rgba(255,255,255,0.26), rgba(255,255,255,0.05), transparent)',
                }}
              />
            )}

          {/* Hover sweep */}
          {animOn &&
            hoverSweepTick > 0 &&
            isInteractive &&
            (mode === 'play' || mode === 'download' || mode === 'update') && (
              <div
                key={`hover-${hoverSweepTick}`}
                className="absolute -top-[33px] left-0 w-[48px] h-[120px] pointer-events-none anim-hover-sweep-run"
                style={{
                  background:
                    'linear-gradient(to right, transparent, rgba(255,255,255,0.08), rgba(255,255,255,0.34), rgba(255,255,255,0.08), transparent)',
                }}
              />
            )}

          {/* Full opaque emerald-green "Zaktualizowano!" hero plate (matches SaveHeroButton "Zapisano!") */}
          <div
            className="absolute inset-0 pointer-events-none"
            style={{
              opacity: mode === 'completed' ? 1 : 0,
              background: 'linear-gradient(to bottom, rgb(34, 197, 94), rgb(21, 128, 61))',
              transition: animOn ? 'opacity 0.36s ease-in-out' : 'none',
            }}
          >
            <div className="w-full h-[42%] bg-white/22" />
            {animOn && completedShineTick > 0 && mode === 'completed' && (
              <div
                key={`completed-shine-${completedShineTick}`}
                className="absolute -top-[33px] left-0 w-[64px] h-[120px] pointer-events-none anim-save-shine-run"
                style={{
                  background:
                    'linear-gradient(to right, transparent, rgba(255,255,255,0.18), rgba(255,255,255,0.58), rgba(255,255,255,0.18), transparent)',
                }}
              />
            )}
          </div>

          {/* Bleached silver-white veil over plate on PPM */}
          <div
            className="absolute inset-0 pointer-events-none"
            style={{
              opacity: isCleanVisual ? 1 : 0,
              background: isRightPressed
                ? 'linear-gradient(to bottom, rgba(255,255,255,0.36), rgba(220,225,232,0.24))'
                : 'linear-gradient(to bottom, rgba(255,255,255,0.24), rgba(220,225,232,0.14))',
              transition: animOn ? 'opacity 0.18s ease' : 'none',
            }}
          />

          {animOn && cleanWashTick > 0 && (
            <div
              key={`plate-wash-${cleanWashTick}`}
              className="absolute inset-0 bg-white pointer-events-none anim-clean-wash"
              style={{ opacity: 0 }}
            />
          )}

          {/* Center icon / completed emerald label */}
          <div className="relative z-10 flex items-center justify-center w-full h-full">
            {mode === 'play' && (
              <img
                src="/assets/icon_play.png"
                alt="Graj"
                draggable={false}
                className="w-[28px] h-[28px] object-contain"
                style={{
                  transform: isHovered && animOn ? 'scale(1.12)' : 'scale(1)',
                  filter: isCleanVisual
                    ? 'drop-shadow(0 0 8px rgba(255,255,255,0.95))'
                    : isHovered && isInteractive && animOn
                      ? `drop-shadow(0 0 6px ${accentForMode})`
                      : 'drop-shadow(0 0 2px rgba(0,0,0,0.45))',
                  transition: animOn ? 'transform 0.2s ease, filter 0.2s ease' : 'none',
                }}
              />
            )}

            {(mode === 'download' || mode === 'update') &&
              (isUpdateBlockedByRunning ? (
                <Lock
                  className="w-[24px] h-[24px] text-amber-200"
                  style={{ filter: 'drop-shadow(0 1px 3px rgba(0,0,0,0.7))' }}
                />
              ) : (
                <img
                  src="/assets/icon_update.png"
                  alt="Aktualizuj"
                  draggable={false}
                  className="w-[28px] h-[28px] object-contain"
                  style={{
                    transform: isHovered && animOn ? 'scale(1.12)' : 'scale(1)',
                    filter:
                      isHovered && isInteractive && animOn
                        ? `drop-shadow(0 0 6px ${accentForMode})`
                        : 'drop-shadow(0 0 2px rgba(0,0,0,0.45))',
                    transition: animOn ? 'transform 0.2s ease, filter 0.2s ease' : 'none',
                  }}
                />
              ))}

            {mode === 'checking' && (
              <img
                src="/assets/icon_update.png"
                alt="Sprawdzanie"
                draggable={false}
                className={`w-[28px] h-[28px] object-contain ${animOn ? 'anim-spin-asset' : ''}`}
                style={{ filter: 'drop-shadow(0 0 2px rgba(0,0,0,0.45))' }}
              />
            )}

            {mode === 'completed' && (
              <div className="flex items-center justify-center gap-[6px] px-[8px]">
                <CheckCircle2
                  className={`w-[18px] h-[18px] text-white shrink-0 ${
                    animOn ? 'anim-saved-check' : ''
                  }`}
                  style={{ filter: 'drop-shadow(0 1px 3px rgba(0,0,0,0.55))' }}
                />
                <span
                  className="text-[13.5px] font-extrabold text-white tracking-[0.2px] whitespace-nowrap"
                  style={{ textShadow: '0 1px 3px rgba(0,0,0,0.65)' }}
                >
                  Zaktualizowano!
                </span>
              </div>
            )}
          </div>
        </button>

        {/* Progress bar overlay during active download/verification */}
        {mode === 'working' && (
          <div className="absolute inset-0">
            <ExeProgressBar
              progress={progressValue}
              totalBytes={totalBytes}
              speedMBps={speedMBps}
              isUltra={profile.isUltra}
              animOn={animOn}
            />
          </div>
        )}
      </div>

      {/* Caption under button */}
      <div
        className="relative z-10 flex items-center justify-center w-[184px] h-[20px] mt-[8px] font-bold whitespace-nowrap truncate"
        style={{
          fontSize: mode === 'working' && totalBytes === 0 ? '11.5px' : '13.5px',
          color: isCleanVisual
            ? '#FFFFFF'
            : mode === 'completed'
              ? completedEmeraldLight
              : isUpdateBlockedByRunning
                ? '#FCD34D'
                : mode === 'working'
                  ? 'rgba(255,255,255,0.86)'
                  : '#FFFFFF',
          textShadow: isCleanVisual ? '0 0 8px rgba(255,255,255,0.8)' : '0 0 3px #000000',
          transition: animOn ? 'color 0.24s ease' : 'none',
        }}
      >
        {mode === 'working' && totalBytes > 0 ? (
          animOn ? (
            <span className="pl-[4px]">
              Pobieranie plików
              <span style={{ opacity: dotStep >= 1 ? 1 : 0 }}>.</span>
              <span style={{ opacity: dotStep >= 2 ? 1 : 0 }}>.</span>
              <span style={{ opacity: dotStep >= 3 ? 1 : 0 }}>.</span>
            </span>
          ) : (
            <span>Pobieranie plików...</span>
          )
        ) : (
          <span>{isCleanVisual ? 'Czysty klient' : label}</span>
        )}
      </div>

      {/* Expandable drawer below caption */}
      <div
        className="relative z-10 flex flex-col items-center w-[212px] -mx-[14px] overflow-hidden"
        style={{
          height: drawerTargetHeight,
          opacity: drawerTargetHeight > 0 ? 1 : 0,
          transition: animOn
            ? 'height 0.30s cubic-bezier(0.22, 1.12, 0.36, 1), opacity 0.22s ease'
            : 'none',
        }}
      >
        <div
          className="w-[176px] h-[1px] mt-[6px] mb-[6px] shrink-0"
          style={{
            background: `linear-gradient(to right, transparent, ${accentForMode}73, transparent)`,
          }}
        />

        {mode === 'working' ? (
          <div className="flex flex-col items-center gap-[7px] w-[196px]">
            <div className="flex items-center justify-center gap-[5px] max-w-[196px]">
              <span
                className="w-[6px] h-[6px] rounded-full shrink-0"
                style={{
                  backgroundColor: accentForMode,
                  boxShadow: `0 0 4px ${accentForMode}`,
                }}
              />
              {totalBytes > 0 ? (
                <div
                  className="flex items-center gap-[3px] text-[11.5px] font-bold tabular-nums whitespace-nowrap"
                  style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
                >
                  <span className="text-white/98">{formatBytes(downloadedBytes)}</span>
                  <span className="text-white/45">/</span>
                  <span className="text-white/76">{formatBytes(totalBytes)}</span>
                </div>
              ) : (
                <span
                  className="text-[11.5px] font-semibold text-white/82 whitespace-nowrap truncate max-w-[180px]"
                  style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
                >
                  {statusText || (progressValue >= 0.9 ? 'Finalizacja...' : 'Inicjalizacja...')}
                </span>
              )}
            </div>

            <button
              type="button"
              onClick={onCancel}
              onMouseEnter={() => setIsCancelHovered(true)}
              onMouseLeave={() => setIsCancelHovered(false)}
              className="flex items-center gap-[4px] px-[14px] py-[4px] rounded-[5px] text-white cursor-pointer focus:outline-none"
              style={{
                background: isCancelHovered
                  ? 'linear-gradient(to bottom, rgb(245, 61, 61), rgb(194, 31, 36))'
                  : 'linear-gradient(to bottom, rgb(209, 46, 46), rgb(158, 26, 31))',
                border: `0.9px solid rgba(255, 122, 122, ${isCancelHovered ? 0.88 : 0.44})`,
                transform: isCancelHovered && animOn ? 'scale(1.055)' : 'scale(1)',
                boxShadow: `0 0 ${isCancelHovered ? 7 : 3}px rgba(239, 68, 68, ${
                  isCancelHovered ? (animOn ? 0.58 : 0.28) : 0.2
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
        ) : mode === 'update' && !isUpdateBlockedByRunning ? (
          <div className="flex flex-col items-center gap-[5px] max-w-[208px]">
            <div className="flex items-center justify-center gap-[6px]">
              <div
                className="flex items-center gap-[4px] h-[22px] px-[8px] rounded-[5px] text-black shrink-0"
                style={{
                  backgroundColor: profile.isUltra ? ultraGreen : '#FACC15',
                }}
              >
                <ArrowDownCircle className="w-[10px] h-[10px] stroke-[2.5] shrink-0" />
                <span className="font-mono-tabular text-[9.8px] font-extrabold tracking-tight whitespace-nowrap">
                  {state.deltaDownloadBytes > 0
                    ? formatBytes(state.deltaDownloadBytes)
                    : 'Aktualizacja'}
                </span>
              </div>

              {showUpdateChangelogPill && (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    onOpenUpdateChangelog?.();
                  }}
                  title="Zobacz listę zmian przed aktualizacją"
                  className="spring-btn flex items-center gap-[3.5px] h-[22px] px-[8px] rounded-[5px] bg-white/[0.11] hover:bg-white/[0.20] text-[9.8px] font-bold text-white/95 cursor-pointer whitespace-nowrap shrink-0 focus:outline-none"
                  style={{
                    border: `1px solid ${profile.isUltra ? 'rgba(139, 227, 58, 0.58)' : 'rgba(250, 204, 21, 0.58)'}`,
                  }}
                >
                  <FileText className="w-[9.5px] h-[9.5px] shrink-0" />
                  <span>Zmiany</span>
                </button>
              )}
            </div>

            {drawerScopeText && (
              <span
                className="text-[10px] font-bold text-white/92 whitespace-nowrap truncate max-w-[206px]"
                title={drawerScopeText}
                style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
              >
                {drawerScopeText}
              </span>
            )}
          </div>
        ) : (
          <div className="flex flex-col items-center gap-[3.5px] max-w-[208px]">
            {drawerBadgeText && (
              <div
                className="flex items-center gap-[4px] px-[9px] py-[3px] rounded-[4px] text-black"
                style={{
                  backgroundColor:
                    mode === 'completed'
                      ? completedEmeraldLight
                      : isUpdateBlockedByRunning
                        ? '#F59E0B'
                        : profile.isUltra
                          ? ultraGreen
                          : '#FACC15',
                }}
              >
                {mode === 'completed' ? (
                  <CheckCircle2 className="w-[10px] h-[10px] stroke-[2.5]" />
                ) : isUpdateBlockedByRunning ? (
                  <Lock className="w-[10px] h-[10px] stroke-[2.5]" />
                ) : (
                  <ArrowDownCircle className="w-[10px] h-[10px] stroke-[2.5]" />
                )}
                <span className="text-[9px] font-extrabold tracking-tight whitespace-nowrap">
                  {drawerBadgeText}
                </span>
              </div>
            )}

            {drawerScopeText && (
              <span
                className="text-[9.8px] font-bold text-white/92 whitespace-nowrap truncate max-w-[206px]"
                title={drawerScopeText}
                style={{ textShadow: '0 1px 2px rgba(0,0,0,0.9)' }}
              >
                {drawerScopeText}
              </span>
            )}

            {drawerSubText && (
              <span
                className="font-mono-tabular text-[10px] font-semibold whitespace-nowrap truncate max-w-[206px]"
                style={{
                  color:
                    mode === 'update'
                      ? isUpdateBlockedByRunning
                        ? '#FCD34D'
                        : profile.isUltra
                          ? ultraGreen
                          : '#FACC15'
                      : accentForMode,
                  textShadow: '0 0 2px #000000',
                }}
              >
                {drawerSubText}
              </span>
            )}
          </div>
        )}
      </div>
    </div>
  );
};
