#!/usr/bin/env python3
import argparse
import os
import re
import subprocess
from pathlib import Path

REPO_URL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial"

# Obsługuje opcjonalną kotwicę HTML nad nagłówkiem oraz formaty:
# ## 🌐 macOS & Windows — `v1.2.0` [2026-12-24]
# ## 🍎 macOS — `v1.2.1` [2026-12-25]
# ## 🪟 Windows — `v1.2.1` [2026-12-25]
SECTION_RE = re.compile(
    r'^(?:<a\s+id="(?P<anchor>[^"]+)"\s*></a>\s*\n)?'
    r"##\s+(?P<icon>🌐|🍎|🪟)\s+(?P<label>macOS\s*&\s*Windows|macOS|Windows)"
    r"\s+[—–-]\s+`?v(?P<ver>\d+\.\d+\.\d+)`?(?:\s+\[(?P<date>[^\]]+)\])?\s*$",
    re.MULTILINE,
)


def parse_semver(v: str) -> tuple[int, int, int]:
    parts = v.split(".")
    return (int(parts[0]), int(parts[1]), int(parts[2]))


def github_anchor(heading_text: str) -> str:
    slug = heading_text.strip().lower()
    slug = re.sub(r"[^\w\s-]", "", slug, flags=re.UNICODE)
    slug = re.sub(r"\s+", "-", slug)
    return slug


def parse_sections(changelog_path: Path) -> list[dict]:
    if not changelog_path.is_file():
        return []
    text = changelog_path.read_text(encoding="utf-8")
    matches = list(SECTION_RE.finditer(text))
    sections = []
    for i, m in enumerate(matches):
        start = m.end()
        end = matches[i + 1].start() if i + 1 < len(matches) else len(text)
        body = text[start:end].strip()
        body = re.sub(r"\n+---\s*$", "", body).strip()

        icon = m.group("icon")
        label = m.group("label")
        ver = m.group("ver")
        date = m.group("date") or ""
        platforms = ["macos", "windows"] if icon == "🌐" else (["macos"] if icon == "🍎" else ["windows"])

        date_part = f" [{date}]" if date else ""
        heading_line = f"{icon} {label} — `v{ver}`{date_part}"
        anchor = m.group("anchor") or github_anchor(heading_line)

        sections.append({
            "platforms": platforms,
            "version": ver,
            "semver": parse_semver(ver),
            "date": date,
            "heading": heading_line,
            "anchor": anchor,
            "body": f"## {heading_line}\n\n{body}",
        })
    return sections


def get_git_tags() -> list[str]:
    try:
        out = subprocess.check_output(["git", "tag", "--list"], text=True)
        return [t.strip() for t in out.splitlines() if t.strip()]
    except Exception:
        return []


def existing_versions_for(all_tags: list[str], prefix: str) -> dict[tuple[int, int, int], str]:
    versions: dict[tuple[int, int, int], str] = {}
    for t in all_tags:
        m_leg = re.match(r"^v(\d+)\.(\d+)\.(\d+)$", t)
        if m_leg:
            versions[(int(m_leg.group(1)), int(m_leg.group(2)), int(m_leg.group(3)))] = t
    for t in all_tags:
        m_os = re.match(rf"^{re.escape(prefix)}-v(\d+)\.(\d+)\.(\d+)$", t)
        if m_os:
            versions[(int(m_os.group(1)), int(m_os.group(2)), int(m_os.group(3)))] = t
    return versions


def latest_for_os(sections: list[dict], os_key: str) -> dict | None:
    cands = [s for s in sections if os_key in s["platforms"]]
    if not cands:
        return None
    return max(cands, key=lambda s: s["semver"])


def write_summary(md: str) -> None:
    sf = os.environ.get("GITHUB_STEP_SUMMARY")
    if sf:
        with open(sf, "a", encoding="utf-8") as f:
            f.write(md.rstrip() + "\n\n")


