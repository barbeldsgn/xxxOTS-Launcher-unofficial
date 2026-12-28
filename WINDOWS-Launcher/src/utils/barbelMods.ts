import type {
  ProtectionRuleSet,
  ServerId,
  ServerRuntimeState,
  UpdateProgressPayload,
} from '../types/launcher';
import { compareSemver } from './semver';

export { compareSemver };

export const BARBEL_MODS_MANIFEST_URL =
  'https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json';

export const BARBEL_MODS_REPO_URL = 'https://github.com/barbeldsgn/xxxOTS-Client-unofficial';

export const ALLOWED_BARBEL_URL_PREFIXES = [
  'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/',
  'https://github.com/barbeldsgn/xxxOTS-Client-unofficial/',
] as const;

export const BARBEL_MODS_PROTECTION_PATTERNS = [
  'mods/xxxotsrc.lua',
  'mods/barbel_mods/**',
] as const;

export const BARBEL_USER_OWNED_PREFIX = 'mods/barbel_mods/barbel_wiki/custom/';

export const CURRENT_PROTECTION_RULES_VERSION = 4;

export interface BarbelModsManifestEntry {
  path: string;
  sha256: string;
  size: number;
  url: string;
}

export interface BarbelModsManifest {
  version: string;
  tag?: string;
  wikiGenerated?: string;
  fileCount?: number;
  totalSize?: number;
  files: BarbelModsManifestEntry[];
}

export interface LocalFileSnapshot {
  sha256: string;
  size: number;
}

export interface BarbelModsDiffSummary {
  needed: Array<{ relPath: string; entry: BarbelModsManifestEntry }>;
  stalePaths: string[];
  downloadBytes: number;
}

export interface UpdateScopeSummary {
  hasOfficialUpdate: boolean;
  hasBarbelModsUpdate: boolean;
  actionLabel: string;
  scopeLabel: string | null;
  compactScope: string;
}

/**
 * Prevents backward jumps in download progress bars during concurrent chunk/phase updates.
 * Resets cleanly whenever the operation finishes (`!next.isBusy`) or switches to another server.
 */
export function mergeMonotonicProgress(
  prev: UpdateProgressPayload,
  next: UpdateProgressPayload
): UpdateProgressPayload {
  const clampedNextProgress = Number.isFinite(next.progressValue)
    ? Math.max(0, Math.min(1, next.progressValue))
    : 0;

  if (!next.isBusy) {
    return {
      ...next,
      progressValue: clampedNextProgress,
    };
  }

  if (!prev.isBusy || prev.serverId !== next.serverId) {
    return {
      ...next,
      progressValue: clampedNextProgress,
    };
  }

  const prevProgress = Number.isFinite(prev.progressValue)
    ? Math.max(0, Math.min(1, prev.progressValue))
    : 0;
  const monotonicProgress = Math.max(prevProgress, clampedNextProgress);

  let monotonicDownloaded = next.downloadedBytes;
  let effectiveTotal = next.totalBytes;

  if (next.totalBytes > 0 && prev.totalBytes > 0) {
    if (next.totalBytes === prev.totalBytes) {
      monotonicDownloaded = Math.max(prev.downloadedBytes, next.downloadedBytes);
    } else if (next.totalBytes < prev.totalBytes) {
      effectiveTotal = prev.totalBytes;
      monotonicDownloaded = Math.max(prev.downloadedBytes, next.downloadedBytes);
    }
  } else if (next.totalBytes === 0 && prev.totalBytes > 0) {
    // Keep determinate bar intact during brief phase handoffs instead of flashing back to spinner
    effectiveTotal = prev.totalBytes;
    monotonicDownloaded = prev.downloadedBytes;
  }

  return {
    ...next,
    progressValue: monotonicProgress,
    downloadedBytes: effectiveTotal > 0 ? Math.min(monotonicDownloaded, effectiveTotal) : monotonicDownloaded,
    totalBytes: effectiveTotal,
  };
}

function normalizePattern(raw: string): string {
  return raw
    .trim()
    .replace(/\\/g, '/')
    .replace(/^(\.\/)+/, '')
    .replace(/^\/+/, '')
    .replace(/\/+$/, '');
}

/**
 * Validates and maps a path from `mods-manifest.json` into `<client_dir>/mods/<path>`.
 * Verified upstream manifest paths start directly with `xxxotsrc.lua` or `barbel_mods/...`
 * (no `mods/` prefix), while an optional leading `mods/` is also accepted defensively.
 */
