#!/usr/bin/env bash
set -euo pipefail

# Uniwersalny skrypt budowania szablonu klienta macOS (arm64, C++23, macOS 14.0+, vcpkg arm64-osx)
# Dziala identycznie lokalnie na Apple Silicon Mac oraz w GitHub Actions.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPSTREAM_CONF="${SCRIPT_DIR}/upstream.conf"
PATCH_DIR="${SCRIPT_DIR}/patches"

if [ ! -f "$UPSTREAM_CONF" ]; then
  echo "BLAD: Brak pliku konfiguracji: $UPSTREAM_CONF" >&2
  exit 1
fi

# shellcheck source=./upstream.conf
source "$UPSTREAM_CONF"

WORK_DIR="${WORK_DIR:-${SCRIPT_DIR}/.work}"
OUT_DIR="${OUT_DIR:-${SCRIPT_DIR}/dist}"
CHANGELOG_FILE="${SCRIPT_DIR}/../../CHANGELOG.md"
CHANGELOG_TOOL="${SCRIPT_DIR}/../../.github/scripts/changelog_tool.py"
BUILD_VERSION="${MAC_CLIENT_VERSION:-}"
TEMPLATE_URL="https://github.com/${GITHUB_RELEASE_REPO}/releases/download/${GAME_RELEASE_TAG}/${TEMPLATE_ARCHIVE_NAME}"
VCPKG_DIR="${VCPKG_ROOT:-}"
CLEAN_BUILD=0
VERIFY_PATCHES_ONLY=0
USE_CCACHE=1

usage() {
  cat <<EOF
Uzycie: $(basename "$0") [opcje]

Opcje:
  --work-dir <katalog>      Katalog roboczy dla klonu OTC, builda i vcpkg (domyslnie: ${WORK_DIR})
  --out-dir <katalog>       Katalog wyjsciowy dla .zip i mac_client.json (domyslnie: ${OUT_DIR})
  --version <wersja>        Wersja wpisywana do Info.plist i mac_client.json (domyslnie: ${BUILD_VERSION:-z CHANGELOG.md})
  --template-url <url>      URL archiwum wpisywany do mac_client.json
  --vcpkg-root <katalog>    Sciezka do instalacji vcpkg (domyslnie: \$VCPKG_ROOT lub auto)
  --clean-build             Usun katalog build przed konfiguracja CMake
  --verify-patches-only     Tylko pobierz baze OTC i sprawdz git apply --check dla wszystkich latek
  --no-ccache               Wylacz ccache nawet jesli jest zainstalowany
  -h, --help                Pokaz te pomoc
EOF
}

require_opt_arg() {
  if [ "$2" -lt 2 ]; then
    echo "BLAD: Opcja $1 wymaga wartosci." >&2
    usage >&2
    exit 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --work-dir)
      require_opt_arg "$1" "$#"
      WORK_DIR="$2"
      shift 2
      ;;
    --out-dir)
      require_opt_arg "$1" "$#"
      OUT_DIR="$2"
      shift 2
      ;;
    --version)
      require_opt_arg "$1" "$#"
      BUILD_VERSION="$2"
      shift 2
      ;;
    --template-url)
      require_opt_arg "$1" "$#"
      TEMPLATE_URL="$2"
      shift 2
      ;;
    --vcpkg-root)
      require_opt_arg "$1" "$#"
      VCPKG_DIR="$2"
      shift 2
      ;;
    --clean-build)
      CLEAN_BUILD=1
      shift
      ;;
    --verify-patches-only)
      VERIFY_PATCHES_ONLY=1
      shift
      ;;
    --no-ccache)
      USE_CCACHE=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "BLAD: Nieznana opcja: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ "$VERIFY_PATCHES_ONLY" -eq 0 ] && [ -z "$BUILD_VERSION" ]; then
  if [ -f "$CHANGELOG_FILE" ] && [ -f "$CHANGELOG_TOOL" ] && command -v python3 >/dev/null 2>&1; then
    BUILD_VERSION="$(GITHUB_OUTPUT="" python3 "$CHANGELOG_TOOL" resolve-game-app --changelog "$CHANGELOG_FILE" | awk -F= '/^game_app_version=/{print $2; exit}')"
    BUILD_VERSION="${BUILD_VERSION:-0.0.0-dev}"
  else
    BUILD_VERSION="0.0.0-dev"
  fi
