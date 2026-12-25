#!/usr/bin/env python3
"""GitHub Actions Admin EXE Change Radar for XXXOTS Long & ULTRA.

Stdlib-only analyzer that:
- Reads only the `otclient` section of Naroxx Long & ULTRA `config/launcher.json`
  and verifies `files.gz` SHA-256 + strict `otclient.executable` filtering.
- Downloads only the `.exe` byte range via HTTP Range (with full-ZIP fallback)
  when SHA-256 changes, verifies exact SHA-256, and extracts NUL-delimited
  C++ / Lua / protocol identifiers while stripping third-party library noise.
- Computes per-server symbol diffs, prevents 🔴 -> 🟡 priority downgrade on open
  alerts, maintains cumulative unresolved symbols, isolates partial server
  failures, and writes artifacts (report.md, report.json, ghidra_targets.txt)
  without ever storing the `.exe` binary in artifacts.
"""

from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import json
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
import zlib
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

USER_AGENT = "XXXOTS-EXE-Radar/1.0 (+https://github.com/barbeldsgn/xxxOTS-Launcher-unofficial)"
STATE_SCHEMA_VERSION = 1
ALERT_META_SCHEMA_VERSION = 1

STATE_BEGIN_MARKER = "<!-- EXE_RADAR_STATE_BEGIN -->"
STATE_END_MARKER = "<!-- EXE_RADAR_STATE_END -->"
ALERT_META_BEGIN_MARKER = "<!-- EXE_RADAR_ALERT_META_BEGIN -->"
ALERT_META_END_MARKER = "<!-- EXE_RADAR_ALERT_META_END -->"

MAX_INLINE_SYMBOLS_PER_GROUP = 60

DEFAULT_SERVERS: list[dict[str, str]] = [
    {
        "id": "long",
        "label": "XXXOTS Long",
        "launcher_json_url": "https://raw.githubusercontent.com/Naroxx/xxxots/main/config/launcher.json",
    },
    {
        "id": "ultra",
        "label": "XXXOTS ULTRA",
        "launcher_json_url": "https://raw.githubusercontent.com/Naroxx/xxxotsultra/main/config/launcher.json",
    },
]

# NUL-delimited C++ identifier literals from .rdata (lookahead avoids skipping adjacent strings)
NUL_IDENT_RE = re.compile(rb"(?:^|\x00)([A-Za-z_][A-Za-z0-9_]{4,80})(?=\x00)")

# Positive whitelist for OTClient Lua / protocol / game API identifiers
OTCLIENT_SYMBOL_RE = re.compile(
    r"^(?:"
    r"g_[a-z][A-Za-z0-9_]{1,40}"
    r"|(?:send|parse|on|request|open|close|get|set|is|has|can|buy|sell|use|toggle|enable|disable|add|remove|clear|update|refresh|reset|create|destroy|register|bind|call|process)[A-Z][A-Za-z0-9]{2,55}"
    r"|[a-z][a-zA-Z0-9]{2,35}(?:Action|Request|Response|Collect|Upgrade|Data|Info|Offer|History|Wall|Chest|Tracker|Wheel|Forge|Stash|Prey|Hunting|Bounty|Soulseal|Protocol|Opcode|Geometry|Rect)"
    r")$"
)

# Negative denylist for known third-party / OS / crypto / graphics noise
NOISE_SYMBOL_RE = re.compile(
    r"(?i)(?:"
    r"^(?:gl|wgl|egl|vk|al|alc|ft|hb|ssl|tls|ossl|evp|asn1|x509|bio|pkey|pkcs|ecdsa|hmac|sha|md5|rsa|dsa|dh|bn|ocsp|cms|ct_|dtls|srtp|quic|curl|nghttp|zlib|png|jpeg|webp|ogg|vorbis|opus|physfs|imgui|sentry|boost|asio|abseil|absl|protobuf|icu|pcre|lzma|zstd|brotli|sqlite|spdlog|fmt|sol_|lua_|luajit|win32|nt|rtl|dbg|msvc|ucrt|vcruntime)"
    r"|(?:OpenGL|Vulkan|DirectX|Direct3D|D3D|DXGI|Win32|Windows|OpenSSL|BoringSSL|LibCurl|Certificate|Cipher|X509|ASN1|PKCS|TLS|SSL|Schannel|WGL|EGL|ALUT|Vorbis|Freetype|HarfBuzz)"
    r")"
)

# Categorization patterns for Ghidra workflow
PROTOCOL_CAT_RE = re.compile(r"^(?:send|parse|process)[A-Z]|(?:Protocol|Opcode)", re.IGNORECASE)
LUA_CAT_RE = re.compile(
    r"^(?:g_[a-z]|on[A-Z])|(?:Action|Request|Response|Collect|Upgrade|Data)$"
)


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def parse_iso_timestamp(ts: str | None) -> float:
    if not ts or not isinstance(ts, str):
        return 0.0
    try:
        cleaned = ts.strip()
        if cleaned.endswith("Z"):
            cleaned = cleaned[:-1] + "+00:00"
        return datetime.fromisoformat(cleaned).timestamp()
    except ValueError:
        return 0.0