export function normalizeBarbelModsRelPath(raw: string): string | null {
  if (!raw || raw.includes('\0')) return null;
  const replaced = raw.replace(/\\/g, '/');
  const segments: string[] = [];

  for (const seg of replaced.split('/')) {
    if (!seg || seg === '.') continue;
    if (seg === '..' || seg.includes('\0')) return null;
    if (segments.length === 0 && /^[a-zA-Z]:/.test(seg)) return null;
    segments.push(seg);
  }

  if (segments.length === 0) return null;
  const joined = segments.join('/');
  if (joined.length > 1024) return null;

  const inner =
    joined.toLowerCase().startsWith('mods/') ? joined.slice('mods/'.length) : joined;
  if (!inner) return null;

  if (inner.toLowerCase() === 'xxxotsrc.lua') {
    return 'mods/xxxotsrc.lua';
  }

  if (inner.toLowerCase().startsWith('barbel_mods/')) {
    const suffix = inner.slice('barbel_mods/'.length);
    if (suffix && !suffix.endsWith('/')) {
      return `mods/barbel_mods/${suffix}`;
    }
  }

  return null;
}

/**
 * Enforces strict host/repo URL whitelist for every downloadable entry in `mods-manifest.json`.
 */
export function isAllowedBarbelModsUrl(url: string): boolean {
  const trimmed = url.trim();
  if (!trimmed) return false;
  if (/[\s\u0000-\u001f]/.test(trimmed)) return false;
  if (trimmed.includes('..') || trimmed.includes('\\')) return false;
  return ALLOWED_BARBEL_URL_PREFIXES.some(
    (prefix) => trimmed.startsWith(prefix) && trimmed.length > prefix.length
  );
}

/**
 * Pure SHA-256 diff of BarbelMods manifest against local files, completely independent of
 * the official Naroxx client delta.
 */
export function computeBarbelModsDiff(
  manifestFiles: BarbelModsManifestEntry[],
  localFiles: ReadonlyMap<string, LocalFileSnapshot>,
  previousManagedPaths: readonly string[] = [],
  installedHashes: Readonly<Record<string, string>> = {}
): BarbelModsDiffSummary {
  const needed: Array<{ relPath: string; entry: BarbelModsManifestEntry }> = [];
  const activeLower = new Set<string>();
  let downloadBytes = 0;

  // Pliki z barbel_wiki/custom/ zmienione przez użytkownika nigdy nie są nadpisywane ani usuwane
  const isEditedUserFile = (lowerKey: string, local: LocalFileSnapshot): boolean =>
    lowerKey.startsWith(BARBEL_USER_OWNED_PREFIX) &&
    installedHashes[lowerKey]?.toLowerCase() !== local.sha256.toLowerCase();

  // Build case-insensitive local lookup for Windows/macOS filesystems
  const localLower = new Map<string, LocalFileSnapshot>();
  for (const [k, v] of localFiles.entries()) {
    const norm = normalizeBarbelModsRelPath(k);
    if (norm) localLower.set(norm.toLowerCase(), v);
  }

  for (const entry of manifestFiles) {
    const relPath = normalizeBarbelModsRelPath(entry.path);
    if (!relPath || !isAllowedBarbelModsUrl(entry.url)) {
      continue;
    }
    const lowerKey = relPath.toLowerCase();
    activeLower.add(lowerKey);

    const existing = localLower.get(lowerKey);
    const matches =
      existing !== undefined &&
      existing.size === entry.size &&
      existing.sha256.toLowerCase() === entry.sha256.toLowerCase();

    if (!matches && !(existing && isEditedUserFile(lowerKey, existing))) {
      needed.push({ relPath, entry });
      downloadBytes += Math.max(0, entry.size);
    }
  }

  const stalePaths: string[] = [];
  for (const prevRaw of previousManagedPaths) {
    const prevNorm = normalizeBarbelModsRelPath(prevRaw);
    if (!prevNorm) continue;
    const key = prevNorm.toLowerCase();
    const local = localLower.get(key);
    if (!activeLower.has(key) && local && !isEditedUserFile(key, local)) {
      stalePaths.push(prevNorm);
    }
  }

  return { needed, stalePaths, downloadBytes };
}

export function isBarbelModsProtectionPattern(pattern: string): boolean {
  const key = normalizePattern(pattern).toLowerCase();
  return (
    key === 'mods/xxxotsrc.lua' ||
    key === 'mods/barbel_mods' ||
    key === 'mods/barbel_mods/**'
  );
}

