import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  BARBEL_MODS_PROTECTION_PATTERNS,
  CURRENT_PROTECTION_RULES_VERSION,
  canStartUpdateForServer,
  compareSemver,
  computeBarbelModsDiff,
  ensureBarbelModsProtectionRules,
  formatBarbelModsServerList,
  getBarbelModsToggleChanges,
  getRepairButtonLabel,
  getUpdateScopeSummary,
  hasBarbelModsProtectionRules,
  isAllowedBarbelModsUrl,
  mergeMonotonicProgress,
  mergeProtectionRules,
  migrateProtectionRulesV4,
  normalizeBarbelModsRelPath,
  removeBarbelModsProtectionRules,
  resolveBarbelModsDisplay,
  resolveBarbelModsSettingsMigration,
  resolveLauncherStatusDisplay,
  shouldRemoveSharedBarbelModsProtection,
  type BarbelModsManifestEntry,
  type LocalFileSnapshot,
} from './barbelMods.ts';

describe('BarbelMods path & URL security validation', () => {
  it('maps verified manifest paths (no mods/ prefix) into mods/', () => {
    assert.equal(normalizeBarbelModsRelPath('xxxotsrc.lua'), 'mods/xxxotsrc.lua');
    assert.equal(normalizeBarbelModsRelPath('barbel_mods/loader.lua'), 'mods/barbel_mods/loader.lua');
    assert.equal(
      normalizeBarbelModsRelPath('barbel_mods/barbel_wiki/barbel_wiki.lua'),
      'mods/barbel_mods/barbel_wiki/barbel_wiki.lua'
    );
    assert.equal(
      normalizeBarbelModsRelPath('mods/barbel_mods/loader.lua'),
      'mods/barbel_mods/loader.lua'
    );
  });

  it('rejects traversal, drive letters, and paths outside xxxotsrc.lua / barbel_mods/**', () => {
    assert.equal(normalizeBarbelModsRelPath('../init.lua'), null);
    assert.equal(normalizeBarbelModsRelPath('barbel_mods/../../evil.exe'), null);
    assert.equal(normalizeBarbelModsRelPath('mods/other_mod/init.lua'), null);
    assert.equal(normalizeBarbelModsRelPath('config.otml'), null);
    assert.equal(normalizeBarbelModsRelPath('C:\\Windows\\system32\\cmd.exe'), null);
    assert.equal(normalizeBarbelModsRelPath('barbel_mods/'), null);
  });

  it('allows only official barbeldsgn/xxxOTS-Client-unofficial GitHub hosts', () => {
    assert.equal(
      isAllowedBarbelModsUrl(
        'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/xxxotsrc.lua'
      ),
      true
    );
    assert.equal(
      isAllowedBarbelModsUrl(
        'https://github.com/barbeldsgn/xxxOTS-Client-unofficial/releases/latest/download/mods-manifest.json'
      ),
      true
    );
    assert.equal(
      isAllowedBarbelModsUrl(
        'https://raw.githubusercontent.com/otheruser/xxxOTS-Client-unofficial/main/xxxotsrc.lua'
      ),
      false
    );
    assert.equal(
      isAllowedBarbelModsUrl(
        'http://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/xxxotsrc.lua'
      ),
      false
    );
    assert.equal(
      isAllowedBarbelModsUrl(
        'https://evil.example/barbeldsgn/xxxOTS-Client-unofficial/xxxotsrc.lua'
      ),
      false
    );
  });
});