fi

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "BLAD: Brak wymaganego narzedzia: $1 ${2:-}" >&2
    exit 1
  fi
}

require_cmd git
if [ "$VERIFY_PATCHES_ONLY" -eq 0 ]; then
  if [ "$(uname -s)" != "Darwin" ]; then
    echo "BLAD: Kompilacja OTClientTemplate.app wymaga macOS (Darwin)." >&2
    exit 1
  fi
  if [ "$(uname -m)" != "$MACOS_ARCH" ]; then
    echo "OSTRZEZENIE: Host ma architekture $(uname -m), a budujemy pod ${MACOS_ARCH}." >&2
  fi
  require_cmd cmake "(zainstaluj: brew install cmake)"
  require_cmd ninja "(zainstaluj: brew install ninja)"
  require_cmd python3
  require_cmd shasum
  require_cmd codesign
  require_cmd ditto
  require_cmd plutil
  require_cmd xattr
  require_cmd otool
  require_cmd lipo
  require_cmd strip
fi

mkdir -p "$WORK_DIR" "$OUT_DIR"
SRC_DIR="${WORK_DIR}/otclient"
BUILD_DIR="${WORK_DIR}/build-${MACOS_ARCH}-release"

echo "==> [1/6] Przygotowanie bazy opentibiabr/otclient @ ${OTCLIENT_COMMIT:0:12}..."
if [ ! -d "$SRC_DIR/.git" ]; then
  rm -rf "$SRC_DIR"
  git init "$SRC_DIR" >/dev/null
  git -C "$SRC_DIR" remote add origin "$OTCLIENT_REPO"
fi

if ! git -C "$SRC_DIR" cat-file -e "${OTCLIENT_COMMIT}^{commit}" 2>/dev/null; then
  git -C "$SRC_DIR" fetch --depth 1 origin "$OTCLIENT_COMMIT"
fi

git -C "$SRC_DIR" checkout --detach --force "$OTCLIENT_COMMIT"
git -C "$SRC_DIR" reset --hard "$OTCLIENT_COMMIT"
git -C "$SRC_DIR" clean -fd

echo "==> [2/6] Weryfikacja i nakladanie latek z ${PATCH_DIR}..."
PATCHES=()
while IFS= read -r patch_path; do
  [ -n "$patch_path" ] && PATCHES+=("$patch_path")
done < <(
  LC_ALL=C
  shopt -s nullglob
  for p in "${PATCH_DIR}"/[0-9][0-9]-*.patch; do
    printf '%s\n' "$p"
  done | LC_ALL=C sort
)

if [ "${#PATCHES[@]}" -eq 0 ]; then
  echo "BLAD: Brak plikow .patch w ${PATCH_DIR}" >&2
  exit 1
fi

for patch in "${PATCHES[@]}"; do
  echo "    -> $(basename "$patch")"
  git -C "$SRC_DIR" apply --check --verbose "$patch"
  git -C "$SRC_DIR" apply "$patch"
done

if [ "$VERIFY_PATCHES_ONLY" -eq 1 ]; then
  echo "==> OK: Wszystkie ${#PATCHES[@]} latki nakladaja sie czysto na ${OTCLIENT_COMMIT:0:12}."
  exit 0
fi

echo "==> [3/6] Wykrywanie / przygotowanie vcpkg (${VCPKG_TRIPLET})..."
if [ -z "$VCPKG_DIR" ]; then
  for candidate in \
    "${WORK_DIR}/vcpkg" \
    "${HOME}/vcpkg" \
    "/opt/homebrew/opt/vcpkg/libexec" \
    "/usr/local/share/vcpkg"; do
    if [ -f "${candidate}/scripts/buildsystems/vcpkg.cmake" ]; then
      VCPKG_DIR="$candidate"
      break
    fi
  done
fi

if [ -z "$VCPKG_DIR" ] || [ ! -f "${VCPKG_DIR}/scripts/buildsystems/vcpkg.cmake" ]; then
  VCPKG_DIR="${WORK_DIR}/vcpkg"
  echo "    -> Klonowanie i bootstrap vcpkg do ${VCPKG_DIR} (baseline ${VCPKG_BASELINE:0:12})..."
  rm -rf "$VCPKG_DIR"
  git clone https://github.com/microsoft/vcpkg.git "$VCPKG_DIR"
  git -C "$VCPKG_DIR" checkout --detach "$VCPKG_BASELINE"
  "${VCPKG_DIR}/bootstrap-vcpkg.sh" -disableMetrics