def format_mb(num_bytes: int | None) -> str:
    if num_bytes is None:
        return "—"
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def format_size_delta(prev_size: int | None, new_size: int | None) -> str:
    if prev_size is None or new_size is None:
        return "—"
    delta = new_size - prev_size
    if delta == 0:
        return "0 B"
    sign = "+" if delta > 0 else "-"
    abs_d = abs(delta)
    if abs_d >= 1024 * 1024:
        return f"{sign}{abs_d / (1024 * 1024):.2f} MB"
    if abs_d >= 1024:
        return f"{sign}{abs_d / 1024:.1f} KB"
    return f"{sign}{abs_d} B"


def short_sha(sha: str | None) -> str:
    if not sha:
        return "—"
    return f"`{sha[:12]}`"


def validate_otclient_executable(exe_name: str) -> str:
    """Strictly verify that the target binary is an OTClient game .exe, never Launcher/Bot/CipSoft."""
    cleaned = (exe_name or "").strip().replace("\\", "/")
    base = cleaned.rsplit("/", 1)[-1]
    lower = base.lower()
    if not base or not lower.endswith(".exe"):
        raise ValueError(f"Odrzucono nieprawidłową nazwę pliku binarnego: {exe_name!r}")
    if "launcher" in lower or "bot" in lower:
        raise ValueError(f"Odrzucono plik Launchera/Bota zamiast klienta OTClient: {exe_name!r}")
    if "otclient" not in lower:
        raise ValueError(f"Odrzucono plik inny niż OTClient (brak 'otclient' w nazwie): {exe_name!r}")
    return base


def http_get_bytes(
    url: str,
    headers: dict[str, str] | None = None,
    retries: int = 3,
    timeout: int = 30,
    expected_status: tuple[int, ...] = (200, 206),
) -> tuple[bytes, int]:
    """HTTP GET with User-Agent and exponential backoff retries."""
    req_headers = {"User-Agent": USER_AGENT}
    if headers:
        req_headers.update(headers)

    last_err: Exception | None = None
    for attempt in range(1, max(1, retries) + 1):
        try:
            req = urllib.request.Request(url, headers=req_headers)
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                status = getattr(resp, "status", 200)
                if status not in expected_status:
                    raise urllib.error.HTTPError(
                        url, status, f"Unexpected HTTP status {status}", resp.headers, None
                    )
                return resp.read(), status
        except Exception as exc:
            last_err = exc
            if attempt < retries:
                time.sleep(1.0 * (2 ** (attempt - 1)))
    assert last_err is not None
    raise RuntimeError(f"HTTP GET failed after {retries} attempts for {url}: {last_err}") from last_err


def fetch_server_manifest(server_cfg: dict[str, str]) -> dict[str, Any]:
    """Fetch launcher.json -> otclient -> files.gz and locate the exact OTClient .exe entry."""
    raw_cfg, _ = http_get_bytes(server_cfg["launcher_json_url"], retries=3, timeout=20, expected_status=(200,))
    cfg = json.loads(raw_cfg.decode("utf-8"))
    otc = cfg.get("otclient")
    if not isinstance(otc, dict):
        raise ValueError(f"Brak sekcji 'otclient' w {server_cfg['launcher_json_url']}")

    exe_name = validate_otclient_executable(str(otc.get("executable", "")))
    files_url = str(otc.get("filesUrl") or "").strip()
    zip_url = str(otc.get("url") or "").strip()
    version = str(otc.get("version") or "unknown").strip()
    files_sha_expected = str(otc.get("filesSha256") or "").strip().lower()

    if not files_url or not zip_url:
        raise ValueError(f"Brak otclient.filesUrl lub otclient.url w manifeście dla {server_cfg['id']}")

    raw_gz, _ = http_get_bytes(files_url, retries=3, timeout=30, expected_status=(200,))
    if files_sha_expected:
        actual_gz_sha = hashlib.sha256(raw_gz).hexdigest().lower()
        if actual_gz_sha != files_sha_expected:
            raise ValueError(
                f"Niezgodny filesSha256 dla {server_cfg['id']}: oczekiwano {files_sha_expected}, otrzymano {actual_gz_sha}"
            )

    manifest = json.loads(gzip.decompress(raw_gz).decode("utf-8"))
    files = manifest.get("files") or []
    entry = next(
        (
            f
            for f in files
            if isinstance(f, dict)
            and str(f.get("p", "")).replace("\\", "/").rsplit("/", 1)[-1].lower() == exe_name.lower()
        ),
        None,
    )
    if entry is None:
        raise ValueError(f"Nie znaleziono wpisu {exe_name} w files.gz dla {server_cfg['id']}")

    sha256 = str(entry.get("h") or "").strip().lower()
    if len(sha256) != 64:
        raise ValueError(f"Nieprawidłowy hash SHA-256 w files.gz dla {exe_name}: {sha256!r}")

    return {
        "id": server_cfg["id"],
        "label": server_cfg["label"],
        "version": version,
        "executable": exe_name,
        "zip_path": str(entry.get("p")),
        "sha256": sha256,
        "size": int(entry.get("s", 0)),
        "offset": int(entry.get("o", 0)),
        "compressed_size": int(entry.get("c", 0)),
        "method": int(entry.get("m", 8)),
        "zip_url": zip_url,
        "files_url": files_url,
    }


