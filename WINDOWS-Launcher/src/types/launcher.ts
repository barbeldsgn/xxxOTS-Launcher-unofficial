export type ServerId = 'long' | 'ultra';

export interface ServerProfile {
  id: ServerId;
  title: string;
  displayName: string;
  subtitleLine1: string;
  subtitleLine2: string;
  launcherJsonUrl: string;
  defaultFolderName: string;
  defaultExecutable: string;
  stateFileName: string;
  isUltra: boolean;
}

export const SERVER_PROFILES: ServerProfile[] = [
  {
    id: 'long',
    title: 'XXXOTS',
    displayName: 'XXXOTS Long',
    subtitleLine1: 'No Resets • NO-PVP',
    subtitleLine2: 'Klient OTClient (LONG)',
    launcherJsonUrl: 'https://raw.githubusercontent.com/Naroxx/xxxots/main/config/launcher.json',
    defaultFolderName: 'XXXOTS-OTClient',
    defaultExecutable: 'XXXOTS-OTClient.exe',
    stateFileName: 'launcher_otc_xxx.json',
    isUltra: false,
  },
  {
    id: 'ultra',
    title: 'XXXOTS ULTRA',
    displayName: 'XXXOTS ULTRA',
    subtitleLine1: 'Fast Attack • -50% CD • PVP',
    subtitleLine2: 'Klient OTClient (ULTRA)',
    launcherJsonUrl: 'https://raw.githubusercontent.com/Naroxx/xxxotsultra/main/config/launcher.json',
    defaultFolderName: 'XXXOTSULTRA-OTClient',
    defaultExecutable: 'XXXOTSULTRA-OTClient.exe',
    stateFileName: 'launcher_otc_ultra.json',
    isUltra: true,
  },
];

export interface ServerRuntimeState {
  localVersion: string;
  lastUpdatedText: string;
  remoteVersion: string | null;
  remoteSizeMb: number | null;
  executableName: string;
  folderName: string;
  hasClientFiles: boolean;
  hasExecutable: boolean;
  deltaFilesCount: number;
  deltaDownloadBytes: number;
  officialDeltaFilesCount: number;
  officialDeltaDownloadBytes: number;
  barbelModsInstalledVersion: string | null;
  barbelModsLastUpdatedText: string;
  barbelModsHasFiles: boolean;
  barbelModsRemoteVersion: string | null;
  barbelModsWikiDate: string | null;
  barbelModsDeltaFilesCount: number;
  barbelModsDeltaDownloadBytes: number;
  barbelModsStaleCount: number;
  barbelModsError?: string | null;
  isChecking: boolean;
  errorText: string | null;
  needsUpdate: boolean;
  onlinePlayers: number | null;
}

export const LAUNCHER_RELEASES_URL =
  'https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/releases/latest';

export const LAUNCHER_CHANGELOG_RAW_URL =
  'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Launcher-unofficial/main/CHANGELOG.md';

export const LAUNCHER_CHANGELOG_WEB_URL =
  'https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial/blob/main/CHANGELOG.md';

export const BARBEL_MODS_CHANGELOG_RAW_URL =
  'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/main/CHANGELOG.md';

export const BARBEL_MODS_CHANGELOG_WEB_URL =
  'https://github.com/barbeldsgn/xxxOTS-Client-unofficial/blob/main/CHANGELOG.md';

export type ChangelogSource = 'launcher' | 'barbelMods';

export type LayoutTransitionDirection =
  | 'toSingle'
  | 'toDual'
  | 'switchToUltra'
  | 'switchToLong';

export interface LauncherSettings {
  defaultServerId: ServerId;
  enableAnimations: boolean;
  reactivateOnClientsClosed: boolean;
  autoCloseOnPlay: boolean;
  relaunchOnClientsClosed: boolean;
  autoCheckLauncherUpdates: boolean;
  autoInstallLauncherUpdates: boolean;
  enableBarbelModsLong: boolean;
  enableBarbelModsUltra: boolean;
  singleServerMode: boolean;
}

export const DEFAULT_LAUNCHER_SETTINGS: LauncherSettings = {
  defaultServerId: 'long',
  enableAnimations: true,
  reactivateOnClientsClosed: true,
  autoCloseOnPlay: false,
  relaunchOnClientsClosed: false,
  autoCheckLauncherUpdates: true,
  autoInstallLauncherUpdates: false,
  enableBarbelModsLong: true,
  enableBarbelModsUltra: false,
  singleServerMode: false,
};

export function isBarbelModsEnabledForServer(
  settings: Pick<LauncherSettings, 'enableBarbelModsLong' | 'enableBarbelModsUltra'>,
  serverId: ServerId
): boolean {
  return serverId === 'ultra' ? settings.enableBarbelModsUltra : settings.enableBarbelModsLong;
}