export function hasBarbelModsProtectionRules(rules: ProtectionRuleSet): boolean {
  return [...rules.doNotModify, ...rules.doNotDelete].some(isBarbelModsProtectionPattern);
}

/**
 * Migrates protection rules to v4: ensures `mods/barbel_mods/**` and `mods/xxxotsrc.lua`
 * are present, deduplicates patterns, and preserves all custom user rules.
 */
export function migrateProtectionRulesV4(
  existing: ProtectionRuleSet,
  defaults: ProtectionRuleSet
): ProtectionRuleSet {
  const alreadyV4 = (existing.version ?? 0) >= CURRENT_PROTECTION_RULES_VERSION;
  const sourceMod = alreadyV4
    ? existing.doNotModify
    : [...existing.doNotModify, ...defaults.doNotModify];
  const sourceDel = alreadyV4
    ? existing.doNotDelete
    : [...existing.doNotDelete, ...defaults.doNotDelete];

  const seenMod = new Set<string>();
  const doNotModify: string[] = [];
  for (const raw of sourceMod) {
    const clean = normalizePattern(raw);
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (!seenMod.has(key)) {
      seenMod.add(key);
      doNotModify.push(clean);
    }
  }

  const seenDel = new Set<string>();
  const doNotDelete: string[] = [];
  for (const raw of sourceDel) {
    const clean = normalizePattern(raw);
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (!seenMod.has(key) && !seenDel.has(key)) {
      seenDel.add(key);
      doNotDelete.push(clean);
    }
  }

  return {
    version: CURRENT_PROTECTION_RULES_VERSION,
    doNotModify,
    doNotDelete,
  };
}

export function ensureBarbelModsProtectionRules(rules: ProtectionRuleSet): ProtectionRuleSet {
  const merged: ProtectionRuleSet = {
    version: CURRENT_PROTECTION_RULES_VERSION,
    doNotModify: [...rules.doNotModify, ...BARBEL_MODS_PROTECTION_PATTERNS],
    doNotDelete: [...rules.doNotDelete],
  };
  return migrateProtectionRulesV4(merged, merged);
}

export function removeBarbelModsProtectionRules(rules: ProtectionRuleSet): ProtectionRuleSet {
  return {
    version: CURRENT_PROTECTION_RULES_VERSION,
    doNotModify: rules.doNotModify.filter((p) => !isBarbelModsProtectionPattern(p)),
    doNotDelete: rules.doNotDelete.filter((p) => !isBarbelModsProtectionPattern(p)),
  };
}

/**
 * Nakłada zmiany zrobione w oknie (`base` → `draft`) na aktualny plik z dysku, dzięki czemu
 * reguły dopisane w międzyczasie ręcznie nie giną.
 */
export function mergeProtectionRules(
  base: ProtectionRuleSet,
  draft: ProtectionRuleSet,
  disk: ProtectionRuleSet
): ProtectionRuleSet {
  const keyOf = (p: string) => normalizePattern(p).toLowerCase();
  const mergeList = (list: 'doNotModify' | 'doNotDelete'): string[] => {
    const baseKeys = new Set(base[list].map(keyOf));
    const draftKeys = new Set(draft[list].map(keyOf));
    const diskKeys = new Set(disk[list].map(keyOf));
    const kept = disk[list].filter((p) => !baseKeys.has(keyOf(p)) || draftKeys.has(keyOf(p)));
    const added = draft[list].filter((p) => !baseKeys.has(keyOf(p)) && !diskKeys.has(keyOf(p)));
    return [...kept, ...added];
  };
  return {
    version: CURRENT_PROTECTION_RULES_VERSION,
    doNotModify: mergeList('doNotModify'),
    doNotDelete: mergeList('doNotDelete'),
  };
}

/**
 * Formats a concise human-readable Polish CTA label and scope subtitle showing WHAT
 * will be downloaded or updated when pressing the main action button.
 */
