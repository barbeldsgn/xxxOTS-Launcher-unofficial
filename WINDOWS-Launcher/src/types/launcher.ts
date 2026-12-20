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
  isChecking: boolean;
  errorText: string | null;
  needsUpdate: boolean;
}

export interface LauncherSettings {
  defaultServerId: ServerId;
  enableAnimations: boolean;
  customWindowTitle: boolean;
  reactivateOnClientsClosed: boolean;
  autoCloseOnPlay: boolean;
  relaunchOnClientsClosed: boolean;
}

export const DEFAULT_LAUNCHER_SETTINGS: LauncherSettings = {
  defaultServerId: 'long',
  enableAnimations: true,
  customWindowTitle: true,
  reactivateOnClientsClosed: true,
  autoCloseOnPlay: false,
  relaunchOnClientsClosed: false,
};

export interface ProtectionRuleSet {
  doNotDelete: string[];
  doNotModify: string[];
}

export interface ProtectionState {
  defaults: ProtectionRuleSet;
  local: ProtectionRuleSet;
  localFilePath: string;
  portableRoot: string;
}

export interface RunningCounts {
  long: number;
  ultra: number;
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

export interface InitialLauncherPayload {
  portableRoot: string;
  isWritable: boolean;
  settings: LauncherSettings;
  states: Record<ServerId, ServerRuntimeState>;
  runningCounts: RunningCounts;
  protection: ProtectionState;
  logs: LogLine[];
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
    a.customWindowTitle === b.customWindowTitle &&
    a.reactivateOnClientsClosed === b.reactivateOnClientsClosed &&
    a.autoCloseOnPlay === b.autoCloseOnPlay &&
    a.relaunchOnClientsClosed === b.relaunchOnClientsClosed
  );
}

export function protectionEqual(a: ProtectionRuleSet, b: ProtectionRuleSet): boolean {
  if (a.doNotDelete.length !== b.doNotDelete.length) return false;
  if (a.doNotModify.length !== b.doNotModify.length) return false;
  for (let i = 0; i < a.doNotDelete.length; i++) {
    if (a.doNotDelete[i] !== b.doNotDelete[i]) return false;
  }
  for (let i = 0; i < a.doNotModify.length; i++) {
    if (a.doNotModify[i] !== b.doNotModify[i]) return false;
  }
  return true;
}