export function isAnyBarbelModsEnabled(
  settings: Pick<LauncherSettings, 'enableBarbelModsLong' | 'enableBarbelModsUltra'>
): boolean {
  return settings.enableBarbelModsLong || settings.enableBarbelModsUltra;
}

export interface ProtectionRuleSet {
  version?: number;
  doNotDelete: string[];
  doNotModify: string[];
}

export interface ProtectionState {
  defaults: ProtectionRuleSet;
  local: ProtectionRuleSet;
  localFilePath: string;
  portableRoot: string;
  /** Powód, dla którego pliku reguł nie dało się wczytać (wtedy `local` to reguły domyślne). */
  loadError?: string | null;
}

/** Prośba backendu o zgodę na usunięcie podejrzanie dużej liczby plików. */
export interface RemovalConfirmationRequest {
  serverId: ServerId;
  repair: boolean;
  count: number;
  sample: string[];
}

export interface DisableBarbelModsResult {
  protection: ProtectionState;
  removedItems: string[];
  restoredBaselineFiles: number;
  warnings?: string[];
  notices?: string[];
}

export function normalizeProtectionPattern(raw: string): string {
  let s = raw.trim().replace(/\\/g, '/');
  while (s.startsWith('./')) s = s.slice(2);
  while (s.startsWith('/')) s = s.slice(1);
  while (s.endsWith('/')) s = s.slice(0, -1);
  return s;
}

export const PROTECTION_DEFAULT_DESCRIPTIONS: Record<string, string> = {
  'config.otml':
    'Główny plik ustawień klienta: hotkeye, okna, czat, grafika i preferencje gracza',
  'config.ini': 'Dodatkowy plik konfiguracyjny klienta gry',
  'hotkeys/**': 'Zapisane profile i zestawy skrótów klawiszowych (hotkeys)',
  'characterdata/**': 'Ustawienia per-postać (actionbary, pozycje okien, filtry i profile)',
  'minimap/**': 'Folder zapisanej i odkrytej minimapy',
  '**/*.otmm': 'Pliki odkrytej minimapy wraz ze znacznikami (.otmm)',
  '**/*.otcm': 'Pliki pamięci podręcznej minimapy (.otcm)',
  '**/*lootlist*': 'Twoja własna lista filtrów lootu (lootlist / quick loot)',
  'mods/xxxotsrc.lua': 'Skrypt startowy nakładki BarbelMods (respektuje tryb czysty PPM)',
  'mods/barbel_mods/**': 'Pliki nakładki BarbelMods — chronione przed nadpisaniem i usunięciem przez klienta gry',
  'mods/xxx_qol/**': 'Twój pakiet modów QoL (usprawnienia klienta) — chroniony przed usunięciem',
  'mods/**': 'Wszystkie własne mody użytkownika — nie zostaną usunięte przy czyszczeniu plików',
  'screenshots/**': 'Zapisane zrzuty ekranu z gry',
  'data/images/clienticon.png': 'Własna ikona klienta gry',
  'protection_rules.local.json': 'Plik reguł ochrony zapisywany przez launcher',
  'protection_rules.json': 'Plik reguł ochrony launchera',
  'launcher_settings.json': 'Zapisane ustawienia launchera Windows',
};

export function isDefaultProtectionPattern(pattern: string): boolean {
  const key = normalizeProtectionPattern(pattern).toLowerCase();
  return Object.prototype.hasOwnProperty.call(PROTECTION_DEFAULT_DESCRIPTIONS, key);
}

export function getClientBinaryBadge(pattern: string): string | null {
  const key = normalizeProtectionPattern(pattern).toLowerCase();
  if (key === '*.exe' || key.endsWith('.exe')) return 'Klient (.exe)';
  if (key === '*.app' || key === '*.app/**' || key.endsWith('.app') || key.endsWith('.app/**')) {
    return 'Klient (.app)';
  }
  return null;
}

export function getProtectionRuleDescription(
  pattern: string,
  mode: 'doNotModify' | 'doNotDelete'
): string {
  const key = normalizeProtectionPattern(pattern).toLowerCase();
  const known = PROTECTION_DEFAULT_DESCRIPTIONS[key];
  if (known) return known;
  if (key === '*.exe' || key.endsWith('.exe')) {
    return mode === 'doNotModify'
      ? 'Pliki wykonywalne klienta gry (.exe) — chronione przed nadpisaniem podczas aktualizacji'
      : 'Pliki wykonywalne klienta gry (.exe) — chronione przed usunięciem (mogą pobrać aktualizację)';
  }
  if (key === '*.app' || key === '*.app/**' || key.endsWith('.app') || key.endsWith('.app/**')) {
    return 'Paczka aplikacji klienta macOS (.app) — chroniona przed nadpisaniem i usunięciem';
  }
  return mode === 'doNotModify'
    ? 'Własna reguła — plik/folder nie będzie nadpisywany ani usuwany podczas aktualizacji'
    : 'Własna reguła — chroniony przed usunięciem (może otrzymać aktualizacje z serwera)';
}