export function getUpdateScopeSummary(
  state: Pick<
    ServerRuntimeState,
    | 'hasClientFiles'
    | 'hasExecutable'
    | 'localVersion'
    | 'remoteVersion'
    | 'officialDeltaFilesCount'
    | 'barbelModsDeltaFilesCount'
    | 'barbelModsStaleCount'
    | 'barbelModsRemoteVersion'
    | 'deltaFilesCount'
  > & {
    barbelModsInstalledVersion?: string | null;
    barbelModsHasFiles?: boolean;
  },
  enableBarbelMods: boolean
): UpdateScopeSummary {
  const isFreshInstall = !state.hasClientFiles || !state.hasExecutable;

  // Before the base game is installed, show ONLY "Pobierz grę" with no add-on / modifier clutter.
  if (isFreshInstall) {
    return {
      hasOfficialUpdate: true,
      hasBarbelModsUpdate: false,
      actionLabel: 'Pobierz grę',
      scopeLabel: null,
      compactScope: 'Pliki gry',
    };
  }

  const hasOfficialUpdate =
    state.officialDeltaFilesCount > 0 ||
    (Boolean(state.remoteVersion) && state.localVersion !== state.remoteVersion);
  const hasBarbelModsUpdate =
    enableBarbelMods &&
    (state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0);
  const hasBarbelInstalled =
    Boolean(state.barbelModsInstalledVersion?.trim()) || Boolean(state.barbelModsHasFiles);

  const bmVer = state.barbelModsRemoteVersion ? ` v${state.barbelModsRemoteVersion}` : '';

  if (hasOfficialUpdate && hasBarbelModsUpdate) {
    return {
      hasOfficialUpdate: true,
      hasBarbelModsUpdate: true,
      actionLabel: 'Aktualizuj grę',
      scopeLabel: `Pliki gry + BarbelMods${bmVer}`,
      compactScope: 'Pliki gry + BarbelMods',
    };
  }
  if (hasBarbelModsUpdate) {
    return {
      hasOfficialUpdate: false,
      hasBarbelModsUpdate: true,
      actionLabel: hasBarbelInstalled ? 'Aktualizuj BarbelMods' : 'Pobierz BarbelMods',
      scopeLabel: `BarbelMods${bmVer}`,
      compactScope: `BarbelMods${bmVer}`,
    };
  }
  return {
    hasOfficialUpdate: true,
    hasBarbelModsUpdate: false,
    actionLabel: 'Aktualizuj grę',
    scopeLabel: 'Pliki gry',
    compactScope: 'Pliki gry',
  };
}

export function canStartUpdateForServer(
  runningCount: number,
  isBusy: boolean
): { allowed: boolean; reason?: string } {
  if (isBusy) {
    return { allowed: false, reason: 'Inna operacja jest już w toku.' };
  }
  if (runningCount > 0) {
    return {
      allowed: false,
      reason: 'Zamknij wszystkie otwarte okna gry, aby uruchomić aktualizację.',
    };
  }
  return { allowed: true };
}

export function getRepairButtonLabel(
  serverId: ServerId,
  platform: 'windows' | 'macos' = 'windows'
): string {
  const serverTag = serverId === 'ultra' ? 'ULTRA' : 'Long';
  const ext = platform === 'macos' ? '.app' : '.exe';
  return `Napraw ${ext} (${serverTag})`;
}

/**
 * Resolves per-server BarbelMods flags from persisted JSON, cleanly migrating legacy
 * single-toggle `enableBarbelMods` configs so Long defaults to ON and ULTRA defaults to OFF.
 */
export function resolveBarbelModsSettingsMigration(raw: {
  enableBarbelModsLong?: unknown;
  enableBarbelModsUltra?: unknown;
  enableBarbelMods?: unknown;
}): { enableBarbelModsLong: boolean; enableBarbelModsUltra: boolean } {
  const legacy = typeof raw.enableBarbelMods === 'boolean' ? raw.enableBarbelMods : undefined;
  const enableBarbelModsLong =
    typeof raw.enableBarbelModsLong === 'boolean'
      ? raw.enableBarbelModsLong
      : legacy !== undefined
        ? legacy
        : true;
  const enableBarbelModsUltra =
    typeof raw.enableBarbelModsUltra === 'boolean' ? raw.enableBarbelModsUltra : false;
  return { enableBarbelModsLong, enableBarbelModsUltra };
}

export interface BarbelModsToggleChanges {
  disabledServers: ServerId[];
  enabledServers: ServerId[];
  anyEnabledAfter: boolean;
}

