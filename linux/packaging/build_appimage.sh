#!/usr/bin/env bash
# Baut aus dem Flutter-Linux-Release-Bundle ein portables AppImage.
# Aufruf: linux/packaging/build_appimage.sh <version> <ausgabedatei>
# Voraussetzung: `flutter build linux --release` wurde ausgeführt.
set -euo pipefail

VERSION="${1:?Version fehlt}"
OUTPUT_FILE="${2:?Ausgabedatei fehlt}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
APPDIR="$ROOT/AppDir"
TOOLS="$ROOT/build/appimage-tools"

[ -x "$BUNDLE/raphlex" ] || { echo "Bundle fehlt: $BUNDLE" >&2; exit 1; }

rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib" "$TOOLS"
cp -a "$BUNDLE/." "$APPDIR/usr/bin/"

# libmpv wird von media_kit benötigt und muss mitgeliefert werden.
LIBMPV="$(find /usr/lib /usr/lib64 -name 'libmpv.so.[0-9]*' -type f 2>/dev/null | sort | head -n1)"
[ -n "$LIBMPV" ] || { echo "libmpv nicht gefunden (libmpv-dev installieren)" >&2; exit 1; }

LINUXDEPLOY="$TOOLS/linuxdeploy-x86_64.AppImage"
if [ ! -x "$LINUXDEPLOY" ]; then
  curl -fsSL -o "$LINUXDEPLOY" \
    https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage
  chmod +x "$LINUXDEPLOY"
fi

export APPIMAGE_EXTRACT_AND_RUN=1
export LINUXDEPLOY_OUTPUT_VERSION="$VERSION"
export LDAI_OUTPUT="$OUTPUT_FILE"
export OUTPUT="$OUTPUT_FILE"
export NO_STRIP=1

DEPLOY_ARGS=(--appdir "$APPDIR"
  --deploy-deps-only "$APPDIR/usr/bin/raphlex"
  --library "$LIBMPV"
  --desktop-file "$ROOT/linux/packaging/raphlex.desktop"
  --icon-file "$ROOT/linux/packaging/raphlex.png"
  --custom-apprun "$ROOT/linux/packaging/AppRun")
for so in "$APPDIR"/usr/bin/lib/*.so; do
  DEPLOY_ARGS+=(--deploy-deps-only "$so")
done
"$LINUXDEPLOY" "${DEPLOY_ARGS[@]}"

# media_kit öffnet "libmpv.so" per dlopen -> generischen Symlink anlegen.
ln -sf "$(basename "$LIBMPV")" "$APPDIR/usr/lib/libmpv.so"

"$LINUXDEPLOY" --appdir "$APPDIR" --output appimage
echo "AppImage erstellt: $OUTPUT_FILE"