elif [ "$VCPKG_DIR" = "${WORK_DIR}/vcpkg" ] && [ -d "${VCPKG_DIR}/.git" ]; then
  CURRENT_VCPKG_COMMIT="$(git -C "$VCPKG_DIR" rev-parse HEAD 2>/dev/null || true)"
  if [ "$CURRENT_VCPKG_COMMIT" != "$VCPKG_BASELINE" ]; then
    echo "    -> Przelaczanie lokalnego vcpkg z ${CURRENT_VCPKG_COMMIT:0:12} na baseline ${VCPKG_BASELINE:0:12}..."
    if ! git -C "$VCPKG_DIR" cat-file -e "${VCPKG_BASELINE}^{commit}" 2>/dev/null; then
      git -C "$VCPKG_DIR" fetch origin "$VCPKG_BASELINE" || git -C "$VCPKG_DIR" fetch origin
    fi
    git -C "$VCPKG_DIR" checkout --detach --force "$VCPKG_BASELINE"
    "${VCPKG_DIR}/bootstrap-vcpkg.sh" -disableMetrics
  fi
elif [ -d "${VCPKG_DIR}/.git" ]; then
  CURRENT_VCPKG_COMMIT="$(git -C "$VCPKG_DIR" rev-parse HEAD 2>/dev/null || true)"
  if [ "$CURRENT_VCPKG_COMMIT" != "$VCPKG_BASELINE" ]; then
    echo "OSTRZEZENIE: Zewnetrzny vcpkg (${VCPKG_DIR}) jest na commicie ${CURRENT_VCPKG_COMMIT:0:12}, a upstream.conf wymaga ${VCPKG_BASELINE:0:12}." >&2
  fi
else
  echo "OSTRZEZENIE: Zewnetrzny vcpkg (${VCPKG_DIR}) nie jest repozytorium Git — nie mozna zweryfikowac VCPKG_BASELINE (${VCPKG_BASELINE:0:12})." >&2
fi

if [ ! -x "${VCPKG_DIR}/vcpkg" ]; then
  "${VCPKG_DIR}/bootstrap-vcpkg.sh" -disableMetrics
fi

export VCPKG_ROOT="$VCPKG_DIR"
export VCPKG_DISABLE_METRICS=1
export MACOSX_DEPLOYMENT_TARGET="${MACOS_DEPLOYMENT_TARGET}"

if [ -n "${VCPKG_DEFAULT_BINARY_CACHE:-}" ]; then
  mkdir -p "$VCPKG_DEFAULT_BINARY_CACHE"
  export VCPKG_DEFAULT_BINARY_CACHE
  if [ -z "${VCPKG_BINARY_SOURCES:-}" ]; then
    export VCPKG_BINARY_SOURCES="clear;files,${VCPKG_DEFAULT_BINARY_CACHE},readwrite"
  else
    export VCPKG_BINARY_SOURCES
  fi
fi

echo "    -> VCPKG_ROOT=${VCPKG_ROOT}"
echo "    -> MACOSX_DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET}"
if [ -n "${VCPKG_DEFAULT_BINARY_CACHE:-}" ]; then
  echo "    -> VCPKG_DEFAULT_BINARY_CACHE=${VCPKG_DEFAULT_BINARY_CACHE}"
  echo "    -> VCPKG_BINARY_SOURCES=${VCPKG_BINARY_SOURCES}"
fi

if [ "$CLEAN_BUILD" -eq 1 ]; then
  echo "    -> Czyszczenie katalogu build: ${BUILD_DIR}"
  rm -rf "$BUILD_DIR"
fi

CMAKE_EXTRA_ARGS=()
if [ "$USE_CCACHE" -eq 1 ] && command -v ccache >/dev/null 2>&1; then
  echo "    -> Wykryto ccache: wlaczam OPTIONS_ENABLE_CCACHE=ON"
  CMAKE_EXTRA_ARGS+=("-DOPTIONS_ENABLE_CCACHE=ON")
else
  CMAKE_EXTRA_ARGS+=("-DOPTIONS_ENABLE_CCACHE=OFF")
fi

if [ -n "${VCPKG_PYTHON3:-}" ]; then
  export VCPKG_PYTHON3