export function getBarbelModsToggleChanges(
  prev: { enableBarbelModsLong: boolean; enableBarbelModsUltra: boolean },
  next: { enableBarbelModsLong: boolean; enableBarbelModsUltra: boolean }
): BarbelModsToggleChanges {
  const disabledServers: ServerId[] = [];
  const enabledServers: ServerId[] = [];

  if (prev.enableBarbelModsLong && !next.enableBarbelModsLong) {
    disabledServers.push('long');
  } else if (!prev.enableBarbelModsLong && next.enableBarbelModsLong) {
    enabledServers.push('long');
  }

  if (prev.enableBarbelModsUltra && !next.enableBarbelModsUltra) {
    disabledServers.push('ultra');
  } else if (!prev.enableBarbelModsUltra && next.enableBarbelModsUltra) {
    enabledServers.push('ultra');
  }

  return {
    disabledServers,
    enabledServers,
    anyEnabledAfter: next.enableBarbelModsLong || next.enableBarbelModsUltra,
  };
}

/**
 * Shared protection rules (`mods/xxxotsrc.lua`, `mods/barbel_mods/**`) must only be removed
 * when NO server keeps BarbelMods enabled after the change.
 */
export function shouldRemoveSharedBarbelModsProtection(next: {
  enableBarbelModsLong: boolean;
  enableBarbelModsUltra: boolean;
}): boolean {
  return !next.enableBarbelModsLong && !next.enableBarbelModsUltra;
}

export function formatBarbelModsServerList(serverIds: readonly ServerId[]): string {
  const names = serverIds.map((id) => (id === 'ultra' ? 'XXXOTS ULTRA' : 'XXXOTS Long'));
  if (names.length === 2) return `${names[0]} i ${names[1]}`;
  return names[0] ?? 'XXXOTS';
}

export type BarbelModsDisplayTone = 'neutral' | 'info' | 'warning' | 'danger' | 'muted';

export interface BarbelModsDisplayState {
  visible: boolean;
  versionText: string;
  lastUpdatedText: string;
  statusText: string | null;
  tone: BarbelModsDisplayTone;
  tooltip: string;
}

/**
 * Resolves visibility, version/date labels, and conditional status text for the BarbelMods
 * section on the main launcher screen (2-server tile and 1-server bottom dock).
 *
 * Rules:
 * - Hidden completely when disabled AND no BarbelMods files/version exist on disk.
 * - When disabled BUT installed on disk: always shows status (`Pominięty · wyłączony`,
 *   with remote update detail in tooltip if a newer version exists).
 * - When enabled: shows status only for error, pending download/update, or nothing when
 *   installed and up-to-date (keeping the UI clean).
 */
export function resolveBarbelModsDisplay(
  state: Pick<
    ServerRuntimeState,
    | 'barbelModsInstalledVersion'
    | 'barbelModsLastUpdatedText'
    | 'barbelModsHasFiles'
    | 'barbelModsRemoteVersion'
    | 'barbelModsDeltaFilesCount'
    | 'barbelModsStaleCount'
    | 'barbelModsError'
    | 'isChecking'
  > & {
    hasClientFiles?: boolean;
  },
  enableBarbelMods: boolean
): BarbelModsDisplayState {
  // Never show BarbelMods status/rows before the base game is installed.
  if (state.hasClientFiles === false) {
    return {
      visible: false,
      versionText: 'brak',
      lastUpdatedText: '—',
      statusText: null,
      tone: 'neutral',
      tooltip: '',
    };
  }

  const installedVer = state.barbelModsInstalledVersion?.trim() || null;
  const hasInstalled = Boolean(installedVer) || Boolean(state.barbelModsHasFiles);

  if (!enableBarbelMods && !hasInstalled) {
    return {
      visible: false,
      versionText: 'brak',
      lastUpdatedText: '—',
      statusText: null,
      tone: 'neutral',
      tooltip: '',
    };
  }

  const versionText = installedVer ? `v${installedVer}` : hasInstalled ? 'lokalne' : 'brak';
  const lastUpdatedText =
    state.barbelModsLastUpdatedText && state.barbelModsLastUpdatedText.trim()
      ? state.barbelModsLastUpdatedText
      : '—';
  const remoteVer = state.barbelModsRemoteVersion?.trim() || null;

  if (!enableBarbelMods) {
    const hasNewerRemote = Boolean(
      remoteVer && (!installedVer || compareSemver(remoteVer, installedVer) > 0)
    );
    const statusText = hasNewerRemote ? 'Pominięty · wyłączony' : 'Wyłączony · lokalne';
    const tooltip = hasNewerRemote
      ? `BarbelMods wyłączony w ustawieniach — pozostawiono lokalną wersję ${versionText}, pominięto aktualizację do v${remoteVer}.`
      : `BarbelMods wyłączony w ustawieniach — pliki nakładki (${versionText}) pozostały na dysku bez automatycznych aktualizacji.`;
    return {
      visible: true,
      versionText,
      lastUpdatedText,
      statusText,
      tone: hasNewerRemote ? 'warning' : 'muted',
      tooltip,
    };
  }

  if (state.barbelModsError) {
    return {
      visible: true,
      versionText,
      lastUpdatedText,
      statusText: 'Pominięty (błąd)',
      tone: 'danger',
      tooltip: `Nie udało się sprawdzić aktualizacji BarbelMods: ${state.barbelModsError}`,
    };
  }

  const hasDelta = state.barbelModsDeltaFilesCount > 0 || state.barbelModsStaleCount > 0;
  if (!hasInstalled) {
    return {
      visible: true,
      versionText: 'brak',
      lastUpdatedText: '—',
      statusText: remoteVer ? 'Do pobrania' : state.isChecking ? 'Sprawdzanie...' : 'Do pobrania',
      tone: 'info',
      tooltip: remoteVer
        ? `BarbelMods v${remoteVer} zostanie pobrany razem z aktualizacją klienta.`
        : 'BarbelMods włączony — zostanie pobrany przy instalacji lub aktualizacji klienta.',
    };
  }

  if (hasDelta || (remoteVer && installedVer && compareSemver(remoteVer, installedVer) > 0)) {
    return {
      visible: true,
      versionText,
      lastUpdatedText,
      statusText: 'Aktualizacja',
      tone: 'info',
      tooltip: remoteVer
        ? `Dostępna aktualizacja BarbelMods: ${versionText} → v${remoteVer}.`
        : 'Wykryto zmiany w plikach BarbelMods do zsynchronizowania.',
    };
  }

  return {
    visible: true,
    versionText,
    lastUpdatedText,
    statusText: null,
    tone: 'neutral',
    tooltip: `BarbelMods ${versionText} (ostatnia aktualizacja: ${lastUpdatedText}).`,
  };
}

