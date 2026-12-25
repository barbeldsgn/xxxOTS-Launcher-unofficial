#!/usr/bin/env python3
import argparse
import os
import re
import subprocess
from pathlib import Path

REPO_URL = "https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial"
RELEASE_NAME_PREFIX = "xxxOTS-Launcher-unofficial"

# Obsługuje opcjonalną kotwicę HTML nad nagłówkiem oraz formaty:
# ## 🌐 macOS & Windows — `v1.2.1` [2026-12-25]
# ## 🍎 macOS — `v1.2.2` [2026-12-26]
# ## 🪟 Windows — `v1.2.2` [2026-12-26]
SECTION_RE = re.compile(
    r'^(?:<a\s+id="(?P<anchor>[^"]+)"\s*></a>\s*\n)?'
    r"##\s+(?P<icon>🌐|🍎|🪟)\s+(?P<label>macOS\s*&\s*Windows|macOS|Windows)"
    r"\s+[—–-]\s+`?v(?P<ver>\d+\.\d+\.\d+)`?(?:\s+\[(?P<date>[^\]]+)\])?\s*$",
    re.MULTILINE,
)

# Podsekcja natywnego silnika macOS game.app wewnątrz nagłówka ## wersji launchera:
# ### 🧩 Tylko macOS — `game.app` (custom OTClient) <a id="v1-2-1-game-app"></a>
GAME_APP_SUBSECTION_RE = re.compile(
    r'^###\s+(?:[^\n]*?(?:🧩|game\.app|custom\s+otclient)[^\n]*?)'
    r'(?:\s*<a\s+id="(?P<anchor>[^"]+)"\s*></a>)?\s*$',
    re.MULTILINE | re.IGNORECASE,
)
ANY_H3_RE = re.compile(r"^###\s+", re.MULTILINE)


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


def parse_game_app_sections(changelog_path: Path) -> list[dict]:
    """Zwraca listę sekcji wersji launchera zawierających podsekcję game.app."""
    sections = parse_sections(changelog_path)
    game_sections: list[dict] = []
    for s in sections:
        if "macos" not in s["platforms"]:
            continue
        body = s["body"]
        m = GAME_APP_SUBSECTION_RE.search(body)
        if not m:
            continue
        sub_start = m.end()
        next_h3 = ANY_H3_RE.search(body, sub_start)
        sub_end = next_h3.start() if next_h3 else len(body)
        sub_body = body[sub_start:sub_end].strip()
        sub_body = re.sub(r"\n+---\s*$", "", sub_body).strip()
        sub_anchor = m.group("anchor") or s["anchor"]
        game_sections.append({
            "version": s["version"],
            "semver": s["semver"],
            "date": s["date"],
            "anchor": sub_anchor,
            "body": sub_body,
        })
    return game_sections


def latest_game_app(changelog_path: Path) -> dict | None:
    game_sections = parse_game_app_sections(changelog_path)
    if not game_sections:
        return None
    return max(game_sections, key=lambda s: s["semver"])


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
            return False, ""
        ver_str = latest["version"]
        ver_tuple = latest["semver"]
        existing = existing_versions_for(all_tags, prefix)

        if ver_tuple in existing or f"v{ver_str}" in all_tags or f"{prefix}-v{ver_str}" in all_tags:
            msg = f"[{os_label}] Wersja v{ver_str} już istnieje ({existing.get(ver_tuple, f'v{ver_str}')}) — pomijam build."
            print(f"::notice::{msg}")
            return False, ""

        max_existing = max(existing) if existing else None
        if max_existing is not None and ver_tuple < max_existing:
            msg = f"[{os_label}] v{ver_str} jest starsze niż {existing[max_existing]} — pomijam build."
            print(f"::warning::{msg}")
            return False, ""

        print(f"[{os_label}] Wykryto nową wersję -> v{ver_str}")
        return True, ver_str

    b_mac, v_mac = check_os("macos", "macOS", "macos")
    b_win, v_win = check_os("windows", "Windows", "win")

    planned_versions = [v for b, v in ((b_mac, v_mac), (b_win, v_win)) if b and v]
    release_version = max(planned_versions, key=parse_semver) if planned_versions else ""
    release_tag = f"v{release_version}" if release_version else ""
    release_name = f"{RELEASE_NAME_PREFIX}-v{release_version}" if release_version else ""

    if release_tag and release_tag in all_tags:
        print(f"::warning::Tag {release_tag} już istnieje w Git — pomijam publikację.")
        b_mac, v_mac = False, ""
        b_win, v_win = False, ""
        release_version, release_tag, release_name = "", "", ""

    write_out("build_macos", "true" if b_mac else "false")
    write_out("macos_version", v_mac)
    write_out("build_windows", "true" if b_win else "false")
    write_out("win_version", v_win)
    write_out("release_version", release_version)
    write_out("release_tag", release_tag)
    write_out("release_name", release_name)

    if release_tag:
        targets = []
        if b_mac:
            targets.append(f"macOS (`v{v_mac}`)")
        if b_win:
            targets.append(f"Windows (`v{v_win}`)")
        write_summary(
            f"### 🚀 Zaplanowano wspólny Release: `{release_name}` (tag `{release_tag}`)\n\n"
            f"- Budowane platformy: {', '.join(targets)}"
        )
    else:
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


