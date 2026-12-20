import React, { useEffect, useRef, useState } from 'react';
import {
  CheckCircle,
  CheckCircle2,
  CornerDownRight,
  FileCode2,
  Gamepad2,
  Info,
  Monitor,
  Plus,
  RotateCcw,
  Shield,
  SlidersHorizontal,
  Trash2,
  X,
} from 'lucide-react';
import {
  DEFAULT_LAUNCHER_SETTINGS,
  LauncherSettings,
  ProtectionRuleSet,
  ProtectionState,
  ServerId,
  protectionEqual,
  settingsEqual,
} from '../types/launcher';
import { RadarDot } from './RadarDot';

interface InlineSettingsViewProps {
  isOpen: boolean;
  isUltraTheme: boolean;
  draft: LauncherSettings;
  savedSettings: LauncherSettings;
  protectionDraft: ProtectionRuleSet;
  savedProtection: ProtectionRuleSet;
  protectionMeta: ProtectionState;
  anyClientRunning: boolean;
  animOn: boolean;
  onChangeDraft: (next: LauncherSettings) => void;
  onSelectServerTheme: (id: ServerId) => void;
  onChangeProtection: (next: ProtectionRuleSet) => void;
  onSave: () => void;
  onOpenProtectionFile: () => void;
  onRequestFullUninstall: () => void;
}

interface ToggleSwitchProps {
  isOn: boolean;
  accentColor: string;
  animOn: boolean;
  disabled?: boolean;
  onToggle: () => void;
}

const ToggleSwitch: React.FC<ToggleSwitchProps> = ({
  isOn,
  accentColor,
  animOn,
  disabled = false,
  onToggle,
}) => (
  <button
    type="button"
    role="switch"
    aria-checked={isOn}
    disabled={disabled}
    onClick={(e) => {
      e.stopPropagation();
      if (!disabled) onToggle();
    }}
    className="relative flex items-center w-[34px] h-[19px] rounded-full p-[2px] shrink-0 focus:outline-none cursor-pointer disabled:cursor-not-allowed"
    style={{
      backgroundColor: isOn ? `${accentColor}eb` : 'rgba(255, 255, 255, 0.14)',
      border: `1px solid ${isOn ? `${accentColor}f2` : 'rgba(255, 255, 255, 0.22)'}`,
      boxShadow: isOn && !disabled ? `0 0 6px ${accentColor}73` : 'none',
      opacity: disabled ? 0.42 : 1,
      transition: animOn
        ? 'background-color 0.24s ease, border-color 0.24s ease, box-shadow 0.24s ease'
        : 'none',
    }}
  >
    <span
      className="block w-[13.5px] h-[13.5px] rounded-full bg-white shadow-sm"
      style={{
        transform: isOn ? 'translateX(14.5px)' : 'translateX(0px)',
        transition: animOn ? 'transform 0.24s cubic-bezier(0.22, 1.25, 0.36, 1)' : 'none',
      }}
    />
  </button>
);

interface SettingsOptionRowProps {
  isOn: boolean;
  title: string;
  subtitle: string;
  accentColor: string;
  animOn: boolean;
  disabled?: boolean;
  isSubOption?: boolean;
  onToggle: () => void;
}

const SettingsOptionRow: React.FC<SettingsOptionRowProps> = ({
  isOn,
  title,
  subtitle,
  accentColor,
  animOn,
  disabled = false,
  isSubOption = false,
  onToggle,
}) => (
  <div
    onClick={() => {
      if (!disabled) onToggle();
    }}
    className={`flex items-start gap-[10px] w-full ${
      disabled ? 'cursor-not-allowed' : 'cursor-pointer'
    }`}
  >
    <div className="pt-[1.5px]">
      <ToggleSwitch
        isOn={isOn}
        accentColor={accentColor}
        animOn={animOn}
        disabled={disabled}
        onToggle={onToggle}
      />
    </div>
    <div className="flex flex-col gap-[2px] flex-1 min-w-0">
      <span
        className="font-semibold leading-snug"
        style={{
          fontSize: isSubOption ? '11px' : '11.5px',
          color: `rgba(255,255,255,${disabled ? 0.44 : isSubOption ? 0.88 : 0.94})`,
        }}
      >
        {title}
      </span>
      <span
        className="text-[9.8px] leading-snug"
        style={{ color: `rgba(255,255,255,${disabled ? 0.32 : 0.56})` }}
      >
        {subtitle}
      </span>
    </div>
  </div>
);

interface SaveHeroButtonProps {
  visible: boolean;
  isUltraAccent: boolean;
  accentColor: string;
  animOn: boolean;
  onTap: () => void;
}

