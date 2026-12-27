import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import {
  compareSemver,
  getCachedChangelogRaw,
  invalidateChangelogCache,
  normalizeChangelogVersion,
  parseChangelogSection,
  parseInlineSpans,
  setCachedChangelogRaw,
} from './changelogParser';

const SAMPLE_LAUNCHER_CHANGELOG = `# Changelog — XXXOTS Launcher

<a id="v1-2-1"></a>
## 🌐 macOS & Windows — \`v1.2.1\` [2026-12-25]

### 🌐 Wspólne zmiany (macOS & Windows)
- **Wbudowany podgląd zmian** z użyciem \`ChangelogModal\` i linku [GitHub](https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial).
  - Obsługa skrótu \`ESC\` i zamykania po kliknięciu w tło.
> Notatka testowa bez znacznika cytatu.

### 🍎 Tylko macOS
- Podmiana silnika \`game.app\` z kanału \`game-release\`.
- Przypomnienie o uprawnieniach Dostępności.

### 🪟 Tylko Windows
- Komenda Tauri \`fetch_changelog\` z limitem 512 KB.

---

<a id="v1-2-0"></a>
## 🍎 Tylko macOS — \`v1.2.0\` [2026-12-20]

### 🍎 Tylko macOS
- Poprawka tylko dla macOS.

---

<a id="v1-1-9"></a>
## 🪟 Tylko Windows — \`v1.1.9\` [2026-12-18]

- Starsza poprawka Windows.
`;

const SAMPLE_BARBEL_MODS_CHANGELOG = `# BarbelMods Changelog

## \`v0.0.2\` [2026-12-24]

## ✨ Nowości
- Dodano moduł **Loot Helper** w \`mods/barbel_mods/loot.lua\`.
- Poprawiono wykrywanie [Wiki](https://xxxots.pl/wiki).

## 🐛 Poprawki
- Naprawiono zawieszanie minimapy.

---

## \`v0.0.1\` [2026-12-21]

- Pierwsze wydanie BarbelMods.
`;

test('launcher changelog selects Windows-compatible version and filters out macOS-only subsection', () => {
  const section = parseChangelogSection(SAMPLE_LAUNCHER_CHANGELOG, 'launcher', 'v1.2.1');
  assert.ok(section);
  assert.equal(section.version, '1.2.1');
  assert.equal(section.date, '2026-12-25');
  assert.equal(section.platformBadge, 'macOS & Windows');
  assert.equal(section.isWindowsCompatible, true);

  const headings = section.blocks
    .filter((b): b is Extract<typeof b, { type: 'sectionHeading' }> => b.type === 'sectionHeading')
    .map((b) => b.text);
  assert.deepEqual(headings, [
    '🌐 Wspólne zmiany (macOS & Windows)',
    '🪟 Tylko Windows',
  ]);

  const serialized = JSON.stringify(section.blocks);
  assert.equal(serialized.includes('game.app'), false, 'macOS-only subsection must be excluded on Windows');
  assert.equal(serialized.includes('Dostępności'), false);
  assert.equal(serialized.includes('<a id='), false, 'HTML anchors must be stripped');
  assert.equal(serialized.includes('https://github.com'), false, 'markdown link URL must be stripped');
  assert.equal(serialized.includes('fetch_changelog'), true, 'Windows-only subsection must be kept');

  const paragraph = section.blocks.find((b) => b.type === 'paragraph');
  assert.ok(paragraph && paragraph.type === 'paragraph');
  assert.equal(paragraph.spans[0]?.value, 'Notatka testowa bez znacznika cytatu.');
});

test('launcher changelog skips macOS-only latest release when no target version is given', () => {
  const macLatestFirst = `## 🍎 Tylko macOS — \`v1.3.0\` [2026-12-26]
- Tylko macOS build.

## 🪟 Tylko Windows — \`v1.2.9\` [2026-12-25]
- Wydanie Windows.
`;
  const section = parseChangelogSection(macLatestFirst, 'launcher', null);
  assert.ok(section);
  assert.equal(section.version, '1.2.9');
  assert.equal(section.platformBadge, 'Windows');
});

test('BarbelMods changelog keeps internal ## emoji headings inside the selected version body', () => {
  const section = parseChangelogSection(SAMPLE_BARBEL_MODS_CHANGELOG, 'barbelMods', '0.0.2');
  assert.ok(section);
  assert.equal(section.version, '0.0.2');
  assert.equal(section.date, '2026-12-24');

  const headings = section.blocks
    .filter((b): b is Extract<typeof b, { type: 'sectionHeading' }> => b.type === 'sectionHeading')
    .map((b) => b.text);
  assert.deepEqual(headings, ['✨ Nowości', '🐛 Poprawki']);

  const serialized = JSON.stringify(section.blocks);
  assert.equal(serialized.includes('Pierwsze wydanie BarbelMods'), false);
  assert.equal(serialized.includes('Loot Helper'), true);
  assert.equal(serialized.includes('https://xxxots.pl/wiki'), false);
});

test('unknown target version falls back to latest compatible release', () => {
  const section = parseChangelogSection(SAMPLE_BARBEL_MODS_CHANGELOG, 'barbelMods', 'v9.9.9');
  assert.ok(section);
  assert.equal(section.version, '0.0.2');
});

