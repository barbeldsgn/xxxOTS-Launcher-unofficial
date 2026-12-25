import {
  BARBEL_MODS_CHANGELOG_RAW_URL,
  BARBEL_MODS_CHANGELOG_WEB_URL,
  ChangelogSource,
  LAUNCHER_CHANGELOG_RAW_URL,
  LAUNCHER_CHANGELOG_WEB_URL,
} from '../types/launcher';

export type ChangelogInlineSpan =
  | { type: 'text'; value: string }
  | { type: 'bold'; value: string }
  | { type: 'code'; value: string };

export type ChangelogBlock =
  | { id: string; type: 'sectionHeading'; text: string }
  | { id: string; type: 'subHeading'; text: string }
  | { id: string; type: 'bullet'; spans: ChangelogInlineSpan[] }
  | { id: string; type: 'subBullet'; spans: ChangelogInlineSpan[] }
  | { id: string; type: 'paragraph'; spans: ChangelogInlineSpan[] }
  | { id: string; type: 'divider' };

export interface ChangelogSection {
  version: string;
  date: string | null;
  platformBadge: string | null;
  isMacOnly: boolean;
  isWindowsCompatible: boolean;
  blocks: ChangelogBlock[];
}

export interface ChangelogModalRequest {
  source: ChangelogSource;
  targetVersion: string | null;
  isUltraAccent: boolean;
}

export interface ChangelogSourceMeta {
  modalTitle: string;
  rawUrl: string;
  webUrl: string;
}

export function getChangelogSourceMeta(source: ChangelogSource): ChangelogSourceMeta {
  if (source === 'barbelMods') {
    return {
      modalTitle: 'Zmiany w BarbelMods',
      rawUrl: BARBEL_MODS_CHANGELOG_RAW_URL,
      webUrl: BARBEL_MODS_CHANGELOG_WEB_URL,
    };
  }
  return {
    modalTitle: 'Zmiany w launcherze',
    rawUrl: LAUNCHER_CHANGELOG_RAW_URL,
    webUrl: LAUNCHER_CHANGELOG_WEB_URL,
  };
}

// Session-scoped raw CHANGELOG.md cache (invalidated when user clicks Odśwież)
const rawChangelogCache = new Map<ChangelogSource, string>();

export function getCachedChangelogRaw(source: ChangelogSource): string | undefined {
  return rawChangelogCache.get(source);
}

export function setCachedChangelogRaw(source: ChangelogSource, raw: string): void {
  rawChangelogCache.set(source, raw);
}

export function invalidateChangelogCache(): void {
  rawChangelogCache.clear();
}

export function normalizeChangelogVersion(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim().replace(/^v/i, '');
  return trimmed.length > 0 ? trimmed : null;
}

// Porównanie semantyczne wersji (parytet z compareSemver w macOS)
export function compareSemver(lhs: string, rhs: string): number {
  const parse = (raw: string): { nums: number[]; prerelease: string | null } => {
    let s = raw.trim().replace(/^v/i, '');
    const plusIdx = s.indexOf('+');
    if (plusIdx !== -1) s = s.slice(0, plusIdx);

    let mainPart = s;
    let prerelease: string | null = null;
    const dashIdx = s.indexOf('-');
    if (dashIdx !== -1) {
      mainPart = s.slice(0, dashIdx);
      const p = s.slice(dashIdx + 1);
      prerelease = p.length > 0 ? p : null;
    }

    const nums = mainPart
      .split('.')
      .filter((seg) => seg.length > 0)
      .map((seg) => {
        const n = Number.parseInt(seg, 10);
        return Number.isNaN(n) ? 0 : n;
      });
    return { nums: nums.length > 0 ? nums : [0], prerelease };
  };

  const a = parse(lhs);
  const b = parse(rhs);
  const count = Math.max(a.nums.length, b.nums.length);
  for (let i = 0; i < count; i += 1) {
    const av = i < a.nums.length ? a.nums[i] : 0;
    const bv = i < b.nums.length ? b.nums[i] : 0;
    if (av !== bv) return av < bv ? -1 : 1;
  }

  if (a.prerelease === null && b.prerelease === null) return 0;
  if (a.prerelease !== null && b.prerelease === null) return -1;
  if (a.prerelease === null && b.prerelease !== null) return 1;

  const ap = a.prerelease!;
  const bp = b.prerelease!;
  if (ap === bp) return 0;

  const aParts = ap.split('.');
  const bParts = bp.split('.');
  const preCount = Math.max(aParts.length, bParts.length);
  for (let i = 0; i < preCount; i += 1) {
    if (i >= aParts.length) return -1;
    if (i >= bParts.length) return 1;
    const segA = aParts[i];
    const segB = bParts[i];
    if (segA === segB) continue;
    const aIsNum = /^\d+$/.test(segA);
    const bIsNum = /^\d+$/.test(segB);
    if (aIsNum && bIsNum) {
      const an = Number.parseInt(segA, 10);
      const bn = Number.parseInt(segB, 10);
      if (an !== bn) return an < bn ? -1 : 1;
    } else if (aIsNum) {
      return -1;
    } else if (bIsNum) {
      return 1;
    } else {
      return segA < segB ? -1 : 1;
    }
  }
  return 0;
}