def cmd_extract_release(args: argparse.Namespace) -> None:
    sections = parse_sections(Path(args.changelog))
    ver_clean = args.version.lstrip("v")
    matched = [s for s in sections if s["version"] == ver_clean]
    if not matched:
        raise SystemExit(f"Brak sekcji dla wersji v{ver_clean} w {args.changelog}")
    combined = "\n\n---\n\n".join(s["body"] for s in matched) + "\n"
    Path(args.out).write_text(combined, encoding="utf-8")
    print(f"[changelog_tool] Wyodrębniono wspólne notatki v{ver_clean} ({len(matched)} sekcji) -> {args.out}")


def cmd_resolve_game_app(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    latest = latest_game_app(changelog_path)
    if not latest:
        # Fallback do najnowszej sekcji macOS/wspólnej, jeśli brak podsekcji game.app
        mac_latest = latest_for_os(parse_sections(changelog_path), "macos")
        if not mac_latest:
            raise SystemExit(f"Brak sekcji game.app ani macOS w {args.changelog}")
        latest = {
            "version": mac_latest["version"],
            "date": mac_latest["date"],
            "anchor": mac_latest["anchor"],
        }

    def write_out(k: str, v: str) -> None:
        gh_out = os.environ.get("GITHUB_OUTPUT")
        if gh_out:
            with open(gh_out, "a", encoding="utf-8") as f:
                f.write(f"{k}={v}\n")
        else:
            print(f"{k}={v}")

    write_out("game_app_version", latest["version"])
    write_out("game_app_date", latest["date"])
    write_out("game_app_anchor", latest["anchor"])


def cmd_extract_game_app(args: argparse.Namespace) -> None:
    game_sections = parse_game_app_sections(Path(args.changelog))
    if not game_sections:
        raise SystemExit(f"Brak podsekcji game.app w {args.changelog}")
    selected = None
    if args.version:
        ver_clean = args.version.lstrip("vV")
        selected = next((s for s in game_sections if s["version"] == ver_clean), None)
    if selected is None:
        selected = max(game_sections, key=lambda s: s["semver"])
    Path(args.out).write_text(selected["body"] + "\n", encoding="utf-8")
    print(f"[changelog_tool] Wyodrębniono game.app v{selected['version']} -> {args.out}")


def resolve_release_url(all_tags: list[str], prefix: str, ver_str: str) -> str:
    unified = f"v{ver_str}"
    legacy = f"{prefix}-v{ver_str}"
    if unified in all_tags:
        return f"{REPO_URL}/releases/tag/{unified}"
    if legacy in all_tags:
        return f"{REPO_URL}/releases/tag/{legacy}"
    return f"{REPO_URL}/releases/tag/{unified}"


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

    latest_rel = max([s for s in (mac, win) if s], key=lambda s: s["semver"], default=None)
    if latest_rel:
        rv = f"v{latest_rel['version']}"
        r_url = resolve_release_url(all_tags, "macos" if latest_rel is mac else "win", latest_rel["version"])
        text = re.sub(
            r"(\[!\[Release\]\(https://img\.shields\.io/badge/Release%20)v\d+\.\d+\.\d+([^)]*\)\]\()[^)]+(\))",
            rf"\g<1>{rv}\g<2>{r_url}\g<3>",
            text,
        )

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

    p_ext_rel = sub.add_parser("extract-release")
    p_ext_rel.add_argument("--changelog", default="CHANGELOG.md")
    p_ext_rel.add_argument("--version", required=True)
    p_ext_rel.add_argument("--out", required=True)
    p_ext_rel.set_defaults(func=cmd_extract_release)

    p_res_ga = sub.add_parser("resolve-game-app")
    p_res_ga.add_argument("--changelog", default="CHANGELOG.md")
    p_res_ga.set_defaults(func=cmd_resolve_game_app)

    p_ext_ga = sub.add_parser("extract-game-app")
    p_ext_ga.add_argument("--changelog", default="CHANGELOG.md")
    p_ext_ga.add_argument("--version", default="")
    p_ext_ga.add_argument("--out", required=True)
    p_ext_ga.set_defaults(func=cmd_extract_game_app)

    p_rm = sub.add_parser("update-readme")
    p_rm.add_argument("--changelog", default="CHANGELOG.md")
    p_rm.add_argument("--readme", default="README.md")
    p_rm.set_defaults(func=cmd_update_readme)

    args = p.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
