#!/usr/bin/env python3
"""Unit tests for .github/scripts/exe_radar.py (stdlib unittest)."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import exe_radar  # noqa: E402


def make_fake_binary(strings: list[str]) -> bytes:
    """Build a synthetic PE-like byte blob containing NUL-delimited C++ strings."""
    chunks = [b"MZ\x90\x00\x03\x00\x00\x00FAKE_PE_HEADER\x00"]
    for s in strings:
        chunks.append(s.encode("ascii") + b"\x00")
    chunks.append(b"\xff\xfe\xfdPADDING\x00")
    return b"".join(chunks)


def make_manifest(
    sid: str,
    label: str,
    exe_name: str,
    version: str,
    exe_bytes: bytes,
) -> dict:
    return {
        "id": sid,
        "label": label,
        "version": version,
        "executable": exe_name,
        "zip_path": exe_name,
        "sha256": hashlib.sha256(exe_bytes).hexdigest(),
        "size": len(exe_bytes),
        "offset": 128,
        "compressed_size": len(exe_bytes),
        "method": 0,
        "zip_url": f"https://example.invalid/{sid}.zip",
        "files_url": f"https://example.invalid/{sid}_files.gz",
    }


def make_state_entry(
    label: str,
    exe_name: str,
    version: str,
    exe_bytes: bytes,
) -> dict:
    return {
        "label": label,
        "version": version,
        "executable": exe_name,
        "sha256": hashlib.sha256(exe_bytes).hexdigest(),
        "size": len(exe_bytes),
        "symbolsGzipB64": exe_radar.encode_symbols(exe_radar.extract_symbols(exe_bytes)),
    }


class TestExeRadar(unittest.TestCase):
    def test_validate_otclient_executable_strict_filter(self) -> None:
        self.assertEqual(
            exe_radar.validate_otclient_executable("XXXOTS-OTClient.exe"),
            "XXXOTS-OTClient.exe",
        )
        self.assertEqual(
            exe_radar.validate_otclient_executable("bin\\XXXOTSULTRA-OTClient.exe"),
            "XXXOTSULTRA-OTClient.exe",
        )

        rejected = [
            "XXXOTS-Launcher.exe",
            "XXXOTS.exe",
            "XXXBOT.exe",
            "otclient-launcher.exe",
            "otclient_bot.exe",
            "client.bin",
            "readme.txt",
            "",
        ]
        for bad in rejected:
            with self.subTest(bad=bad):
                with self.assertRaises(ValueError):
                    exe_radar.validate_otclient_executable(bad)

    def test_extract_symbols_and_three_ghidra_categories(self) -> None:
        blob = make_fake_binary([
            # Real OTClient symbols that MUST be kept
            "g_game",
            "g_window",
            "sendTaskHuntingAction",
            "parseTaskHuntingData",
            "onSoulsealsData",
            "taskHuntingAction",
            "rewardChestCollect",
            "setRect",
            "ExtendedOpcode",
            "getDisplayDensity",
            # Third-party / crypto / graphics noise that MUST be stripped
            "tls_collect_extensions",
            "asn1_collect",
            "glBindTexture",
            "wglCreateContext",
            "EVP_DigestInit",
            "ssl_handshake",
            "curl_easy_init",
            "setOpenGLContext",
            "onVulkanSwapchain",
            "short",  # too short / not matching whitelist
        ])
        symbols = exe_radar.extract_symbols(blob)
        expected_kept = {
            "g_game",
            "g_window",
            "sendTaskHuntingAction",
            "parseTaskHuntingData",
            "onSoulsealsData",
            "taskHuntingAction",
            "rewardChestCollect",
            "setRect",
            "getDisplayDensity",
        }
        self.assertTrue(expected_kept.issubset(set(symbols)), f"Missing expected symbols: {expected_kept - set(symbols)}")

        forbidden = {
            "tls_collect_extensions",
            "asn1_collect",
            "glBindTexture",
            "wglCreateContext",
            "EVP_DigestInit",
            "ssl_handshake",
            "curl_easy_init",
            "setOpenGLContext",
            "onVulkanSwapchain",
        }
        self.assertTrue(forbidden.isdisjoint(set(symbols)), f"Leaked noise symbols: {forbidden & set(symbols)}")

        grouped = exe_radar.categorize_symbols(symbols)
        self.assertIn("sendTaskHuntingAction", grouped["protocol"])
        self.assertIn("parseTaskHuntingData", grouped["protocol"])
        self.assertIn("g_game", grouped["lua"])
        self.assertIn("onSoulsealsData", grouped["lua"])
        self.assertIn("taskHuntingAction", grouped["lua"])
        self.assertIn("rewardChestCollect", grouped["lua"])
        self.assertIn("setRect", grouped["other"])
        self.assertIn("getDisplayDensity", grouped["other"])

    def test_state_issue_roundtrip_and_size_limit(self) -> None:
        # Simulate ~1,600 realistic symbols per server (both Long & ULTRA)
        syms = [f"sendCustomPacket{i:04d}" for i in range(800)] + [
            f"onCustomEvent{i:04d}" for i in range(800)
        ]
        blob = exe_radar.encode_symbols(syms)
        state = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-25T12:00:00Z",
            "servers": {
                "long": {
                    "label": "XXXOTS Long",
                    "version": "1.2.3",
                    "executable": "XXXOTS-OTClient.exe",
                    "sha256": "a" * 64,
                    "size": 42596864,
                    "symbolsGzipB64": blob,
                },
                "ultra": {
                    "label": "XXXOTS ULTRA",
                    "version": "1.2.3",
                    "executable": "XXXOTSULTRA-OTClient.exe",
                    "sha256": "b" * 64,
                    "size": 42569216,
                    "symbolsGzipB64": blob,
                },
            },
        }
        body = exe_radar.render_state_issue_body(state)
        self.assertLess(len(body), 65536, "State issue body must stay well below GitHub 65KB limit")
        parsed = exe_radar.parse_state_from_issue_body(body)
        self.assertIsNotNone(parsed)
        self.assertEqual(parsed, state)
        self.assertEqual(exe_radar.decode_symbols(parsed["servers"]["long"]["symbolsGzipB64"]), sorted(syms))

    def test_select_newer_state_prevents_split_brain(self) -> None:
        issue_old = {"updatedAt": "2026-12-25T10:00:00Z", "servers": {"long": {"version": "1.0"}}}
        cache_new = {"updatedAt": "2026-12-25T12:00:00Z", "servers": {"long": {"version": "2.0"}}}
        cache_same = {"updatedAt": "2026-12-25T10:00:00Z", "servers": {"long": {"version": "cache-tie"}}}

        # Tie -> closed Issue wins as primary source of truth
        chosen, src = exe_radar.select_newer_state(issue_old, cache_same, ignore_cache=False)
        self.assertEqual(chosen, issue_old)
        self.assertEqual(src, "state-issue")

        # Strictly newer cache wins
        chosen, src = exe_radar.select_newer_state(issue_old, cache_new, ignore_cache=False)
        self.assertEqual(chosen, cache_new)
        self.assertIn("gha-cache", src)

        # reset_baseline (ignore_cache=True) ignores even a newer cache
        chosen, src = exe_radar.select_newer_state(issue_old, cache_new, ignore_cache=True)
        self.assertEqual(chosen, issue_old)
        self.assertEqual(src, "state-issue")

        # Only cache ignored when no issue -> none
        chosen, src = exe_radar.select_newer_state(None, cache_new, ignore_cache=True)
        self.assertIsNone(chosen)
        self.assertEqual(src, "none")

    def test_first_run_baseline_only_then_fast_noop(self) -> None:
        bin_long = make_fake_binary(["g_game", "sendTaskHuntingAction", "setRect"])
        bin_ultra = make_fake_binary(["g_game", "parseTaskHuntingData", "setRect"])
        manifests = {
            "long": make_manifest("long", "XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_long),
            "ultra": make_manifest("ultra", "XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "1.0.0", bin_ultra),
        }
        binaries = {"long": bin_long, "ultra": bin_ultra}

        # Run 1: no previous state -> silent baseline_only
        res1 = exe_radar.evaluate_radar(
            prev_state=None,
            state_source="none",
            open_alert_meta=None,
            manifest_fetcher=lambda srv: manifests[srv["id"]],
            exe_downloader=lambda info: (binaries[info["id"]], "http-range"),
        )
        self.assertEqual(res1["action"], "baseline_only")
        self.assertTrue(res1["update_state"])
        self.assertEqual(res1["alert_title"], "")

        # Run 2: same SHA-256 -> fast noop with ZERO exe downloads
        download_called = False

        def fail_if_downloaded(_info: dict) -> tuple[bytes, str]:
            nonlocal download_called
            download_called = True
            raise AssertionError("Should not download .exe when SHA-256 is unchanged")

        res2 = exe_radar.evaluate_radar(
            prev_state=res1["next_state"],
            state_source="state-issue",
            open_alert_meta=None,
            manifest_fetcher=lambda srv: manifests[srv["id"]],
            exe_downloader=fail_if_downloaded,
        )
        self.assertFalse(download_called)
        self.assertEqual(res2["action"], "noop")
        self.assertFalse(res2["update_state"])

    def test_no_priority_downgrade_red_stays_red_with_cumulative_symbols(self) -> None:
        # Initial baseline
        bin_v1 = make_fake_binary(["g_game", "setRect"])
        # Change 1 (🔴): admin adds sendNewBossOpcode + onBossRewardData
        bin_v2 = make_fake_binary(["g_game", "setRect", "sendNewBossOpcode", "onBossRewardData"])
        # Change 2 (🟡): admin recompiles with different padding, NO new/removed symbols
        bin_v3 = bin_v2 + b"RECOMPILE_TIMESTAMP_2026\x00"

        prev_state_v1 = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-24T00:00:00Z",
            "servers": {
                "long": make_state_entry("XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_v1),
                "ultra": make_state_entry("XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "1.0.0", bin_v1),
            },
        }

        # Run A: creates 🔴 alert
        res_red = exe_radar.evaluate_radar(
            prev_state=prev_state_v1,
            state_source="state-issue",
            open_alert_meta=None,
            manifest_fetcher=lambda srv: make_manifest(
                srv["id"], srv["label"], f"{srv['id']}-OTClient.exe", "1.1.0", bin_v2 if srv["id"] == "long" else bin_v1
            ),
            exe_downloader=lambda info: (bin_v2 if info["id"] == "long" else bin_v1, "http-range"),
        )
        self.assertEqual(res_red["action"], "create_alert")
        self.assertEqual(res_red["effective_severity"], "red")
        self.assertIn("🔴", res_red["alert_title"])
        self.assertIn("sendNewBossOpcode", res_red["alert_body"])
        self.assertIn("upstream.conf", res_red["alert_body"])
        self.assertEqual(res_red["ghidra_targets"], ["onBossRewardData", "sendNewBossOpcode"])

        # Parse open alert meta back from Issue body (as GitHub Actions would on next run)
        open_meta = exe_radar.parse_alert_meta_from_issue(res_red["alert_body"], res_red["alert_title"])
        self.assertIsNotNone(open_meta)

        # Run B: 🟡 binary-only change on Long while 🔴 ticket is still open -> MUST stay 🔴!
        res_yellow_followup = exe_radar.evaluate_radar(
            prev_state=res_red["next_state"],
            state_source="state-issue",
            open_alert_meta=open_meta,
            manifest_fetcher=lambda srv: make_manifest(
                srv["id"], srv["label"], f"{srv['id']}-OTClient.exe", "1.1.1", bin_v3 if srv["id"] == "long" else bin_v1
            ),
            exe_downloader=lambda info: (bin_v3 if info["id"] == "long" else bin_v1, "http-range"),
        )
        self.assertEqual(res_yellow_followup["action"], "update_alert")
        self.assertEqual(res_yellow_followup["run_severity"], "yellow")
        self.assertEqual(res_yellow_followup["effective_severity"], "red")
        self.assertIn("🔴", res_yellow_followup["alert_title"])
        self.assertNotIn("🟡", res_yellow_followup["alert_title"])
        # Main body preserves cumulative unresolved symbols from Run A
        self.assertIn("sendNewBossOpcode", res_yellow_followup["alert_body"])
        self.assertIn("onBossRewardData", res_yellow_followup["alert_body"])
        self.assertEqual(res_yellow_followup["ghidra_targets"], ["onBossRewardData", "sendNewBossOpcode"])
        # Delta comment notes that priority remains 🔴
        self.assertIn("pozostaje **🔴**", res_yellow_followup["alert_comment"])
        self.assertIn("`+0` / `-0`", res_yellow_followup["alert_comment"])

    def test_yellow_open_alert_upgrades_to_red_on_new_symbols(self) -> None:
        bin_v1 = make_fake_binary(["g_game", "setRect"])
        bin_v2 = bin_v1 + b"PADDING_ONLY\x00"
        bin_v3 = make_fake_binary(["g_game", "setRect", "parseWheelBonusData"])

        prev_state_v1 = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-24T00:00:00Z",
            "servers": {
                "long": make_state_entry("XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_v1),
                "ultra": make_state_entry("XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "1.0.0", bin_v1),
            },
        }
        res_yellow = exe_radar.evaluate_radar(
            prev_state=prev_state_v1,
            state_source="state-issue",
            open_alert_meta=None,
            manifest_fetcher=lambda srv: make_manifest(
                srv["id"], srv["label"], f"{srv['id']}-OTClient.exe", "1.0.1", bin_v2 if srv["id"] == "long" else bin_v1
            ),
            exe_downloader=lambda info: (bin_v2 if info["id"] == "long" else bin_v1, "http-range"),
        )
        self.assertEqual(res_yellow["effective_severity"], "yellow")
        self.assertIn("🟡", res_yellow["alert_title"])

        open_meta = exe_radar.parse_alert_meta_from_issue(res_yellow["alert_body"], res_yellow["alert_title"])
        res_upgrade = exe_radar.evaluate_radar(
            prev_state=res_yellow["next_state"],
            state_source="state-issue",
            open_alert_meta=open_meta,
            manifest_fetcher=lambda srv: make_manifest(
                srv["id"], srv["label"], f"{srv['id']}-OTClient.exe", "1.0.2", bin_v3 if srv["id"] == "long" else bin_v1
            ),
            exe_downloader=lambda info: (bin_v3 if info["id"] == "long" else bin_v1, "http-range"),
        )
        self.assertEqual(res_upgrade["action"], "update_alert")
        self.assertEqual(res_upgrade["effective_severity"], "red")
        self.assertIn("🔴", res_upgrade["alert_title"])
        self.assertIn("parseWheelBonusData", res_upgrade["alert_body"])
        self.assertIn("parseWheelBonusData", res_upgrade["alert_comment"])

    def test_force_report_is_test_only_and_never_mutates_baseline_or_open_alert(self) -> None:
        bin_v1 = make_fake_binary(["g_game", "setRect"])
        bin_v2 = make_fake_binary(["g_game", "setRect", "sendSecretTestAction"])
        prev_state = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-24T00:00:00Z",
            "servers": {
                "long": make_state_entry("XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_v1),
                "ultra": make_state_entry("XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "1.0.0", bin_v1),
            },
        }
        existing_real_alert = {
            "schemaVersion": 1,
            "severity": "red",
            "openedAt": "2026-12-24T01:00:00Z",
            "lastUpdatedAt": "2026-12-24T01:00:00Z",
            "servers": {},
        }

        res = exe_radar.evaluate_radar(
            prev_state=prev_state,
            state_source="state-issue",
            open_alert_meta=existing_real_alert,
            force_report=True,
            manifest_fetcher=lambda srv: make_manifest(
                srv["id"], srv["label"], f"{srv['id']}-OTClient.exe", "1.0.1", bin_v2 if srv["id"] == "long" else bin_v1
            ),
            exe_downloader=lambda info: (bin_v2 if info["id"] == "long" else bin_v1, "http-range"),
        )
        self.assertEqual(res["action"], "create_test_alert")
        self.assertFalse(res["update_state"], "force_report must NEVER overwrite saved baseline")
        self.assertTrue(res["alert_title"].startswith("[TEST]"))
        self.assertIn("RAPORT TESTOWY", res["alert_body"])
        self.assertNotIn(exe_radar.ALERT_META_BEGIN_MARKER, res["alert_body"])
        # Saved baseline snapshot inside next_state must still have v1 sha256
        self.assertEqual(res["next_state"]["servers"]["long"]["sha256"], prev_state["servers"]["long"]["sha256"])

    def test_partial_server_failure_isolates_ultra_and_preserves_baseline(self) -> None:
        bin_long_v1 = make_fake_binary(["g_game", "setRect"])
        bin_long_v2 = make_fake_binary(["g_game", "setRect", "sendLongOnlyOpcode"])
        bin_ultra_v1 = make_fake_binary(["g_game", "parseUltraData"])

        prev_state = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-24T00:00:00Z",
            "servers": {
                "long": make_state_entry("XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_long_v1),
                "ultra": make_state_entry("XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "2.0.0", bin_ultra_v1),
            },
        }

        def flaky_manifest_fetcher(srv: dict) -> dict:
            if srv["id"] == "ultra":
                raise RuntimeError("HTTP 502 Bad Gateway")
            return make_manifest("long", "XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.1", bin_long_v2)

        res = exe_radar.evaluate_radar(
            prev_state=prev_state,
            state_source="state-issue",
            open_alert_meta=None,
            manifest_fetcher=flaky_manifest_fetcher,
            exe_downloader=lambda _info: (bin_long_v2, "http-range"),
        )
        self.assertEqual(res["action"], "create_alert")
        self.assertTrue(res["update_state"])
        self.assertEqual(len(res["warnings"]), 1)
        self.assertIn("XXXOTS ULTRA", res["warnings"][0])
        self.assertIn("XXXOTS ULTRA", res["step_summary"])
        # ULTRA's previous baseline must remain intact!
        self.assertEqual(res["next_state"]["servers"]["ultra"], prev_state["servers"]["ultra"])
        # Long's baseline advances to v2
        self.assertEqual(res["next_state"]["servers"]["long"]["sha256"], hashlib.sha256(bin_long_v2).hexdigest())

    def test_cli_artifacts_contain_ghidra_targets_and_zero_exe_files(self) -> None:
        bin_v1 = make_fake_binary(["g_game", "setRect"])
        bin_v2 = make_fake_binary(["g_game", "setRect", "sendTaskHuntingAction", "onSoulsealsData"])

        prev_state = {
            "schemaVersion": 1,
            "updatedAt": "2026-12-24T00:00:00Z",
            "servers": {
                "long": make_state_entry("XXXOTS Long", "XXXOTS-OTClient.exe", "1.0.0", bin_v1),
                "ultra": make_state_entry("XXXOTS ULTRA", "XXXOTSULTRA-OTClient.exe", "1.0.0", bin_v1),
            },
        }

        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            state_issue_path = tmp / "state_issue.md"
            state_issue_path.write_text(exe_radar.render_state_issue_body(prev_state), encoding="utf-8")
            out_dir = tmp / "out"

            with (
                mock.patch.object(
                    exe_radar,
                    "fetch_server_manifest",
                    side_effect=lambda srv: make_manifest(
                        srv["id"],
                        srv["label"],
                        f"{srv['id']}-OTClient.exe",
                        "1.0.2",
                        bin_v2 if srv["id"] == "long" else bin_v1,
                    ),
                ),
                mock.patch.object(
                    exe_radar,
                    "download_exe_bytes",
                    side_effect=lambda info: (bin_v2 if info["id"] == "long" else bin_v1, "http-range"),
                ),
            ):
                rc = exe_radar.main([
                    "--state-issue-body",
                    str(state_issue_path),
                    "--out-dir",
                    str(out_dir),
                    "--run-url",
                    "https://github.com/example/repo/actions/runs/123",
                ])

            self.assertEqual(rc, 0)
            decision = json.loads((out_dir / "decision.json").read_text(encoding="utf-8"))
            self.assertEqual(decision["action"], "create_alert")
            self.assertTrue(decision["has_artifact"])
            self.assertEqual(decision["ghidra_targets_count"], 2)

            art_dir = out_dir / "artifact"
            art_files = sorted(p.name for p in art_dir.iterdir())
            self.assertEqual(art_files, ["ghidra_targets.txt", "report.json", "report.md"])
            # Guarantee ZERO .exe files anywhere in output directory
            exe_files = list(out_dir.rglob("*.exe"))
            self.assertEqual(exe_files, [])

            targets = (art_dir / "ghidra_targets.txt").read_text(encoding="utf-8").splitlines()
            self.assertEqual(targets, ["onSoulsealsData", "sendTaskHuntingAction"])


if __name__ == "__main__":
    unittest.main()