export type LauncherStatusKind = 'upToDate' | 'skipped' | 'stopped' | 'skippedAndStopped';

export interface LauncherStatusDisplay {
  kind: LauncherStatusKind;
  label: string;
  colorClass: string;
  tooltip: string;
  showUpdateButton: boolean;
}

/**
 * Resolves the compact launcher update status rendered inline next to the launcher version
 * in the bottom bar.
 */
export function resolveLauncherStatusDisplay(input: {
  autoCheckLauncherUpdates: boolean;
  currentVersion: string;
  availableUpdateVersion: string | null;
  skippedLauncherVersion: string | null;
}): LauncherStatusDisplay {
  const { autoCheckLauncherUpdates, currentVersion, availableUpdateVersion, skippedLauncherVersion } =
    input;

  const hasNewerSkipped = Boolean(
    skippedLauncherVersion && compareSemver(skippedLauncherVersion, currentVersion) > 0
  );
  const hasNewerAvailable = Boolean(
    availableUpdateVersion && compareSemver(availableUpdateVersion, currentVersion) > 0
  );

  if (!autoCheckLauncherUpdates) {
    if (hasNewerSkipped || hasNewerAvailable) {
      const targetVer = availableUpdateVersion ?? skippedLauncherVersion ?? '';
      return {
        kind: 'skippedAndStopped',
        label: 'Pominięto i zatrzymano',
        colorClass: 'text-[#FB923C]',
        tooltip: `Aktualizacja launchera do v${targetVer} została pominięta, a automatyczne sprawdzanie aktualizacji launchera jest wyłączone w Ustawieniach.`,
        showUpdateButton: false,
      };
    }
    return {
      kind: 'stopped',
      label: 'Zatrzymano',
      colorClass: 'text-[#FBBF24]/90',
      tooltip: 'Automatyczne sprawdzanie aktualizacji launchera jest wyłączone w Ustawieniach.',
      showUpdateButton: false,
    };
  }

  if (hasNewerAvailable) {
    return {
      kind: 'skipped',
      label: 'Pominięto',
      colorClass: 'text-[#F59E0B]',
      tooltip: `Dostępna nowa wersja launchera v${availableUpdateVersion} (aktualnie zainstalowana v${currentVersion}). Kliknij Aktualizacja, aby zainstalować.`,
      showUpdateButton: true,
    };
  }

  return {
    kind: 'upToDate',
    label: 'Aktualny',
    colorClass: 'text-[#59E66B]',
    tooltip: `Launcher v${currentVersion} jest aktualny.`,
    showUpdateButton: false,
  };
}
