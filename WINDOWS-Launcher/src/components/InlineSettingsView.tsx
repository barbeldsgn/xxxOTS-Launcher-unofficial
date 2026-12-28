import React, { useEffect, useRef, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle,
  CheckCircle2,
  Copy,
  CornerDownRight,
  DownloadCloud,
  ExternalLink,
  EyeOff,
  FileCode2,
  FilePlus2,
  FileText,
  FolderOpen,
  Info,
  Monitor,
  MousePointerClick,
  Package,
  Plus,
  RotateCcw,
  Shield,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  Terminal,
  Trash2,
  Wrench,
  X,
} from 'lucide-react';
import {
  BARBEL_MODS_CHANGELOG_WEB_URL,
  ChangelogSource,
  DEFAULT_LAUNCHER_SETTINGS,
  LAUNCHER_CHANGELOG_WEB_URL,
  LauncherSettings,
  LogLine,
  ProtectionRuleSet,
  ProtectionState,
  RunningCounts,
  SERVER_PROFILES,
  ServerId,
  ServerRuntimeState,
  getClientBinaryBadge,
  getProtectionRuleDescription,
  isDefaultProtectionPattern,
  normalizeProtectionPattern,
  protectionEqual,
  settingsEqual,
} from '../types/launcher';
import {
  CURRENT_PROTECTION_RULES_VERSION,
  formatBarbelModsServerList,
  getBarbelModsToggleChanges,
  getRepairButtonLabel,
} from '../utils/barbelMods';
import { RadarDot } from './RadarDot';

interface InlineSettingsViewProps {
  isOpen: boolean;
  isUltraTheme: boolean;
  launcherVersion: string;
  availableLauncherVersion: string | null;
  draft: LauncherSettings;
  savedSettings: LauncherSettings;
  protectionDraft: ProtectionRuleSet;
  savedProtection: ProtectionRuleSet;
  protectionMeta: ProtectionState;
  logs: LogLine[];
  anyClientRunning: boolean;
  animOn: boolean;
  saveAckToken: number;
  barbelModsLongInstalledVersion: string | null;
  barbelModsUltraInstalledVersion: string | null;
  barbelModsRemoteVersion: string | null;
  barbelModsWikiDate: string | null;
  barbelModsError: string | null;
  onChangeDraft: (next: LauncherSettings) => void;
  onSelectServerTheme: (id: ServerId) => void;
  onChangeProtection: (next: ProtectionRuleSet) => void;
  onSave: () => Promise<boolean>;
  onClearLogs: () => void;
  onOpenProtectionFile: () => void;
  onOpenExternalUrl: (url: string) => void;
  onOpenChangelog: (source: ChangelogSource, targetVersion?: string | null) => void;
  onBrowseProtectionPath: (pickFolder: boolean) => Promise<string | null>;
  onRequestFullUninstall: () => void;
  onRequestRestoreProtectionDefaults: () => void;
  serverStates: Record<ServerId, ServerRuntimeState>;
  runningCounts: RunningCounts;
  anyOperationBusy: boolean;
  onRepairExe: (serverId: ServerId) => void;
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
    <div className="flex flex-col gap-[1px] flex-1 min-w-0">
      <span
        className="font-semibold leading-[1.24]"
        style={{
          fontSize: isSubOption ? '11px' : '11.3px',
          color: `rgba(255,255,255,${disabled ? 0.44 : isSubOption ? 0.88 : 0.94})`,
        }}
      >
        {title}
      </span>
      <span
        className="text-[9.5px] leading-[1.24]"
        style={{ color: `rgba(255,255,255,${disabled ? 0.32 : 0.56})` }}
      >
        {subtitle}
      </span>
    </div>
  </div>
);

interface SaveHeroButtonProps {
  visible: boolean;
  isSavedPhase: boolean;
  isUltraAccent: boolean;
  accentColor: string;
  animOn: boolean;
  onTap: () => void;
}

const SaveHeroButton: React.FC<SaveHeroButtonProps> = ({
  visible,
  isSavedPhase,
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
  const prevSavedRef = useRef(false);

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

  useEffect(() => {
    if (isSavedPhase && !prevSavedRef.current && animOn) {
      setShineKey((k) => k + 1);
      setBounceKick(true);
      const t = setTimeout(() => setBounceKick(false), 180);
      prevSavedRef.current = true;
      return () => clearTimeout(t);
    }
    if (!isSavedPhase) {
      prevSavedRef.current = false;
    }
  }, [isSavedPhase, animOn]);

  const bgGradient = isSavedPhase
    ? 'linear-gradient(to bottom, rgb(34, 197, 94), rgb(21, 128, 61))'
    : isUltraAccent
      ? 'linear-gradient(to bottom, rgb(107, 199, 41), rgb(61, 133, 20))'
      : 'linear-gradient(to bottom, rgb(240, 148, 31), rgb(168, 82, 13))';

  const borderColor = isSavedPhase
    ? 'rgba(134, 239, 172, 0.96)'
    : `${accentColor}${hovered ? 'fa' : 'c2'}`;

  const btnScale = !animOn
    ? 1
    : isSavedPhase
      ? bounceKick
        ? 1.07
        : 1.02
      : pressed
        ? 0.94
        : bounceKick
          ? 1.06
          : hovered
            ? 1.035
            : 1;
  const btnOffsetY = !animOn ? 0 : isSavedPhase ? -0.5 : pressed ? 1.5 : hovered ? -1 : 0;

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
            : 'transform 0.24s cubic-bezier(0.4, 0, 0.2, 1), opacity 0.20s ease-in'
          : 'none',
      }}
    >
      <button
        type="button"
        tabIndex={visible && !isSavedPhase ? 0 : -1}
        onClick={() => {
          if (!visible || isSavedPhase) return;
          if (animOn) {
            setBounceKick(true);
            setTimeout(() => setBounceKick(false), 110);
          }
          onTap();
        }}
        onMouseDown={() => {
          if (!isSavedPhase) setPressed(true);
        }}
        onMouseUp={() => setPressed(false)}
        onMouseEnter={() => {
          if (!isSavedPhase) {
            setHovered(true);
            if (animOn) setShineKey((k) => k + 1);
          }
        }}
        onMouseLeave={() => {
          setHovered(false);
          setPressed(false);
        }}
        className={`relative flex items-center justify-center gap-[7px] w-[206px] h-[36px] rounded-[7px] overflow-hidden focus:outline-none ${
          isSavedPhase ? 'cursor-default' : 'cursor-pointer'
        } ${
          animOn && visible
            ? isSavedPhase
              ? 'anim-saved-flash'
              : 'anim-save-pulse'
            : ''
        }`}
        style={
          {
            background: bgGradient,
            border: `1.5px solid ${borderColor}`,
            boxShadow: isSavedPhase && !visible ? '0 0 12px rgba(34, 197, 94, 0.45)' : undefined,
            transform: `translateY(${btnOffsetY}px) scale(${btnScale})`,
            filter: !isSavedPhase && pressed ? 'brightness(0.96)' : !isSavedPhase && hovered ? 'brightness(1.08)' : 'none',
            transition: animOn
              ? 'transform 0.24s cubic-bezier(0.22, 1.25, 0.36, 1), filter 0.14s ease, border-color 0.24s ease, background 0.26s ease'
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
            className="absolute -top-[30px] left-0 w-[62px] h-[100px] pointer-events-none anim-save-shine-run"
            style={{
              background: isSavedPhase
                ? 'linear-gradient(to right, transparent, rgba(255,255,255,0.18), rgba(255,255,255,0.58), rgba(255,255,255,0.18), transparent)'
                : 'linear-gradient(to right, transparent, rgba(255,255,255,0.10), rgba(255,255,255,0.36), rgba(255,255,255,0.10), transparent)',
            }}
          />
        )}
        <CheckCircle2
          key={isSavedPhase ? 'saved-icon' : 'dirty-icon'}
          className={`relative z-10 w-[14.5px] h-[14.5px] text-white ${
            isSavedPhase && animOn ? 'anim-saved-check' : ''
          }`}
        />
        <span
          className="relative z-10 text-[12.5px] font-extrabold text-white whitespace-nowrap tracking-[0.15px]"
          style={{ textShadow: '0 1px 2px rgba(0,0,0,0.65)' }}
        >
          {isSavedPhase ? 'Zapisano!' : 'Zapisz ustawienia'}
        </span>
      </button>
    </div>
  );
};