describe('BarbelMods independent SHA-256 diff & stale cleanup', () => {
  const sampleManifest: BarbelModsManifestEntry[] = [
    {
      path: 'xxxotsrc.lua',
      sha256: 'a'.repeat(64),
      size: 268,
      url: 'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/xxxotsrc.lua',
    },
    {
      path: 'barbel_mods/loader.lua',
      sha256: 'b'.repeat(64),
      size: 1024,
      url: 'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/barbel_mods/loader.lua',
    },
    {
      path: 'barbel_mods/barbel_wiki/data.lua',
      sha256: 'c'.repeat(64),
      size: 4096,
      url: 'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v0.0.1/barbel_mods/barbel_wiki/data.lua',
    },
  ];

  it('detects missing, modified, and stale managed files while skipping matching SHA-256', () => {
    const localFiles = new Map<string, LocalFileSnapshot>([
      ['mods/xxxotsrc.lua', { sha256: 'a'.repeat(64), size: 268 }], // up-to-date
      ['mods/barbel_mods/loader.lua', { sha256: '0'.repeat(64), size: 1024 }], // hash mismatch
      ['mods/barbel_mods/old_removed.lua', { sha256: '9'.repeat(64), size: 512 }], // stale
    ]);

    const diff = computeBarbelModsDiff(sampleManifest, localFiles, [
      'mods/xxxotsrc.lua',
      'mods/barbel_mods/loader.lua',
      'mods/barbel_mods/old_removed.lua',
    ]);

    assert.equal(diff.needed.length, 2);
    assert.deepEqual(
      diff.needed.map((n) => n.relPath),
      ['mods/barbel_mods/loader.lua', 'mods/barbel_mods/barbel_wiki/data.lua']
    );
    assert.equal(diff.downloadBytes, 1024 + 4096);
    assert.deepEqual(diff.stalePaths, ['mods/barbel_mods/old_removed.lua']);
  });
});

describe('Protection rules v4 migration & BarbelMods rule management', () => {
  const defaults = {
    version: CURRENT_PROTECTION_RULES_VERSION,
    doNotModify: ['config.otml', 'mods/xxxotsrc.lua', 'mods/barbel_mods/**'],
    doNotDelete: ['mods/**', 'screenshots/**'],
  };

  it('migrates v3 rules to v4 adding BarbelMods defaults while keeping custom user rules', () => {
    const legacyV3 = {
      version: 3,
      doNotModify: ['config.otml', 'mods/my_custom_mod/**'],
      doNotDelete: ['config.otml', 'custom_backup/**'],
    };

    const migrated = migrateProtectionRulesV4(legacyV3, defaults);
    assert.equal(migrated.version, 4);
    assert.equal(migrated.doNotModify.includes('mods/barbel_mods/**'), true);
    assert.equal(migrated.doNotModify.includes('mods/xxxotsrc.lua'), true);
    assert.equal(migrated.doNotModify.includes('mods/my_custom_mod/**'), true);
    assert.equal(migrated.doNotDelete.includes('custom_backup/**'), true);
    assert.equal(migrated.doNotDelete.includes('config.otml'), false);
  });

  it('removes and re-adds BarbelMods rules cleanly without touching other rules', () => {
    const initial = {
      version: 4,
      doNotModify: ['config.otml', ...BARBEL_MODS_PROTECTION_PATTERNS, 'hotkeys/**'],
      doNotDelete: ['mods/**'],
    };
    assert.equal(hasBarbelModsProtectionRules(initial), true);

    const stripped = removeBarbelModsProtectionRules(initial);
    assert.equal(hasBarbelModsProtectionRules(stripped), false);
    assert.deepEqual(stripped.doNotModify, ['config.otml', 'hotkeys/**']);
    assert.deepEqual(stripped.doNotDelete, ['mods/**']);

    const readded = ensureBarbelModsProtectionRules(stripped);
    assert.equal(hasBarbelModsProtectionRules(readded), true);
    assert.equal(readded.doNotModify.includes('mods/xxxotsrc.lua'), true);
    assert.equal(readded.doNotModify.includes('mods/barbel_mods/**'), true);
  });
});