export interface RunningClientBreakdown {
  modded: number;
  clean: number;
}

export interface RunningCounts {
  long: number;
  ultra: number;
  longBreakdown?: RunningClientBreakdown;
  ultraBreakdown?: RunningClientBreakdown;
}

export const EMPTY_RUNNING_COUNTS: RunningCounts = {
  long: 0,
  ultra: 0,
  longBreakdown: { modded: 0, clean: 0 },
  ultraBreakdown: { modded: 0, clean: 0 },
};

export function getRunningBreakdown(
  counts: RunningCounts,
  serverId: ServerId
): RunningClientBreakdown {
  const b = serverId === 'ultra' ? counts.ultraBreakdown : counts.longBreakdown;
  if (b) return b;
  const fallback = serverId === 'ultra' ? counts.ultra : counts.long;
  return { modded: fallback, clean: 0 };
}

export interface UpdateProgressPayload {
  serverId: ServerId;
  isBusy: boolean;
  progressValue: number;
  downloadedBytes: number;
  totalBytes: number;
  speedMBps: number;
  label: string;
}

export interface LogLine {
  id: number;
  text: string;
}

export interface PendingUpdateCelebration {
  fromVersion: string;
  toVersion: string;
}

export type StartupPhase =
  | 'celebration'
  | 'checking'
  | 'offline'
  | 'updateAvailable'
  | 'updating'
  | 'ready';

export interface LauncherUpdateInfo {
  version: string;
  currentVersion: string;
  exeUrl: string;
  exeSha256: string;
  exeSize?: number;
  patchFromSha256?: string | null;
  patchUrl?: string | null;
  patchSha256?: string | null;
  willUseDelta: boolean;
  canWrite: boolean;
  downloadBytes: number;
  /** Poprzednia próba instalacji tej wersji się nie powiodła — nie instalujemy jej sami. */
  installFailedBefore?: boolean;
}

export interface StartupCheckResult {
  status: 'ready' | 'offline' | 'update_available';
  update: LauncherUpdateInfo | null;
  showFullscreen: boolean;
}

export interface LauncherSelfUpdateProgressPayload {
  isApplying: boolean;
  progressValue: number;
  downloadedBytes: number;
  totalBytes: number;
  speedMBps: number;
  stage: string;
  label: string;
  errorText?: string | null;
}

export interface InitialLauncherPayload {
  launcherVersion: string;
  portableRoot: string;
  isWritable: boolean;
  settings: LauncherSettings;
  states: Record<ServerId, ServerRuntimeState>;
  runningCounts: RunningCounts;
  protection: ProtectionState;
  logs: LogLine[];
  launchedFromGameExit: boolean;
  pendingCelebration: PendingUpdateCelebration | null;
  skippedLauncherVersion: string | null;
  pendingLayoutTransition: LayoutTransitionDirection | null;
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const kb = bytes / 1024;
  if (kb < 1024) return `${Math.round(kb)} KB`;
  const mb = kb / 1024;
  return `${mb.toFixed(2)} MB`;
}

export function formatWindowsCount(n: number): string {
  if (n === 1) return '1 okno';
  if (n >= 2 && n <= 4) return `${n} okna`;
  return `${n} okien`;
}

export function settingsEqual(a: LauncherSettings, b: LauncherSettings): boolean {
  return (
    a.defaultServerId === b.defaultServerId &&
    a.enableAnimations === b.enableAnimations &&
    a.reactivateOnClientsClosed === b.reactivateOnClientsClosed &&
    a.autoCloseOnPlay === b.autoCloseOnPlay &&
    a.relaunchOnClientsClosed === b.relaunchOnClientsClosed &&
    a.autoCheckLauncherUpdates === b.autoCheckLauncherUpdates &&
    a.autoInstallLauncherUpdates === b.autoInstallLauncherUpdates &&
    a.enableBarbelModsLong === b.enableBarbelModsLong &&
    a.enableBarbelModsUltra === b.enableBarbelModsUltra &&
    a.singleServerMode === b.singleServerMode
  );
}

function normalizedRuleSet(list: string[]): Set<string> {
  const set = new Set<string>();
  for (const item of list) {
    const norm = normalizeProtectionPattern(item).toLowerCase();
    if (norm) set.add(norm);
  }
  return set;
}

function setsEqual(a: Set<string>, b: Set<string>): boolean {
  if (a.size !== b.size) return false;
  for (const v of a) {
    if (!b.has(v)) return false;
  }
  return true;
}

export function protectionEqual(a: ProtectionRuleSet, b: ProtectionRuleSet): boolean {
  return (
    setsEqual(normalizedRuleSet(a.doNotModify), normalizedRuleSet(b.doNotModify)) &&
    setsEqual(normalizedRuleSet(a.doNotDelete), normalizedRuleSet(b.doNotDelete))
  );
}
