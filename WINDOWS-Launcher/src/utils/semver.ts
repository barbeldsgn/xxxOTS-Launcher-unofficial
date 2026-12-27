/**
 * SemVer comparison with full prerelease & build metadata support
 * (parity with Rust `self_update::compare_semver` and macOS launcher).
 */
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
