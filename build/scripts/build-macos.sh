#!/usr/bin/env bash
#
# build-macos.sh — build Fengrid (Qt 6) for macos-x64 | macos-arm64.
#
# Runs NATIVELY on a macOS runner. macOS cannot be built inside Docker:
# Apple's EULA prohibits macOS system images on non-Apple hardware and no
# macOS base images exist (see docker/macos-*.Dockerfile stubs and
# docker/README.md).
#
# Usage:
#   build-macos.sh [--clean] <macos-x64|macos-arm64>
#   --clean  remove previous artifacts (qt/dist) before building (#44)
#   FENGRID_VARIANT=prod|dev   (default: prod)
#   MAC_CODESIGN_ID            (optional: codesign the bundle when set;
#                               notarization is a manual/post step — see
#                               macos/README.md)
#
# First validated 2026-12-24 on the hosted CI runners (issue #171).
set -euo pipefail

CLEAN=0
ARGS=()
for arg in "$@"; do
    case "$arg" in
        --clean|-c) CLEAN=1 ;;
        *)          ARGS+=("$arg") ;;
    esac
done
TARGET="${ARGS[0]:-}"
[ -n "$TARGET" ] || { echo "usage: build-macos.sh [--clean] <macos-x64|macos-arm64>" >&2; exit 1; }
VARIANT="${FENGRID_VARIANT:-prod}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
QT_DIR="$ROOT/qt"
OUT_DIR="$QT_DIR/dist"

case "$TARGET" in
    macos-x64|macos-arm64) ;;
    *) echo "unknown target: $TARGET (use macos-x64 or macos-arm64)" >&2; exit 1 ;;
esac
case "$VARIANT" in
    prod|dev) ;;
    *) echo "unknown variant: $VARIANT (use prod or dev)" >&2; exit 1 ;;
esac

if [ "$CLEAN" = "1" ]; then
    echo "clean: removing previous artifacts ($OUT_DIR)"
    rm -rf "$OUT_DIR"
fi

cd "$QT_DIR"

# Frozen build environment (uv project — pyproject.toml + committed uv.lock).
# Prod installs the build group only; dev adds the dev group (pytest/ruff).
# uv sync creates/reuses qt/.venv (same venv layout pip produced), so the
# PyInstaller invocation below is unchanged. The FENGRID_IN_CONTAINER knob is
# gone — macOS builds never ran in a container, and uv now handles both worlds
# identically anyway.
if [ "$VARIANT" = "dev" ]; then
    uv sync --frozen --group build      # dev group is included by default
else
    uv sync --frozen --no-dev --group build
fi
# shellcheck disable=SC1091
. .venv/bin/activate
python -c "import PySide6; print('PySide6', PySide6.__version__)"

# build provenance (#43): stamp the commit for the About screen
# (fengrid.buildinfo); the stamp file is gitignored
commit="${FENGRID_BUILD_COMMIT:-}"
[ -z "$commit" ] && commit="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
[ -z "$commit" ] && commit="unknown"
stamp="$QT_DIR/.build-commit"
printf '%s\n' "$commit" > "$stamp"

pyinstaller --noconfirm --clean \
    --name fengrid \
    --add-data "$stamp:." \
    --add-data "$QT_DIR/qml:qml" \
    --add-data "$ROOT/fonts:fonts" \
    --paths "$QT_DIR/src" \
    "$QT_DIR/src/fengrid/__main__.py"

# signing: wire the Developer ID Application identity when credentials exist;
# notarization (notarytool) is documented in macos/README.md as the follow-up.
if [ -n "${MAC_CODESIGN_ID:-}" ]; then
    codesign --deep --force --options runtime \
        --sign "$MAC_CODESIGN_ID" "$OUT_DIR/fengrid" \
        || echo "WARNING: codesign failed — shipping unsigned (Gatekeeper will warn)" >&2
fi

# zip from OUT_DIR so the archive root is the app bundle itself and the
# path actually exists — from $QT_DIR the bare name resolves to qt/fengrid
# (never created; the first CI run failed with "zip error: Nothing to do!")
(cd "$OUT_DIR" && zip -q -r "fengrid-${VARIANT}-${TARGET}.zip" fengrid -x '*.DS_Store')
echo "artifact: $OUT_DIR/fengrid-${VARIANT}-${TARGET}.zip"