const SaveHeroButton: React.FC<SaveHeroButtonProps> = ({
  visible,
  isUltraAccent,
  accentColor,
  animOn,
  onTap,
}) => {
  const [hovered, setHovered] = useState(false);
  const [pressed, setPressed] = useState(false);
  const [bounceKick, setBounceKick] = useState(false);
  const [shineKey, setShineKey] = useState(0);
  const prevVisibleRef = useRef(false);

  useEffect(() => {
    if (visible && !prevVisibleRef.current && animOn) {
      const t = setTimeout(() => setShineKey((k) => k + 1), 90);
      prevVisibleRef.current = true;
      return () => clearTimeout(t);
    }
    if (!visible) {
      prevVisibleRef.current = false;
      setHovered(false);
      setPressed(false);
    }
  }, [visible, animOn]);

  const bgGradient = isUltraAccent
    ? 'linear-gradient(to bottom, rgb(107, 199, 41), rgb(61, 133, 20))'
    : 'linear-gradient(to bottom, rgb(240, 148, 31), rgb(168, 82, 13))';

  const btnScale = !animOn
    ? 1
    : pressed
      ? 0.94
      : bounceKick
        ? 1.06
        : hovered
          ? 1.035
          : 1;
  const btnOffsetY = !animOn ? 0 : pressed ? 1.5 : hovered ? -1 : 0;

  return (
    <div
      aria-hidden={!visible}
      className="absolute left-1/2 top-1/2"
      style={{
        opacity: visible ? 1 : 0,
        transform: visible
          ? 'translate(-50%, -50%) scale(1)'
          : animOn
            ? 'translate(-50%, calc(-50% + 10px)) scale(0.84)'
            : 'translate(-50%, -50%) scale(1)',
        pointerEvents: visible ? 'auto' : 'none',
        transition: animOn
          ? visible
            ? 'transform 0.34s cubic-bezier(0.22, 1.28, 0.36, 1), opacity 0.24s ease-out'
            : 'transform 0.22s cubic-bezier(0.4, 0, 0.2, 1), opacity 0.18s ease-in'
          : 'none',
      }}
    >
      <button
        type="button"
        tabIndex={visible ? 0 : -1}
        onClick={() => {
          if (!visible) return;
          if (animOn) {
            setBounceKick(true);
            setTimeout(() => setBounceKick(false), 110);
          }
          onTap();
        }}
        onMouseDown={() => setPressed(true)}
        onMouseUp={() => setPressed(false)}
        onMouseEnter={() => {
          setHovered(true);
          if (animOn) setShineKey((k) => k + 1);
        }}
        onMouseLeave={() => {
          setHovered(false);
          setPressed(false);
        }}
        className={`relative flex items-center justify-center gap-[7px] w-[206px] h-[36px] rounded-[7px] overflow-hidden cursor-pointer focus:outline-none ${
          animOn && visible ? 'anim-save-pulse' : ''
        }`}
        style={
          {
            background: bgGradient,
            border: `1.5px solid ${accentColor}${hovered ? 'fa' : 'c2'}`,
            transform: `translateY(${btnOffsetY}px) scale(${btnScale})`,
            filter: pressed ? 'brightness(0.96)' : hovered ? 'brightness(1.08)' : 'none',
            transition: animOn
              ? 'transform 0.22s cubic-bezier(0.22, 1.25, 0.36, 1), filter 0.14s ease, border-color 0.24s ease, background 0.24s ease'
              : 'none',
            '--save-glow-soft': `${accentColor}40`,
            '--save-glow-strong': `${accentColor}99`,
          } as React.CSSProperties
        }
      >
        <div className="absolute top-0 left-0 right-0 h-[16px] bg-white/20 pointer-events-none" />
        {animOn && shineKey > 0 && (
          <div
            key={shineKey}
            className="absolute -top-[30px] left-0 w-[56px] h-[100px] pointer-events-none anim-save-shine-run"
            style={{
              background:
                'linear-gradient(to right, transparent, rgba(255,255,255,0.10), rgba(255,255,255,0.36), rgba(255,255,255,0.10), transparent)',
            }}
          />
        )}
        <CheckCircle2 className="relative z-10 w-[14px] h-[14px] text-white" />
        <span
          className="relative z-10 text-[12.5px] font-extrabold text-white whitespace-nowrap"
          style={{ textShadow: '0 1px 2px rgba(0,0,0,0.75)' }}
        >
          Zapisz ustawienia
        </span>
      </button>
    </div>
  );
};