def download_exe_bytes(info: dict[str, Any]) -> tuple[bytes, str]:
    """Download only the .exe via HTTP Range (fast path) with automatic full-ZIP fallback."""
    expected_sha = info["sha256"]
    offset = info["offset"]
    csize = info["compressed_size"]
    method = info["method"]

    # Fast path: HTTP Range fetch using exact compressed stream offset from files.gz
    if offset >= 0 and csize > 0 and method in (0, 8):
        try:
            range_hdr = {"Range": f"bytes={offset}-{offset + csize - 1}"}
            comp, status = http_get_bytes(
                info["zip_url"],
                headers=range_hdr,
                retries=3,
                timeout=60,
                expected_status=(206,),
            )
            if status == 206 and len(comp) == csize:
                exe_bytes = zlib.decompress(comp, -15) if method == 8 else comp
                actual_sha = hashlib.sha256(exe_bytes).hexdigest().lower()
                if actual_sha == expected_sha:
                    return exe_bytes, "http-range"
        except Exception:
            pass

    # Fallback: full ZIP download + extract only the target .exe
    zip_bytes, _ = http_get_bytes(info["zip_url"], retries=2, timeout=180, expected_status=(200,))
    with tempfile.NamedTemporaryFile(suffix=".zip", delete=True) as tmp:
        tmp.write(zip_bytes)
        tmp.flush()
        with zipfile.ZipFile(tmp.name, "r") as zf:
            target_member = None
            wanted = info["zip_path"].replace("\\", "/").lower()
            wanted_base = info["executable"].lower()
            for name in zf.namelist():
                norm = name.replace("\\", "/").lower()
                if norm == wanted or norm.rsplit("/", 1)[-1] == wanted_base:
                    target_member = name
                    break
            if target_member is None:
                raise ValueError(f"Brak pliku {info['executable']} w archiwum ZIP {info['zip_url']}")
            exe_bytes = zf.read(target_member)
    actual_sha = hashlib.sha256(exe_bytes).hexdigest().lower()
    if actual_sha != expected_sha:
        raise ValueError(
            f"SHA-256 rozpakowanego {info['executable']} ({actual_sha}) != manifest ({expected_sha})"
        )
    return exe_bytes, "full-zip-fallback"


def extract_symbols(exe_bytes: bytes) -> list[str]:
    """Extract clean OTClient Lua / protocol / C++ API identifiers from binary."""
    raw_idents = {m.group(1).decode("ascii") for m in NUL_IDENT_RE.finditer(exe_bytes)}
    filtered = [
        s
        for s in raw_idents
        if OTCLIENT_SYMBOL_RE.match(s) and not NOISE_SYMBOL_RE.search(s)
    ]
    filtered.sort()
    return filtered


def encode_symbols(symbols: list[str]) -> str:
    payload = "\n".join(sorted(set(symbols))).encode("utf-8")
    return base64.b64encode(gzip.compress(payload, compresslevel=9)).decode("ascii")


def decode_symbols(blob_b64: str | None) -> list[str]:
    if not blob_b64:
        return []
    raw = gzip.decompress(base64.b64decode(blob_b64.encode("ascii"))).decode("utf-8")
    return [line for line in raw.splitlines() if line]


def categorize_symbols(symbols: list[str]) -> dict[str, list[str]]:
    """Group symbols into 3 Ghidra-friendly categories."""
    protocol: list[str] = []
    lua_bindings: list[str] = []
    other: list[str] = []
    for sym in sorted(set(symbols)):
        if PROTOCOL_CAT_RE.search(sym):
            protocol.append(sym)
        elif LUA_CAT_RE.search(sym):
            lua_bindings.append(sym)
        else:
            other.append(sym)
    return {
        "protocol": protocol,
        "lua": lua_bindings,
        "other": other,
    }


def extract_marker_json(text: str | None, begin_marker: str, end_marker: str) -> dict[str, Any] | None:
    if not text:
        return None
    start = text.find(begin_marker)
    if start == -1:
        return None
    end = text.find(end_marker, start + len(begin_marker))
    if end == -1:
        return None
    snippet = text[start + len(begin_marker) : end].strip()
    if not snippet:
        return None
    try:
        data = json.loads(snippet)
        return data if isinstance(data, dict) else None
    except json.JSONDecodeError:
        return None


def parse_state_from_issue_body(body: str | None) -> dict[str, Any] | None:
    data = extract_marker_json(body, STATE_BEGIN_MARKER, STATE_END_MARKER)
    if data and isinstance(data.get("servers"), dict):
        return data
    return None


def parse_alert_meta_from_issue(body: str | None, title: str | None = None) -> dict[str, Any] | None:
    data = extract_marker_json(body, ALERT_META_BEGIN_MARKER, ALERT_META_END_MARKER)
    if data and isinstance(data.get("servers"), dict):
        # Also honor 🔴 in title as a safety guard against manual edits
        if title and "🔴" in title:
            data["severity"] = "red"
        return data
    if title and title.strip():
        return {
            "schemaVersion": ALERT_META_SCHEMA_VERSION,
            "severity": "red" if "🔴" in title else "yellow",
            "openedAt": utc_now_iso(),
            "lastUpdatedAt": utc_now_iso(),
            "servers": {},
        }
    return None