const VERSION_HEADING_RE = /^##\s+.*?`?v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)`?/;
const DATE_RE = /\[(\d{4}-\d{2}-\d{2})\]/;

function extractPlatformMeta(headingLine: string): {
  platformBadge: string | null;
  isMacOnly: boolean;
  isWindowsCompatible: boolean;
} {
  const lower = headingLine.toLowerCase();
  const hasShared =
    headingLine.includes('🌐') ||
    (lower.includes('macos') && lower.includes('windows'));
  if (hasShared) {
    return {
      platformBadge: 'macOS & Windows',
      isMacOnly: false,
      isWindowsCompatible: true,
    };
  }
  const hasWin = headingLine.includes('🪟') || lower.includes('windows');
  if (hasWin) {
    return {
      platformBadge: 'Windows',
      isMacOnly: false,
      isWindowsCompatible: true,
    };
  }
  const hasMac = headingLine.includes('🍎') || lower.includes('macos');
  if (hasMac) {
    return {
      platformBadge: 'macOS',
      isMacOnly: true,
      isWindowsCompatible: false,
    };
  }
  return {
    platformBadge: null,
    isMacOnly: false,
    isWindowsCompatible: true,
  };
}

const HTML_ANCHOR_RE = /<a\s+[^>]*>.*?<\/a>/gi;
const MARKDOWN_LINK_RE = /\[([^\]]+)\]\((https?:\/\/[^)]+)\)/g;

function stripHtmlAnchors(line: string): string {
  return line.replace(HTML_ANCHOR_RE, '');
}

function isMacOnlySubsectionHeading(heading: string): boolean {
  const lower = heading.toLowerCase();
  const hasWin = heading.includes('🪟') || lower.includes('windows');
  const hasShared =
    heading.includes('🌐') || lower.includes('wspóln') || lower.includes('wspoln');
  if (hasWin || hasShared) {
    return false;
  }
  return heading.includes('🍎') || lower.includes('macos');
}

// Znajduje zamykające ** z pominięciem wnętrza fragmentów kodu `...` (chroni wzorce typu `mods/barbel_mods/**`)
function findClosingBoldIndex(text: string, contentStart: number): number {
  let j = contentStart;
  while (j < text.length) {
    if (text[j] === '`') {
      const codeEnd = text.indexOf('`', j + 1);
      if (codeEnd !== -1) {
        j = codeEnd + 1;
        continue;
      }
    }
    if (text[j] === '*' && text[j + 1] === '*') {
      return j;
    }
    j += 1;
  }
  return -1;
}

function stripBoldMarkers(input: string): string {
  let out = '';
  let i = 0;
  while (i < input.length) {
    if (input[i] === '`') {
      const codeEnd = input.indexOf('`', i + 1);
      if (codeEnd !== -1) {
        out += input.slice(i, codeEnd + 1);
        i = codeEnd + 1;
        continue;
      }
    }
    if (input[i] === '*' && input[i + 1] === '*') {
      const closeIdx = findClosingBoldIndex(input, i + 2);
      if (closeIdx > i + 2) {
        out += input.slice(i + 2, closeIdx);
        i = closeIdx + 2;
        continue;
      }
    }
    out += input[i];
    i += 1;
  }
  return out;
}