def cmd_resolve(args: argparse.Namespace) -> None:
    sections = parse_sections(Path(args.changelog))
    all_tags = get_git_tags()

    def write_out(k: str, v: str) -> None:
        gh_out = os.environ.get("GITHUB_OUTPUT")
        if gh_out:
            with open(gh_out, "a", encoding="utf-8") as f:
                f.write(f"{k}={v}\n")
        else:
            print(f"{k}={v}")

    def check_os(os_key: str, os_label: str, prefix: str):
        latest = latest_for_os(sections, os_key)
        if not latest:
            return False, "", ""
        ver_str = latest["version"]
        ver_tuple = latest["semver"]
        tag = f"{prefix}-v{ver_str}"
        existing = existing_versions_for(all_tags, prefix)

        if ver_tuple in existing or tag in all_tags:
            msg = f"[{os_label}] Wersja v{ver_str} już istnieje ({existing.get(ver_tuple, tag)}) — pomijam build."
            print(f"::notice::{msg}")
            return False, "", ""

        max_existing = max(existing) if existing else None
        if max_existing is not None and ver_tuple < max_existing:
            msg = f"[{os_label}] v{ver_str} jest starsze niż {existing[max_existing]} — pomijam build."
            print(f"::warning::{msg}")
            return False, "", ""

        write_summary(f"### 🚀 Zaplanowano build & Release {os_label}: `{tag}`")
        print(f"[{os_label}] Wykryto nową wersję -> {tag}")
        return True, ver_str, tag

    b_mac, v_mac, t_mac = check_os("macos", "macOS", "macos")
    b_win, v_win, t_win = check_os("windows", "Windows", "win")

    write_out("build_macos", "true" if b_mac else "false")
    write_out("macos_version", v_mac)
    write_out("macos_tag", t_mac)
    write_out("build_windows", "true" if b_win else "false")
    write_out("win_version", v_win)
    write_out("win_tag", t_win)

    if not b_mac and not b_win:
        write_summary("### ⏭️ Brak nowych wersji do wydania\n\nNajnowsze wersje z `CHANGELOG.md` mają już istniejące tagi w Git.")


def cmd_extract(args: argparse.Namespace) -> None:
    sections = parse_sections(Path(args.changelog))
    ver_clean = args.version.lstrip("v")
    target = next(
        (s for s in sections if args.os in s["platforms"] and s["version"] == ver_clean),
        None,
    )
    if not target:
        raise SystemExit(f"Brak sekcji dla {args.os} v{ver_clean} w {args.changelog}")
    Path(args.out).write_text(target["body"] + "\n", encoding="utf-8")
    print(f"[changelog_tool] Wyodrębniono {args.os} v{ver_clean} -> {args.out}")


def resolve_release_url(all_tags: list[str], prefix: str, ver_str: str) -> str:
    prefixed = f"{prefix}-v{ver_str}"
    legacy = f"v{ver_str}"
    if prefixed in all_tags:
        return f"{REPO_URL}/releases/tag/{prefixed}"
    if legacy in all_tags:
        return f"{REPO_URL}/releases/tag/{legacy}"
    return f"{REPO_URL}/releases/tag/{prefixed}"