describe('Update scope labels, running lock, and explicit Repair labels', () => {
  it('distinguishes BarbelMods-only download vs update CTA labels when official game files are up to date', () => {
    const freshBarbel = getUpdateScopeSummary(
      {
        hasClientFiles: true,
        hasExecutable: true,
        localVersion: '2026.12.19',
        remoteVersion: '2026.12.19',
        officialDeltaFilesCount: 0,
        barbelModsInstalledVersion: null,
        barbelModsHasFiles: false,
        barbelModsDeltaFilesCount: 74,
        barbelModsStaleCount: 0,
        barbelModsRemoteVersion: '0.0.1',
        deltaFilesCount: 74,
      },
      true
    );
    assert.equal(freshBarbel.hasOfficialUpdate, false);
    assert.equal(freshBarbel.hasBarbelModsUpdate, true);
    assert.equal(freshBarbel.actionLabel, 'Pobierz BarbelMods');
    assert.equal(freshBarbel.scopeLabel, 'BarbelMods v0.0.1');

    const updateBarbel = getUpdateScopeSummary(
      {
        hasClientFiles: true,
        hasExecutable: true,
        localVersion: '2026.12.19',
        remoteVersion: '2026.12.19',
        officialDeltaFilesCount: 0,
        barbelModsInstalledVersion: '0.0.1',
        barbelModsHasFiles: true,
        barbelModsDeltaFilesCount: 5,
        barbelModsStaleCount: 0,
        barbelModsRemoteVersion: '0.0.2',
        deltaFilesCount: 5,
      },
      true
    );
    assert.equal(updateBarbel.hasOfficialUpdate, false);
    assert.equal(updateBarbel.hasBarbelModsUpdate, true);
    assert.equal(updateBarbel.actionLabel, 'Aktualizuj BarbelMods');
    assert.equal(updateBarbel.scopeLabel, 'BarbelMods v0.0.2');
  });

  it('hides add-on scope and uses only Pobierz grę before base game is installed', () => {
    const fresh = getUpdateScopeSummary(
      {
        hasClientFiles: false,
        hasExecutable: false,
        localVersion: 'brak',
        remoteVersion: '2026.12.19',
        officialDeltaFilesCount: 842,
        barbelModsInstalledVersion: null,
        barbelModsHasFiles: false,
        barbelModsDeltaFilesCount: 74,
        barbelModsStaleCount: 0,
        barbelModsRemoteVersion: '0.0.1',
        deltaFilesCount: 842,
      },
      true
    );
    assert.equal(fresh.hasOfficialUpdate, true);
    assert.equal(fresh.hasBarbelModsUpdate, false);
    assert.equal(fresh.actionLabel, 'Pobierz grę');
    assert.equal(fresh.scopeLabel, null);
  });

  it('reports combined and official-only scopes with clearer Pliki gry wording', () => {
    const combined = getUpdateScopeSummary(
      {
        hasClientFiles: true,
        hasExecutable: true,
        localVersion: '2026.12.18',
        remoteVersion: '2026.12.19',
        officialDeltaFilesCount: 14,
        barbelModsInstalledVersion: '0.0.1',
        barbelModsHasFiles: true,
        barbelModsDeltaFilesCount: 3,
        barbelModsStaleCount: 0,
        barbelModsRemoteVersion: '0.0.2',
        deltaFilesCount: 17,
      },
      true
    );
    assert.equal(combined.hasOfficialUpdate, true);
    assert.equal(combined.hasBarbelModsUpdate, true);
    assert.equal(combined.actionLabel, 'Aktualizuj grę');
    assert.equal(combined.scopeLabel, 'Pliki gry + BarbelMods v0.0.2');

    const officialOnly = getUpdateScopeSummary(
      {
        hasClientFiles: true,
        hasExecutable: true,
        localVersion: '2026.12.18',
        remoteVersion: '2026.12.19',
        officialDeltaFilesCount: 14,
        barbelModsInstalledVersion: '0.0.2',
        barbelModsHasFiles: true,
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsRemoteVersion: '0.0.2',
        deltaFilesCount: 14,
      },
      true
    );
    assert.equal(officialOnly.hasOfficialUpdate, true);
    assert.equal(officialOnly.hasBarbelModsUpdate, false);
    assert.equal(officialOnly.actionLabel, 'Aktualizuj grę');
    assert.equal(officialOnly.scopeLabel, 'Pliki gry');
  });

  it('blocks updates when a client window is running', () => {
    assert.equal(canStartUpdateForServer(1, false).allowed, false);
    assert.equal(canStartUpdateForServer(0, true).allowed, false);
    assert.equal(canStartUpdateForServer(0, false).allowed, true);
  });

  it('formats explicit server name in Repair button labels for Windows and macOS', () => {
    assert.equal(getRepairButtonLabel('long', 'windows'), 'Napraw .exe (Long)');
    assert.equal(getRepairButtonLabel('ultra', 'windows'), 'Napraw .exe (ULTRA)');
    assert.equal(getRepairButtonLabel('long', 'macos'), 'Napraw .app (Long)');
    assert.equal(getRepairButtonLabel('ultra', 'macos'), 'Napraw .app (ULTRA)');
  });
});