export const InlineSettingsView: React.FC<InlineSettingsViewProps> = ({
  isOpen,
  isUltraTheme,
  draft,
  savedSettings,
  protectionDraft,
  savedProtection,
  protectionMeta,
  anyClientRunning,
  animOn,
  onChangeDraft,
  onSelectServerTheme,
  onChangeProtection,
  onSave,
  onOpenProtectionFile,
  onRequestFullUninstall,
}) => {
  const [activeTab, setActiveTab] = useState<'general' | 'advanced'>('general');
  const [newPattern, setNewPattern] = useState('');
  const [newMode, setNewMode] = useState<'doNotModify' | 'doNotDelete'>('doNotModify');
  const [showDefaultsList, setShowDefaultsList] = useState(false);

  // Reset to default General tab whenever Settings opens fresh
  useEffect(() => {
    if (isOpen) {
      setActiveTab('general');
    }
  }, [isOpen]);

  const longColor = '#F0B847';
  const ultraColor = '#7DF040';
  // Everything inside Settings dynamically follows the active/selected server theme!
  const isDefaultUltra = isUltraTheme;
  const accentColor = isDefaultUltra ? ultraColor : longColor;
  const serverDisplayName = isDefaultUltra ? 'XXXOTS ULTRA' : 'XXXOTS Long';

  const hasUnsavedChanges =
    !settingsEqual(draft, savedSettings) || !protectionEqual(protectionDraft, savedProtection);

  const addProtectionRule = () => {
    const cleaned = newPattern.trim().replace(/\\/g, '/').replace(/^\/+/, '');
    if (!cleaned) return;
    if (protectionDraft[newMode].includes(cleaned)) {
      setNewPattern('');
      return;
    }
    onChangeProtection({
      ...protectionDraft,
      [newMode]: [...protectionDraft[newMode], cleaned],
    });
    setNewPattern('');
  };

  const removeProtectionRule = (mode: 'doNotModify' | 'doNotDelete', pattern: string) => {
    onChangeProtection({
      ...protectionDraft,
      [mode]: protectionDraft[mode].filter((p) => p !== pattern),
    });
  };

  const allLocalEntries: Array<{ mode: 'doNotModify' | 'doNotDelete'; pattern: string }> = [
    ...protectionDraft.doNotModify.map((pattern) => ({ mode: 'doNotModify' as const, pattern })),
    ...protectionDraft.doNotDelete.map((pattern) => ({ mode: 'doNotDelete' as const, pattern })),
  ];

  const themeTransition = animOn
    ? 'background 0.26s ease, background-color 0.26s ease, border-color 0.26s ease, box-shadow 0.26s ease, color 0.22s ease'
    : 'none';

  const renderServerPill = (
    id: ServerId,
    title: string,
    iconSrc: string,
    pillAccent: string
  ) => {
    const selected = draft.defaultServerId === id;
    return (
      <button
        type="button"
        onClick={() => {
          onSelectServerTheme(id);
          onChangeDraft({ ...draft, defaultServerId: id });
        }}
        className="flex items-center gap-[5px] px-[10px] py-[5px] rounded-[6px] cursor-pointer focus:outline-none whitespace-nowrap"
        style={{
          backgroundColor: selected ? `${pillAccent}38` : 'rgba(255, 255, 255, 0.04)',
          border: `${selected ? '1.3px' : '1px'} solid ${
            selected ? `${pillAccent}eb` : 'rgba(255, 255, 255, 0.10)'
          }`,
          boxShadow: selected ? `0 0 6px ${pillAccent}52` : 'none',
          transition: animOn ? 'all 0.22s ease' : 'none',
        }}
      >
        <img src={iconSrc} alt="" draggable={false} className="w-[15px] h-[15px] object-contain" />
        <span
          className="text-[11px]"
          style={{
            fontWeight: selected ? 700 : 500,
            color: selected ? pillAccent : 'rgba(255, 255, 255, 0.62)',
          }}
        >
          {title}
        </span>
      </button>
    );
  };

  return (
    <div className="flex flex-col gap-[10px] w-full h-full px-[22px] pt-[11px] pb-[9px]">
      {/* Hero Header + Default Server Selector (100% reactive to selected server theme) */}
      <div
        className="flex items-center justify-between gap-[12px] px-[14px] py-[9px] rounded-[11px] shrink-0"
        style={{
          background: `linear-gradient(to right, ${accentColor}3d, ${accentColor}12, ${accentColor}1f), rgba(0, 0, 0, 0.78)`,
          border: `1.4px solid ${accentColor}99`,
          boxShadow: `0 2px 10px ${accentColor}38`,
          transition: themeTransition,
        }}
      >
        <div className="flex items-center gap-[11px] min-w-0">
          <div
            className="w-[3.5px] h-[32px] rounded-[2px] shrink-0"
            style={{
              background: `linear-gradient(to bottom, ${accentColor}, ${accentColor}73)`,
              boxShadow: `0 0 5px ${accentColor}bf`,
              transition: themeTransition,
            }}
          />
          <div
            className="flex items-center justify-center w-[34px] h-[34px] rounded-[8px] shrink-0"
            style={{
              backgroundColor: `${accentColor}38`,
              border: `1.2px solid ${accentColor}b8`,
              transition: themeTransition,
            }}
          >
            <SlidersHorizontal
              className="w-[15px] h-[15px]"
              style={{ color: accentColor, transition: themeTransition }}
            />
          </div>
          <div className="flex flex-col gap-[1.5px] min-w-0">
            <span
              className="text-[13.5px] font-extrabold tracking-[0.45px] text-white truncate"
              style={{ textShadow: `0 0 6px ${accentColor}52`, transition: themeTransition }}
            >
              USTAWIENIA KLIENTA I LAUNCHERA
            </span>
            <span className="text-[10px] font-medium text-white/68 truncate">
              Preferencje Windows, nazwa okna gry oraz zaawansowana ochrona plików
            </span>
          </div>
        </div>

        <div className="flex items-center gap-[7px] shrink-0">
          <span className="text-[10.5px] font-semibold text-white/72 whitespace-nowrap">
            Domyślny serwer:
          </span>
          <div className="flex items-center gap-[4px] p-[3px] rounded-[8px] bg-black/46 border border-white/10">
            {renderServerPill('long', 'XXXOTS Long', '/assets/logo_long.png', longColor)}
            {renderServerPill('ultra', 'XXXOTS ULTRA', '/assets/icon_ultra.png', ultraColor)}
          </div>
        </div>
      </div>

      {/* Section Switcher Bar: Ogólne | Zaawansowane (Ochrona plików) */}
      <div className="flex items-center justify-between shrink-0">
        <div className="flex items-center gap-[4px] p-[3px] rounded-[8px] bg-black/58 border border-white/11">
          <button
            type="button"
            onClick={() => setActiveTab('general')}
            className="flex items-center gap-[6px] px-[12px] py-[4.5px] rounded-[6px] text-[11px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'general' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'general' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'general' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'general' ? 700 : 500,
              boxShadow: activeTab === 'general' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <Monitor className="w-[12px] h-[12px]" />
            <span>Ogólne</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('advanced')}
            className="flex items-center gap-[6px] px-[12px] py-[4.5px] rounded-[6px] text-[11px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'advanced' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'advanced' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'advanced' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'advanced' ? 700 : 500,
              boxShadow: activeTab === 'advanced' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <Shield className="w-[12px] h-[12px]" />
            <span>Zaawansowane</span>
            <span
              className="font-mono-tabular text-[9.5px] px-[5px] py-[0.5px] rounded-[4px]"
              style={{
                backgroundColor:
                  activeTab === 'advanced' ? `${accentColor}24` : 'rgba(255,255,255,0.08)',
                color: activeTab === 'advanced' ? accentColor : 'rgba(255,255,255,0.58)',
                transition: themeTransition,
              }}
            >
              Ochrona ({allLocalEntries.length})
            </span>
          </button>
        </div>

        <div className="flex items-center gap-[5px] text-[9.5px] text-white/46">
          <Info className="w-[10.5px] h-[10.5px] shrink-0" />
          <span>ESC lub Wróć na dolnym pasku zamyka ustawienia</span>
        </div>
      </div>

      {/* Main Middle Area: 2-Column General Settings OR Full-Width Advanced Protection */}
      <div className="relative flex-1 min-h-0">
        {/* TAB 1: OGÓLNE (Clean 2-Column Layout Matching macOS Rhythm) */}
        <div
          className="absolute inset-0 grid grid-cols-2 gap-[12px]"
          style={{
            opacity: activeTab === 'general' ? 1 : 0,
            transform:
              activeTab === 'general'
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(-14px) scale(0.985)'
                  : 'none',
            pointerEvents: isOpen && activeTab === 'general' ? 'auto' : 'none',
            transition: animOn
              ? 'opacity 0.22s ease, transform 0.28s cubic-bezier(0.22, 1.2, 0.36, 1)'
              : 'none',
          }}
        >
          {/* Left Column: KLIENT GRY (Windows) */}
          <div
            className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between px-[13px] py-[8px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px]">
                <Gamepad2
                  className="w-[12px] h-[12px]"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <span className="text-[10.5px] font-extrabold tracking-[0.6px] text-white/84">
                  KLIENT GRY (WINDOWS)
                </span>
              </div>
              <span className="font-mono-tabular text-[9.5px] font-medium text-white/46 px-[6px] py-[2px] rounded-[4px] bg-white/[0.06]">
                xxx_window_title
              </span>
            </div>

            <div className="flex flex-col gap-[10px] px-[13px] py-[10px] flex-1 min-h-0">
              <SettingsOptionRow
                isOn={draft.customWindowTitle}
                title="Pokazuj nick, poziom i profesję w nazwie okna"
                subtitle="Dynamicznie aktualizuje pasek tytułu, pasek zadań Windows oraz przełącznik Alt+Tab przy logowaniu i awansie."
                accentColor={accentColor}
                animOn={animOn}
                onToggle={() =>
                  onChangeDraft({ ...draft, customWindowTitle: !draft.customWindowTitle })
                }
              />

              {/* Live Window Title Preview Chip */}
              <div
                className="flex flex-col gap-[5px] px-[10px] py-[8px] rounded-[7px] bg-black/50 border"
                style={{
                  borderColor: draft.customWindowTitle
                    ? `${accentColor}52`
                    : 'rgba(255,255,255,0.09)',
                  transition: themeTransition,
                }}
              >
                <div className="flex items-center justify-between">
                  <span className="text-[9px] font-bold uppercase tracking-[0.5px] text-white/45">
                    Podgląd nazwy okna (Alt+Tab / Pasek zadań)
                  </span>
                  <span
                    className="text-[9px] font-semibold"
                    style={{
                      color: draft.customWindowTitle ? accentColor : 'rgba(255,255,255,0.40)',
                      transition: themeTransition,
                    }}
                  >
                    {draft.customWindowTitle ? 'Aktywne' : 'Domyślne'}
                  </span>
                </div>
                <div className="flex items-center gap-[7px] px-[8px] py-[5px] rounded-[5px] bg-white/[0.05] border border-white/[0.07]">
                  <img
                    src={isDefaultUltra ? '/assets/icon_ultra.png' : '/assets/logo_long.png'}
                    alt=""
                    draggable={false}
                    className="w-[14px] h-[14px] object-contain shrink-0"
                  />
                  <span className="font-mono-tabular text-[10.5px] font-semibold text-white/92 truncate">
                    {draft.customWindowTitle
                      ? `Barbel • 2137ED • ${serverDisplayName}`
                      : serverDisplayName}
                  </span>
                </div>
              </div>

              <div className="flex-1 min-h-[4px]" />

              {/* Clean Official .exe & Protection Summary */}
              <div className="pt-[8px] border-t border-white/[0.08]">
                <p className="text-[9.5px] text-white/52 leading-relaxed">
                  Bez ingerencji w plik <span className="font-mono-tabular text-white/75">.exe</span> —
                  oficjalne aktualizacje klienta działają zawsze, a Twoje configi, hotkeys, minimapa i
                  lootlista są automatycznie chronione.
                </p>
              </div>
            </div>
          </div>

          {/* Right Column: LAUNCHER I ZACHOWANIE (1:1 macOS Right Column Parity) */}
          <div
            className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between px-[13px] py-[8px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px]">
                <Monitor
                  className="w-[12px] h-[12px]"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <span className="text-[10.5px] font-extrabold tracking-[0.6px] text-white/84">
                  LAUNCHER I ZACHOWANIE
                </span>
              </div>
              <span className="font-mono-tabular text-[9.5px] font-medium text-white/46 px-[6px] py-[2px] rounded-[4px] bg-white/[0.06]">
                Windows
              </span>
            </div>

            <div className="flex flex-col gap-[8px] px-[13px] py-[10px] flex-1 min-h-0">
              <SettingsOptionRow
                isOn={draft.enableAnimations}
                title="Animacje i efekty wizualne launchera"
                subtitle="Pulsujące poświaty, efekt shine na przycisku, płynne przejścia i animacje hover."
                accentColor={accentColor}
                animOn={animOn}
                onToggle={() =>
                  onChangeDraft({ ...draft, enableAnimations: !draft.enableAnimations })
                }
              />

              <div className="w-full h-[1px] bg-white/[0.08]" />

              <SettingsOptionRow
                isOn={draft.reactivateOnClientsClosed}
                title="Aktywuj launcher po zamknięciu ostatniego klienta"
                subtitle={
                  draft.autoCloseOnPlay
                    ? 'Działa, gdy launcher pozostaje otwarty w tle (wyłącz auto-zamykanie poniżej).'
                    : 'Gdy zamkniesz wszystkie okna gry, launcher wraca na wierzch i odzyskuje fokus.'
                }
                accentColor={accentColor}
                animOn={animOn}
                disabled={draft.autoCloseOnPlay}
                onToggle={() =>
                  onChangeDraft({
                    ...draft,
                    reactivateOnClientsClosed: !draft.reactivateOnClientsClosed,
                  })
                }
              />

              <div className="w-full h-[1px] bg-white/[0.08]" />

              {/* Split autoCloseOnPlay + indented relaunchOnClientsClosed sub-option */}
              <div className="flex flex-col gap-[7px]">
                <SettingsOptionRow
                  isOn={draft.autoCloseOnPlay}
                  title="Zamykaj launcher automatycznie po kliknięciu Graj"
                  subtitle="Zamyka launcher w tle po uruchomieniu gry (zostaw OFF pod szybkie MC)."
                  accentColor={accentColor}
                  animOn={animOn}
                  onToggle={() =>
                    onChangeDraft({ ...draft, autoCloseOnPlay: !draft.autoCloseOnPlay })
                  }
                />

                <div className="flex items-start gap-[8px] pl-[14px]">
                  <CornerDownRight
                    className="w-[12px] h-[12px] mt-[3px] shrink-0"
                    style={{
                      color: draft.autoCloseOnPlay
                        ? `${accentColor}e0`
                        : 'rgba(255, 255, 255, 0.24)',
                      transition: themeTransition,
                    }}
                  />
                  <SettingsOptionRow
                    isOn={draft.relaunchOnClientsClosed}
                    title="Uruchom launcher ponownie po zamknięciu ostatniego klienta"
                    subtitle="Lekki obserwator w tle automatycznie otworzy launcher na nowo po wyjściu ze wszystkich okien gry."
                    accentColor={accentColor}
                    animOn={animOn}
                    disabled={!draft.autoCloseOnPlay}
                    isSubOption
                    onToggle={() =>
                      onChangeDraft({
                        ...draft,
                        relaunchOnClientsClosed: !draft.relaunchOnClientsClosed,
                      })
                    }
                  />
                </div>
              </div>
            </div>
          </div>
        </div>

        {/* TAB 2: ZAAWANSOWANE (Full-Width File & Folder Protection Manager) */}
        <div
          className="absolute inset-0 flex flex-col rounded-[10px] bg-black/62 border overflow-hidden"
          style={{
            borderColor: `${accentColor}30`,
            opacity: activeTab === 'advanced' ? 1 : 0,
            transform:
              activeTab === 'advanced'
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(14px) scale(0.985)'
                  : 'none',
            pointerEvents: isOpen && activeTab === 'advanced' ? 'auto' : 'none',
            transition: animOn
              ? 'opacity 0.22s ease, transform 0.28s cubic-bezier(0.22, 1.2, 0.36, 1), border-color 0.26s ease'
              : 'none',
          }}
        >
          <div className="flex items-center justify-between px-[13px] py-[8px] bg-white/[0.035] border-b border-white/9 shrink-0">
            <div className="flex items-center gap-[7px]">
              <Shield
                className="w-[12px] h-[12px]"
                style={{ color: accentColor, transition: themeTransition }}
              />
              <span className="text-[10.5px] font-extrabold tracking-[0.6px] text-white/84">
                ZAAWANSOWANE — OCHRONA PLIKÓW I FOLDERÓW
              </span>
            </div>
            <button
              type="button"
              onClick={onOpenProtectionFile}
              title={`Otwórz ${protectionMeta.localFilePath}`}
              className="flex items-center gap-[4px] font-mono-tabular text-[9.5px] font-medium text-white/65 hover:text-white px-[7px] py-[2.5px] rounded-[4px] bg-white/[0.06] hover:bg-white/[0.12] cursor-pointer transition-colors"
            >
              <FileCode2 className="w-[10px] h-[10px]" />
              <span>Otwórz protection_rules.local.json</span>
            </button>
          </div>

          <div className="flex flex-col gap-[8px] px-[14px] py-[10px] flex-1 min-h-0">
            {/* Add Rule Row */}
            <div className="flex items-center gap-[6px] shrink-0">
              <input
                type="text"
                value={newPattern}
                onChange={(e) => setNewPattern(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') {
                    e.preventDefault();
                    addProtectionRule();
                  }
                }}
                placeholder="Wpisz ścieżkę lub wzorzec, np. mods/moj_mod/** albo data/images/custom.png"
                className="flex-1 min-w-0 h-[28px] px-[9px] rounded-[5px] bg-black/55 border border-white/15 focus:border-white/40 text-[10.5px] font-mono-tabular text-white placeholder:text-white/32 focus:outline-none"
              />
              <div className="flex items-center p-[2px] rounded-[5px] bg-black/55 border border-white/12 shrink-0">
                <button
                  type="button"
                  onClick={() => setNewMode('doNotModify')}
                  className="px-[8px] py-[3.5px] rounded-[4px] text-[10px] font-semibold cursor-pointer whitespace-nowrap"
                  style={{
                    backgroundColor:
                      newMode === 'doNotModify' ? `${accentColor}30` : 'transparent',
                    color: newMode === 'doNotModify' ? accentColor : 'rgba(255,255,255,0.55)',
                    transition: themeTransition,
                  }}
                >
                  Nie zmieniaj
                </button>
                <button
                  type="button"
                  onClick={() => setNewMode('doNotDelete')}
                  className="px-[8px] py-[3.5px] rounded-[4px] text-[10px] font-semibold cursor-pointer whitespace-nowrap"
                  style={{
                    backgroundColor:
                      newMode === 'doNotDelete' ? 'rgba(56, 189, 248, 0.22)' : 'transparent',
                    color: newMode === 'doNotDelete' ? '#7DD3FC' : 'rgba(255,255,255,0.55)',
                  }}
                >
                  Nie usuwaj
                </button>
              </div>
              <button
                type="button"
                onClick={addProtectionRule}
                title="Dodaj regułę ochrony"
                className="flex items-center gap-[4px] h-[28px] px-[10px] rounded-[5px] text-[10.5px] font-bold cursor-pointer shrink-0"
                style={{
                  backgroundColor: `${accentColor}28`,
                  border: `1px solid ${accentColor}75`,
                  color: accentColor,
                  transition: themeTransition,
                }}
              >
                <Plus className="w-[13px] h-[13px]" />
                <span>Dodaj</span>
              </button>
            </div>

            {/* User Rules Grid/List */}
            <div className="flex flex-col gap-[4px] flex-1 min-h-0 overflow-y-auto pr-[2px]">
              {allLocalEntries.length === 0 ? (
                <div className="flex flex-col items-center justify-center flex-1 py-[14px] text-center rounded-[6px] bg-white/[0.025] border border-dashed border-white/10">
                  <span className="text-[11px] font-medium text-white/55">
                    Brak własnych reguł w protection_rules.local.json
                  </span>
                  <span className="text-[9.8px] text-white/38 mt-[2px]">
                    Wbudowana ochrona config.otml, hotkeys, minimapy (*.otmm/*.otcm), lootlisty i modów jest zawsze aktywna.
                  </span>
                </div>
              ) : (
                <div className="grid grid-cols-2 gap-[6px]">
                  {allLocalEntries.map((entry) => (
                    <div
                      key={`${entry.mode}:${entry.pattern}`}
                      className="flex items-center justify-between gap-[6px] px-[9px] py-[5.5px] rounded-[5px] bg-white/[0.04] border border-white/[0.07]"
                    >
                      <span className="font-mono-tabular text-[10px] text-white/88 truncate">
                        {entry.pattern}
                      </span>
                      <div className="flex items-center gap-[6px] shrink-0">
                        <span
                          className="text-[9.2px] font-semibold whitespace-nowrap"
                          style={{
                            color: entry.mode === 'doNotModify' ? accentColor : '#7DD3FC',
                            transition: themeTransition,
                          }}
                        >
                          {entry.mode === 'doNotModify' ? 'Nie zmieniaj' : 'Nie usuwaj'}
                        </span>
                        <button
                          type="button"
                          onClick={() => removeProtectionRule(entry.mode, entry.pattern)}
                          className="text-white/40 hover:text-red-400 cursor-pointer p-[2px]"
                          title="Usuń regułę"
                        >
                          <X className="w-[11px] h-[11px]" />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>

            {/* Built-in OTClient Defaults Bar */}
            <div className="pt-[6px] border-t border-white/[0.08] shrink-0">
              <button
                type="button"
                onClick={() => setShowDefaultsList((v) => !v)}
                className="flex items-center justify-between w-full text-[9.5px] text-white/60 hover:text-white/88 cursor-pointer"
              >
                <span className="font-medium">
                  Wbudowana ochrona (protection_rules.json): config.otml, hotkeys, *.otmm/*.otcm, lootlist, mods/xxxotsrc.lua, mods/xxx_window_title/** (pliki *.exe aktualizują się zawsze)
                </span>
                <span className="font-mono-tabular text-[9px] text-white/45 ml-[8px] whitespace-nowrap">
                  {showDefaultsList ? 'Ukryj' : 'Szczegóły'}
                </span>
              </button>
              {showDefaultsList && (
                <div className="mt-[5px] p-[6px] rounded-[5px] bg-black/50 border border-white/8 max-h-[54px] overflow-y-auto font-mono-tabular text-[9px] text-white/58 leading-relaxed">
                  <div>
                    <span style={{ color: accentColor }}>do_not_modify:</span>{' '}
                    {protectionMeta.defaults.doNotModify.join(', ')}
                  </div>
                  <div className="mt-[2px]">
                    <span className="text-sky-300">do_not_delete:</span>{' '}
                    {protectionMeta.defaults.doNotDelete.join(', ')}
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Bottom Action Bar: Restore + Full Uninstall (Left, ALWAYS visible) | Animated Save Hero (Center) | Animated Unsaved Badge (Right) */}
      <div className="relative flex items-center justify-between h-[40px] shrink-0">
        <div className="flex items-center gap-[7px]">
          <button
            type="button"
            onClick={() => {
              onSelectServerTheme(DEFAULT_LAUNCHER_SETTINGS.defaultServerId);
              onChangeDraft({ ...DEFAULT_LAUNCHER_SETTINGS });
            }}
            className="spring-btn flex items-center gap-[5px] px-[10px] py-[6px] rounded-[6px] bg-white/[0.08] hover:bg-white/[0.13] border border-white/15 text-[10.5px] font-medium text-white/90 cursor-pointer whitespace-nowrap"
          >
            <RotateCcw className="w-[11px] h-[11px]" />
            <span>Przywróć domyślne</span>
          </button>

          <button
            type="button"
            disabled={anyClientRunning}
            onClick={onRequestFullUninstall}
            title={
              anyClientRunning
                ? 'Zamknij wszystkie otwarte okna gry przed pełnym odinstalowaniem'
                : 'Trwale usuwa launcher, wszystkie serwery oraz zapisane ustawienia gry'
            }
            className="spring-btn flex items-center gap-[5px] px-[10px] py-[6px] rounded-[6px] text-[10.5px] font-semibold cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap"
            style={{
              backgroundColor: 'rgba(220, 38, 38, 0.16)',
              border: '1px solid rgba(248, 113, 113, 0.42)',
              color: '#FCA5A5',
            }}
          >
            <Trash2 className="w-[11px] h-[11px]" />
            <span>Pełne odinstalowanie</span>
          </button>
        </div>

        {/* Center Save Hero Button with Spring Enter & Exit Animation */}
        <SaveHeroButton
          visible={isOpen && hasUnsavedChanges}
          isUltraAccent={isDefaultUltra}
          accentColor={accentColor}
          animOn={animOn}
          onTap={onSave}
        />

        {/* Right Animated Status Badge */}
        <div className="relative flex items-center justify-end h-[24px] min-w-[162px]">
          <div
            className="absolute right-0 flex items-center gap-[7px]"
            style={{
              opacity: hasUnsavedChanges ? 1 : 0,
              transform: hasUnsavedChanges
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(8px) scale(0.88)'
                  : 'none',
              pointerEvents: isOpen && hasUnsavedChanges ? 'auto' : 'none',
              transition: animOn
                ? 'opacity 0.24s ease, transform 0.30s cubic-bezier(0.22, 1.24, 0.36, 1)'
                : 'none',
            }}
          >
            <RadarDot color={accentColor} pulse={isOpen && hasUnsavedChanges} animOn={animOn} size={12} />
            <span
              className={`text-[11.5px] font-bold whitespace-nowrap ${
                animOn && isOpen && hasUnsavedChanges ? 'anim-radar-text' : ''
              }`}
              style={
                {
                  color: accentColor,
                  transition: themeTransition,
                  '--radar-glow-soft': `${accentColor}33`,
                  '--radar-glow-strong': `${accentColor}cc`,
                } as React.CSSProperties
              }
            >
              Niezapisane zmiany
            </span>
          </div>

          <div
            className="absolute right-0 flex items-center gap-[5px] text-white/34"
            style={{
              opacity: hasUnsavedChanges ? 0 : 1,
              pointerEvents: isOpen && !hasUnsavedChanges ? 'auto' : 'none',
              transition: animOn ? 'opacity 0.20s ease' : 'none',
            }}
          >
            <CheckCircle className="w-[11px] h-[11px]" />
            <span className="text-[10.5px] font-medium whitespace-nowrap">
              Brak niezapisanych zmian
            </span>
          </div>
        </div>
      </div>
    </div>
  );
};
