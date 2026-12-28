#!/bin/bash
# Kompiluje i uruchamia testy logiki launchera macOS (bez interfejsu i bez sieci).
set -euo pipefail
cd "$(dirname "$0")"
SRC="../_mac_launcher_src/Core"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
xcrun swiftc -target arm64-apple-macos14.0 "$SRC"/*.swift main.swift -o "$OUT/tests"
"$OUT/tests"