describe('Per-server BarbelMods settings (Long ON, ULTRA OFF) & cleanup policy', () => {
  it('defaults to Long ON and ULTRA OFF and migrates legacy enableBarbelMods cleanly', () => {
    assert.deepEqual(resolveBarbelModsSettingsMigration({}), {
      enableBarbelModsLong: true,
      enableBarbelModsUltra: false,
    });
    assert.deepEqual(resolveBarbelModsSettingsMigration({ enableBarbelMods: false }), {
      enableBarbelModsLong: false,
      enableBarbelModsUltra: false,
    });
    assert.deepEqual(resolveBarbelModsSettingsMigration({ enableBarbelMods: true }), {
      enableBarbelModsLong: true,
      enableBarbelModsUltra: false,
    });
    assert.deepEqual(
      resolveBarbelModsSettingsMigration({
        enableBarbelModsLong: false,
        enableBarbelModsUltra: true,
      }),
      {
        enableBarbelModsLong: false,
        enableBarbelModsUltra: true,
      }
    );
  });

  it('detects per-server enable/disable transitions and keeps shared protection when other server stays ON', () => {
    const disableLongOnly = getBarbelModsToggleChanges(
      { enableBarbelModsLong: true, enableBarbelModsUltra: true },
      { enableBarbelModsLong: false, enableBarbelModsUltra: true }
    );
    assert.deepEqual(disableLongOnly.disabledServers, ['long']);
    assert.deepEqual(disableLongOnly.enabledServers, []);
    assert.equal(disableLongOnly.anyEnabledAfter, true);
    assert.equal(
      shouldRemoveSharedBarbelModsProtection({
        enableBarbelModsLong: false,
        enableBarbelModsUltra: true,
      }),
      false
    );

    const disableBoth = getBarbelModsToggleChanges(
      { enableBarbelModsLong: true, enableBarbelModsUltra: true },
      { enableBarbelModsLong: false, enableBarbelModsUltra: false }
    );
    assert.deepEqual(disableBoth.disabledServers, ['long', 'ultra']);
    assert.equal(disableBoth.anyEnabledAfter, false);
    assert.equal(
      shouldRemoveSharedBarbelModsProtection({
        enableBarbelModsLong: false,
        enableBarbelModsUltra: false,
      }),
      true
    );

    assert.equal(formatBarbelModsServerList(['long']), 'XXXOTS Long');
    assert.equal(formatBarbelModsServerList(['ultra']), 'XXXOTS ULTRA');
    assert.equal(formatBarbelModsServerList(['long', 'ultra']), 'XXXOTS Long i XXXOTS ULTRA');
  });
});