function cleanHeadingText(raw: string): string {
  const withoutLinks = raw.replace(MARKDOWN_LINK_RE, '$1');
  return stripBoldMarkers(withoutLinks)
    .replace(/`([^`]+)`/g, '$1')
    .trim();
}

function pushBoldWithNestedCode(spans: ChangelogInlineSpan[], inner: string): void {
  const codeRe = /`([^`]+)`/g;
  let last = 0;
  let m: RegExpExecArray | null;
  while ((m = codeRe.exec(inner)) !== null) {
    if (m.index > last) {
      spans.push({ type: 'bold', value: inner.slice(last, m.index) });
    }
    if (m[1]) {
      spans.push({ type: 'code', value: m[1] });
    }
    last = m.index + m[0].length;
  }
  if (last < inner.length) {
    spans.push({ type: 'bold', value: inner.slice(last) });
  }
}

export function parseInlineSpans(input: string): ChangelogInlineSpan[] {
  const text = input.replace(MARKDOWN_LINK_RE, '$1');
  const spans: ChangelogInlineSpan[] = [];
  let buffer = '';
  let i = 0;

  const flushBuffer = () => {
    if (buffer.length > 0) {
      spans.push({ type: 'text', value: buffer });
      buffer = '';
    }
  };

  while (i < text.length) {
    // Kod inline `...`
    if (text[i] === '`') {
      const closeIdx = text.indexOf('`', i + 1);
      if (closeIdx > i + 1) {
        flushBuffer();
        spans.push({ type: 'code', value: text.slice(i + 1, closeIdx) });
        i = closeIdx + 1;
        continue;
      }
    }

    // Pogrubienie **...** (obsługuje pojedyncze * oraz zagnieżdżony kod inline `...` z wzorcami glob)
    if (text[i] === '*' && text[i + 1] === '*') {
      const closeIdx = findClosingBoldIndex(text, i + 2);
      if (closeIdx > i + 2) {
        flushBuffer();
        pushBoldWithNestedCode(spans, text.slice(i + 2, closeIdx));
        i = closeIdx + 2;
        continue;
      }
    }

    buffer += text[i];
    i += 1;
  }

  flushBuffer();

  if (spans.length === 0) {
    spans.push({ type: 'text', value: text });
  }

  return spans;
}

function parseBodyBlocks(bodyLines: string[], filterMacSubsections: boolean): ChangelogBlock[] {
  const trimmedTail = [...bodyLines];
  while (trimmedTail.length > 0) {
    const tail = trimmedTail[trimmedTail.length - 1].trim();
    if (!tail || /^[-*_]{3,}$/.test(tail) || /^<a\s+id=/i.test(tail)) {
      trimmedTail.pop();
    } else {
      break;
    }
  }

  const blocks: ChangelogBlock[] = [];
  let idx = 0;
  let skippingOtherPlatform = false;

  for (const rawLine of trimmedTail) {
    const cleanedLine = stripHtmlAnchors(rawLine);
    const trimmed = cleanedLine.trim();
    if (!trimmed) continue;

    if (trimmed.startsWith('### ')) {
      const text = cleanHeadingText(trimmed.slice(4));
      if (filterMacSubsections && isMacOnlySubsectionHeading(text)) {
        skippingOtherPlatform = true;
        continue;
      }
      skippingOtherPlatform = false;
      if (text) {
        blocks.push({
          id: `blk-${idx++}`,
          type: 'sectionHeading',
          text,
        });
      }
      continue;
    }

    if (trimmed.startsWith('## ')) {
      const text = cleanHeadingText(trimmed.slice(3));
      if (filterMacSubsections && isMacOnlySubsectionHeading(text)) {
        skippingOtherPlatform = true;
        continue;
      }
      skippingOtherPlatform = false;
      if (text) {
        blocks.push({
          id: `blk-${idx++}`,
          type: 'sectionHeading',
          text,
        });
      }
      continue;
    }

    if (skippingOtherPlatform) {
      continue;
    }

    if (/^[-*_]{3,}$/.test(trimmed)) {
      if (blocks.length > 0 && blocks[blocks.length - 1].type !== 'divider') {
        blocks.push({ id: `blk-${idx++}`, type: 'divider' });
      }
      continue;
    }

    if (trimmed.startsWith('#### ')) {
      const text = cleanHeadingText(trimmed.slice(5));
      if (text) {
        blocks.push({
          id: `blk-${idx++}`,
          type: 'subHeading',
          text,
        });
      }
      continue;
    }

    let leadingSpaces = 0;
    for (const ch of cleanedLine) {
      if (ch === ' ') leadingSpaces += 1;
      else if (ch === '\t') leadingSpaces += 2;
      else break;
    }

    const bulletMatch = trimmed.match(/^[-*•]\s+(.*)$/);
    if (bulletMatch) {
      const content = bulletMatch[1].trim();
      if (!content) continue;
      blocks.push({
        id: `blk-${idx++}`,
        type: leadingSpaces >= 2 ? 'subBullet' : 'bullet',
        spans: parseInlineSpans(content),
      });
      continue;
    }

    const paraText = trimmed.startsWith('> ') ? trimmed.slice(2).trim() : trimmed;
    if (paraText) {
      blocks.push({
        id: `blk-${idx++}`,
        type: 'paragraph',
        spans: parseInlineSpans(paraText),
      });
    }
  }

  // Trim trailing dividers
  while (blocks.length > 0 && blocks[blocks.length - 1].type === 'divider') {
    blocks.pop();
  }

  return blocks;
}

export function parseChangelogSection(
  markdown: string,
  source: ChangelogSource,
  targetVersion?: string | null
): ChangelogSection | null {
  const lines = markdown.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');

  interface RawSection {
    heading: string;
    version: string;
    date: string | null;
    platformBadge: string | null;
    isMacOnly: boolean;
    isWindowsCompatible: boolean;
    bodyLines: string[];
  }

  const sections: RawSection[] = [];
  let current: RawSection | null = null;

  for (const line of lines) {
    const trimmed = line.trim();
    const versionMatch = trimmed.match(VERSION_HEADING_RE);
    if (versionMatch) {
      if (current) {
        sections.push(current);
      }
      const version = versionMatch[1];
      const dateMatch = trimmed.match(DATE_RE);
      const platform = extractPlatformMeta(trimmed);
      current = {
        heading: trimmed,
        version,
        date: dateMatch ? dateMatch[1] : null,
        platformBadge: platform.platformBadge,
        isMacOnly: platform.isMacOnly,
        isWindowsCompatible: platform.isWindowsCompatible,
        bodyLines: [],
      };
    } else if (current) {
      current.bodyLines.push(line);
    }
  }

  if (current) {
    sections.push(current);
  }

  if (sections.length === 0) {
    return null;
  }

  const normalizedTarget = normalizeChangelogVersion(targetVersion);
  let chosen: RawSection | undefined;

  if (normalizedTarget) {
    if (source === 'launcher') {
      chosen =
        sections.find(
          (s) => compareSemver(s.version, normalizedTarget) === 0 && s.isWindowsCompatible
        ) ?? sections.find((s) => compareSemver(s.version, normalizedTarget) === 0);
    } else {
      chosen = sections.find((s) => compareSemver(s.version, normalizedTarget) === 0);
    }
  }

  if (!chosen) {
    if (source === 'launcher') {
      chosen = sections.find((s) => s.isWindowsCompatible) ?? sections[0];
    } else {
      chosen = sections[0];
    }
  }

  const filterMacSubsections = source === 'launcher' && !chosen.isMacOnly;

  return {
    version: chosen.version,
    date: chosen.date,
    platformBadge: chosen.platformBadge,
    isMacOnly: chosen.isMacOnly,
    isWindowsCompatible: chosen.isWindowsCompatible,
    blocks: parseBodyBlocks(chosen.bodyLines, filterMacSubsections),
  };
}