export const InlineSettingsView: React.FC<InlineSettingsViewProps> = ({
  isOpen,
  isUltraTheme,
  launcherVersion,
  availableLauncherVersion,
  draft,
  savedSettings,
  protectionDraft,
  savedProtection,
  protectionMeta,
  logs,
  anyClientRunning,
  animOn,
  saveAckToken,
  barbelModsLongInstalledVersion,
  barbelModsUltraInstalledVersion,
  barbelModsRemoteVersion,
  barbelModsWikiDate,
  barbelModsError,
  onChangeDraft,
  onSelectServerTheme,
  onChangeProtection,
  onSave,
  onClearLogs,
  onOpenProtectionFile,
  onOpenExternalUrl,
  onOpenChangelog,
  onBrowseProtectionPath,
  onRequestFullUninstall,
  onRequestRestoreProtectionDefaults,
  serverStates,
  runningCounts,
  anyOperationBusy,
  onRepairExe,
}) => {
  const [activeTab, setActiveTab] = useState<'general' | 'updates' | 'advanced' | 'log'>('general');
  const [repairServerId, setRepairServerId] = useState<ServerId>(savedSettings.defaultServerId);
  const [newPattern, setNewPattern] = useState('');
  const [newMode, setNewMode] = useState<'doNotModify' | 'doNotDelete'>('doNotModify');
  const [browseNotice, setBrowseNotice] = useState<string | null>(null);
  const [savePhase, setSavePhase] = useState<'idle' | 'saved' | 'hiding'>('idle');
  const [logCopied, setLogCopied] = useState(false);
  const savedTimerRef = useRef<number | null>(null);
  const savedResetTimerRef = useRef<number | null>(null);
  const copiedTimerRef = useRef<number | null>(null);
  const lastSaveAckRef = useRef<number>(saveAckToken);
  const logEndRef = useRef<HTMLDivElement | null>(null);

  const clearSavedTimer = () => {
    if (savedTimerRef.current !== null) {
      window.clearTimeout(savedTimerRef.current);
      savedTimerRef.current = null;
    }
    if (savedResetTimerRef.current !== null) {
      window.clearTimeout(savedResetTimerRef.current);
      savedResetTimerRef.current = null;
    }
  };

  // Reset to default General tab whenever Settings opens fresh
  useEffect(() => {
    if (isOpen) {
      setActiveTab('general');
      setRepairServerId(savedSettings.defaultServerId);
      setBrowseNotice(null);
      setSavePhase('idle');
      setLogCopied(false);
      clearSavedTimer();
    } else {
      setSavePhase('idle');
      setLogCopied(false);
      clearSavedTimer();
    }
    return () => {
      clearSavedTimer();
      if (copiedTimerRef.current !== null) {
        window.clearTimeout(copiedTimerRef.current);
        copiedTimerRef.current = null;
      }
    };
  }, [isOpen, savedSettings.defaultServerId]);

  useEffect(() => {
    if (isOpen && activeTab === 'log') {
      logEndRef.current?.scrollIntoView({ behavior: 'auto' });
    }
  }, [isOpen, activeTab, logs]);

  const longColor = '#F0B847';
  const ultraColor = '#7DF040';
  // Everything inside Settings dynamically follows the active/selected server theme!
  const isDefaultUltra = isUltraTheme;
  const accentColor = isDefaultUltra ? ultraColor : longColor;

  const hasUnsavedChanges =
    !settingsEqual(draft, savedSettings) || !protectionEqual(protectionDraft, savedProtection);

  // If user edits anything while the 2s "Zapisano!" state (or its fade-out) is active, snap back to active Save button
  useEffect(() => {
    if (hasUnsavedChanges && savePhase !== 'idle') {
      clearSavedTimer();
      setSavePhase('idle');
    }
  }, [hasUnsavedChanges, savePhase]);

  const triggerSavedFlash = () => {
    clearSavedTimer();
    setSavePhase('saved');
    savedTimerRef.current = window.setTimeout(() => {
      savedTimerRef.current = null;
      // Keep green "Zapisano!" appearance throughout the entire fade-out animation
      setSavePhase('hiding');
      savedResetTimerRef.current = window.setTimeout(() => {
        savedResetTimerRef.current = null;
        setSavePhase('idle');
      }, animOn ? 280 : 20);
    }, 2000);
  };

  useEffect(() => {
    if (saveAckToken !== lastSaveAckRef.current) {
      lastSaveAckRef.current = saveAckToken;
      if (isOpen) {
        triggerSavedFlash();
      }
    }
  }, [saveAckToken, isOpen]);

  const handleSaveClick = async () => {
    try {
      const savedImmediately = await onSave();
      if (savedImmediately) {
        triggerSavedFlash();
      }
    } catch {
      // Parent handler reports errors via the launcher banner
    }
  };

  const addProtectionRule = () => {
    const cleaned = normalizeProtectionPattern(newPattern);
    if (!cleaned) return;
    const key = cleaned.toLowerCase();
    const otherMode = newMode === 'doNotModify' ? 'doNotDelete' : 'doNotModify';
    const nextOther = protectionDraft[otherMode].filter(
      (p) => normalizeProtectionPattern(p).toLowerCase() !== key
    );
    const alreadyInTarget = protectionDraft[newMode].some(
      (p) => normalizeProtectionPattern(p).toLowerCase() === key
    );
    onChangeProtection({
      ...protectionDraft,
      version: CURRENT_PROTECTION_RULES_VERSION,
      [otherMode]: nextOther,
      [newMode]: alreadyInTarget ? protectionDraft[newMode] : [...protectionDraft[newMode], cleaned],
    });
    setNewPattern('');
    setBrowseNotice(null);
  };

  const toggleProtectionRuleMode = (mode: 'doNotModify' | 'doNotDelete', pattern: string) => {
    const targetMode = mode === 'doNotModify' ? 'doNotDelete' : 'doNotModify';
    const key = normalizeProtectionPattern(pattern).toLowerCase();
    const filteredSource = protectionDraft[mode].filter((p) => p !== pattern);
    const alreadyInTarget = protectionDraft[targetMode].some(
      (p) => normalizeProtectionPattern(p).toLowerCase() === key
    );
    onChangeProtection({
      ...protectionDraft,
      version: CURRENT_PROTECTION_RULES_VERSION,
      [mode]: filteredSource,
      [targetMode]: alreadyInTarget
        ? protectionDraft[targetMode]
        : [...protectionDraft[targetMode], pattern],
    });
  };

  const removeProtectionRule = (mode: 'doNotModify' | 'doNotDelete', pattern: string) => {
    onChangeProtection({
      ...protectionDraft,
      version: CURRENT_PROTECTION_RULES_VERSION,
      [mode]: protectionDraft[mode].filter((p) => p !== pattern),
    });
  };

  const handleBrowsePath = async (pickFolder: boolean) => {
    setBrowseNotice(null);
    try {
      const picked = await onBrowseProtectionPath(pickFolder);
      if (picked) {
        setNewPattern(picked);
      }
    } catch (err) {
      const msg =
        typeof err === 'string'
          ? err
          : (err as Error)?.message || 'Nie udało się wybrać ścieżki.';
      setBrowseNotice(msg);
    }
  };

  const handleCopyLogs = async () => {
    if (logs.length === 0) return;
    const text = logs.map((l) => l.text).join('\n');
    try {
      await navigator.clipboard.writeText(text);
    } catch {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
    }
    setLogCopied(true);
    if (copiedTimerRef.current !== null) {
      window.clearTimeout(copiedTimerRef.current);
    }
    copiedTimerRef.current = window.setTimeout(() => {
      copiedTimerRef.current = null;
      setLogCopied(false);
    }, 1800);
  };

  const getLogLineColor = (text: string): string => {
    if (text.includes('BŁĄD') || text.includes('BLAD')) return '#FCA5A5';
    if (text.includes('OSTRZEŻENIE') || text.includes('UWAGA')) return '#FCD34D';
    if (text.includes('SUKCES') || text.includes('[BarbelMods]')) return accentColor;
    if (text.includes('clean / PPM')) return '#FFFFFF';
    return 'rgba(255, 255, 255, 0.88)';
  };

  const handleContextualRestoreClick = () => {
    if (activeTab === 'general') {
      onSelectServerTheme(DEFAULT_LAUNCHER_SETTINGS.defaultServerId);
      onChangeDraft({
        ...draft,
        defaultServerId: DEFAULT_LAUNCHER_SETTINGS.defaultServerId,
        singleServerMode: DEFAULT_LAUNCHER_SETTINGS.singleServerMode,
        enableAnimations: DEFAULT_LAUNCHER_SETTINGS.enableAnimations,
        autoCloseOnPlay: DEFAULT_LAUNCHER_SETTINGS.autoCloseOnPlay,
        relaunchOnClientsClosed: DEFAULT_LAUNCHER_SETTINGS.relaunchOnClientsClosed,
        reactivateOnClientsClosed: DEFAULT_LAUNCHER_SETTINGS.reactivateOnClientsClosed,
      });
    } else if (activeTab === 'updates') {
      onChangeDraft({
        ...draft,
        autoCheckLauncherUpdates: DEFAULT_LAUNCHER_SETTINGS.autoCheckLauncherUpdates,
        autoInstallLauncherUpdates: DEFAULT_LAUNCHER_SETTINGS.autoInstallLauncherUpdates,
        enableBarbelModsLong: DEFAULT_LAUNCHER_SETTINGS.enableBarbelModsLong,
        enableBarbelModsUltra: DEFAULT_LAUNCHER_SETTINGS.enableBarbelModsUltra,
      });
    } else if (activeTab === 'advanced') {
      onRequestRestoreProtectionDefaults();
    }
  };

  const rawLocalEntries: Array<{
    mode: 'doNotModify' | 'doNotDelete';
    pattern: string;
    isDefault: boolean;
    clientBinaryBadge: string | null;
    description: string;
  }> = [
    ...protectionDraft.doNotModify.map((pattern) => ({
      mode: 'doNotModify' as const,
      pattern,
      isDefault: isDefaultProtectionPattern(pattern),
      clientBinaryBadge: getClientBinaryBadge(pattern),
      description: getProtectionRuleDescription(pattern, 'doNotModify'),
    })),
    ...protectionDraft.doNotDelete.map((pattern) => ({
      mode: 'doNotDelete' as const,
      pattern,
      isDefault: isDefaultProtectionPattern(pattern),
      clientBinaryBadge: getClientBinaryBadge(pattern),
      description: getProtectionRuleDescription(pattern, 'doNotDelete'),
    })),
  ];

  // Wyróżnij i przypnij reguły plików klienta (.exe / .app) na górze listy
  const allLocalEntries = [
    ...rawLocalEntries.filter((e) => e.clientBinaryBadge !== null),
    ...rawLocalEntries.filter((e) => e.clientBinaryBadge === null),
  ];

  const hasExeProtectionRule = allLocalEntries.some((e) => e.clientBinaryBadge === 'Klient (.exe)');

  const protectClientExeQuick = () => {
    const key = '*.exe';
    const nextDelete = protectionDraft.doNotDelete.filter(
      (p) => normalizeProtectionPattern(p).toLowerCase() !== key
    );
    const alreadyInModify = protectionDraft.doNotModify.some(
      (p) => normalizeProtectionPattern(p).toLowerCase() === key
    );
    onChangeProtection({
      ...protectionDraft,
      version: CURRENT_PROTECTION_RULES_VERSION,
      doNotDelete: nextDelete,
      doNotModify: alreadyInModify
        ? protectionDraft.doNotModify
        : ['*.exe', ...protectionDraft.doNotModify],
    });
  };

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
      {/* Hero Header + Default Server Selector & Single-Server Mode Toggle */}
      <div
        className="flex items-center justify-between gap-[12px] px-[14px] py-[7px] rounded-[11px] shrink-0"
        style={{
          background: `linear-gradient(to right, ${accentColor}3d, ${accentColor}12, ${accentColor}1f), rgba(0, 0, 0, 0.78)`,
          border: `1.4px solid ${accentColor}99`,
          boxShadow: `0 2px 10px ${accentColor}38`,
          transition: themeTransition,
        }}
      >
        <div className="flex items-center gap-[11px] min-w-0">
          <div
            className="w-[3.5px] h-[34px] rounded-[2px] shrink-0"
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
              Preferencje launchera Windows oraz zaawansowana ochrona plików
            </span>
          </div>
        </div>

        <div className="flex flex-col items-end gap-[5px] shrink-0">
          <div className="flex items-center gap-[7px]">
            <span className="text-[10.5px] font-semibold text-white/72 whitespace-nowrap">
              Domyślny serwer:
            </span>
            <div className="flex items-center gap-[4px] p-[2.5px] rounded-[8px] bg-black/46 border border-white/10">
              {renderServerPill('long', 'XXXOTS Long', '/assets/logo_long.png', longColor)}
              {renderServerPill('ultra', 'XXXOTS ULTRA', '/assets/icon_ultra.png', ultraColor)}
            </div>
          </div>

          <button
            type="button"
            role="switch"
            aria-checked={draft.singleServerMode}
            onClick={() =>
              onChangeDraft({ ...draft, singleServerMode: !draft.singleServerMode })
            }
            title={
              draft.defaultServerId === 'ultra'
                ? 'Ukrywa XXXOTS Long i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS ULTRA)'
                : 'Ukrywa XXXOTS ULTRA i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS Long)'
            }
            className="flex items-center gap-[7px] px-[8px] py-[2.5px] rounded-[7px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: draft.singleServerMode
                ? `${accentColor}20`
                : 'rgba(0, 0, 0, 0.34)',
              border: `1px solid ${
                draft.singleServerMode ? `${accentColor}99` : 'rgba(255, 255, 255, 0.11)'
              }`,
              transition: themeTransition,
            }}
          >
            <EyeOff
              className="w-[10.5px] h-[10.5px] shrink-0"
              style={{
                color: draft.singleServerMode ? accentColor : 'rgba(255, 255, 255, 0.56)',
                transition: themeTransition,
              }}
            />
            <span
              className="text-[10.2px] font-semibold leading-none"
              style={{
                color: draft.singleServerMode ? '#FFFFFF' : 'rgba(255, 255, 255, 0.74)',
              }}
            >
              Ukryj drugi serwer
            </span>
            <span className="text-[9.2px] font-medium text-white/46 leading-none">
              • tylko {draft.defaultServerId === 'ultra' ? 'ULTRA' : 'Long'}
            </span>
            <span
              className="relative inline-flex items-center w-[28px] h-[15px] rounded-full shrink-0"
              style={{
                backgroundColor: draft.singleServerMode
                  ? accentColor
                  : 'rgba(255, 255, 255, 0.18)',
                boxShadow: draft.singleServerMode ? `0 0 6px ${accentColor}77` : 'none',
                transition: animOn ? 'background-color 0.2s ease, box-shadow 0.2s ease' : 'none',
              }}
            >
              <span
                className="block w-[11px] h-[11px] rounded-full bg-white shadow"
                style={{
                  transform: draft.singleServerMode ? 'translateX(15px)' : 'translateX(2px)',
                  transition: animOn ? 'transform 0.22s var(--spring-snappy)' : 'none',
                }}
              />
            </span>
          </button>
        </div>
      </div>

      {/* Section Switcher Bar: Ogólne | Aktualizacje | Zaawansowane | Log */}
      <div className="flex items-center justify-between shrink-0">
        <div className="flex items-center gap-[4px] p-[3px] rounded-[8px] bg-black/58 border border-white/11">
          <button
            type="button"
            onClick={() => setActiveTab('general')}
            className="flex items-center gap-[5.5px] px-[10.5px] py-[4.5px] rounded-[6px] text-[10.8px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'general' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'general' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'general' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'general' ? 700 : 500,
              boxShadow: activeTab === 'general' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <Monitor className="w-[11.5px] h-[11.5px]" />
            <span>Ogólne</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('updates')}
            className="flex items-center gap-[5.5px] px-[10.5px] py-[4.5px] rounded-[6px] text-[10.8px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'updates' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'updates' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'updates' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'updates' ? 700 : 500,
              boxShadow: activeTab === 'updates' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <DownloadCloud className="w-[11.5px] h-[11.5px]" />
            <span>Aktualizacje</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('advanced')}
            className="flex items-center gap-[5.5px] px-[10.5px] py-[4.5px] rounded-[6px] text-[10.8px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'advanced' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'advanced' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'advanced' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'advanced' ? 700 : 500,
              boxShadow: activeTab === 'advanced' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <Shield className="w-[11.5px] h-[11.5px]" />
            <span>Zaawansowane</span>
            <span
              className="font-mono-tabular text-[9.2px] px-[5px] py-[0.5px] rounded-[4px]"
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

          <button
            type="button"
            onClick={() => setActiveTab('log')}
            className="flex items-center gap-[5.5px] px-[10.5px] py-[4.5px] rounded-[6px] text-[10.8px] cursor-pointer focus:outline-none whitespace-nowrap"
            style={{
              backgroundColor: activeTab === 'log' ? `${accentColor}2e` : 'transparent',
              border: `1px solid ${activeTab === 'log' ? `${accentColor}aa` : 'transparent'}`,
              color: activeTab === 'log' ? accentColor : 'rgba(255,255,255,0.62)',
              fontWeight: activeTab === 'log' ? 700 : 500,
              boxShadow: activeTab === 'log' ? `0 0 6px ${accentColor}38` : 'none',
              transition: themeTransition,
            }}
          >
            <Terminal className="w-[11.5px] h-[11.5px]" />
            <span>Log</span>
            <span
              className="font-mono-tabular text-[9.2px] px-[5px] py-[0.5px] rounded-[4px]"
              style={{
                backgroundColor:
                  activeTab === 'log' ? `${accentColor}24` : 'rgba(255,255,255,0.08)',
                color: activeTab === 'log' ? accentColor : 'rgba(255,255,255,0.58)',
                transition: themeTransition,
              }}
            >
              {logs.length}
            </span>
          </button>
        </div>

        <div className="flex items-center gap-[5px] text-[9.5px] text-white/46 whitespace-nowrap">
          <Info className="w-[10.5px] h-[10.5px] shrink-0" />
          <span>ESC lub Wróć zamyka ustawienia</span>
        </div>
      </div>

      {/* Main Middle Area: Ogólne | Aktualizacje | Zaawansowane | Log */}
      <div className="relative flex-1 min-h-0">
        {/* TAB 1: OGÓLNE (Full-Width LAUNCHER I ZACHOWANIE Card with Balanced 2-Panel Interior) */}
        <div
          className="absolute inset-0 flex flex-col"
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
          <div
            className="flex flex-col flex-1 rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between px-[14px] py-[6.5px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px]">
                <Monitor
                  className="w-[12px] h-[12px]"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <span className="text-[10.5px] font-extrabold tracking-[0.6px] text-white/84">
                  LAUNCHER I ZACHOWANIE
                </span>
              </div>
              <span className="font-mono-tabular text-[9.5px] font-medium text-white/46 px-[6px] py-[1.5px] rounded-[4px] bg-white/[0.06]">
                Windows • Portable
              </span>
            </div>

            <div className="flex flex-col justify-between gap-[7px] px-[12px] py-[8px] flex-1 min-h-0">
              <div className="grid grid-cols-2 gap-[11px] flex-1 min-h-0">
                {/* Left Interior Panel: Interface & Window Focus */}
                <div className="flex flex-col gap-[10px] px-[10px] py-[9px] rounded-[8px] bg-white/[0.025] border border-white/[0.08] min-h-0">
                  <div className="flex items-center justify-between shrink-0">
                    <span className="text-[9.2px] font-bold uppercase tracking-[0.55px] text-white/50">
                      Interfejs i okno launchera
                    </span>
                  </div>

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

                  <div className="w-full h-[1px] bg-white/[0.08] shrink-0" />

                  <SettingsOptionRow
                    isOn={draft.reactivateOnClientsClosed}
                    title="Aktywuj launcher po zamknięciu ostatniego klienta"
                    subtitle={
                      draft.autoCloseOnPlay
                        ? 'Działa, gdy launcher pozostaje otwarty w tle (wyłącz auto-zamykanie po prawej).'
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
                </div>

                {/* Right Interior Panel: Post-Launch Lifecycle */}
                <div className="flex flex-col gap-[10px] px-[10px] py-[9px] rounded-[8px] bg-white/[0.025] border border-white/[0.08] min-h-0">
                  <div className="flex items-center justify-between shrink-0">
                    <span className="text-[9.2px] font-bold uppercase tracking-[0.55px] text-white/50">
                      Zachowanie po kliknięciu Graj
                    </span>
                  </div>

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

                  <div className="w-full h-[1px] bg-white/[0.08] shrink-0" />

                  <div className="flex items-start gap-[8px] pl-[10px]">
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

              {/* Clean Official .exe & Protection Footer Strip */}
              <div className="flex items-center gap-[9px] px-[11px] py-[6px] rounded-[7px] bg-white/[0.03] border border-white/[0.08] shrink-0">
                <ShieldCheck
                  className="w-[14px] h-[14px] shrink-0"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <p className="text-[9.6px] text-white/58 leading-snug">
                  Oryginalny klient bez modyfikacji{' '}
                  <span className="font-mono-tabular text-white/80">.exe</span> — oficjalne aktualizacje
                  z repozytoriów serwerów są weryfikowane po SHA-256, a Twoje configi, hotkeys, minimapa
                  i lootlista są automatycznie chronione.
                </p>
              </div>
            </div>
          </div>
        </div>

        {/* TAB 2: AKTUALIZACJE (Launcher Updates + Client Repair | BarbelMods Overlay Updater) */}
        <div
          className="absolute inset-0 grid grid-cols-2 gap-[12px]"
          style={{
            opacity: activeTab === 'updates' ? 1 : 0,
            transform:
              activeTab === 'updates'
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(10px) scale(0.985)'
                  : 'none',
            pointerEvents: isOpen && activeTab === 'updates' ? 'auto' : 'none',
            transition: animOn
              ? 'opacity 0.22s ease, transform 0.28s cubic-bezier(0.22, 1.2, 0.36, 1)'
              : 'none',
          }}
        >
          {/* Left Card: Launcher Auto-Updates & Client Repair (.exe) */}
          <div
            className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between px-[13px] py-[6.5px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px]">
                <DownloadCloud
                  className="w-[12px] h-[12px]"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <span className="text-[10.3px] font-extrabold tracking-[0.55px] text-white/86">
                  LAUNCHER I NAPRAWA KLIENTA
                </span>
              </div>
              <span className="font-mono-tabular text-[9.2px] font-semibold text-white/56 px-[6px] py-[1px] rounded-[4px] bg-white/[0.07]">
                v{launcherVersion}
              </span>
            </div>

            <div className="flex flex-col justify-between gap-[6px] px-[11px] py-[7.5px] flex-1 min-h-0 overflow-y-auto custom-scrollbar">
              <div className="flex flex-col gap-[6px]">
                <SettingsOptionRow
                  isOn={draft.autoCheckLauncherUpdates}
                  title="Automatyczne aktualizacje launchera"
                  subtitle="Sprawdza nowe wydania launchera na GitHub Releases przy starcie oraz po kliknięciu Odśwież."
                  accentColor={accentColor}
                  animOn={animOn}
                  onToggle={() =>
                    onChangeDraft({
                      ...draft,
                      autoCheckLauncherUpdates: !draft.autoCheckLauncherUpdates,
                    })
                  }
                />

                <div className="pl-[14px] border-l border-white/10">
                  <SettingsOptionRow
                    isOn={draft.autoInstallLauncherUpdates}
                    title="Aktualizuj automatycznie"
                    subtitle="Po wykryciu nowej wersji launchera od razu ją pobiera i instaluje bez ręcznego klikania."
                    accentColor={accentColor}
                    animOn={animOn}
                    isSubOption
                    disabled={!draft.autoCheckLauncherUpdates}
                    onToggle={() =>
                      onChangeDraft({
                        ...draft,
                        autoInstallLauncherUpdates: !draft.autoInstallLauncherUpdates,
                      })
                    }
                  />
                </div>

                {/* Launcher Version + Zmiany / Pełny changelog Strip */}
                <div className="flex items-center justify-between gap-[6px] px-[8px] py-[4px] rounded-[6px] bg-black/32 border border-white/[0.09]">
                  <div className="flex items-center gap-[5px] min-w-0">
                    <Sparkles
                      className="w-[10px] h-[10px] shrink-0"
                      style={{ color: accentColor }}
                    />
                    <span
                      className="font-mono-tabular text-[9.2px] font-bold truncate"
                      style={{
                        color: availableLauncherVersion
                          ? accentColor
                          : 'rgba(255, 255, 255, 0.76)',
                      }}
                    >
                      {availableLauncherVersion
                        ? `Nowa: v${availableLauncherVersion}`
                        : `Wersja: v${launcherVersion}`}
                    </span>
                  </div>
                  <div className="flex items-center gap-[5px] shrink-0">
                    <button
                      type="button"
                      onClick={() =>
                        onOpenChangelog('launcher', availableLauncherVersion ?? launcherVersion)
                      }
                      title="Pokaż zmiany ostatniej wersji launchera"
                      className="spring-btn flex items-center gap-[4px] h-[21px] px-[7.5px] rounded-[5px] text-[9.2px] font-bold text-white/94 cursor-pointer whitespace-nowrap"
                      style={{
                        backgroundColor: `${accentColor}24`,
                        border: `1px solid ${accentColor}73`,
                      }}
                    >
                      <FileText
                        className="w-[9.5px] h-[9.5px] shrink-0"
                        style={{ color: accentColor }}
                      />
                      <span>Zmiany</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => onOpenExternalUrl(LAUNCHER_CHANGELOG_WEB_URL)}
                      title="Otwórz pełny CHANGELOG.md launchera na GitHubie"
                      className="spring-btn flex items-center gap-[4px] h-[21px] px-[7.5px] rounded-[5px] bg-white/[0.08] hover:bg-white/[0.15] border border-white/16 text-[9.2px] font-bold text-white/88 cursor-pointer whitespace-nowrap"
                    >
                      <ExternalLink className="w-[9.5px] h-[9.5px] shrink-0" />
                      <span>Pełny changelog</span>
                    </button>
                  </div>
                </div>

                <div className="w-full h-[1px] bg-white/[0.08]" />

                {(() => {
                  const repairProfile =
                    SERVER_PROFILES.find((p) => p.id === repairServerId) ?? SERVER_PROFILES[0];
                  const repairState = serverStates[repairProfile.id];
                  const repairRunCnt = runningCounts[repairProfile.id];
                  const repairIsInstalled =
                    repairState.hasClientFiles || repairState.hasExecutable;
                  const canRepairExe =
                    repairIsInstalled && !anyOperationBusy && repairRunCnt === 0;
                  const repairTooltip = !repairIsInstalled
                    ? `Najpierw pobierz klienta ${repairProfile.displayName}, aby móc go naprawić`
                    : repairRunCnt > 0
                      ? `Zamknij uruchomione okna ${repairProfile.title}, aby naprawić ${repairState.executableName}`
                      : `Weryfikuje SHA-256 i naprawia ${repairState.executableName} oraz brakujące pliki gry`;

                  return (
                    <div className="flex flex-col gap-[4.5px] p-[7.5px] rounded-[8px] bg-white/[0.03] border border-white/[0.09]">
                      <div className="flex items-center justify-between gap-[6px]">
                        <span className="text-[10.2px] font-bold text-white/90 truncate">
                          Naprawa plików klienta
                        </span>
                        <div
                          role="group"
                          aria-label="Wybór serwera do naprawy"
                          className="flex items-center gap-[2px] p-[2px] rounded-[6px] bg-black/55 border border-white/12 shrink-0"
                        >
                          {(['long', 'ultra'] as const).map((sid) => {
                            const active = repairServerId === sid;
                            const pillAccent = sid === 'ultra' ? ultraColor : longColor;
                            return (
                              <button
                                key={sid}
                                type="button"
                                onClick={() => setRepairServerId(sid)}
                                aria-pressed={active}
                                className="px-[7px] py-[1.5px] rounded-[4px] text-[9px] font-bold cursor-pointer focus:outline-none whitespace-nowrap transition-colors"
                                style={{
                                  backgroundColor: active ? `${pillAccent}33` : 'transparent',
                                  color: active ? pillAccent : 'rgba(255, 255, 255, 0.56)',
                                  border: `1px solid ${active ? `${pillAccent}b3` : 'transparent'}`,
                                }}
                              >
                                {sid === 'ultra' ? 'ULTRA' : 'Long'}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      <div className="flex items-center justify-between gap-[6px]">
                        <p className="text-[9px] text-white/58 leading-[1.3]">
                          Weryfikuje sumy SHA-256 i pobiera uszkodzony plik{' '}
                          <span className="font-mono-tabular text-white/80">
                            {repairState.executableName}
                          </span>{' '}
                          oraz brakujące pliki gry bez kasowania Twoich ustawień ani BarbelMods.
                        </p>
                      </div>

                      <button
                        type="button"
                        disabled={!canRepairExe}
                        onClick={() => onRepairExe(repairProfile.id)}
                        title={repairTooltip}
                        className="spring-btn mt-[1px] flex items-center justify-center gap-[6px] h-[28px] px-[12px] rounded-[6px] bg-cyan-500/16 hover:bg-cyan-400/24 border border-cyan-400/45 text-[10.6px] font-bold text-cyan-100 disabled:opacity-40 disabled:pointer-events-none cursor-pointer whitespace-nowrap"
                      >
                        <Wrench className="w-[11.5px] h-[11.5px] text-cyan-300 shrink-0" />
                        <span>{getRepairButtonLabel(repairProfile.id, 'windows')}</span>
                      </button>

                      {!canRepairExe && (
                        <span className="text-[8.6px] text-amber-300/80 leading-snug">
                          {repairTooltip}
                        </span>
                      )}
                    </div>
                  );
                })()}
              </div>

              <div className="flex items-center gap-[6px] px-[8px] py-[4px] rounded-[6px] bg-white/[0.025] border border-white/[0.07] shrink-0">
                <Info className="w-[10.5px] h-[10.5px] text-white/46 shrink-0" />
                <span className="text-[8.6px] text-white/54 leading-snug">
                  Wybierz Long lub ULTRA powyżej, aby naprawić pliki wybranego serwera bez zmiany domyślnego serwera.
                </span>
              </div>
            </div>
          </div>

          {/* Right Card: BarbelMods Automatic Overlay Updater (Per-Server: Long ON / ULTRA OFF) */}
          {(() => {
            const bmAnyOn = draft.enableBarbelModsLong || draft.enableBarbelModsUltra;
            const bmHeaderBadge =
              draft.enableBarbelModsLong && draft.enableBarbelModsUltra
                ? 'Long + ULTRA'
                : draft.enableBarbelModsLong
                  ? 'Tylko Long'
                  : draft.enableBarbelModsUltra
                    ? 'Tylko ULTRA'
                    : 'Wyłączone';
            const pendingDisabled = getBarbelModsToggleChanges(savedSettings, draft).disabledServers;

            return (
              <div
                className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
                style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
              >
                <div className="flex items-center justify-between px-[13px] py-[6.5px] bg-white/[0.035] border-b border-white/9 shrink-0">
                  <div className="flex items-center gap-[7px]">
                    <Package
                      className="w-[12px] h-[12px]"
                      style={{ color: accentColor, transition: themeTransition }}
                    />
                    <span className="text-[10.3px] font-extrabold tracking-[0.55px] text-white/86">
                      NAKŁADKA BARBELMODS
                    </span>
                  </div>
                  <span
                    className="font-mono-tabular text-[9px] font-bold px-[6px] py-[1px] rounded-[4px]"
                    style={{
                      backgroundColor: bmAnyOn
                        ? 'rgba(34, 197, 94, 0.18)'
                        : 'rgba(255, 255, 255, 0.07)',
                      border: `1px solid ${
                        bmAnyOn ? 'rgba(74, 222, 128, 0.45)' : 'rgba(255, 255, 255, 0.14)'
                      }`,
                      color: bmAnyOn ? '#86EFAC' : 'rgba(255, 255, 255, 0.56)',
                    }}
                  >
                    {bmHeaderBadge}
                  </span>
                </div>

                <div className="flex flex-col justify-between gap-[6px] px-[12px] py-[8.5px] flex-1 min-h-0 overflow-y-auto custom-scrollbar">
                  <div className="flex flex-col gap-[6.5px]">
                    {/* Per-Server Toggle 1: XXXOTS Long (default ON) */}
                    <div className="flex flex-col gap-[6px] p-[8px] rounded-[8px] bg-white/[0.028] border border-white/[0.08]">
                      <div className="flex items-start justify-between gap-[8px]">
                        <SettingsOptionRow
                          isOn={draft.enableBarbelModsLong}
                          title="XXXOTS Long — BarbelMods"
                          subtitle="Domyślnie ON • pobiera i chroni mods/xxxotsrc.lua oraz mods/barbel_mods/**."
                          accentColor={longColor}
                          animOn={animOn}
                          onToggle={() =>
                            onChangeDraft({
                              ...draft,
                              enableBarbelModsLong: !draft.enableBarbelModsLong,
                            })
                          }
                        />
                        <span
                          className="font-mono-tabular text-[8.6px] font-semibold px-[5px] py-[1px] rounded-[4px] shrink-0 mt-[1px]"
                          style={{
                            backgroundColor: barbelModsLongInstalledVersion
                              ? 'rgba(240, 184, 71, 0.14)'
                              : 'rgba(255, 255, 255, 0.06)',
                            border: `1px solid ${
                              barbelModsLongInstalledVersion
                                ? 'rgba(240, 184, 71, 0.36)'
                                : 'rgba(255, 255, 255, 0.11)'
                            }`,
                            color: barbelModsLongInstalledVersion
                              ? '#FDE68A'
                              : 'rgba(255, 255, 255, 0.46)',
                          }}
                        >
                          {barbelModsLongInstalledVersion
                            ? `v${barbelModsLongInstalledVersion}`
                            : 'brak'}
                        </span>
                      </div>

                      <div className="w-full h-[1px] bg-white/[0.07]" />

                      {/* Per-Server Toggle 2: XXXOTS ULTRA (default OFF) */}
                      <div className="flex items-start justify-between gap-[8px]">
                        <SettingsOptionRow
                          isOn={draft.enableBarbelModsUltra}
                          title="XXXOTS ULTRA — BarbelMods"
                          subtitle="Domyślnie OFF • opcjonalnie dla ULTRA (część funkcji może nie działać)."
                          accentColor={ultraColor}
                          animOn={animOn}
                          onToggle={() =>
                            onChangeDraft({
                              ...draft,
                              enableBarbelModsUltra: !draft.enableBarbelModsUltra,
                            })
                          }
                        />
                        <span
                          className="font-mono-tabular text-[8.6px] font-semibold px-[5px] py-[1px] rounded-[4px] shrink-0 mt-[1px]"
                          style={{
                            backgroundColor: barbelModsUltraInstalledVersion
                              ? 'rgba(125, 240, 64, 0.14)'
                              : 'rgba(255, 255, 255, 0.06)',
                            border: `1px solid ${
                              barbelModsUltraInstalledVersion
                                ? 'rgba(125, 240, 64, 0.36)'
                                : 'rgba(255, 255, 255, 0.11)'
                            }`,
                            color: barbelModsUltraInstalledVersion
                              ? '#BBF7D0'
                              : 'rgba(255, 255, 255, 0.46)',
                          }}
                        >
                          {barbelModsUltraInstalledVersion
                            ? `v${barbelModsUltraInstalledVersion}`
                            : 'brak'}
                        </span>
                      </div>
                    </div>

                    {/* Mandatory Long-vs-ULTRA Compatibility Callout */}
                    <div className="flex items-start gap-[7.5px] px-[8.5px] py-[6px] rounded-[7px] bg-amber-500/[0.09] border border-amber-400/32">
                      <AlertTriangle className="w-[12.5px] h-[12.5px] text-amber-300 shrink-0 mt-[1px]" />
                      <p className="text-[8.9px] text-amber-100/86 leading-[1.32]">
                        <span className="font-bold text-amber-200">Kompatybilność Long & ULTRA:</span>{' '}
                        Nakładka powstaje głównie pod{' '}
                        <span className="font-semibold text-white">XXXOTS Long</span> (ON domyślnie).
                        Na <span className="font-semibold text-white">XXXOTS ULTRA</span> jest wyłączona
                        domyślnie — część funkcji może nie działać lub być niepożądana (czysty klient: PPM na Graj).
                      </p>
                    </div>

                    {pendingDisabled.length > 0 && (
                      <div className="flex items-center gap-[6px] px-[8px] py-[4px] rounded-[6px] bg-red-500/[0.11] border border-red-400/32 text-[8.8px] text-red-200/90 leading-snug">
                        <Trash2 className="w-[10.5px] h-[10.5px] text-red-300 shrink-0" />
                        <span>
                          Po zapisie zapytamy, czy usunąć pliki BarbelMods dla:{' '}
                          <strong className="text-red-100">
                            {formatBarbelModsServerList(pendingDisabled)}
                          </strong>
                          .
                        </span>
                      </div>
                    )}
                  </div>

                  {/* Compact Remote Version + Zmiany / Pełny changelog Footer Strip */}
                  <div className="flex items-center justify-between gap-[6px] px-[8px] py-[5px] rounded-[6px] bg-black/32 border border-white/[0.09] shrink-0">
                    <div className="flex items-center gap-[4.5px] min-w-0">
                      <span className="text-[8.8px] text-white/50 whitespace-nowrap">
                        Dostępna:
                      </span>
                      <span
                        className="font-mono-tabular text-[9.4px] font-bold truncate"
                        style={{ color: barbelModsError ? '#FCA5A5' : accentColor }}
                      >
                        {barbelModsRemoteVersion
                          ? `v${barbelModsRemoteVersion}`
                          : barbelModsError
                            ? 'Błąd sieci'
                            : '—'}
                      </span>
                      {barbelModsWikiDate && (
                        <span className="font-mono-tabular text-[8.2px] text-white/44 truncate">
                          · {barbelModsWikiDate}
                        </span>
                      )}
                    </div>
                    <div className="flex items-center gap-[5px] shrink-0">
                      <button
                        type="button"
                        onClick={() =>
                          onOpenChangelog(
                            'barbelMods',
                            barbelModsRemoteVersion ??
                              barbelModsLongInstalledVersion ??
                              barbelModsUltraInstalledVersion
                          )
                        }
                        title="Pokaż zmiany ostatniej wersji BarbelMods"
                        className="spring-btn flex items-center gap-[4px] h-[22px] px-[7.5px] rounded-[5px] text-[9.2px] font-bold text-white/94 cursor-pointer whitespace-nowrap"
                        style={{
                          backgroundColor: `${accentColor}24`,
                          border: `1px solid ${accentColor}73`,
                        }}
                      >
                        <FileText
                          className="w-[9.5px] h-[9.5px] shrink-0"
                          style={{ color: accentColor }}
                        />
                        <span>Zmiany</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => onOpenExternalUrl(BARBEL_MODS_CHANGELOG_WEB_URL)}
                        title="Otwórz pełny CHANGELOG.md BarbelMods na GitHubie"
                        className="spring-btn flex items-center gap-[4px] h-[22px] px-[7.5px] rounded-[5px] bg-white/[0.08] hover:bg-white/[0.15] border border-white/16 text-[9.2px] font-bold text-white/88 cursor-pointer whitespace-nowrap"
                      >
                        <ExternalLink className="w-[9.5px] h-[9.5px] shrink-0" />
                        <span>Pełny changelog</span>
                      </button>
                    </div>
                  </div>
                </div>
              </div>
            );
          })()}
        </div>

        {/* TAB 3: ZAAWANSOWANE (2-Column Layout: Left Controls & Tools | Right Clean Protection List) */}
        <div
          className="absolute inset-0 grid grid-cols-[318px_1fr] gap-[12px]"
          style={{
            opacity: activeTab === 'advanced' ? 1 : 0,
            transform:
              activeTab === 'advanced'
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(14px) scale(0.985)'
                  : 'none',
            pointerEvents: isOpen && activeTab === 'advanced' ? 'auto' : 'none',
            transition: animOn
              ? 'opacity 0.22s ease, transform 0.28s cubic-bezier(0.22, 1.2, 0.36, 1)'
              : 'none',
          }}
        >
          {/* Left Column: Add Rule Form + File/Folder Picker + JSON Tools */}
          <div
            className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between px-[12px] py-[5.5px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px]">
                <Shield
                  className="w-[12px] h-[12px]"
                  style={{ color: accentColor, transition: themeTransition }}
                />
                <span className="text-[10.2px] font-extrabold tracking-[0.6px] text-white/84">
                  DODAJ REGUŁĘ I NARZĘDZIA
                </span>
              </div>
            </div>

            <div className="flex flex-col gap-[5px] px-[11px] py-[6px] flex-1 min-h-0 overflow-hidden">
              {protectionMeta.loadError ? (
                <div
                  role="alert"
                  title={protectionMeta.loadError}
                  className="text-[8.8px] text-red-200 bg-red-500/15 border border-red-400/45 rounded-[5px] px-[7px] py-[3px] leading-snug shrink-0 line-clamp-3"
                >
                  {protectionMeta.loadError}
                </div>
              ) : (
                <p className="text-[8.9px] text-white/62 leading-[1.22] shrink-0">
                  Wpisz ścieżkę lub wybierz z folderu klienta (zapis do{' '}
                  <span className="font-mono-tabular text-white/78">protection_rules.local.json</span>).
                </p>
              )}

              {/* Path Input + Windows Picker Buttons */}
              <div className="flex flex-col gap-[4px] shrink-0">
                <input
                  type="text"
                  value={newPattern}
                  onChange={(e) => {
                    setNewPattern(e.target.value);
                    if (browseNotice) setBrowseNotice(null);
                  }}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') {
                      e.preventDefault();
                      addProtectionRule();
                    }
                  }}
                  placeholder="np. mods/moj_mod/** lub data/custom.png"
                  className="w-full h-[24px] shrink-0 px-[8px] rounded-[5px] bg-black/55 border border-white/16 focus:border-white/42 text-[10px] font-mono-tabular text-white placeholder:text-white/32 focus:outline-none"
                />

                {/* Two Explicit Windows Picker Buttons: Wybierz plik | Wybierz folder */}
                <div className="grid grid-cols-2 gap-[5px] shrink-0">
                  <button
                    type="button"
                    onClick={() => handleBrowsePath(false)}
                    title="Otwórz folder klienta i wskaż konkretny plik do ochrony"
                    className="spring-btn flex items-center justify-center gap-[5px] h-[23px] shrink-0 px-[8px] rounded-[5px] bg-white/[0.09] hover:bg-white/[0.16] border border-white/16 text-[9.8px] font-semibold text-white/90 cursor-pointer whitespace-nowrap"
                  >
                    <FilePlus2 className="w-[11px] h-[11px] shrink-0" />
                    <span>Wybierz plik</span>
                  </button>

                  <button
                    type="button"
                    onClick={() => handleBrowsePath(true)}
                    title="Otwórz folder klienta i wskaż cały podfolder do ochrony"
                    className="spring-btn flex items-center justify-center gap-[5px] h-[23px] shrink-0 px-[8px] rounded-[5px] bg-white/[0.09] hover:bg-white/[0.16] border border-white/16 text-[9.8px] font-semibold text-white/90 cursor-pointer whitespace-nowrap"
                  >
                    <FolderOpen className="w-[11px] h-[11px] shrink-0" />
                    <span>Wybierz folder</span>
                  </button>
                </div>
              </div>

              {browseNotice && (
                <div className="text-[8.8px] text-amber-300/90 bg-amber-500/10 border border-amber-400/25 rounded-[5px] px-[7px] py-[3px] leading-snug shrink-0">
                  {browseNotice}
                </div>
              )}

              {/* Mode Selector + Short Explanation */}
              <div className="flex flex-col gap-[2.5px] shrink-0">
                <div className="grid grid-cols-2 gap-[4px] p-[2px] rounded-[6px] bg-black/55 border border-white/12">
                  <button
                    type="button"
                    onClick={() => setNewMode('doNotModify')}
                    className="h-[20px] rounded-[4px] text-[9.6px] font-semibold cursor-pointer whitespace-nowrap"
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
                    className="h-[20px] rounded-[4px] text-[9.6px] font-semibold cursor-pointer whitespace-nowrap"
                    style={{
                      backgroundColor:
                        newMode === 'doNotDelete' ? 'rgba(56, 189, 248, 0.22)' : 'transparent',
                      color: newMode === 'doNotDelete' ? '#7DD3FC' : 'rgba(255,255,255,0.55)',
                    }}
                  >
                    Nie usuwaj
                  </button>
                </div>
                <span className="text-[8.6px] text-white/48 leading-[1.2]">
                  {newMode === 'doNotModify'
                    ? 'Pełna ochrona — aktualizator nigdy nie nadpisze ani nie usunie.'
                    : 'Chroni przed usunięciem, ale pozwala pobrać nowszą wersję z serwera.'}
                </span>
              </div>

              {/* Primary Add Rule Button */}
              <button
                type="button"
                onClick={addProtectionRule}
                disabled={!normalizeProtectionPattern(newPattern)}
                className="spring-btn flex items-center justify-center gap-[5px] h-[25px] shrink-0 rounded-[6px] text-[10.4px] font-bold cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap"
                style={{
                  backgroundColor: `${accentColor}2c`,
                  border: `1px solid ${accentColor}82`,
                  color: accentColor,
                  transition: themeTransition,
                }}
              >
                <Plus className="w-[12px] h-[12px] shrink-0" />
                <span>Dodaj regułę</span>
              </button>

              {/* Subtle Launch Mode Hint (LPM vs PPM) */}
              {!protectionMeta.loadError && (
                <div className="flex items-center gap-[6px] px-[7px] py-[4px] rounded-[5px] bg-white/[0.04] border border-white/[0.09] shrink-0">
                  <MousePointerClick
                    className="w-[11px] h-[11px] shrink-0"
                    style={{ color: accentColor, transition: themeTransition }}
                  />
                  <span className="text-[8.6px] text-white/58 leading-[1.24] min-w-0">
                    <span className="text-white/84 font-semibold">Graj — LPM:</span> BarbelMods ·{' '}
                    <span className="text-white font-semibold">PPM:</span> Czysty klient (bez modów)
                  </span>
                </div>
              )}

              <div className="flex-1 min-h-[1px]" />

              {/* Bottom Utility Footer inside Left Card: Full-width Open Rules Action (Napraw .exe moved to Aktualizacje) */}
              <div className="pt-[6px] border-t border-white/[0.08] shrink-0">
                <button
                  type="button"
                  onClick={onOpenProtectionFile}
                  title={`Otwórz ${protectionMeta.localFilePath}`}
                  className="spring-btn flex items-center justify-center gap-[7px] w-full h-[32px] px-[10px] rounded-[6px] bg-white/[0.07] hover:bg-white/[0.14] border border-white/15 text-white/90 cursor-pointer"
                >
                  <FileCode2
                    className="w-[11.5px] h-[11.5px] shrink-0"
                    style={{ color: accentColor }}
                  />
                  <span className="text-[10.3px] font-bold leading-none whitespace-nowrap">
                    Otwórz plik reguł
                  </span>
                  <span className="font-mono-tabular text-[8.8px] text-white/50 leading-none truncate">
                    (protection_rules.local.json)
                  </span>
                </button>
              </div>
            </div>
          </div>

          {/* Right Column: Clean Full-Height Scrollable Rules List */}
          <div
            className="flex flex-col rounded-[10px] bg-black/62 border overflow-hidden min-h-0"
            style={{ borderColor: `${accentColor}26`, transition: themeTransition }}
          >
            <div className="flex items-center justify-between gap-[8px] px-[12px] py-[6.5px] bg-white/[0.035] border-b border-white/9 shrink-0">
              <div className="flex items-center gap-[7px] min-w-0">
                <span className="text-[10.3px] font-extrabold tracking-[0.55px] text-white/88 whitespace-nowrap shrink-0">
                  LISTA OCHRONY
                </span>
                <span
                  className="font-mono-tabular text-[8.8px] font-medium px-[6px] py-[1.5px] rounded-[4px] whitespace-nowrap truncate"
                  style={{
                    backgroundColor: `${accentColor}16`,
                    border: `1px solid ${accentColor}38`,
                    color: 'rgba(255, 255, 255, 0.78)',
                    transition: themeTransition,
                  }}
                >
                  {allLocalEntries.length} reguł · {protectionDraft.doNotModify.length} nie zmieniaj ·{' '}
                  {protectionDraft.doNotDelete.length} nie usuwaj
                </span>
              </div>
              <span className="text-[9px] text-white/44 whitespace-nowrap shrink-0">
                Kliknij tryb, aby zmienić
              </span>
            </div>

            <div className="flex flex-col gap-[4.5px] flex-1 min-h-0 overflow-y-auto p-[8px]">
              {/* Pinned Windows *.exe status row when not explicitly blocked */}
              {!hasExeProtectionRule && (
                <div className="flex items-center gap-[8px] px-[8px] py-[5px] rounded-[5px] border shrink-0 bg-cyan-500/[0.07] border-cyan-400/28">
                  <span className="w-[78px] h-[20px] rounded-[4px] font-mono-tabular text-[8.4px] font-extrabold tracking-[0.2px] shrink-0 flex items-center justify-center whitespace-nowrap bg-cyan-400/18 border border-cyan-400/42 text-cyan-300">
                    AUTO-UPDATE
                  </span>

                  <div className="flex flex-col min-w-0 flex-1 gap-[1px]">
                    <div className="flex items-center gap-[5px] min-w-0">
                      <span className="font-mono-tabular text-[10.5px] font-semibold text-cyan-100 truncate">
                        *.exe
                      </span>
                      <span className="text-[8.8px] font-bold text-cyan-300/90 shrink-0 whitespace-nowrap">
                        · Klient (.exe)
                      </span>
                    </div>
                    <span className="text-[9.2px] text-white/58 truncate">
                      Oficjalne pliki wykonywalne klienta aktualizują się automatycznie z serwera
                    </span>
                  </div>

                  <button
                    type="button"
                    onClick={protectClientExeQuick}
                    title="Dodaj regułę *.exe (Nie zmieniaj), aby zablokować nadpisywanie pliku .exe"
                    className="spring-btn flex items-center gap-[4px] h-[21px] px-[7px] rounded-[4px] bg-emerald-500/18 hover:bg-emerald-500/28 border border-emerald-400/42 text-[9px] font-bold text-emerald-300 cursor-pointer shrink-0 whitespace-nowrap"
                  >
                    <ShieldCheck className="w-[10.5px] h-[10.5px]" />
                    <span>Chroń *.exe</span>
                  </button>
                </div>
              )}

              {allLocalEntries.length === 0 ? (
                <div className="flex flex-col items-center justify-center flex-1 py-[14px] text-center">
                  <span className="text-[11px] font-semibold text-white/68">
                    Brak aktywnych reguł ochrony
                  </span>
                  <span className="text-[9.6px] text-white/44 mt-[3px] max-w-[340px] leading-snug">
                    Aktualizator może nadpisywać wszystkie pliki. Użyj przycisku „Przywróć domyślne”
                    na dolnym pasku, aby odtworzyć zalecaną listę launchera.
                  </span>
                </div>
              ) : (
                allLocalEntries.map((entry) => {
                  const isModify = entry.mode === 'doNotModify';
                  const isClientBinary = entry.clientBinaryBadge !== null;
                  return (
                    <div
                      key={`${entry.mode}:${entry.pattern}`}
                      className="flex items-center gap-[8px] px-[8px] py-[5px] rounded-[5px] border shrink-0"
                      style={{
                        backgroundColor: isClientBinary
                          ? 'rgba(16, 185, 129, 0.09)'
                          : entry.isDefault
                            ? 'rgba(255,255,255,0.035)'
                            : 'rgba(255,255,255,0.055)',
                        borderColor: isClientBinary
                          ? 'rgba(52, 211, 153, 0.34)'
                          : entry.isDefault
                            ? 'rgba(255,255,255,0.08)'
                            : 'rgba(255,255,255,0.12)',
                      }}
                    >
                      <button
                        type="button"
                        onClick={() => toggleProtectionRuleMode(entry.mode, entry.pattern)}
                        title="Kliknij, aby przełączyć między „Nie zmieniaj” a „Nie usuwaj”"
                        className="w-[78px] h-[20px] rounded-[4px] font-mono-tabular text-[8.7px] font-extrabold tracking-[0.2px] cursor-pointer shrink-0 flex items-center justify-center whitespace-nowrap"
                        style={{
                          backgroundColor: isModify
                            ? isClientBinary
                              ? 'rgba(16, 185, 129, 0.20)'
                              : `${accentColor}26`
                            : 'rgba(56, 189, 248, 0.18)',
                          border: `1px solid ${
                            isModify
                              ? isClientBinary
                                ? 'rgba(52, 211, 153, 0.48)'
                                : `${accentColor}58`
                              : 'rgba(56, 189, 248, 0.42)'
                          }`,
                          color: isModify
                            ? isClientBinary
                              ? '#6EE7B7'
                              : accentColor
                            : '#7DD3FC',
                          transition: themeTransition,
                        }}
                      >
                        {isModify ? 'NIE ZMIENIAJ' : 'NIE USUWAJ'}
                      </button>

                      <div className="flex flex-col min-w-0 flex-1 gap-[1px]">
                        <div className="flex items-center gap-[5px] min-w-0">
                          {isClientBinary && (
                            <ShieldCheck className="w-[11px] h-[11px] text-emerald-400 shrink-0" />
                          )}
                          <span
                            className={`font-mono-tabular text-[10.5px] font-semibold truncate ${
                              isClientBinary ? 'text-emerald-100' : 'text-white/92'
                            }`}
                          >
                            {entry.pattern}
                          </span>
                          {entry.clientBinaryBadge ? (
                            <span
                              title="Chroniony plik uruchomieniowy klienta gry"
                              className="text-[8.8px] font-bold text-emerald-300 shrink-0 whitespace-nowrap"
                            >
                              · {entry.clientBinaryBadge}
                            </span>
                          ) : entry.isDefault ? (
                            <span
                              title="Reguła dostarczona z launcherem — ważna dla ustawień klienta, ale możesz ją zmienić lub usunąć"
                              className="text-[8.8px] font-semibold text-amber-300/85 shrink-0 whitespace-nowrap"
                            >
                              · Podstawowe
                            </span>
                          ) : null}
                        </div>
                        <span
                          className={`text-[9.2px] truncate ${
                            isClientBinary ? 'text-white/62' : 'text-white/52'
                          }`}
                        >
                          {entry.description}
                        </span>
                      </div>

                      <button
                        type="button"
                        onClick={() => removeProtectionRule(entry.mode, entry.pattern)}
                        className="flex items-center justify-center w-[21px] h-[21px] rounded-[4px] bg-white/[0.05] hover:bg-red-500/22 text-white/55 hover:text-red-300 cursor-pointer shrink-0 transition-colors"
                        title="Usuń regułę"
                      >
                        <X className="w-[11px] h-[11px]" />
                      </button>
                    </div>
                  );
                })
              )}
            </div>
          </div>
        </div>

        {/* TAB 4: LOG LAUNCHERA */}
        <div
          className="absolute inset-0 flex flex-col rounded-[10px] bg-black/68 border overflow-hidden min-h-0"
          style={{
            borderColor: `${accentColor}26`,
            opacity: activeTab === 'log' ? 1 : 0,
            transform:
              activeTab === 'log'
                ? 'translateX(0px) scale(1)'
                : animOn
                  ? 'translateX(14px) scale(0.985)'
                  : 'none',
            pointerEvents: isOpen && activeTab === 'log' ? 'auto' : 'none',
            transition: animOn
              ? 'opacity 0.22s ease, transform 0.28s cubic-bezier(0.22, 1.2, 0.36, 1), border-color 0.26s ease'
              : 'none',
          }}
        >
          <div className="flex items-center justify-between px-[13px] py-[8px] bg-white/[0.035] border-b border-white/9 shrink-0">
            <div className="flex items-center gap-[7px]">
              <Terminal
                className="w-[12px] h-[12px]"
                style={{ color: accentColor, transition: themeTransition }}
              />
              <span className="text-[10.5px] font-extrabold tracking-[0.6px] text-white/84">
                LOG LAUNCHERA
              </span>
            </div>
            <span className="font-mono-tabular text-[9.5px] text-white/50">
              {logs.length} wpisów
            </span>
          </div>

          <div className="flex-1 min-h-0 overflow-y-auto px-[13px] py-[9px] flex flex-col gap-[3px]">
            {logs.length === 0 ? (
              <div className="flex flex-col items-center justify-center flex-1 text-center py-[24px]">
                <Terminal className="w-[20px] h-[20px] text-white/25 mb-[6px]" />
                <span className="text-[11px] font-semibold text-white/62">
                  Brak wpisów w logu
                </span>
                <span className="text-[9.5px] text-white/40 mt-[2px]">
                  Zdarzenia aktualizacji, trybów uruchomienia (LPM/PPM) i diagnostyki pojawią się tutaj.
                </span>
              </div>
            ) : (
              logs.map((line) => (
                <div
                  key={line.id}
                  className="selectable-text font-mono-tabular text-[10.5px] leading-[1.42] break-all"
                  style={{ color: getLogLineColor(line.text) }}
                >
                  {line.text}
                </div>
              ))
            )}
            <div ref={logEndRef} />
          </div>
        </div>
      </div>

      {/* Bottom Action Bar: Contextual Controls (Left) | Animated Save/Zapisano Hero (Center) | Status (Right) */}
      <div className="relative flex items-center justify-between h-[40px] shrink-0">
        <div className="flex items-center gap-[6px]">
          {activeTab === 'log' ? (
            <>
              <button
                type="button"
                disabled={logs.length === 0}
                onClick={handleCopyLogs}
                className="spring-btn flex items-center gap-[4px] h-[26px] px-[8px] rounded-[6px] bg-white/[0.08] hover:bg-white/[0.14] border border-white/15 text-[10px] font-medium text-white/90 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap"
              >
                {logCopied ? (
                  <CheckCircle2 className="w-[10px] h-[10px] text-emerald-400" />
                ) : (
                  <Copy className="w-[10px] h-[10px]" />
                )}
                <span>{logCopied ? 'Skopiowano!' : 'Kopiuj log'}</span>
              </button>

              <button
                type="button"
                disabled={logs.length === 0}
                onClick={onClearLogs}
                className="spring-btn flex items-center gap-[4px] h-[26px] px-[8px] rounded-[6px] bg-white/[0.08] hover:bg-red-500/20 border border-white/15 hover:border-red-400/40 text-[10px] font-medium text-white/85 hover:text-red-200 cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap"
              >
                <Trash2 className="w-[10px] h-[10px]" />
                <span>Wyczyść</span>
              </button>
            </>
          ) : (
            <>
              <button
                type="button"
                onClick={handleContextualRestoreClick}
                title={
                  activeTab === 'general'
                    ? 'Przywraca domyślne ustawienia ogólne klienta i launchera'
                    : activeTab === 'updates'
                      ? 'Przywraca domyślne ustawienia aktualizacji (Launcher + BarbelMods: Long ON, ULTRA OFF)'
                      : 'Przywraca domyślną listę wyjątków ochrony plików (z wyborem zachowania lub usunięcia własnych)'
                }
                className="spring-btn flex items-center gap-[4px] h-[26px] px-[8px] rounded-[6px] bg-white/[0.08] hover:bg-white/[0.13] border border-white/15 text-[10px] font-medium text-white/90 cursor-pointer whitespace-nowrap"
              >
                <RotateCcw className="w-[10px] h-[10px]" />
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
                className="spring-btn flex items-center gap-[4px] h-[26px] px-[8px] rounded-[6px] text-[10px] font-semibold cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed whitespace-nowrap"
                style={{
                  backgroundColor: 'rgba(220, 38, 38, 0.16)',
                  border: '1px solid rgba(248, 113, 113, 0.42)',
                  color: '#FCA5A5',
                }}
              >
                <Trash2 className="w-[10px] h-[10px]" />
                <span>Pełne odinstalowanie</span>
              </button>
            </>
          )}
        </div>

        {/* Center Save / Zapisano Hero Button */}
        <SaveHeroButton
          visible={isOpen && (hasUnsavedChanges || savePhase === 'saved')}
          isSavedPhase={!hasUnsavedChanges && (savePhase === 'saved' || savePhase === 'hiding')}
          isUltraAccent={isDefaultUltra}
          accentColor={accentColor}
          animOn={animOn}
          onTap={handleSaveClick}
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