describe('BarbelMods & Launcher main-screen status display resolvers', () => {
  it('compares semantic versions with v-prefix, prereleases, and build metadata', () => {
    assert.equal(compareSemver('v1.2.0', '1.1.9'), 1);
    assert.equal(compareSemver('1.1.0', 'v1.1.0'), 0);
    assert.equal(compareSemver('0.0.1', '0.0.2'), -1);
    assert.equal(compareSemver('1.0.0-rc.1', '1.0.0'), -1);
    assert.equal(compareSemver('1.0.0', '1.0.0-rc.1'), 1);
    assert.equal(compareSemver('1.0.0-alpha.2', '1.0.0-alpha.10'), -1);
    assert.equal(compareSemver('1.0.0-alpha.1', '1.0.0-beta.1'), -1);
    assert.equal(compareSemver('v1.2.3+build.5', '1.2.3'), 0);
  });

  it('hides BarbelMods section completely when disabled and not installed on disk', () => {
    const disp = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: null,
        barbelModsLastUpdatedText: '—',
        barbelModsHasFiles: false,
        barbelModsRemoteVersion: '0.0.1',
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      false
    );
    assert.equal(disp.visible, false);
  });

  it('shows skipped+disabled status when BarbelMods is disabled while installed on disk', () => {
    const newerRemote = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: '0.0.1',
        barbelModsLastUpdatedText: '2026-12-19 18:45',
        barbelModsHasFiles: true,
        barbelModsRemoteVersion: '0.0.2',
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      false
    );
    assert.equal(newerRemote.visible, true);
    assert.equal(newerRemote.versionText, 'v0.0.1');
    assert.equal(newerRemote.lastUpdatedText, '2026-12-19 18:45');
    assert.equal(newerRemote.statusText, 'Pominięty · wyłączony');
    assert.equal(newerRemote.tone, 'warning');

    const sameRemote = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: '0.0.1',
        barbelModsLastUpdatedText: '2026-12-19 18:45',
        barbelModsHasFiles: true,
        barbelModsRemoteVersion: '0.0.1',
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      false
    );
    assert.equal(sameRemote.visible, true);
    assert.equal(sameRemote.statusText, 'Wyłączony · lokalne');
    assert.equal(sameRemote.tone, 'muted');
  });

  it('shows clean version+date with no status clutter when enabled & up-to-date, and flags errors/updates', () => {
    const upToDate = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: '0.0.1',
        barbelModsLastUpdatedText: '2026-12-19 20:10',
        barbelModsHasFiles: true,
        barbelModsRemoteVersion: '0.0.1',
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      true
    );
    assert.equal(upToDate.visible, true);
    assert.equal(upToDate.versionText, 'v0.0.1');
    assert.equal(upToDate.lastUpdatedText, '2026-12-19 20:10');
    assert.equal(upToDate.statusText, null);

    const errored = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: '0.0.1',
        barbelModsLastUpdatedText: '2026-12-19 20:10',
        barbelModsHasFiles: true,
        barbelModsRemoteVersion: null,
        barbelModsDeltaFilesCount: 0,
        barbelModsStaleCount: 0,
        barbelModsError: 'Timeout',
        isChecking: false,
      },
      true
    );
    assert.equal(errored.statusText, 'Pominięty (błąd)');
    assert.equal(errored.tone, 'danger');

    const missing = resolveBarbelModsDisplay(
      {
        barbelModsInstalledVersion: null,
        barbelModsLastUpdatedText: '—',
        barbelModsHasFiles: false,
        barbelModsRemoteVersion: '0.0.1',
        barbelModsDeltaFilesCount: 74,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      true
    );
    assert.equal(missing.visible, true);
    assert.equal(missing.versionText, 'brak');
    assert.equal(missing.statusText, 'Do pobrania');
  });

  it('hides BarbelMods display completely when base game is not installed yet', () => {
    const uninstalled = resolveBarbelModsDisplay(
      {
        hasClientFiles: false,
        barbelModsInstalledVersion: null,
        barbelModsLastUpdatedText: '—',
        barbelModsHasFiles: false,
        barbelModsRemoteVersion: '0.0.1',
        barbelModsDeltaFilesCount: 74,
        barbelModsStaleCount: 0,
        barbelModsError: null,
        isChecking: false,
      },
      true
    );
    assert.equal(uninstalled.visible, false);
  });

  it('resolves Launcher bottom-bar status: Aktualny, Pominięto, Zatrzymano, Pominięto i zatrzymano', () => {
    const ok = resolveLauncherStatusDisplay({
      autoCheckLauncherUpdates: true,
      currentVersion: '1.1.0',
      availableUpdateVersion: null,
      skippedLauncherVersion: null,
    });
    assert.equal(ok.kind, 'upToDate');
    assert.equal(ok.label, 'Aktualny');
    assert.equal(ok.showUpdateButton, false);

    const skipped = resolveLauncherStatusDisplay({
      autoCheckLauncherUpdates: true,
      currentVersion: '1.1.0',
      availableUpdateVersion: '1.2.0',
      skippedLauncherVersion: '1.2.0',
    });
    assert.equal(skipped.kind, 'skipped');
    assert.equal(skipped.label, 'Pominięto');
    assert.equal(skipped.showUpdateButton, true);

    const stopped = resolveLauncherStatusDisplay({
      autoCheckLauncherUpdates: false,
      currentVersion: '1.1.0',
      availableUpdateVersion: null,
      skippedLauncherVersion: null,
    });
    assert.equal(stopped.kind, 'stopped');
    assert.equal(stopped.label, 'Zatrzymano');
    assert.equal(stopped.showUpdateButton, false);

    const skippedStopped = resolveLauncherStatusDisplay({
      autoCheckLauncherUpdates: false,
      currentVersion: '1.1.0',
      availableUpdateVersion: null,
      skippedLauncherVersion: '1.2.0',
    });
    assert.equal(skippedStopped.kind, 'skippedAndStopped');
    assert.equal(skippedStopped.label, 'Pominięto i zatrzymano');
    assert.equal(skippedStopped.showUpdateButton, false);
  });
});