def cmd_update_readme(args: argparse.Namespace) -> None:
    readme_path = Path(args.readme)
    if not readme_path.is_file():
        return

    sections = parse_sections(Path(args.changelog))
    mac = latest_for_os(sections, "macos")
    win = latest_for_os(sections, "windows")
    all_tags = get_git_tags()

    original = readme_path.read_text(encoding="utf-8")
    text = original

    # Górny pasek skrótów -> jeden link do CHANGELOG.md
    text = re.sub(
        r"\[📋\s*Pełny Changelog macOS\]\([^)]+\)\s*&nbsp;·&nbsp;\s*\[📋\s*Pełny Changelog Windows\]\([^)]+\)",
        "[📋 Pełny Changelog](CHANGELOG.md)",
        text,
    )

    if mac:
        mv = f"v{mac['version']}"
        m_url = resolve_release_url(all_tags, "macos", mac["version"])
        m_ch = f"CHANGELOG.md#{mac['anchor']}"
        text = re.sub(
            r"(\[!\[macOS Wersja\]\(https://img\.shields\.io/badge/macOS-)v\d+\.\d+\.\d+([^)]*\)\]\()[^)]+(\))",
            rf"\g<1>{mv}\g<2>{m_url}\g<3>",
            text,
        )
        text = re.sub(r"(\[!\[macOS Release\]\([^)]*\)\]\()[^)]+(\))", rf"\g<1>{m_url}\g<2>", text)
        text = re.sub(
            r"(\[!\[macOS Changelog\]\(https://img\.shields\.io/badge/macOS%20Changelog-)v\d+\.\d+\.\d+([^)]*\)\]\()[^)]+(\))",
            rf"\g<1>{mv}\g<2>{m_ch}\g<3>",
            text,
        )
        text = re.sub(r"(\|\s*\*\*macOS\*\*\s*\|\s*`)v\d+\.\d+\.\d+(`\s*\|)", rf"\g<1>{mv}\g<2>", text)

    if win:
        wv = f"v{win['version']}"
        w_url = resolve_release_url(all_tags, "win", win["version"])
        w_ch = f"CHANGELOG.md#{win['anchor']}"
        text = re.sub(
            r"(\[!\[Windows Wersja\]\(https://img\.shields\.io/badge/Windows-)v\d+\.\d+\.\d+([^)]*\)\]\()[^)]+(\))",
            rf"\g<1>{wv}\g<2>{w_url}\g<3>",
            text,
        )
        text = re.sub(r"(\[!\[Windows Release\]\([^)]*\)\]\()[^)]+(\))", rf"\g<1>{w_url}\g<2>", text)
        text = re.sub(
            r"(\[!\[Windows Changelog\]\(https://img\.shields\.io/badge/Windows%20Changelog-)v\d+\.\d+\.\d+([^)]*\)\]\()[^)]+(\))",
            rf"\g<1>{wv}\g<2>{w_ch}\g<3>",
            text,
        )
        text = re.sub(r"(\|\s*\*\*Windows\*\*\s*\|\s*`)v\d+\.\d+\.\d+(`\s*\|)", rf"\g<1>{wv}\g<2>", text)

    # Dolna tabela dokumentacji -> jeden zbiorczy wiersz CHANGELOG.md
    parts = []
    if mac:
        parts.append(f"macOS (**`v{mac['version']}`**)")
    if win:
        parts.append(f"Windows (**`v{win['version']}`**)")
    if parts:
        new_row = f"| 📋 **[`CHANGELOG.md`](CHANGELOG.md)** | Pełna historia zmian — {', '.join(parts)} |"
        text = re.sub(
            r"^\| 📋 \*\*\[`CHANGELOG[^\n]*\|(?:\n\| 📋 \*\*\[`CHANGELOG[^\n]*\|)?",
            new_row,
            text,
            flags=re.MULTILINE,
        )

    if text != original:
        readme_path.write_text(text, encoding="utf-8")
        print(f"[changelog_tool] Zaktualizowano {readme_path}.")
    else:
        print(f"[changelog_tool] {readme_path} jest już aktualny.")


def main() -> None:
    p = argparse.ArgumentParser(description="Parser pojedynczego CHANGELOG.md dla XXXOTS Launcher")
    sub = p.add_subparsers(dest="cmd", required=True)

    p_res = sub.add_parser("resolve")
    p_res.add_argument("--changelog", default="CHANGELOG.md")
    p_res.set_defaults(func=cmd_resolve)

    p_ext = sub.add_parser("extract")
    p_ext.add_argument("--changelog", default="CHANGELOG.md")
    p_ext.add_argument("--os", choices=["macos", "windows"], required=True)
    p_ext.add_argument("--version", required=True)
    p_ext.add_argument("--out", required=True)
    p_ext.set_defaults(func=cmd_extract)

    p_rm = sub.add_parser("update-readme")
    p_rm.add_argument("--changelog", default="CHANGELOG.md")
    p_rm.add_argument("--readme", default="README.md")
    p_rm.set_defaults(func=cmd_update_readme)

    args = p.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