elif command -v python3 >/dev/null 2>&1; then
  export VCPKG_PYTHON3
  VCPKG_PYTHON3="$(command -v python3)"
fi

echo "==> [4/6] Konfiguracja CMake (Ninja, ${MACOS_ARCH}, C++23, macOS ${MACOS_DEPLOYMENT_TARGET}+)..."
cmake -G Ninja -S "$SRC_DIR" -B "$BUILD_DIR" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="${MACOS_ARCH}" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOS_DEPLOYMENT_TARGET}" \
  -DCMAKE_CXX_STANDARD=23 \
  -DCMAKE_CXX_STANDARD_REQUIRED=ON \
  -DCMAKE_TOOLCHAIN_FILE="${VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake" \
  -DVCPKG_TARGET_TRIPLET="${VCPKG_TRIPLET}" \
  -DVCPKG_HOST_TRIPLET="${VCPKG_TRIPLET}" \
  -DBUILD_STATIC_LIBRARY=ON \
  -DTOGGLE_BIN_FOLDER=ON \
  -DOPTIONS_ENABLE_IPO=OFF \
  -DOTCLIENT_BUILD_TESTS=OFF \
  -DTOGGLE_BOT_PROTECTION=OFF \
  -DSPEED_UP_BUILD_UNITY=ON \
  -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG" \
  -DCMAKE_C_FLAGS_RELEASE="-O2 -DNDEBUG" \
  -DCMAKE_EXE_LINKER_FLAGS_RELEASE="-Wl,-dead_strip" \
  -DBUILD_COMMIT="${OTCLIENT_COMMIT:0:12}" \
  -DBUILD_REVISION="${BUILD_VERSION}" \
  "${CMAKE_EXTRA_ARGS[@]}"

JOBS="${CMAKE_BUILD_PARALLEL_LEVEL:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
echo "==> [5/6] Kompilacja celu otclient (-j ${JOBS})..."
cmake --build "$BUILD_DIR" --target otclient -j "$JOBS"

BUILT_APP=""
if [ -d "${BUILD_DIR}/bin/OTClient.app" ]; then
  BUILT_APP="${BUILD_DIR}/bin/OTClient.app"
elif [ -d "${SRC_DIR}/OTClient.app" ]; then
  BUILT_APP="${SRC_DIR}/OTClient.app"
else
  echo "BLAD: Nie znaleziono zbudowanego OTClient.app po kompilacji." >&2
  exit 1
fi

echo "==> [6/6] Weryfikacja binarki, podpis ad-hoc i pakowanie ${TEMPLATE_ARCHIVE_NAME}..."
STAGE_DIR="$(mktemp -d "${WORK_DIR}/.stage_app_XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

STAGED_APP="${STAGE_DIR}/OTClient.app"
ditto "$BUILT_APP" "$STAGED_APP"

BIN_PATH="${STAGED_APP}/Contents/MacOS/OTClient"
PLIST_PATH="${STAGED_APP}/Contents/Info.plist"

if [ ! -x "$BIN_PATH" ]; then
  echo "BLAD: Brak pliku wykonywalnego: ${BIN_PATH}" >&2
  exit 1
fi

ARCHS="$(lipo -archs "$BIN_PATH")"
echo "    -> Architektury binarki: ${ARCHS}"
if ! echo "$ARCHS" | grep -qw "$MACOS_ARCH"; then
  echo "BLAD: Binarka nie zawiera oczekiwanej architektury ${MACOS_ARCH} (znaleziono: ${ARCHS})." >&2
  exit 1
fi

NON_SYSTEM_LIBS="$(otool -L "$BIN_PATH" | tail -n +2 | awk '{print $1}' | grep -Ev '^(/System/Library/|/usr/lib/|@executable_path/|@loader_path/|@rpath/)' || true)"
if [ -n "$NON_SYSTEM_LIBS" ]; then
  echo "BLAD: Wykryto niesystemowe zaleznosci dynamiczne (klient nie uruchomi sie na innym Macu bez Homebrew):" >&2
  echo "$NON_SYSTEM_LIBS" >&2
  exit 1
fi

BAD_RPATHS="$(otool -l "$BIN_PATH" | awk '
  $1 == "cmd" && $2 == "LC_RPATH" { in_rpath = 1; next }
  in_rpath && $1 == "path" { print $2; in_rpath = 0 }
  in_rpath && $1 == "cmd" { in_rpath = 0 }
' | grep -E '^(/opt/homebrew|/usr/local)' || true)"
if [ -n "$BAD_RPATHS" ]; then
  echo "BLAD: Wykryto niesystemowe wpisy LC_RPATH wskazujace na Homebrew/lokalne biblioteki:" >&2
  echo "$BAD_RPATHS" >&2
  exit 1
fi

BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Domyslne metadane szablonu (launcher nadpisze nazwe/BundleID/ikone przy klonowaniu Long i ULTRA)
plutil -replace CFBundleShortVersionString -string "${BUILD_VERSION}" "$PLIST_PATH"
plutil -replace CFBundleVersion -string "${BUILD_VERSION}" "$PLIST_PATH"
plutil -replace XXXOTSBuildDate -string "${BUILD_DATE}" "$PLIST_PATH"
plutil -replace LSMinimumSystemVersion -string "${MACOS_DEPLOYMENT_TARGET}" "$PLIST_PATH"
plutil -replace NSHighResolutionCapable -bool true "$PLIST_PATH"
plutil -replace LSMultipleInstancesProhibited -bool false "$PLIST_PATH"
plutil -replace LSApplicationCategoryType -string "public.app-category.role-playing-games" "$PLIST_PATH"
plutil -replace LSSupportsGameMode -bool true "$PLIST_PATH"
plutil -replace GCSupportsGameMode -bool true "$PLIST_PATH"

# Kopia binarki z symbolami (do odczytu raportow awarii), potem odchudzenie wersji do paczki
SYMBOLS_ZIP="${OUT_DIR}/OTClient-symbols.zip"
rm -f "$SYMBOLS_ZIP"
ditto -c -k "$BIN_PATH" "$SYMBOLS_ZIP"
strip -x "$BIN_PATH"

xattr -cr "$STAGED_APP"
chmod +x "$BIN_PATH"
codesign --force --deep --sign - "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"

OUT_ZIP="${OUT_DIR}/${TEMPLATE_ARCHIVE_NAME}"
TMP_ZIP="${OUT_DIR}/.${TEMPLATE_ARCHIVE_NAME}.tmp"
rm -f "$TMP_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$STAGED_APP" "$TMP_ZIP"
mv -f "$TMP_ZIP" "$OUT_ZIP"

TEMPLATE_SHA256="$(shasum -a 256 "$OUT_ZIP" | awk '{print tolower($1)}')"
TEMPLATE_SIZE="$(stat -f%z "$OUT_ZIP")"
PATCHES_SHA256="$(cat "${PATCHES[@]}" | shasum -a 256 | awk '{print tolower($1)}')"

OUT_MANIFEST="${OUT_DIR}/${MANIFEST_FILE_NAME}"
TMP_MANIFEST="${OUT_DIR}/.${MANIFEST_FILE_NAME}.tmp"

python3 - "$TMP_MANIFEST" \
  "$BUILD_VERSION" \
  "$BUILD_DATE" \
  "$MACOS_ARCH" \
  "$MACOS_DEPLOYMENT_TARGET" \
  "$OTCLIENT_COMMIT" \
  "$PATCHES_SHA256" \
  "$TEMPLATE_URL" \
  "$TEMPLATE_SHA256" \
  "$TEMPLATE_SIZE" <<'PYEOF'
import json
import sys

(
    out_path,
    version,
    build_date,
    arch,
    min_macos,
    otc_commit,
    patches_sha256,
    template_url,
    template_sha256,
    template_size,
) = sys.argv[1:]

manifest = {
    "version": version,
    "buildDate": build_date,
    "arch": arch,
    "minMacOS": min_macos,
    "otclientCommit": otc_commit,
    "patchesSha256": patches_sha256,
    "templateUrl": template_url,
    "templateSha256": template_sha256,
    "templateSize": int(template_size),
}

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
PYEOF

mv -f "$TMP_MANIFEST" "$OUT_MANIFEST"

echo ""
echo "=== GOTOWE! ==="
echo "  Archiwum : ${OUT_ZIP} (${TEMPLATE_SIZE} B)"
echo "  SHA-256  : ${TEMPLATE_SHA256}"
echo "  Manifest : ${OUT_MANIFEST}"
echo "  Symbole  : ${SYMBOLS_ZIP}"
echo "  Wersja   : ${BUILD_VERSION} (${BUILD_DATE})"