describe('Monotonic download progress guard', () => {
  it('suppresses backward percentage & byte regressions within the same active server download', () => {
    const p1 = {
      serverId: 'long' as const,
      isBusy: true,
      progressValue: 0.33,
      downloadedBytes: 33_000_000,
      totalBytes: 100_000_000,
      speedMBps: 25,
      label: 'Pobieranie...',
    };
    const regressed = mergeMonotonicProgress(p1, {
      ...p1,
      progressValue: 0.30,
      downloadedBytes: 30_000_000,
    });
    assert.equal(regressed.progressValue, 0.33);
    assert.equal(regressed.downloadedBytes, 33_000_000);

    const phaseHandoffZeroTotal = mergeMonotonicProgress(regressed, {
      ...regressed,
      progressValue: 0.35,
      downloadedBytes: 0,
      totalBytes: 0,
      label: 'Sprawdzanie BarbelMods...',
    });
    assert.equal(phaseHandoffZeroTotal.progressValue, 0.35);
    assert.equal(phaseHandoffZeroTotal.totalBytes, 100_000_000);
    assert.equal(phaseHandoffZeroTotal.downloadedBytes, 33_000_000);

    const finished = mergeMonotonicProgress(phaseHandoffZeroTotal, {
      serverId: 'long',
      isBusy: false,
      progressValue: 0,
      downloadedBytes: 0,
      totalBytes: 0,
      speedMBps: 0,
      label: '',
    });
    assert.equal(finished.isBusy, false);
    assert.equal(finished.progressValue, 0);
  });
});

describe('Ochrona plików użytkownika', () => {
  const customPath = 'mods/barbel_mods/barbel_wiki/custom/custom_manifest.lua';
  const entry: BarbelModsManifestEntry = {
    path: customPath,
    sha256: 'b'.repeat(64),
    size: 10,
    url: 'https://raw.githubusercontent.com/barbeldsgn/xxxOTS-Client-unofficial/v2/x.lua',
  };
  const local = new Map<string, LocalFileSnapshot>([
    [customPath, { sha256: 'a'.repeat(64), size: 12 }],
  ]);

  it('nie nadpisuje ani nie usuwa zmienionych plików z custom/', () => {
    assert.equal(computeBarbelModsDiff([entry], local).needed.length, 0);
    assert.equal(computeBarbelModsDiff([], local, [customPath]).stalePaths.length, 0);
  });

  it('pobiera brakujące i aktualizuje nietknięte pliki z custom/', () => {
    assert.equal(computeBarbelModsDiff([entry], new Map()).needed.length, 1);
    const hashes = { [customPath]: 'a'.repeat(64) };
    assert.equal(computeBarbelModsDiff([entry], local, [], hashes).needed.length, 1);
  });

  it('łączy zmiany z okna z regułami dopisanymi ręcznie w pliku', () => {
    const base = { doNotModify: ['config.otml', 'stara.lua'], doNotDelete: ['mods/**'] };
    const draft = { doNotModify: ['config.otml', 'z-okna.lua'], doNotDelete: ['mods/**'] };
    const disk = {
      doNotModify: ['config.otml', 'stara.lua', 'z-notatnika.lua'],
      doNotDelete: ['mods/**', 'moje/**'],
    };
    const merged = mergeProtectionRules(base, draft, disk);
    assert.deepEqual(merged.doNotModify, ['config.otml', 'z-notatnika.lua', 'z-okna.lua']);
    assert.deepEqual(merged.doNotDelete, ['mods/**', 'moje/**']);
  });
});