test('parseInlineSpans parses bold, nested inline code inside bold, and strips markdown links cleanly', () => {
  const spans = parseInlineSpans(
    'Nowy **klient `v1.2.1`** z `SHA-256` zobacz [opis](https://example.com/docs).'
  );
  assert.deepEqual(spans, [
    { type: 'text', value: 'Nowy ' },
    { type: 'bold', value: 'klient ' },
    { type: 'code', value: 'v1.2.1' },
    { type: 'text', value: ' z ' },
    { type: 'code', value: 'SHA-256' },
    { type: 'text', value: ' zobacz opis.' },
  ]);

  const withBacktickHeading = `## \`v0.0.1\` [2026-12-23]
### 📚 Biblioteka \`BarbelWiki\` (Lua)
- Element.
`;
  const parsed = parseChangelogSection(withBacktickHeading, 'barbelMods', '0.0.1');
  assert.ok(parsed);
  assert.equal(parsed.blocks[0]?.type, 'sectionHeading');
  if (parsed.blocks[0]?.type === 'sectionHeading') {
    assert.equal(parsed.blocks[0].text, '📚 Biblioteka BarbelWiki (Lua)');
  }
});

test('normalizeChangelogVersion and session cache invalidation work cleanly', () => {
  assert.equal(normalizeChangelogVersion(' v1.2.3 '), '1.2.3');
  assert.equal(normalizeChangelogVersion('V0.0.1'), '0.0.1');
  assert.equal(normalizeChangelogVersion('   '), null);

  invalidateChangelogCache();
  assert.equal(getCachedChangelogRaw('launcher'), undefined);

  setCachedChangelogRaw('launcher', '# test');
  setCachedChangelogRaw('barbelMods', '# bm');
  assert.equal(getCachedChangelogRaw('launcher'), '# test');
  assert.equal(getCachedChangelogRaw('barbelMods'), '# bm');

  invalidateChangelogCache();
  assert.equal(getCachedChangelogRaw('launcher'), undefined);
  assert.equal(getCachedChangelogRaw('barbelMods'), undefined);
});

test('parseInlineSpans handles bold text containing single * and inline code with ** glob patterns', () => {
  assert.deepEqual(
    parseInlineSpans('Kliknij (**`Chroń *.exe`**) oraz **`mods/barbel_mods/**`** w ustawieniach.'),
    [
      { type: 'text', value: 'Kliknij (' },
      { type: 'code', value: 'Chroń *.exe' },
      { type: 'text', value: ') oraz ' },
      { type: 'code', value: 'mods/barbel_mods/**' },
      { type: 'text', value: ' w ustawieniach.' },
    ]
  );

  assert.deepEqual(parseInlineSpans('Reguła **Chroń *.exe** chroni plik przed nadpisaniem.'), [
    { type: 'text', value: 'Reguła ' },
    { type: 'bold', value: 'Chroń *.exe' },
    { type: 'text', value: ' chroni plik przed nadpisaniem.' },
  ]);

  const headingWithGlob = `## \`v1.1.0\` [2026-12-21]
### 🔒 Reguła **\`Chroń *.exe\`** i **\`mods/barbel_mods/**\`**
- Element.
`;
  const parsed = parseChangelogSection(headingWithGlob, 'launcher', '1.1.0');
  assert.ok(parsed);
  assert.equal(parsed.blocks[0]?.type, 'sectionHeading');
  if (parsed.blocks[0]?.type === 'sectionHeading') {
    assert.equal(parsed.blocks[0].text, '🔒 Reguła Chroń *.exe i mods/barbel_mods/**');
  }
});

test('compareSemver matches semantic versions with omitted trailing zeros (parity with macOS)', () => {
  assert.equal(compareSemver('1.2.0', '1.2'), 0);
  assert.equal(compareSemver('v1.2.0', '1.2.0'), 0);
  assert.equal(compareSemver('1.2.0-rc.1', '1.2.0') < 0, true);
  assert.equal(compareSemver('1.2.1', '1.2.0') > 0, true);

  const section = parseChangelogSection(SAMPLE_LAUNCHER_CHANGELOG, 'launcher', '1.2');
  assert.ok(section);
  assert.equal(section.version, '1.2.0');
});

test('parses real repository CHANGELOG.md without leaking raw ** markers into text/bold spans', () => {
  const realChangelogPath = path.resolve(import.meta.dirname, '../../../CHANGELOG.md');
  const raw = fs.readFileSync(realChangelogPath, 'utf-8');

  for (const ver of ['1.2.6', '1.2.4', '1.2.3', '1.2.2', '1.2.1', '1.2.0', '1.1.0']) {
    const section = parseChangelogSection(raw, 'launcher', ver);
    assert.ok(section, `expected section v${ver} to parse`);
    assert.equal(section.version, ver);
    assert.ok(section.blocks.length > 0);

    for (const block of section.blocks) {
      if (block.type === 'bullet' || block.type === 'subBullet' || block.type === 'paragraph') {
        for (const span of block.spans) {
          if (span.type !== 'code') {
            assert.equal(
              span.value.includes('**'),
              false,
              `unexpected raw ** in v${ver} span (${span.type}): ${span.value}`
            );
          }
        }
      }
    }
  }
});