def select_newer_state(
    issue_state: dict[str, Any] | None,
    cache_state: dict[str, Any] | None,
    ignore_cache: bool = False,
) -> tuple[dict[str, Any] | None, str]:
    """Resolve state without split-brain: closed Issue is primary; strictly newer updatedAt wins."""
    if ignore_cache:
        cache_state = None
    if issue_state and not cache_state:
        return issue_state, "state-issue"
    if cache_state and not issue_state:
        return cache_state, "gha-cache"
    if not issue_state and not cache_state:
        return None, "none"

    issue_ts = parse_iso_timestamp(issue_state.get("updatedAt"))
    cache_ts = parse_iso_timestamp(cache_state.get("updatedAt"))
    if cache_ts > issue_ts:
        return cache_state, "gha-cache (newer)"
    return issue_state, "state-issue"


def render_state_issue_body(state: dict[str, Any]) -> str:
    lines = [
        "# EXE Radar — Trwały stan wewnętrzny (nie otwierać)",
        "",
        "> Ten zamknięty Issue przechowuje ostatni znany stan binarek `.exe` admina (`Naroxx`) dla workflowa `Watch Admin EXE (Radar)`.",
        "> Nie edytuj ręcznie sekcji JSON poniżej.",
        "",
        f"- **Ostatnia aktualizacja (UTC):** `{state.get('updatedAt', '—')}`",
        "",
        "| Serwer | Wersja `otclient` | Plik `.exe` | SHA-256 | Rozmiar | Liczba symboli |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    servers = state.get("servers", {})
    for sid in sorted(servers.keys()):
        s = servers[sid]
        sym_count = len(decode_symbols(s.get("symbolsGzipB64")))
        lines.append(
            f"| **{s.get('label', sid)}** | `{s.get('version', '—')}` | `{s.get('executable', '—')}` | `{s.get('sha256', '—')}` | {format_mb(s.get('size'))} | `{sym_count}` |"
        )
    compact_json = json.dumps(state, separators=(",", ":"), sort_keys=True)
    lines.extend([
        "",
        "<details>",
        "<summary>Zserializowany stan JSON (gzip+base64)</summary>",
        "",
        STATE_BEGIN_MARKER,
        compact_json,
        STATE_END_MARKER,
        "",
        "</details>",
    ])
    return "\n".join(lines) + "\n"


def format_grouped_symbols_markdown(symbols: list[str], heading_prefix: str = "###") -> list[str]:
    if not symbols:
        return ["_Brak._"]
    groups = categorize_symbols(symbols)
    sections = [
        ("Protokół / Sieć (`send*` / `parse*` / `Opcode`)", groups["protocol"]),
        ("Bindingi i Eventy Lua (`g_*` / `on*` / `Action` / `Request`)", groups["lua"]),
        ("Pozostałe", groups["other"]),
    ]
    out: list[str] = []
    for title, items in sections:
        if not items:
            continue
        out.append(f"{heading_prefix} {title} (`{len(items)}`)")
        shown = items[:MAX_INLINE_SYMBOLS_PER_GROUP]
        out.append("```text")
        out.extend(shown)
        if len(items) > MAX_INLINE_SYMBOLS_PER_GROUP:
            out.append(f"... (+{len(items) - MAX_INLINE_SYMBOLS_PER_GROUP} kolejnych — pełna lista w artefakcie ghidra_targets.txt)")
        out.append("```")
    return out


def build_alert_title(
    severity: str,
    server_labels: list[str],
    versions: list[str],
    is_test: bool = False,
) -> str:
    prefix = "[TEST] [EXE Radar]" if is_test else "[EXE Radar]"
    srv_str = " / ".join(server_labels) if server_labels else "Long / ULTRA"
    ver_uniq = sorted(set(v for v in versions if v))
    ver_str = ", ".join(ver_uniq) if ver_uniq else "unknown"
    if severity == "red":
        return f"{prefix} 🔴 Wykryto nowe symbole C++ w kliencie admina ({srv_str} — {ver_str})"
    return f"{prefix} 🟡 Zmiana binarki .exe bez nowych symboli C++ ({srv_str} — {ver_str})"


def render_alert_body(
    alert_meta: dict[str, Any],
    run_url: str | None,
    is_test: bool = False,
    warnings: list[str] | None = None,
) -> str:
    severity = alert_meta["severity"]
    servers_meta: dict[str, dict[str, Any]] = alert_meta.get("servers", {})

    all_added: set[str] = set()
    all_removed: set[str] = set()
    for sm in servers_meta.values():
        all_added.update(sm.get("cumulativeAdded") or [])
        all_removed.update(sm.get("cumulativeRemoved") or [])

    sorted_added = sorted(all_added)
    sorted_removed = sorted(all_removed)

    lines: list[str] = []
    if is_test:
        lines.extend([
            "> 🧪 **RAPORT TESTOWY (`force_report: true`)** — wygenerowany ręcznie do weryfikacji formatowania. Zapisany stan baseline oraz istniejące otwarte alerty nie zostały zmienione.",
            "",
        ])

    if severity == "red":
        lines.append("## 🔴 WYKRYTO NOWE SYMBOLE C++ — sprawdź w Ghidrze")
        lines.append("")
        lines.append(
            "Poniższa lista przedstawia **skumulowane, nierozliczone zmiany symboli** od otwarcia tego ticketa (każda kolejna zmiana `.exe` dopisywana jest w komentarzach poniżej bez obniżania priorytetu)."
        )
    else:
        lines.append("## 🟡 Tylko zmiana binarki / brak nowych symboli C++")
        lines.append("")
        lines.append(
            "Hash `SHA-256` binarki `.exe` admina uległ zmianie, jednak filtr symboli Lua/protokołu nie wykrył nowych ani usuniętych nazw. Najczęściej oznacza to rekompilację, zmianę zasobów lub poprawkę wewnętrzną bez nowego API Lua."
        )

    lines.extend([
        "",
        "| Serwer | Wersja `otclient` | Plik `.exe` | Bazowy SHA-256 | Najnowszy SHA-256 | Rozmiar | Skumulowane symbole (`+` / `-`) |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ])
    for sid in sorted(servers_meta.keys()):
        sm = servers_meta[sid]
        add_n = len(sm.get("cumulativeAdded") or [])
        rem_n = len(sm.get("cumulativeRemoved") or [])
        lines.append(
            f"| **{sm.get('label', sid)}** | `{sm.get('latestVersion', '—')}` | `{sm.get('executable', '—')}` | {short_sha(sm.get('initialSha256'))} | {short_sha(sm.get('latestSha256'))} | {format_mb(sm.get('latestSize'))} | `+{add_n}` / `-{rem_n}` |"
        )

    if sorted_added:
        lines.extend(["", f"## Nowe symbole C++ / Lua (`+{len(sorted_added)}`)", ""])
        lines.extend(format_grouped_symbols_markdown(sorted_added, heading_prefix="###"))

    if sorted_removed:
        lines.extend([
            "",
            "<details>",
            f"<summary>Usunięte symbole C++ / Lua (-{len(sorted_removed)})</summary>",
            "",
        ])
        lines.extend(format_grouped_symbols_markdown(sorted_removed, heading_prefix="####"))
        lines.extend(["", "</details>"])

    if severity == "red":
        lines.extend([
            "",
            "## Checklista wdrożeniowa macOS (`game.app`)",
            "- [ ] Otworzyć nową binarkę `.exe` w **Ghidrze** i namierzyć x-refs dla powyższych symboli / opkodów (możesz użyć `ghidra_targets.txt` z artefaktu biegu).",
            "- [ ] Zaktualizować łatkę `04-xxxots-server-compat.patch` pod bazę `opentibiabr/otclient` z `upstream.conf` (15.23 / C++23).",
            "- [ ] Uruchomić ręczny dry-run `Build macOS Game Engine (game-release)` (`publish_release: false`) i zweryfikować kompilację.",
            "- [ ] Po testach na macOS opublikować zaktualizowany szablon `game-release` i zamknąć ten ticket.",
        ])

    if warnings:
        lines.extend(["", "### Ostrzeżenia biegu", ""])
        for w in warnings:
            lines.append(f"- ⚠️ {w}")

    if run_url:
        lines.extend(["", f"🔗 **Bieg GitHub Actions i artefakt (`report.md`, `report.json`, `ghidra_targets.txt`):** {run_url}"])

    if not is_test:
        compact_meta = json.dumps(alert_meta, separators=(",", ":"), sort_keys=True)
        lines.extend([
            "",
            ALERT_META_BEGIN_MARKER,
            compact_meta,
            ALERT_META_END_MARKER,
        ])

    return "\n".join(lines) + "\n"


def render_delta_comment(
    run_changes: list[dict[str, Any]],
    run_severity: str,
    effective_severity: str,
    run_url: str | None,
    warnings: list[str] | None = None,
) -> str:
    badge = "🔴 Nowe symbole C++" if run_severity == "red" else "🟡 Zmiana binarki bez nowych symboli"
    lines = [
        f"### Aktualizacja z kolejnego biegu Radaru — {badge}",
        "",
    ]
    if effective_severity == "red" and run_severity == "yellow":
        lines.append(
            "> ℹ️ Priorytet otwartego ticketa pozostaje **🔴** do czasu ręcznego zamknięcia (wcześniejsze symbole C++ nadal oczekują na weryfikację)."
        )
        lines.append("")

    lines.extend([
        "| Serwer | Wersja | Poprzedni SHA-256 | Nowy SHA-256 | Delta rozmiaru | Delta symboli (`+` / `-`) |",
        "| --- | --- | --- | --- | --- | --- |",
    ])
    delta_added: set[str] = set()
    delta_removed: set[str] = set()
    for ch in run_changes:
        delta_added.update(ch["added"])
        delta_removed.update(ch["removed"])
        lines.append(
            f"| **{ch['label']}** | `{ch['version']}` | {short_sha(ch['prev_sha256'])} | {short_sha(ch['sha256'])} | {format_size_delta(ch['prev_size'], ch['size'])} | `+{len(ch['added'])}` / `-{len(ch['removed'])}` |"
        )

    if delta_added:
        lines.extend(["", f"#### Nowe symbole w tym biegu (`+{len(delta_added)}`)", ""])
        lines.extend(format_grouped_symbols_markdown(sorted(delta_added), heading_prefix="#####"))

    if delta_removed:
        lines.extend([
            "",
            "<details>",
            f"<summary>Usunięte symbole w tym biegu (-{len(delta_removed)})</summary>",
            "",
        ])
        lines.extend(format_grouped_symbols_markdown(sorted(delta_removed), heading_prefix="#####"))
        lines.extend(["", "</details>"])

    if warnings:
        lines.extend(["", "**Ostrzeżenia sieciowe:**"])
        for w in warnings:
            lines.append(f"- ⚠️ {w}")

    if run_url:
        lines.extend(["", f"🔗 [Szczegóły biegu i artefakt `ghidra_targets.txt`]({run_url})"])

    return "\n".join(lines) + "\n"


def merge_alert_meta(
    existing_meta: dict[str, Any] | None,
    run_changes: list[dict[str, Any]],
    run_severity: str,
    now_iso: str,
) -> dict[str, Any]:
    """Merge current run changes into open alert metadata without ever downgrading 🔴 -> 🟡."""
    prev_severity = (existing_meta or {}).get("severity", "yellow")
    effective_severity = "red" if ("red" in (prev_severity, run_severity)) else "yellow"

    merged_servers: dict[str, dict[str, Any]] = {}
    if existing_meta and isinstance(existing_meta.get("servers"), dict):
        for sid, sm in existing_meta["servers"].items():
            merged_servers[sid] = dict(sm)

    for ch in run_changes:
        sid = ch["id"]
        prev_entry = merged_servers.get(sid)
        cum_added = set(prev_entry.get("cumulativeAdded") or []) if prev_entry else set()
        cum_removed = set(prev_entry.get("cumulativeRemoved") or []) if prev_entry else set()

        # Re-adding a previously removed symbol cancels its removal; removing cancels an earlier addition
        for sym in ch["added"]:
            if sym in cum_removed:
                cum_removed.discard(sym)
            else:
                cum_added.add(sym)
        for sym in ch["removed"]:
            if sym in cum_added:
                cum_added.discard(sym)
            else:
                cum_removed.add(sym)

        merged_servers[sid] = {
            "label": ch["label"],
            "executable": ch["executable"],
            "initialSha256": (prev_entry.get("initialSha256") if prev_entry else None) or ch["prev_sha256"] or ch["sha256"],
            "latestSha256": ch["sha256"],
            "latestVersion": ch["version"],
            "latestSize": ch["size"],
            "cumulativeAdded": sorted(cum_added),
            "cumulativeRemoved": sorted(cum_removed),
        }

    return {
        "schemaVersion": ALERT_META_SCHEMA_VERSION,
        "severity": effective_severity,
        "openedAt": (existing_meta.get("openedAt") if existing_meta else None) or now_iso,
        "lastUpdatedAt": now_iso,
        "servers": merged_servers,
    }


def evaluate_radar(
    prev_state: dict[str, Any] | None,
    state_source: str,
    open_alert_meta: dict[str, Any] | None,
    force_report: bool = False,
    reset_baseline: bool = False,
    run_url: str | None = None,
    servers: list[dict[str, str]] | None = None,
    manifest_fetcher=None,
    exe_downloader=None,
) -> dict[str, Any]:
    """Core orchestration logic — pure enough for comprehensive unit testing."""
    manifest_fetcher = manifest_fetcher or fetch_server_manifest
    exe_downloader = exe_downloader or download_exe_bytes
    now_iso = utc_now_iso()
    server_list = servers or DEFAULT_SERVERS
    prev_servers: dict[str, dict[str, Any]] = {}
    if prev_state and not reset_baseline and isinstance(prev_state.get("servers"), dict):
        prev_servers = prev_state["servers"]

    next_servers: dict[str, dict[str, Any]] = {
        sid: dict(val) for sid, val in prev_servers.items()
    }

    warnings: list[str] = []
    server_statuses: list[dict[str, Any]] = []
    run_changes: list[dict[str, Any]] = []
    healthy_count = 0
    baseline_initialized_servers: list[str] = []

    for srv in server_list:
        sid = srv["id"]
        prev_entry = prev_servers.get(sid)
        try:
            manifest_info = manifest_fetcher(srv)
        except Exception as exc:
            warnings.append(f"**{srv['label']}**: błąd pobierania manifestu ({exc}) — zachowano poprzedni stan baseline.")
            server_statuses.append({
                "id": sid,
                "label": srv["label"],
                "status": "error",
                "error": str(exc),
                "sha256": prev_entry.get("sha256") if prev_entry else None,
                "version": prev_entry.get("version") if prev_entry else None,
            })
            continue

        new_sha = manifest_info["sha256"]
        prev_sha = prev_entry.get("sha256") if prev_entry else None
        is_baseline_missing = prev_entry is None or reset_baseline
        sha_changed = (prev_sha is not None) and (new_sha != prev_sha)

        need_binary = is_baseline_missing or sha_changed or force_report
        if not need_binary:
            # Fast no-op path (~3s, zero .exe download)
            healthy_count += 1
            next_servers[sid] = dict(prev_entry)
            next_servers[sid]["version"] = manifest_info["version"]
            server_statuses.append({
                "id": sid,
                "label": srv["label"],
                "status": "unchanged",
                "version": manifest_info["version"],
                "executable": manifest_info["executable"],
                "sha256": new_sha,
                "size": manifest_info["size"],
                "symbol_count": len(decode_symbols(prev_entry.get("symbolsGzipB64"))),
            })
            continue

        try:
            exe_bytes, fetch_mode = exe_downloader(manifest_info)
            new_symbols = extract_symbols(exe_bytes)
            healthy_count += 1
        except Exception as exc:
            warnings.append(f"**{srv['label']}**: błąd pobierania/analizy `.exe` ({exc}) — zachowano poprzedni stan baseline.")
            server_statuses.append({
                "id": sid,
                "label": srv["label"],
                "status": "error",
                "error": str(exc),
                "sha256": prev_sha,
                "version": manifest_info["version"],
            })
            continue

        new_entry = {
            "label": srv["label"],
            "version": manifest_info["version"],
            "executable": manifest_info["executable"],
            "sha256": new_sha,
            "size": manifest_info["size"],
            "symbolsGzipB64": encode_symbols(new_symbols),
        }

        if not force_report:
            next_servers[sid] = new_entry

        if is_baseline_missing:
            baseline_initialized_servers.append(sid)
            status_tag = "baseline"
            if force_report:
                run_changes.append({
                    "id": sid,
                    "label": srv["label"],
                    "version": manifest_info["version"],
                    "executable": manifest_info["executable"],
                    "prev_sha256": prev_sha,
                    "sha256": new_sha,
                    "prev_size": None,
                    "size": manifest_info["size"],
                    "added": [],
                    "removed": [],
                    "symbol_count": len(new_symbols),
                    "fetch_mode": fetch_mode,
                })
        elif sha_changed or force_report:
            prev_symbols = set(decode_symbols(prev_entry.get("symbolsGzipB64")))
            cur_symbols = set(new_symbols)
            added = sorted(cur_symbols - prev_symbols)
            removed = sorted(prev_symbols - cur_symbols)
            status_tag = "changed" if sha_changed else "test_report"
            run_changes.append({
                "id": sid,
                "label": srv["label"],
                "version": manifest_info["version"],
                "executable": manifest_info["executable"],
                "prev_sha256": prev_sha,
                "sha256": new_sha,
                "prev_size": prev_entry.get("size"),
                "size": manifest_info["size"],
                "added": added,
                "removed": removed,
                "symbol_count": len(new_symbols),
                "fetch_mode": fetch_mode,
            })
        else:
            status_tag = "unchanged"

        server_statuses.append({
            "id": sid,
            "label": srv["label"],
            "status": status_tag,
            "version": manifest_info["version"],
            "executable": manifest_info["executable"],
            "sha256": new_sha,
            "size": manifest_info["size"],
            "symbol_count": len(new_symbols),
            "fetch_mode": fetch_mode,
        })

    if healthy_count == 0:
        raise RuntimeError("Nie udało się pobrać manifestu żadnego serwera (Long i ULTRA niedostępne).")

    next_state = {
        "schemaVersion": STATE_SCHEMA_VERSION,
        "updatedAt": now_iso,
        "servers": next_servers,
    }

    any_symbol_diff = any(ch["added"] or ch["removed"] for ch in run_changes)
    run_severity = "red" if any_symbol_diff else ("yellow" if run_changes else "none")

    action = "noop"
    update_state = False
    alert_title = ""
    alert_body = ""
    alert_comment = ""
    effective_severity = run_severity
    ghidra_targets: list[str] = []

    if force_report:
        # Enhancement #3: safe [TEST] report; NEVER mutates saved baseline or real open alert!
        action = "create_test_alert"
        update_state = False
        test_meta = merge_alert_meta(None, run_changes, run_severity, now_iso)
        effective_severity = test_meta["severity"]
        labels = [ch["label"] for ch in run_changes]
        versions = [ch["version"] for ch in run_changes]
        alert_title = build_alert_title(effective_severity, labels, versions, is_test=True)
        alert_body = render_alert_body(test_meta, run_url, is_test=True, warnings=warnings)
        ghidra_targets = sorted({sym for ch in run_changes for sym in ch["added"]})
    elif run_changes:
        update_state = True
        merged_meta = merge_alert_meta(open_alert_meta, run_changes, run_severity, now_iso)
        effective_severity = merged_meta["severity"]
        labels = [sm["label"] for sm in merged_meta["servers"].values()]
        versions = [sm["latestVersion"] for sm in merged_meta["servers"].values()]
        alert_title = build_alert_title(effective_severity, labels, versions, is_test=False)
        alert_body = render_alert_body(merged_meta, run_url, is_test=False, warnings=warnings)
        ghidra_targets = sorted({
            sym for sm in merged_meta["servers"].values() for sym in (sm.get("cumulativeAdded") or [])
        })
        if open_alert_meta is not None:
            action = "update_alert"
            alert_comment = render_delta_comment(
                run_changes, run_severity, effective_severity, run_url, warnings=warnings
            )
        else:
            action = "create_alert"
    elif baseline_initialized_servers or reset_baseline:
        action = "baseline_only"
        update_state = True
    else:
        action = "noop"
        update_state = False

    # Build GitHub Step Summary
    summary_lines = [
        "## XXXOTS Admin EXE Radar — Podsumowanie biegu",
        "",
        f"- **Źródło stanu:** `{state_source}`",
        f"- **Decyzja:** `{action}` (priorytet: `{effective_severity}`)",
        f"- **Aktualizacja stanu baseline:** `{'TAK' if update_state else 'NIE'}`",
        "",
        "| Serwer | Status | Wersja | Plik `.exe` | SHA-256 | Symbole |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for st in server_statuses:
        summary_lines.append(
            f"| **{st['label']}** | `{st['status']}` | `{st.get('version') or '—'}` | `{st.get('executable') or '—'}` | {short_sha(st.get('sha256'))} | `{st.get('symbol_count', '—')}` |"
        )
    if warnings:
        summary_lines.extend(["", "### ⚠️ Ostrzeżenia", ""])
        for w in warnings:
            summary_lines.append(f"- {w}")

    return {
        "action": action,
        "update_state": update_state,
        "run_severity": run_severity,
        "effective_severity": effective_severity,
        "state_source": state_source,
        "warnings": warnings,
        "server_statuses": server_statuses,
        "run_changes": run_changes,
        "next_state": next_state,
        "state_issue_body": render_state_issue_body(next_state),
        "alert_title": alert_title,
        "alert_body": alert_body,
        "alert_comment": alert_comment,
        "ghidra_targets": ghidra_targets,
        "step_summary": "\n".join(summary_lines) + "\n",
    }


def _read_optional_file(path: str | None) -> str | None:
    if not path:
        return None
    p = Path(path)
    if not p.is_file():
        return None
    return p.read_text(encoding="utf-8")


def _read_optional_json(path: str | None) -> dict[str, Any] | None:
    text = _read_optional_file(path)
    if not text:
        return None
    try:
        data = json.loads(text)
        return data if isinstance(data, dict) else None
    except json.JSONDecodeError:
        return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="XXXOTS Admin EXE Change Radar")
    parser.add_argument("--state-issue-body", default=None, help="Path to closed exe-radar-state Issue body")
    parser.add_argument("--cache-state", default=None, help="Path to GHA Cache state.json")
    parser.add_argument("--open-alert-body", default=None, help="Path to open exe-radar alert Issue body")
    parser.add_argument("--open-alert-title", default=None, help="Title of existing open exe-radar Issue")
    parser.add_argument("--out-dir", required=True, help="Output directory for decision, markdown, and artifacts")
    parser.add_argument("--force-report", action="store_true", help="Generate [TEST] report without mutating baseline or open alert")
    parser.add_argument("--reset-baseline", action="store_true", help="Reset baseline cleanly (ignores GHA Cache)")
    parser.add_argument("--run-url", default=None, help="GitHub Actions run URL")
    args = parser.parse_args(argv)

    issue_state = parse_state_from_issue_body(_read_optional_file(args.state_issue_body))
    cache_state = _read_optional_json(args.cache_state)
    prev_state, state_source = select_newer_state(
        issue_state, cache_state, ignore_cache=args.reset_baseline
    )

    open_alert_body = _read_optional_file(args.open_alert_body)
    open_alert_meta = None
    if open_alert_body is not None or (args.open_alert_title and args.open_alert_title.strip()):
        open_alert_meta = parse_alert_meta_from_issue(open_alert_body, args.open_alert_title)

    result = evaluate_radar(
        prev_state=prev_state,
        state_source=state_source,
        open_alert_meta=open_alert_meta,
        force_report=args.force_report,
        reset_baseline=args.reset_baseline,
        run_url=args.run_url,
    )

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    decision_payload = {
        "action": result["action"],
        "update_state": result["update_state"],
        "run_severity": result["run_severity"],
        "effective_severity": result["effective_severity"],
        "state_source": result["state_source"],
        "warnings": result["warnings"],
        "has_artifact": bool(result["run_changes"] or args.force_report),
        "ghidra_targets_count": len(result["ghidra_targets"]),
    }
    (out_dir / "decision.json").write_text(
        json.dumps(decision_payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    (out_dir / "state.json").write_text(
        json.dumps(result["next_state"], separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8"
    )
    (out_dir / "state_issue_body.md").write_text(result["state_issue_body"], encoding="utf-8")
    (out_dir / "step_summary.md").write_text(result["step_summary"], encoding="utf-8")

    if result["alert_title"]:
        (out_dir / "alert_title.txt").write_text(result["alert_title"] + "\n", encoding="utf-8")
    if result["alert_body"]:
        (out_dir / "alert_body.md").write_text(result["alert_body"], encoding="utf-8")
    if result["alert_comment"]:
        (out_dir / "alert_comment.md").write_text(result["alert_comment"], encoding="utf-8")

    # Write clean report artifacts (NEVER contains any .exe binary!)
    if decision_payload["has_artifact"]:
        art_dir = out_dir / "artifact"
        art_dir.mkdir(parents=True, exist_ok=True)
        (art_dir / "report.md").write_text(
            result["alert_body"] or result["step_summary"], encoding="utf-8"
        )
        report_json = {
            "generatedAt": result["next_state"]["updatedAt"],
            "action": result["action"],
            "runSeverity": result["run_severity"],
            "effectiveSeverity": result["effective_severity"],
            "warnings": result["warnings"],
            "changes": result["run_changes"],
            "ghidraTargets": result["ghidra_targets"],
            "groupedGhidraTargets": categorize_symbols(result["ghidra_targets"]),
        }
        (art_dir / "report.json").write_text(
            json.dumps(report_json, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )
        # 1 symbol per line, ready for PyGhidra scripts
        ghidra_text = ("\n".join(result["ghidra_targets"]) + "\n") if result["ghidra_targets"] else ""
        (art_dir / "ghidra_targets.txt").write_text(ghidra_text, encoding="utf-8")

    print(
        f"EXE_RADAR_RESULT: action={result['action']} severity={result['effective_severity']} "
        f"update_state={result['update_state']} targets={len(result['ghidra_targets'])} "
        f"warnings={len(result['warnings'])}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
